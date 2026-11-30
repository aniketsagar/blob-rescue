//! Particle-vs-particle circle contacts between two bodies.

use crate::body::Body;
use crate::collision::buffers::{ContactBuffer, ShellBuffer, ShellCandidate};

/// Edge-skin candidate collection for one pair.
pub struct ShellGate<'a> {
    pub buffer: &'a mut ShellBuffer,
    /// Indices of `a` and `b` in the slice later passed to
    /// `resolve_shell_contacts`.
    pub a: usize,
    pub b: usize,
    /// Squared distance below which a contact becomes a candidate.
    pub gate_sq: f64,
}

/// Pushes overlapping particles of two different bodies apart, mass weighted.
/// Requires up-to-date bounds on both. Returns the number of contacts.
pub fn solve_body_pair(
    a: &mut Body,
    b: &mut Body,
    mut contacts: Option<&mut ContactBuffer>,
    mut shell: Option<ShellGate<'_>>,
) -> usize {
    if !a.aabb.intersects(b.aabb) {
        return 0;
    }
    let min_dist = a.particle_radius + b.particle_radius;
    let min_dist_sq = min_dist * min_dist;
    let b_zone = b.aabb.grow(a.particle_radius);
    let mut hits = 0;
    let pos_b = &mut b.positions[..];
    let inv_b = &b.inv_masses[..pos_b.len()];

    for (i, (slot, &inv_a)) in a.positions.iter_mut().zip(a.inv_masses.iter()).enumerate() {
        let mut pa = *slot;
        if !b_zone.has_point(pa) {
            continue;
        }
        let wa = f64::from(inv_a);
        let mut flagged = false;
        for (j, (other, &inv_other)) in pos_b.iter_mut().zip(inv_b).enumerate() {
            let pb = *other;
            let delta = pb - pa;
            let dist_sq = f64::from(delta.length_squared());
            if dist_sq >= min_dist_sq || dist_sq < 1e-9 {
                continue;
            }
            let wb = f64::from(inv_other);
            let w = wa + wb;
            if w <= 0.0 {
                continue;
            }
            if let Some(gate) = shell.as_mut() {
                if dist_sq < gate.gate_sq {
                    if !flagged {
                        // One candidate per particle of `a`.
                        gate.buffer.add(ShellCandidate {
                            own: gate.a,
                            index: i,
                            other: gate.b,
                            near: j,
                        });
                        flagged = true;
                    }
                    gate.buffer.add(ShellCandidate {
                        own: gate.b,
                        index: j,
                        other: gate.a,
                        near: i,
                    });
                }
            }
            let dist = dist_sq.sqrt();
            let correction = delta.scaled((dist - min_dist) / (dist * w));
            pa += correction.scaled(wa);
            *other = pb - correction.scaled(wb);
            hits += 1;
            if let Some(buffer) = contacts.as_deref_mut() {
                buffer.add(pa + delta.scaled(0.5));
            }
        }
        *slot = pa;
    }
    hits
}
