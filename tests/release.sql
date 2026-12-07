-- Run after release.sql against a disposable database. All test data rolls back.
begin;
insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000000001'),
    ('00000000-0000-0000-0000-000000000002'),
    ('00000000-0000-0000-0000-000000000003');

create function pg_temp.require(ok boolean, label text) returns void
language plpgsql as $$
begin
    if ok is distinct from true then
        raise exception 'FAILED: %', label;
    end if;
end;
$$;

create function pg_temp.player(number integer) returns void
language sql as $$
    select set_config('request.jwt.claim.sub',
        '00000000-0000-0000-0000-' || lpad(number::text, 12, '0'), true);
$$;

set local role authenticated;
select pg_temp.player(1);
select
    set_config(
        'gg.test_code',
        public.gg_create_room('Alice', 'blitz', 15) ->> 'room_code',
        true
    );
select
    pg_temp.require(
        current_setting('gg.test_code') ~ '^[0-9]{5}$', 'code format'
    );
select pg_temp.require(
    public.gg_current_room() ->> 'room_code' = current_setting('gg.test_code'),
    'host recovery'
);
select pg_temp.player(2);
select pg_temp.require(
    public.gg_join_room(current_setting('gg.test_code'), 'Bob') ->> 'o_name'
    = 'Bob',
    'join'
);
select public.gg_ready_room(current_setting('gg.test_code'));
select pg_temp.player(1);
select pg_temp.require(
    public.gg_ready_room(current_setting('gg.test_code'))
    ->> 'turn_deadline' is not null,
    'mutual readiness starts the clock'
);
select pg_temp.player(3);
select pg_temp.require(
    public.gg_join_room(current_setting('gg.test_code'), 'Third') ->> 'error'
    = 'ROOM_NOT_WAITING',
    'additional player cannot join'
);
select pg_temp.require(
    (select count(*) = 0 from public."Games"), 'third guest cannot read rooms'
);
select
    pg_temp.require(
        public.gg_match_history() = '[]'::jsonb, 'outsider history'
    );

do $$
declare
    code text := current_setting('gg.test_code');
    game jsonb;
    cell integer;
    request uuid;
    version integer;
begin
    perform pg_temp.player(1);
    game := public.gg_get_room(code);
    foreach cell in array array[0, 1, 2, 3, 4, 5, 6] loop
        perform pg_temp.player(case when game->>'turn' = 'x' then 1 else 2 end);
        request := gen_random_uuid();
        version := (game->>'version')::integer;
        game := public.gg_make_move(code, cell, version, request);
        perform pg_temp.require(public.gg_make_move(code, cell, version, request) = game,
            'duplicate move leaves latest version intact');
    end loop;
    perform pg_temp.require(game->'board'->>0 = '' and game->'x_moves' = '[2,4,6]'::jsonb,
        'fourth Blitz mark removes oldest');
    perform pg_temp.require(game->>'winner' = 'x', 'win evaluated after eviction');
    perform pg_temp.require(jsonb_array_length(public.gg_match_history()) = 1, 'one result saved');
    perform public.gg_rematch(code, 1);
    perform pg_temp.player(2);
    game := public.gg_rematch(code, 1);
    perform pg_temp.require(
        game->>'round_no' = '2' and game->>'turn' = 'o'
            and game->'o_moves' = '[]'::jsonb and game->'x_moves' = '[]'::jsonb,
        'rematch alternates starter and clears queues'
    );
    perform pg_temp.require(jsonb_array_length(public.gg_match_history()) = 1,
        'previous result survives rematch');
end;
$$;

reset role;
-- Move the deadline into the past without sleeping or trusting a browser clock.
update public."Games" set
    turn_deadline = clock_timestamp() - interval '1 second'
where room_code = current_setting('gg.test_code');
set local role authenticated;
select pg_temp.player(2);
select pg_temp.require(
    public.gg_make_move(
        current_setting('gg.test_code'), 8,
        (
            select version from public."Games"
            where room_code = current_setting('gg.test_code')
        ),
        gen_random_uuid()
    ) -> 'board' ->> 8 = '',
    'late move is not applied'
);
do $$
declare
    game jsonb := public.gg_get_room(current_setting('gg.test_code'));
begin
    perform pg_temp.require(game->>'turn' = 'x' and game->>'move_count' = '1',
        'deadline passes the turn exactly once');
end;
$$;

reset role;
update public."Games" set o_seen = clock_timestamp() - interval '31 seconds'
where room_code = current_setting('gg.test_code');
set local role authenticated;
select pg_temp.player(1);
do $$
declare
    game jsonb := public.gg_current_room();
begin
    perform pg_temp.require(
        game->>'winner' = 'x' and game->>'end_reason' = 'disconnect',
        'remaining connected player wins after grace period'
    );
end;
$$;
select pg_temp.require(
    jsonb_array_length(public.gg_match_history()) = 2,
    'rematch history is independent'
);

-- Four empty-board timeouts repeat the starting position for the third time.
select
    set_config(
        'gg.repeat',
        public.gg_create_room('Alice', 'blitz', 15) ->> 'room_code',
        true
    );
select pg_temp.player(2);
select public.gg_join_room(current_setting('gg.repeat'), 'Bob');
select public.gg_ready_room(current_setting('gg.repeat'));
select pg_temp.player(1);
select public.gg_ready_room(current_setting('gg.repeat'));
reset role;
do $$
declare
    code text := current_setting('gg.repeat');
    game jsonb;
begin
    for action in 1..4 loop
        update public."Games" set turn_deadline = clock_timestamp() - interval '1 second'
            where room_code = code;
        game := public.gg_get_room(code);
    end loop;
    perform pg_temp.require(
        game->>'end_reason' = 'repetition' and game->>'move_count' = '4',
        'third occurrence of a full position ends the round'
    );
end;
$$;

-- Exercise the action cap and winning-action priority at the boundary.
do $$
declare
    game public."Games";
    code text := current_setting('gg.repeat');
begin
    select * into game from public."Games" where room_code = code;
    game.end_reason := null;
    game.status := 'active';
    game.move_count := 99;
    game.state_counts := '{}'::jsonb;
    perform pg_temp.require(
        (public.gg_finish_action(game, clock_timestamp())).end_reason = 'action_limit',
        '100th action draws'
    );
    game.winner := 'x';
    perform pg_temp.require(
        (public.gg_finish_action(game, clock_timestamp())).end_reason = 'win',
        'winning move takes priority over action cap'
    );
end;
$$;
set local role authenticated;

-- A pending entry can cancel. Incompatible modes stay separate.
select pg_temp.require(
    (public.gg_quick_match('Alice', 'classic', false) ->> 'queued')::boolean,
    'first player waits'
);
select pg_temp.require(
    public.gg_current_room() ->> 'mode' = 'classic',
    'refresh sees a live queue lease'
);
select pg_temp.player(2);
select pg_temp.require(
    (public.gg_quick_match('Bob', 'blitz', false) ->> 'queued')::boolean,
    'different modes never pair'
);
select pg_temp.require(
    not (public.gg_quick_match('Bob', 'blitz', true) ->> 'queued')::boolean,
    'cancel removes waiting guest'
);
select pg_temp.player(3);
select
    set_config(
        'gg.paired',
        public.gg_quick_match('Casey', 'classic', false) ->> 'room_code',
        true
    );
select pg_temp.player(1);
select pg_temp.require(
    public.gg_quick_match('Alice', 'classic', true) ->> 'room_code'
    = current_setting('gg.paired'),
    'cancel after pairing returns the existing match'
);
select pg_temp.require(
    public.gg_current_room() ->> 'turn_seconds' = '0',
    'Classic Quick Match is untimed'
);
reset role;
update public."Games" set
    x_seen = clock_timestamp() - interval '31 seconds',
    o_seen = clock_timestamp() - interval '31 seconds'
where room_code = current_setting('gg.paired');
set local role authenticated;
select pg_temp.require(
    public.gg_get_room(current_setting('gg.paired')) ->> 'end_reason'
    = 'disconnect_both',
    'both disconnected means no winner'
);

-- A failed guest request consumes the same join allowance as a successful one.
select pg_temp.player(3);
do $$
begin
    for attempt in 1..9 loop
        perform pg_temp.require(
            public.gg_join_room('wrong', 'Casey')->>'error' = 'INVALID_ROOM_CODE',
            'invalid join receives a safe error'
        );
    end loop;
    perform pg_temp.require(
        public.gg_join_room('wrong', 'Casey')->>'error' = 'JOIN_LIMIT', 'failed attempts throttle'
    );
end;
$$;
reset role;
rollback;
