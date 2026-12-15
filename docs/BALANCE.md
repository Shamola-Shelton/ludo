# Balance report (ruleset 1.6.0, targets 100 / 140)

The tables below were measured with ruleset 1.5.0 or earlier, when the duel target was 110, unless
they say otherwise. The 4-player rules did not change in 1.6.0.

Produced with `client/tools/tune_sim.gd`: bot-vs-bot matches using the crown-aware bot, with
the same dice seeds for every variant. Bots are not people, so treat these numbers as a
check for broken rules, not a final verdict; confirm in playtests.

## Does skill matter? (ruleset 1.5.0)

13,800 matches between players of different strength, with `server/cloudflare/tools/skill_sim.mjs`
(the server's copy of the rules). "Beginner" takes an obvious bank, catch or pickup and otherwise
moves at random, without gadgets. "Expert" tries every move in ten imagined futures.

| Followed player | Against | Matches | Wins | Even share |
|---|---|---|---|---|
| Normal bot | random, 1v1 | 1,000 | 92% | 50% |
| Normal bot | beginner, 1v1 | 1,000 | 65% | 50% |
| Best bot | normal, 1v1 | 2,000 | 53% | 50% |
| Expert | normal, 1v1 | 400 | 58% (±5) | 50% |
| Expert | beginner, 1v1 | 200 | 66% (±7) | 50% |
| Random | three normal, 4P | 1,000 | 3% | 25% |
| Beginner | three normal, 4P | 1,000 | 15% | 25% |
| Normal bot | three beginners, 4P | 1,000 | 40% | 25% |
| Expert | three normal, 4P | 200 | 30% (±6) | 25% |

| Normal bots only | Reach the target | Round cap | Lead changes | Halfway leader loses |
|---|---|---|---|---|
| 1v1 (2,000) | 69% | 27% | 0.4 | 36% |
| 4P (1,000) | 72% | 25% | 1.2 | 50% |

- The expert is a simple look-ahead, so its win rate is a floor for what skill can do, not the ceiling.
- The normal bot reaches the cap more often than the hard bot in the tables below (1v1 27% against 22%).
- Duels change leader rarely. That is the weakest figure here.

### Duel changes compared (target 100 adopted in 1.6.0)

`node tools/skill_sim.mjs 0.5 duel`: 1,000 even 1v1 matches per row between normal bots (±3 points),
and 500 against a beginner for the skill column (±4 points). Same dice for every row.

| 1v1 version | Round cap | Halfway leader loses | Lead changes | Winner banked the crown | Normal beats beginner |
|---|---|---|---|---|---|
| 1.5.0 (target 110, double loot from 10, 2 gadgets) | 29.7% | 36% | 0.4 | 78% | 65% |
| Double loot from 8 | 28.7% | 35% | 0.4 | 78% | 65% |
| Double loot from 6 | 27.7% | 34% | 0.4 | 76% | 65% |
| **Target 100 (adopted)** | **12.3%** | **46%** | 0.3 | 81% | 66% |
| Target 90 | 11.8% | 45% | 0.3 | 80% | 66% |
| 3 gadgets | 23.1% | 38% | 0.4 | 75% | 62% |
| 4 gadgets | 28.1% | 35% | 0.3 | 76% | 61% |
| Double loot from 8, target 100 | 12.1% | 46% | 0.4 | 81% | 66% |
| Crown worth 70 | 49.3% | 32% | 0.4 | 71% | 65% |
| Crown worth 50, target 90 | 43.3% | 34% | 0.5 | 62% | 66% |

Target 100 is the best single change. It makes the crown (100) an outright win in a duel. A cheaper
crown makes duels run out of rounds far more often, and nothing tested makes the lead change more.

### Routes and the way home (ruleset 1.6.0; "Full tour, 8 more rounds" became Master Heist)

`node tools/skill_sim.mjs 0.5 routes`: per version 1,000 even duels (±3 points), 500 even 4-player
matches (±4) and 500 of each against beginners (±4). The rules are explained in
`server/cloudflare/tools/route_rules.mjs`. All rows use bots that plan the real way home, so the first
row differs a little from the tables above.

| Version | Round cap 1v1 / 4P | Rounds 1v1 / 4P | Halfway leader loses 1v1 / 4P | Lead changes 1v1 / 4P | Crown changes hands 1v1 / 4P | Normal beats beginner 1v1 / three in 4P |
|---|---|---|---|---|---|---|
| Current (1.6.0) | 8% / 24% | 10.3 / 14.5 | 45% / 48% | 0.3 / 1.2 | 30% / 44% | 65% / 42% |
| Crown run | 50% / 37% | 14.6 / 16.1 | 31% / 61% | 0.3 / 1.4 | 55% / 67% | 66% / 39% |
| Crown run, crown 2 rounds earlier | 48% / 37% | 14.2 / 15.9 | 35% / 58% | 0.3 / 1.3 | 59% / 80% | 63% / 40% |
| Crown run, 4 more rounds | 23% / 14% | 16.1 / 17.2 | 40% / 62% | 0.4 / 1.6 | 59% / 69% | 70% / 40% |
| Moving gates | 30% / 37% | 12.9 / 16.0 | 42% / 62% | 0.2 / 1.0 | 29% / 36% | 65% / 40% |
| Crown run and moving gates | 67% / 54% | 15.1 / 17.0 | 27% / 62% | 0.1 / 1.0 | 36% / 47% | 59% / 40% |
| Full tour | 34% / 52% | 13.9 / 16.8 | 36% / 65% | 0.1 / 0.8 | 59% / 61% | 68% / 50% |
| **Full tour, 8 more rounds** | **5% / 10%** | 15.3 / 19.2 | 41% / 55% | 0.2 / 1.1 | 61% / 63% | **74% / 53%** |

- The full tour (cross the middle and pass two other hatches before banking, two lanes per crew) with 8
  more rounds rewards skill the most and turns the crown into a chase. Matches get about 50% (1v1) and
  30% (4P) longer, and the lead still changes no more often.
- Not tested: the current rules with 8 more rounds, so part of the skill gain may come from length.
- Crown run helps 4-player matches with 4 more rounds, but in duels too many run out of rounds.
- Moving gates improved nothing except 4-player comebacks.

## Simpler middle, crown never doubled (ruleset 1.5.0)

4P candidates, 300 matches each with the same seeds:

| Variant | Reaches the round cap | Round-12 leader wins |
|---|---|---|
| 1.4.0 | 21.0% | 50% |
| Catch everyone in the middle | 21.0% | 50% |
| Crown never doubled | 24.0% | 58% |
| Both | 22.7% | 59% |
| **Both, double loot from round 12 (shipped)** | **20.7%** | **52%** |
| Both, triple loot from round 12 | 12.7% | 50% |

Bots almost never crowd the middle, so catching everyone there changed nothing in these
figures. Triple loot scored better but makes one late bag decide too much and is harder to
explain. Confirmed with 600 matches per format: the round cap is reached in 21.0% of 4P and
21.7% of 1v1 matches (the goal is under 25%).

Two weekly heists leaned on the doubled crown and got lower targets: Double Trouble 240 to
180, Crown Rush 200 to 170.

## Decisive 4-player endings (ruleset 1.4.0)

Under 1.3.0, 41% of 4P matches ran out of rounds, and whoever led in round 12 went on to win
67% of the time. Candidates, 200 4P matches each with the same seeds:

| Variant | Reaches the round cap | Round-12 leader wins |
|---|---|---|
| 1.3.0 | 41% | 67% |
| Double loot from round 12 | 14.5% | 51% |
| **Double loot from round 13 (1.4.0)** | **18%** | **50%** |
| Crown returns after being banked | 22.5% | |
| Double loot from 13 and returning crown | 14.5% | |
| Target 120 instead of 140 | 18.5% | |

Double loot was chosen over a lower target because it also gives the trailing crews a real
chance. Round 13 does almost as well as round 12 and keeps the special phase short.

The rules as shipped:

| | Matches | Target reached | Last crew standing | Round cap | Draw | Rounds |
|---|---|---|---|---|---|---|
| 4P | 1,000 | 77.0% | 3.5% | 19.4% | 0.1% | 14.3 |
| 1v1 | 1,000 | 83.0% | 1.8% | 15.2% | 0% | 11.5 |

4P wins by seat over 600 matches: 162, 136, 158, 143. The first mover in 1v1 wins 54.4%.

**Weekly heists**, 300 4P matches each, share that reaches the round cap: Double Trouble 21%,
Armed Robbery 23%, Full Crew 14%, Crown Rush 22%, Deep Pockets 24%, Gold Rush 19%.

**Bot habits**, 300 4P matches with one of each at the table: Sneaky Sid 73 wins, Greedy Greta 79, Hunter
Hank 68, no habit 80. **Bot skill**: an easy bot won 42, two normal bots 160, a hard bot 98.

## Decisions per roll (ruleset 1.3.0)

"Choice" is the share of rolls where the player had more than one legal move. The first
five rows are 80 matches per format; the last is the ruleset as shipped, 200 per format.

| Starting thieves / deploy rolls | 1v1 choice | 1v1 banked win | 4P choice | 4P banked win |
|---|---|---|---|---|
| 1 / 6 (ruleset 1.2.0) | 70% | 71% | 62% | 50% |
| 2 / 6 | 94% | 65% | 76% | 68% |
| 1 / 5-6 | 85% | 71% | 77% | 60% |
| 2 / 1 or 6 | 98% | 74% | 86% | 54% |
| 2 / 5-6, emergency 5-6 | 98% | 71% | 85% | 60% |
| **2 / 5-6, emergency 4-6 (shipped)** | **98%** | **70%** | **84%** | **53%** |

With only 80 matches, a banked-win figure can be off by about 10 points, so the small
differences between rows mean little. The change in choice is large and consistent.
At that point 27% of 1v1 and 41% of 4P matches reached the round cap; see above for the fix.

The 1.4.0 rules keep these figures (4P choice 86%, 1v1 98%). The two sections below were measured on ruleset 1.2.0 and have not been repeated in full.

## Match pacing (Phase 5)

200 matches per format per variant.

| Variant | 1v1 banked win | 1v1 round cap | 4P banked win | 4P round cap |
|---|---|---|---|---|
| 1.1.0 bot, targets 150 / 200 | 16% | 80% | 10.5% | 89.5% |
| Crown-aware bot, 150 / 200 | 18.5% | 79.5% | 8.5% | 90.5% |
| Heist opens earlier, 150 / 200 | 14.5% | 85% | 10% | 89.5% |
| Targets 120 / 160 | 48% | 51.5% | 25.5% | 74.5% |
| **Targets 110 / 140 (adopted)** | **69%** | **31%** | **51%** | **49%** |
| 110 / 140 + heist earlier | 67.5% | 32% | 51% | 48% |

The crown was never the bottleneck: it is taken in 85–100% of matches and banked in 74–92%.
The old targets were above what a crew can bank in 16–18 rounds.

## Gadgets (Phase 4)

250 matches per format per variant. "User win" is how often a crew that used the gadget at
least once won the match. The fair share is 50% in 1v1 and 25% in 4P. Using any gadget
correlates a little with being the more active crew, so values slightly above the fair
share are expected.

**Current pool (all four gadgets)**

| Gadget | Uses per match (1v1 / 4P) | Effect | User win (1v1 / 4P) |
|---|---|---|---|
| Blaster | 0.3 / 1.4 | eliminates 92–94% of the time; Shield blocks 6–8% | 51% / 32% |
| Dynamite | 0.4 / 1.4 | 0.16 / 0.53 rival eliminations per charge; own thieves hit 0.01–0.03 | 52% / 25% |
| Smoke Bomb | 0.3 / 1.4 | (defensive) | 61% / 30% |
| Shield | 0.4 / 1.4 | (defensive) | 60% / 29% |

**Removing one gadget at a time** (banked wins, 1v1 / 4P): full pool 69.6% / 51.6%; no
Blaster 62.8% / 49.2%; no Dynamite 59.2% / 47.6%; no Smoke 60.0% / 40.4%; no Shield
59.2% / 48.0%; no gadgets at all 70.4% / 52.4%.

**Findings**
- **No gadget dominates.** No gadget's user win rate stands far above the others or the fair share.
- **Every attack has a counter**, and the interaction matrix test checks each one: Shield
  stops Blaster and Dynamite, Smoke stops Blaster, and nothing stops an ordinary capture.
- **Dynamite is weak in 1v1.** It goes off after the *next* player's turn, and in 1v1 that
  player is the target, who can usually just step off the space. It mostly works as
  zone denial there (0.16 eliminations per charge, against 0.53 in 4P). A possible fix, to
  decide in playtesting: give the blast a 1-space radius, so stepping off by one space is
  not enough. (A later fuse would only give the target more time.)
- **Gadgets have little effect on the outcome overall.** Bots use about 1.4 gadgets per 1v1 match, and removing all
  gadgets barely changes pacing. That is partly bot caution (they only use a gadget when it
  scores well). Real players will likely use them more. If playtests feel gadget-light,
  raise `max_board_gadgets` in 1v1 from 2 to 3.

## Re-running

```
godot --headless --path client --script res://tools/tune_sim.gd -- 250 B_smart_bot P_no_dynamite
```
Variant names are listed at the top of `client/tools/tune_sim.gd`.
