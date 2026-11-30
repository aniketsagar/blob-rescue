//! Deep-penetration recovery (`CollisionSolver.recover_embedded`).
//!
//! Circle contacts only react when two particle circles overlap, so a particle that
//! has slipped between two particles of another ring is never separated again. This
//! pass moves particles of `a` that are inside the outline of `b` back out.
//!
//! For an embedded particle `p`:
//! 1. nearest boundary point `q` over **every** edge `(e0, e1)`, parameter `t`;
//!    the same loop counts ray crossings to confirm `p` really is inside;
//! 2. outward direction `n = (q - p) / |q - p|`, or the edge normal
//!    `winding * (T.y, -T.x)` when `p` is on the boundary;
//! 3. movement `D = min(|q - p| + ra + rb, cap)`;
//! 4. mass-weighted, momentum-conserving split with inverse masses `wa`, `w0`, `w1`
//!    and `we = (1-t)^2 w0 + t^2 w1`: `L = D / (wa + we)`, `d_p = +L wa n`,
//!    `d_e0 = -L w0 (1-t) n`, `d_e1 = -L w1 t n`;
//! 5. positions and previous positions move together, so no speed is injected;
//! 6. only the approaching part of the relative normal velocity is removed (the
//!    previous position moves opposite to the velocity change).
//!
//! The full derivation is in `docs/architecture/soft-body-architecture.md`.

use crate::body::Body;
use crate::collision::buffers::ContactBuffer;
use crate::collision::polygon::is_point_in_polygon;
use crate::math::{clampf, minf, Vec2};

/// Recovers particles of `a` embedded in `b`. Call it for both ordered pairs.
/// Requires up-to-date bounds. `cap_factor` limits the movement of one particle per
/// call, in particle radii of `a`; `<= 0` disables. Returns the number recovered.
pub fn recover_embedded(
    a: &mut Body,
    b: &mut Body,
    mut contacts: Option<&mut ContactBuffer>,
    cap_factor: f64,
) -> usize {
    if cap_factor <= 0.0 || !a.aabb.intersects(b.aabb) {
        return 0;
    }
    let nb = b.particle_count();
    if nb < 3 {
        return 0;
    }
    // b's bounds are inflated by its particle radius; the polygon is inside the
    // shrunk box.
    let zone = b.aabb.grow(-b.particle_radius);
    let clearance = a.particle_radius + b.particle_radius;
    let cap = a.particle_radius * cap_factor;
    let winding = b.winding_sign;
    let mut recovered = 0;

    let na = a.particle_count();
    for i in 0..na {
        let p = a.positions[i];
        if !p.is_finite() {
            continue;
        }
        if !zone.has_point(p) || !is_point_in_polygon(p, &b.positions) {
            continue;
        }

        // 1. Closest point over all edges, with an even-odd confirmation.
        let mut best_d2 = f64::INFINITY;
        let mut best_k = 0;
        let mut best_t = 0.0;
        let mut best_q = p;
        let mut crossings_odd = false;
        for k in 0..nb {
            let k_next = if k + 1 < nb { k + 1 } else { 0 };
            let e0 = b.positions[k];
            let e1 = b.positions[k_next];
            if (e0.yd() > p.yd()) != (e1.yd() > p.yd())
                && p.xd() < (e1.xd() - e0.xd()) * (p.yd() - e0.yd()) / (e1.yd() - e0.yd()) + e0.xd()
            {
                crossings_odd = !crossings_odd;
            }
            let edge = e1 - e0;
            let len2 = f64::from(edge.length_squared());
            let mut s = 0.0;
            if len2 > 1e-12 {
                // A degenerate edge collapses to its vertex.
                s = clampf(f64::from((p - e0).dot(edge)) / len2, 0.0, 1.0);
            }
            let q = e0 + edge.scaled(s);
            let d2 = f64::from(p.distance_squared_to(q));
            if d2 < best_d2 {
                best_d2 = d2;
                best_k = k;
                best_t = s;
                best_q = q;
            }
        }
        if !crossings_odd || !best_d2.is_finite() {
            continue; // false positive of the engine's test
        }

        let k0 = best_k;
        let k1 = if best_k + 1 < nb { best_k + 1 } else { 0 };
        let t = best_t;
        let dist = best_d2.sqrt();

        // 2. Outward direction.
        let n = if dist > 1e-6 {
            (best_q - p).divided(dist)
        } else {
            let tangent = b.positions[k1] - b.positions[k0];
            if f64::from(tangent.length_squared()) < 1e-12 {
                continue; // no direction: leave it to a later substep
            }
            let tangent = tangent.normalized();
            Vec2::new(tangent.y, -tangent.x).scaled(winding)
        };

        // 3-4. Positional correction.
        let wa = f64::from(a.inv_masses[i]);
        let w0 = f64::from(b.inv_masses[k0]);
        let w1 = f64::from(b.inv_masses[k1]);
        let we = (1.0 - t) * (1.0 - t) * w0 + t * t * w1;
        let w_sum = wa + we;
        if w_sum <= 1e-9 {
            continue;
        }
        let delta = minf(dist + clearance, cap);
        let lambda = delta / w_sum;
        let move_a = n.scaled(lambda * wa);
        let move_0 = n.scaled(-lambda * w0 * (1.0 - t));
        let move_1 = n.scaled(-lambda * w1 * t);
        // 5. Pure translation.
        a.positions[i] += move_a;
        a.prev_positions[i] += move_a;
        b.positions[k0] += move_0;
        b.prev_positions[k0] += move_0;
        b.positions[k1] += move_1;
        b.prev_positions[k1] += move_1;

        // 6. Remove only the approaching normal component of the relative velocity.
        let v_p = a.positions[i] - a.prev_positions[i];
        let v_e = (b.positions[k0] - b.prev_positions[k0]).scaled(1.0 - t)
            + (b.positions[k1] - b.prev_positions[k1]).scaled(t);
        let vrel = f64::from((v_p - v_e).dot(n));
        if vrel < 0.0 {
            let dv = -vrel / w_sum;
            a.prev_positions[i] -= n.scaled(dv * wa);
            b.prev_positions[k0] += n.scaled(dv * w0 * (1.0 - t));
            b.prev_positions[k1] += n.scaled(dv * w1 * t);
        }

        recovered += 1;
        if let Some(buffer) = contacts.as_deref_mut() {
            buffer.add(a.positions[i]);
        }
    }
    recovered
}
