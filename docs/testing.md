# Graffiti Grid setup and verification

## Upgrade the team database

The prior team notes record that `rooms.sql` and `online_classic.sql` were
applied. Verify the target project and schema before applying this upgrade. The
release migration supports existing five-digit and eight-character room codes
and generates five-digit codes for new rooms, so it also works when
`five_digit_codes.sql` has yet to be applied.

In the team's Supabase SQL Editor, check the current schema with this read-only
query:

```sql
select
    to_regclass('public."Games"') as games_table,
    to_regprocedure('public.gg_locked_room(text)') as prior_room_helper,
    to_regprocedure('public.gg_make_move(text,integer,integer,uuid)') as prior_move_rpc,
    to_regprocedure('public.gg_quick_match(text,text,boolean)') as release_queue_rpc;

select policyname, roles, cmd
from pg_policies
where schemaname = 'public' and tablename = 'Games';
```

Before the upgrade, the first three entries should be present. The earlier
migration installs the `games_participant_read` policy. Investigate unexpected
write or broad read policies before applying changes. If `release_queue_rpc`
already exists, inspect the team's migration history before rerunning any
scripts.

1. Verify the migration against a development copy of the project. Coordinate
   the upgrade with the team between play sessions so the room table can be
   altered without interrupting a demo.
2. Run all of [`supabase/release.sql`](../supabase/release.sql) once in the
   selected project. It runs in a transaction and keeps existing game rows. It
   adds new room fields, installs the queue and result tables, and preserves the
   latest completed result already present in an older room row. Rounds
   overwritten by older rematches cannot be reconstructed from that row.
3. Run the preflight query again and confirm the release queue function is
   present. Verify the configuration in
   [Readme](../README.md#connect-the-teams-supabase-project) and run the
   two-browser checklist below.
4. Leave the previous migration files as historical setup. For an existing
   Classic setup, apply only `release.sql`.

A prototype with no scheduling service resolves deadlines and disconnects on the
next room request. When both browsers are gone, the next authorized request
records the outcome. By design, a guest must refresh in the same browser tab and
profile to restore its saved credentials. Anonymous sign-in volume is subject to
the team's Supabase Auth rate limits. The database counts ten join attempts per
guest per minute, including invalid guesses, and throttles repeated matchmaking
scans from the same queue entry. Supabase's
[anonymous sign-in documentation](https://supabase.com/docs/guides/auth/auth-anonymous)
explains the provider-side limits and CAPTCHA options.

## Run automated tests

From the repository root using Python 3.12:

```bash
python -B -m unittest discover -v
```

The suites use no hosted credentials. The database tests use SQL fixtures
against a **disposable PostgreSQL database**. With `psql` available and a fresh
local database named `graffiti_grid_test`:

```bash
psql -X -v ON_ERROR_STOP=1 -d graffiti_grid_test \
  -f tests/database_fixture.sql \
  -f supabase/rooms.sql \
  -f supabase/online_classic.sql \
  -f supabase/five_digit_codes.sql \
  -f tests/rooms.sql \
  -f supabase/release.sql \
  -f tests/release.sql
```

The fixture recreates the minimum baseline schema for repeatable tests. Keep it
out of the hosted project. The Classic suite runs against the earlier migration
contract, and the release suite runs after the upgrade. The tests cover seat
restrictions, read/write permissions, winning lines, Classic draws, Blitz
eviction, duplicate commands, deadlines, match recovery, rematches, queue
cancellation, mode compatibility, history, and join limits.

## Two-browser acceptance checklist

| Check                 | Action                                                                                                   | Expected                                                                                      |
| --------------------- | -------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| Seats and readiness   | Create a room, join from the second browser, and click Ready on each. Try joining from a third identity. | Two seats, start after both confirmations, third identity cannot join.                        |
| Match synchronization | Place one X and one O from different browsers.                                                           | Both boards show each move, occupied cells are disabled, and only the active player can move. |
| Blitz eviction        | Play cells 1, 2, 3, 4, 5, 6, then 7 using row-major numbering.                                           | X's oldest mark disappears, and X wins with cells 3, 5, 7.                                    |
| Timer                 | Create a 15-second room and wait through its first deadline.                                             | Turn changes once and the board stays the same.                                               |
| Recovery              | Refresh one player before 30 seconds elapse.                                                             | Same account, seat, room, board, and remaining server time.                                   |
| Disconnect            | Close one browser while the other stays in the match.                                                    | The remaining player wins after the grace period if the round is still active.                |
| Rematch and history   | Complete a normal round, vote from both browsers, then leave and open history.                           | The starter alternates and the prior result remains visible exactly once.                     |
| Quick Match           | Queue both users in the same mode. Repeat with different modes and cancel.                               | Same-mode players pair, different modes wait, and cancellation clears a waiting entry.        |
| Mobile width          | Open the menus and board at phone width.                                                                 | Main controls and all nine board cells fit the viewport.                                      |

For the live check, record which Git commit, browsers, and Supabase project were
used. If the hosted database is inaccessible, report local and disposable
database results separately from hosted verification.
