# Ludo: Heist -- Battle Royale

## Product, game design, technology and delivery plan

**Status:** Locked baseline plan\
**Target:** Android first; iOS-ready architecture\
**Engine:** Godot 4.x\
**Game format:** 2.5D, turn-based multiplayer with 2-player and 4-player contests\
**Working tagline:** **Steal. Attack. Escape. Get rich.**

------------------------------------------------------------------------

## 1. Product vision

Ludo: Heist -- Battle Royale is a competitive 2.5D Ludo-inspired heist
board game supporting both two-player Heist Duel contests and
four-player Battle Royale contests. Each player moves four tokens around
a shared board, collects treasure, steals opponents' loot, uses a small
set of gadgets, and tries to get valuables safely into their home vault.

The game combines the familiarity of dice-based Ludo movement with the
tension of a multiplayer heist. It should be easy to understand in under
a minute, but create memorable moments through risk, interception,
bluffing and comebacks.

### Core promise

**Two or four players enter. Everyone wants the treasure. Anyone can
become the target.**

### Product principles

1.  **Simple first:** A new player should understand movement, treasure,
    vaults and the four launch gadgets quickly.
2.  **Decisions over complexity:** Every turn should offer an
    understandable choice without requiring a large card or ability
    system.
3.  **Heist is the identity:** Collecting, carrying, stealing and
    securing treasure are the central loop.
4.  **Battle Royale is the match pressure:** Players can lose tokens and
    be eliminated; the match produces one winner.
5.  **Fair competition:** The server decides all competitive outcomes.
    Purchases never provide stronger weapons or better dice.
6.  **Fast sessions:** Target a typical match length of approximately
    6--10 minutes, to be validated in playtests.
7.  **Readable feedback:** Threatened tiles, weapon range, loot value
    and event countdowns must be visible before a player commits.

------------------------------------------------------------------------

## 2. Locked launch scope

### Match formats

The launch game supports two contest sizes. Both use the same core rules,
treasure system, gadgets and presentation, with server-configurable
balance and pacing values for each format.

1. **Heist Duel (1v1):** Two human players, four tokens each. Players
   occupy opposite starting sides of the board; the other two seats are
   inactive. The board path and Vault Gate distances must be validated
   specifically for this format so neither player has an unfair route
   advantage.
2. **Heist Battle Royale (4-player):** Four human players, four tokens
   each, using all four starting sides. This is the flagship free-for-all
   contest.

-   One shared, fixed-path board with mode-aware seat activation, inspired
    by familiar Ludo movement.
-   Players take turns rolling one six-sided die.
-   The match is turn-based; no real-time action combat.
-   Players collect treasure, carry it, attack or evade opponents, and
    deposit loot in their own vault.
-   A single **Grand Heist** event occurs during each standard match.
-   A player is eliminated when all four of their tokens have been
    eliminated.
-   The last player with at least one active token wins, subject to the
    match-end rules below.

### Match end and winner

A match ends immediately when either of the following occurs:
1.  **Banked Treasure Victory:** A player reaches the mode's banked coin
    win target (**110 coins** in 1v1 Heist Duel; **140 coins** in
    4-player Heist Battle Royale).
2.  **Survival Victory:** Only one player has at least one active token.
    That player wins.

To prevent matches from dragging on and keep sessions within the 6--10
minute target, use a server-enforced round cap: **16 complete table
rounds** in 1v1 Heist Duel and **18 complete table rounds** in 4-player
Heist Battle Royale (server-configurable for tuning). If the cap is
reached, the match ends and the winner is determined by:
1. Most secured (banked) treasure.
2. If tied, most active tokens.
3. If still tied, most total treasure collected during the match.
4. If still tied, a draw.

### Core mechanics

-   Traditional dice-based movement along a canonical **49-tile `11×11`
    board** (`shared/ruleset-spec/board.json`): a 36-tile clockwise
    outer loop (`0–35`), four symmetrical 3-tile center spokes
    (`36–47`) with Gadget Crates in the middle, and the Central Grand
    Heist Vault (`48`).
-   Deploy tokens from the home base onto the player's Deploy Tile
    (`1, 10, 19, 28`, which are safe from ordinary Ludo capture to
    prevent spawn-camping).
-   **Anti-turtling rule:** If a player has zero tokens on the board
    (all remaining tokens in base) at the start of their turn, they
    forfeit **10 banked coins** (minimum 0) as hideout upkeep, unlock
    emergency deploy on a roll of `5` or `6`, and must deploy when
    rolling a valid deploy value.
-   Standard Ludo-style capture permanently eliminates an opponent's
    unprotected token and drops its carried loot.
-   Treasure spawns at marked treasure spaces and through the Grand
    Heist.
-   A token can carry loot; carried loot is at risk.
-   A token deposits its carried loot when it crosses its owner's marked
    **Vault Gate** on the board.
-   Deposited loot is safe and contributes to the player's secured
    score.
-   When a token is eliminated, its carried loot drops on its
    elimination space (or the nearest valid drop space if that space
    cannot hold loot).
-   Another player can collect dropped loot by landing on its space.
-   Each player may hold at most **two gadgets in total** at a time.
    Gadgets are assigned to a player, not individually to each token.
    This keeps inventory and UI simple.
-   Gadget stock is limited per match; no repeated unlimited attacks.

### Important board rule: vaults

Each player has one clearly marked Vault Gate on their route. When one
of their tokens passes the gate while carrying treasure, the treasure is
automatically banked. The token continues moving normally. This avoids
requiring a token to finish and become unusable just to secure loot.

The board layout must make each Vault Gate reachable and visually
obvious. The game-design phase must validate that no player's vault is
materially easier to reach than another's.

------------------------------------------------------------------------

## 3. Launch gadget inventory

Launch with exactly four gadgets. Do not add more weapons, cards,
classes or character abilities before the core game is balanced.

  -----------------------------------------------------------------------
  Gadget                  Role                    Locked launch behaviour
  ----------------------- ----------------------- -----------------------
  **Blaster**             Attack                  Target one opponent
                                                  token within 3 path
                                                  spaces. If the target
                                                  has no shield,
                                                  eliminate it and drop
                                                  its carried loot. One
                                                  use.

  **Dynamite**            Trap / area denial      Place on a legal board
                                                  space within the
                                                  placement range. It is
                                                  visibly marked and
                                                  detonates after the
                                                  next affected player's
                                                  turn. A token remaining
                                                  on that space is
                                                  eliminated unless
                                                  shielded. One use.

  **Smoke Bomb**          Escape                  Protect the player's
                                                  selected token from
                                                  Blaster targeting until
                                                  the start of that
                                                  player's next turn.
                                                  Does NOT block ordinary
                                                  Ludo capture or
                                                  area-of-effect
                                                  Dynamite (ruleset
                                                  1.2.0). One use.

  **Shield**              Defence                 Absorbs one incoming
                                                  gadget attack against
                                                  the selected token,
                                                  then disappears. It
                                                  does not prevent
                                                  ordinary Ludo capture
                                                  unless a later balance
                                                  test explicitly changes
                                                  this. One use.
  -----------------------------------------------------------------------

### Gadget fairness and clarity

-   Show legal targets and range before confirming an attack.
-   Show a warning marker and countdown for Dynamite.
-   Never allow a player to fire a Blaster at any token anywhere on the
    board.
-   A shield must visibly absorb the attack; the attacker must receive
    clear feedback.
-   A gadget cannot be used outside the active player's turn.
-   A player cannot exceed two carried gadgets.
-   Gadget drops, acquisition and use are all validated by the server.
-   Gadgets are earned in matches or through fair progression. Do not
    sell gameplay power or paid ammunition.

### Items deliberately deferred

Do **not** include crossbows, handcuffs, teleporters, magnets,
disguises, role-specific tokens, double-cross card decks, multiple
currencies or complex crafting in the first release. They can be
evaluated after retention and balance data exists.

------------------------------------------------------------------------

## 4. Treasure economy and Grand Heist

### Treasure types

Use three easily distinguishable treasure pickups:

  Pickup             Starting test value
  ---------------- ---------------------
  Gold bag                      10 coins
  Diamond chest                 30 coins
  Royal treasure               100 coins

These are initial balancing values, not permanent economy commitments.
Keep them in server-side configuration so they can be tuned without
releasing a new client.

### Treasure rules

-   Treasure is placed only on designated legal spaces.
-   A token collects treasure by landing on that space.
-   Each token has a small, visible carrying limit. Start with **two
    treasure pickups per token**.
-   If a token is already at capacity, it cannot collect another pickup
    until it deposits or loses loot.
-   Carried treasure is shown clearly above or beside the token.
-   Deposited treasure cannot be stolen during that match.
-   On elimination, carried treasure drops and becomes available to
    collect.
-   A player who is eliminated keeps the secured score they already
    banked, but cannot win through normal survival victory unless the
    match ends by the turn cap.

### Grand Heist event

Each standard match has exactly one central Grand Heist event.

1.  The server selects the event start at a configured point in the
    match.
2.  The board announces the event and displays a countdown.
3.  A large central vault/chest becomes active.
4.  The first eligible token to land on the Grand Heist space claims the
    Royal Treasure.
5.  The carrier must get the loot through their own Vault Gate to secure
    it.
6.  Opponents can intercept the carrier using ordinary capture or legal
    gadgets.
7.  If the carrier is eliminated, the Royal Treasure drops on the board.

The event must be dramatic visually but simple mechanically. Do not
introduce a separate minigame.

------------------------------------------------------------------------

## 5. Board and visual direction

### Art direction: 2.5D illustrated cartoon

The game is **2.5D, not flat 2D and not a fully navigable 3D game**.
Build the board and gameplay pieces as stylised 3D objects, viewed through
a fixed elevated orthographic or carefully tuned isometric camera. The
result should have visible height, depth, volume and appealing lighting,
while retaining the clarity and simple navigation of a board game.

-   Polished, colourful, stylised cartoon 3D assets with a cohesive
    illustrated look.
-   A fixed elevated/isometric camera that keeps every playable space
    visible and makes token positions easy to read. No free camera
    rotation during a match.
-   A 3D board platform with thickness, bevelled edges, raised paths,
    layered terrain and decorative environmental details.
-   3D tokens, treasure, vaults, dice and gadgets with readable
    silhouettes, soft shadows and restrained highlights.
-   Use lighting, ambient occlusion and subtle depth effects carefully;
    visual polish must not reduce contrast or obscure the legal path.
-   Prefer the Godot Mobile renderer and efficient low-poly meshes,
    baked/simple lighting where appropriate, limited real-time shadows
    and texture atlases to protect performance on mid-range Android phones.
-   Keep the gameplay path as discrete logical board-space IDs. The
    visual 3D board is a presentation layer over that deterministic path.
-   Use 2D Godot Control nodes for menus, HUD, buttons, counters and
    overlays, arranged to remain legible over the 3D scene.
-   Four distinct player colours with strong contrast.
-   Cartoon thief-themed tokens, but tokens must remain readable at
    phone size.
-   Treasure, gadgets, vault gates and danger markers use distinct
    silhouettes and colours.
-   Short, satisfying animations for dice, movement, pickup, deposit,
    attack, shield block, elimination and Grand Heist.
-   Effects must never obscure legal moves or board state.
-   Support common Android aspect ratios, notched screens and safe
    areas.

### UI priorities

In-match screen must show: - Board and all tokens. - Active player and
turn order. - Dice and roll/move state. - Each player's active token
count. - Each player's secured treasure and carried treasure. - Gadget
inventory (maximum two). - Gadget targeting range and legal targets. -
Grand Heist status/countdown. - Clear turn timer or inactivity
indicator. - Settings, mute and connection status.

Use concise labels and contextual hints. Avoid putting a large shop or
progression panel over the board during a match.

------------------------------------------------------------------------

## 6. Game modes at launch

Launch with a focused set:

1. **Heist Duel:** Public 1v1 contest; two players with four tokens each.
2. **Heist Battle Royale:** Public four-player free-for-all; four players
   with four tokens each.
3. **Private Room:** Host chooses 1v1 or four-player format and invites
   friends using a room code/link. Bots may fill empty seats only when
   enabled and must be clearly identified.
4. **Practice:** Offline play against simple bots. Support a 1v1 practice
   and a four-player practice setup; no ranked rewards.

Keep separate matchmaking queues for 1v1 and four-player contests.
Store the selected mode and ruleset version on every match. Do not mix
players from different formats in one queue.

Defer Team Survival, Quick Death, Chaos Mode, ranked seasons,
tournaments, clans and spectator rewards until the primary mode is
stable. Spectating an eliminated player is included in online matches,
but it does not grant competitive rewards merely for waiting.

------------------------------------------------------------------------

## 7. Final technology decisions

### Client

  -----------------------------------------------------------------------
  Area                                Decision
  ----------------------------------- -----------------------------------
  Engine                              **Godot 4.x**, pinned to a tested
                                      stable minor version for each
                                      release

  Language                            GDScript, typed wherever practical

  Rendering                           Godot 3D renderer (Mobile renderer target) for the 2.5D board and pieces

  UI                                  2D Godot Control nodes and reusable
                                      scenes layered over the 3D view

  Animation                           AnimationPlayer, Tween and 3D transforms

  Board representation                Data-driven graph/path of discrete
                                      spaces, not freeform physics

  Local settings                      Godot ConfigFile or a small local
                                      settings store

  Source control                      Git + GitHub

  CI                                  GitHub Actions
  -----------------------------------------------------------------------

Do not use Flutter or Unity for this project. Use Godot's 3D scene system
for the board, tokens, props, lighting and camera, with 2D Control nodes
for the interface. This is a fixed-camera 2.5D board game: do not add
free-roaming camera controls or real-time action movement. Do not use
physics simulation to determine token movement or collisions. Token
positions are logical board-space IDs; 3D animations only display the
server-approved movement.

### Backend and cloud

**Final architecture: Firebase + Google Cloud Run + Firestore +
Cloudflare R2.**

  -----------------------------------------------------------------------
  Responsibility                      Final choice
  ----------------------------------- -----------------------------------
  Authentication                      Firebase Authentication

  Player profile and durable game     Cloud Firestore
  data                                

  Authoritative game API and match    Google Cloud Run
  engine                              

  Backend language/framework          TypeScript + Node.js LTS + Fastify

  Database access                     Firebase Admin SDK

  Static art, audio and downloadable  Cloudflare R2
  game assets                         

  Asset delivery                      Cloudflare CDN/custom asset domain
                                      in front of R2

  Push notifications                  Firebase Cloud Messaging

  Analytics                           Firebase Analytics where supported
                                      by the chosen Godot integration;
                                      otherwise use a server-side event
                                      pipeline into a suitable analytics
                                      product

  Crash reporting                     Sentry for Godot client and backend

  Secrets                             Google Cloud Secret Manager

  Logs and metrics                    Google Cloud Logging and Monitoring

  CI/CD                               GitHub Actions deploying to Cloud
                                      Run

  DNS / edge security                 Cloudflare

  Monetization                        Google Play Billing and a
                                      Godot-compatible AdMob integration,
                                      added after core gameplay
  -----------------------------------------------------------------------

### Why this architecture

This is a turn-based game. It does not need a continuously simulated
dedicated game server for every match. The client sends a requested
action; Cloud Run validates it, updates the authoritative match state
and returns the result. Firestore stores durable state and supports
transactional updates.

Use Firestore transactions and server-side validation to prevent two
actions from resolving against the same turn. Use a match version number
and idempotency key on every action to prevent duplicate moves after
retries.

Cloud Run is stateless between requests. Do not rely on in-memory match
state as the source of truth. Do not depend on a WebSocket staying
attached to one Cloud Run instance. Use stateless transactional HTTPS
`POST /matches/:id/actions` requests paired with **Server-Sent Events
(SSE)** (`GET /matches/:id/stream`) over HTTPS from Fastify for snappy
push turn updates (with automatic short-polling fallback on mobile
reconnect).

### Cloudflare R2 rules

R2 stores non-sensitive static assets only: - Board backgrounds and
themes. - Token and gadget artwork. - Animations, sound and music. -
Tutorial media. - Versioned downloadable content.

Do not store passwords, Firebase credentials, private player data,
authoritative match state or purchase records in R2. Keep the R2 bucket
private by default; publish read-only assets through a controlled custom
domain/CDN. Use signed URLs only if private downloads become necessary.

### Firestore data model (initial)

Use a small, explicit schema. Exact fields can evolve during
implementation, but ownership and authority must remain clear.

-   `players/{uid}` --- public profile fields, display name, avatar
    reference, created timestamp and progression summary.
-   `matches/{matchId}` --- status, ruleset version, player slots,
    current turn, turn/round number, match version, event state,
    timestamps and result.
-   `matches/{matchId}/actions/{actionId}` --- validated action log for
    audit, replay and dispute investigation.
-   `matches/{matchId}/private/{uid}` --- private player state if
    needed; never expose hidden information through public match
    documents.
-   `matchmaking/{ticketId}` --- queue ticket and region/mode metadata
    with server-controlled lifecycle.
-   `economy/{uid}` --- server-owned balances and transaction
    references.
-   `config/{rulesetVersion}` --- server-controlled balance values and
    feature flags.

Do not let the Godot client write authoritative match, inventory,
currency, reward or leaderboard fields directly. Firestore Security
Rules should deny client writes to server-owned collections. Cloud Run
uses the Firebase Admin SDK and performs all authoritative writes.

### Backend services

Keep the first backend as one modular Cloud Run service rather than
premature microservices. Separate code modules for: - Authentication and
player profile. - Matchmaking and room creation. - Match state machine
and rules engine. - Turn/action validation. - Treasure and gadget
resolution. - Match completion and rewards. - Notifications. - Admin
configuration and moderation.

Split services only when there is a demonstrated operational reason.

------------------------------------------------------------------------

## 8. Authoritative game rules and security

The backend is the source of truth for all online competitive play.

### Client may

-   Render the board and animations.
-   Show legal actions calculated from the latest state.
-   Send a requested roll, move or gadget action.
-   Cache non-sensitive presentation assets.
-   Play offline practice.

### Server must

-   Authenticate the player.
-   Confirm they belong to the match.
-   Confirm the match is active and it is their turn.
-   Generate or securely determine dice results.
-   Validate movement and deployment.
-   Validate captures, gadget range and inventory.
-   Resolve shields, smoke, traps and loot drops.
-   Spawn treasure and Grand Heist events.
-   Enforce turn timeouts and disconnect rules.
-   Calculate match outcome and rewards.
-   Write an auditable action record.

Use cryptographically secure server-side randomness for dice and random
events. Never accept a dice result, target legality, loot value, winner
or reward amount supplied by the client.

Every action request includes: - Match ID. - Player ID derived from
verified authentication, not trusted from the request body. - Expected
match version. - Unique idempotency/action ID. - Requested action and
minimal parameters.

The server rejects stale versions, duplicate action IDs, out-of-turn
actions and invalid moves.

------------------------------------------------------------------------

## 9. Testing strategy and release gates

Testing is part of every phase, not a final activity.

### Automated tests

**Rules-engine unit tests** - Dice and deployment rules. - Legal
movement and path boundaries. - Standard capture. - Treasure pickup,
carrying capacity and deposit. - Loot drops after elimination. - Blaster
range and targeting. - Dynamite placement, countdown and detonation. -
Smoke Bomb duration. - Shield absorption. - Grand Heist spawn, claim,
drop and deposit. - Elimination and all match-end tie-breakers. - Turn
cap and timeout behaviour.

**Simulation/property tests** - Simulate thousands of matches with
bots. - Assert no token can occupy an invalid board space. - Assert
treasure cannot be duplicated or destroyed accidentally. - Assert no
player takes two consecutive turns unless rules explicitly allow it. -
Assert only one action resolves for a given match version. - Assert
every completed match has a valid result. - Track average match length,
gadget use, loot secured and elimination timing.

**Backend integration tests** - Firebase token verification. - Firestore
transaction conflicts. - Duplicate request/idempotency handling. -
Simultaneous action requests. - Player leaving/rejoining. - Cloud Run
restart during a match. - Matchmaking race conditions. - Reward
calculation and replay prevention.

**Client tests** - Board rendering across supported resolutions. - Safe
areas and touch targets. - Animation state after reconnect. - Low-end
Android performance. - App background/foreground. - Network loss and
recovery. - Audio and settings persistence.

**Security tests** - Forged player IDs. - Forged dice results. -
Out-of-turn actions. - Replayed requests. - Modified client inventory. -
Direct Firestore writes. - Unauthorized match reads. - Reward and
currency manipulation.

### Manual playtesting

Run structured tests with: - Two human players in Heist Duel. - Four
human players in Heist Battle Royale. - Human players mixed with bots. - New players who have never seen the rules. -
Deliberately aggressive players. - Players who focus only on banking
treasure. - Poor and unstable network connections.

Record whether players understand the game, whether matches finish
promptly, whether gadgets feel fair and whether losing a token feels
recoverable.

### Release gates

Do not progress to public release until: - No known critical rules or
economy exploit remains. - All core rules tests pass. - Simultaneous
turn requests cannot duplicate actions. - Reconnect restores the exact
authoritative state. - No client can award itself currency or wins. -
The game runs smoothly on the agreed minimum Android device. - New
players can complete the tutorial and a practice match without
assistance. - Closed testing shows acceptable crash-free sessions and
match completion rates.

------------------------------------------------------------------------

# 10. Phased development roadmap

Build in the order below. Each phase has a concrete deliverable and a
gate before moving forward.

## Phase 0 --- Product and rules lock

**Build** - Final game rules document. - Board path and space map. -
Token, treasure and vault rules. - Gadget specifications. - Match
lifecycle and win conditions. - Screen list and navigation map. -
Initial art direction and asset list.

**Test** - Walk through sample matches on paper. - Check every gadget
interaction. - Check whether each player's Vault Gate is equally
reachable. - Identify ambiguous rules before coding.

**Exit gate:** No unresolved core rule that changes movement, loot,
combat or victory.

## Phase 1 --- Godot project foundation

**Build** - Create Godot 4 project and GitHub repository. - Set folder
conventions and scene architecture. - Configure the 3D project and
Mobile renderer for Android. - Create the fixed elevated camera, a
placeholder 2.5D board, sample 3D token and 2D UI overlay. - Configure
Android export, resolution scaling and safe-area handling. - Create main
menu, settings and basic navigation. - Add placeholder audio controls.

**Test** - Export and install an Android build. - Test multiple aspect
ratios and touch input. - Verify Git branches, builds and asset imports.

**Exit gate:** A clean Android app opens, navigates and builds
reproducibly.

## Phase 2 --- Offline Ludo rules prototype

**Build** - Board path as discrete indexed spaces. - Four player bases
and four tokens each. - Dice roll and token deployment. - Turn
manager. - Legal movement. - Standard capture. - Basic win/elimination
state. - Simple bots for testing.

**Test** - Unit tests for every movement edge case. - Simulate complete
matches. - Verify no invalid movement or stuck turns. - Test all six
dice values and path transitions.

**Exit gate:** Complete offline 1v1 and four-player matches can each be
played from start to finish using placeholder 2.5D visuals.

## Phase 3 --- Heist gameplay

**Build** - Treasure spaces and spawn rules. - Three treasure values. -
Carrying limit of two pickups per token. - Vault Gates and automatic
deposit. - Loot drops after elimination. - Loot pickup from dropped
treasure. - Secured and carried treasure UI.

**Test** - Verify treasure is never duplicated. - Verify deposit happens
only when a token crosses its own Vault Gate. - Verify loot drops and
can be collected. - Verify carrying capacity in every edge case. - Test
whether players understand carried versus secured loot.

**Exit gate:** The treasure-risk-vault loop is fun and understandable
without weapons.

## Phase 4 --- Four launch gadgets

**Build** - Blaster. - Dynamite. - Smoke Bomb. - Shield. - Two-gadget
player inventory. - Gadget pickup/spawn rules. - Target/range
indicators. - Gadget effects and feedback animations.

**Test** - Exhaustive interaction matrix for every gadget versus every
other gadget and normal capture. - Verify range, turn restrictions and
inventory cap. - Verify warning and countdown for Dynamite. - Verify
shield and smoke behaviour. - Bot simulations to detect overpowered
strategies.

**Exit gate:** Every gadget is understandable, useful and counterable.
No gadget dominates the match.

## Phase 5 --- Grand Heist and match pacing

**Build** - Grand Heist announcement and countdown. - Central
vault/chest activation. - Claim, carry, interception, drop and
deposit. - Match round cap. - Winner/tie-breaker logic. - Match summary
and rewards screen.

**Test** - Test event timing across short and long matches. - Verify
only one Grand Heist occurs. - Verify event state survives app restarts
and reconnects. - Verify all match-end conditions. - Tune the match
duration towards the 6--10 minute target.

**Exit gate:** The complete offline core game has a satisfying start,
middle and end.

## Phase 6 --- Visual and audio production

**Build** - Final 2.5D board environment and 3D props. - 3D token/thief
models and animations. - Dice, treasure and gadget models. - Vault and
Grand Heist environment/visuals. -
Capture, attack, shield, smoke and elimination effects. - UI polish,
sound effects and music. - Tutorial illustrations and onboarding.

**Test** - Visual readability at actual phone sizes. - Animation clarity
and duration. - Low-end device performance. - Accessibility through
contrast, labels and clear iconography. - Ensure effects never hide
game-critical information.

**Exit gate:** A polished single-device build is understandable without
developer explanation.

## Phase 7 --- Firebase and Cloud Run backend

**Build** - Firebase project and Authentication. - Firestore collections
and Security Rules. - TypeScript/Fastify Cloud Run service. - Firebase
ID-token verification. - Authoritative rules engine on the server. -
Match creation and private room codes. - Server-side dice and random
event generation. - Versioned, idempotent action API. - Action log and
match result persistence. - Cloud Logging, Monitoring and Secret
Manager.

**Test** - Authentication and authorization. - Firestore transaction
contention. - Duplicate and stale actions. - Forged requests and client
tampering. - Server restart and recovery. - Load test concurrent
matches.

**Exit gate:** The server can run and validate complete matches without
trusting the client.

## Phase 8 --- Online multiplayer and matchmaking

**Build** - Separate public matchmaking queues for 1v1 and four-player
contests. - Private rooms with host-selected format and invite codes/links. - Player-ready state. - Match start and turn
synchronization. - Reconnect and state resynchronization. - Turn timeout
and disconnected-player handling. - Optional bot replacement policy,
clearly disclosed. - Results and reward delivery.

**Test** - Two-device 1v1 matches and four-device matches. - Two
players submitting at the same time. - Network switching and temporary disconnection. - App killed and
reopened mid-match. - Player abandonment and timeout. - Matchmaking race
and duplicate-room tests. - Latency and backend cost under expected
load.

**Exit gate:** Both 1v1 and four-player online matches can be completed
reliably, with reconnect and identical authoritative results.

## Phase 9 --- Accounts, progression and economy

**Build** - Guest account and account linking. - Player name and
avatar. - XP, level and basic achievements. - Match coins and reward
ledger. - Daily missions only if they support the core loop. - Basic
cosmetic inventory. - Server-authoritative leaderboard. - Player
report/block tools and name moderation.

**Test** - Reward duplication and replay attacks. - Account
migration/linking. - Economy balance and inflation simulations. -
Leaderboard correctness. - Moderation and abuse cases.

**Exit gate:** Progression persists safely across devices and cannot be
manipulated by the client.

## Phase 10 --- Cloudflare R2, content delivery and operations

**Build** - R2 bucket and asset naming/versioning scheme. - Custom asset
domain and CDN configuration. - Cache headers and immutable versioned
assets. - Asset manifest and client version compatibility. -
Upload/release workflow from GitHub Actions. - Backup/restore procedures
for Firestore. - Operational dashboards and alerting. - Privacy policy,
terms and support contact.

**Test** - Asset download on slow networks. - Cache invalidation/version
upgrades. - R2 outage fallback for essential local assets. - Firestore
backup restore drill. - Secret rotation and deployment rollback.

**Exit gate:** Content can be updated safely and production operations
are observable and recoverable.

## Phase 11 --- Monetization and retention

**Build** - Google Play Billing for optional cosmetic purchases. - AdMob
integration, if ads are used. - Rewarded ads only as optional, clearly
disclosed rewards. - No forced ad during a turn or active match. -
Cosmetic dice, token and board themes. - Basic onboarding and
tutorial. - Firebase Analytics or chosen analytics event pipeline. -
Crash and performance monitoring.

**Test** - Purchase verification on the backend. - Restore purchases. -
Refund and chargeback handling. - Ad failure and offline behaviour. -
Consent and privacy requirements. - Retention, tutorial completion,
match completion and monetization metrics.

**Exit gate:** Purchases are verified, ads do not disrupt play and the
game remains fair without spending.

## Phase 12 --- Closed testing, launch and live operations

**Build** - Internal QA release. - Closed Google Play testing. - Bug-fix
and balance releases. - Store listing, screenshots, icon and trailer. -
Staged production rollout. - Support and incident response process. -
Ruleset/config versioning. - Seasonal cosmetic content pipeline (not a
new gameplay system at launch).

**Test** - Regression suite on every release candidate. - Real-device
testing across low-, mid- and high-range Android phones. - Full match
load tests. - Payment and account recovery tests. - Crash-free sessions,
match completion, reconnect and latency monitoring. - Review player
feedback and fix high-impact friction.

**Exit gate:** Launch only when stability, fairness, onboarding and
match-quality criteria are met.

------------------------------------------------------------------------

## 11. Initial analytics and success measures

Instrument events from the first playable build. Do not collect
unnecessary personal information.

Track: - Tutorial started/completed. - Matchmaking
started/succeeded/failed. - Match started/completed/abandoned. - Match
duration. - Tokens deployed, captured and eliminated. - Treasure
collected, carried, dropped and banked. - Gadget picked up and used. -
Grand Heist claimed and deposited. - Reconnect attempts and success. -
Turn timeouts. - Crash-free sessions and API errors.

Initial product questions: - Do players understand the difference
between carried and secured treasure? - Is the vault route worth
taking? - Are weapons exciting without being oppressive? - Does the
Grand Heist create a memorable contest? - Are matches finishing within
the target duration? - Do players choose to play another match?

Set numeric retention and monetization targets after the first closed
test has enough reliable data; do not invent targets before measuring a
baseline.

------------------------------------------------------------------------

## 12. Explicitly out of scope for version 1

-   Free-roaming 3D exploration or a fully navigable 3D world.
-   More than four launch gadgets.
-   Hero classes and token-specific abilities.
-   Complex card decks.
-   Kingdom-building meta-game.
-   Roguelike dungeon mode.
-   Battle Royale shrinking lava arena.
-   Team Survival / 2v2.
-   Voice chat.
-   Clans and guilds.
-   Tournaments and seasonal ranked ladders.
-   User-generated boards.
-   Trading or gifting premium items.
-   Real-money wagering or cash prizes.

These ideas can be reconsidered only after the core game demonstrates
strong playability and retention.

------------------------------------------------------------------------

## 13. Repository structure

Suggested starting structure:

``` text
ludo-heist/
├── client/
│   ├── project.godot
│   ├── scenes/
│   │   ├── app/
│   │   ├── board/
│   │   ├── tokens/
│   │   ├── ui/
│   │   └── effects/
│   ├── scripts/
│   │   ├── game/
│   │   ├── board/
│   │   ├── rules/
│   │   ├── networking/
│   │   └── ui/
│   ├── assets/
│   └── tests/
├── server/
│   ├── src/
│   │   ├── auth/
│   │   ├── matchmaking/
│   │   ├── matches/
│   │   ├── rules/
│   │   ├── economy/
│   │   └── admin/
│   ├── tests/
│   └── package.json
├── shared/
│   ├── api-contracts/
│   └── ruleset-spec/
├── infrastructure/
│   ├── cloud-run/
│   ├── firestore/
│   ├── cloudflare-r2/
│   └── github-actions/
├── docs/
│   ├── GAME_DESIGN.md
│   ├── RULES.md
│   ├── BACKEND_ARCHITECTURE.md
│   └── TEST_PLAN.md
└── README.md
```

The shared folder contains canonical board/ruleset specs (`board.json`,
`ruleset_v1.json`), API schemas, and deterministic **JSON contract test
vectors** (`input state + dice roll + action → expected output state`).
Both the Godot (GDScript) client and Fastify (TypeScript) authoritative
server execute the exact same JSON test vectors in CI so rules cannot
drift.

------------------------------------------------------------------------

## 14. Final locked decisions summary

  Decision                Locked choice
  ----------------------- -------------------------------------------------------
  Game name               **Ludo: Heist -- Battle Royale**
  Genre                   Multiplayer heist board game / Battle Royale
  Visuals                 2.5D stylised cartoon: 3D board and pieces, fixed elevated camera, 2D UI
  Engine                  Godot 4.x
  Language                GDScript
  First platform          Android
  Match sizes             2-player Heist Duel and 4-player Heist Battle Royale
  Tokens                  Four per player
  Main objective          Secure treasure and outlast opponents
  Victory                 Last player with active tokens; turn-cap tie-breakers
  Launch gadgets          Blaster, Dynamite, Smoke Bomb, Shield
  Gadget inventory        Two per player
  Treasure                Gold bag, Diamond chest, Royal treasure
  Special event           One Grand Heist per match
  Authentication          Firebase Authentication
  Durable database        Cloud Firestore
  Authoritative backend   Google Cloud Run
  Backend language        TypeScript / Node.js LTS
  Backend framework       Fastify
  Asset storage           Cloudflare R2
  Push notifications      Firebase Cloud Messaging
  Source control          GitHub
  CI/CD                   GitHub Actions
  Ads                     AdMob, optional and non-disruptive
  Purchases               Google Play Billing, cosmetics only
  Online architecture     Server-authoritative, turn-based HTTPS actions

## Final development rule

**Do not build the whole ecosystem at once.**

First prove that the offline core loop is fun:

**Roll → move → collect treasure → risk being attacked → deposit loot →
steal from opponents → survive → win.**

Then add gadgets, Grand Heist, online multiplayer, accounts,
progression, content delivery and monetization in that order.

The first milestone is not a beautiful menu or a working shop. It is
two complete, replayable, tested offline contests: one 1v1 Heist Duel
and one four-player Heist Battle Royale.
