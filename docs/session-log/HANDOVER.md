# Handover

**Written:** 2026-12-05, at the repository split (SESSION-025).

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, docs/architecture/BLOB-RESCUE-PROTOTYPE.md, SESSION-023, SESSION-024 and SESSION-025. Check git status, then give me a context summary. Don't implement anything until I approve.

## Git state
- `main` = the split commit (tag `split`); its parent is `3609629` from `soft-body-exp` (tag `split-base`). History and hashes are unchanged.
- No remote. GitHub publication needs separate approval.
- The original soft-body-exp repository at commit 3609629 is the historical source for reports and documents not included here.

## Where we are
- Blob Rescue prototype with audio (SESSION-023, SESSION-024); no gameplay change at the split.
- Frozen copies of the JellyPop game base and of the physics; do not edit the physics here (see `CLAUDE.md`, `PHYSICS_VERSION.md`).

## Next steps
1. Owner review of the split.
2. Owner, listening: the WAVs in `docs/session-log/reports/SESSION-024-data/` (launch, explosion, rescue, death, win), then the game on desktop and on the phone's speaker. To tune levels, use the `Sfx` node's `*_volume_db` exports.
3. Owner, playing on the M52: is the dig-and-rescue loop fun? Tunables are on the scene root: `explosion_radius`, `explosion_damage`, `baby_kill_distance`, `baby_count` and the blob size.
4. Owner decisions (SESSION-023 §9).

## Gotchas
- **Build the native library first:** `pwsh rust/build.ps1` (add `-Android -NdkHome E:\Android\Sdk\ndk\29.0.14206865` for the phone). Not in git: `rust/target`, `bin/windows`, `bin/android`.
- **Rust library load:** with several Godot processes running, an import can log "Failed to open `~jelly_physics.debug.dll`". Rerun; check for `SoftBodyWorld: physics backend = rust`.
- **Tests:** `run_blob_tests.gd` takes `-- physics=rust|gdscript`. Headless runs count sound events but play nothing; real audio needs the windowed `run_blob_audio_check.gd -- <out_dir>` (needs an audio device; run it under `timeout`).
- **Audio analysis:** `ffmpeg` (in `C:\work\ffmpeg\bin`) with `ebur128` and `volumedetect` measures loudness and peaks.
- **APKs:** `pwsh tests/android/export_apk.ps1 -OutDir <absolute empty folder>`; package `com.jellypop.blobrescue` (installs next to JellyPop, over the existing Blob Rescue app).
- **adb:** not on PATH. Use `E:\Android\Sdk\platform-tools\adb.exe`.
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a folder; use the `..._console.exe` inside it.
- **Docs:** LF line endings. Session reports are append-only (addenda go at the end).
