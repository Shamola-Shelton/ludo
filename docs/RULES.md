# Ludo: Heist — Battle Royale · Rules (ruleset 1.6.0)

This is the Phase 0 rules lock. It describes the rules **as the engine implements them**
(`client/scripts/rules/RulesEngine.gd`, `BoardGraph.gd`). Tunable numbers live in
`shared/ruleset-spec/ruleset_v1.json`; the board lives in `shared/ruleset-spec/board.json`.
If this document and the engine disagree, that is a bug: fix one of them and add a test.

**What changed in 1.6.0** (duels that finish):
- The 1v1 win target is **100** instead of 110, so banking the crown wins a duel outright. In
  simulation, duels that run out of rounds fell from 30% to 12% ([BALANCE.md](BALANCE.md)).

**What changed in 1.5.0** (simpler middle, fairer crown):
- A capture on the Royal Vault catches **every** rival there, like any other tile.
- The crown is always worth 100. Only gold bags and diamond chests are doubled.
- Double loot starts one round earlier: round 12 (4P) or round 10 (1v1).

**What changed in 1.4.0** (4-player matches that end decisively):
- **Double loot**: from round 13 (4P) or round 11 (1v1), banked loot is worth twice its value.

**What changed in 1.3.0** (more turns with a real decision; numbers in [BALANCE.md](BALANCE.md)):
- Each crew starts with **two** thieves on the board instead of one.
- A thief deploys on a **5 or 6** instead of only a 6.
- Under hideout upkeep (§9) a thief deploys on a **4, 5 or 6**.

**What changed in 1.2.0:**
- The Royal Vault is now a four-way junction instead of a forced stop.
- A capture on the Royal Vault takes at most one rival, chosen by the attacker.
- Smoke no longer blocks ordinary capture.
- Dynamite timing, gadget timing, the crown-carrier marker and online requirements are
  now stated exactly.
- The gate-to-deploy distance is corrected to two steps.
- Win targets lowered from 150/200 to **110/140** (pacing). In bot simulations at the old
  targets about 80–90% of matches ran out of rounds; the round-cap leader averaged only
  ~94/150 (1v1) and ~118/200 (4P). At 110/140 about 69% (1v1) and 51% (4P) end in a banked
  win. Opening the Grand Heist earlier changed little, so its timing is unchanged. Re-run
  `client/tools/tune_sim.gd` after any economy change, and re-check against real playtests.

## 1. Formats

| | Heist Duel (1v1) | Heist Battle Royale (4P) |
|---|---|---|
| Seats | Blue vs Yellow (opposite sides); Green and Red are sealed | Blue, Green, Yellow, Red |
| Win target (banked coins) | 100 | 140 |
| Round cap | 16 | 18 |
| Grand Heist announced / opens | round 4 / round 6 | round 5 / round 7 |
| Double loot from | round 10 | round 12 |
| Max gold bags / diamond chests / gadget crates on the board | 2 / 2 / 2 | 4 / 4 / 4 |

Turn order is clockwise by seat: Blue → Green → Yellow → Red (1v1: Blue → Yellow).
A **round** is complete when play passes Blue's seat again.

## 2. The board (49 spaces)

- **Outer loop 0–35**, travelled clockwise only.
- **Deploy Tiles** 1 (Blue), 10 (Green), 19 (Yellow), 28 (Red). Ordinary capture can't
  happen on them. Gadgets still work there.
- **Vault Gates** 35 (Blue), 8 (Green), 17 (Yellow), 26 (Red). Each gate is **two steps
  before** its owner's Deploy Tile (e.g. Blue: 35 → 0 → 1). A new thief therefore has to
  travel almost the whole loop, or cut through the centre, to bank.
- **Lanes**: three tiles from each Vault Gate to the centre (Blue 36–38, Green 39–41,
  Yellow 42–44, Red 45–47). The middle lane tile is a Gadget Crate pad. **Any crew may
  use any lane.**
- **Royal Vault 48**, the centre: a four-way junction joining all four lanes, and the
  Grand Heist space.
- **Treasure pads**: gold bags on 4, 13, 22, 31; diamond chests on 7, 16, 25, 34.

The board is 4-fold rotationally symmetric. Every crew has the same shortest route from
its Deploy Tile to its own Vault Gate. Tests enforce both properties.

## 3. Setup

Each crew has 4 thieves. Two start on its Deploy Tile and two wait in the hideout
(base). The board starts with gold bags, diamond chests and gadget crates up to the
format's caps. Each crate holds one random gadget, drawn evenly from all four types, so
no seat is favoured.

## 4. A turn

A **turn** is everything one player does until play passes to the next player, including
any bonus rolls.

1. **Gadget window**: once per turn, the player may use one gadget either **before rolling**
   or **after rolling but before moving**. It takes effect immediately and completely,
   before anything else happens. Legal moves are worked out again afterwards. A bonus roll
   does not open a second gadget window. Gadgets can never be used outside your own turn.
2. **Roll one die.**
3. **Move one thief** by **exactly** the roll. The game shows every legal destination
   before you choose, and the route is fixed before the move animation starts.
   - **Deploy**: a roll of **5 or 6** moves a hideout thief onto your Deploy Tile.
   - **Loop**: clockwise only, never backwards.
   - **Entering a lane**: a move that passes through or starts on *any* Vault Gate may turn
     into that lane. Inside a lane, the thief always heads inward.
   - **Royal Vault junction** (see §5).
   - Thieves from any crews may share a space. There are no blockades.
   - A thief never reverses direction during a move. The engine rejects any route that
     isn't legal.
4. If no thief has a legal move, the turn passes.

### Bonus rolls
- Rolling a **6** gives a bonus roll after the move.
- An **ordinary capture** gives a bonus roll. Gadget eliminations do not.
- The **third 6 in a row** is forfeited: no move, and the turn passes.

## 5. Royal Vault and centre movement

**Entering the centre**
- A thief may enter the Royal Vault through any of the four lanes.
- If its move ends **exactly** on 48, it stops there.
- If it reaches 48 with steps left, its player picks an **exit lane** (any lane except the
  one it came in by). It moves outward down that lane, passes that lane's Vault Gate and
  carries on clockwise along the loop.
- A thief can only enter the centre once per move. It can't U-turn back into the lane it
  just left.

**Starting on the centre**
- A thief that starts its move on 48 may leave by any of the four lanes. It moves outward
  and continues clockwise on the loop.

**Capture on the centre**
- An ordinary capture on 48 eliminates **every** rival thief there, the same as on any other tile.
- Gadget attacks follow their normal rules there.
- The victim's loot drops and is resolved normally (§7).

## 6. Capture

| Location | Ordinary capture | Gadget attacks | Treasure |
|---|---|---|---|
| Outer loop and lanes | every rival thief on the space | yes | collected on landing |
| Royal Vault (48) | all rival thieves present | yes | Grand Heist crown |
| Deploy Tiles | none | yes | normal rules |

- A captured thief is eliminated permanently and drops everything it carried on that
  space.
- **Shield** and **Smoke Bomb** do *not* stop an ordinary capture.
- A crew whose four thieves are all eliminated is **out**. Thieves still in the hideout count
  as alive.

## 7. Treasure

| Pickup | Value |
|---|---|
| Gold bag | 10 |
| Diamond chest | 30 |
| Royal Treasure (crown) | 100 |

- A thief collects treasure only by **ending its move** on that space. Passing over it
  collects nothing.
- **Carry limit: 2 pickups per thief.** The crown takes one slot. If the space holds more
  than the thief can carry, the highest-value items are taken first and the rest stay. A
  full thief collects nothing.
- Any number of thieves can stand on a treasure space.
- Loot is resolved in this order on a move: **bank → capture → pick up → gadget crate.**
  So capturing a carrier lets the attacker take the dropped loot immediately, up to its
  own carry limit.
- **Dropped loot** stays on its space until someone collects it.
- **Banking**: when a carrying thief's move path includes **its own crew's Vault Gate**
  (passing through it or ending on it), all of its loot is banked automatically and the
  thief keeps moving. A rival's gate does nothing. Starting a move on your own gate does
  not count; the gate must be in the path.
- **Double loot**: from the round in §1 to the end of the match, gold bags and diamond
  chests pay twice their value when banked. The crown always pays 100. The start of these rounds is announced. Only
  banking is doubled: carried loot and the "total collected" tie-breaker keep face value.
- Banked coins are safe for the rest of the match, even if the crew is later eliminated.
- **Respawns**: at the start of every round, empty treasure and crate pads that no thief is
  standing on are refilled, up to the format's caps. *Open for playtesting:* whether
  uncollected treasure should expire after a set number of rounds.
- **Total collected** (tie-breaker 3) adds the value of every pickup, including loot taken
  from eliminated rivals.

## 8. Gadgets (each player holds at most 2)

A thief picks up a crate's gadget by ending its move on the crate. If its crew already
holds 2 gadgets, the crate stays where it is. For when gadgets can be used, see §4.

| Gadget | Effect |
|---|---|
| **Blaster** | Target a rival thief up to 3 spaces from any of your thieves on the board (counted in any direction along board links). It eliminates the target, which drops its loot. A Shield absorbs it. Can't target a smoked thief. |
| **Dynamite** | Place it on any space up to 4 spaces from one of your thieves (one charge per space). It is marked with a countdown. See the timing below. |
| **Smoke Bomb** | One of your thieves **can't be targeted by the Blaster** until the start of your next turn. It does **not** stop ordinary capture or Dynamite. |
| **Shield** | One of your thieves absorbs the next Blaster or Dynamite hit, then the shield breaks. It does not stop ordinary capture. |

**Dynamite timing (exact)**
1. Player A places Dynamite during A's turn.
2. A's turn ends, and the charge arms.
3. The next player takes their **complete** turn, bonus rolls included.
4. As soon as that turn ends, the charge detonates, before anyone else moves.
5. **Every** thief on the space (any crew, A's own included) is eliminated, unless it has a
   Shield, which absorbs the blast and breaks.
6. The charge is removed.

## 9. Hideout upkeep (anti-turtling)

If a crew starts its turn with **no thieves on the board** but some still in the hideout:
- it loses **10 banked coins** (never below 0), and
- it may deploy on a **4, 5 or 6** that turn.

## 10. Grand Heist

- On the announcement round the banner shows a countdown.
- On the opening round the **Royal Treasure** (crown) appears on the Royal Vault (48).
- A thief must **end its move exactly on 48**, with a free carry slot, to claim the crown.
  Passing through 48 doesn't collect it.
- The carrier is **visibly marked** for everyone: a pulsing gold beacon above the thief,
  and the crown icon in its loot bubble. The carrier can still be targeted, and its crew
  can still use gadgets.
- If the carrier is eliminated, the crown drops where it fell and anyone can take it.
- Banking the crown through your own gate adds 100 coins at once (also in a double-loot round) and ends the Grand Heist.
- There is only ever one crown, and it can't be duplicated (a test checks every action).

## 11. Match end

The match ends **immediately** when:
1. **Banked Treasure Victory**: a crew's banked coins reach the target, or
2. **Survival Victory**: only one crew has any thief left. If none do, it is a draw.

If neither happens, the match ends when the round cap is passed. The winner is decided by,
in order:
1. most banked coins,
2. most thieves not eliminated,
3. most treasure collected,
4. otherwise a draw.

Eliminated crews **are** ranked at the round cap, using the coins they had banked.

## 12. Master Heist (bots and one device)

A harder mode with every rule above, plus:
- **The tour.** A thief banks at its own hatch only after it has gone through the Royal Vault and passed
  at least **two** other hatches, counted since it came out or last banked. Passing through is enough.
  Sealed crews' hatches count in a duel. Passing its own hatch too early banks nothing, and the loot
  stays in hand. The shortest way from star to bank is 24 steps instead of 15.
- **Closed lanes.** A crew can't use its own lane or the one opposite, in either direction. The board
  shows no-entry signs there for the crew at the controls.
- **8 more rounds**: 24 (1v1) and 26 (4P). Targets, crown and double loot are unchanged.

It is `RulesEngine.MASTER`, switched on with `override_rules()`. The server doesn't offer it; `npm run
parity` on a recording made with `master` checks it against the version that was simulated
([BALANCE.md](BALANCE.md)).

## 13. Fairness and online play

- All seats start in equivalent conditions: rotational symmetry and equal routes to each
  crew's own gate are tested. Moving first is still worth a little (54% in 1v1 bot matches),
  so online matches deal the seats at random.
- Gadget crates draw evenly from all four gadget types.
- Online, dice are rolled and every action is checked **on the server**, with this same engine.
- 1v1 and 4P are balanced separately (separate targets, caps and spawn limits).
- A disconnected player's crew waits 8 seconds, then a bot plays it until they return. A
  returning player always gets the full state from the server. Details: [ONLINE.md](ONLINE.md).

### Weekly heists

Each week one entry of `client/data/weekly_heists.json` changes a rule or two for the
separate Weekly Heist mode: for example double loot all match, four items per thief, or a
crown that comes back after being banked. Everything else in this document still applies.

## 14. Decisions made in the rules lock

| Question | Decision |
|---|---|
| Starting position | 2 thieves deployed, 2 in the hideout |
| Deploy value | 5 or 6 (4, 5 or 6 under hideout upkeep) |
| Repeated 6s | bonus roll on each 6, but the 3rd in a row is forfeited |
| Several rivals on the landing space | all are captured, on the Royal Vault too |
| Centre | four-way junction; exact landing stops, leftover steps exit by another lane |
| Lane access | any crew may use any lane |
| Banking trigger | own Vault Gate is anywhere in the move path |
| Smoke Bomb | blocks Blaster targeting only |
| Dynamite and own thieves | it hits everyone on the space |
| Gadget timing | one per turn: before the roll, or after it and before moving |
| Eliminated crew at the round cap | still ranked by its banked coins |
