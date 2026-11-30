//! Standalone benchmark of the Rust solver (no Godot).
//!
//! ```text
//! jelly_physics_bench [--jellies 4,8,16,24,32] [--scenario settled,dragging,pile,chain]
//!                     [--ticks 600] [--repeat 3] [--phases] [--csv FILE]
//!                     [--soak SECONDS]
//! ```
//!
//! Each case builds its scenario, then times every tick. `--repeat` runs the case
//! again from scratch; all repeats must end in the same state. `--phases` adds a
//! second, instrumented run per case (its clock reads cost time, so use the plain
//! run for totals). `--soak` replaces the cases with a long randomised run that
//! watches stability, tick time, allocations and memory.

use std::alloc::{GlobalAlloc, Layout, System};
use std::fmt::Write as _;
use std::process::ExitCode;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

use jelly_physics::metrics::{all_finite, inside_stats};
use jelly_physics::{Body, Params, Phase, TimingProbe, Vec2, World};
use jelly_physics_bench::scenario::{state_hash, Run, Scenario, DT};

/// Counts heap allocations, to show that stepping makes none.
struct Counting;

static ALLOCATIONS: AtomicU64 = AtomicU64::new(0);
static LIVE_BYTES: AtomicU64 = AtomicU64::new(0);

// SAFETY: forwards every call unchanged to the system allocator; only counters are
// added.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        LIVE_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE_BYTES.fetch_sub(layout.size() as u64, Ordering::Relaxed);
        unsafe { System.dealloc(ptr, layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        LIVE_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        LIVE_BYTES.fetch_sub(layout.size() as u64, Ordering::Relaxed);
        unsafe { System.realloc(ptr, layout, new_size) }
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

struct Options {
    jellies: Vec<usize>,
    scenarios: Vec<Scenario>,
    ticks: usize,
    repeat: usize,
    phases: bool,
    csv: Option<String>,
    soak: Option<u64>,
}

const USAGE: &str = "usage: jelly_physics_bench [--jellies 4,8,16,24,32] \
[--scenario settled,dragging,pile,chain] [--ticks 600] [--repeat 3] [--phases] \
[--csv FILE] [--soak SECONDS]";

fn parse_options() -> Result<Options, String> {
    let mut o = Options {
        jellies: vec![4, 8, 16, 24, 32],
        scenarios: Scenario::ALL.to_vec(),
        ticks: 600,
        repeat: 3,
        phases: false,
        csv: None,
        soak: None,
    };
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{arg} needs a value"));
        match arg.as_str() {
            "--jellies" => {
                o.jellies = value()?
                    .split(',')
                    .map(|v| v.parse().ok().filter(|&n| n > 0))
                    .collect::<Option<_>>()
                    .ok_or("bad --jellies")?;
            }
            "--scenario" => {
                let text = value()?;
                if text != "all" {
                    o.scenarios = text
                        .split(',')
                        .map(Scenario::parse)
                        .collect::<Option<_>>()
                        .ok_or("bad --scenario")?;
                }
            }
            "--ticks" => o.ticks = value()?.parse().map_err(|_| "bad --ticks")?,
            "--repeat" => o.repeat = value()?.parse().map_err(|_| "bad --repeat")?,
            "--phases" => o.phases = true,
            "--csv" => o.csv = Some(value()?),
            "--soak" => o.soak = Some(value()?.parse().map_err(|_| "bad --soak")?),
            other => return Err(format!("unknown argument {other}\n{USAGE}")),
        }
    }
    if o.ticks == 0 || o.repeat == 0 {
        return Err("--ticks and --repeat must be positive".into());
    }
    Ok(o)
}

struct Stats {
    mean: f64,
    p50: f64,
    p95: f64,
    p99: f64,
    max: f64,
}

/// `values` in nanoseconds; result in microseconds.
fn stats(values: &mut [u64]) -> Stats {
    values.sort_unstable();
    let n = values.len();
    let at = |q: f64| values[((n as f64 * q) as usize).min(n - 1)] as f64 / 1000.0;
    Stats {
        mean: values.iter().sum::<u64>() as f64 / n as f64 / 1000.0,
        p50: at(0.50),
        p95: at(0.95),
        p99: at(0.99),
        max: values[n - 1] as f64 / 1000.0,
    }
}

fn main() -> ExitCode {
    let options = match parse_options() {
        Ok(o) => o,
        Err(e) => {
            eprintln!("{e}");
            return ExitCode::from(2);
        }
    };
    println!(
        "jelly_physics_bench {} | {} {} | {} build",
        env!("CARGO_PKG_VERSION"),
        std::env::consts::ARCH,
        std::env::consts::OS,
        if cfg!(debug_assertions) {
            "DEBUG-ASSERTIONS"
        } else {
            "release"
        }
    );
    let ok = match options.soak {
        Some(seconds) => soak(seconds, &options),
        None => cases(&options),
    };
    if ok {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(1)
    }
}

fn cases(o: &Options) -> bool {
    let mut csv = String::from(
        "scenario,jellies,repeat,ticks,mean_us,p50_us,p95_us,p99_us,max_us,allocations,buffer_bytes,state_hash\n",
    );
    let mut ok = true;
    println!(
        "settle: {} ticks where the scenario starts from rest; times are microseconds per 60 Hz tick",
        jelly_physics_bench::scenario::SETTLE_TICKS
    );
    println!(
        "{:<9} {:>7} {:>3} {:>9} {:>9} {:>9} {:>9} {:>9} {:>6} {:>8}  state",
        "scenario", "jellies", "run", "mean", "p50", "p95", "p99", "max", "allocs", "bytes"
    );
    for &scenario in &o.scenarios {
        for &jellies in &o.jellies {
            let mut first_hash = None;
            for repeat in 1..=o.repeat {
                let mut run = Run::new(scenario, jellies);
                let mut times = vec![0_u64; o.ticks];
                let before = ALLOCATIONS.load(Ordering::Relaxed);
                for t in &mut times {
                    run.input();
                    let start = Instant::now();
                    run.world.step(DT);
                    *t = start.elapsed().as_nanos() as u64;
                }
                let allocations = ALLOCATIONS.load(Ordering::Relaxed) - before;
                let s = stats(&mut times);
                let hash = state_hash(&run.world);
                let bytes = run.world.buffer_bytes();
                let healthy = all_finite(run.world.bodies()) && run.world.rebuilt().is_empty();
                let same = *first_hash.get_or_insert(hash) == hash;
                ok &= healthy && same && allocations == 0;
                println!(
                    "{:<9} {jellies:>7} {repeat:>3} {:>9.1} {:>9.1} {:>9.1} {:>9.1} {:>9.1} {allocations:>6} {bytes:>8}  {hash:016x}{}{}",
                    scenario.name(),
                    s.mean,
                    s.p50,
                    s.p95,
                    s.p99,
                    s.max,
                    if healthy { "" } else { "  NON-FINITE" },
                    if same { "" } else { "  DIFFERS FROM RUN 1" },
                );
                let _ = writeln!(
                    csv,
                    "{},{jellies},{repeat},{},{:.3},{:.3},{:.3},{:.3},{:.3},{allocations},{bytes},{hash:016x}",
                    scenario.name(),
                    o.ticks,
                    s.mean,
                    s.p50,
                    s.p95,
                    s.p99,
                    s.max
                );
            }
            if o.phases {
                print_phases(scenario, jellies, o.ticks);
            }
        }
    }
    if let Some(path) = &o.csv {
        if let Err(e) = std::fs::write(path, csv) {
            eprintln!("cannot write {path}: {e}");
            return false;
        }
        println!("wrote {path}");
    }
    ok
}

fn print_phases(scenario: Scenario, jellies: usize, ticks: usize) {
    let mut run = Run::new(scenario, jellies);
    let mut probe = TimingProbe::new();
    let mut total = 0_u64;
    for _ in 0..ticks {
        run.input();
        let start = Instant::now();
        run.world.step_probed(DT, &mut probe);
        total += start.elapsed().as_nanos() as u64;
    }
    println!(
        "  phases, instrumented run: {:.1} us per tick including clock reads",
        total as f64 / ticks as f64 / 1000.0
    );
    let measured: u64 = probe.nanos.iter().sum();
    for phase in Phase::ALL {
        let nanos = probe.nanos[phase as usize];
        println!(
            "    {:<24} {:>9.2} us  {:>5.1}%",
            phase.name(),
            nanos as f64 / ticks as f64 / 1000.0,
            100.0 * nanos as f64 / measured.max(1) as f64
        );
    }
}

/// Random drags, throws, spawns and removals for `seconds`, in windows of 10,000
/// ticks.
fn soak(seconds: u64, o: &Options) -> bool {
    const WINDOW: usize = 10_000;
    let jellies = o.jellies.iter().copied().max().unwrap_or(32);
    let mut rng = 0x1234_5678_9abc_def0_u64;
    let mut random = move |low: f64, high: f64| {
        rng ^= rng >> 12;
        rng ^= rng << 25;
        rng ^= rng >> 27;
        let unit = (rng.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 11) as f64 / (1_u64 << 53) as f64;
        low + unit * (high - low)
    };
    let mut world = World::default();
    println!("soak: {seconds} s, up to {jellies} jellies, windows of {WINDOW} ticks");
    println!(
        "{:>10} {:>8} {:>9} {:>9} {:>10} {:>11} {:>9} {:>10} {:>9}",
        "ticks",
        "jellies",
        "mean us",
        "p99 us",
        "max us",
        "live bytes",
        "rebuilt",
        "embedded",
        "escaped"
    );
    let started = Instant::now();
    let mut times = vec![0_u64; WINDOW];
    let mut total_ticks = 0_u64;
    let mut rebuilt = 0_u64;
    let mut escaped = 0_u64;
    let mut worst_embedded = 0;
    let mut target = Vec2::ZERO;
    let mut finite = true;
    while started.elapsed().as_secs() < seconds {
        for t in &mut times {
            // About once a second: one change to the scene or the pointer.
            if random(0.0, 60.0) < 1.0 {
                let roll = random(0.0, 100.0);
                let at = Vec2::from_f64(random(70.0, 410.0), random(-200.0, 500.0));
                if (roll < 25.0 && world.len() < jellies) || world.len() < 2 {
                    world.add_body(Body::new(Params::default(), at));
                } else if roll < 35.0 {
                    let id = world.ids()[random(0.0, world.len() as f64) as usize % world.len()];
                    world.remove_body(id);
                } else if roll < 75.0 {
                    let i = random(0.0, world.len() as f64) as usize % world.len();
                    let id = world.ids()[i];
                    let from = world.bodies()[i].centroid();
                    world.grab_begin(id, from);
                    target = at;
                } else {
                    world.grab_mut().release();
                }
            }
            if world.grab().is_active() {
                if random(0.0, 20.0) < 1.0 {
                    target = Vec2::from_f64(random(-50.0, 530.0), random(-300.0, 800.0));
                }
                world.grab_mut().target = target;
            }
            let start = Instant::now();
            world.step(DT);
            *t = start.elapsed().as_nanos() as u64;
            rebuilt += world.rebuilt().len() as u64;
        }
        total_ticks += WINDOW as u64;
        let s = stats(&mut times);
        // Health is checked between windows, outside the timings.
        finite &= all_finite(world.bodies());
        let bounds = world.config.bounds;
        escaped += world
            .bodies()
            .iter()
            .filter(|b| {
                let a = b.aabb();
                a.position.x < bounds.position.x - 1.0
                    || a.end().x > bounds.end().x + 1.0
                    || a.end().y > bounds.end().y + 1.0
            })
            .count() as u64;
        let embedded = inside_stats(world.bodies()).count;
        worst_embedded = worst_embedded.max(embedded);
        println!(
            "{total_ticks:>10} {:>8} {:>9.1} {:>9.1} {:>10.1} {:>11} {rebuilt:>9} {embedded:>10} {escaped:>9}",
            world.len(),
            s.mean,
            s.p99,
            s.max,
            LIVE_BYTES.load(Ordering::Relaxed),
        );
    }
    // Leave the pile alone and require it to end clean.
    world.grab_mut().release();
    for _ in 0..1200 {
        world.step(DT);
    }
    let end = inside_stats(world.bodies());
    println!(
        "soak finished: {total_ticks} ticks ({:.1} simulated hours), non-finite rebuilds {rebuilt}, \
         bodies outside the arena {escaped}, most embedded particles at a checkpoint {worst_embedded}, \
         embedded after 20 s of rest {}",
        total_ticks as f64 / 216_000.0,
        end.count
    );
    finite && rebuilt == 0 && escaped == 0 && end.count == 0
}
