//! Position Verlet with internal damping (`verlet_integrator.gd`).
//!
//! ```text
//! v     = x - x_prev                      (velocity * dt, implicit)
//! x_new = x + v + a * dt^2
//! ```
//!
//! Damping acts on each particle's deviation from the body's mean velocity, so it
//! calms wobble without slowing falls or throws:
//! `v_i = v_mean + (v_i - v_mean) * (1 - damping * dt)`, plus a small air drag.

use crate::body::Body;
use crate::math::{clampf, Vec2};

pub const AIR_DRAG_PER_SECOND: f64 = 0.05;

/// Integrates one step. No particle moves further than `max_step`.
pub fn integrate(body: &mut Body, gravity: Vec2, dt: f64, max_step: f64) {
    let internal_keep = clampf(1.0 - body.params.damping * dt, 0.0, 1.0);
    let air_keep = clampf(1.0 - AIR_DRAG_PER_SECOND * dt, 0.0, 1.0);
    let gravity_step = gravity.scaled(dt * dt);
    let mean_velocity = body.mean_step_velocity();
    let max_step_sq = max_step * max_step;

    let particles = body
        .positions
        .iter_mut()
        .zip(body.prev_positions.iter_mut())
        .zip(body.inv_masses.iter());
    for ((pos, prev), &inv) in particles {
        let p = *pos;
        if inv <= 0.0 {
            *prev = p;
            continue;
        }
        let mut v = p - *prev;
        v = (mean_velocity + (v - mean_velocity).scaled(internal_keep)).scaled(air_keep);
        v += gravity_step;
        // Anti-tunnelling and explosion guard.
        if f64::from(v.length_squared()) > max_step_sq {
            v = v.normalized().scaled(max_step);
        }
        *prev = p;
        *pos = p + v;
    }
}
