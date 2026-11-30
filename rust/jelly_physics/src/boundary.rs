//! Floor and wall collisions (`collision_solver.gd`, boundary part). The bounds are
//! half-spaces: floor, left wall and right wall; the top is open.

use crate::body::Body;
use crate::collision::ContactBuffer;
use crate::math::{clampf, minf, Rect2, Vec2};

/// Below this normal speed (pixels per step) a bounce is inelastic.
pub const REST_SPEED: f64 = 0.15;

/// Runs once per substep after integration: projects particles inside and rewrites
/// the previous position so the Verlet velocity bounces and loses to friction.
pub fn resolve_bounds_with_response(
    body: &mut Body,
    bounds: Rect2,
    mut contacts: Option<&mut ContactBuffer>,
) {
    let r = body.particle_radius;
    let min_x = bounds.position.xd() + r;
    let max_x = bounds.end().xd() - r;
    let max_y = bounds.end().yd() - r;
    let elasticity = body.params.elasticity;
    let tangent_keep = 1.0 - body.params.friction;

    for (pos, prev) in body
        .positions
        .iter_mut()
        .zip(body.prev_positions.iter_mut())
    {
        let mut p = *pos;
        if p.xd() >= min_x && p.xd() <= max_x && p.yd() <= max_y {
            continue;
        }
        let mut v = p - *prev;
        if p.yd() > max_y {
            p.y = max_y as f32;
            v = reflect(v, Vec2::UP, elasticity, tangent_keep);
        }
        if p.xd() < min_x {
            p.x = min_x as f32;
            v = reflect(v, Vec2::RIGHT, elasticity, tangent_keep);
        } else if p.xd() > max_x {
            p.x = max_x as f32;
            v = reflect(v, Vec2::LEFT, elasticity, tangent_keep);
        }
        *pos = p;
        *prev = p - v;
        if let Some(buffer) = contacts.as_deref_mut() {
            buffer.add(p);
        }
    }
}

/// `n` points from the wall into the play area.
fn reflect(v: Vec2, n: Vec2, elasticity: f64, tangent_keep: f64) -> Vec2 {
    let vn = f64::from(v.dot(n));
    if vn >= 0.0 {
        return v;
    }
    let vt = v - n.scaled(vn);
    let e = if -vn > REST_SPEED { elasticity } else { 0.0 };
    vt.scaled(tangent_keep) - n.scaled(vn * e)
}

/// Position-only projection used inside the solver iterations.
pub fn project_bounds(body: &mut Body, bounds: Rect2) {
    let r = body.particle_radius;
    let min_x = bounds.position.xd() + r;
    let max_x = bounds.end().xd() - r;
    let max_y = bounds.end().yd() - r;
    for pos in &mut body.positions {
        let p = *pos;
        if p.xd() >= min_x && p.xd() <= max_x && p.yd() <= max_y {
            continue;
        }
        *pos = Vec2::from_f64(clampf(p.xd(), min_x, max_x), minf(p.yd(), max_y));
    }
}
