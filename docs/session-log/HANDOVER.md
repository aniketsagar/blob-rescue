# Handover

**Written:** 2026-12-03, at the end of SESSION-018. Everything is committed and pushed to `origin/main`.

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/JELLYPOP-MVP.md, SESSION-017 and SESSION-018 (RUST-PHYSICS-ENGINE.md and SESSION-015/016 for physics and the phone). Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we are
- **The JellyPop MVP is the main scene** (`scenes/main/jellypop_game.tscn`): bottom launcher with aiming guide, 7 tiers, merges and chain merges, combo, Jelly Grip, static platforms, danger-line and launcher-jam game over, pause/restart, saved best score, HUD. Design: `docs/architecture/JELLYPOP-MVP.md`.
- **Audio:** the only asset in `sound/` (a music track) loops as background music; event sounds are synthesised tones; collisions and buttons are silent; a Sound On/Off button on the pause screen is saved with the best score.
- **Commits on `main`, pushed:** `bb10b6e` MVP, `5182142` audio, `73dc9a2` export-script fix (APKs now include `sound/`) and SESSION-018, `132149e` status correction, plus this handover.
- **Checks:** 118 game checks pass on both backends with identical output; lab, render, backend and collision suites and quick parity pass. The solvers were not changed in SESSION-017/018.
- **On the phone** (Galaxy M52 5G, SM-M526B, Android 13): the release APK built from `5182142` is installed as `com.jellypop.rustgame.release` (update in place, data kept). Clean cold start on the Rust backend, no errors in logcat; an adb smoke test passed (shot, merge, pause, sound toggle, restart).
- **Nobody has played it by hand or listened to it yet.** Android's audio service shows the output running, which does not prove the music is audible.
- The Jelly Lab is unchanged; run it with `--path . res://scenes/main/jelly_lab.tscn`.

## Next steps
1. **Owner: play on the phone with sound on** (`docs/MANUAL-TEST-CHECKLIST.md`, G1 to G19): touch feel, music and effect balance, back key, home and return, screen lock then resume.
2. Tune from the playtest: gameplay in `scripts/gameplay/jellypop_config.gd` and `jelly_tiers.gd`, music level in `GameSfx.MUSIC_VOLUME_DB`.
3. Candidates once played: animated merges; effect recordings if the owner provides them; a mixed-size collision suite.
4. Owner decisions: release signing (the APKs use the debug keystore), other devices, whether Web or iOS are first-release platforms.

## Known gaps
- `reports/SESSION-018.md` §8 lists the export fix and the report as uncommitted; they were committed in `73dc9a2` right after. Correct it with a dated note if the report is revised.
- Screen lock then resume has never been run on the phone (it has a secure lock that adb cannot unlock).
- Other devices and Android versions, a 16 KB-page device, the full parity set on ARM64 and debug APKs on a device are not tested.
- iOS, macOS, Linux and a native Web build do not exist; Web runs the GDScript fallback.
- Rendering, not physics, limits a moving pile of 24 to 32 jellies on the phone (SESSION-015).

## Left out of the commits on purpose
`session-info.md` (personal note), `export_presets.cfg` (Godot defaults; the export script writes its own preset), `rust-migration.md` (the owner's migration brief), `images/tangled-1.png` and the generated `images/*.import` files. They are untracked and untouched.

## Gotchas
- **Build the native library first:** `pwsh rust/build.ps1` (add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone). Without it the game runs on GDScript; the log line `SoftBodyWorld: physics backend = rust` confirms Rust. A first headless `--import` crashes unless `.godot/extension_list.cfg` lists the extension; the build script writes it.
- **APKs:** `pwsh tests/android/export_apk.ps1 -Kind game -OutDir <empty folder>` exports the last commit (add `-WorkingTree` for uncommitted changes); keep outputs under the ignored `build/`. Install with `adb install -r` to keep app data.
- **Changing the solver:** both implementations, then parity, backend tests and the collision suite.
- **Audio in headless runs:** nothing plays (the dummy driver never frees playbacks); `GameSfx.play_counts` counts effects for tests. `stream_paused` only sticks while a playback is active, so headless tests check `GameSfx.music_running()`.
- **adb input on the M52 (1080x2400):** screen = world x 2.25, with world y offset by about 213 px (the extra height is above the play area). Launcher about (540, 2030); pause button (990, 81); pause screen Resume / Sound / Restart about (540, 1100 / 1269 / 1437). The USB connection dropped once in SESSION-018; check the cable if adb loses the device.
- **CPU cap on the M52:** after 8 to 11 minutes of load the fast cores drop to 1.77 GHz; compare phone timings only within the same CPU state (SESSION-015).
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; the CLI is the `..._console.exe` inside it.
- **Docs:** LF line endings; session reports are append-only (dated corrections).

## Machine and phone state
- Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865`, Rust target `aarch64-linux-android` (`docs/architecture/ANDROID-TOOLCHAIN.md`).
- Phone: `com.jellypop.rustgame.release` (the game, from `5182142`) and `com.jellypop.rustbench.release` installed; settings unchanged.
- Not under git: `rust/target`, `bin/windows`, `bin/android`, and `build/` (APKs in `build/jellypop-game-5182142/apk/`).
