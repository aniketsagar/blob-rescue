# SESSION-027: Milestone A1, baby blast push

## 1. Session Metadata
- Session: 027
- Date: 2026-12-17
- Objective: explosions push surviving babies (owner's Milestone A1 brief).
- Starting branch / commit: `main` / `d53b414` (SESSION-026 notes uncommitted)
- Ending commit: not committed

## 2. Objective and Scope
- Intended outcome: regression tests, then an impulse on surviving babies in `explode_at()`.
- Acceptance: damage and death unchanged; material does not block; own radius; fades with distance; no tunnelling; both backends agree.
- Out of scope: scoring, projectiles, elements, materials, combos, shared physics, JellyPop base, APKs, phone, commit, push.

## 3. Initial State
- `explode_at()` damaged the grid and killed; it applied no impulse (SESSION-026 §5).

## 4. Implementation Summary
- `scripts/gameplay/blob_rescue_game.gd`: exports `baby_push_radius` 90, `baby_push_speed` 350, `baby_push_falloff` 1.0, `baby_push_max_speed` 500; `baby_push_velocity()`, `_push_baby()`; called from `explode_at()` after the kill loop.
- `tests/run_blob_tests.gd`: 33 new checks (74 to 107): terrain damage of three fixed blasts, kill boundary, push direction, range, falloff, several babies, stacking, cap, dead babies, zero distance, one-cell wall and floor. The damage and kill-boundary checks passed on the unchanged game code first. No existing assertion changed.

## 5. Architectural Decisions
### D-027-1: push added to the mean velocity through `set_step_velocity()`
- Keeps momentum; makes the baby's velocity uniform, so wobble at that instant is dropped. Writing each particle would keep wobble but bypasses the interface.
### D-027-2: distance is measured centre to centre
- A survivor's centre is at least about 38 px from the blast, so the largest push a survivor gets is about 200 px/s, not 350.
### D-027-3: the cap never slows a baby
- Limit = the larger of `baby_push_max_speed` and the current speed.

## 6. Verification and Testing
| Check | Command / method | Result | Evidence |
|---|---|---|---|
| Blob suite, Rust | `run_blob_tests.gd -- physics=rust` | PASS 107/107 | `SESSION-027-data/blob_tests_rust.txt` |
| Blob suite, GDScript | `-- physics=gdscript` | PASS 107/107; same PASS/INFO lines except step cost | `blob_tests_gdscript.txt` |
| Native suite | `run_native_backend_tests.gd` | PASS 57/57 | console |
| Seeded play, 4 aimed + 4 random games | `sweep.gd.txt`, both backends, before and after | identical between backends | console |
| Seeded play, 100 aimed + 100 random, Rust | `sweep.gd.txt` | see below | `sweep_*.txt` |
| Push set to 0 | `speed=0` | totals identical to before | `sweep_push_zero.txt` |
| `cargo test` | | NOT RUN (no Rust change) | |
| Hands-on play, windowed check, Android | | NOT RUN | |

Seeded play, before / after (scripted shooting, not a person):
| | won | failed | unfinished at 25 shots | babies rescued |
|---|---|---|---|---|
| aimed | 2 / 2 | 98 / 97 | 0 / 1 | 98 / 101 |
| random | 0 / 0 | 7 / 11 | 93 / 89 | 28 / 25 |

No tick with a baby centre in a solid cell, and no baby left on top of the blob, in either run.

Travel of baby 0 from a settled pocket, without / with push (`travel.gd.txt`, Rust, px): left blast at 40: 7 / 32; at 55: 5 / 14; at 70: 2 / 3; above at 40: 0.5 / 3. Blasts below open the floor and the fall dominates.

## 7. Issues and Limitations
- The push is subtle in play (travel above). Whether it reads on screen is unverified.
- Not shown: that the push frees a baby through a side opening.
- Random play failed 11 games of 100 against 7; a sample this small does not establish a change [A].
- The win rate of the aimed script is very low before and after; it is a regression probe, not a difficulty measure.
- Tunnelling checked for one side wall and one floor position, up to 1,150 px/s.

## 8. Git Checkpoint
- `main` at `d53b414`; uncommitted: the two files above, docs, SESSION-026 and 027 reports and data.

## 9. Next Steps
- Owner playtests and judges the push strength; then movement scoring.

## 10. Session Summary
Blasts now push surviving babies, on both backends, with damage and death unchanged. The effect is small at the conservative starting values and needs playtesting.
