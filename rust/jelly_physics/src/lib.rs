//! JellyPop soft-body physics: closed particle rings held together by constraints,
//! integrated with position Verlet.
//!
//! This crate is a port of `scripts/physics/*.gd`. The GDScript solver remains the
//! reference: algorithms, loop order and parameter meanings are the same, and the
//! numeric types follow Godot's (see [`math`]) so that, on a given platform, both
//! solvers produce the same bits. `tests/parity/` checks that.
//!
//! The entry point is [`World`].

#![forbid(unsafe_code)]

pub mod body;
pub mod boundary;
pub mod collision;
pub mod constraints;
pub mod grab;
pub mod integrator;
pub mod math;
pub mod metrics;
pub mod params;
pub mod probe;
pub mod world;

pub use body::{Body, BodyError, Structure};
pub use collision::{ContactBuffer, ShellBuffer};
pub use grab::Grab;
pub use math::{Rect2, Vec2};
pub use params::Params;
pub use probe::{NoProbe, Phase, Probe, TimingProbe};
pub use world::{BodyId, StepStats, World, WorldConfig};
