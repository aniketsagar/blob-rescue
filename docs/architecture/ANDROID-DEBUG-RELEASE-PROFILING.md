# Android debug vs release profiling (Galaxy M52 5G)

**Dates:** 2026-11-29 22:44 to 2026-11-30 00:09 (host clock). **Code:** `6aba44a` plus the uncommitted SESSION-004/005 changes, copied to a scratch project (build id `118366e0a11a`).
**Type:** measurement only. No game code, existing document or repository setting was changed; this file is the only addition.

| Label | Meaning |
|---|---|
| **[M]** | Measured on the phone in this experiment |
| **[C]** | Calculated from [M] values |
| **[I]** | Inferred from [M] evidence, not directly observed |
| **[E]** | Estimate, including earlier estimates quoted for comparison |
| **[R]** | Reported earlier (SESSION-004/005, audit, verification) |
| **[U]** | Unknown or not measured |

**CPU state, used in every table.** The phone ran at two speeds (section 9). **F** = full speed. **C** = CPU capped at 1.77 GHz by the phone's thermal manager. Only numbers with the same state are compared.

---

## 1. Executive summary

1. **Release physics is 1.33 to 1.36 times faster than debug** at 16, 24 and 32 jellies, settled and dragging, in both CPU states [C]. Debug and release produced bit-identical physics states [M].
2. **The CPU cap is as large as the debug penalty.** About 7 minutes into each round of continuous testing, physics became 1.35 to 1.36 times slower and rendering script 1.26 to 1.31 times slower for identical work [M][C]. The phone's own log shows Samsung's device health service limiting the fast cores to 1,766,400 kHz of 2,400,000 [M] (2.40 / 1.766 = 1.36). Android's thermal status stayed 0 and the battery stayed at or below 35.2 °C throughout [M]. A release build on a capped phone runs about like a debug build at full speed.
3. **16 jellies does not hold 60 FPS** in release. Full speed: settled pile about 55 to 63 FPS, dragging about 29 FPS. Capped: about 7 to 9 FPS in both [M].
4. **24 and 32 jellies are far from 60 FPS:** 4.4 to 4.5 FPS (24, capped) and 2.9 to 4.4 FPS (32) in release, with the game running at 39 to 61% of real speed [M]. Full speed was not measured at 24 [U].
5. **Rendering is a limit of its own.** Redrawing every jelly costs 7.3 ms (16) and 15.0 ms (32) of script at full speed, and 9.2 / 13.6 / 18.9 ms (16 / 24 / 32) capped, plus 3.0 to 6.0 ms of render-server time [M]. Release is only 1.07 to 1.15 times faster than debug here, and the render server is unchanged [C].
6. **Redraw invalidation** is decisive in one case, a settled 16-jelly pile at full speed (29.7 to 58.7 FPS). It does nothing while dragging and little for frame rate where physics is already overloaded [M].
7. **A native physics benchmark is now justified**, as a measurement and not as a decision to adopt Rust. In the capped state, 60 FPS with 16 moving jellies and today's renderer needs about 4.3 times faster physics; the audit's physics targets need 6.1 to 6.6 times [C]. The earlier estimates for GDScript fixes plus threading are about 2.6 times at best at 16 jellies [E].

## 2. Device and environment

| Item | Value |
|---|---|
| Phone | Samsung Galaxy M52 5G, SM-M526B, SoC SM7325 [M] |
| Android | 13 (API 33), TP1A.220624.014.M526BXXU1CVJ7 [M] |
| CPU limits reported by the kernel | cores 0-3: 1.8048 GHz; cores 4-6 and core 7: 2.4 GHz [M] |
| GPU / renderer | Adreno 642L, GL Compatibility [M] |
| Display | 1080x2400, 120 Hz (adaptive mode, `refresh_rate_mode=2`); VSync could not be disabled [M] |
| Brightness | 166, manual, unchanged [M] |
| Power saving | off (`low_power=0`) [M] |
| Power source | USB, charging (battery status 2) in every run [M] |
| Battery level | round 1: 45 to 44 to 45%; round 2: 48 to 47 to 48% [M] |
| Case | none (owner) |
| Room | no air conditioning or fan (owner); ambient temperature not measured [U] |
| Orientation | portrait |
| Foreground | each app verified focused at start and end of every run [M] |
| Other apps | not force-stopped; background load checked low before the check run and before round 2 only [M] |
| Changed setting | `stay_on_while_plugged_in` 0 to 2 during testing, restored to 0 afterwards |

The two profiling apps (`com.jellypop.perfdbg`, `com.jellypop.perfrel`) are still installed.

## 3. Build configuration

| Item | Debug | Release |
|---|---|---|
| Godot | 4.7.2.stable.official, official export templates | same |
| Export command | `--export-debug "PerfDebug"` | `--export-release "PerfRelease"` |
| Package | `com.jellypop.perfdbg` | `com.jellypop.perfrel` |
| APK size | 28,584,884 bytes | 26,769,877 bytes |
| APK SHA-256 | `3290ff6670eab891f776fbc803ee2661cbc0e05b0aa90334828c3c82002a3453` | `0c0af8f259c5c68441845418953dcb63eae1fbe60f9a2c4dc17b4c4cbcc1dcae` |
| Architecture | arm64-v8a only; min SDK 24, target 36 | same |
| `android:debuggable` | true | not set |
| Engine library | `libgodot_android.so` 76,181,608 bytes | 71,114,944 bytes |
| Signing | existing Godot debug keystore | same keystore |
| Reported by the app | `debug_build=true` | `debug_build=false`, `release_feature=true` |

- Both presets differ only in name, package and label. Script export mode 2, no Gradle build, immersive mode, declared as a game (`isGame=true`), `exclude_filter = "docs/*, images/*, build/*, *.md"`.
- Game assets are identical. The only differing asset files are two release-only baseline profiles (`assets/dexopt/baseline.prof`, `.profm`). No extra optimisation was applied.
- The installed APK's hash was checked against the built file before every run [M].
- Scratch-copy changes: `project.godot` main scene set to a launcher; new `export_presets.cfg`, `tests/perf_launcher.*`, `tests/perf_common.gd`; edited `tests/device_profile.gd` and `tests/profile_invalidation.gd`. Game scripts are byte-identical to the repository.
- Physics settings, logged by every run: substeps 4, iterations 6, contact passes 1, recovery passes 2, gravity 1400, 20 particles, radius 54, stiffness 0.015, edge 0.35, area 0.5, bend 0.12, pressure 1.0, 60 Hz tick, at most 8 ticks per frame. None was changed.

## 4. Exact methodology

**Launch.** The host force-stopped all JellyPop apps, checked temperature and APK hash, started the app, and selected the case with one digit key (the exported activity ignores command-line extras). During measurement the host only read the streamed log. Each log line is numbered; every run's numbering was contiguous [M].

**Start state.** For each count, jellies are spawned three per row with seed `1234 + count`, then settled with 480 manual physics ticks. Every measured case restores this saved state.

**Physics profiler** (one launch per build and count):

| Case | What runs | Samples |
|---|---|---|
| A | physics live from the settled state, debug overlay off, invalidation on | 300 frames or 20 s |
| C3 | paused, jellies hidden | 300 frames or 20 s |
| D0 / D | settled, real `step()` / phase-timed replica | 300 ticks each |
| E0 / E | dragging the bottom jelly, real / phase-timed | 300 ticks each |

The drag is scripted: the grab target alternates every 15 ticks between 400 px above and 60 px right of the start, moving at most 40 px per tick. Physics tables use the real `step()` (D0, E0). The phase-timed replica ended in the same state hash and was 0.6 to 2.0% slower [M][C].

**Render profiler** (one launch per build and count): scenes *settled* (physics live), *dragging* (physics live) and *paused*, each with invalidation off and on; engine FPS cap none and 60 (paused only without cap). 300 frames or 20 s (at least 40 frames), one repetition per launch. "Script" is `process_frame` to `frame_pre_draw`; "render server" (RS) is `frame_pre_draw` to `frame_post_draw` and includes any VSync wait.

**Order.**

| Session | Time (host) | Order (each entry = physics launch, then render launch) |
|---|---|---|
| Check run | 22:44 | release 16 physics only |
| Round 1 | 22:45 to 23:14 | D16, R16, R24, D24, D32, R32 |
| Idle | about 26 min | |
| Round 2 | 23:39 to 00:09 | R32, D32, D24, R24, R16, D16; invalidation order reversed |

**Cooling rule.** A run waited if the battery exceeded 35.5 °C or Android thermal status was not 0. It never triggered. See section 9 for why this rule was insufficient.

## 5. Actual jelly and particle counts

The game limits the lab to 16 jellies (`max_jellies`), and `spawn_jelly` returns null above it. The scratch profilers raise the limit to 32. Every one of the 25 runs logged the following [M]:

| Requested | Jellies created | Jelly nodes | Particles | Refused spawns | Settle hash (debug, release, desktop) |
|---:|---:|---:|---:|---:|---|
| 16 | 16 | 16 | 320 | 0 | `2bb043b4e9b7e8f9` |
| 24 | 24 | 24 | 480 | 0 | `25ce5b2139e88134` |
| 32 | 32 | 32 | 640 | 0 | `ff25a05483ddaab7` |

End-state hashes of the D and E cases are also identical between debug and release at each count [M]: 16: `5b04190e595ea6b7` / `93420ad804b920d1`; 24: `4cea48aea991afd5` / `3bc36f934ad9095a`; 32: `5cff1f262f1d9166` / `e529d70215869400`. Both builds did the same physics work.

## 6. Debug vs release results

Physics mean and P95 are the settled real step (D0). FPS is case A (settled pile, physics live, invalidation on). Renderer script and render server are the paused case with every jelly redrawn (invalidation off). Temperature is battery °C at the start of the physics launch to the end of the render launch. Two values separated by `;` are two independent measurements.

| Jelly count | Build | Physics mean | Physics P95 | FPS | Renderer script | Render server | Temperature | Notes |
|---|---|---|---|---|---|---|---|---|
| 16 | debug, F | 15.75 | 16.11 | 7.4 | 7.76 | 2.94 | 32.5 → 32.9 | in catch-up |
| 16 | release, F | 11.61; 11.71 | 11.88; 11.98 | 63.2; 60.7 | 7.28 | 3.00 | 32.9 → 33.4 | holds real speed when settled |
| 16 | debug, C | 21.36 | 21.89 | 5.4 | 10.13 | 3.70 | 35.1 → 35.2 | game speed 0.72 |
| 16 | release, C | 15.82 | 16.14 | 7.4 | 9.23 | 3.77 | 34.9 → 35.1 | in catch-up |
| 24 | debug, F | [U] | [U] | [U] | [U] | [U] | | not measured |
| 24 | release, F | [U] | [U] | [U] | [U] | [U] | | not measured |
| 24 | debug, C | 34.34; 34.32 | 34.93; 34.92 | 3.4; 3.4 | 15.50; 15.62 | 4.82; 4.81 | 34.1 → 34.3; 34.4 → 34.8 | speed 0.45 |
| 24 | release, C | 25.70; 25.69 | 26.19; 26.36 | 4.5 (mixed); 4.4 | 13.45; 13.65 | 4.79; 4.78 | 33.4 → 34.1; 34.8 → 34.9 | speed 0.59 to 0.61 |
| 32 | debug, F | 35.95 | 36.52 | 3.3 | [U] | [U] | 32.8 → 33.3 | cap began before its render cases |
| 32 | release, F | 26.99 | 27.46 | 4.3 | 15.00 | 4.86 | 31.0 → 32.8 | speed 0.58 |
| 32 | debug, C | 48.70 | 49.58 | 2.4 | 21.16; 21.43 | 5.87; 6.06 | 34.3 → 34.5 | speed 0.32 |
| 32 | release, C | 36.55 | 37.13 | 3.2 | 18.93 | 5.95 | 34.5 → 34.7 | speed 0.42 |

**Speed-up, debug divided by release, same CPU state** [C]:

| Measure | 16 F | 16 C | 24 C | 32 F | 32 C |
|---|---:|---:|---:|---:|---:|
| Physics, settled | 1.35 | 1.35 | 1.34 | 1.33 | 1.33 |
| Physics, dragging | 1.35 | 1.35 | 1.33 | 1.33 | 1.33 |
| Renderer script, all redrawn | 1.07 | 1.10 | 1.15 | [U] | 1.13 |
| Render server | 0.98 | 0.98 | 1.01 | [U] | 1.00 |

**FPS difference** (case A) [M]: 16 F: 7.4 to about 61–63; 16 C: 5.4 to 7.4; 24 C: 3.4 to 4.4; 32 F: 3.3 to 4.3; 32 C: 2.4 to 3.2.

**Why 16 full speed jumps from 7 to 60 FPS on a 1.35x gain** [C]. With a fixed 60 Hz tick and catch-up, frame time settles near `F = R / (1 − T/16.7)`, where `T` is the tick time and `R` the rendering time. As `T` approaches 16.7 ms, `F` runs away until the 8-tick limit. `T` of 15.8 ms leaves 5% headroom and the game spirals; 11.6 ms leaves 30%. Check: release 16 F, all redrawn, `R` = 9.6 ms predicts 31.5 ms (32 FPS); measured 29.7 FPS.

**Effect on the 16-jelly result.** Release changes it only at full speed with a settled pile. It does not change it while dragging (about 29 FPS) or once capped.

## 7. Physics results

Mean / P95 / worst single tick, ms, real `step()`, 300 ticks [M]:

| Jellies | CPU | Debug settled | Release settled | Debug dragging | Release dragging |
|---:|---|---|---|---|---|
| 16 | F | 15.75 / 16.11 / 26.1 | 11.61 / 11.88 / 21.9 | 15.54 / 18.12 / 19.7 | 11.46 / 13.50 / 14.7 |
| 16 | C | 21.36 / 21.89 / 30.1 | 15.82 / 16.14 / 23.9 | 21.08 / 24.59 / 27.0 | 15.66 / 18.41 / 20.1 |
| 24 | C, round 1 | 34.34 / 34.93 / 41.5 | 25.70 / 26.19 / 34.8 | 33.85 / 40.26 / 42.4 | 25.43 / 30.14 / 32.1 |
| 24 | C, round 2 | 34.32 / 34.92 / 45.0 | 25.69 / 26.36 / 30.5 | 33.85 / 40.00 / 42.2 | 25.42 / 30.38 / 32.0 |
| 32 | F | 35.95 / 36.52 / 50.3 | 26.99 / 27.46 / 41.5 | 37.70 / 43.32 / 44.2 | 28.37 / 32.82 / 33.4 |
| 32 | C | 48.70 / 49.58 / 52.4 | 36.55 / 37.13 / 44.9 | 51.08 / 58.78 / 60.2 | 38.51 / 44.55 / 45.4 |

- **Spread.** Settled P95 is within 3% of the mean. Dragging P95 is 15 to 19% above it. Worst ticks are single samples; their cause was not examined [U].
- **Repeatability.** The two 24-jelly rounds agree within 0.1% on mean tick time. The two full-speed release 16 runs agree within 1% [C].
- **Steps per frame.** At 24 and 32, every running frame executed 8 ticks, the maximum. At 16 release F settled, 272 of 300 frames ran 1 tick, 21 ran none and 7 ran 2 (check run in table T2 for the second sample). In the other running windows (case A) at 16, most frames ran 8. The full-speed release render cases that redraw everything averaged about 2 [M]. Histograms: appendix T2.
- **FPS under catch-up does not predict a 60 FPS game.** The game is running slow, and each frame carries up to 8 ticks.

**Phases (settled, µs per tick)** [M]. Full tables: appendix T4 and T5.

| Phase | 16 F debug | 16 F release | ratio [C] | 32 C debug | 32 C release | ratio [C] |
|---|---:|---:|---:|---:|---:|---:|
| area | 3,598 | 2,460 | 1.46 | 9,685 | 6,712 | 1.44 |
| edges | 3,327 | 2,376 | 1.40 | 8,981 | 6,476 | 1.39 |
| penetration recovery | 2,263 | 1,820 | 1.24 | 9,830 | 7,995 | 1.23 |
| pair pass | 2,343 | 1,777 | 1.32 | 9,232 | 7,190 | 1.28 |
| projection (iterations) | 1,431 | 1,082 | 1.32 | 3,812 | 2,928 | 1.30 |

Release helps the collision phases least. Their share grows with count: recovery plus pair pass is about 31% of the release tick at 16 and 41% at 32 [C].

## 8. Rendering results

Release unless noted; no FPS cap; "off → on" is invalidation [M]. The 60 FPS cap cases and all debug cases are in appendix T6.

**Settled pile, physics live**

| Jellies, CPU | FPS off → on | Script ms off → on | Draws skipped (on) |
|---|---|---|---:|
| 16 F | 29.7 → 58.7 | 6.85 → 1.85 | 79.9% |
| 16 C | 7.3 → 8.6 | 9.65 → 4.56 | 61.8% |
| 24 C, two rounds | 4.4 → 4.5; 4.4 → 4.5 | 14.37 → 12.02; 14.60 → 11.85 | 19.5%; 19.0% |
| 32 F | 4.3 → 4.4 | 14.42 → 7.84 | 45.2% |
| 32 C | 3.1 → 3.2 | 19.42 → 13.04 | 38.6% |

**Dragging, physics live**

| Jellies, CPU | FPS off → on | Script ms off → on | Draws skipped (on) |
|---|---|---|---:|
| 16 F | 30.0 → 29.3 | 7.25 → 7.38 | 0.7% |
| 16 C | 7.1 → 7.1 | 10.40 → 10.32 | 1.0% |
| 24 C, two rounds | 4.5 → 4.5; 4.4 → 4.5 | 14.69 → 14.65; 14.83 → 14.58 | 1.4%; 1.4% |
| 32 F | 4.1 → 4.1 | 14.59 → 14.52 | 1.2% |
| 32 C | 3.0 → 3.0 | 19.89 → 19.75 | 1.4% |

**Paused (no physics), the clean redraw cost**

| Jellies, CPU | Script ms off → on | RS ms off → on | FPS off → on |
|---|---|---|---|
| 16 F | 7.28 → 1.00 | 3.00 → 6.54 | 93.2 → 120.5 |
| 16 C | 9.23 → 1.00 | 3.77 → 6.54 | 73.7 → 120.5 |
| 24 C, two rounds | 13.45 → 1.05; 13.65 → 1.12 | 4.79 → 6.61; 4.78 → 6.52 | 53.2 → 120.4; 52.7 → 120.5 |
| 32 F | 15.00 → 1.24 | 4.86 → 6.50 | 49.1 → 120.5 |
| 32 C | 18.93 → 1.38 | 5.95 → 6.35 | 39.2 → 120.0 |

Reading these:

- Invalidation reduces script time for unchanged jellies. It removes no physics.
- Render-server time rises when invalidation lets the app reach the 120 Hz limit, because it then includes VSync waiting. Under catch-up it also reads higher (about 6 to 10 ms) than in paused or paced full-speed frames. Only the paused, invalidation-off values are used for budgets; what the render server costs without waiting is [U].
- Under catch-up each frame contains up to 8 ticks of movement, so skip shares at 24 and 32 do not predict those of a 60 FPS game.
- Viewport GPU time reported 0 on this renderer and is unavailable [U].

**What dominates** [C]:

- **Overloaded cases:** physics. Observed ticks per frame times tick time is about 87 to 90% of the frame in release at 16, 24 and 32 (settled, capped).
- **16 moving jellies, full speed, at one tick per frame:** physics 11.5 ms and rendering 10.3 ms (7.3 script + 3.0 RS) are similar, 21.7 ms together.
- **24 and 32 moving jellies:** rendering alone exceeds 16.7 ms capped (18.3 and 24.9 ms), and at 32 even at full speed (19.9 ms). Faster physics alone cannot reach 60 FPS.

## 9. Thermal and measurement quality

### 9.1 The two speeds

| Evidence | Detail |
|---|---|
| Same work, two speeds [M][C] | Physics, capped over full speed: 1.36 (16 debug), 1.36 (16 release), 1.35 (32 debug), 1.35 (32 release). Paused redraw script: 1.31 (16 debug), 1.27 (16 release), 1.26 (32 release) |
| Onset [M] | Round 1: full speed at 6.8 min after the first test log line, capped by 7.8 min. Round 2: full speed at 6.4 min, capped by 7.6 min. The check run added 40 s of load shortly before round 1 |
| Recovery [M] | Round 2 started at full speed after about 26 idle minutes. How soon the cap lifts is [U] |
| Direct log, round 2 end [M] | Device health service (SDHMS): `limitCPUFreq:: freq = 1766400` at 00:06:57 (phone clock), during the last render launch, with brief releases and re-application later |
| Kernel reading [M] | At 00:11 (phone clock), after testing ended, cores 4-7 still limited to 1,766,400 kHz. The limit on cores 0-3 could not be read [U] |
| What did not show it [M] | Android thermal status 0 in every run; battery 31.0 to 35.2 °C |

**[I]** The earlier slow runs had the same cap. The log holding those onsets had been cleared by the runner; the inference rests on the matching ratio (2.40 / 1.766 = 1.36), the repeated onset time and the identical work. Which temperature or load figure triggers the limit is [U].

**State assignment** [I]: check run F; round 1 runs 01-04 F, 05-12 C (the cap began during run 05's first case, marked *mixed*); round 2 runs 01-03 F, 04-12 C (the cap began during run 04's first case, marked *mixed* and excluded).

### 9.2 Temperatures

| Session | Battery °C | AP sensor °C (at run boundaries) | Thermal status |
|---|---|---|---|
| Check run | 32.6 → 32.5 | 35.2 → 39.7 | 0 |
| Round 1 | 32.5 → 34.7 | 38.3 to 43.9 | 0 |
| Round 2 | 31.0 → 35.2 | 37.0 to 44.8 | 0 |

Per-run values: appendix T7.

### 9.3 Reliability

| Measurement | Rating | Reason |
|---|---|---|
| Debug/release physics ratio | **High** | Matched state, identical state hashes, 1.33 to 1.36 in all 10 matched comparisons |
| Physics tick times, state F or C | **High** | 300 ticks each, small spread; 24 repeated within 0.1%. 16 and 32 have one sample per state (16 release F has two) |
| Redraw-all script (paused) | **Good** | 24 repeated within 1.5% |
| Invalidation effect on script time | **Good** | Consistent in direction and size across builds |
| FPS at 16 release F settled (55 to 63) | **Moderate** | At the edge of the spiral; sensitive to small changes; the A window is only about 5 s |
| FPS under catch-up | **Descriptive only** | Does not predict a 60 FPS game |
| Render-server time | **Low** | Includes VSync wait and varies with frame pacing |
| Skip share at 24 / 32 | **Low** for prediction | Measured under catch-up |
| 24 at full speed; 32 debug rendering at full speed | **Missing** | Both fell after the cap began |
| Long-play behaviour | [U] | Load here was near maximum. A game holding 60 FPS may reach the cap later or never |
| Running on battery | [U] | All runs were charging over USB, which adds heat |

### 9.4 Deviations and exclusions

- **Cooling rule changed before testing** from "first reading + 1.5 °C" to a fixed 35.5 °C, to avoid unreachable targets. The cap began at a battery temperature of 33.4 °C in round 1, before the original rule would have paused anything. In round 2 the original rule would have paused from run 03, which might have delayed the cap [U]. Neither rule detects the cap; a future runner should read the CPU limit.
- **Excluded:** one run stopped by the host seconds after launch to restart the runner (`round1_aborted_restart`); the case *round 2, debug 32, settled, invalidation on, no cap*, which straddles the onset.
- **False flags:** round 1's `session.json` reports "log contains INVALID" for render runs. The text search matched the title "INVALIDATION PROFILE". No case was rejected; the search was fixed for round 2.
- **Unavailable:** static memory reads 0 in release; CPU frequency and core placement were not recorded during runs; background load was not logged per run.
- **Incidental observation, not investigated:** the check run's final screenshot, taken after the scripted drag, shows a visibly tangled jelly. The state is identical in debug and release.

## 10. Comparison against previous estimates

All debug, to match what the estimates described.

| Quantity | Earlier value | Measured F | Measured C |
|---|---|---|---|
| Physics tick, settled, 16 (ms) | 16.2 [R] | 15.75 | 21.36 |
| Physics tick, settled, 24 | 26 to 27 [E] | [U] (about 25.3 [C]) | 34.32 to 34.34 |
| Physics tick, settled, 32 | 37 to 41 [E] | 35.95 | 48.70 |
| Redraw-all script, 16 | 8.3 [R] | 7.76 | 10.13 |
| Redraw-all script, 24 | 12.4 [E] | [U] | 15.50 to 15.62 |
| Redraw-all script, 32 | 16.4 [E] | [U] | 21.16 to 21.43 |
| Render server, 16 / 24 / 32 | 3.0–3.4 / 3.0–4.8 / 3.0–6.1 [E] | 2.94 / [U] / [U] | 3.70 / 4.82 / 5.87–6.06 |
| Release over debug, physics | [U] | 1.33 to 1.35 | 1.33 to 1.35 |
| 16 settled, invalidation off → on, FPS / script | 7.2 → 7.5 / 8.27 → 3.56 [R] | 7.5 → 7.8 / 7.61 → 3.89 | 5.3 → 5.5 / 11.25 → 5.98 |

- **The earlier estimates describe a full-speed phone well:** 3% high at 16, and 3 to 14% high at 32. The "about 25.3" at 24 is the capped value divided by 1.355 and is not a measurement.
- **A capped phone is about 1.35 times worse** than every earlier figure.
- SESSION-004/005 figures match the full-speed state [I].
- The audit expected that a release build "could lower every needed factor". It does, by about 1.33, which the cap cancels. For the audit's targets (6 ms at 32), the factor measured on release is 4.5 at full speed and 6.1 capped, against 6.2 to 6.8 estimated on debug [E].

## 11. Updated performance conclusions

### 11.1 Required speed-ups (release) [C]

**A. Physics, with today's renderer, all jellies moving.** Allowed tick = 16.7 − script − render server (dragging means). No allowance for other engine work, so these are lower bounds.

| Jellies, CPU | Tick now | Rendering now | Allowed tick | Physics speed-up needed | With 2.5 ms reserve [E] |
|---|---:|---:|---:|---:|---:|
| 16 F | 11.46 | 10.28 | 6.4 | **1.8x** | 2.9x |
| 16 C | 15.66 | 13.00 | 3.7 | **4.3x** | about 13x |
| 24 C | 25.43 | 18.34 | none | not possible | |
| 32 F | 28.37 | 19.86 | none | not possible | |
| 32 C | 38.51 | 24.88 | none | not possible | |

**B. Physics, to reach the audit's targets** (2.4 / 4 / 6 ms at 16 / 24 / 32, settled): 16: 4.8x F, 6.6x C. 24: 6.4x C. 32: 4.5x F, 6.1x C.

**C. Renderer script, if physics met those targets** (also allowing 0.7 ms of other work [E]):

| Jellies, CPU | Script now | Allowed | Needed | With 2.5 ms reserve [E] |
|---|---:|---:|---:|---:|
| 16 F / C | 7.28 / 9.23 | 10.6 / 9.8 | none | up to 1.3x |
| 24 C | 13.55 | 7.2 | 1.9x | 2.9x |
| 32 F | 15.00 | 5.1 | 2.9x | 5.7x |
| 32 C | 18.93 | 4.0 | 4.7x | about 12x |

### 11.2 The seven questions

1. **Is 16 at 60 FPS achievable in release?** Not today. A settled pile gets there only at full speed with invalidation. Dragging gives about 29 FPS at full speed and about 7 once capped.
2. **How far are 24 and 32?** Far. Release physics alone is 25.7 ms (24, C) and 27.0 / 36.6 ms (32, F / C), and redrawing everything also exceeds a frame in the capped state. They need both much faster physics and a cheaper renderer.
3. **How much was due to debug builds?** A factor of 1.33 to 1.36 in physics and 1.07 to 1.15 in rendering script. The 16-jelly problem is **mainly a genuine runtime limit**: debug aggravates it, and at full speed release moves a settled pile across the threshold.
4. **Does invalidation materially help settled play?** At 16 yes: script falls by about 5 ms, and at full speed that doubles FPS. At 24 and 32 it saves script time (about 2.4 to 6.6 ms) but barely changes FPS while physics is overloaded.
5. **Is dragging still a rendering bottleneck?** Yes. In release it redraws at least 98% of jellies, costing 7 to 20 ms of script. It is one of two bottlenecks, with physics.
6. **How much physics improvement before considering Rust?** The question is whether GDScript can supply it. Needed: 1.8x at 16 at full speed, 4.3x at 16 capped, 4.5 to 6.6x for the audit's targets. Earlier estimates: exact GDScript fixes 10 to 20%, fixes plus threading at most about 2.6x at 16 [E, desktop, unmeasured on the phone]. GDScript might reach the full-speed 16 case; it is not expected to reach the capped case or 24/32.
7. **Is a native physics benchmark justified?** Yes, on release evidence: the shortfall remains after removing the debug penalty. This justifies **measuring** native speed, not adopting it. It would not solve rendering at 24 and 32.

**Design baseline.** Use the capped figures when planning. They are the conservative case, and this phone reached them within about 7 minutes under heavy load. Whether normal play triggers the cap is untested.

## 12. Recommended next experiment

Each item needs approval. Nothing here has been started.

1. **Native kernel benchmark on this phone** (audit stage 2), outside the game and without changing it.
   - Port edges, area and projection first, then recovery and the pair pass, fed with the same settled state.
   - Compare with the release phase times in appendix T4, with the CPU state recorded.
   - Run for at least 10 minutes and log the CPU frequency limit, so both states are covered.
   - Judge against: 4.3x for the whole tick (16 moving, capped, today's renderer) and 6.1 to 6.6x for the audit's targets. Kernel speed-up is not whole-tick speed-up.
   - Blockers: `CLAUDE.md` requires approval for native code; the audit found no Android NDK installed [R].
2. **Sustained-play check (about 30 min of phone time).** A workload that holds 60 FPS (about 8 to 10 jellies), logging the CPU limit, charging and on battery. It settles whether the capped state is the real baseline.
3. **Gap fill (about 10 min, after 30 idle minutes), optional.** 24 jellies at full speed and 32 debug rendering. Unlikely to change a conclusion.

**Owner decisions:** whether 24 and 32 jellies are real requirements (the game caps at 16), and whether rendering work is scheduled alongside physics.

---

## Appendix: raw measurements

Raw logs, screenshots, session records and tools are outside the repository, in `E:\dev\projects\jellypop-profiling\`:

| Path | Content |
|---|---|
| `logs\smoke\`, `logs\round1\`, `logs\round2\` | per run: full logcat, numbered result lines, screenshot, debug user file; `session.json` with device state |
| `logs\results.json`, `logs\tables.md`, `logs\timeline.txt` | parsed values, the tables below, per-case timeline |
| `logs\system_cpu_limit_logcat.txt` | filtered system log lines showing the CPU limit |
| `logs\apk_verification.txt`, `logs\device_initial_state.txt` | build and device records |
| `logs\repo_initial_checksums.txt`, `logs\repo_initial_git_status.txt` | repository state before the experiment |
| `project\`, `apk\`, `tools\` | scratch project, the two APKs, runner and parsing scripts |

Run labels: `S` = check run, `1.nn` / `2.nn` = round and launch number.

#### T1 Physics-only ticks (300 ticks per cell, ms, mean / P95 / max)

| Run | Jellies | Build | CPU | Settled, real step | Settled, phase timers on | Dragging, real step | Dragging, phase timers on |
|---|---|---|---|---|---|---|---|
| 1.01 | 16 | debug | F | 15.75 / 16.11 / 26.14 | 15.95 / 16.36 / 17.00 | 15.54 / 18.12 / 19.68 | 15.80 / 18.48 / 20.15 |
| S.01 | 16 | release | F | 11.71 / 11.98 / 23.81 | 11.79 / 12.10 / 13.32 | 11.57 / 13.63 / 14.84 | 11.72 / 13.83 / 15.04 |
| 1.03 | 16 | release | F | 11.61 / 11.88 / 21.90 | 11.67 / 11.95 / 12.68 | 11.46 / 13.50 / 14.73 | 11.59 / 13.64 / 14.91 |
| 2.11 | 16 | debug | C | 21.36 / 21.89 / 30.10 | 21.70 / 22.24 / 25.73 | 21.08 / 24.59 / 27.04 | 21.46 / 24.96 / 28.00 |
| 2.09 | 16 | release | C | 15.82 / 16.14 / 23.90 | 15.91 / 16.30 / 17.38 | 15.66 / 18.41 / 20.07 | 15.82 / 18.64 / 20.33 |
| 1.07 | 24 | debug | C | 34.34 / 34.93 / 41.52 | 34.71 / 35.30 / 35.50 | 33.85 / 40.26 / 42.41 | 34.26 / 40.46 / 42.94 |
| 2.05 | 24 | debug | C | 34.32 / 34.92 / 44.97 | 34.83 / 35.44 / 36.68 | 33.85 / 40.00 / 42.18 | 34.42 / 40.51 / 43.63 |
| 1.05 | 24 | release | C | 25.70 / 26.19 / 34.76 | 25.88 / 26.38 / 27.07 | 25.43 / 30.14 / 32.11 | 25.65 / 30.48 / 32.61 |
| 2.07 | 24 | release | C | 25.69 / 26.36 / 30.46 | 25.98 / 26.50 / 27.41 | 25.42 / 30.38 / 32.02 | 25.72 / 30.61 / 32.82 |
| 2.03 | 32 | debug | F | 35.95 / 36.52 / 50.35 | 36.47 / 37.07 / 38.11 | 37.70 / 43.32 / 44.24 | 38.34 / 44.05 / 45.03 |
| 2.01 | 32 | release | F | 26.99 / 27.46 / 41.50 | 27.37 / 27.83 / 28.60 | 28.37 / 32.82 / 33.42 | 28.93 / 33.51 / 34.15 |
| 1.09 | 32 | debug | C | 48.70 / 49.58 / 52.41 | 49.43 / 50.30 / 50.71 | 51.08 / 58.78 / 60.17 | 51.92 / 59.61 / 61.19 |
| 1.11 | 32 | release | C | 36.55 / 37.13 / 44.89 | 37.08 / 37.68 / 38.69 | 38.51 / 44.55 / 45.35 | 39.15 / 45.43 / 46.25 |

#### T2 Running window (physics live, overlay off, invalidation on, from the settled state)

| Run | Jellies | Build | CPU | FPS | Frame ms mean/P95/max | Tick ms mean/P95 (n) | Script mean/P95 | RS mean/P95 | Frames / s | Ticks per frame : frames | Catch-up frames | Game speed |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1.01 | 16 | debug | F | 7.4 | 134.4 / 139.9 / 141.7 | 15.72 / 16.07 (1171) | 3.72 / 7.06 | 6.24 / 7.35 | 149 / 20.0 | 4:2, 5:2, 6:2, 7:2, 8:141 | 149 | 0.975 |
| S.01 | 16 | release | F | 60.7 | 16.5 / 20.6 / 31.7 | 11.89 / 12.03 (296) | 1.70 / 3.54 | 2.49 / 2.92 | 300 / 4.9 | 0:15, 1:273, 2:12 | 12 | 1.002 |
| 1.03 | 16 | release | F | 63.2 | 15.8 / 18.7 / 29.6 | 11.79 / 11.89 (285) | 1.65 / 3.23 | 2.43 / 2.87 | 300 / 4.8 | 0:21, 1:272, 2:7 | 7 | 1.004 |
| 2.11 | 16 | debug | C | 5.4 | 185.5 / 189.4 / 191.0 | 21.30 / 21.76 (863) | 5.81 / 9.57 | 8.09 / 9.20 | 108 / 20.0 | 8:108 | 108 | 0.719 |
| 2.09 | 16 | release | C | 7.4 | 135.7 / 144.0 / 146.5 | 15.73 / 16.17 (1145) | 4.86 / 8.35 | 7.95 / 9.51 | 148 / 20.1 | 3:1, 4:3, 5:3, 6:1, 7:10, 8:130 | 148 | 0.951 |
| 1.07 | 24 | debug | C | 3.4 | 297.4 / 300.4 / 301.5 | 34.18 / 34.81 (543) | 13.84 / 15.83 | 8.76 / 9.19 | 68 / 20.2 | 8:68 | 68 | 0.448 |
| 2.05 | 24 | debug | C | 3.4 | 298.3 / 300.8 / 301.4 | 34.27 / 34.86 (543) | 14.09 / 16.25 | 8.65 / 9.03 | 68 / 20.3 | 8:68 | 68 | 0.447 |
| 1.05 | 24 | release | mixed | 4.5 | 220.1 / 228.1 / 228.8 | 24.90 / 25.90 (727) | 11.17 / 13.56 | 8.66 / 9.68 | 91 / 20.0 | 8:91 | 91 | 0.606 |
| 2.07 | 24 | release | C | 4.4 | 227.2 / 230.2 / 230.7 | 25.70 / 26.25 (711) | 11.61 / 14.44 | 8.83 / 10.02 | 89 / 20.2 | 8:89 | 89 | 0.587 |
| 2.03 | 32 | debug | F | 3.3 | 304.9 / 309.6 / 310.9 | 35.82 / 36.46 (527) | 9.22 / 14.12 | 8.09 / 8.44 | 66 / 20.1 | 8:66 | 66 | 0.437 |
| 2.01 | 32 | release | F | 4.3 | 230.4 / 235.1 / 237.8 | 26.82 / 27.32 (695) | 7.05 / 11.73 | 8.04 / 8.80 | 87 / 20.1 | 8:87 | 87 | 0.579 |
| 1.09 | 32 | debug | C | 2.4 | 413.4 / 419.4 / 420.0 | 48.56 / 49.39 (391) | 13.79 / 19.09 | 9.56 / 10.11 | 49 / 20.2 | 8:49 | 49 | 0.323 |
| 1.11 | 32 | release | C | 3.2 | 314.1 / 319.8 / 320.9 | 36.53 / 37.13 (511) | 11.08 / 16.83 | 9.61 / 10.13 | 64 / 20.1 | 8:64 | 64 | 0.424 |

#### T3 Paused, every jelly hidden (render-server floor, running window C3)

| Run | Jellies | Build | CPU | FPS | Script mean | RS mean |
|---|---|---|---|---|---|---|
| 1.01 | 16 | debug | F | 120.1 | 0.43 | 6.64 |
| S.01 | 16 | release | F | 120.4 | 0.37 | 6.87 |
| 1.03 | 16 | release | F | 120.4 | 0.36 | 6.86 |
| 2.11 | 16 | debug | C | 120.1 | 0.44 | 6.58 |
| 2.09 | 16 | release | C | 120.3 | 0.37 | 6.89 |
| 1.07 | 24 | debug | C | 119.7 | 0.48 | 6.59 |
| 2.05 | 24 | debug | C | 120.2 | 0.47 | 6.56 |
| 1.05 | 24 | release | C | 120.5 | 0.39 | 6.86 |
| 2.07 | 24 | release | C | 120.0 | 0.39 | 6.91 |
| 2.03 | 32 | debug | F | 120.5 | 0.51 | 6.51 |
| 2.01 | 32 | release | F | 120.1 | 0.43 | 6.84 |
| 1.09 | 32 | debug | C | 120.1 | 0.53 | 6.5 |
| 1.11 | 32 | release | C | 119.6 | 0.42 | 6.9 |

#### T4 Settled phase times (µs per tick, phase timers on)

| Phase | 16 deb F 1.01 | 16 rel F 1.03 | 16 deb C 2.11 | 16 rel C 2.09 | 24 deb C 1.07 | 24 deb C 2.05 | 24 rel C 1.05 | 24 rel C 2.07 | 32 deb F 2.03 | 32 rel F 2.01 | 32 deb C 1.09 | 32 rel C 1.11 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| area | 3598 | 2460 | 4869 | 3359 | 7218 | 7269 | 5016 | 5049 | 7122 | 4981 | 9685 | 6712 |
| edges | 3327 | 2376 | 4510 | 3237 | 6715 | 6748 | 4869 | 4887 | 6599 | 4798 | 8981 | 6476 |
| penetration recovery | 2263 | 1820 | 3105 | 2471 | 6046 | 6044 | 4876 | 4901 | 7320 | 5905 | 9830 | 7995 |
| pair pass (cull+contacts) | 2343 | 1777 | 3188 | 2419 | 5882 | 5894 | 4535 | 4543 | 6800 | 5287 | 9232 | 7190 |
| project bounds (iter) | 1431 | 1082 | 1936 | 1471 | 2877 | 2886 | 2200 | 2211 | 2819 | 2152 | 3812 | 2928 |
| shape match (weak) | 749 | 525 | 1034 | 718 | 1506 | 1510 | 1080 | 1072 | 1481 | 1060 | 2015 | 1431 |
| bending (weak) | 554 | 399 | 753 | 547 | 1118 | 1121 | 820 | 824 | 1097 | 802 | 1497 | 1088 |
| integrate | 496 | 356 | 677 | 489 | 994 | 995 | 722 | 722 | 973 | 709 | 1318 | 969 |
| bounds response | 396 | 289 | 544 | 397 | 791 | 792 | 573 | 574 | 740 | 536 | 999 | 729 |
| project bounds (contact) | 228 | 173 | 312 | 238 | 467 | 471 | 355 | 360 | 460 | 350 | 625 | 478 |
| finite check + derived | 203 | 150 | 279 | 206 | 414 | 414 | 306 | 308 | 402 | 298 | 549 | 411 |
| update_bounds | 128 | 96 | 173 | 132 | 258 | 257 | 197 | 197 | 250 | 188 | 341 | 260 |
| grab | 24 | 14 | 30 | 20 | 32 | 29 | 20 | 22 | 23 | 17 | 33 | 23 |
| edge-skin resolve | 8 | 6 | 12 | 9 | 13 | 13 | 11 | 11 | 10 | 9 | 15 | 11 |

#### T5 Dragging phase times (µs per tick, phase timers on)

| Phase | 16 deb F 1.01 | 16 rel F 1.03 | 16 deb C 2.11 | 16 rel C 2.09 | 24 deb C 1.07 | 24 deb C 2.05 | 24 rel C 1.05 | 24 rel C 2.07 | 32 deb F 2.03 | 32 rel F 2.01 | 32 deb C 1.09 | 32 rel C 1.11 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| area | 3599 | 2461 | 4870 | 3359 | 7217 | 7280 | 5018 | 5047 | 7122 | 4980 | 9678 | 6699 |
| edges | 3329 | 2373 | 4513 | 3232 | 6713 | 6752 | 4869 | 4890 | 6604 | 4791 | 8980 | 6467 |
| penetration recovery | 2520 | 2042 | 3437 | 2776 | 6646 | 6657 | 5400 | 5432 | 9775 | 7908 | 13114 | 10706 |
| pair pass (cull+contacts) | 1726 | 1339 | 2359 | 1833 | 4542 | 4544 | 3558 | 3555 | 5840 | 4571 | 7927 | 6216 |
| project bounds (iter) | 1390 | 1051 | 1881 | 1432 | 2799 | 2810 | 2142 | 2148 | 2776 | 2115 | 3741 | 2860 |
| shape match (weak) | 755 | 526 | 1037 | 721 | 1507 | 1518 | 1079 | 1074 | 1480 | 1060 | 2016 | 1439 |
| bending (weak) | 557 | 398 | 753 | 547 | 1121 | 1128 | 821 | 814 | 1096 | 803 | 1497 | 1093 |
| integrate | 501 | 360 | 681 | 490 | 1001 | 1001 | 731 | 725 | 972 | 711 | 1324 | 969 |
| bounds response | 344 | 253 | 472 | 345 | 687 | 687 | 503 | 504 | 666 | 488 | 902 | 663 |
| project bounds (contact) | 230 | 173 | 314 | 236 | 467 | 470 | 355 | 356 | 460 | 350 | 625 | 478 |
| finite check + derived | 205 | 150 | 279 | 207 | 417 | 413 | 306 | 306 | 404 | 298 | 551 | 410 |
| update_bounds | 128 | 96 | 174 | 133 | 258 | 258 | 196 | 196 | 251 | 188 | 344 | 260 |
| grab | 101 | 68 | 136 | 96 | 135 | 136 | 101 | 102 | 100 | 75 | 140 | 99 |
| edge-skin resolve | 207 | 150 | 287 | 210 | 379 | 377 | 273 | 276 | 428 | 310 | 583 | 419 |

#### T6 Rendering cases (invalidation profiler)

##### 16 jellies

| Run | Build | CPU | FPS cap | Scene | Inval. | FPS | Script mean/P95 | RS mean/P95 | Viewport CPU | Tick mean/P95 | Ticks/frame | Draws/frame | Skip % | Game speed | Catch-up frames | Frames / s |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1.02 | debug | F | none | settled | off | 7.5 | 7.61 / 7.92 | 6.17 / 6.74 | 5.795 | 15.51 / 15.68 | 7.60 | 16.0 | 0.0 | 0.951 | 148 | 151 / 20.1 |
| 1.02 | debug | F | none | settled | on | 7.8 | 3.89 / 7.30 | 6.13 / 6.87 | 5.794 | 15.52 / 15.64 | 7.53 | 6.94 | 56.7 | 0.977 | 153 | 156 / 20.0 |
| 1.02 | debug | F | none | dragging | off | 7.6 | 7.86 / 8.22 | 6.44 / 7.05 | 6.06 | 15.33 / 17.78 | 7.56 | 16.0 | 0.0 | 0.959 | 151 | 153 / 20.1 |
| 1.02 | debug | F | none | dragging | on | 7.6 | 7.92 / 8.81 | 6.38 / 7.05 | 6.028 | 15.36 / 17.89 | 7.62 | 15.85 | 0.9 | 0.960 | 150 | 152 / 20.1 |
| 1.02 | debug | F | none | paused | off | 89.1 | 7.76 / 8.02 | 2.94 / 3.11 | 2.709 | - | 0.67 | 16.0 | 0.0 | 0.995 | 0 | 300 / 3.4 |
| 1.02 | debug | F | none | paused | on | 120.5 | 1.11 / 2.13 | 6.28 / 7.78 | 4.086 | - | 0.50 | 0.72 | 95.5 | 1.004 | 0 | 300 / 2.5 |
| 1.02 | debug | F | 60 | settled | off | 7.4 | 8.00 / 8.96 | 6.53 / 7.04 | 6.156 | 15.47 / 15.56 | 7.74 | 16.0 | 0.0 | 0.950 | 148 | 148 / 20.1 |
| 1.02 | debug | F | 60 | settled | on | 7.6 | 3.94 / 7.25 | 6.44 / 7.12 | 6.185 | 15.51 / 15.66 | 7.69 | 6.82 | 57.4 | 0.977 | 152 | 153 / 20.1 |
| 1.02 | debug | F | 60 | dragging | off | 7.5 | 8.10 / 8.87 | 6.51 / 7.16 | 6.143 | 15.34 / 17.91 | 7.67 | 16.0 | 0.0 | 0.959 | 150 | 151 / 20.1 |
| 1.02 | debug | F | 60 | dragging | on | 7.5 | 8.10 / 8.90 | 6.64 / 7.20 | 6.36 | 15.32 / 17.78 | 7.66 | 15.95 | 0.3 | 0.958 | 150 | 151 / 20.1 |
| 2.12 | debug | C | none | settled | on | 5.5 | 5.98 / 10.48 | 7.95 / 9.32 | 7.393 | 21.18 / 21.32 | 7.80 | 7.32 | 54.2 | 0.719 | 110 | 111 / 20.1 |
| 2.12 | debug | C | none | settled | off | 5.3 | 11.25 / 11.75 | 7.67 / 8.04 | 7.138 | 21.13 / 21.32 | 7.89 | 16.0 | 0.0 | 0.701 | 107 | 107 / 20.1 |
| 2.12 | debug | C | none | dragging | on | 5.5 | 11.31 / 11.98 | 7.61 / 8.08 | 7.082 | 20.89 / 24.33 | 7.80 | 15.8 | 1.2 | 0.710 | 108 | 110 / 20.1 |
| 2.12 | debug | C | none | dragging | off | 5.4 | 11.49 / 11.94 | 7.70 / 8.15 | 7.16 | 20.83 / 24.34 | 7.83 | 16.0 | 0.0 | 0.709 | 108 | 109 / 20.1 |
| 2.12 | debug | C | none | paused | on | 120.0 | 1.10 / 2.37 | 6.33 / 7.91 | 4.012 | - | 0.50 | 0.78 | 95.1 | 0.994 | 0 | 300 / 2.5 |
| 2.12 | debug | C | none | paused | off | 69.1 | 10.13 / 10.43 | 3.70 / 3.87 | 3.427 | - | 0.87 | 16.0 | 0.0 | 1.002 | 0 | 300 / 4.3 |
| 2.12 | debug | C | 60 | settled | on | 5.6 | 6.10 / 11.61 | 7.68 / 9.57 | 7.336 | 20.90 / 21.45 | 7.87 | 7.12 | 55.5 | 0.728 | 112 | 112 / 20.2 |
| 2.12 | debug | C | 60 | settled | off | 5.3 | 11.55 / 12.25 | 7.72 / 8.42 | 7.215 | 21.04 / 21.37 | 7.89 | 16.0 | 0.0 | 0.703 | 107 | 107 / 20.0 |
| 2.12 | debug | C | 60 | dragging | on | 5.4 | 11.80 / 12.37 | 7.82 / 8.34 | 7.435 | 20.84 / 23.95 | 7.88 | 15.94 | 0.4 | 0.708 | 108 | 108 / 20.0 |
| 2.12 | debug | C | 60 | dragging | off | 5.4 | 11.73 / 12.18 | 8.00 / 8.40 | 7.455 | 20.75 / 24.72 | 7.90 | 16.0 | 0.0 | 0.708 | 108 | 108 / 20.1 |
| 1.04 | release | F | none | settled | off | 29.7 | 6.85 / 7.66 | 2.79 / 3.30 | 2.574 | 11.56 / 11.65 | 2.02 | 16.0 | 0.0 | 0.997 | 296 | 300 / 10.1 |
| 1.04 | release | F | none | settled | on | 58.7 | 1.85 / 4.20 | 2.57 / 3.08 | 2.377 | 11.79 / 11.92 | 1.02 | 3.21 | 79.9 | 1.002 | 20 | 300 / 5.1 |
| 1.04 | release | F | none | dragging | off | 30.0 | 7.25 / 8.04 | 2.79 / 3.08 | 2.57 | 11.29 / 13.21 | 2.00 | 16.0 | 0.0 | 0.997 | 272 | 300 / 10.0 |
| 1.04 | release | F | none | dragging | on | 29.3 | 7.38 / 8.14 | 2.86 / 3.26 | 2.652 | 11.30 / 13.35 | 2.04 | 15.88 | 0.7 | 0.996 | 281 | 300 / 10.2 |
| 1.04 | release | F | none | paused | off | 93.2 | 7.28 / 7.61 | 3.00 / 3.18 | 2.776 | - | 0.64 | 16.0 | 0.0 | 0.999 | 0 | 300 / 3.2 |
| 1.04 | release | F | none | paused | on | 120.5 | 1.00 / 2.09 | 6.54 / 8.10 | 4.274 | - | 0.50 | 0.72 | 95.5 | 0.997 | 0 | 300 / 2.5 |
| 1.04 | release | F | 60 | settled | off | 28.0 | 7.20 / 8.06 | 3.04 / 3.50 | 2.816 | 11.56 / 11.64 | 2.14 | 16.0 | 0.0 | 0.999 | 300 | 300 / 10.7 |
| 1.04 | release | F | 60 | settled | on | 54.8 | 1.92 / 4.54 | 2.82 / 3.30 | 2.663 | 11.79 / 11.91 | 1.10 | 3.27 | 79.6 | 1.002 | 29 | 300 / 5.5 |
| 1.04 | release | F | 60 | dragging | off | 28.7 | 7.46 / 8.26 | 3.03 / 3.32 | 2.807 | 11.27 / 13.22 | 2.08 | 16.0 | 0.0 | 0.997 | 290 | 300 / 10.4 |
| 1.04 | release | F | 60 | dragging | on | 28.1 | 7.52 / 8.29 | 3.07 / 3.36 | 2.911 | 11.30 / 13.28 | 2.13 | 15.98 | 0.1 | 0.998 | 291 | 300 / 10.7 |
| 2.10 | release | C | none | settled | on | 8.6 | 4.56 / 9.63 | 6.78 / 9.42 | 6.358 | 15.45 / 16.13 | 6.64 | 6.1 | 61.8 | 0.955 | 170 | 173 / 20.0 |
| 2.10 | release | C | none | settled | off | 7.3 | 9.65 / 10.63 | 7.44 / 8.20 | 6.985 | 15.49 / 16.00 | 7.69 | 16.0 | 0.0 | 0.931 | 145 | 146 / 20.1 |
| 2.10 | release | C | none | dragging | on | 7.1 | 10.32 / 10.92 | 7.50 / 8.20 | 7.045 | 15.61 / 18.31 | 7.77 | 15.85 | 1.0 | 0.924 | 141 | 143 / 20.0 |
| 2.10 | release | C | none | dragging | off | 7.1 | 10.40 / 11.02 | 7.74 / 8.28 | 7.257 | 15.50 / 18.32 | 7.76 | 16.0 | 0.0 | 0.922 | 141 | 143 / 20.1 |
| 2.10 | release | C | none | paused | on | 120.5 | 1.00 / 2.61 | 6.54 / 8.12 | 4.172 | - | 0.50 | 0.79 | 95.0 | 1.004 | 0 | 300 / 2.5 |
| 2.10 | release | C | none | paused | off | 73.7 | 9.23 / 9.49 | 3.77 / 3.93 | 3.499 | - | 0.81 | 16.0 | 0.0 | 0.999 | 0 | 300 / 4.1 |
| 2.10 | release | C | 60 | settled | on | 7.3 | 5.49 / 10.22 | 8.39 / 9.84 | 7.982 | 15.73 / 15.90 | 7.76 | 6.87 | 57.1 | 0.940 | 146 | 146 / 20.1 |
| 2.10 | release | C | 60 | settled | off | 7.0 | 10.50 / 11.13 | 7.95 / 8.53 | 7.47 | 15.75 / 15.87 | 7.77 | 16.0 | 0.0 | 0.909 | 140 | 141 / 20.1 |
| 2.10 | release | C | 60 | dragging | on | 7.0 | 10.77 / 11.28 | 7.96 / 8.48 | 7.564 | 15.59 / 18.25 | 7.82 | 15.96 | 0.3 | 0.918 | 140 | 141 / 20.0 |
| 2.10 | release | C | 60 | dragging | off | 7.0 | 10.71 / 11.19 | 8.03 / 8.58 | 7.54 | 15.57 / 18.21 | 7.82 | 16.0 | 0.0 | 0.917 | 140 | 141 / 20.1 |

##### 24 jellies

| Run | Build | CPU | FPS cap | Scene | Inval. | FPS | Script mean/P95 | RS mean/P95 | Viewport CPU | Tick mean/P95 | Ticks/frame | Draws/frame | Skip % | Game speed | Catch-up frames | Frames / s |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1.08 | debug | C | none | settled | off | 3.4 | 16.16 / 16.69 | 8.84 / 9.25 | 8.174 | 34.03 / 34.22 | 7.91 | 24.0 | 0.0 | 0.445 | 68 | 68 / 20.1 |
| 1.08 | debug | C | none | settled | on | 3.4 | 14.23 / 16.90 | 8.78 / 9.26 | 8.136 | 34.05 / 34.51 | 7.83 | 20.22 | 15.8 | 0.448 | 68 | 69 / 20.1 |
| 1.08 | debug | C | none | dragging | off | 3.4 | 16.56 / 16.97 | 8.67 / 9.17 | 8.004 | 33.50 / 39.08 | 7.93 | 24.0 | 0.0 | 0.449 | 68 | 68 / 20.0 |
| 1.08 | debug | C | none | dragging | on | 3.4 | 16.67 / 17.10 | 8.74 / 9.37 | 8.048 | 33.48 / 39.18 | 7.93 | 23.91 | 0.4 | 0.448 | 68 | 68 / 20.0 |
| 1.08 | debug | C | none | paused | off | 47.6 | 15.50 / 15.79 | 4.82 / 5.02 | 4.542 | - | 1.26 | 24.0 | 0.0 | 0.999 | 78 | 300 / 6.3 |
| 1.08 | debug | C | none | paused | on | 120.5 | 1.26 / 2.76 | 6.27 / 7.99 | 4.712 | - | 0.50 | 0.96 | 96.0 | 0.997 | 0 | 300 / 2.5 |
| 1.08 | debug | C | 60 | settled | off | 3.4 | 17.10 / 17.52 | 9.30 / 9.69 | 8.628 | 34.01 / 34.13 | 7.93 | 24.0 | 0.0 | 0.443 | 68 | 68 / 20.3 |
| 1.08 | debug | C | 60 | settled | on | 3.4 | 15.20 / 17.63 | 9.20 / 9.66 | 8.791 | 33.97 / 34.16 | 7.88 | 20.69 | 13.8 | 0.446 | 68 | 68 / 20.0 |
| 1.08 | debug | C | 60 | dragging | off | 3.4 | 17.22 / 17.78 | 9.10 / 9.69 | 8.445 | 33.49 / 39.12 | 7.93 | 24.0 | 0.0 | 0.447 | 68 | 68 / 20.1 |
| 1.08 | debug | C | 60 | dragging | on | 3.4 | 17.20 / 17.79 | 9.23 / 9.71 | 8.783 | 33.48 / 39.12 | 7.93 | 23.9 | 0.4 | 0.447 | 68 | 68 / 20.1 |
| 2.06 | debug | C | none | settled | on | 3.4 | 14.29 / 16.38 | 8.67 / 9.24 | 8.017 | 34.14 / 34.45 | 7.88 | 20.84 | 13.2 | 0.446 | 68 | 68 / 20.0 |
| 2.06 | debug | C | none | settled | off | 3.4 | 16.21 / 16.74 | 8.79 / 9.13 | 8.134 | 34.07 / 34.17 | 7.93 | 24.0 | 0.0 | 0.443 | 68 | 68 / 20.3 |
| 2.06 | debug | C | none | dragging | on | 3.4 | 16.17 / 17.09 | 8.61 / 9.16 | 7.946 | 33.74 / 38.97 | 7.78 | 23.58 | 1.8 | 0.447 | 68 | 69 / 20.0 |
| 2.06 | debug | C | none | dragging | off | 3.4 | 16.50 / 17.09 | 8.75 / 9.24 | 8.147 | 33.64 / 38.44 | 7.96 | 24.0 | 0.0 | 0.447 | 68 | 68 / 20.1 |
| 2.06 | debug | C | none | paused | on | 120.5 | 1.35 / 2.59 | 6.19 / 7.85 | 4.507 | - | 0.50 | 1.06 | 95.6 | 1.004 | 0 | 300 / 2.5 |
| 2.06 | debug | C | none | paused | off | 47.3 | 15.62 / 15.92 | 4.81 / 5.00 | 4.528 | - | 1.27 | 24.0 | 0.0 | 0.999 | 80 | 300 / 6.3 |
| 2.06 | debug | C | 60 | settled | on | 3.4 | 15.16 / 17.47 | 9.04 / 9.56 | 8.695 | 34.15 / 34.30 | 7.93 | 20.59 | 14.2 | 0.444 | 68 | 68 / 20.2 |
| 2.06 | debug | C | 60 | settled | off | 3.3 | 17.06 / 17.59 | 9.22 / 9.60 | 8.541 | 34.13 / 34.30 | 7.93 | 24.0 | 0.0 | 0.441 | 67 | 67 / 20.1 |
| 2.06 | debug | C | 60 | dragging | on | 3.4 | 17.07 / 17.70 | 9.05 / 9.51 | 8.62 | 33.56 / 39.33 | 7.93 | 23.91 | 0.4 | 0.446 | 68 | 68 / 20.1 |
| 2.06 | debug | C | 60 | dragging | off | 3.4 | 17.07 / 17.59 | 8.87 / 9.60 | 8.272 | 33.74 / 40.00 | 7.93 | 24.0 | 0.0 | 0.445 | 68 | 68 / 20.2 |
| 1.06 | release | C | none | settled | off | 4.4 | 14.37 / 14.86 | 8.78 / 9.79 | 8.205 | 25.52 / 25.62 | 7.89 | 24.0 | 0.0 | 0.582 | 89 | 89 / 20.1 |
| 1.06 | release | C | none | settled | on | 4.5 | 12.02 / 14.82 | 8.66 / 9.30 | 8.096 | 25.40 / 25.68 | 7.80 | 19.32 | 19.5 | 0.590 | 90 | 91 / 20.1 |
| 1.06 | release | C | none | dragging | off | 4.5 | 14.69 / 15.22 | 8.60 / 9.11 | 8.079 | 25.32 / 29.19 | 7.89 | 24.0 | 0.0 | 0.586 | 90 | 90 / 20.2 |
| 1.06 | release | C | none | dragging | on | 4.5 | 14.65 / 15.30 | 8.75 / 9.21 | 8.231 | 25.33 / 29.19 | 7.81 | 23.67 | 1.4 | 0.584 | 89 | 90 / 20.1 |
| 1.06 | release | C | none | paused | off | 53.2 | 13.45 / 13.79 | 4.79 / 4.98 | 4.525 | - | 1.13 | 24.0 | 0.0 | 1.000 | 38 | 300 / 5.6 |
| 1.06 | release | C | none | paused | on | 120.4 | 1.05 / 2.30 | 6.61 / 8.16 | 4.837 | - | 0.50 | 0.9 | 96.2 | 1.004 | 0 | 300 / 2.5 |
| 1.06 | release | C | 60 | settled | off | 4.4 | 15.10 / 15.73 | 9.07 / 9.57 | 8.496 | 25.42 / 25.72 | 7.92 | 24.0 | 0.0 | 0.580 | 88 | 88 / 20.0 |
| 1.06 | release | C | 60 | settled | on | 4.4 | 13.13 / 15.76 | 9.06 / 9.69 | 8.709 | 25.45 / 25.62 | 7.89 | 19.76 | 17.6 | 0.584 | 89 | 89 / 20.0 |
| 1.06 | release | C | 60 | dragging | off | 4.4 | 15.30 / 15.82 | 8.98 / 9.61 | 8.408 | 25.33 / 29.21 | 7.89 | 24.0 | 0.0 | 0.582 | 89 | 89 / 20.1 |
| 1.06 | release | C | 60 | dragging | on | 4.4 | 15.37 / 15.94 | 9.03 / 9.67 | 8.655 | 25.33 / 29.42 | 7.89 | 23.92 | 0.3 | 0.582 | 89 | 89 / 20.1 |
| 2.08 | release | C | none | settled | on | 4.5 | 11.85 / 14.44 | 8.90 / 10.23 | 8.304 | 25.54 / 25.68 | 7.81 | 19.44 | 19.0 | 0.587 | 90 | 91 / 20.2 |
| 2.08 | release | C | none | settled | off | 4.4 | 14.60 / 15.16 | 8.94 / 10.26 | 8.33 | 25.43 / 25.56 | 7.88 | 24.0 | 0.0 | 0.581 | 89 | 89 / 20.1 |
| 2.08 | release | C | none | dragging | on | 4.5 | 14.58 / 15.29 | 8.75 / 9.98 | 8.19 | 25.36 / 29.80 | 7.82 | 23.66 | 1.4 | 0.585 | 89 | 90 / 20.1 |
| 2.08 | release | C | none | dragging | off | 4.4 | 14.83 / 15.32 | 8.79 / 9.73 | 8.224 | 25.32 / 29.21 | 7.89 | 24.0 | 0.0 | 0.584 | 89 | 89 / 20.0 |
| 2.08 | release | C | none | paused | on | 120.5 | 1.12 / 2.51 | 6.52 / 8.25 | 4.738 | - | 0.50 | 1.0 | 95.8 | 1.004 | 0 | 300 / 2.5 |
| 2.08 | release | C | none | paused | off | 52.7 | 13.65 / 13.93 | 4.78 / 4.96 | 4.512 | - | 1.14 | 24.0 | 0.0 | 0.998 | 41 | 300 / 5.7 |
| 2.08 | release | C | 60 | settled | on | 4.4 | 13.17 / 15.92 | 9.19 / 9.82 | 8.685 | 25.46 / 25.60 | 7.89 | 19.84 | 17.3 | 0.584 | 89 | 89 / 20.0 |
| 2.08 | release | C | 60 | settled | off | 4.4 | 14.93 / 15.84 | 9.17 / 9.56 | 8.603 | 25.87 / 25.85 | 7.90 | 24.0 | 0.0 | 0.576 | 88 | 88 / 20.1 |
| 2.08 | release | C | 60 | dragging | on | 4.5 | 14.94 / 15.78 | 8.72 / 9.41 | 8.424 | 25.09 / 29.16 | 7.89 | 23.92 | 0.3 | 0.588 | 90 | 90 / 20.1 |
| 2.08 | release | C | 60 | dragging | off | 4.4 | 14.84 / 15.61 | 8.90 / 9.56 | 8.374 | 25.26 / 29.31 | 7.89 | 24.0 | 0.0 | 0.584 | 89 | 89 / 20.0 |

##### 32 jellies

| Run | Build | CPU | FPS cap | Scene | Inval. | FPS | Script mean/P95 | RS mean/P95 | Viewport CPU | Tick mean/P95 | Ticks/frame | Draws/frame | Skip % | Game speed | Catch-up frames | Frames / s |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1.10 | debug | C | none | settled | off | 2.4 | 21.53 / 22.00 | 9.78 / 10.16 | 9.035 | 48.63 / 49.21 | 7.96 | 32.0 | 0.0 | 0.315 | 48 | 48 / 20.2 |
| 1.10 | debug | C | none | settled | on | 2.4 | 16.08 / 21.88 | 9.56 / 10.18 | 8.828 | 48.59 / 48.92 | 7.90 | 22.29 | 30.4 | 0.319 | 49 | 49 / 20.2 |
| 1.10 | debug | C | none | dragging | off | 2.3 | 21.93 / 22.67 | 9.82 / 10.40 | 9.019 | 51.05 / 58.19 | 7.91 | 32.0 | 0.0 | 0.301 | 46 | 46 / 20.2 |
| 1.10 | debug | C | none | dragging | on | 2.3 | 21.45 / 22.69 | 9.72 / 10.35 | 8.892 | 50.99 / 58.60 | 7.77 | 30.79 | 3.8 | 0.301 | 46 | 47 / 20.2 |
| 1.10 | debug | C | none | paused | off | 36.0 | 21.16 / 21.59 | 5.87 / 6.09 | 5.582 | - | 1.67 | 32.0 | 0.0 | 1.000 | 200 | 300 / 8.3 |
| 1.10 | debug | C | none | paused | on | 120.0 | 1.50 / 2.87 | 6.11 / 7.71 | 5.317 | - | 0.50 | 1.25 | 96.1 | 1.000 | 0 | 300 / 2.5 |
| 1.10 | debug | C | 60 | settled | off | 2.4 | 22.64 / 23.10 | 10.27 / 10.71 | 9.483 | 48.44 / 49.06 | 7.98 | 32.0 | 0.0 | 0.314 | 48 | 48 / 20.3 |
| 1.10 | debug | C | 60 | settled | on | 2.4 | 16.78 / 23.12 | 10.24 / 10.88 | 9.645 | 48.56 / 48.74 | 7.92 | 22.33 | 30.2 | 0.319 | 49 | 49 / 20.3 |
| 1.10 | debug | C | 60 | dragging | off | 2.3 | 22.63 / 23.23 | 10.38 / 10.89 | 9.59 | 50.57 / 58.38 | 8.00 | 32.0 | 0.0 | 0.302 | 46 | 46 / 20.3 |
| 1.10 | debug | C | 60 | dragging | on | 2.3 | 22.68 / 23.55 | 10.28 / 10.88 | 9.763 | 51.57 / 59.24 | 7.89 | 31.37 | 2.0 | 0.300 | 46 | 46 / 20.1 |
| 2.04 | debug | mixed | none | settled | on | 2.6 | 14.13 / 19.40 | 8.91 / 10.08 | 8.115 | 46.86 / 49.40 | 7.77 | 21.31 | 33.4 | 0.331 | 51 | 52 / 20.3 |
| 2.04 | debug | C | none | settled | off | 2.4 | 21.34 / 21.98 | 9.53 / 10.26 | 8.767 | 48.73 / 49.51 | 7.94 | 32.0 | 0.0 | 0.314 | 48 | 48 / 20.2 |
| 2.04 | debug | C | none | dragging | on | 2.3 | 21.50 / 22.55 | 9.77 / 10.46 | 8.961 | 51.54 / 58.90 | 7.89 | 31.37 | 2.0 | 0.301 | 46 | 46 / 20.1 |
| 2.04 | debug | C | none | dragging | off | 2.3 | 22.01 / 22.59 | 9.98 / 10.33 | 9.189 | 50.24 / 58.56 | 7.98 | 32.0 | 0.0 | 0.302 | 46 | 46 / 20.3 |
| 2.04 | debug | C | none | paused | on | 120.5 | 1.45 / 2.65 | 6.12 / 7.83 | 5.265 | - | 0.50 | 1.2 | 96.3 | 1.004 | 0 | 300 / 2.5 |
| 2.04 | debug | C | none | paused | off | 35.4 | 21.43 / 21.78 | 6.06 / 6.26 | 5.776 | - | 1.69 | 32.0 | 0.0 | 1.000 | 208 | 300 / 8.5 |
| 2.04 | debug | C | 60 | settled | on | 2.4 | 16.56 / 22.72 | 10.26 / 10.86 | 9.555 | 48.41 / 48.62 | 7.90 | 21.92 | 31.5 | 0.319 | 49 | 49 / 20.2 |
| 2.04 | debug | C | 60 | settled | off | 2.4 | 22.80 / 23.34 | 10.37 / 10.91 | 9.591 | 48.42 / 48.96 | 7.98 | 32.0 | 0.0 | 0.315 | 48 | 48 / 20.3 |
| 2.04 | debug | C | 60 | dragging | on | 2.3 | 22.65 / 23.63 | 10.40 / 10.90 | 9.827 | 51.45 / 58.69 | 7.89 | 31.37 | 2.0 | 0.301 | 46 | 46 / 20.1 |
| 2.04 | debug | C | 60 | dragging | off | 2.3 | 22.82 / 23.30 | 10.45 / 10.96 | 9.742 | 50.49 / 58.66 | 7.98 | 32.0 | 0.0 | 0.301 | 46 | 46 / 20.3 |
| 1.12 | release | C | none | settled | off | 3.1 | 19.42 / 20.07 | 9.66 / 10.18 | 8.99 | 36.60 / 37.02 | 7.92 | 32.0 | 0.0 | 0.411 | 63 | 63 / 20.2 |
| 1.12 | release | C | none | settled | on | 3.2 | 13.04 / 19.55 | 9.72 / 10.34 | 9.011 | 36.54 / 36.80 | 7.91 | 19.66 | 38.6 | 0.420 | 64 | 64 / 20.1 |
| 1.12 | release | C | none | dragging | off | 3.0 | 19.89 / 20.33 | 9.79 / 10.39 | 9.114 | 38.45 / 45.19 | 7.93 | 32.0 | 0.0 | 0.392 | 60 | 60 / 20.2 |
| 1.12 | release | C | none | dragging | on | 3.0 | 19.75 / 20.58 | 9.85 / 10.57 | 9.143 | 38.89 / 45.23 | 7.92 | 31.57 | 1.4 | 0.392 | 60 | 60 / 20.2 |
| 1.12 | release | C | none | paused | off | 39.2 | 18.93 / 19.27 | 5.95 / 6.17 | 5.673 | - | 1.53 | 32.0 | 0.0 | 1.001 | 159 | 300 / 7.7 |
| 1.12 | release | C | none | paused | on | 120.0 | 1.38 / 2.45 | 6.35 / 8.07 | 5.463 | - | 0.50 | 1.39 | 95.7 | 1.007 | 0 | 300 / 2.5 |
| 1.12 | release | C | 60 | settled | off | 3.1 | 20.13 / 21.09 | 10.37 / 10.83 | 9.706 | 36.38 / 37.22 | 7.95 | 32.0 | 0.0 | 0.408 | 62 | 62 / 20.1 |
| 1.12 | release | C | 60 | settled | on | 3.2 | 13.60 / 19.77 | 10.26 / 10.82 | 9.731 | 36.27 / 37.08 | 7.85 | 19.97 | 37.6 | 0.419 | 65 | 65 / 20.3 |
| 1.12 | release | C | 60 | dragging | off | 2.9 | 20.82 / 21.34 | 10.40 / 10.99 | 9.708 | 38.52 / 45.20 | 7.93 | 32.0 | 0.0 | 0.390 | 60 | 60 / 20.4 |
| 1.12 | release | C | 60 | dragging | on | 3.0 | 20.58 / 21.41 | 10.42 / 11.06 | 9.877 | 38.22 / 44.81 | 7.87 | 31.52 | 1.5 | 0.390 | 60 | 60 / 20.2 |
| 2.02 | release | F | none | settled | on | 4.4 | 7.84 / 13.22 | 8.01 / 8.54 | 7.561 | 26.70 / 26.80 | 7.88 | 17.53 | 45.2 | 0.576 | 88 | 88 / 20.0 |
| 2.02 | release | F | none | settled | off | 4.3 | 14.42 / 15.43 | 8.19 / 8.80 | 7.712 | 26.71 / 26.92 | 7.88 | 32.0 | 0.0 | 0.560 | 86 | 86 / 20.2 |
| 2.02 | release | F | none | dragging | on | 4.1 | 14.52 / 15.58 | 8.08 / 8.70 | 7.611 | 27.92 / 32.31 | 7.88 | 31.61 | 1.2 | 0.535 | 82 | 82 / 20.1 |
| 2.02 | release | F | none | dragging | off | 4.1 | 14.59 / 15.34 | 8.26 / 9.07 | 7.781 | 28.07 / 32.36 | 7.89 | 32.0 | 0.0 | 0.535 | 82 | 82 / 20.1 |
| 2.02 | release | F | none | paused | on | 120.5 | 1.24 / 2.15 | 6.50 / 8.13 | 4.893 | - | 0.50 | 1.41 | 95.6 | 1.004 | 0 | 300 / 2.5 |
| 2.02 | release | F | none | paused | off | 49.1 | 15.00 / 15.40 | 4.86 / 5.12 | 4.62 | - | 1.22 | 32.0 | 0.0 | 0.999 | 66 | 300 / 6.1 |
| 2.02 | release | F | 60 | settled | on | 4.4 | 8.66 / 15.01 | 8.47 / 9.21 | 8.239 | 26.68 / 26.79 | 7.88 | 17.14 | 46.4 | 0.573 | 88 | 88 / 20.1 |
| 2.02 | release | F | 60 | settled | off | 4.2 | 15.07 / 16.19 | 8.71 / 9.27 | 8.205 | 26.69 / 26.80 | 7.93 | 32.0 | 0.0 | 0.558 | 85 | 85 / 20.1 |
| 2.02 | release | F | 60 | dragging | on | 4.1 | 15.10 / 16.19 | 8.54 / 9.09 | 8.262 | 27.92 / 32.16 | 7.88 | 31.63 | 1.1 | 0.533 | 82 | 82 / 20.2 |
| 2.02 | release | F | 60 | dragging | off | 4.0 | 15.49 / 16.31 | 8.95 / 9.46 | 8.199 | 29.23 / 33.30 | 7.95 | 32.0 | 0.0 | 0.524 | 80 | 80 / 20.2 |

#### T7 Run conditions

| Run | Session | Log name | Battery °C before | after | AP °C before | after | Android thermal status | Jellies | Particles | Refused | Settle hash |
|---|---|---|---|---|---|---|---|---|---|---|---|
| S.01 | smoke | 01_release_16_physics | 32.6 | 32.5 | 35.2 | 39.7 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 1.01 | round1 | 01_debug_16_physics | 32.5 | 32.5 | 38.3 | 41.2 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 1.02 | round1 | 02_debug_16_render | 32.5 | 32.9 | 41.2 | 43.3 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 1.03 | round1 | 03_release_16_physics | 32.9 | 33.0 | 42.7 | 43.0 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 1.04 | round1 | 04_release_16_render | 33.0 | 33.4 | 43.0 | 43.9 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 1.05 | round1 | 05_release_24_physics | 33.4 | 33.7 | 43.4 | 41.0 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 1.06 | round1 | 06_release_24_render | 33.7 | 34.1 | 42.1 | 40.8 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 1.07 | round1 | 07_debug_24_physics | 34.1 | 34.1 | 40.8 | 40.7 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 1.08 | round1 | 08_debug_24_render | 34.1 | 34.3 | 40.7 | 40.7 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 1.09 | round1 | 09_debug_32_physics | 34.3 | 34.4 | 40.7 | 40.6 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 1.10 | round1 | 10_debug_32_render | 34.4 | 34.5 | 42.1 | 41.0 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 1.11 | round1 | 11_release_32_physics | 34.5 | 34.5 | 41.3 | 40.9 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 1.12 | round1 | 12_release_32_render | 34.5 | 34.7 | 42.2 | 41.6 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 2.01 | round2 | 01_release_32_physics | 31.0 | 31.7 | 37.0 | 40.9 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 2.02 | round2 | 02_release_32_render_rev | 31.7 | 32.8 | 40.9 | 42.7 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 2.03 | round2 | 03_debug_32_physics | 32.8 | 33.3 | 44.8 | 43.8 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 2.04 | round2 | 04_debug_32_render_rev | 33.3 | 34.4 | 44.5 | 41.8 | 0/0 | 32 | 640 | 0 | ff25a05483ddaab7 |
| 2.05 | round2 | 05_debug_24_physics | 34.4 | 34.6 | 41.8 | 41.4 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 2.06 | round2 | 06_debug_24_render_rev | 34.6 | 34.8 | 42.3 | 42.1 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 2.07 | round2 | 07_release_24_physics | 34.8 | 34.8 | 42.6 | 41.3 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 2.08 | round2 | 08_release_24_render_rev | 34.8 | 34.9 | 41.3 | 43.6 | 0/0 | 24 | 480 | 0 | 25ce5b2139e88134 |
| 2.09 | round2 | 09_release_16_physics | 34.9 | 35.0 | 43.2 | 42.5 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 2.10 | round2 | 10_release_16_render_rev | 35.0 | 35.1 | 42.5 | 41.8 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 2.11 | round2 | 11_debug_16_physics | 35.1 | 35.1 | 42.7 | 41.6 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
| 2.12 | round2 | 12_debug_16_render_rev | 35.1 | 35.2 | 42.3 | 41.8 | 0/0 | 16 | 320 | 0 | 2bb043b4e9b7e8f9 |
