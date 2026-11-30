# Handover

**Written:** 2026-12-01, after the Rust physics migration (checkpoints 0 to 8).

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/RUST-PHYSICS-ENGINE.md and SESSION-014. Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we are
- Branch `feature/rust-physics-engine`, pushed. **Not merged;** `main` is still `6aba44a`.
- The Jelly Lab runs physics in Rust; the GDScript solver remains as reference and fallback.
- Everything achievable on this Windows machine is done and verified (`reports/SESSION-006.md` to `SESSION-014.md`).
- **Android device validation is pending and nobody has playtested.** The brief allows completion only with that marked pending; nothing may be claimed about Android behaviour or speed.
- **Your earlier work is still uncommitted:** SESSION-004 and SESSION-005 (including the renderer change), the audit, verification and profiling documents, and the other untracked files. The previous handover, about the profiling, is saved as `docs/session-log/HANDOVER-before-rust-migration.md` (untracked); its phone gotchas still apply.

- Committed documents refer to the audit, verification, profiling, SESSION-004 and SESSION-005 documents. Those are **not in git**: a clone elsewhere will not have them until they are committed.

## Next steps (each needs the owner)
1. **Connect the M52** and run the device tests in `reports/SESSION-012.md` §6.6: native binaries first (parity and solver speed), then the app. About 30 minutes with the phone unlocked and untouched.
2. Work through `docs/MANUAL-TEST-CHECKLIST.md`.
3. Compare the phone results with the targets (16 and 24 jellies ≤ 4 ms, 32 ≤ 6 ms). Rendering is unchanged and was a separate limit.
4. Decide: merge to `main`; what to commit of the earlier work; whether to publish a signed release.

## Gotchas
- **Build first:** `pwsh rust/build.ps1`. Without the library the game still runs, on GDScript, with only a logged error and warning; check the HUD says `(rust)`.
- A first `--import` crashes at exit unless the extension is already listed in `.godot/extension_list.cfg`; the build script does that.
- **Changing the solver:** both implementations, then parity, backend tests and the collision suite.
- **Switching to `main`:** Git refuses while `docs/architecture/soft-body-architecture.md` has uncommitted changes. Do not force it. On `main`, ignored build outputs (`rust/target`, `bin/`) show as untracked.
- An Android export of the repository needs the `import_etc2_astc` line in `project.godot`, which is one of the uncommitted changes. `export_apk.ps1` adds it to its copy.
- The device script (`tests/android/run_on_device.ps1`) has never run against a phone.
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; the CLI is the `..._console.exe` inside it.
- Line endings are LF. Old reports are append-only.

## Machine changes made
Android NDK r29 in `E:\Android\Sdk\ndk\29.0.14206865` and the Rust target `aarch64-linux-android`. Details and removal: `docs/architecture/ANDROID-TOOLCHAIN.md`.

## Not under git
Build outputs (`rust/target`, several GB; `bin/windows`, `bin/android`). Test APKs and logs from this work were in the temporary session folder and may be gone; the scripts recreate them. Raw benchmark and soak data is in `docs/session-log/reports/SESSION-0NN-data/`.
