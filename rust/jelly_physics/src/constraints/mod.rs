//! A body's internal constraints and when they run (`constraint_solver.gd`).
//!
//! Stiff constraints (edges, area) run every solver iteration. Their stiffness is
//! given per substep and converted with `k_iter = 1 - (1 - k)^(1 / iterations)`, so
//! the material feels about the same whatever the iteration count. Weak smoothing
//! constraints (bending, shape matching) run once per substep with `k` as given.

mod area;
mod distance;
mod shape;

pub use area::solve_area;
pub use distance::solve_ring_distance;
pub use shape::solve_shape;

use crate::body::Body;
use crate::math::clampf;

/// Skip distance of perimeter edges `(i, i+1)`.
pub const EDGE_SKIP: usize = 1;
/// Skip distance of bending pairs `(i, i+2)`.
pub const BEND_SKIP: usize = 2;

pub fn iteration_stiffness(k: f64, iterations: i64) -> f64 {
    let clamped = clampf(k, 0.0, 1.0);
    if clamped >= 1.0 {
        return 1.0;
    }
    1.0 - f64::powf(1.0 - clamped, 1.0 / iterations.max(1) as f64)
}

/// Perimeter edges of one body with per-iteration stiffness `k`.
pub fn solve_edges(body: &mut Body, k: f64) {
    solve_ring_distance(
        &mut body.positions,
        &body.inv_masses,
        &body.edge_rest,
        EDGE_SKIP,
        k,
    );
}

/// Bending pairs of one body with stiffness `k`.
pub fn solve_bending(body: &mut Body, k: f64) {
    solve_ring_distance(
        &mut body.positions,
        &body.inv_masses,
        &body.bend_rest,
        BEND_SKIP,
        k,
    );
}

/// Called `iterations` times per substep.
pub fn solve_iteration(body: &mut Body, iterations: i64) {
    let p = body.params;
    solve_edges(body, iteration_stiffness(p.edge_stiffness, iterations));
    solve_area(
        body,
        iteration_stiffness(p.area_stiffness, iterations),
        p.pressure,
    );
}

/// Called once per substep, before the iterations.
pub fn solve_substep(body: &mut Body) {
    let p = body.params;
    solve_bending(body, clampf(p.bending_stiffness, 0.0, 1.0));
    solve_shape(body, clampf(p.stiffness, 0.0, 1.0));
}
