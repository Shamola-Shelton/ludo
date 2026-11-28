# Ludo: Heist — Battle Royale

**Steal. Attack. Escape. Get rich.**

A **2.5D** stylised cartoon Ludo-inspired heist battle royale built in **Godot 4.x** (3D Mobile renderer + fixed elevated camera + 2D Control UI) supporting both **2-player Heist Duel (1v1)** and **4-player Heist Battle Royale** contests, backed by a server-authoritative **TypeScript + Fastify + Firebase/Cloud Run** architecture.

## Repository Layout
- `client/` — Godot 4.x 2.5D mobile-first client (`1080×1920` portrait, 3D Mobile renderer + 2D UI)
- `server/` — TypeScript + Fastify authoritative Cloud Run backend (Milestone 4)
- `shared/ruleset-spec/` — Canonical board topology (`board.json`) and 1v1/4P ruleset (`ruleset_v1.json`)
- `shared/api-contracts/` — JSON schemas & cross-engine contract test vectors
- `infrastructure/` — Cloud Run, Firestore rules, R2, and CI workflows

## Design docs
- [docs/RULES.md](docs/RULES.md): the locked rules as the engine implements them (Phase 0)
- [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md): screens, navigation map, art direction, asset list
- [docs/art-reference/](docs/art-reference/): visual target

## Running Headless Tests (Godot 4)
Add `-- --quick` to run 50 bot matches per format instead of 1,000 (the full run takes 20+ minutes, so run it in the background).

Pacing tuner: `godot --headless --path client --script res://tools/tune_sim.gd -- 200 [variant ...]` plays bot matches under the ruleset variants listed in `client/tools/tune_sim.gd` and prints how they end.
```powershell
& "C:\Users\USER\Downloads\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path "c:\Users\USER\Documents\Ludo\client" -s res://tests/run_tests.gd
```

## Board & Art Pipeline (Blender → Godot)
The board topology (49 node ids, `next`/`links`, seats, spawns) is the locked Phase 0 spec.
Its **geometry** is generated: a rounded-square 36-tile loop with straight coloured lanes from
each Vault Gate into the central Royal Vault, matching `docs/art-reference/`.

1. `python tools/board/generate_board.py`: writes `board.json` (root, `shared/ruleset-spec/`, `client/data/`)
   with continuous `pos` coordinates and validates that the loop is contiguous.
2. Blender builds every model *from that board.json* and renders the HUD icons:
   ```powershell
   & "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" -b --factory-startup --python tools/blender/generate_heist_assets.py -- --models --icons
   ```
   Outputs `client/assets/models/*.glb` (board_heist, thieves, loot, gadgets, vault door, arches)
   and `client/assets/ui/icons/*.png` (crew avatars, coin, loot, gadget icons).
3. Re-import in Godot (`--headless --import`), then review screens:
   ```powershell
   & $godot --path client --resolution 1080x1920 -s res://tools/capture_screens.gd -- <out_dir> 4
   ```

## Android build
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
