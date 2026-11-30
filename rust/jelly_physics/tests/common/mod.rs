//! Shared scenario helpers, matching the layouts of the GDScript tests.

#![allow(dead_code)]

use jelly_physics::math::{clampf, maxf};
use jelly_physics::{Body, BodyId, Params, Vec2, World};

pub const DT: f64 = 1.0 / 60.0;

pub fn v(x: f32, y: f32) -> Vec2 {
    Vec2::new(x, y)
}

pub fn body_at(x: f32, y: f32) -> Body {
    Body::new(Params::default(), v(x, y))
}

pub fn steps(world: &mut World, count: usize) {
    for _ in 0..count {
        world.step(DT);
    }
}

/// `count` jellies in staggered rows of three (`tests/profile_step_phases.gd`).
pub fn pile(count: usize) -> World {
    let mut world = World::default();
    for i in 0..count {
        let row = i / 3;
        let col = (i % 3) as f32;
        let x = if row % 2 == 0 {
            90.0 + col * 150.0
        } else {
            150.0 + col * 130.0
        };
        world.add_body(body_at(x, 700.0 - row as f32 * 125.0));
    }
    world
}

/// The 12-jelly pile of the collision suite, with a small deterministic jitter.
pub fn collision_pile(seed: u32) -> World {
    let mut rng = Rng(u64::from(seed) * 0x9E37_79B9 + 1);
    let mut world = World::default();
    for row in 0..4 {
        let xs = if row % 2 == 0 {
            [90.0, 240.0, 390.0]
        } else {
            [150.0, 300.0, 410.0]
        };
        for x in xs {
            let jx = rng.range(-6.0, 6.0);
            let jy = rng.range(-6.0, 6.0);
            world.add_body(body_at(x + jx, 700.0 - row as f32 * 125.0 + jy));
        }
    }
    world
}

/// Small deterministic generator (xorshift64*).
pub struct Rng(pub u64);

impl Rng {
    pub fn next_u64(&mut self) -> u64 {
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    pub fn unit(&mut self) -> f64 {
        (self.next_u64() >> 11) as f64 / (1u64 << 53) as f64
    }

    pub fn range(&mut self, low: f32, high: f32) -> f32 {
        low + (high - low) * self.unit() as f32
    }
}

/// The lowest jelly that has another resting above it.
pub fn lowest_covered_body(world: &World) -> BodyId {
    let bodies = world.bodies();
    let mut best: Option<usize> = None;
    for (i, body) in bodies.iter().enumerate() {
        let c = body.centroid();
        let covered = bodies.iter().enumerate().any(|(j, o)| {
            j != i && (o.centroid().x - c.x).abs() < 90.0 && o.centroid().y < c.y - 40.0
        });
        if covered && best.is_none_or(|b| c.y > bodies[b].centroid().y) {
            best = Some(i);
        }
    }
    world.ids()[best.expect("a covered jelly exists")]
}

/// Pointer path of the collision suite: alternates "up 400 px" and "right 60 px"
/// every 15 ticks.
pub fn pointer_goal(start: Vec2, tick: usize) -> Vec2 {
    let offset = if (tick / 15).is_multiple_of(2) {
        v(0.0, -400.0)
    } else {
        v(60.0, 0.0)
    };
    let goal = start + offset;
    Vec2::from_f64(clampf(goal.xd(), 20.0, 460.0), maxf(goal.yd(), 40.0))
}

pub fn move_toward(from: Vec2, to: Vec2, delta: f32) -> Vec2 {
    let d = to - from;
    let len = d.length();
    if len <= delta || len < 1e-5 {
        to
    } else {
        from + Vec2::new(d.x / len * delta, d.y / len * delta)
    }
}

/// Grabs a body at its centroid, drives the pointer and releases. `observe` runs
/// after every tick.
pub fn drag(
    world: &mut World,
    id: BodyId,
    speed: f32,
    ticks: usize,
    mut observe: impl FnMut(&World),
) {
    let start = world.body(id).expect("dragged body").centroid();
    let mut pointer = start;
    assert!(world.grab_begin(id, start));
    for tick in 0..ticks {
        pointer = move_toward(pointer, pointer_goal(start, tick), speed);
        world.grab_mut().target = pointer;
        world.step(DT);
        observe(world);
    }
    world.grab_mut().release();
}

/// Every particle is within the walls and above the floor.
pub fn assert_in_bounds(world: &World) {
    let b = world.config.bounds;
    for body in world.bodies() {
        let r = body.particle_radius() as f32;
        for p in body.positions() {
            assert!(p.x >= b.position.x + r - 0.01, "left wall: {p:?}");
            assert!(p.x <= b.end().x - r + 0.01, "right wall: {p:?}");
            assert!(p.y <= b.end().y - r + 0.01, "floor: {p:?}");
        }
    }
}

/// Raw bits of all particle state, for determinism checks.
pub fn state_bits(world: &World) -> Vec<u32> {
    world
        .bodies()
        .iter()
        .flat_map(|b| b.positions().iter().chain(b.prev_positions()))
        .flat_map(|p| [p.x.to_bits(), p.y.to_bits()])
        .collect()
}
