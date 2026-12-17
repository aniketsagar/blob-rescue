# Handover

**Written:** 2026-12-18, after SESSION-029 (explosion feedback).

This is the short "pick up here" note. History belongs in `reports/`, current state in `BASELINE-STATUS.md`. Replace this file when work pauses.

## How to resume
> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md, reports/SESSION-029.md and docs/architecture/BLOB-RESCUE-PROTOTYPE.md. Check git status, then give me a context summary. Don't implement anything until I approve.

## Where we stopped
Explosion effects are written, tested on the PC, committed and pushed to `main`. The build is installed on the M52 and launches. **Waiting for the owner's playtest** (size of the blast, shake, smoke, sound, stutter). The before and after performance measurement is **not done**.

## Next
1. Get the playtest feedback and tune (`scripts/rendering/explosion_fx.gd`).
2. Measure, with the phone connected, unlocked and left alone:
   `pwsh tests/perf/run_android.ps1 -OutDir E:\dev\builds\blob-rescue\s029-device -Runs @{before='E:\dev\builds\blob-rescue\s029-perf-before\apk\jellypop-blob-release.apk'; after='E:\dev\builds\blob-rescue\s029-perf-after\apk\jellypop-blob-release.apk'}`
3. After tuning, rebuild into an empty folder with `tests/android/export_apk.ps1 -WorkingTree`, and rebuild the after-perf APK too. The installed build is `E:\dev\builds\blob-rescue\s029-game\apk\jellypop-blob-debug.apk`.
4. Commit further changes only with the owner's approval. `sprite/` is untracked on purpose.

## Agreed direction
Fun first, then depth, replayability, physics. Later: bomb budget, handcrafted levels, ricochet bomb (rubber bounces it), keeping the contact bomb. Rescue stays "physically enter the safe zone". Leave baby physics alone.

## Watch out for
- Physics snapshot and the JellyPop base stay frozen.
- Export scripts copy a fixed list of folders; a new top-level folder must be added to both.
- Windowed scripts can hang; run them under `timeout`.
- Android native libraries are now built in `bin/android/` (not in git).
- Still open: listening to the sounds, `README.md` out of date, no tests for fuse, floor or ceiling detonation or two bombs in flight.
