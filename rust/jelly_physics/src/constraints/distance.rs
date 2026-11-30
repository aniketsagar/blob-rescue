//! Distance constraints around the ring (`distance_constraint.gd`).
//!
//! PBD projection for `C = |pb - pa| - rest`:
//! `dp_a = +k wa/(wa+wb) C n`, `dp_b = -k wb/(wa+wb) C n`, `n = (pb-pa)/|pb-pa|`.
//! Constraints are solved sequentially (Gauss-Seidel) in particle order.

use crate::math::Vec2;

/// Solves the constraints `(c, c + skip)` for every particle `c`, in order.
/// `rest[c]` is the rest length of constraint `c`.
pub fn solve_ring_distance(
    positions: &mut [Vec2],
    inv_masses: &[f32],
    rest: &[f32],
    skip: usize,
    k: f64,
) {
    if k <= 0.0 {
        return;
    }
    let n = positions.len();
    let inv = &inv_masses[..n];
    let rest = &rest[..n];
    for a in 0..n {
        let mut b = a + skip;
        if b >= n {
            b %= n;
        }
        let wa = f64::from(inv[a]);
        let wb = f64::from(inv[b]);
        let w = wa + wb;
        if w <= 0.0 {
            continue;
        }
        let pa = positions[a];
        let pb = positions[b];
        let delta = pb - pa;
        let length = f64::from(delta.length());
        if length < 1e-6 {
            continue;
        }
        let correction = delta.scaled(k * (length - f64::from(rest[a])) / (length * w));
        positions[a] = pa + correction.scaled(wa);
        positions[b] = pb - correction.scaled(wb);
    }
}
