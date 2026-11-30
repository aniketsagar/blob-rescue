//! Weak rotation-only shape matching (`shape_match_constraint.gd`).
//!
//! Each particle is pulled a fraction `k` toward its rest offset, rotated by the
//! best-fit rotation and placed at the current centroid:
//! `goal_i = c + R(theta) q_i`, `dp_i = k (goal_i - p_i)`. It adds no net force or
//! torque.

use crate::body::{centroid_of, rotation_of, Body};
use crate::math::Vec2;

pub fn solve_shape(body: &mut Body, k: f64) {
    if k <= 0.0 {
        return;
    }
    let center = centroid_of(&body.positions);
    let angle = rotation_of(&body.positions, &body.rest_offsets, center);
    let cs = angle.cos();
    let sn = angle.sin();
    let particles = body
        .positions
        .iter_mut()
        .zip(body.inv_masses.iter())
        .zip(body.rest_offsets.iter());
    for ((pos, &inv), &q) in particles {
        if inv <= 0.0 {
            continue;
        }
        let goal = center + Vec2::from_f64(q.xd() * cs - q.yd() * sn, q.xd() * sn + q.yd() * cs);
        *pos += (goal - *pos).scaled(k);
    }
}
