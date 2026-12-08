-- Apply once after rooms.sql and online_classic.sql. Existing rows are preserved.
begin;

alter table public."Games"
add column mode text not null default 'classic' check (
    mode in ('classic', 'blitz')
),
add column turn_seconds integer not null default 0 check (
    turn_seconds in (0, 15, 30, 60)
),
add column turn_deadline timestamptz,
add column state_counts jsonb not null default '{}',
add column x_seen timestamptz,
add column o_seen timestamptz,
add column rematch_closed boolean not null default false;

-- Give any Classic match already in progress a full grace period after upgrade.
update public."Games" set x_seen = clock_timestamp(), o_seen = clock_timestamp()
where status = 'active';

create table public.gg_queue (
    player_id uuid primary key references auth.users (id) on delete cascade,
    player_name text not null,
    mode text not null check (mode in ('classic', 'blitz')),
    joined_at timestamptz not null default clock_timestamp(),
    seen_at timestamptz not null default clock_timestamp()
);
-- This new table is empty and the migration runs inside a transaction.
create index gg_queue_pairing on public.gg_queue (mode, joined_at); -- noqa: PG01

create table public.gg_join_limits (
    player_id uuid primary key references auth.users (id) on delete cascade,
    window_start timestamptz not null,
    attempts integer not null
);

-- An immutable snapshot keeps completed rounds available after a rematch.
create table public.gg_history (
    room_code text not null,
    round_no integer not null,
    mode text not null,
    x_player_id uuid not null,
    o_player_id uuid not null,
    x_name text not null,
    o_name text not null,
    winner text,
    end_reason text not null,
    move_count integer not null,
    finished_at timestamptz not null default clock_timestamp(),
    primary key (room_code, round_no)
);

alter table public.gg_queue enable row level security;
alter table public.gg_join_limits enable row level security;
alter table public.gg_history enable row level security;
revoke all on public.gg_queue, public.gg_join_limits, public.gg_history
from public, anon, authenticated;

create function public.gg_save_result() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if new.status in ('finished', 'abandoned') and old.status = 'active'
        and new.x_player_id is not null and new.o_player_id is not null then
        insert into public.gg_history (
            room_code, round_no, mode, x_player_id, o_player_id, x_name, o_name,
            winner, end_reason, move_count
        ) values (
            new.room_code, new.round_no, new.mode, new.x_player_id, new.o_player_id,
            new.x_name, coalesce(new.o_name, 'Player O'), new.winner,
            new.end_reason, new.move_count
        ) on conflict (room_code, round_no) do nothing;
    end if;
    return new;
end;
$$;

create trigger gg_save_result after update of status on public."Games"
for each row execute function public.gg_save_result();

insert into
public.gg_history (
    room_code, round_no, mode, x_player_id, o_player_id, x_name, o_name,
    winner, end_reason, move_count
)
select
    room_code,
    round_no,
    mode,
    x_player_id,
    o_player_id,
    x_name,
    coalesce(o_name, 'Player O') as o_name,
    winner,
    coalesce(end_reason, 'draw') as end_reason,
    move_count
from public."Games"
where
    status = 'finished' and x_player_id is not null and o_player_id is not null;

-- Short membership transactions share a lock so queue pairing and private joins
-- cannot give a guest two rooms. Moves use a separate lock on just their game row.
create function public.gg_membership_lock() returns void
language sql set search_path = '' as $$
    select pg_catalog.pg_advisory_xact_lock(362, 1);
$$;

create function public.gg_require_available(
    player uuid, except_id text, allow_host_waiting boolean default false
) returns void
language plpgsql set search_path = '' as $$
begin
    if exists (
        select 1 from public."Games"
        where (x_player_id = player or o_player_id = player)
            and status in ('waiting', 'active')
            and id::text is distinct from except_id
            and not (allow_host_waiting and x_player_id = player and status = 'waiting')
    ) then
        raise exception 'PLAYER_BUSY';
    end if;
end;
$$;

create function public.gg_state_key(game public."Games") returns text
language sql immutable set search_path = '' as $$
    select pg_catalog.jsonb_build_array(game.board, game.turn, game.x_moves, game.o_moves)::text;
$$;

-- A placement and a timeout share the same draw accounting. A win has priority.
create function public.gg_finish_action(
    game public."Games", acted_at timestamptz
) returns public."Games"
language plpgsql set search_path = '' as $$
declare
    state_key text;
    occurrences integer := 0;
begin
    game.move_count := game.move_count + 1;
    if game.winner is null then
        game.turn := case when game.turn = 'x' then 'o' else 'x' end;
        state_key := public.gg_state_key(game);
        occurrences := coalesce((game.state_counts->>state_key)::integer, 0) + 1;
        game.state_counts := jsonb_set(game.state_counts, array[state_key], to_jsonb(occurrences));
    end if;
    if game.winner is not null or game.move_count >= 100 or occurrences >= 3
        or (game.mode = 'classic' and not game.board @> '[""]'::jsonb) then
        game.status := 'finished';
        game.x_ready := false;
        game.o_ready := false;
        game.end_reason := case
            when game.winner is not null then 'win'
            when occurrences >= 3 then 'repetition'
            when game.move_count >= 100 then 'action_limit'
            else 'draw' end;
        game.turn_deadline := null;
    elsif game.turn_seconds > 0 then
        game.turn_deadline := acted_at + make_interval(secs => game.turn_seconds);
    end if;
    return game;
end;
$$;

-- Resolve due events in order. The second player gets a fresh timer after a
-- timeout even if nobody polled at the exact deadline.
create or replace function public.gg_get_room(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    game public."Games" := public.gg_locked_room(p_code);
    checked_at timestamptz := clock_timestamp();
    disconnect_at timestamptz;
    x_expired boolean;
    o_expired boolean;
    previous_actions integer := game.move_count;
begin
    if game.status <> 'active' then
        return to_jsonb(game) || jsonb_build_object('checked_at', checked_at);
    end if;

    x_expired := game.x_seen + interval '30 seconds' <= checked_at;
    o_expired := game.o_seen + interval '30 seconds' <= checked_at;
    disconnect_at := least(game.x_seen, game.o_seen) + interval '30 seconds';

    while game.status = 'active' and game.turn_deadline <= checked_at
        and (disconnect_at is null or game.turn_deadline <= disconnect_at) loop
        game := public.gg_finish_action(game, game.turn_deadline);
    end loop;

    if game.status = 'active' and (x_expired or o_expired) then
        if x_expired and o_expired then
            game.status := 'abandoned';
            game.end_reason := 'disconnect_both';
        else
            game.status := 'finished';
            game.end_reason := 'disconnect';
            game.winner := case when x_expired then 'o' else 'x' end;
        end if;
        game.turn_deadline := null;
        game.rematch_closed := true;
        game.x_ready := false;
        game.o_ready := false;
    end if;

    update public."Games" set
        x_seen = case when auth.uid() = game.x_player_id then checked_at else game.x_seen end,
        o_seen = case when auth.uid() = game.o_player_id then checked_at else game.o_seen end,
        state_counts = game.state_counts, turn_deadline = game.turn_deadline,
        turn = game.turn, move_count = game.move_count, winner = game.winner,
        x_ready = game.x_ready, o_ready = game.o_ready, status = game.status,
        rematch_closed = game.rematch_closed, end_reason = game.end_reason,
        version = version + case when game.move_count <> previous_actions
            or game.status <> 'active' then 1 else 0 end
        where id = game.id returning * into game;
    return to_jsonb(game) || jsonb_build_object('checked_at', checked_at);
end;
$$;

-- Preserve the host’s waiting room so a retry returns the original code.
create or replace function public.gg_create_room(
    p_name text, p_mode text, p_seconds integer
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    player uuid := auth.uid();
    game public."Games";
    code text;
begin
    if player is null then
        raise exception 'SIGN_IN_REQUIRED';
    end if;
    if p_name is null or length(btrim(p_name)) not between 1 and 20 then
        raise exception 'INVALID_NAME';
    end if;

    if p_mode is null or p_mode not in ('classic', 'blitz')
        or p_seconds is null or p_seconds not in (0, 15, 30, 60) then
        raise exception 'INVALID_SETTINGS';
    end if;

    perform public.gg_membership_lock();
    perform public.gg_require_available(player, null, true);
    delete from public.gg_queue where player_id = player;
    select * into game from public."Games"
        where x_player_id = player and status = 'waiting'
        order by created_at desc limit 1;
    if found then
        return pg_catalog.to_jsonb(game);
    end if;

    for attempt in 1..20 loop
        code := pg_catalog.lpad(
            ((('x' || pg_catalog.substr(pg_catalog.gen_random_uuid()::text, 1, 8))
                ::bit(32)::bigint) % 100000)::text, 5, '0'
        );
        insert into public."Games" (
            room_code, board, x_moves, o_moves, x_player_id, x_name, mode, turn_seconds
        ) values (
            code, '["", "", "", "", "", "", "", "", ""]'::jsonb,
            '[]'::jsonb, '[]'::jsonb, player, btrim(p_name), p_mode, p_seconds
        ) on conflict (room_code) do nothing returning * into game;
        if found then
            return pg_catalog.to_jsonb(game);
        end if;
    end loop;
    raise exception 'ROOM_CODE_BUSY';
end;
$$;

-- Claim O while holding the same membership and room locks as other seat updates.
create or replace function public.gg_join_room_unlimited(
    p_code text, p_name text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    player uuid := auth.uid();
    game public."Games";
    code text := pg_catalog.upper(pg_catalog.btrim(p_code));
begin
    if player is null then
        raise exception 'SIGN_IN_REQUIRED';
    end if;
    if p_name is null or length(btrim(p_name)) not between 1 and 20 then
        raise exception 'INVALID_NAME';
    end if;
    if code is null or code !~ '^([0-9]{5}|[0-9A-F]{8})$' then
        raise exception 'INVALID_ROOM_CODE';
    end if;

    perform public.gg_membership_lock();
    select * into game from public."Games" where room_code = code for update;
    if not found or game.x_player_id is null then
        raise exception 'ROOM_NOT_FOUND';
    end if;
    if game.x_player_id = player or game.o_player_id = player then
        return pg_catalog.to_jsonb(game);
    end if;
    if game.status <> 'waiting' then
        raise exception 'ROOM_NOT_WAITING';
    end if;
    if game.o_player_id is not null then
        raise exception 'ROOM_FULL';
    end if;

    perform public.gg_require_available(player, game.id::text);
    delete from public.gg_queue where player_id = player;
    update public."Games" set o_player_id = player, o_name = btrim(p_name), version = version + 1
        where id = game.id returning * into game;
    return pg_catalog.to_jsonb(game);
end;
$$;

-- Start the first round only after both assigned seats confirm.
create or replace function public.gg_ready_room(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    game public."Games";
begin
    perform public.gg_membership_lock();
    game := public.gg_locked_room(p_code);
    if game.status <> 'waiting' then
        return to_jsonb(game);
    end if;
    if game.o_player_id is null then
        raise exception 'WAIT_FOR_OPPONENT';
    end if;
    if auth.uid() = game.x_player_id then
        game.x_ready := true;
    else
        game.o_ready := true;
    end if;
    update public."Games" set x_ready = game.x_ready, o_ready = game.o_ready,
        status = case when game.x_ready and game.o_ready then 'active' else 'waiting' end,
        turn_deadline = case when game.x_ready and game.o_ready and turn_seconds > 0
            then clock_timestamp() + make_interval(secs => turn_seconds) end,
        x_seen = case when game.x_ready and game.o_ready then clock_timestamp() end,
        o_seen = case when game.x_ready and game.o_ready then clock_timestamp() end,
        state_counts = jsonb_build_object(public.gg_state_key(game), 1),
        version = version + 1
        where id = game.id returning * into game;
    return to_jsonb(game);
end;
$$;

-- Validate a single move against the signed-in seat, deadline, and board version.
create or replace function public.gg_make_move(
    p_code text, p_cell integer, p_version integer, p_request uuid
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    arrived timestamptz := clock_timestamp();
    game public."Games" := public.gg_locked_room(p_code);
    mark text;
    line integer[];
begin
    mark := case when auth.uid() = game.x_player_id then 'x' else 'o' end;
    if p_request is null then
        raise exception 'INVALID_REQUEST';
    end if;
    if (mark = 'x' and game.x_last_request = p_request)
        or (mark = 'o' and game.o_last_request = p_request) then
        return to_jsonb(game);
    end if;
    if game.status = 'active' then
        if game.turn_deadline <= arrived
            or (game.x_seen + interval '30 seconds' <= arrived)
            or (game.o_seen + interval '30 seconds' <= arrived) then
            -- Return the committed transition instead of raising and rolling it back.
            return public.gg_get_room(p_code);
        end if;
    end if;
    if game.status <> 'active' then
        raise exception 'GAME_NOT_ACTIVE';
    end if;
    if p_version is distinct from game.version then
        raise exception 'STALE_ROOM';
    end if;
    if game.turn <> mark then
        raise exception 'NOT_YOUR_TURN';
    end if;
    if p_cell is null or p_cell not between 0 and 8 then
        raise exception 'INVALID_CELL';
    end if;
    if game.board->>p_cell <> '' then
        raise exception 'CELL_OCCUPIED';
    end if;

    game.board := jsonb_set(game.board, array[p_cell::text], to_jsonb(mark));
    -- Store placement order so the fourth Blitz piece expires before win detection.
    if game.mode = 'blitz' then
        if mark = 'x' then
            if jsonb_array_length(game.x_moves) = 3 then
                game.board := jsonb_set(game.board, array[game.x_moves->>0], '""'::jsonb);
                game.x_moves := game.x_moves - 0;
            end if;
            game.x_moves := game.x_moves || to_jsonb(p_cell);
        else
            if jsonb_array_length(game.o_moves) = 3 then
                game.board := jsonb_set(game.board, array[game.o_moves->>0], '""'::jsonb);
                game.o_moves := game.o_moves - 0;
            end if;
            game.o_moves := game.o_moves || to_jsonb(p_cell);
        end if;
    end if;
    foreach line slice 1 in array array[
        [0,1,2], [3,4,5], [6,7,8], [0,3,6],
        [1,4,7], [2,5,8], [0,4,8], [2,4,6]
    ] loop
        if game.board->>line[1] = mark and game.board->>line[2] = mark
            and game.board->>line[3] = mark then
            game.winner := mark;
            exit;
        end if;
    end loop;
    game := public.gg_finish_action(game, arrived);
    update public."Games" set board = game.board, move_count = game.move_count,
        x_moves = game.x_moves, o_moves = game.o_moves, state_counts = game.state_counts,
        turn = game.turn, winner = game.winner, status = game.status,
        end_reason = game.end_reason, turn_deadline = game.turn_deadline,
        x_ready = game.x_ready, o_ready = game.o_ready, version = version + 1,
        x_seen = case when mark = 'x' then arrived else game.x_seen end,
        o_seen = case when mark = 'o' then arrived else game.o_seen end,
        x_last_request = case when mark = 'x' then p_request else x_last_request end,
        o_last_request = case when mark = 'o' then p_request else o_last_request end
        where id = game.id returning * into game;
    return to_jsonb(game);
end;
$$;

-- Keep the same settings and switch the starting mark when both players agree.
create or replace function public.gg_rematch(
    p_code text, p_round integer
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    game public."Games";
begin
    perform public.gg_membership_lock();
    game := public.gg_locked_room(p_code);
    if p_round is distinct from game.round_no then
        raise exception 'STALE_ROOM';
    end if;
    if game.status <> 'finished' then
        return to_jsonb(game);
    end if;
    if game.rematch_closed then
        raise exception 'REMATCH_CLOSED';
    end if;
    perform public.gg_require_available(game.x_player_id, game.id::text);
    perform public.gg_require_available(game.o_player_id, game.id::text);
    if exists (select 1 from public.gg_queue
        where player_id in (game.x_player_id, game.o_player_id)
        and seen_at > clock_timestamp() - interval '15 seconds') then
        raise exception 'PLAYER_BUSY';
    end if;
    if auth.uid() = game.x_player_id then
        game.x_ready := true;
    else
        game.o_ready := true;
    end if;
    if game.x_ready and game.o_ready then
        game.starter := case when game.starter = 'x' then 'o' else 'x' end;
        game.turn := game.starter;
        game.board := '["", "", "", "", "", "", "", "", ""]'::jsonb;
        game.move_count := 0;
        game.x_moves := '[]'::jsonb;
        game.o_moves := '[]'::jsonb;
        game.state_counts := jsonb_build_object(public.gg_state_key(game), 1);
        game.x_seen := clock_timestamp();
        game.o_seen := game.x_seen;
        game.turn_deadline := case when game.turn_seconds > 0
            then game.x_seen + make_interval(secs => game.turn_seconds) end;
        game.winner := null;
        game.status := 'active';
        game.round_no := game.round_no + 1;
        game.end_reason := null;
    end if;
    update public."Games" set x_ready = game.x_ready, o_ready = game.o_ready,
        starter = game.starter, turn = game.turn, board = game.board,
        move_count = game.move_count, winner = game.winner, status = game.status,
        x_moves = game.x_moves, o_moves = game.o_moves, state_counts = game.state_counts,
        x_seen = game.x_seen, o_seen = game.o_seen, turn_deadline = game.turn_deadline,
        round_no = game.round_no, end_reason = game.end_reason, version = version + 1
        where id = game.id returning * into game;
    return to_jsonb(game);
end;
$$;

-- Release a lobby seat or record departure from the current round.
create or replace function public.gg_leave_room(
    p_code text, p_round integer
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    game public."Games" := public.gg_locked_room(p_code);
begin
    if p_round is distinct from game.round_no then
        raise exception 'STALE_ROOM';
    end if;
    if game.status = 'active' then
        -- Resolve any earlier timer or disconnect outcome before a manual forfeit.
        perform public.gg_get_room(p_code);
        game := public.gg_locked_room(p_code);
    end if;
    if game.status = 'active' then
        game.status := 'finished';
        game.winner := case when auth.uid() = game.x_player_id then 'o' else 'x' end;
        game.x_ready := false;
        game.o_ready := false;
        game.end_reason := 'forfeit';
    elsif game.status = 'waiting' and auth.uid() = game.x_player_id then
        game.status := 'abandoned';
    elsif game.status = 'waiting' then
        game.o_player_id := null;
        game.o_name := null;
        game.x_ready := false;
        game.o_ready := false;
    end if;
    update public."Games" set status = game.status, winner = game.winner,
        rematch_closed = case when game.status = 'finished' then true else rematch_closed end,
        turn_deadline = case when game.status = 'active' then game.turn_deadline end,
        o_player_id = game.o_player_id, o_name = game.o_name,
        x_ready = game.x_ready, o_ready = game.o_ready,
        end_reason = game.end_reason, version = version + 1
        where id = game.id returning * into game;
    return to_jsonb(game);
end;
$$;

-- Keep the original Classic call working for earlier versions of the app.
create or replace function public.gg_create_room(p_name text) returns jsonb
language sql security definer set search_path = '' as $$
    select public.gg_create_room(p_name, 'classic', 0);
$$;

-- Return expected failures as data so unsuccessful guesses still count.
create or replace function public.gg_join_room(
    p_code text, p_name text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    player uuid := auth.uid();
    checked_at timestamptz := clock_timestamp();
    attempts_used integer;
begin
    if player is null then
        raise exception 'SIGN_IN_REQUIRED';
    end if;
    insert into public.gg_join_limits as limits values (player, checked_at, 1)
    on conflict (player_id) do update set
        attempts = case when limits.window_start <= checked_at - interval '1 minute'
            then 1 else least(limits.attempts + 1, 11) end,
        window_start = case when limits.window_start <= checked_at - interval '1 minute'
            then checked_at else limits.window_start end
    returning attempts into attempts_used;
    if attempts_used > 10 then
        return jsonb_build_object('error', 'JOIN_LIMIT');
    end if;
    begin
        return public.gg_join_room_unlimited(p_code, p_name);
    exception when raise_exception then
        if sqlerrm in ('INVALID_NAME', 'INVALID_ROOM_CODE', 'ROOM_NOT_FOUND',
            'ROOM_NOT_WAITING', 'ROOM_FULL', 'PLAYER_BUSY') then
            return jsonb_build_object('error', sqlerrm);
        end if;
        raise;
    end;
end;
$$;

-- Recover the active seat without a browser-supplied player ID. An old room code
-- is only needed to recover a round that has already finished.
create function public.gg_current_room() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    code text;
    entry public.gg_queue;
begin
    if auth.uid() is null then
        raise exception 'SIGN_IN_REQUIRED';
    end if;
    select room_code into code from public."Games"
    where status in ('active', 'waiting') and auth.uid() in (x_player_id, o_player_id)
    order by case when status = 'active' then 0 else 1 end, created_at desc limit 1;
    if found then
        return public.gg_get_room(code);
    end if;
    select * into entry from public.gg_queue
        where player_id = auth.uid() and seen_at > clock_timestamp() - interval '15 seconds';
    if found then
        return jsonb_build_object('queued', true, 'player_name', entry.player_name, 'mode', entry.mode);
    end if;
    return '{}'::jsonb;
end;
$$;

-- A single atomic request renews the caller's queue lease and pairs the oldest
-- live opponent in the same mode. Polling and cancellation use the same lock.
create function public.gg_quick_match(
    p_name text, p_mode text, p_cancel boolean
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    player uuid := auth.uid();
    opponent public.gg_queue;
    game public."Games";
    code text;
    checked_at timestamptz;
    duration integer;
begin
    if player is null then
        raise exception 'SIGN_IN_REQUIRED';
    end if;
    perform public.gg_membership_lock();
    checked_at := clock_timestamp();
    select * into game from public."Games"
        where status in ('active', 'waiting') and player in (x_player_id, o_player_id)
        order by created_at desc limit 1;
    if found then
        return public.gg_get_room(game.room_code);
    end if;
    if p_cancel then
        delete from public.gg_queue where player_id = player;
        return jsonb_build_object('queued', false);
    end if;
    if p_mode is null or p_mode not in ('classic', 'blitz') then
        raise exception 'INVALID_SETTINGS';
    end if;
    if p_name is null or length(btrim(p_name)) not between 1 and 20 then
        raise exception 'INVALID_NAME';
    end if;

    -- Polls faster than the app needs cannot run repeated matchmaking scans.
    if exists (select 1 from public.gg_queue
        where player_id = player and seen_at > checked_at - interval '500 milliseconds') then
        return jsonb_build_object('queued', true);
    end if;
    delete from public.gg_queue where seen_at <= checked_at - interval '15 seconds';
    insert into public.gg_queue as queue (player_id, player_name, mode, joined_at, seen_at)
        values (player, btrim(p_name), p_mode, checked_at, checked_at)
    on conflict (player_id) do update set
        player_name = excluded.player_name, mode = excluded.mode, seen_at = excluded.seen_at,
        joined_at = case when queue.mode = excluded.mode then queue.joined_at else excluded.joined_at end;

    select * into opponent from public.gg_queue
        where player_id <> player and mode = p_mode
        order by joined_at, player_id limit 1;
    if not found then
        return jsonb_build_object('queued', true);
    end if;

    -- Reuse room creation, then start the matched pair in the same transaction.
    duration := case when p_mode = 'blitz' then 30 else 0 end;
    code := public.gg_create_room(p_name, p_mode, duration)->>'room_code';
    select * into game from public."Games" where room_code = code;
    update public."Games" set o_player_id = opponent.player_id, o_name = opponent.player_name,
        x_ready = true, o_ready = true, status = 'active',
        state_counts = jsonb_build_object(public.gg_state_key(game), 1),
        x_seen = checked_at, o_seen = checked_at,
        turn_deadline = case when duration > 0 then checked_at + make_interval(secs => duration) end,
        version = version + 1
        where id = game.id returning * into game;
    delete from public.gg_queue where player_id = opponent.player_id;
    return to_jsonb(game) || jsonb_build_object('checked_at', checked_at);
end;
$$;

-- Expose only the caller’s latest results and omit internal identity fields.
create function public.gg_match_history() returns jsonb
language sql stable security definer set search_path = '' as $$
    select coalesce(jsonb_agg(to_jsonb(result) order by result.finished_at desc), '[]'::jsonb)
    from (
        select room_code, round_no, mode, x_name, o_name, winner, end_reason, move_count, finished_at
        from public.gg_history
        where auth.uid() in (x_player_id, o_player_id)
        order by finished_at desc, room_code, round_no limit 25
    ) result;
$$;

revoke all on function public.gg_membership_lock(), public.gg_save_result(),
public.gg_require_available(uuid, text, boolean),
public.gg_state_key(public."Games"),
public.gg_finish_action(public."Games", timestamptz),
public.gg_join_room_unlimited(text, text),
public.gg_create_room(text, text, integer),
public.gg_quick_match(text, text, boolean),
public.gg_current_room(),
public.gg_match_history()
from public, anon, authenticated;
grant execute on function public.gg_create_room(text, text, integer),
public.gg_quick_match(text, text, boolean),
public.gg_current_room(),
public.gg_match_history()
to authenticated;
notify pgrst, 'reload schema';
commit;
