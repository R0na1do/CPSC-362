# Graffiti Grid

Graffiti Grid is a CPSC 362 browser game by Mohammed Khalaf, Ron, and Ivan. Play
Classic or Blitz on one screen, invite a friend to a private room, or use Quick
Match to find a player in the same mode.

| Mode    | How it works                                                                                                   | Default timer |
| ------- | -------------------------------------------------------------------------------------------------------------- | ------------- |
| Classic | Alternate placing X and O. Three in a row wins. A full board without a winner is a draw.                       | Off           |
| Blitz   | Each player keeps three marks. A fourth placement removes that player's oldest mark before checking for a win. | 30 seconds    |

Private online rooms support **Off, 15, 30, or 60 seconds** per turn. A timeout
passes the turn without placing or removing a piece. Online rounds also draw on
the third occurrence of the same board, next player, and piece order, or after
100 actions. Placements and timeouts both count as actions. A winning move takes
priority.

## Project overview

- **Local play:** Classic and Blitz run without an account or database.
- **Online play:** Guest authentication, private rooms, Quick Match, timers,
  recovery, rematches, and recent match history.
- **Architecture:** NiceGUI handles the interface, Python handles local rules
  and RPC requests, and PostgreSQL enforces online game rules.
- **Hosting:** GitHub stores the source; Supabase hosts the online data and
  authentication. The NiceGUI server runs locally.

## Run locally

Use Python 3.12 and open a terminal in this repository.

**macOS or Linux**

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python main.py
```

**Windows PowerShell**

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe main.py
```

Open [http://127.0.0.1:8080](http://127.0.0.1:8080). Choose **Play Classic** or
**Play Blitz**, enter names, and start. These modes work without a Supabase
account or connection.

## Connect the team's Supabase project

The shared backend is the CPSC-362 project in the MightyMoFan1 Supabase
organization.

All team members must use this same Supabase project URL and publishable key.
Each developer generates their own local storage secret.

Never commit private environment files, database passwords, or secret API keys.

The team database uses the existing `public."Games"` table. Follow the
[migration and verification steps](docs/testing.md#upgrade-the-team-database)
before starting this version for online play.

1. Copy `.env.example` to `.env`.
2. Set `SUPABASE_URL` to the team's HTTPS project URL and
   `SUPABASE_PUBLISHABLE_KEY` to its publishable key.
3. Set `NICEGUI_STORAGE_SECRET` to a stable random value so the app can read the
   same signed session cookie after a restart. Generate one locally with
   `python -c "import secrets; print(secrets.token_urlsafe(32))"`.
4. Confirm anonymous sign-in is enabled and run `python main.py`. Keep the
   private `.env` file outside Git and use the publishable key for this app.

Each computer can run its own copy of the app with the same Supabase project
settings. For a one-computer online demo, use separate browser profiles or a
normal window and a private window.

## Play online

1. Select **Sign In as Guest** and **Play Online**.
2. For a private room, choose a mode and timer and select **Create Room**. Send
   the five-digit code to your friend. They enter it and select **Join Room**.
   Both select **Ready**.
3. For Quick Match, select a mode and **Quick Match**. The server pairs players
   by mode. **Cancel Search** clears a waiting entry. If the match has already
   been assigned, the app opens it.
4. The board shows your seat, the current turn, winning cells, and time
   remaining when enabled. In Blitz, the dashed outline identifies the mark that
   will disappear on that player's next valid placement.
5. Refresh the same tab to restore the guest and last room. The online timer
   continues during the 30-second reconnect window.
6. After a regular finish, both players can select **Rematch** to start a fresh
   board with the other player going first. **Leave Room** closes the rematch
   option and forfeits a round that is still active. Open **Match History** from
   the lobby to see up to 25 recent rounds you played.

## How the code works

| File                   | Responsibility                                                                       |
| ---------------------- | ------------------------------------------------------------------------------------ |
| `main.py`              | Loads local configuration, serves the artwork, and starts NiceGUI.                   |
| `game_screen.py`       | Renders menus, local matches, online setup, boards, clock, and history.              |
| `game_engine.py`       | Runs local Classic and Blitz rules independently of the UI.                          |
| `guest_auth.py`        | Creates one Supabase client per guest and restores that guest on refresh.            |
| `rooms.py`             | Validates input, calls authenticated database functions, and returns safe errors.    |
| `supabase/release.sql` | Upgrades private rooms and adds timers, Blitz, queue pairing, recovery, and history. |
| `tests/`               | Runs game-rule, RPC-adapter, and database regressions.                               |

Online moves include a room code, square, board version, and request ID.
Supabase identifies the caller from the session, locks the room row, validates
the move against the authoritative board and clock, and returns the new state.
Each browser polls once per second for confirmed updates. Queue operations use a
shared transaction lock so a guest cannot be paired twice or claim a second
seat. Result history is written in the same transaction as round completion.

## Verification and presentation

GitHub Actions runs Python unit tests and disposable PostgreSQL regression
tests. The lint workflow checks code style, duplication, SQL, and dependencies.
Historical migrations and their baseline SQL regression suite are excluded from
duplication detection because they preserve earlier schema versions; the active
release migration and application remain checked. Hosted acceptance testing is
separate from automated tests.

- [Testing and database setup](docs/testing.md)
- [Presentation walkthrough and speaker notes](docs/demo.md)
- Run the Python tests with `python -B -m unittest discover -v`.

This is a classroom release. Online production hosting is outside the current
setup. If the team's Supabase project requires CAPTCHA for anonymous sign-in,
keep it enabled. The current guest screen has no CAPTCHA widget. Use same-screen
play for a demo while that integration is pending.

## Live acceptance testing

Testing was completed on December 7, 2026, using the team's shared Supabase
project and independent Chrome browser sessions.

| Feature tested            | Result |
| ------------------------- | ------ |
| Guest authentication      | Passed |
| Private multiplayer rooms | Passed |
| Online Classic            | Passed |
| Winning detection         | Passed |
| Rematch                   | Passed |
| Session recovery          | Passed |
| Match history             | Passed |
| Local Blitz               | Passed |
| Online Blitz              | Passed |
| Turn expiration           | Passed |
| Quick Match               | Passed |
| Disconnect handling       | Passed |

All 50 Python unit tests also passed locally. The application runs locally while
Supabase hosts authentication and multiplayer data.
