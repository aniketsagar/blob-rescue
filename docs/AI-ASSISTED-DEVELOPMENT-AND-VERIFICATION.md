# AI-Assisted Development and Verification

How JellyPop is developed with Claude Code, and what counts as evidence that something works. This is a living document; amend it when the process changes, and note the change in the session report.

## Roles

**Claude Code**
- Inspects the repository and current state before proposing anything.
- Proposes plans with scope, files, risks, acceptance criteria and tests.
- Implements approved scope only, runs the checks, and reports results honestly, including failures.
- Maintains the session log, baseline and architecture docs.
- Flags assumptions, trade-offs and scope changes instead of deciding them silently.

**Project owner**
- Sets goals and priorities, and approves or rejects plans.
- Challenges architecture and assumptions, and reviews diffs.
- Performs and reports manual playtests, especially on physical devices. *Feel* (wobble, squishiness, responsiveness, difficulty) is judged by a person, not inferred from metrics.
- Decides when to commit, branch and release.

## Workflow: INSPECT → PLAN → APPROVE → IMPLEMENT → TEST → REVIEW → CHECKPOINT

| Stage | What happens |
|---|---|
| Inspect | Read `CLAUDE.md`, `docs/session-log/README.md`, `BASELINE-STATUS.md` and the latest report. Check `git status`. Read the relevant source. Re-verify important claims instead of trusting summaries |
| Plan | Objective, relevant files, approach, alternatives, risks, acceptance criteria, required tests |
| Approve | Wait for explicit approval before substantial or multi-file work. An explicit "just implement it" from the owner counts as approval for that bounded scope |
| Implement | Narrow, convention-following changes. No drive-by refactors, new dependencies or speculative abstractions |
| Test | Run focused automated checks, then broader ones. Use a windowed or manual check for visual and interactive behaviour |
| Review | Re-read the diff as a skeptical maintainer: regressions, edge cases, unintended changes, doc accuracy |
| Checkpoint | Session report, baseline update, docs, `git status`, next increment |

If new evidence invalidates the plan, stop and explain. Don't expand the scope silently.

## Code quality expectations

- Typed GDScript, clear names, focused scripts, and documented physics maths.
- Physics (`scripts/physics/`) and rendering (`scripts/rendering/`) stay independent.
- No allocations in per-tick physics loops; reuse packed arrays.
- Keep it simple: a working, understandable implementation beats a clever one.
- Optimize when measured: profile (`tests/profile_physics.gd`) before optimizing, and record the before and after numbers.

## Testing requirements

For any change to physics, input or scenes, the minimum is:

1. `--headless --path . --import` and `--headless --path . --editor --quit` with no script or resource errors.
2. `tests/run_tests.gd` passes with exit code 0. Add or adjust checks for new behaviour. A test must be able to fail: check observable outcomes, not implementation details.
3. Visual or interactive changes: run `tests/capture_screens.gd` and actually look at the screenshots.
4. Feel and gameplay changes: give the owner a manual test plan (steps, expected result, what counts as failure), and record their feedback as manual evidence.

If a test fails, investigate it and classify it as **related**, **unrelated** or **inconclusive**. Never hide it. If a failure is caused by a bug in the test itself, say so explicitly and explain the fix.

## Verification standards

| Tag | Use when |
|---|---|
| **[V] Verified current** | Inspected or executed against the current code in this session. Cite the command, test, file or screenshot |
| **[R] Reported earlier** | Taken from an earlier report and not re-run now |
| **[A] Assumption** | Expected or inferred, but not demonstrated |

Distinguish the kind of evidence: **automated** (tests, headless runs), **runtime visual** (screenshots Claude inspected), **manual** (a human played it), and **reported by another person or tool**. A screenshot from a scripted run is not a manual playtest. Desktop performance is not mobile performance.

## Recording decisions and assumptions

- Record significant decisions in the session report (decision, reasoning, alternatives, trade-offs, future implications) and summarize them in the baseline. Trivial details are not decisions.
- Rejected approaches are worth recording, so they aren't re-proposed without new evidence.
- Deferred tuning and feel decisions stay closed until new playtest evidence arrives.
- List assumptions explicitly as [A] until verified.

## Git practices

- Never commit, push, rebase, reset or delete without explicit instruction.
- When asked to commit: commit only related changes, use a concise message, and record the hash in the session report.
- `.godot/` is ignored. `*.uid` and `*.import` files **are** source and should be committed with their scripts and assets.
- Report `git status` at every checkpoint and identify any changes that predate the session.

## Documentation requirements

- `docs/session-log/reports/SESSION-NNN.md`: one per substantial session, append-only.
- `docs/session-log/BASELINE-STATUS.md`: the concise current state, updated after meaningful changes.
- `docs/architecture/`: updated when the structure or algorithms change.
- `README.md`: updated when run, control or tuning instructions change.
- Documents describe the actual code and reference real paths and functions. Never paste whole source files.
