# Handover

**Written:** 2026-12-03, after SESSION-018 (MVP committed, background music, release APK installed on the M52). The SESSION-016 state below still holds for the physics and Android work.

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/JELLYPOP-MVP.md, SESSION-017 and SESSION-018 (RUST-PHYSICS-ENGINE.md and SESSION-015/016 for physics and the phone). Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we are
- **JellyPop MVP:** `scenes/main/jellypop_game.tscn` is the main scene (launcher, 7 tiers, merges, combo, Jelly Grip, platforms, game over, best score), committed as `bb10b6e`; background music and the Sound setting as `5182142`; the `export_apk.ps1` fix (copies `sound/`) and SESSION-018 as `73dc9a2`. None of these commits is pushed yet. 118 game checks pass on both backends. The release APK is installed on the M52 and passed an adb smoke test; **nobody has played it or listened to it yet**. Run it with `--path .`; the lab with `--path . res://scenes/main/jelly_lab.tscn`. Since the main scene changed, `export_apk.ps1 -Kind game` and `export_windows.ps1` now build the game.
- `main` (and `origin/main`) contains everything: the Rust solver and GDExtension, the backend switch, the Jelly Lab on Rust, the benchmarks, the Android build and test scripts, the renderer's redraw invalidation (SESSION-005), the profiling tools (SESSION-004), the audit documents, and the SESSION-015 phone evidence. The branch `feature/rust-physics-engine` points at the same commit.
- The Jelly Lab runs physics in Rust when the library is built; the GDScript solver remains as reference and fallback.
- **Android has been validated on one phone only** (Galaxy M52 5G, Android 13): parity, speed, two 25-minute sustained runs and adb-driven lifecycle checks pass (`reports/SESSION-015.md`). **It is not declared production ready.**

## Still outstanding (each needs the owner or more devices)
0. **Play the MVP** on the phone with sound and on desktop (`docs/MANUAL-TEST-CHECKLIST.md`, G1 to G19), tune.
1. **Screen lock then resume** on the phone: lock, wait, unlock, check that the jellies are drawn and move. Not run because the phone has a secure lock and cannot be unlocked over adb.
2. **Hands-on playtest** on desktop and phone (feel, touch, the back key, the renderer at epsilon 0.05), then `docs/MANUAL-TEST-CHECKLIST.md`.
3. Other devices and Android versions, a 16 KB-page device, a release-signed build (the test APKs use the debug keystore), the full parity set on ARM64, debug APKs on a device.
4. iOS, macOS, Linux and a native Web build do not exist yet; Web runs the GDScript fallback.
5. Rendering is the limit for a moving pile of 24 or 32 jellies (script time 11 to 20 ms per frame), not physics (1 to 2 ms). Decide the jelly count and frame rate before spending effort there.
6. Observed, not investigated: the back key quits without confirmation; game state is not saved; a tangled jelly seen once after a scripted drag in the 2026-11-30 phone profiling; one 12 ms tick in a phone run.

## Left out of the commits on purpose
`session-info.md` (a personal session-resume note), `export_presets.cfg` (Godot defaults; the docs say it is not committed), `rust-migration.md` (the owner's migration brief, which SESSION-006 mentions), `images/tangled-1.png` and the generated `images/*.import` files. They are still in the working tree, untouched.

## Gotchas
- **Build first:** `pwsh rust/build.ps1` (add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone). Without the library the game still runs, on GDScript; check the HUD says `(rust)`. Godot 4.7.2 crashes at the end of a first headless `--import` unless `.godot/extension_list.cfg` already lists the extension; the build script writes it.
- **Changing the solver:** both implementations, then parity, backend tests and the collision suite.
- **Phone tests** (`tests/android/run_on_device.ps1`, tools in `reports/SESSION-015-data/tools/`): the phone must be unlocked and plugged in; the scripts set "stay awake while charging" and restore it. Reading `adb shell date` shows the phone's clock about 55 s ahead of the PC. `export_apk.ps1` exports the last commit unless given `-WorkingTree`.
- **CPU cap on the M52:** after about 8 to 11 minutes of continuous load the fast cores drop to 1.77 GHz (about 1.35x slower) although battery temperature and Android's thermal status show nothing; it lifts within about a minute of the load stopping. Compare phone numbers only within the same CPU state (`/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq`, or `limitCPUFreq` in logcat). Older phone details: `HANDOVER-before-rust-migration.md`.
- **adb drag tests:** the floor is at about y = 1990 on the 1080x2400 screen; start drags above it, inside a jelly.
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; the CLI is the `..._console.exe` inside it.
- **Docs:** line endings are LF; old reports are append-only (add dated corrections). A new input to `JellyRenderer._draw()` must be compared in `_needs_redraw()` or call `invalidate()`.

## Machine and phone state
- Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865` and the Rust target `aarch64-linux-android` (`docs/architecture/ANDROID-TOOLCHAIN.md`).
- The phone has `com.jellypop.rustgame.release` and `com.jellypop.rustbench.release` installed (test builds; `adb uninstall <package>` removes them). Its settings are as before the tests.
- Not under git: build outputs (`rust/target`, `bin/windows`, `bin/android`). Raw phone data is in `reports/SESSION-015-data/`; the older profiling folder `E:\dev\projects\jellypop-profiling\` is outside the repository.
