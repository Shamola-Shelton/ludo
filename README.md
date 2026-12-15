# Ludo: Heist — Battle Royale

**Steal. Attack. Escape. Get rich.**

A **2.5D** stylised cartoon Ludo-inspired heist battle royale built in **Godot 4.x** (3D Mobile renderer + fixed elevated camera + 2D Control UI) supporting both **2-player Heist Duel (1v1)** and **4-player Heist Battle Royale** contests. Online matches are decided by a server that runs the same rules code as the game.

## Repository Layout
- `client/` — Godot 4.x 2.5D mobile-first client (`1080×1920` portrait, 3D Mobile renderer + 2D UI)
- `server/` — packs the online server from the client's rules code, plus a Dockerfile
- `shared/ruleset-spec/` — Canonical board topology (`board.json`) and 1v1/4P ruleset (`ruleset_v1.json`)
- `shared/api-contracts/` — JSON schemas & rules test vectors
- `tools/` — generators for the board, 3D models, icons and sound

## Design docs
- [docs/RULES.md](docs/RULES.md): the locked rules as the engine implements them (Phase 0)
- [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md): screens, navigation map, art direction, asset list
- [docs/BALANCE.md](docs/BALANCE.md): pacing and gadget balance results from bot simulations
- [docs/WORLD_CLASS_PLAN.md](docs/WORLD_CLASS_PLAN.md): audit of what was wrong, what is fixed, and the roadmap
- [docs/ONLINE.md](docs/ONLINE.md): how online play works and how to host it
- [docs/PRIVACY.md](docs/PRIVACY.md): privacy policy draft
- [docs/SHOP.md](docs/SHOP.md): coins on the server, entry and prizes, Google sign-in, purchases and Premium
- [docs/ADS.md](docs/ADS.md): the advertising plan and what the owner has to set up
- [docs/FIREBASE.md](docs/FIREBASE.md): force update, analytics, crash reports, push messages
- [docs/store/listing.md](docs/store/listing.md): store texts and pictures
- [docs/art-reference/](docs/art-reference/): original visual target

## Running Headless Tests (Godot 4)
Add `-- --quick` to run 50 bot matches per format instead of 1,000 (the full run takes several minutes, so run it in the background).

Pacing tuner: `godot --headless --path client --script res://tools/tune_sim.gd -- 200 [variant ...]` plays bot matches under the ruleset variants listed in `client/tools/tune_sim.gd` and prints how they end.
```powershell
& "C:\Users\USER\Downloads\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path "c:\Users\USER\Documents\Ludo\client" -s res://tests/run_tests.gd
```

## Board & Art Pipeline (Blender → Godot)
The board topology (49 node ids, `next`/`links`, seats, spawns) is the locked Phase 0 spec.
Its **geometry** is generated: a tall rounded 36-tile loop that fills a phone screen, with straight coloured
lanes from each Vault Gate into the central Royal Vault.

1. `python tools/board/generate_board.py`: writes `board.json` (root, `shared/ruleset-spec/`, `client/data/`)
   with continuous `pos` coordinates and validates that the loop is contiguous.
2. Blender builds every model *from that board.json* and renders the HUD icons:
   ```powershell
   & "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" -b --factory-startup --python tools/blender/generate_heist_assets.py -- --models --icons
   ```
   Outputs `client/assets/models/*.glb` (board_heist, thieves, loot, gadgets, vault door, hatches)
   and `client/assets/ui/icons/*.png` (crew avatars, coin, loot, gadget icons).
3. Re-import in Godot (`--headless --import`), then review screens:
   ```powershell
   & $godot --path client --resolution 1080x1920 -s res://tools/capture_screens.gd -- <out_dir> 4
   ```

The launch picture comes from `tools/make_splash.gd`, and `tools/model_sheet.gd` draws every model
close up for review (both run with `godot --path client -s res://tools/<file> -- <out.png>`).

The app icon (the board set up for a match, with the die) comes from
`godot --path client -s res://tools/make_icon.gd -- client/assets/ui`. To review the Thief School,
`res://tools/capture_lessons.gd -- <out_dir> [WxH] [language] [lesson]` saves a picture of every step.

After changing a model, a shop colour or the board builder, run `godot --path client -s res://tools/bake_meshes.gd` (with a window, not headless). It writes the merged meshes to `client/assets/models/baked/` so a match opens without building them; the rules tests fail when the bake is out of date. After changing the home scene (`MenuHero3D.gd`), run `client/tools/capture_hero.gd` the same way.

UI icons come from `python tools/ui/generate_ui_icons.py`, and sound and music from `python tools/audio/generate_audio.py`.

## Playing on desktop
The game is portrait. Phones are locked to it, and on a computer it opens in a portrait window as
tall as the screen. F11 or Alt+Enter switches to full screen. A window that is wider than tall gets
the landscape layout.

## Testing the match screen
Plays whole matches through simulated mouse clicks, resizing the window on the way, and
fails if the screen stalls or a click does nothing:
```powershell
& $godot --path client -s res://tests/play_match_scene.gd -- 12 <optional screenshot dir>
```
The twelve matches cover local play, all six Thief School lessons, the weekly heist and an online
match with a dropped connection. Tests and tools never write to your real settings or profile.

## Testing online play
Four clients play a real server over local connections that drop at random:
```powershell
& $godot --headless --path client -s res://tests/online_test.gd -- 50
```
The server for internet play is the JavaScript one in `server/cloudflare/`. It has its own copy of
the rules, so **change rules in both places** and run the comparison described in
[docs/ONLINE.md](docs/ONLINE.md).

To run a Godot server by hand: `& $godot --headless --path client -s res://server/server_main.gd -- 8910`

## Measuring speed
```powershell
& $godot --path client -s res://tools/measure_perf.gd -- 30 1080x1920
```

## Android build
Builds use Gradle because of Firebase. Once per computer, install the template first: in the editor,
**Project > Install Android Build Template**.

`client/export_presets.cfg` has an **Android** preset (arm64 + armv7, debug-signed with the
editor's debug keystore; Android SDK, JDK 21 and the 4.7.2 export templates are already set
up on this machine):
```powershell
& $godot --headless --path client --export-debug "Android" ../build/android/ludo-heist-debug.apk
adb install -r build/android/ludo-heist-debug.apk
```

## Screen review at other aspect ratios
`capture_screens.gd` takes an optional size, e.g. a 20:9 phone or a 3:4 tablet:
```powershell
& $godot --path client -s res://tools/capture_screens.gd -- <out_dir> 4 1080x2400
& $godot --path client -s res://tools/capture_screens.gd -- <out_dir> 4 1536x2048
```
Add a language and `large` to check translations and large text: `4 1080x1920 fr large`.
