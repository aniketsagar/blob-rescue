# Handover

**Written:** 2026-11-22, end of SESSION-001 · **Resume:** 2026-11-23 (next session = SESSION-002)

This file is the short "pick up here" note between sessions. Replace it at the end of each session. History belongs in `reports/`, and the current state in `BASELINE-STATUS.md`.

## How to resume
Start the new Claude Code session with:

> Read CLAUDE.md, docs/session-log/HANDOVER.md, BASELINE-STATUS.md and SESSION-001. Check git status, then give me a context summary. Don't start implementing.

Claude Code should then verify the git state (below) and wait for scope approval.

## Where we are
- **Milestone 1 (Jelly Lab):** implemented and automatically verified. It has **not been hand-playtested**.
- **Milestone 2 (Jelly Merge Lab):** not started. No scope is agreed; the owner explicitly said not to start it yet.
- **Documentation system:** in place. That's `CLAUDE.md` and `docs/`, with the [V]/[R]/[A] evidence tags and append-only reports.

## Git state at handover [V]
- Branch `main`; local HEAD = `origin/main` = `54bbfaa` (verified with `git fetch` + `git rev-parse`).
- Commits:
  - `49be99c`: the whole project
  - `ce1fe6c`: docs checkpoint
  - `54bbfaa`: docs consistency audit
- This file and the small `CLAUDE.md` / `docs/session-log/README.md` edits that reference it were committed and pushed on the owner's instruction, as one documentation-only commit after `54bbfaa`. A file can't contain its own hash, so see `git log -1`. The expected state tomorrow is a clean tree with HEAD = `origin/main`. Verify with `git status -sb`.

## Verification state
| Evidence | Status |
|---|---|
| Headless editor load and main-scene run, no errors | PASS [V] on 2026-11-22; becomes [R] tomorrow |
| `tests/run_tests.gd`: 44/44 | PASS [V] on 2026-11-22; becomes [R] tomorrow |
| Windowed screenshots (`tests/capture_screens.gd`), inspected by Claude | PASS [V] on 2026-11-22; becomes [R] tomorrow |
| Hands-on mouse/touch play by a person | **NOT RUN** |
| Android / iOS / Web | **NOT RUN** |

Quick re-check tomorrow, about 1 minute:
```bash
G="/e/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
"$G" --headless --path . --script res://tests/run_tests.gd   # expect "ALL TESTS PASSED"
```

## Open decisions (owner)
1. **Feel of the defaults** (squish, wobble, settle time ~3.5 s, drag strength). This needs a playtest; the steps are in SESSION-001 §9.
2. **Face orientation:** faces currently rotate with the body (physically faithful, but they look sideways after rolling). Should they stay upright instead?
3. **Milestone 2 scope:** tiers, merge trigger, the merge sequence (compress → absorb → expand → wobble), VFX/SFX. Whether to include the drop and container mechanic now or later.
4. Whether jelly stacking needs firmer collisions (deep-penetration push-out, inter-jelly friction) before Milestone 2.

## Recommended next action
1. The owner playtests the Jelly Lab (F5 in the editor, or `Godot_v4.7.2-stable_win64.exe --path .`) and reports how it feels, plus decisions 1, 2 and 4.
2. Claude records the feedback, and proposes a small tuning increment if one is needed (INSPECT → PLAN → APPROVE).
3. Then plan Milestone 2. Present the plan; don't implement until it's approved.

## Gotchas worth knowing
- **Godot path:** `E:\Godot_v4.7.2-stable_win64.exe` is a *folder*. Use `...\Godot_v4.7.2-stable_win64_console.exe` for the CLI.
- **Packed-array aliasing:** physics hot loops write through locals (`var pos := body.positions`). In Godot 4.7.2 these share storage with the body. Don't "fix" this by adding copies, and never `duplicate()` in a hot loop.
- **Input injection in tests:** use `root.push_input(event, true)` (local coordinates). Without `true` the window stretch transform is applied and clicks miss.
- **The "Stiffness" parameter means firmness** (shape matching). Perimeter springs are `edge_stiffness` ("Edge stretch"). This rests on measured sweep data (SESSION-001, D-001-2).
- **Performance budget:** about 5 ms of physics per tick for 10 jellies on the desktop. Measure with `tests/profile_physics.gd` before optimizing anything.
- **Screenshots:** the first frames of a windowed run are slow (~5 FPS), so wall-clock-timed captures run ahead of the physics. Judge impact behaviour from the headless test.
- **Docs:** a file can't record its own commit hash; refer to `git log` for the latest docs-only commit. Old reports are append-only; corrections go in a revision section with the original wording quoted.
