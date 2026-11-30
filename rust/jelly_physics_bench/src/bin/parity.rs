//! Replays GDScript reference traces on the Rust solver and compares.
//!
//! ```text
//! parity <directory> [--perturb]
//! ```
//!
//! Whole-step traces are replayed without ever resynchronising, so differences
//! accumulate. Single-phase cases load the reference state after every function, so
//! each function is judged from identical input.
//!
//! Exit code 0: everything within the acceptance tolerances of
//! `docs/architecture/RUST-PHYSICS-MIGRATION-PLAN.md` section 6.
//! `--perturb` changes one input value by one unit in the last place; the run must
//! then report differences, which shows the comparison can fail.

use std::collections::BTreeMap;
use std::path::Path;
use std::process::ExitCode;

use jelly_physics::boundary::{project_bounds, resolve_bounds_with_response};
use jelly_physics::collision::polygon::is_point_in_polygon;
use jelly_physics::collision::{
    recover_embedded, resolve_shell_contacts, solve_body_pair, ShellGate,
};
use jelly_physics::constraints::{
    iteration_stiffness, solve_area, solve_bending, solve_edges, solve_shape,
};
use jelly_physics::integrator::integrate;
use jelly_physics::{Body, BodyId, ContactBuffer, Grab, ShellBuffer, Structure, World};
use jelly_physics_bench::compare::Diff;
use jelly_physics_bench::trace::{op, phase, Reader, StateData, StructureData};

/// Acceptance: whole-step difference over the first `EARLY_TICKS` ticks, in pixels.
const STEP_TOLERANCE: f64 = 0.01;
const EARLY_TICKS: u64 = 120;
/// Acceptance: single-phase difference.
const PHASE_TOLERANCE: f64 = 0.001;

#[derive(Default)]
struct ScenarioResult {
    ticks: u64,
    body_ticks: u64,
    max_bodies: usize,
    diff: Diff,
    early_max: f64,
    early_structural: u64,
    first_differing_tick: Option<u64>,
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let perturb = args.iter().any(|a| a == "--perturb");
    let Some(dir) = args.iter().find(|a| !a.starts_with("--")) else {
        eprintln!("usage: parity <directory> [--perturb]");
        return ExitCode::from(2);
    };
    match run(Path::new(dir), perturb) {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::from(1),
        Err(error) => {
            eprintln!("parity: {error}");
            ExitCode::from(2)
        }
    }
}

fn run(dir: &Path, perturb: bool) -> Result<bool, String> {
    let mut paths: Vec<_> = std::fs::read_dir(dir)
        .map_err(|e| format!("{}: {e}", dir.display()))?
        .filter_map(|entry| entry.ok().map(|e| e.path()))
        .collect();
    paths.sort();

    let mut passed = true;
    let mut identical = 0;
    let mut scenarios = 0;
    let mut total = Diff::default();
    let mut total_ticks = 0;
    let mut total_body_ticks = 0;
    println!(
        "target: {} {}",
        std::env::consts::ARCH,
        std::env::consts::OS
    );
    println!(
        "{:<28} {:>6} {:>6} {:>12} {:>10} {:>12} {:>11}  result",
        "whole-step scenario", "ticks", "bodies", "values", "differing", "max diff", "first tick"
    );
    for path in paths
        .iter()
        .filter(|p| p.extension().is_some_and(|e| e == "trace"))
    {
        let name = path
            .file_stem()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned();
        let data = std::fs::read(path).map_err(|e| format!("{name}: {e}"))?;
        let r = replay(&data, perturb).map_err(|e| format!("{name}: {e}"))?;
        scenarios += 1;
        let ok = r.early_structural == 0 && r.early_max <= STEP_TOLERANCE;
        let exact = r.diff.is_identical();
        let verdict = if exact {
            identical += 1;
            "identical"
        } else if ok && r.diff.within(STEP_TOLERANCE) {
            "within tolerance"
        } else if ok {
            passed = false;
            "LATE DIVERGENCE (needs a named cause)"
        } else {
            passed = false;
            "FAIL"
        };
        println!(
            "{name:<28} {:>6} {:>6} {:>12} {:>10} {:>12.3e} {:>11}  {verdict}",
            r.ticks,
            r.max_bodies,
            r.diff.values,
            r.diff.differing,
            r.diff.max_abs,
            r.first_differing_tick
                .map_or("-".to_string(), |t| t.to_string()),
        );
        if let Some(first) = &r.diff.first {
            println!("    first difference: {first}");
        }
        total.merge(&r.diff);
        total_ticks += r.ticks;
        total_body_ticks += r.body_ticks;
    }
    println!(
        "whole step: {identical}/{scenarios} scenarios bit-identical; {total_ticks} ticks, \
         {total_body_ticks} body-ticks, {} values, {} differing, {} structural mismatches, \
         largest difference {:.3e}",
        total.values, total.differing, total.structural, total.max_abs
    );
    print_fields("whole step", &total);

    for path in paths
        .iter()
        .filter(|p| p.extension().is_some_and(|e| e == "phase"))
    {
        let data = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
        let results = replay_phases(&data, perturb).map_err(|e| format!("phases: {e}"))?;
        println!();
        println!(
            "{:<24} {:>9} {:>12} {:>10} {:>12} {:>10}  result",
            "single phase", "calls", "values", "differing", "max diff", "acted"
        );
        let mut phase_total = Diff::default();
        for (code, (calls, acted, diff)) in &results {
            phase_total.merge(diff);
            let ok = diff.within(PHASE_TOLERANCE);
            passed &= ok;
            let verdict = if diff.is_identical() {
                "identical"
            } else if ok {
                "within tolerance"
            } else {
                "FAIL"
            };
            println!(
                "{:<24} {calls:>9} {:>12} {:>10} {:>12.3e} {acted:>10}  {verdict}",
                phase::name(*code),
                diff.values,
                diff.differing,
                diff.max_abs
            );
            if let Some(first) = &diff.first {
                println!("    first difference: {first}");
            }
        }
        print_fields("single phase", &phase_total);
    }
    if scenarios == 0 {
        return Err("no .trace files found".into());
    }
    println!();
    println!(
        "{}",
        if passed {
            "PARITY PASSED"
        } else {
            "PARITY FAILED"
        }
    );
    Ok(passed)
}

fn print_fields(title: &str, diff: &Diff) {
    println!();
    println!(
        "{:<24} {:>12} {:>10} {:>12}",
        format!("{title}, by value"),
        "compared",
        "differing",
        "max diff"
    );
    for (name, f) in &diff.fields {
        println!(
            "  {name:<22} {:>12} {:>10} {:>12.3e}",
            f.values, f.differing, f.max_abs
        );
    }
}

fn body_from(
    params: jelly_physics::Params,
    s: &StructureData,
    state: &StateData,
) -> Result<Body, String> {
    let structure = Structure {
        particle_radius: s.particle_radius,
        rest_area: s.rest_area,
        winding_sign: s.winding_sign,
        rest_offsets: &s.rest_offsets,
        edge_rest: &s.edge_rest,
        bend_rest: &s.bend_rest,
    };
    Body::from_parts(
        params,
        structure,
        &state.positions,
        &state.prev_positions,
        &state.inv_masses,
    )
    .map_err(|e| e.to_string())
}

fn replay(data: &[u8], mut perturb: bool) -> Result<ScenarioResult, String> {
    let mut r = Reader::new(data, "JPT1")?;
    let mut world = World::default();
    let mut result = ScenarioResult::default();
    // Differences outside a step (build, grab patch).
    loop {
        let code = r.u8()?;
        match code {
            op::END => break,
            op::CONFIG => world.config = r.config()?,
            op::ADD => {
                let params = r.params()?;
                let center = r.vec()?;
                world.add_body(Body::new(params, center));
            }
            op::STRUCTURE => {
                let index = r.u32()? as usize;
                let structure = r.structure()?;
                let state = r.state()?;
                let body = world.bodies().get(index).ok_or("bad index")?;
                let tick = result.ticks;
                result.diff.structure(body, &structure, || {
                    format!("tick {tick} body {index} build")
                });
                result
                    .diff
                    .body(body, &state, || format!("tick {tick} body {index} build"));
                if perturb {
                    perturb = false;
                    let p = &mut world.bodies_mut()[index].positions_mut()[0];
                    p.x = f32::from_bits(p.x.to_bits() + 1);
                }
            }
            op::REMOVE => {
                let index = r.u32()? as usize;
                let id = *world.ids().get(index).ok_or("bad index")?;
                world.remove_body(id);
            }
            op::REBUILD => {
                let index = r.u32()? as usize;
                let params = r.params()?;
                let center = r.vec()?;
                let rotation = r.f64()?;
                let body = world.bodies_mut().get_mut(index).ok_or("bad index")?;
                body.params = params;
                body.build(center, rotation);
            }
            op::PARAMS => {
                let index = r.u32()? as usize;
                let params = r.params()?;
                world.bodies_mut().get_mut(index).ok_or("bad index")?.params = params;
            }
            op::MASS => {
                let index = r.u32()? as usize;
                world
                    .bodies_mut()
                    .get_mut(index)
                    .ok_or("bad index")?
                    .update_mass();
            }
            op::SET_PARTICLE => {
                let index = r.u32()? as usize;
                let particle = r.u32()? as usize;
                let (pos, prev, inv) = (r.vec()?, r.vec()?, r.f32()?);
                let body = world.bodies_mut().get_mut(index).ok_or("bad index")?;
                body.positions_mut()[particle] = pos;
                body.prev_positions_mut()[particle] = prev;
                body.inv_masses_mut()[particle] = inv;
            }
            op::GRAB_BEGIN => {
                let index = r.u32()? as usize;
                let point = r.vec()?;
                let ok = r.u32()? != 0;
                let n = r.u32()? as usize;
                let indices: Vec<u32> = (0..n).map(|_| r.u32()).collect::<Result<_, _>>()?;
                let offsets = r.vecs()?;
                let weights = r.floats()?;
                let id = *world.ids().get(index).ok_or("bad index")?;
                let got = world.grab_begin(id, point);
                let tick = result.ticks;
                if got != ok {
                    result
                        .diff
                        .mismatch(|| format!("tick {tick} grab begin: {got} vs {ok}"));
                }
                let (gi, go, gw) = world.grab().patch();
                if gi.len() != indices.len()
                    || gi.iter().zip(&indices).any(|(&a, &b)| a != b as usize)
                {
                    result
                        .diff
                        .mismatch(|| format!("tick {tick} grab patch indices"));
                } else {
                    result
                        .diff
                        .vecs("grab offset", go, &offsets, || format!("tick {tick}"));
                    result
                        .diff
                        .floats("grab weight", gw, &weights, || format!("tick {tick}"));
                }
            }
            op::GRAB_TARGET => world.grab_mut().target = r.vec()?,
            op::GRAB_RELEASE => world.grab_mut().release(),
            op::GRAB_CONFIG => {
                world.grab_mut().strength = r.f64()?;
                world.grab_mut().max_step_factor = r.f64()?;
            }
            op::STEP => {
                let dt = r.f64()?;
                world.step(dt);
                result.ticks += 1;
                let tick = result.ticks;
                let n = r.u32()? as usize;
                let mut diff = Diff::default();
                if n != world.len() {
                    diff.mismatch(|| format!("tick {tick}: {} bodies, reference {n}", world.len()));
                }
                for index in 0..n {
                    let state = r.state()?;
                    if let Some(body) = world.bodies().get(index) {
                        diff.body(body, &state, || format!("tick {tick} body {index}"));
                    }
                }
                let contacts = r.contacts()?;
                let points = world.contacts().points();
                diff.vecs("contact point", points, &contacts, || {
                    format!("tick {tick}")
                });
                let active = r.u32()? != 0;
                if active != world.grab().is_active() {
                    diff.mismatch(|| format!("tick {tick}: grab active differs"));
                }
                result.body_ticks += n as u64;
                result.max_bodies = result.max_bodies.max(n);
                if !diff.is_identical() && result.first_differing_tick.is_none() {
                    result.first_differing_tick = Some(tick);
                }
                if tick <= EARLY_TICKS {
                    result.early_max = result.early_max.max(diff.max_abs);
                    result.early_structural += diff.structural;
                }
                result.diff.merge(&diff);
            }
            other => return Err(format!("unknown op {other} at byte {}", r.offset())),
        }
    }
    Ok(result)
}

/// Per phase: calls, calls that changed something by the reference's own count, and
/// differences.
type PhaseResults = BTreeMap<u8, (u64, u64, Diff)>;

fn replay_phases(data: &[u8], mut perturb: bool) -> Result<PhaseResults, String> {
    let mut r = Reader::new(data, "JPP1")?;
    let mut results = PhaseResults::new();
    let mut bodies: Vec<Body> = Vec::new();
    let mut shell = ShellBuffer::new();
    let mut contacts = ContactBuffer::new();
    let mut case = 0u64;
    loop {
        let code = r.u8()?;
        if code == phase::END {
            break;
        }
        if code == phase::LOAD {
            case += 1;
            bodies.clear();
            for _ in 0..2 {
                let params = r.params()?;
                let structure = r.structure()?;
                let state = r.state()?;
                let mut body = body_from(params, &structure, &state)?;
                body.set_derived(state.centroid, state.rotation, state.aabb);
                bodies.push(body);
            }
            if perturb {
                perturb = false;
                let p = &mut bodies[0].positions_mut()[0];
                p.x = f32::from_bits(p.x.to_bits() + 1);
            }
            continue;
        }
        let entry = results.entry(code).or_default();
        entry.0 += 1;
        let diff = &mut entry.2;
        match code {
            phase::STIFFNESS => {
                let k = r.f64()?;
                let n = i64::from(r.u32()?);
                let want = r.f64()?;
                let got = iteration_stiffness(k, n);
                diff.f64("stiffness", got, want, || format!("k {k} n {n}"));
                continue;
            }
            phase::POLYGON => {
                let point = r.vec()?;
                let polygon = r.vecs()?;
                let want = r.u32()? != 0;
                let got = is_point_in_polygon(point, &polygon);
                diff.values += 1;
                entry.1 += u64::from(want);
                if got != want {
                    entry.2.differing += 1;
                    entry.2.mismatch(|| {
                        format!("point {point:?} polygon {polygon:?}: {got} vs {want}")
                    });
                }
                continue;
            }
            _ => {}
        }
        contacts.clear();
        // Arguments precede the expected results.
        let mut returned: usize = 0;
        match code {
            phase::UPDATE_DERIVED => bodies.iter_mut().for_each(Body::update_derived),
            phase::INTEGRATE => {
                let gravity = r.vec()?;
                let (dt, max_step) = (r.f64()?, r.f64()?);
                bodies
                    .iter_mut()
                    .for_each(|b| integrate(b, gravity, dt, max_step));
            }
            phase::BOUNDS_RESPONSE => {
                let bounds = r.rect()?;
                for b in &mut bodies {
                    resolve_bounds_with_response(b, bounds, Some(&mut contacts));
                }
            }
            phase::BENDING => {
                let k = r.f64()?;
                bodies.iter_mut().for_each(|b| solve_bending(b, k));
            }
            phase::SHAPE => {
                let k = r.f64()?;
                bodies.iter_mut().for_each(|b| solve_shape(b, k));
            }
            phase::EDGES => {
                let k = r.f64()?;
                bodies.iter_mut().for_each(|b| solve_edges(b, k));
            }
            phase::AREA => {
                let (k, pressure) = (r.f64()?, r.f64()?);
                bodies.iter_mut().for_each(|b| solve_area(b, k, pressure));
            }
            phase::PROJECT => {
                let bounds = r.rect()?;
                bodies.iter_mut().for_each(|b| project_bounds(b, bounds));
            }
            phase::PAIR => {
                let gate_sq = r.f64()?;
                let n = r.u32()? as usize;
                let want: Vec<(usize, usize, usize)> = (0..n)
                    .map(|_| Ok((r.u32()? as usize, r.u32()? as usize, r.u32()? as usize)))
                    .collect::<Result<_, String>>()?;
                shell.clear();
                let (first, second) = bodies.split_at_mut(1);
                returned = solve_body_pair(
                    &mut first[0],
                    &mut second[0],
                    Some(&mut contacts),
                    Some(ShellGate {
                        buffer: &mut shell,
                        a: 0,
                        b: 1,
                        gate_sq,
                    }),
                );
                let got: Vec<(usize, usize, usize)> = shell
                    .candidates()
                    .iter()
                    .map(|c| (c.own, c.index, c.near))
                    .collect();
                if got != want {
                    diff.mismatch(|| format!("case {case}: edge-skin candidates differ"));
                }
            }
            phase::SHELL => {
                let (target, cap) = (r.f64()?, r.f64()?);
                returned = resolve_shell_contacts(&mut bodies, &shell, target, cap);
            }
            phase::RECOVER => {
                let direction = r.u32()?;
                let cap = r.f64()?;
                let (first, second) = bodies.split_at_mut(1);
                let (a, b) = if direction == 0 {
                    (&mut first[0], &mut second[0])
                } else {
                    (&mut second[0], &mut first[0])
                };
                returned = recover_embedded(a, b, Some(&mut contacts), cap);
            }
            phase::GRAB => {
                let point = r.vec()?;
                let finite = r.u32()? != 0;
                let movement = r.vec()?;
                let mut grab = Grab::default();
                grab.strength = r.f64()?;
                grab.max_step_factor = r.f64()?;
                let iterations = i64::from(r.u32()?);
                let n = r.u32()? as usize;
                let want: Vec<u32> = (0..n).map(|_| r.u32()).collect::<Result<_, _>>()?;
                let began = finite && grab.begin(BodyId(1), &bodies[0], point);
                let got = grab.patch().0;
                if got.len() != want.len() || got.iter().zip(&want).any(|(&a, &b)| a != b as usize)
                {
                    diff.mismatch(|| format!("case {case}: grab patch {got:?} vs {want:?}"));
                }
                if began {
                    grab.target = point + movement;
                    grab.begin_substep();
                    for _ in 0..iterations {
                        grab.solve(&mut bodies[0], iterations);
                    }
                }
                returned = usize::from(began);
            }
            other => return Err(format!("unknown phase {other} at byte {}", r.offset())),
        }
        let want_returned = r.u32()? as usize;
        if returned != want_returned {
            diff.mismatch(|| {
                format!("case {case}: returned {returned}, reference {want_returned}")
            });
        }
        let mut states = Vec::with_capacity(2);
        for (index, body) in bodies.iter().enumerate() {
            let state = r.state()?;
            diff.body(body, &state, || format!("case {case} body {index}"));
            states.push(state);
        }
        let want_contacts = r.contacts()?;
        diff.vecs("contact point", contacts.points(), &want_contacts, || {
            format!("case {case}")
        });
        entry.1 += u64::from(want_returned > 0);
        // Resynchronise so that the next function starts from identical input.
        for (body, state) in bodies.iter_mut().zip(&states) {
            body.set_state(&state.positions, &state.prev_positions, &state.inv_masses)
                .map_err(|e| e.to_string())?;
            body.set_derived(state.centroid, state.rotation, state.aabb);
        }
    }
    Ok(results)
}
