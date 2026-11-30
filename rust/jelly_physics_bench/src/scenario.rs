//! Benchmark scenarios. `tests/benchmark_backends.gd` builds the same ones in Godot:
//! positions, pointer paths and tick counts must stay in step, which the final state
//! hash shows.

use jelly_physics::math::{clampf, maxf};
use jelly_physics::{Body, BodyId, Params, Vec2, World};

pub const DT: f64 = 1.0 / 60.0;
pub const SETTLE_TICKS: usize = 480;
/// Pointer speed of the scripted drag, pixels per tick.
pub const DRAG_SPEED: f32 = 40.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scenario {
    /// A pile at rest.
    Settled,
    /// The bottom jelly of a settled pile pulled up and sideways.
    Dragging,
    /// Jellies dropped together from height: many simultaneous collisions while a
    /// dense pile forms.
    Pile,
    /// One jelly thrown down onto a settled pile: a spreading disturbance.
    Chain,
}

impl Scenario {
    pub const ALL: [Scenario; 4] = [
        Scenario::Settled,
        Scenario::Dragging,
        Scenario::Pile,
        Scenario::Chain,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Scenario::Settled => "settled",
            Scenario::Dragging => "dragging",
            Scenario::Pile => "pile",
            Scenario::Chain => "chain",
        }
    }

    pub fn parse(text: &str) -> Option<Scenario> {
        match text {
            "collisions" => Some(Scenario::Pile),
            _ => Scenario::ALL.into_iter().find(|s| s.name() == text),
        }
    }
}

/// Position of jelly `i` in the settled-pile layout: staggered rows of three.
pub fn grid_position(i: usize) -> Vec2 {
    let row = i / 3;
    let col = (i % 3) as f64;
    let x = if row.is_multiple_of(2) {
        90.0 + col * 150.0
    } else {
        150.0 + col * 130.0
    };
    Vec2::from_f64(x, 700.0 - row as f64 * 125.0)
}

/// Position of jelly `i` in the falling layout.
pub fn drop_position(i: usize) -> Vec2 {
    let row = i / 3;
    let col = (i % 3) as f64;
    Vec2::from_f64(
        90.0 + col * 140.0 + (row % 2) as f64 * 40.0,
        500.0 - row as f64 * 180.0,
    )
}

/// A running scenario: `tick` is one measured step including its input.
pub struct Run {
    pub world: World,
    pub scenario: Scenario,
    dragged: Option<(BodyId, Vec2)>,
    pointer: Vec2,
    ticks: usize,
}

impl Run {
    /// Builds the scenario and performs everything before the measured part.
    pub fn new(scenario: Scenario, jellies: usize) -> Run {
        let mut world = World::default();
        for i in 0..jellies {
            let at = if scenario == Scenario::Pile {
                drop_position(i)
            } else {
                grid_position(i)
            };
            world.add_body(Body::new(Params::default(), at));
        }
        if scenario != Scenario::Pile {
            for _ in 0..SETTLE_TICKS {
                world.step(DT);
            }
        }
        let mut run = Run {
            world,
            scenario,
            dragged: None,
            pointer: Vec2::ZERO,
            ticks: 0,
        };
        match scenario {
            Scenario::Dragging => {
                let id = run.world.ids()[0];
                let start = run.world.bodies()[0].centroid();
                run.world.grab_begin(id, start);
                run.dragged = Some((id, start));
                run.pointer = start;
            }
            Scenario::Chain => {
                let top = run
                    .world
                    .bodies()
                    .iter()
                    .map(|b| b.centroid().yd())
                    .fold(f64::INFINITY, f64::min);
                let last = run.world.len() - 1;
                let body = &mut run.world.bodies_mut()[last];
                body.build(Vec2::from_f64(240.0, top - 300.0), 0.0);
                body.set_step_velocity(Vec2::new(0.0, 7.0));
            }
            Scenario::Settled | Scenario::Pile => {}
        }
        run
    }

    /// Applies the input of the next tick (the pointer movement).
    pub fn input(&mut self) {
        if let Some((_, start)) = self.dragged {
            self.pointer = move_toward(self.pointer, pointer_goal(start, self.ticks), DRAG_SPEED);
            self.world.grab_mut().target = self.pointer;
        }
        self.ticks += 1;
    }
}

/// Alternates "up 400 px" and "right 60 px" every 15 ticks.
pub fn pointer_goal(start: Vec2, tick: usize) -> Vec2 {
    let offset = if (tick / 15).is_multiple_of(2) {
        Vec2::new(0.0, -400.0)
    } else {
        Vec2::new(60.0, 0.0)
    };
    let goal = start + offset;
    Vec2::from_f64(clampf(goal.xd(), 20.0, 460.0), maxf(goal.yd(), 40.0))
}

/// Godot `Vector2.move_toward`.
pub fn move_toward(from: Vec2, to: Vec2, delta: f32) -> Vec2 {
    let d = to - from;
    let len = d.length();
    if len <= delta || len < 0.00001 {
        to
    } else {
        from + Vec2::new(d.x / len * delta, d.y / len * delta)
    }
}

/// FNV-1a over the bits of all positions and previous positions, in body order.
pub fn state_hash(world: &World) -> u64 {
    let mut hash = 0xcbf2_9ce4_8422_2325_u64;
    let mut eat = |value: f32| {
        for byte in value.to_le_bytes() {
            hash ^= u64::from(byte);
            hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
        }
    };
    for body in world.bodies() {
        for p in body.positions() {
            eat(p.x);
            eat(p.y);
        }
        for p in body.prev_positions() {
            eat(p.x);
            eat(p.y);
        }
    }
    hash
}
