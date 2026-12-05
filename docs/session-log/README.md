# Session Log

This folder preserves development context across Claude Code sessions.

| File | Purpose | Mutability |
|---|---|---|
| `BASELINE-STATUS.md` | The **current**, authoritative project state | Updated after every meaningful change |
| `reports/SESSION-NNN.md` | Record of one substantial development session | **Append-only**; never rewritten |
| `HANDOVER.md` | Short "pick up here" note for the next session: resume prompt, open decisions, gotchas | Replaced when work pauses |
| `reports/SESSION-NNN-data/` | Raw logs and measurements behind a report | Append-only |

Methodology and verification standards: `../AI-ASSISTED-DEVELOPMENT-AND-VERIFICATION.md`.
Rust physics migration: engine description in `../architecture/RUST-PHYSICS-ENGINE.md`; the checkpoint reports (SESSION-006 to SESSION-014) are in the original soft-body-exp repository at commit 3609629 and in the Jelly Physics Sandbox repository. Reports in this repository: SESSION-017, 018, 023, 024 and SESSION-025 onwards.
Architecture: `../architecture/`.

## Starting a session

1. Read `/CLAUDE.md`, `HANDOVER.md`, this file, `BASELINE-STATUS.md` and the highest-numbered report.
2. Run `git status` and `git log --oneline -5`. Compare them with the baseline's recorded checkpoint.
3. Summarize: current state, latest milestone, outstanding work, blockers, next step.
4. Agree on the scope with the project owner before implementing.

## Ending a session

1. Create the next report, `reports/SESSION-NNN.md`, numbered sequentially and zero-padded to 3 digits.
2. Update `BASELINE-STATUS.md`.
3. Update the architecture docs and `README.md` if affected.

## Evidence classification

| Tag | Meaning |
|---|---|
| **[V]** Verified current | Directly inspected or tested in the current project state. Cite the evidence |
| **[R]** Reported earlier | Reported in an earlier session and not re-verified this session |
| **[A]** Assumption / unverified | An inference or expectation not established by implementation or testing |

Test result labels: **PASS**, **FAIL**, **NOT RUN**, **PARTIAL** (partially verified).

At the start of a new session, every [V] claim in an older document becomes [R] until it is re-checked.

## Corrections

Old reports are history. If a report is found to be wrong, record the correction in the current session's report, under *Issues and Limitations → Corrections to earlier reports*. Optionally, append a dated note at the end of the old report:

```
---
**Correction (SESSION-00X, YYYY-MM-DD):** <what was wrong, what is true, evidence>
```

Never edit the original text.

## Report template

```markdown
# SESSION-NNN: <short title>

## 1. Session Metadata
- Session: NNN
- Date: YYYY-MM-DD
- Objective: <one line>
- Starting branch / commit: <branch> / <hash or "none">
- Ending commit: <hash or "not committed">

## 2. Objective and Scope
- Intended outcome:
- Acceptance criteria:
- Explicitly out of scope:

## 3. Initial State
- Relevant existing implementation:
- Known issues at start:
- Architectural context:

## 4. Implementation Summary
- Features implemented:
- Files created / modified:
- Key classes and functions:
- Technical details:

## 5. Architectural Decisions
### D-NNN-1: <decision>
- Reasoning / Alternatives / Trade-offs / Future implications

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|

## 7. Issues and Limitations
- Bugs found / fixed / outstanding, limitations, technical debt, unverified assumptions
- Corrections to earlier reports (if any)

## 8. Git Checkpoint
- Branch, commit, files changed, diff summary, working tree status

## 9. Next Steps
- Immediate next task / remaining milestone tasks / blockers / recommended increment

## 10. Session Summary
<2-4 sentences>

## 11. Revision History and Corrections (optional)
<Only if this report is revised after it was first written: what changed, in which commit, with the original wording quoted>
```
