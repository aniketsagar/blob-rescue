# Baseline Status

**Last updated:** 2026-12-17 (SESSION-027: baby blast push)
**Evidence tags:** [V] verified, with the session that did it · [M] measured · [R] reported earlier and not re-run · [A] assumption. Treat [V] items as [R] in later sessions until they are re-checked. History lives in `reports/`; this file describes the current state.

The original soft-body-exp repository at commit 3609629 is the historical source for reports and documents not included here.

## 0. Summary

Blob Rescue is a playable prototype. It was split out of `soft-body-exp` at `3609629` with history and commit hashes preserved (SESSION-025). It runs on a frozen copy of the JellyPop game base (`BlobRescueGame extends JellyPopGame`) and a frozen physics snapshot from the Jelly Physics Sandbox repository (`PHYSICS_VERSION.md`).

| Area | State |
|---|---|
| Gameplay (SESSION-023) | Static material-grid blob with 3 babies; bombs carve permanent openings; babies fall into the safe zone; a bomb touching a baby, or a blast within 14 px of its edge, fails the level; rescuing every baby wins [R, SESSION-023]. Hands-on play by a person: not recorded |
| Blast push (SESSION-027) | Surviving babies are pushed away from blasts (radius 90 px, 350 px/s at the centre, cap 500); damage and death unchanged; effect in play is small; not played by a person [V, 2026-12-17] |
| Audio (SESSION-024) | `BlobSfx extends GameSfx`: the music loops through win, failure and Restart (loop end 101.9 s); five synthesised effects; independent Music and SFX toggles (on, not saved); scene-scoped `BlobRescue` limiter bus (ceiling −1 dBFS) [R, SESSION-024]. **How the sounds sound: NOT VERIFIED** (owner to listen to `reports/SESSION-024-data/*.wav`) |
| Physics | Snapshot of `3609629`; Rust backend when the library is built, GDScript otherwise; tree hashes in `PHYSICS_VERSION.md` |
| On the Galaxy M52 | Release APK from `c0032c8` installed as `com.jellypop.blobrescue.release`; starts on Rust, HUD renders, Android reports its audio player started [R, SESSION-024 §13]. Hands-on play and listening NOT RUN |
| Windows export | `tests/export_windows.ps1` writes `build\blob-rescue.exe`. Fixed on 2026-12-16: it left out `sound/`, so exported builds had no music. The fixed build was launched from outside the repository and driven by scripted window input: music, toggles, bombs, rescue, win, failure, restart, pause and clean exit PASS, stderr empty [V, 2026-12-16] |
| Android export | `tests/android/export_apk.ps1` (package `com.jellypop.blobrescue`, debug keystore); no release signing |

## 1. Verification status

- **Stage 0 baseline, source commit `3609629`** (clean clone, SESSION-025) [V at that commit]: `run_blob_tests.gd` 74/74 on Rust and GDScript; `run_native_backend_tests.gd` 57/57; `cargo test` 58 passed; import and editor load clean.
- Windowed `run_blob_audio_check.gd` 33/33 (peak −1.0 dBFS, no clipping) [R, SESSION-024]; not re-run at the split.
- **After the split** (split commit `2b324ab`, run 2026-12-05) [V, SESSION-025 addendum]: Rust build PASS; `cargo test` 58 passed; import and editor load exit 0 with 0 script errors; `run_blob_tests.gd` 74/74 on Rust and GDScript; native 57/57; physics hashes identical to `3609629`. Equal to the Stage 0 baseline. The windowed audio check was not re-run.

- **SESSION-026** [V, 2026-12-16]: `run_blob_tests.gd` 74/74 on Rust and GDScript; native 57/57; `cargo test` 58. Windowed audio check not run.

- **SESSION-027** [V, 2026-12-17]: `run_blob_tests.gd` 107/107 on Rust and GDScript; native 57/57; `cargo test` and windowed audio check not run.

## 2. Known bugs and limitations

- The blob never moves; the fluid look comes only from the shader, and the outline is wavy at the 16 px cell size.
- Freeing a baby through a side opening is not shown (the blast push is small), and bombs are the same size as babies.
- Firing while a baby falls can kill it.
- A baby placed on top of the blob stays there, neither rescued nor failed [V, SESSION-026].
- The music is a song with a fade-out ending, not a seamless loop; the wrap goes from the fade to the intro.
- On the phone's tall screen the game area sits low, with a wide empty band under the top bar.
- The frozen game base still contains the merge-game code (merge rules, combo, Jelly Grip, save data, wall adhesion), switched off through hooks.
- Intermittent "ObjectDB instances leaked at exit" on windowed exits [R].

## 3. Git status and latest checkpoint

- Split commit on `main` (tag `split`), parent `3609629` (tag `split-base`). Remote `origin`: `github.com/aniketsagar/blob-rescue` (private), published on 2026-12-06.

## 4. Immediate next steps

1. Owner: playtest the blast push and judge its strength; then movement scoring (SESSION-026 §9, question 2).
2. Owner: listen to the WAVs, then play Blob Rescue on desktop and the M52.
3. Owner decisions (SESSION-023 §9): side openings, bomb size, the blob's look, music under the win jingle, the tall-screen fit.
