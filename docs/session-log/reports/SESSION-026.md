# SESSION-026: Windows export fix and inspection for the next gameplay phase

## 1. Session Metadata
- Session: 026
- Date: 2026-12-16
- Objective: check the standalone Windows build, then inspect the code for the next gameplay phase.
- Starting branch / commit: `main` / `3154bfd`
- Ending commit: `d53b414` (export fix, pushed). This report and the handover are not committed.

## 2. Objective and Scope
- Intended outcome: a playable standalone build; then an inspection-only assessment (no code changes).
- Owner priorities for the next phase: (1) baby blast-push physics, (2) baby movement-based scoring, (3) soft-body behaviour for projectile jellies, (4) elemental explosive jellies, (5) sticky jellies and combo chains, (6) blob materials with different destruction and interaction properties.
- Explicitly out of scope: shared physics, JellyPop functionality, APK export, implementing any priority before the owner agrees.

## 3. Initial State
- `tests/export_windows.ps1` did not copy `sound/`: the build ran without music while the script reported success.

## 4. Implementation Summary
- `tests/export_windows.ps1`: copies `sound/`; the executable is `blob-rescue.exe` (commit `d53b414`, with a `BASELINE-STATUS.md` update).
- Build: `E:\dev\builds\blob-rescue\win-3154bfd\build\` (logs and screenshots in `..\test-run\`; not in git).
- No gameplay or physics code changed.

## 5. Findings from the inspection
[V] = checked in code or run today; [A] = assumption or design judgement.

**Current behaviour [V]**
- Babies and bombs are tier-0 soft bodies (12 particles, radius 24), told apart by `BlobRescueGame._roles`. They share one `SoftBodyParams` instance (`JellyTiers`).
- `explode_at()` damages the grid, rebuilds the changed rows and applies the kill check. It applies no impulse: a blast beside a baby moved it 0.2 px in one tick.
- Damage: `1.4 x (1 - d/56)` per cell, instant. Death: bomb contact, or a blast centre within 14 px of the baby's edge; material does not shield. Rescue: centroid y >= 610.
- A blast does not affect other bombs. A shot reaches the blob underside in 15 ticks and explodes on first contact (48 x 48 on its last tick, no visible squash).
- `BlobField` holds one float per cell; no material types or resistance.
- No score is shown; `_submit_best()` is overridden to do nothing.

**Constraints [V unless tagged]**
- Softer bombs need their own `SoftBodyParams`, or babies soften too.
- Speed cap of a tier-0 body is about 1,195 px/s; launch speed is 1,150. More particles lower the cap (calculated, not tested).
- Kicks of 200 to 1,200 px/s in 8 directions never got baby 0 out of its closed pocket (at most 31 px of travel), both backends. Thinned walls not tested.
- A baby placed on top of the blob rested there for 10 s: neither rescued nor failed. That it can still be dug out from below is [A].
- Contacts between bodies ignore elasticity and friction (GDScript solver; [A] for Rust).
- GDScript costs 16 ms per tick in this scene, Rust 0.3 ms.
- [A] None of the six priorities needs a change to the physics snapshot or the JellyPop base.

**Proposed design [A], not yet agreed**
- Impulse in `explode_at()` after the kill check, survivors only, added to the current velocity through `set_step_velocity()`; its own push radius and strength exports.
- Later: a bomb-type record passed to `explode_at()`; a next-tick queue for triggering other bombs; a per-cell material array in `BlobField` with its own mask texture. Sticky can pin particles as `WallAdhesion` does, releasing when the cells underneath are destroyed.
- Order: regression tests, blast push, scoring, soft projectiles, sticky then chains, materials, fire/ice/electric.

**Missing tests to add first:** damaged-cell snapshot for fixed blasts; kill boundary just inside and outside 14 px; detonation on wall, floor, ceiling and fuse; surviving baby's velocity after a blast; hard kicks against thinned walls; same outcome on both backends for a fixed shot script; two bombs in flight.

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Windows export after the fix | `tests/export_windows.ps1` | PASS | 0 errors in the export log |
| Standalone play | launched outside the repository, scripted window input | PASS: music, toggles, bombs, win 3/3 (19 bombs), failure, restart, pause, exit 0, empty stderr | build's `test-run\` |
| Blob suite | `run_blob_tests.gd -- physics=rust` / `gdscript` | PASS 74/74 / 74/74 | `SESSION-026-data/blob_tests_*.txt` |
| Native suite | `run_native_backend_tests.gd` | PASS 57/57 | console |
| Rust tests | `cargo test` | PASS 58 | console |
| Probes | `SESSION-026-data/probe.gd.txt`, both backends | run; results in section 5 | console |
| Windowed audio check | `run_blob_audio_check.gd` | NOT RUN | |
| Listening, hands-on play, Android | | NOT RUN | |

## 7. Issues and Limitations
- The export script's missing `sound/` is fixed. Findings in section 5 are otherwise unaddressed.

## 8. Git Checkpoint
- Branch `main` at `d53b414` (= `origin/main`). Uncommitted: this report, `SESSION-026-data/`, `HANDOVER.md`, `BASELINE-STATUS.md`.

## 9. Next Steps
- Owner answers: should blob material block the push (suggested: no, at first)? What should movement score (suggested: distance travelled after a push, capped per baby, paid only on rescue)?
- Then, on approval: regression tests plus blast push.

## 10. Session Summary
The Windows export was fixed, verified and pushed. The code was inspected for the next gameplay phase; blast push with regression tests is the recommended first increment and awaits approval.
