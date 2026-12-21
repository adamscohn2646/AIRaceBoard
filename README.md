# AI Race Board

A strategy board game about the AI industry, played on the classic 42-territory world map. It is a native SwiftUI app for macOS, iPhone and iPad, with a scenario editor and a Monte Carlo simulator.

- **Territory** is market share: future cash.
- **Armies** are cash on hand.
- **A whole continent** pays monopoly rent: bonus armies every turn.

The game design, the scenarios and the rules are in [docs/game-design.md](docs/game-design.md).

## What's in the app

| Area | What it does |
|---|---|
| Scenario library | Four built-in boards (three from the design conversation, plus the Anthropic IPO and credit crunch board), plus your own. Built-ins are read-only; saving an edited one makes a copy. Import and export as JSON. |
| Tracker view | Board, Standings, Continents, Dispositions and Strategies tabs in the style of the published images. Dispositions has three views: a distance graph (allies pulled together, enemies pushed apart, alliances shaded), one player in the middle with everyone else on rings from Allies to Enemies, and a matrix of every pair (lower-left triangle). Strategies places each player on a 3×3 grid of open or closed weights against their stance on regulatory capture, with the dice edge each square gives. Exports the PNGs (board, standings, six continents, the dispositions graph and matrix, and the strategies grid, when a scenario has them). |
| Play | Set each faction to human or computer (pass-and-play for several humans), with an aggression setting for computer players. Dispositions and strategies can each be switched off for a game. A strategy edge shows as "+1 edge" beside the dice. Classic turns: reinforce, attack with dice (Roll or Blitz), move in, one fortify move, and cards. Autosaves after every action and turn. |
| Simulate | Plays N all-computer games across every core. Charts win share (outright wins vs. leading at the round cap), mean territories and armies by round, game length, eliminations, and how often each player held each continent's monopoly. Exports CSV and a chart image. Seeded and repeatable. Dispositions and strategies can each run On or Off, and either one can be Compared: the same games and seeds with that feature on and then off, with win share side by side and the change per player. The strategy edge can be overridden for a run. |
| Editor | Select, Move (drag territories and continent labels), Borders (tap two territories to add or remove a border), Add (tap empty space). An inspector edits every field of territories, players (including each player's disposition toward every other: Allies, Partners, Competitors or Enemies; and its strategy: weights and regulation), continents, the scenario, the strategy edge, and how the game ends. Includes Undo, Save, Discard, and a Check pane that validates the board. |

## Build and run

Requires Xcode 26 or later (built with Xcode 27.3, Swift 6). macOS 15+ and iOS/iPadOS 18+.

```bash
open AIRaceBoard.xcodeproj
```

From the command line:

```bash
xcodebuild -project AIRaceBoard.xcodeproj -scheme AIRaceBoard -destination 'platform=macOS' build
```

```bash
xcodebuild -project AIRaceBoard.xcodeproj -scheme AIRaceBoard -destination 'generic/platform=iOS Simulator' build
```

To run on a physical iPhone or iPad, set your team under Signing & Capabilities.

## Tests

```bash
cd AIRaceKit && swift test
```

There are 97 tests:
- **Core (76):** scenario data checked against the PDF's standings, the classic map shape, every rule (reinforcements, continent bonus, dice, ties to the defender, conquest and the minimum move, elimination and card transfer, the trade schedule, set rules, forced trades after an elimination, reshuffling an empty deck, fortify paths, the territory goal, the round limit, neutrals, moving through allied land), dispositions (computer players spare allies, keep partners as a last resort, prefer enemies, and still finish games; older files without dispositions still load; alliance groups, the matrix order and the distance layout; dispositions off plays the same board with every pair Competitors, and the on/off comparison CSV), whole computer games on every scenario, deterministic seeding, simulation statistics and exact round caps, editor operations and validation, save/load, and regressions from code review: invalid or malicious scenarios (duplicate ids, negative bonuses, zero size, path-like ids, no players) are reported or refused instead of crashing, hanging or writing outside the scenarios folder; allies fight once only allies and neutrals are left; player labels stay unique when short names clash. Strategies: points per position, the agreed placements, older files loading as neutral, the edge raising the top die and shifting the odds, no extra dice draws when no edge applies, the computer weighing edges, on/off and edge override in simulation, and edge validation.
- **UI layer (21):** the game controller driven by taps, the computer playing a game to the end, a stopped computer turn never saving or restarting, card trading, image and JSON export, the disposition views (the export image, rings for every player, and a matrix that draws only the lower-left triangle, the strategies grid and its export image, and the on/off comparisons; views survive a board with no players, a stale player selection, and any board size), rendering invalid boards, and the library's duplicate, import and delete with built-in protection. Tests use temporary folders and never touch your saved game.

## Layout

```
AIRaceBoard.xcodeproj      one multiplatform app target (macOS + iOS)
App/                       @main entry and asset catalog (icon, accent)
AIRaceKit/                 Swift package: all code lives here
  Sources/AIRaceCore/      no UI: model, rules engine, computer player, simulator, storage
    Resources/*.json       the four built-in scenarios
  Sources/AIRaceUI/        SwiftUI, shared by every platform
  Tests/
docs/game-design.md        rules and scenario decisions
```

`AIRaceCore` has no UI dependency, so the engine and simulator can be reused from a command-line tool or a server.

Scenarios are plain JSON (see `AIRaceKit/Sources/AIRaceCore/Resources/cash.json`). Updating the board after news is a data edit, done in the app's editor or by hand.
