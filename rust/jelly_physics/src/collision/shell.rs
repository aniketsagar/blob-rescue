//! Edge-skin contact (`CollisionSolver.resolve_shell_contacts`).
//!
//! A particle that is outside another outline but closer to one of its edges than
//! `target_factor * (ra + rb)` is pushed away from the nearest edge point `q` along
//! `n = (p - q) / |p - q|`, with the same mass-weighted split and per-call cap as
//! recovery, position only. This separates an edge that cuts through a corner of
//! another outline with no particle inside.

use crate::body::Body;
use crate::collision::buffers::ShellBuffer;
use crate::math::{clampf, minf};
use crate::world::two_mut;

/// Edges on each side of the triggering particle that are searched.
pub const SHELL_EDGE_WINDOW: isize = 3;

/// Resolves the candidates collected by `solve_body_pair`. The candidate indices
/// refer to `bodies`. Returns the number of particles moved.
pub fn resolve_shell_contacts(
    bodies: &mut [Body],
    shell: &ShellBuffer,
    target_factor: f64,
    cap_factor: f64,
) -> usize {
    if target_factor <= 0.0 {
        return 0;
    }
    let mut fixed = 0;
    for candidate in shell.candidates() {
        if candidate.own == candidate.other
            || candidate.own >= bodies.len()
            || candidate.other >= bodies.len()
        {
            continue;
        }
        let (a, b) = two_mut(bodies, candidate.own, candidate.other);
        let i = candidate.index;
        let nb = b.particle_count();
        if nb < 3 || i >= a.particle_count() {
            continue;
        }
        let p = a.positions[i];
        if !p.is_finite() {
            continue;
        }
        // Exact inside test over all edges; inside particles belong to recovery.
        let mut odd = false;
        let mut prev_pt = b.positions[nb - 1];
        for &cur_pt in &b.positions {
            if (cur_pt.yd() > p.yd()) != (prev_pt.yd() > p.yd())
                && p.xd()
                    < (prev_pt.xd() - cur_pt.xd()) * (p.yd() - cur_pt.yd())
                        / (prev_pt.yd() - cur_pt.yd())
                        + cur_pt.xd()
            {
                odd = !odd;
            }
            prev_pt = cur_pt;
        }
        if odd {
            continue;
        }
        // Nearest edge point within the window around the triggering particle.
        let near = candidate.near as isize;
        let mut best_d2 = f64::INFINITY;
        let mut best_k = 0;
        let mut best_t = 0.0;
        let mut best_q = p;
        for off in -SHELL_EDGE_WINDOW..SHELL_EDGE_WINDOW {
            // GDScript `%` truncates toward zero like Rust's; `near + off + nb` is
            // non-negative for rings of at least 3 particles.
            let k = ((near + off + nb as isize) % nb as isize) as usize;
            let k_next = if k + 1 < nb { k + 1 } else { 0 };
            let e0 = b.positions[k];
            let edge = b.positions[k_next] - e0;
            let len2 = f64::from(edge.length_squared());
            let mut s = 0.0;
            if len2 > 1e-12 {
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
        if !best_d2.is_finite() {
            continue;
        }
        let dist = best_d2.sqrt();
        let target = (a.particle_radius + b.particle_radius) * target_factor;
        if dist >= target || dist < 1e-6 {
            continue;
        }
        let n = (p - best_q).divided(dist);
        let k0 = best_k;
        let k1 = if best_k + 1 < nb { best_k + 1 } else { 0 };
        let t = best_t;
        let wa = f64::from(a.inv_masses[i]);
        let w0 = f64::from(b.inv_masses[k0]);
        let w1 = f64::from(b.inv_masses[k1]);
        let we = (1.0 - t) * (1.0 - t) * w0 + t * t * w1;
        let w_sum = wa + we;
        if w_sum <= 1e-9 {
            continue;
        }
        // Gradual, like recovery.
        let lambda = minf(target - dist, a.particle_radius * cap_factor) / w_sum;
        a.positions[i] += n.scaled(lambda * wa);
        b.positions[k0] -= n.scaled(lambda * w0 * (1.0 - t));
        b.positions[k1] -= n.scaled(lambda * w1 * t);
        fixed += 1;
    }
    fixed
}
