# Verification of the Physics Algorithm Audit

**Date:** 2026-11-28. **Verifies:** `docs/architecture/PHYSICS-ALGORITHM-AUDIT.md` (left unchanged). **Code:** working tree at `6aba44a` plus the uncommitted SESSION-004/005 changes.
**Type:** read-only review of four areas, with small scratch measurements outside the repository.

Evidence labels, as in the audit:

| Label | Meaning here |
|---|---|
| **[M]** | Measured in this verification (desktop, Godot 4.7.2 editor binary, headless) |
| **[R]** | Reported earlier (SESSION-004/005 or the audit's own measurements), not re-run |
| **[C]** | Derived from reading the current source |
| **[E]** | Estimate calculated from [M]/[R] numbers |
| **[H]** | Hypothesis or assumption, untested |
| **[U]** | Unknown |
| **[X]** | External documentation (none consulted for this verification) |

---

## 1. Executive summary

| Area | Verdict |
|---|---|
| Recovery-pass accounting | **Confirmed.** 3,968 is exactly one round. Settled scenes run one round; a second round runs only after a recovery (up to 46% of substeps while dragging). Maximum is 7,936 at 32 bodies. |
| Phone estimates (27 / 41 ms) | **Reproducible, but the upper end of a range.** Four methods give about **26–27 ms** at 24 and **37–41 ms** at 32 (settled). The speed-up needed for 6 ms at 32 is about **6.2–6.8x**. |
| 60 FPS frame budget | **Wrong in the audit.** None of its three rows fits 16.7 ms once other overhead is counted. At 32 all-moving jellies the renderer script needs at least **2.3x**, or **3.6x** with a 2.5 ms reserve, even with the optimistic render-server figure. |
| Optimization estimates | **A1 was understated, A3 overstated.** A1+A2+D1 is about **10–15%** of the desktop tick settled and **12–20%** dragging (audit: 9–13%). A3 adds only about 0.1–0.5 ms beyond A1+A2, and only in active scenes. A4 is not exact. |

The audit's direction survives: the listed GDScript fixes reach no target, and 24 and 32 moving jellies need both much faster physics and cheaper rendering. The 16-jelly case needs **more** than the audit stated.

**How this was checked.** Source reading; recalculation from the stored SESSION-004/005 data and the audit's raw scratch files; three scratch measurements:

| Experiment | Purpose | Check |
|---|---|---|
| Instrumented recovery-round loop in a scratch `soft_body_world.gd` (all calls still run, in order), 4–32 bodies, settled and dragging, 120 and 300 ticks | rounds per substep; which second-round calls a dirty-pair rule could skip | state hashes identical to an untouched copy in all 28 runs [M] |
| Unit costs, 2 runs: rejected calls inside the real step loops (bodies far apart), one pair-list build, one `iteration_stiffness` call | net value of A1 and D1 | two runs within about 5% (one pair-list case differed by 35%) [M] |
| `Rect2.has_point` with non-finite input | safety of reordering for A2 | [M] |

No full profiling campaign, and nothing on the phone.

---

## 2. Recovery-pass accounting

### 2.1 What the code does [C]

`soft_body_world.gd`, lines 111–118:

- `recovery_passes` (default 2, exported 1–4) is the **maximum number of recovery rounds** after each contact pass. No scene or game script overrides it; some tests can.
- One round loops over every unordered pair and calls `recover_embedded` in **both directions**: B(B−1) calls.
- After a round, `if recovered == 0: break`. With the default of 2, round 2 runs only if round 1 recovered at least one particle. There is no round 3.
- The early exit is exact: if nothing was recovered, nothing was written, so a repeat would find the same nothing.
- With `contact_passes` = 1 (default) and 4 substeps: one round = 4·B(B−1) calls per tick; the maximum is twice that.
- `PhaseProfiler` replicates the same loop.

### 2.2 What the counters mean [C]

`REC_CALLS` is incremented on entry to `recover_embedded`, before any early return. It counts **actual calls**, including those rejected by the AABB test. It is not a theoretical maximum.

### 2.3 Maximum, measured and early exit

Calls per tick. "2nd round" is the share of substeps that ran round 2.

| Bodies | Pairs | One round [C] | Maximum, 2 rounds [C] | Settled, 120 and 300 ticks [M] | Dragging, 120 ticks [R][M] | Dragging, 300 ticks [M] | 2nd round, dragging 120 / 300 [M] |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 4 | 6 | 48 | 96 | 48 | 48.0 | 48.0 | 0% / 0% |
| 8 | 28 | 224 | 448 | 224 | 228.2 | 231.5 | 1.9% / 3.3% |
| 10 | 45 | 360 | 720 | 360 | 379.5 | 389.1 | 5.4% / 8.1% |
| 12 | 66 | 528 | 1,056 | 528 | 621.5 | 644.6 | 17.7% / 22.1% |
| 16 | 120 | 960 | 1,920 | 960 | 1,296.0 | 1,268.8 | 35.0% / 32.2% |
| 24 | 276 | 2,208 | 4,416 | 2,208 | 2,962.4 | 2,815.2 | 34.2% / 27.5% |
| 32 | 496 | 3,968 | 7,936 | 3,968 | 5,811.5 | 5,697.4 | 46.5% / 43.6% |

- **Effective rounds, settled:** exactly 1.00 in every configuration and in both windows. The 300-tick window is the one used for the audit's 16/24/32 phase timings.
- **Effective rounds, dragging:** 1 + the 2nd-round share (for example 1.44 at 32 over 300 ticks).
- **Round 2 is not pure waste.** Recoveries per tick, round 1 / round 2, 300 ticks [M]: 16: 2.74 / 0.38; 24: 2.34 / 0.26; 32: 3.53 / 0.54.
- **Phone runs:** the number of rounds was not recorded [U].

### 2.4 Does the audit describe it correctly?

Yes. "Up to two rounds", "stop if nothing recovered", the (1+2R) formula and "3x, 5x when recovery repeats" all match. Two clarifications:

- "Per tick at 496 pairs it is 5,952 trivial tests" (§3.2) is the one-round figure. The maximum is 9,920.
- The 35% / 46% second-round shares come from the 120-tick count window. In the 300-tick timing window they are 32% / 44%.

---

## 3. Phone scaling reconstruction

### 3.1 The audit's calculation [E]

`phone ≈ 1.76 × (total − contact) + 1.9 × contact`, using the audit's desktop run. Contact = pair pass + recovery + edge-skin + contact projection + `update_bounds`.

| Bodies | Desktop total µs [R] | Contact | Rest | Rest × 1.76 | Contact × 1.9 | Estimate µs | Phone measured [R] |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 9,414 | 2,701 | 6,713 | 11,815 | 5,132 | 16,947 | 16,192 (estimate is +4.7%) |
| 24 | 14,966 | 4,971 | 9,995 | 17,591 | 9,445 | **27,036** | none |
| 32 | 22,415 | 8,299 | 14,116 | 24,844 | 15,768 | **40,612** | none |

The arithmetic is correct.

### 3.2 Per phase, settled

Ratio = SESSION-004 phone ÷ SESSION-004 headless desktop at 16 jellies. Estimate = audit desktop value × that ratio. All phone values for 24 and 32 are **estimates**.

| Phase | Category | Desktop 16 [R] | Desktop 24 [R] | Desktop 32 [R] | Ratio [E] | Phone 16 measured [R] | Est. 16 [E] | **Est. 24** [E] | **Est. 32** [E] |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| integrate | internal, per body | 291 | 430 | 620 | 1.74 | 507 | 507 | 749 | 1,080 |
| bounds response | internal, per body | 265 | 384 | 517 | 1.64 | 408 | 434 | 629 | 847 |
| bending | internal, per body | 335 | 500 | 730 | 1.71 | 570 | 572 | 853 | 1,246 |
| shape matching | internal, per body | 498 | 741 | 1,044 | 1.65 | 765 | 823 | 1,224 | 1,725 |
| edges | internal, per body | 1,928 | 2,890 | 4,112 | 1.79 | 3,394 | 3,453 | 5,176 | 7,365 |
| area | internal, per body | 2,168 | 3,245 | 4,586 | 1.74 | 3,649 | 3,778 | 5,655 | 7,992 |
| projection (iterations) | internal, per body | 997 | 1,470 | 2,030 | 1.68 | 1,439 | 1,676 | 2,471 | 3,413 |
| finite check + derived | internal, per body | 133 | 199 | 275 | 1.58 | 205 | 210 | 314 | 434 |
| update_bounds | contact stage, per body | 71 | 105 | 150 | 1.76 | 130 | 125 | 184 | 264 |
| projection (contacts) | contact stage, per body | 166 | 245 | 337 | 1.65 | 230 | 275 | 405 | 558 |
| pair pass | pair work | 1,217 | 2,244 | 3,748 | 1.94 | 2,357 | 2,363 | 4,357 | 7,277 |
| penetration recovery | pair work | 1,243 | 2,373 | 4,058 | 1.86 | 2,290 | 2,312 | 4,414 | 7,549 |
| edge-skin | pair work | 4 | 4 | 6 | 2.25 | 9 | 9 | 9 | 14 |
| grab | grab | 10 | 9 | 11 | 1.90 | 19 | 19 | 17 | 21 |
| **Phase sum** | | 9,326 | 14,839 | 22,224 | | 15,972 | 16,555 | **26,459** | **39,782** |

Phase sums omit loop time outside the timers (0.22 ms of 16.19 ms on the phone at 16).

### 3.3 Is a single ratio, or two ratios, appropriate?

Ratio by category and jelly count, from the stored files [E from R]:

| Run | Category | 4 | 8 | 10 | 12 | 16 |
|---|---|---:|---:|---:|---:|---:|
| Settled | internal, per body | 1.78 | 1.64 | 1.74 | 1.72 | 1.73 |
| Settled | contact stage, per body | 1.75 | 1.63 | 1.74 | 1.69 | 1.69 |
| Settled | pair work | 2.02 | 1.79 | 1.96 | 1.88 | 1.90 |
| Settled | whole tick | 1.80 | 1.68 | 1.79 | 1.77 | 1.78 |
| Dragging | internal, per body | 1.62 | 1.68 | 1.93 | 1.69 | 1.62 |
| Dragging | pair work | 1.72 | 1.93 | 2.07 | 1.80 | 1.75 |
| Dragging | whole tick | 1.63 | 1.73 | 1.96 | 1.72 | 1.66 |

- **Two categories are justified:** pair work has a higher ratio than internal work in all ten runs.
- **Precision is low:** the same category moves by about ±10% between counts and runs, more than the gap between categories.
- The audit's 1.76 is slightly above the internal ratio at 16 (1.73; area + edges alone give 1.77), and it applies 1.9 to the per-body contact-stage phases, whose ratio is 1.69. The effect is small.
- The audit multiplied ratios from SESSION-004's desktop run by its own desktop run, which was 3.6% slower at 16 settled. That drift passes into the estimate.
- **Provenance:** SESSION-004 §6.7 publishes whole-tick ratios of 1.77, 1.99, 1.95, 1.89, 1.89 from the `device_profile` D case. The stored files do not reproduce them: headless desktop gives 1.80, 1.68, 1.79, 1.77, 1.78, and the stored `device_profile` desktop file gives 1.75 (8) and 1.70 (16). The implied desktop values are not in the repository; an unsaved first desktop run mentioned in SESSION-004 §11 may be the source [H]. The audit's two ratios match the per-phase files, not §6.7.

### 3.4 Cross-check by other methods [E]

| Method | 16 settled | **24 settled** | **32 settled** | 24 dragging | 32 dragging |
|---|---:|---:|---:|---:|---:|
| A. Audit: two blended ratios | 16.9 | 27.0 | 40.6 | 26.8 | 40.4 |
| B. Per-phase SESSION-004 ratios (table above) | 16.6 | 26.5 | 39.8 | 24.5 | 37.0 |
| C. Phone 16 per phase × desktop growth within one run | 16.0 (anchor) | 25.6 | 38.5 | 24.9 | 37.8 |
| D. Phone data only: linear per-body work, plus a linear + pairwise fit of pair work over 4–16 or 8–16 | — | 26.0–26.7 | 37.3–39.1 | 26.1–26.3 | 38.1–38.6 |
| Phone measured [R] | 16.2 | none | none | none | none |

All values in ms. B, C and D are phase sums.

**Result:** about **26–27 ms at 24** and **37–41 ms at 32**. For 6 ms at 32 that is about **6.2–6.8x** on the mean, more if the target applies to the 95th percentile.

The methods agree because they share assumptions that are untested [H]: constant per-phase cost per unit of work beyond 16, the same pile behaviour on the phone, no thermal throttling, a debug build. Agreement is not validation. A further limit: desktop settled ticks do nearly constant work, yet p95 is about 1.3–1.4x the mean (phone at 16: 1.03x), so the desktop means contain unexplained timing variation [U].

---

## 4. Complete frame-budget calculation

Budget: one physics tick and one rendered frame in 16.7 ms.

### 4.1 Components

| Component | Value used | Source |
|---|---|---|
| Physics (target) | 32: **6.0 ms** (target). 24: 4.0, 16: 2.4, assuming the same ≈6.8x speed-up | [A] |
| Physics (today) | 16.2 / ≈26 / ≈39 ms | [R] / [E] / [E] |
| Render script, every jelly redrawn | 0.23 + 0.506·B ms: 8.3 / 12.4 / 16.4. Fits the M52 4–16 rows within 0.05 ms | [E from R] |
| Unchanged jelly (check only) | ≈0.05 ms each | [E from R] |
| Moving share of a settled, physics-running pile | 8–34% redraw (66–92% skipped), desktop at a 60 FPS cap; extrapolated to 24/32 | [R], [H] |
| Render server, low | 3.0 ms at every count (the audit's assumption) | [H] |
| Render server, high | 3.4 / 4.8 / 6.1 ms: linear fit to M52 rows below the 120 FPS cap | [H] |
| Other overhead (engine loop outside the timers) | 0.7 ms (0.5–0.9 at 8–12 jellies; about 2 at 16 with 8 ticks per frame) | [E from R] |
| UI | the HUD and game scripts are inside "render script" | [C] |

Caveats: render-server time includes VSync waiting and is unreliable (16 jellies: 3.4 ms paused at 80 FPS, 7.0 ms running at 7 FPS, same content) [R]. Invalidation reduces script time, not render-server time (16 settled on 6.8–7.0 against off 7.0) [R]. Invalidation does not depend on physics being idle: it skips a jelly whose drawn state moved at most 0.05 px, while physics still runs in full [C].

The settled-on script model (0.23 + 0.05·B + 0.456·moving) gives 0.6 / 1.1 / 2.0 / 1.3 / 3.7 ms at 4–16 using the phone's own skip shares, against 0.55 / 1.02 / 1.76 / 0.87 / 3.56 measured, so it errs slightly high.

### 4.2 Budget at target physics (all values ms, [E]/[H])

| Bodies | Scenario | Physics | Script | Render server | Other | **Total** | **Remaining margin** |
|---:|---|---:|---:|---:|---:|---:|---:|
| 16 | all moving | 2.4 | 8.3 | 3.0–3.4 | 0.7 | 14.4–14.8 | **+2.3 to +1.9** |
| 16 | half moving | 2.4 | 4.7 | 3.0–3.4 | 0.7 | 10.8–11.2 | +5.9 to +5.5 |
| 16 | visually settled | 2.4 | 1.6–3.5 | 3.0–3.4 | 0.7 | 7.7–10.0 | +9.0 to +6.7 |
| 24 | all moving | 4.0 | 12.4 | 3.0–4.8 | 0.7 | 20.1–21.9 | **−3.4 to −5.2** |
| 24 | half moving | 4.0 | 6.9 | 3.0–4.8 | 0.7 | 14.6–16.4 | +2.1 to +0.3 |
| 24 | visually settled | 4.0 | 2.3–5.1 | 3.0–4.8 | 0.7 | 10.0–14.6 | +6.7 to +2.1 |
| 32 | all moving | 6.0 | 16.4 | 3.0–6.1 | 0.7 | 26.1–29.2 | **−9.4 to −12.5** |
| 32 | half moving | 6.0 | 9.1 | 3.0–6.1 | 0.7 | 18.8–21.9 | **−2.1 to −5.2** |
| 32 | visually settled | 6.0 | 3.0–6.8 | 3.0–6.1 | 0.7 | 12.7–19.6 | +4.0 to −2.9 |

With **today's** physics none of these fits: physics alone is about the whole frame at 16 and more at 24 and 32.

- **All moving is the realistic hard case:** dragging in a pile of 10 or more skipped under 1% of draws [R].
- **Settled means are optimistic.** Frame peaks approach full redraw: script p95 against mean at 16 settled was 7.0 / 3.6 ms on the phone and 2.7 / 1.4 ms on the desktop at 60 FPS [R].

### 4.3 What the renderer must achieve

All jellies moving. "Reserve" keeps 2.5 ms free [A]. Ranges are low to high render-server cases.

| Bodies | Script speed-up needed, zero margin | With reserve | Moving jellies that fit with today's renderer (zero margin / reserve) | Physics time allowed with today's renderer (zero margin / reserve) |
|---:|---:|---:|---:|---:|
| 16 | none | about 1.0–1.1x | all / about 15 | 4.3–4.7 ms / 1.8–2.2 ms |
| 24 | 1.4–1.7x | 1.9–2.6x | 13–17 / 7–11 | 0.6 ms or none / none |
| 32 | **2.3–4.2x** | **3.6x to about 12x** | 4–11 / 0–6 | none |

At 32 with the high render-server case and a reserve, script speed alone is not a credible route: draw calls (about 28 per jelly [R]) would have to fall too.

### 4.4 The audit's three rows

| Audit §10 claim | Recalculated total (render server 3.0, other 0.7) | Fits? |
|---|---|---|
| 16: physics ≈3x, renderer unchanged | 5.4 + 8.3 + 3.0 + 0.7 = **17.4** | No. Needs ≥3.4–3.8x (7–9x with reserve), or renderer work as well |
| 24: renderer ≥1.5x and physics ≥5x | 5.4 + 8.3 + 3.0 + 0.7 = **17.4** | No at the stated minimums |
| 32: renderer ≈2x and physics under 6 ms | 6.0 + 8.2 + 3.0 + 0.7 = **17.9** (21.0 with 6.1) | **No** |

The audit's 16-jelly row also affects its combination table: exact fixes plus GDScript threading have a bound of about 2.6x at 16 even with the revised fix estimate [E], below the 3.4x or more needed. "Unlikely" should read "no" on a debug build.

---

## 5. Optimization overlap analysis

### 5.1 Unit costs [M] unless marked

| Item | µs (desktop) | Audit used |
|---|---:|---:|
| Rejected pair-pass call inside the real loop, including loop and gate work | 0.51–0.54 (0.52 used) | 0.34, isolated |
| Rejected recovery call inside the real loop | 0.47–0.51 (0.49 used) | 0.41, isolated |
| Building the pair list, per pair per build (new cost A1 adds) | ≈0.09 | not subtracted |
| `is_finite` × 2 on a particle that the zone test rejects [R] | 0.0615 | same |
| `iteration_stiffness` call minus a stored read | 0.265–0.271 (0.25 used, allowing for a real cache lookup) | 0.25 |

The instrumented loop independently timed rejected recovery calls at 0.54–0.58 µs including timer overhead.

### 5.2 Each item

**A1. Build the overlapping-pair list once per substep.**
- *Work removed:* function calls that return at the AABB test, and the loop work around them. At 32 settled: 1,684 pair-pass and 3,368 recovery calls per tick. *Added:* 4 list builds per tick (≈0.18 ms at 32). Iterating the list is not measured; probably under 0.05 ms [E].
- *Phases:* pair pass and recovery.
- *Overlap:* with A3 on round-2 rejected calls. None with A2, A4, D1.
- *Risks:* exact if the list is built after `update_bounds`, kept in (a, b) order and reused only within the substep. AABBs do not change between the passes [C] and `Rect2.intersects` is symmetric. `PhaseProfiler` copies `step()`, so it must be updated or it will not show the change.
- *Benefit:* settled and active; larger while active because round 2 repeats the rejected calls.

**A2. Zone test before `is_finite` in `recover_embedded`.**
- *Work removed:* the finite check for every particle outside the zone (11,613 per tick at 32 settled).
- *Phase:* recovery.
- *Overlap:* with A3 on overlapping round-2 calls. None with A1.
- *Risks:* `Rect2.has_point` returns **true** for NaN coordinates [M], so `is_finite` must stay ahead of the native test and the crossing test. In that order it is exact.
- *Benefit:* settled and active.

**A3. Repeat round: skip pairs unchanged since their last check.**
- *Work removed:* round-2 calls where neither body was modified since that ordered pair was checked.
- *Measured, dragging, 300 ticks [M]:* skippable share of round-2 calls: 88% (16), 95% (24), 95% (32). Recoveries inside "skippable" calls: **0** in every case, so the rule is sound on these runs.
- *Phase:* recovery.
- *Overlap:* most skippable calls are rejected ones, which A1 already removes (at 32: 1,443 of 1,642). Of the remaining overlapping ones, A2 already removes part of the cost.
- *Risks:* exact only if every write between the two checks marks the body. Today only recovery writes during the rounds; a future change there would break it silently. Bookkeeping cost is not measured and not subtracted [U].
- *Benefit:* **active scenes only.** Zero when settled.

**A4. Pre-filter b's particles to a's zone in the pair pass.**
- *Work removed:* distance checks against particles of b outside a's zone, less the filtering (≈0.71 µs per overlapping pair) [R].
- *Phase:* pair pass.
- *Overlap:* none with A1, A2, A3, D1.
- *Risks:* **not exact.** Particles move during the pass and the zones are stale, so a filter taken at the start of a call can miss contacts (up to 0.04 per tick measured) [R]. A margin reduces this, but I found no fixed margin that is provably sufficient [C]. Changed contacts change a chaotic, order-dependent result.
- *Benefit:* settled and active, more when settled. The figure is an **upper bound**: list building and indirect indexing are not measured.

**D1. Compute `iteration_stiffness` once per tick.**
- *Work removed:* 48 calls per body per tick (edges and area), plus 24 for the grab.
- *Phases:* edges, area, grab.
- *Overlap:* none.
- *Risks:* exact if recomputed each tick from live parameters and iteration count (the panel edits both). Parameters are a shared resource, so cache per resource or per body.
- *Benefit:* settled and active equally.

### 5.3 Individual estimates, desktop µs per tick [E]

| | 16 settled | 16 drag | 24 settled | 24 drag | 32 settled | 32 drag |
|---|---:|---:|---:|---:|---:|---:|
| Tick total [R] | 9,414 | 9,416 | 14,966 | 14,847 | 22,415 | 22,253 |
| A1, net | 491 | 688 | 1,245 | 1,674 | 2,347 | 3,238 |
| A2 | 298 | 267 | 498 | 436 | 714 | 807 |
| A3 alone (whole skippable time) | 0 | 278 | 0 | 513 | 0 | 1,499 |
| **A3 beyond A1 + A2** | 0 | **103** | 0 | **162** | 0 | **469** |
| A4, upper bound | 348 | 218 | 597 | 373 | 889 | 682 |
| D1 | 192 | 198 | 288 | 294 | 384 | 390 |

### 5.4 Combined estimates, desktop [E]

| Combination | 16 settled | 16 drag | 24 settled | 24 drag | 32 settled | 32 drag |
|---|---:|---:|---:|---:|---:|---:|
| **A1 + D1** | 0.68 ms (7%) | 0.89 (9%) | 1.53 (10%) | 1.97 (13%) | 2.73 (12%) | 3.63 (16%) |
| **A1 + A2 + D1** | 0.98 ms (10%) | 1.15 (12%) | 2.03 (14%) | 2.40 (16%) | 3.45 (15%) | 4.44 (20%) |
| **A1 + A2 + A3 + D1** | 0.98 ms (10%) | 1.26 (13%) | 2.03 (14%) | 2.57 (17%) | 3.45 (15%) | 4.90 (22%) |

Naively adding gross A1 and standalone A3 would give 6.11 ms at 32 dragging instead of 4.90, about 25% too high.

**Assumptions:**
1. A1, A2 and D1 touch disjoint work, so they add. A3 is counted only for what remains after A1 and A2.
2. Unit costs stay the same after the code is rearranged. Interpreter effects can break this [H].
3. A1 and A2 counts come from the 120-tick window and phase totals from 300 ticks; recovery call counts differ by at most about 5% between the windows.
4. A3 bookkeeping and A1 list iteration are not subtracted, so those figures lean high. A3 call times include about 0.06 µs of timer overhead each.
5. Desktop, editor build. On the phone, applying the section 3 ratios, A1+A2+D1 is about 1.8 ms of 16.2 at 16 (11%) and about 6.5 ms of about 40 at 32 settled (16%) [E].

None of this changes a target conclusion. A native core would be expected to include these fixes anyway.

---

## 6. Corrections recommended for the original audit

The audit file is unchanged. Apply these when reading it.

| # | Audit location | Says | Should say | Weight |
|---|---|---|---|---|
| C1 | §10 table, 32 row | renderer ≈2x suffices | does not fit (17.9 ms). ≥2.3x zero margin, ≥3.6x with 2.5 ms reserve; ≥4.2x if render-server time scales | **High** |
| C2 | §10 table, 16 row | ≈5 ms left; physics ≈3x | 4.3–4.7 ms allowed with zero margin; ≥3.4–3.8x, 7–9x with reserve, unless the renderer also improves | **High** |
| C3 | §10 table, 24 row | renderer ≥1.5x and physics ≥5x | together give 17.4 ms. With physics at 4.0 ms: renderer ≥1.4–1.7x, ≥1.9–2.6x with reserve | **High** |
| C4 | §10 combinations, "exact fixes plus threading" at 16 | unlikely | no (bound ≈2.6x against ≥3.4x), debug build | Medium |
| C5 | §1 item 6, §10, final top five | 32 ≈41 ms, ≈7x; 24 ≈27 ms | 37–41 ms and ≈6.2–6.8x; 26–27 ms. Single-method figures were the top of the range | Medium |
| C6 | §10 method note | "SESSION-004 ratios (about 1.76x, 1.9x)" | derived from the per-phase files; SESSION-004 §6.7 publishes different whole-tick ratios that the stored files do not reproduce | Low |
| C7 | §8.1 A1; §4.2 unit costs | ≈0.4 / 1.7 ms; rejected calls 0.34 / 0.41 µs | net ≈0.5 / 2.3 ms settled, 0.7 / 3.2 ms dragging; in-loop 0.52 / 0.49 µs | Medium |
| C8 | §8.1 A3; top five item 4 | up to ≈0.35 / 1.6 ms | that is the whole second round. Beyond A1+A2: ≈0.1 / 0.47 ms. Lower its priority | Medium |
| C9 | §8.1 A4 | benefit ≈0.35 / 0.9 ms; needs a margin to stay equivalent | upper bound; exact equivalence is not established even with a margin | Medium |
| C10 | §1 item 4; §8.5; §10 | exact fixes ≈1 / 3 ms; A1+A2+D1 ≈9–13% | A1+A2+D1 ≈1.0 / 3.4 ms (10–15%) settled, 1.15 / 4.4 ms (12–20%) dragging | Low |
| C11 | §8.1 A2 | exact | exact only with `is_finite` kept before the native and crossing tests (`has_point` accepts NaN) | Low |
| C12 | §3.2 | 5,952 broad-phase tests | one-round figure; maximum 9,920 | Low |
| C13 | §13 table | README "Known limitations" says rendering is rebuilt per frame | that wording is in README's "Rendering" section; the other two stale statements are in "Known limitations" | Low |
| C14 | §14 experiment | uses `device_profile.tscn` for render timings | under the SESSION-005 renderer its paused "shown" case mostly skips redraws, so it no longer measures redraw cost. Add `profile_invalidation.tscn` (section 8) | **High** for the next step |

**Confirmed:** the recovery-loop description and counts; the arithmetic of the 27 / 41 ms estimates; D1's size; A2's size; no extra benefit from any listed item in reaching the targets.

---

## 7. Remaining unknowns

| Unknown | Why it matters |
|---|---|
| Any phone measurement at 24 or 32 | every figure there is extrapolated |
| Release-build physics and render cost | all "needed" factors are against debug builds |
| Render-server time on the M52 without VSync waiting, and at 24/32 | decides between 2.3x and over 4x for the renderer at 32 |
| Redraw cost and skip share at 24/32 | extrapolated from 4–16 |
| Skip share on the phone at a true 60 FPS | taken from the desktop |
| Thermal behaviour over minutes | could raise every phone figure |
| Cause of desktop timing spread; the source of SESSION-004 §6.7 ratios | limits scaling precision |
| Real savings of A1–A4 and D1 once written; A3 bookkeeping and A4 overhead | estimates rest on unit costs |
| Recovery rounds in the phone runs | not recorded |
| Native speed on this workload | unchanged from the audit |

---

## 8. Recommended next experiment

**Still the M52 debug-versus-release run at 16, 24 and 32 jellies, with the render measurement fixed.**

| Item | Detail |
|---|---|
| Scratch copy only | `max_jellies` = 32; counts 16, 24, 32 in both profiler scripts (edit the constants: passing arguments on Android is awkward) |
| Physics | `tests/device_profile.tscn`, D and E cases: tick mean, p95, phases |
| Rendering | `tests/profile_invalidation.tscn`: **paused, invalidation off** gives every-jelly-redrawn script and render-server time without physics; paused, on, gives the check cost |
| Limits | at 24/32 the running cases sit in physics catch-up, so their skip shares and frame rates do not predict a 60 FPS game. Reduce frame counts for them |
| Builds | debug and release of both scenes, run in alternating order; record power source and battery temperature before and after |
| Needs | approval, the phone, release signing. Check first that a release build's output reaches logcat [U] |
| Cost | about 1–2 hours [E]; no repository change |

**It replaces these estimates with measurements:**

| Measure | Current estimate |
|---|---|
| Phone physics tick at 24 / 32, debug | 26–27 / 37–41 ms |
| Release ÷ debug | unknown |
| Redraw-all script at 24 / 32 | 12.4 / 16.4 ms |
| Render server at 24 / 32 | 3–4.8 / 3–6.1 ms |

If release builds are much faster, the native and renderer factors shrink and should be recomputed from section 4 before any further decision.
