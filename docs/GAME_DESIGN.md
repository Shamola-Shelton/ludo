# Ludo: Heist — Battle Royale · Game Design (screens, navigation, art)

Rules are in [RULES.md](RULES.md). The visual target is the four images in
[art-reference/](art-reference/).

## 1. Screens (offline build, Milestone 3)

| Screen | File | Purpose |
|---|---|---|
| Main Menu | `client/scenes/app/MainMenu.tscn` | 3D vault diorama with the four crews, profile/currency pills, mode buttons, help, settings, mute |
| How to Play (modal) | MainMenu | 60-second rules guide |
| Settings (modal) | MainMenu | Sound effects on/off, bot turn speed |
| Room Setup | `client/scenes/app/RoomSetup.tscn` | Pick 1v1 or 4P and toggle each seat between Human and Bot |
| Match | `client/scenes/app/MatchScene.tscn` | Board, crew cards, ribbon banner and timer, gadget slots, ROLL and die |
| Pause (overlay) | MatchScene | Resume, sound, Quit Match (two-tap confirm) |
| Match Over (overlay) | MatchScene | Winner, reason, standings, Play Again, Main Menu |

Placeholders for later phases: the coin and gem pills and player level (Phase 9), and
Cosmetics, Leaderboard and Missions (shown as "coming soon").

## 2. Navigation map

```text
             ┌──────────── Android back: quit app
             ▼
        MAIN MENU ── (?) How to Play ─┐  back closes the modal
          │  │  └── (⚙) Settings ─────┘
          │  │
          │  └─ PRACTICE ─────────────────────────────┐ (1v1 vs bot, straight in)
          │                                           │
          └─ BATTLE ROYALE / HEIST DUEL / PRIVATE ──► ROOM SETUP ── START ──► MATCH
                                                      │ ▲                   │  │
                                   back / ← BACK ─────┘ │                   │  ├─ ⚙ / back ► PAUSE ─ Resume ─► MATCH
                                         (to Main Menu) │                   │  │              └─ Quit ×2 ─► MAIN MENU
                                                        │                   │  └─ match ends ► MATCH OVER
                                                        │                   │                   ├─ Play Again ─► MATCH (same setup)
                                                        │                   │                   └─ Main Menu / back ─► MAIN MENU
```

`client/autoload/AppRouter.gd` owns every scene change and the current match config.
`project.godot` sets `quit_on_go_back=false`, so Android back is handled by each screen
as shown above instead of closing the app.

## 3. Art direction

- **2.5D**: stylised low-poly 3D board and pieces, a fixed orthographic camera (yaw 45°,
  pitch −54°) that frames the board as a diamond, and a 2D Control HUD on top.
- Godot Mobile renderer, one shadowed key light plus a fill light, glow, and a linear
  tonemapper with saturation 1.12 to keep the crew colours vivid.
- Crew colours: Blue `#2E86DE`, Green `#2ECC71`, Yellow `#F1C40F`, Red `#E74C3C`.
  Inactive seats are grey and locked behind a jail grate.
- Path tiles are cream. Deploy tiles use the crew colour, Vault Gates a lighter crew
  colour under a crew-coloured arch, and lanes the crew colour.

## 4. Asset list (all generated; see the README's art pipeline)

| Asset | Source | Used by |
|---|---|---|
| `board_heist.glb` (plateau, path, lanes, bases, centre dais) | Blender from `board.json` | Match |
| `thief_{blue,green,yellow,red}.glb` | Blender | Match, Menu |
| `vault_gate_arch.glb`, `jail_grate.glb`, `vault_door.glb` | Blender | Match, Menu |
| `gold_bag`, `diamond_chest`, `royal_treasure_chest`, `coin` (.glb) | Blender | Match, Menu |
| `gadget_crate`, `blaster`, `dynamite_bundle`, `smoke_bomb`, `shield_emitter` (.glb) | Blender | Match |
| `dice_bevelled.glb` | Blender | Match |
| `avatar_*.png`, `icon_*.png` | Blender renders | HUD, Menu, Room Setup |
| Sound effects | synthesised at runtime (`AudioManager.gd`) | everywhere |

Not made yet: music, real sound effects (Phase 6), and a font file (the HUD currently
uses a system-font fallback list).
