# Ludo: Heist — Battle Royale · Game Design (screens, navigation, art)

Rules are in [RULES.md](RULES.md). The visual target is the four images in
[art-reference/](art-reference/).

## 1. Screens

| Screen | File | Purpose |
|---|---|---|
| Main Menu | `client/scenes/app/MainMenu.tscn` | 3D vault scene, mode buttons, today's missions, level and coins |
| Pop-ups on the menu | MainMenu | Settings, Missions, Weekly Heist, Profile, Your data, diagnostics question |
| Shop | `client/scenes/app/Shop.tscn` | Hats, dice and boards for earned coins |
| Online lobby | `client/scenes/app/OnlineLobby.tscn` | Host or join on the same Wi-Fi; rooms and ranked quick match once a server is set |
| Pass & Play setup | `client/scenes/app/RoomSetup.tscn` | 1v1 or 4P, player or bot per seat |
| Match | `client/scenes/app/MatchScene.tscn` | Board, crew cards, banner, gadget slots, ROLL, die, emotes |
| Thief School | `client/scenes/app/School.gd` | Six lessons and the rule book, opened from the "?" on the menu |
| Lessons | `client/scripts/match/Lessons.gd`, `TutorialDirector.gd` | Fixed boards and dice, played inside the match screen. The first one is the guided first match |
| Rule book | `client/scripts/ui/RuleBook.gd` | All rules, numbers read from the ruleset. Also in the pause menu |
| Pause and results | MatchScene | Results show standings, rewards and a replay of the deciding move |

Features that can't work yet are not shown: internet play stays hidden until a server
address is set. The roadmap is in [WORLD_CLASS_PLAN.md](WORLD_CLASS_PLAN.md).

## 2. Navigation map

```text
MAIN MENU
  ├─ PLAY ────────────► first time: GUIDED MATCH, then 4P against three bots
  ├─ HEIST DUEL ──────► 1v1 against a bot
  ├─ ONLINE ──────────► LOBBY ─► ROOM ─► MATCH ─► back to the ROOM
  ├─ WEEKLY ──────────► what is different this week ─► MATCH
  ├─ PASS & PLAY ─────► SETUP ─► MATCH
  ├─ SHOP / missions / profile / Thief School / settings / sound
  └─ Android back: closes a pop-up, then quits

MATCH
  ├─ gear or back ► PAUSE ─► Resume, or Quit Match (two taps) ► MAIN MENU
  └─ match ends ► RESULTS ─► Watch the deciding move, Play Again or Main Menu
```

`client/autoload/AppRouter.gd` owns every scene change and the current match config.
`project.godot` sets `quit_on_go_back=false`, so each screen handles Android back itself.

### Big moments
A crown steal, a big catch or the winning bank pushes the camera in and slows time for a
moment. "Less motion" in Settings turns this off, with screen shake.

### Comfort and languages
Crew symbols, larger text, left-handed layout, less motion. Texts are written in English in
the code and translated by `client/data/i18n/<code>.json` (es, fr, pt, sw). To add a language,
add a file with the same keys and its name in `SettingsStore.LANGUAGES`; a test checks that
no text or placeholder is missing.

### Speed on cheap phones
Board pieces and props are merged into few meshes with low-detail versions
(`MeshMerger.gd`). `QualityTuner.gd` watches the frame time and lowers the resolution of the
3D board only, then shadows. Text stays sharp. Measure with `client/tools/measure_perf.gd`.

## 3. Art direction and layout

- **The board is the screen.** It is a tall rounded track (9 x 14.4 tiles) that fills the
  width of a portrait phone. In landscape it is turned a quarter and fills the height.
  `StageRig.frame_board()` solves the camera for whatever space the HUD leaves.
- **The human's home is always at the bottom**, next to the roll button. Crew cards sit
  inside the homes, so no screen space is spent on a separate scoreboard.
- **Layouts**: 1080x1920 portrait and 1920x1080 landscape, chosen by
  `client/autoload/DisplayManager.gd` and switched live. F11 or Alt+Enter is full screen.
- **2.5D**: stylised low-poly 3D, a narrow perspective camera (FOV 16) at a steep pitch,
  one shadowed key light, and a 2D HUD on top. Thieves and props lean toward the camera so
  their faces stay visible.
- Palette colours are converted from sRGB to linear in the Blender script. Skipping this
  step is what made the earlier art look washed out.
- Fonts are bundled: Lilita One (titles, buttons) and Fredoka (body), both under the OFL.
- Path tiles are cream, stars mark Deploy Tiles, and steel hatches are Vault Gates. Your
  hatch glows when one of your thieves carries loot.

## 4. Asset list (all generated; see the README's art pipeline)

| Asset | Source | Used by |
|---|---|---|
| `board_heist.glb` (plateau, path, lanes, bases, centre dais) | Blender from `board.json` | Match |
| `thief_{blue,green,yellow,red}.glb` | Blender | Match, Menu |
| `vault_hatch`, `safe_star`, `gold_stack`, `jail_grate`, `vault_door` (.glb) | Blender | Match, Menu |
| `gold_bag`, `diamond_chest`, `royal_treasure_chest`, `coin` (.glb) | Blender | Match, Menu |
| `gadget_crate`, `blaster`, `dynamite_bundle`, `smoke_bomb`, `shield_emitter` (.glb) | Blender | Match |
| `dice_bevelled.glb` | Blender | Match |
| `avatar_*.png`, `icon_*.png` | Blender renders | HUD, Menu, Room Setup |
| `ui_*.png` | `tools/ui/generate_ui_icons.py` | HUD, Menu |
| `app_icon.png`, `icon_android_*.png` | `client/tools/make_icon.gd` | App icon |
| `client/assets/audio/*.wav` (18 effects, 2 music loops) | `tools/audio/generate_audio.py` | everywhere |
