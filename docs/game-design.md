# Game design

The board comes from the "AI Race Board" design conversation (12 November to 20 December 2026). This file records the final decisions the app implements. Where the conversation left something open, the app's choice is marked **(judgment call)**.

## The metaphor

| Board | Meaning |
|---|---|
| Territory | Market share: a claim on future cash. |
| Armies | Cash on hand: what a player can spend now to take territory. In the first scenario, local strength instead. |
| Continent bonus | Monopoly rent for holding a whole market. |
| Neutral | A chokepoint everyone passes through and nobody commands (TSMC fabrication, Broadcom custom silicon). Neutrals defend but never take turns. |

| Continent | Market | Bonus |
|---|---|---|
| North America | Chips | 5 |
| Europe | Enterprise and API models | 5 |
| Asia | Consumer models | 7 |
| South America | Real-world AI | 2 |
| Africa | Open weights | 3 |
| Australia | Space: launch and orbital compute | 2 |

The bonuses are classic Risk values. Each scenario can change them in the editor.

## Scenarios

All four use the original 42 territories, their names, and the 83 classic borders, including the Alaska–Kamchatka wrap and the Brazil–North Africa crossing.

1. **Local strength (first draft).** The first board, with armies on a 1 to 5 judgment of strength per square. Its state is after the conversation's edits: Tesla on Peru and Argentina, Waymo on Venezuela, China on Brazil, Musk holding all of Australia, and two Asian squares moved from Google to Anthropic (India 3 and Irkutsk 2). Waymo is its own gray player.
2. **Cash on hand (16 November 2026).** Armies are scaled to cash with Google at 30. It matches the published board and standings images square for square, and a unit test checks every player's totals against the image.
3. **Amazon enters with Ergo (December 2026).** The cash board with the Hyperscalers split. **(judgment call)** Microsoft keeps Quebec and its 9 armies, because the 9 came from Microsoft's cash alone. Amazon's open-weight Ergo goes after enterprise through AWS and takes Western Europe from Anthropic. You said the target is Europe; the conversation listed "Amazon takes one European square" as an option. Amazon's 6 armies are a placeholder, since its cash figure was never pulled. Change any of these in the editor.
4. **Anthropic IPO and credit crunch (20 December 2026).** Armies are the latest cash on hand, Google at 30. Cash raised after the last balance sheet counts (Anthropic's IPO proceeds and private placement, Amazon's $13B convertible, Microsoft's $25B bond sale); the debt itself doesn't. OpenAI uses the $130B reported after its round fell short. The credit crunch doesn't move any stack directly; it closes the borrowing route for refilling them. Hyperscalers is gone. Tesla (Peru, Argentina) and SpaceX with xAI (Siam and Australia) are separate players. Microsoft holds Quebec and takes Western Europe from Anthropic; Amazon's Ergo takes North Africa from China; Google's Gemini 4 and Antigravity take Kamchatka from OpenAI. TSMC and Broadcom are separate neutral players so they can have different dispositions; the preview image shows them on one combined row. This is the first scenario with dispositions: the pairs you set; TSMC as a Partner of every player and Broadcom of every player but Nvidia; and the pairs proposed from research that you confirmed: Anthropic Partners with Amazon, Google and Microsoft; OpenAI Partners with Amazon and Nvidia; Nvidia Partners with Microsoft, Meta and SpaceX; China and Anthropic Enemies. Tesla–OpenAI, Google–Nvidia, Amazon–Nvidia and Microsoft–Amazon stay Competitors.

## Dispositions

Every pair of players is Allies, Partners, Competitors or Enemies. Competitors is the default, so a scenario lists only the exceptions. Edit them per player in the editor. The tracker's Dispositions tab shows them three ways: a distance graph (a stress layout where Allies sit 1 apart, Partners 2.6, Competitors 4.2 and Enemies 6, with each alliance shaded), one player in the middle with everyone else on rings from Allies to Enemies (tap a player in the graph to open it), and a matrix of every pair, lower-left triangle only, with alliances side by side.
- **Allies:** computer players never attack each other. Anyone may move armies through an ally's land when fortifying, including human players. **(judgment call)** When nothing but allies (and neutrals) is left on the board, the alliance breaks down and they fight; otherwise the game would never end.
- **Partners:** computer players attack each other only when they have no acceptable attack on anyone else.
- **Competitors:** normal targeting.
- **Enemies:** computer players weight an enemy target 1.5 times, so they prefer it when the odds are similar but not when they are much worse.

Dispositions steer computer players only; a human player can attack anyone.

To measure what dispositions do, switch them off: a new game has a "Use dispositions" option, and the simulator runs On, Off or Compare. Off is the same board with every pair Competitors, so there are no alliances and armies move only through their own land. Compare plays the same games with the same seeds both ways and shows each player's win share on and off, and the change.

## Strategies

Each player has two strategy settings:
- **Weights:** Closed, Mixed or Open.
- **Regulation:** Seeks capture, Limited or Fights capture.

Closed weights and Seeks capture each give one defense point. Open weights and Fights capture each give one attack point. Mixed and Limited give nothing, and neutrals have no strategy. Each point is a chance, the scenario's strategy edge (15% by default), to add 1 to that side's top die on a roll, up to 6. A defense point counts only when that player is attacked, and an attack point only when it attacks.

At a 15% edge, against 3 attacking dice and 2 defending dice, two attack points improve the attacker's loss ratio by about 7% and two defense points worsen it by about 11%. Defense is worth more because ties already go to the defender. With no points in play, or the edge at 0, the dice draw exactly as in classic play.

Placements in the Anthropic IPO scenario:

| Player | Weights | Regulation | Attack | Defense |
|---|---|---|---|---|
| Anthropic, OpenAI, Waymo | Closed | Seeks capture | – | +2 |
| SpaceX (incl. xAI), Tesla | Closed | Limited | – | +1 |
| Microsoft | Mixed | Seeks capture | – | +1 |
| Google, Meta | Mixed | Limited | – | – |
| Amazon | Open | Limited | +1 | – |
| Nvidia, China | Open | Fights capture | +2 | – |

The other scenarios use the same positions for the same players. Musk (Tesla, SpaceX, xAI) is Closed and Limited, like SpaceX and Tesla. Hyperscalers, which combines Microsoft and Amazon, has no strategy.

The tracker's Strategies tab places every player on the 3×3 grid. Edit placements per player and the edge under Scenario in the editor. A new game has a "Use strategies" option, and the simulator runs strategies On, Off or Compare and can override the edge from 0% to 50%. Compare one feature at a time: dispositions or strategies.

## Rules (classic Risk with the metaphor)

- **Turn order:** the scenario's player order, or shuffled. Factions with no territory, and neutrals, are skipped.
- **Reinforce:** the larger of 3 and territories ÷ 3, plus the bonus for every continent you hold entirely. Place them on your own territories.
- **Cards:** you draw one card at the end of any turn in which you took a territory. Each territory's card is Talent, Compute or Training Data, and there are two Breakthrough wilds. A set is three of a kind, one of each, or any two plus a Breakthrough. Sets pay 4, 6, 8, 10, 12, 15, then 5 more each time. You get +2 armies on one of your territories named on a traded card. With five or more cards you must trade before placing.
- **Attack:** from a territory with at least 2 armies into an adjacent enemy. The attacker rolls 1–3 dice (always leaving one army behind) and the defender rolls up to 2. The highest dice are compared pairwise, and ties go to the defender. Blitz repeats the roll until the target falls or the attacker is down to one army. You may attack as many times as you like.
- **Move in:** after a capture, move at least as many armies as dice rolled, and at most all but one.
- **Elimination:** you take the eliminated player's cards. Holding six or more after that forces immediate trades.
- **Fortify:** one move per turn between two of your territories connected through your own or your allies' territory. This is the modern path rule; the original Risk rule was adjacent only.
- **Winning:** be the last non-neutral player standing, or reach the scenario's territory goal, if set. If a round limit is set, the leader by territories, then armies, wins at the end of that round.
- **Brands:** labels such as "xAI" on Siam or "Tesla" on Peru show only while the original holder keeps the square.

## Computer player

Each move is a heuristic: one step at a time, so the UI can animate it.
- **Reinforce:** stack the border square with the best mix of a valuable target and enemy pressure.
- **Attack:** go after the square with the best ratio of armies to defenders, weighted by how close it brings you to a whole continent, whether it breaks a rival's monopoly, and whether it finishes off a weak player (neutrals don't count: they hold no cards).
- **Dispositions:** allies are left alone, partners are a last resort, and enemies are preferred (see Dispositions).
- **Strategies:** the odds it needs before attacking are scaled by about 0.3 × edge per point of the attacker's attack points minus the defender's defense points, so it presses with an attack edge and avoids well-defended players.
- **Aggression** runs from 0 (cautious) to 1 (aggressive) and lowers the odds the player needs before attacking.
- **Cards:** trade when holding four or more, preferring a set that earns the +2 territory bonus.
- **Move in:** move everything forward unless the square you left is still threatened.
- **Fortify:** move the largest interior stack to the most pressured border.

## Monte Carlo

Each game uses seed + index, so any run reproduces exactly on any platform. Games still running at the end of the round cap are scored for the leader and counted separately as cap leads. Statistics:
- win share
- elimination rate
- game length histogram
- mean territories and armies at the end of each round (round 0 is the starting board), with each finished game's final state carried forward
- share of all rounds in which each player held each continent's monopoly
- with Compare: win share with dispositions or strategies on and off, from the same seeds

## Not built

The conversation raised two ideas you didn't pick in the setup questions: a cash reserve track off the board, and a hyperscaler rule letting a hyperscaler attack any square whose model it hosts. The editor can still draw any extra border, such as a "cloud channel" from Quebec to Europe.
