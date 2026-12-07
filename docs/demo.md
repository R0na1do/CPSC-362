# Graffiti Grid presentation walkthrough

## Before class

- Open the browser and start the app from the presentation branch.
- Test the team Supabase project with two different guest profiles. Keep the app
  open in both windows.
- Use short names such as Alice and Bob so the audience can follow each player's
  turn.
- Keep the same-screen Blitz demo ready if the classroom network or hosted
  database is unavailable.

## Demo script

| Time      | Show                                                                           | Say                                                                                                                                                    |
| --------- | ------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 0:00–0:30 | Main menu                                                                      | “Graffiti Grid is our browser-based Tic-Tac-Toe game. You can play locally or online, and we added Blitz to change how long pieces stay on the board.” |
| 0:30–1:15 | Create a private Blitz room, share its code, and click Ready from both windows | “The room code lets a friend find the lobby. Supabase assigns the authenticated guests to X and O. The match starts after both players are ready.”     |
| 1:15–2:15 | Place the marks and show the dashed outline before X's fourth move             | “Blitz keeps three marks per player. On the fourth placement, your oldest mark disappears before the game checks for three in a row.”                  |
| 2:15–3:00 | Refresh Bob's window partway through the game, then finish the sequence        | “The page restores Bob's guest session and fetches the existing board. The database still owns the board and timer.”                                   |
| 3:00–3:45 | Show the win and vote for a rematch from both sides                            | “Both browsers get the confirmed result. A rematch clears the board and switches who goes first.”                                                      |
| 3:45–4:15 | Show Match History or Quick Match                                              | “The result is saved per room and round. Quick Match uses mode-specific queues and assigns players inside one database transaction.”                   |

Use this sequence to show a Blitz win where a mark disappears. Count board cells
1 through 9 from left to right, top to bottom.

| Turn | Player | Cell |
| ---- | ------ | ---- |
| 1    | X      | 1    |
| 2    | O      | 2    |
| 3    | X      | 3    |
| 4    | O      | 4    |
| 5    | X      | 5    |
| 6    | O      | 6    |
| 7    | X      | 7    |

On turn 7, X's mark in cell 1 disappears. Cells 3, 5, and 7 highlight. You can
refresh O after turn 2 while X is thinking. Use a 60-second private timer for a
narrated demo, or choose Off while rehearsing the move sequence.

## Explain the implementation

- **Frontend.** NiceGUI builds the screens and sends the square the player
  selected. The UI renders the latest confirmed board and disables unavailable
  moves.
- **Backend.** Python adapts UI actions to Supabase calls. PostgreSQL locks the
  match, verifies the guest's seat and turn, applies the rule, and returns the
  updated board.
- **Blitz.** Each player has a queue of placed squares. The first entry is the
  oldest. The backend removes that entry before it checks the winning lines.
- **Testing.** The Python tests exercise local rules and request validation. The
  SQL tests exercise game rules and authorization with test guests. Report
  hosted verification only after running the live checklist.

If asked about a duplicate click, explain that the database compares the
submitted version with the current version and remembers the latest request ID
for each seat. If asked about simultaneous joins, explain that the first
transaction locks and claims the seat, and the next transaction sees it already
filled.
