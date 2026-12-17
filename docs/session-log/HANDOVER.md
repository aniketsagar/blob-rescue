# Handover

**Written:** 2026-12-17, after SESSION-027 (baby blast push).

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, reports/SESSION-027.md and docs/architecture/BLOB-RESCUE-PROTOTYPE.md. Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we stopped
Blast push is implemented and tested (SESSION-027), committed, not recorded as played by a person.

Owner priorities: (1) baby blast push (done), (2) movement-based scoring, (3) soft projectile jellies, (4) elemental bombs, (5) sticky jellies and combo chains, (6) blob materials.

**Waiting for the owner:**
1. Playtest: is the push strong enough? (`baby_push_*` on the scene root)
2. What should movement score? (suggested: distance after a push, capped per baby, paid only on rescue)

## Watch out for
- Bombs and babies share one `SoftBodyParams`; give bombs their own before softening them.
- Launch speed 1,150 px/s is close to the tier-0 speed cap of about 1,195.
- The push barely moves an enclosed baby (SESSION-027 §6); a baby on top of the blob stays there.
- Physics snapshot and the JellyPop base stay frozen.

## Git state
- `main`, pushed to `origin` (GitHub `aniketsagar/blob-rescue`, private).
- The blast push and the SESSION-026 and 027 records were committed after the inspection on 2026-12-17.

## Builds
- Windows: `E:\dev\builds\blob-rescue\win-3154bfd\build\blob-rescue.exe` (keep the `.pck` and `.dll` beside it). Make a new one with `pwsh tests/export_windows.ps1 -OutDir <empty folder>`.
- Phone (M52): `com.jellypop.blobrescue.release` from `c0032c8` [R]. This repository has no Android libraries built yet; Android export or install needs approval.

## Still open from before
- Owner to listen to `reports/SESSION-024-data/*.wav` and play the game; nobody has approved the sounds by ear.
- SESSION-023 §9 decisions: side openings, bomb size, the blob's look, music under the win jingle, the tall-screen fit.

## Gotchas
- **Build the native library first:** `pwsh rust/build.ps1`. A failed `~jelly_physics.debug.dll` copy on import means several Godot processes; rerun and check for `physics backend = rust`.
- **Godot:** use `E:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe` (the `.exe` folder name is real).
- **Tests:** `run_blob_tests.gd -- physics=rust|gdscript`. Windowed scripts can hang; run them under `timeout`.
- **Scratch scripts:** keep them out of `res://` or name them `.gd.txt`.
- **Test input:** pointer events at world y >= 770 never reach the game. The win and failure overlay blocks the top-bar Restart; use the panel's button.
- **Tools:** `adb` at `E:\Android\Sdk\platform-tools\adb.exe`; `ffmpeg` in `C:\work\ffmpeg\bin`; `gh` not logged in [R].
- **Docs:** LF line endings; session reports are append-only.
