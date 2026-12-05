# SESSION-025: repository split, Blob Rescue extracted from soft-body-exp

## 1. Session Metadata
- Session: 025
- Date: 2026-12-05
- Objective: give the Blob Rescue prototype its own repository.
- Starting branch / commit: `main` / `3609629` in `soft-body-exp` (tag `split-base` here)
- Ending commit: the split commit on `main` (tag `split`). Its hash cannot be written inside itself; `git rev-parse split` gives it.

## 2. Objective and Scope
- Intended outcome: an independently buildable and testable repository with the full history of `soft-body-exp` (hashes unchanged), pruned to the approved manifest in one split commit.
- Acceptance criteria: the tree equals the approved manifest plus the agreed edits; import, editor load, Rust build, `cargo test`, the Blob Rescue suite on both backends and the native smoke test pass with the Stage 0 counts; physics hashes equal the source and the other two repositories.
- Explicitly out of scope: gameplay, physics or refactoring changes (including decoupling Blob Rescue from the JellyPop game base); GitHub publication; remotes; Android installs; changes to `soft-body-exp`.

## 3. Initial State
- Source: `soft-body-exp` at `3609629` (SESSION-024 docs). One repository holding the merge game, Blob Rescue, the puzzle sandbox, the Jelly Lab and the physics.
- The owner's uncommitted and untracked files in `soft-body-exp` (22 entries, including `SESSION-024-data/blob_audio_mix.wav`) were deliberately excluded and left untouched.

## 4. Implementation Summary
- Method (owner decision D3, option D): `git clone --no-local` of `soft-body-exp`, origin remote removed, `git rm` of every file outside the approved manifest, the agreed edits, one commit.
- Manifest: 179 tracked files before the edits (309 removed), from `classify.py` at the split (game-specific 15, shared physics 70, shared infrastructure 40, current docs 13, historical reports and data 33, tests and build 8). Reports kept here: SESSION-017 and 018 (the inherited game base and `GameSfx`), SESSION-023 and 024 with their data; the others stay in `soft-body-exp`.
- Kept as a frozen copy: the JellyPop game base that `BlobRescueGame` extends and loads (`jellypop_game.gd` and its closure, `game_sfx.gd`, the music). Not included: the merge game's scene, HUD and effects, which Blob Rescue does not use.
- Removed: the merge-game scene, HUD, effects and tests; the Jelly Lab; the puzzle sandbox; the physics tooling; `docs/MANUAL-TEST-CHECKLIST.md` (owner decision).
- Edits (agreed):
  - `project.godot`: `config/name="Blob Rescue"`, description, main scene `res://scenes/main/blob_rescue.tscn`;
  - `tests/android/export_apk.ps1`: only Blob Rescue (`com.jellypop.blobrescue`, unchanged package ID); `-Kind` kept as an optional parameter whose only value is `blob`; the main-scene replacement removed because the project's main scene is already Blob Rescue;
  - `tests/export_windows.ps1`: the `.EXAMPLE` that used `res://tests/lab_soak.tscn` replaced; behaviour unchanged;
  - `docs/architecture/RUST-PHYSICS-ENGINE.md` line 7: the relative link to `../MANUAL-TEST-CHECKLIST.md` replaced by an explicit reference to soft-body-exp at `3609629` (owner decision);
  - `docs/session-log/README.md`: the line listing SESSION-006 to 014 now points to where those reports are;
  - `CLAUDE.md`, `README.md`, `docs/session-log/BASELINE-STATUS.md`, `docs/session-log/HANDOVER.md`: rewritten for this repository, with the archive pointer;
  - new `PHYSICS_VERSION.md` and this report.
- No code under `scripts/`, `scenes/`, `rust/` or `bin/` changed.

## 5. Architectural Decisions
### D-025-1: frozen physics snapshot and frozen game base
- The canonical physics is Jelly Physics Sandbox; this repository carries a snapshot of `3609629` and does not edit it; syncing needs explicit owner approval.
- The JellyPop game base is copied as it was at `3609629`. Replacing it with a slim Blob Rescue base is a possible later increment that needs its own approval.

## 6. Verification and Testing
- Before the split (Stage 0, clean clone of `3609629`) [V at that commit]: Blob Rescue 74/74 on Rust and GDScript; native 57/57; `cargo test` 58 passed; import and editor load clean.
- After the split: the gates (history, import, editor load, Rust build, `cargo test`, the Blob Rescue suite on both backends, the native smoke test, physics hashes, git status) run on the committed tree. Their results are not part of this commit; they are recorded in the owner's consolidated migration report and are to be appended here as a dated addendum after the owner's review.
- Not run at the split: the windowed `run_blob_audio_check.gd`.

## 7. Issues and Limitations
- Historical reports and design documents mention reports that are not in this repository; they are unchanged and resolved by the archive pointer.
- On desktop, `user://` moves from `app_userdata/JellyPop` to `app_userdata/Blob Rescue` because the project name changed (Blob Rescue saves nothing it needs to keep).

## 8. Git Checkpoint
- Branch `main`; parent `3609629`; tags `split-base` (`3609629`) and `split` (the split commit). No remote.

## 9. Next Steps
- Owner review; GitHub publication and any Android work need separate approval.

## 10. Session Summary
Blob Rescue was split out of `soft-body-exp` with the full history, pruned to the approved manifest in one commit, with only the agreed edits, a frozen copy of the JellyPop game base and a frozen physics snapshot recorded in `PHYSICS_VERSION.md`.

---
**Addendum (2026-12-06): post-split validation.** Appended after the owner approved Stage 1; the text above is unchanged.

Split commit: `2b324abbf10a9632eddf0c63515cd8261563e4d1` (tag `split`), parent `36096296fbc9a216674e18339c17eedd71403d75` (tag `split-base`). Gates run on the committed tree on 2026-12-05 with `C:\...\scratchpad\gates.sh` (logs kept outside the repository):

| Check | Command / method | Result |
|---|---|---|
| History | `git rev-list 3609629` compared with soft-body-exp | PASS: 31 commits; all 30 source commits present with identical hashes; root `49be99c`; no remote |
| Physics hashes | `git rev-parse HEAD:<path>`, `git diff 3609629 HEAD -- rust scripts/physics bin/jelly_physics.gdextension` | PASS: `rust/` `56bd2324418e624b2e82fc08f5df24eb5832b889`, `scripts/physics/` `160c3bffaeef0a1fe2863019ce6d10e633a2674c`, `bin/jelly_physics.gdextension` `901a8b2316fef24845ea8ce3391e5cec40451713`; identical to `3609629`, Jelly Physics Sandbox and JellyPop |
| Rust build | `pwsh rust/build.ps1` | PASS (exit 0; debug and release DLLs) |
| Rust tests | `cargo test --manifest-path rust/Cargo.toml` | PASS: 58 passed, 0 failed |
| Import / editor load | `--headless --import`, `--headless --editor --quit` | PASS: exit 0, 0 script or parse errors |
| Blob Rescue `run_blob_tests.gd` | `-- physics=rust` / `-- physics=gdscript` | PASS: 74/74 / 74/74 (31 of them audio event checks; headless, nothing is played) |
| Native `run_native_backend_tests.gd` | | PASS: 57/57 |
| Git status after the gates | `git status --porcelain` | clean (ignored build outputs only: `.godot/`, `bin/windows/`, `rust/target/`) |

Every count equals the Stage 0 baseline at `3609629`. **NOT RUN:** the windowed audio check `run_blob_audio_check.gd` (last result 33/33 [R, SESSION-024]), parity, collision, backend comparison and render checks (they belong to Jelly Physics Sandbox), listening and a hands-on playtest. The commit that adds this addendum also updates `BASELINE-STATUS.md`; no code change.
