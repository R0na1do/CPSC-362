"""Styles for the Graffiti Grid game screens."""

PAGE_CSS = """
body {
    min-height: 100vh;
    background:
        radial-gradient(ellipse at 12% 5%, rgba(231, 30, 145, .22), transparent 34rem),
        radial-gradient(ellipse at 88% 82%, rgba(0, 200, 255, .17), transparent 34rem),
        repeating-linear-gradient(
            0deg, transparent 0 47px, rgba(255,255,255,.025) 48px
        ),
        repeating-linear-gradient(
            90deg, transparent 0 47px, rgba(255,255,255,.025) 48px
        ),
        #08090d;
    color: #f8fafc;
    font-family: Inter, ui-sans-serif, system-ui, sans-serif;
}

.arcade-shell {
    display: grid;
    grid-template-columns: 220px minmax(0, 1fr);
    align-items: start;
    gap: 24px;
    width: 100%;
    max-width: 1140px;
    margin: 0 auto;
    padding: 16px;
}

.arcade-header, .screen-content {
    width: 100%;
    min-width: 0;
    gap: 12px;
}

.menu-grid, .player-names {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 16px;
    width: 100%;
}

.menu-grid { grid-template-columns: 1fr; gap: 12px; }
.menu-card { padding: 16px; gap: 10px; }
.mode-card.room-card { border-left-color: #ffe14a; }

.match-layout {
    display: grid;
    grid-template-columns: minmax(0, 1fr) 210px;
    gap: 20px;
    align-items: start;
    width: 100%;
}

.match-board-area, .match-controls {
    width: 100%;
    min-width: 0;
    align-items: center;
    gap: 12px;
}

.color-picker {
    display: grid;
    grid-template-columns: repeat(6, minmax(0, 1fr));
    gap: 8px;
    width: 100%;
}

.color-picker > :first-child {
    grid-column: 1 / -1;
}

.arcade-shell .q-btn {
    min-height: 44px;
}

.guest-panel {
    padding: 16px;
    font-size: 13px;
}

.brand-art {
    width: 100%;
    max-height: 135px;
    object-fit: contain;
    filter: drop-shadow(0 0 28px rgba(0, 217, 255, .14));
}

.arcade-kicker {
    color: #cbd5e1;
    font-size: 11px;
    font-weight: 900;
    letter-spacing: .28em;
    text-transform: uppercase;
}

.graffiti-heading {
    font-family: Impact, "Arial Black", sans-serif;
    font-size: clamp(26px, 4vw, 36px);
    font-weight: 900;
    font-style: italic;
    letter-spacing: .04em;
    color: #ffe14a;
    text-shadow: 3px 3px #f12e9b, 6px 6px #11131a;
    text-align: center;
    text-transform: uppercase;
}

.arcade-panel {
    width: 100%;
    padding: 18px;
    border: 1px solid rgba(255, 255, 255, .18);
    border-radius: 16px;
    background: linear-gradient(145deg, rgba(24, 27, 38, .97), rgba(10, 12, 18, .98));
    box-shadow: 0 20px 70px rgba(0, 0, 0, .42), inset 0 1px rgba(255,255,255,.08);
}

.mode-card {
    border-left: 4px solid #20dfff;
}

.mode-card.blitz-card {
    border-left-color: #ff35a8;
}

.game-board {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 9px;
    width: 100%;
    max-width: min(400px, calc(100dvh - 180px));
    margin: 0 auto;
    padding: 10px;
    border: 3px solid rgba(255,255,255,.82);
    border-radius: 13px;
    background: #101117;
    box-shadow: 0 0 0 4px rgba(241, 46, 155, .24), 0 0 32px rgba(32, 223, 255, .14);
}

.game-cell {
    width: 100%;
    aspect-ratio: 1;
    min-width: 0;
    font-family: Impact, "Arial Black", sans-serif;
    font-size: clamp(42px, 10vw, 76px);
    font-weight: 900;
    line-height: 1;
    padding: 0;
    align-items: center;
    justify-content: center;
    border: 1px solid rgba(255,255,255,.17);
    border-radius: 7px;
    background: linear-gradient(145deg, rgba(37, 39, 50, .7), rgba(12, 13, 18, .86));
    transition: transform 140ms ease, background 140ms ease, box-shadow 140ms ease;
}

.game-cell:not([disabled]):hover {
    transform: scale(.96) rotate(-1deg);
    background: rgba(255,255,255,.09);
    box-shadow: inset 0 0 16px rgba(255,255,255,.08);
}

.game-cell[disabled] {
    opacity: 1 !important;
}

.online-board { max-width: clamp(200px, calc(100dvh - 330px), 320px); }
.room-message:empty { display: none; }
.online-player-names {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 12px;
    width: 100%;
}

.mark-pink { color: #ff35a8 !important; text-shadow: 0 0 20px rgba(255,53,168,.65); }
.mark-cyan { color: #20dfff !important; text-shadow: 0 0 20px rgba(32,223,255,.65); }
.mark-lime { color: #b9ff3b !important; text-shadow: 0 0 20px rgba(185,255,59,.62); }
.mark-yellow { color: #ffe14a !important; text-shadow: 0 0 20px rgba(255,225,74,.62); }
.mark-violet { color: #b477ff !important; text-shadow: 0 0 20px rgba(180,119,255,.62); }
.mark-orange { color: #ff8a35 !important; text-shadow: 0 0 20px rgba(255,138,53,.62); }

.player-badge {
    min-width: 0;
    padding: 10px 14px;
    border: 1px solid currentColor;
    border-radius: 10px;
    background: rgba(255,255,255,.045);
    font-weight: 900;
    box-shadow: 0 0 18px currentColor;
}

.timer-panel {
    width: min(100%, 470px);
    border: 1px solid rgba(255,255,255,.18);
    border-radius: 14px;
    background: rgba(8, 9, 14, .8);
    padding: 14px 18px;
}

.timer-number {
    font-family: "SFMono-Regular", Consolas, monospace;
    font-size: clamp(32px, 8vw, 48px);
    font-weight: 900;
    line-height: 1;
    color: #f8fafc;
    text-shadow: 0 0 18px currentColor;
}

.timer-urgent {
    color: #ff4b6e !important;
    animation: clock-pulse .55s ease-in-out infinite alternate;
}

.timer-track {
    height: 8px;
    width: 100%;
    overflow: hidden;
    border-radius: 99px;
    background: rgba(255,255,255,.12);
}

.timer-fill {
    height: 100%;
    border-radius: inherit;
    transition: width 180ms linear, background-color 180ms ease;
}

.color-chip {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    border: 1px solid rgba(255,255,255,.16);
    border-radius: 9px;
    padding: 9px 12px;
    background: rgba(255,255,255,.04);
}

.color-swatch {
    min-width: 0;
    min-height: 44px;
    border: 2px solid rgba(255,255,255,.2);
    border-radius: 9px;
    font-size: 12px;
    font-weight: 900;
    text-transform: uppercase;
    transition: transform 120ms ease, box-shadow 120ms ease;
}

.color-swatch:hover { transform: translateY(-2px); }
.color-swatch-selected { outline: 3px solid #fff; outline-offset: 2px; }

.winning-cell {
    border-color: #facc15;
    background: #3c3415;
}

.oldest-piece {
    outline: 3px dashed #ffe14a;
    outline-offset: -6px;
    box-shadow: inset 0 0 18px rgba(255, 225, 74, .24), 0 0 12px rgba(255,225,74,.22);
}

.victory-icon {
    font-size: 72px;
    animation: trophy-arrive 400ms ease-out;
}

@keyframes trophy-arrive {
    from { transform: scale(0.7); opacity: 0; }
    to { transform: scale(1); opacity: 1; }
}

@keyframes clock-pulse {
    from { transform: scale(1); }
    to { transform: scale(1.08); }
}

@media (max-width: 900px) {
    .nicegui-content { padding: 8px; }
    .arcade-shell { grid-template-columns: 1fr; gap: 12px; padding: 0; }
    .arcade-header {
        display: grid;
        grid-template-columns: 120px minmax(0, 1fr);
        align-items: center;
        gap: 12px;
    }
    .arcade-header > .arcade-kicker { display: none; }
    .brand-art { max-height: 90px; }
    .guest-panel { padding: 10px; }
    .match-layout { grid-template-columns: minmax(0, 1fr) 190px; }
}

@media (max-width: 600px) {
    .arcade-shell { padding-bottom: env(safe-area-inset-bottom, 0px); }
    .menu-grid, .match-layout, .player-names { grid-template-columns: 1fr; }
    .menu-grid, .match-layout { gap: 12px; }
    .arcade-panel { padding: 14px; }
    .guest-panel { padding: 10px; }
    .game-board { max-width: min(360px, calc(100dvh - 360px)); }
    .game-board { gap: 6px; padding: 7px; }
    .game-cell { font-size: clamp(28px, 9vw, 48px); min-height: 44px; }
    .game-board.online-board { max-width: clamp(180px, calc(100dvh - 420px), 280px); }
    .online-controls {
        display: grid;
        grid-template-columns: repeat(2, minmax(0, 1fr));
        gap: 8px;
    }
    .online-note { grid-column: 1 / -1; }
    .match-board-area .graffiti-heading { font-size: 22px; line-height: 1.3; }
    .player-badge { padding: 8px; font-size: 12px; }
    .timer-panel { padding: 8px 12px; }
    .timer-number { font-size: 28px; }
    .victory-icon { font-size: 40px; }
}

.removed-online-cell {
    animation: online-piece-removed .45s ease-out;
}
@keyframes online-piece-removed {
    from { box-shadow: inset 0 0 1rem #ff35a8; }
    to { box-shadow: none; }
}
@media (prefers-reduced-motion: reduce) {
    *, *::before, *::after {
        animation-duration: .01ms !important;
        transition-duration: .01ms !important;
    }
}
"""
