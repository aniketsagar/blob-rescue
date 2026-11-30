//! Geometric measurements of interpenetration for tests and benchmarks, following
//! `tests/collision_metrics.gd`. They read state and use an exact even-odd test,
//! independent of the solver's own pre-filter.

use crate::body::Body;
use crate::collision::polygon::segment_intersects_segment;
use crate::math::Vec2;

/// Exact even-odd (ray crossing) point-in-polygon test.
pub fn contains(polygon: &[Vec2], p: Vec2) -> bool {
    let mut inside = false;
    let Some(mut b) = polygon.last().copied() else {
        return false;
    };
    for &a in polygon {
        if (a.yd() > p.yd()) != (b.yd() > p.yd())
            && p.xd() < (b.xd() - a.xd()) * (p.yd() - a.yd()) / (b.yd() - a.yd()) + a.xd()
        {
            inside = !inside;
        }
        b = a;
    }
    inside
}

/// Distance from `p` to the segment `a`-`b`.
pub fn distance_to_segment(p: Vec2, a: Vec2, b: Vec2) -> f64 {
    let edge = b - a;
    let len2 = f64::from(edge.length_squared());
    let t = if len2 > 1e-12 {
        (f64::from((p - a).dot(edge)) / len2).clamp(0.0, 1.0)
    } else {
        0.0
    };
    f64::from(p.distance_to(a + edge.scaled(t)))
}

#[derive(Clone, Copy, Debug, Default)]
pub struct InsideStats {
    /// Particles inside another body's outline, over all ordered pairs.
    pub count: usize,
    /// Largest distance of such a particle to that outline.
    pub max_depth: f64,
}

pub fn inside_stats(bodies: &[Body]) -> InsideStats {
    let mut stats = InsideStats::default();
    for (i, a) in bodies.iter().enumerate() {
        for (j, b) in bodies.iter().enumerate() {
            if i == j || !a.aabb().intersects(b.aabb()) {
                continue;
            }
            let outline = b.positions();
            for &p in a.positions() {
                if !contains(outline, p) {
                    continue;
                }
                stats.count += 1;
                let depth = (0..outline.len())
                    .map(|k| distance_to_segment(p, outline[k], outline[(k + 1) % outline.len()]))
                    .fold(f64::INFINITY, f64::min);
                stats.max_depth = stats.max_depth.max(depth);
            }
        }
    }
    stats
}

/// Outline edge pairs of different bodies that cross.
pub fn crossings(bodies: &[Body]) -> usize {
    let mut total = 0;
    for (i, a) in bodies.iter().enumerate() {
        for b in &bodies[i + 1..] {
            if !a.aabb().intersects(b.aabb()) {
                continue;
            }
            let pa = a.positions();
            let pb = b.positions();
            for k in 0..pa.len() {
                for l in 0..pb.len() {
                    if segment_intersects_segment(
                        pa[k],
                        pa[(k + 1) % pa.len()],
                        pb[l],
                        pb[(l + 1) % pb.len()],
                    )
                    .is_some()
                    {
                        total += 1;
                    }
                }
            }
        }
    }
    total
}

/// Largest particle displacement over the last substep.
pub fn max_particle_speed(bodies: &[Body]) -> f64 {
    bodies
        .iter()
        .flat_map(|b| b.positions().iter().zip(b.prev_positions()))
        .map(|(p, q)| f64::from(p.distance_to(*q)))
        .fold(0.0, f64::max)
}

/// Largest body-average particle speed (pixels per substep).
pub fn max_mean_speed(bodies: &[Body]) -> f64 {
    bodies.iter().map(Body::mean_step_speed).fold(0.0, f64::max)
}

pub fn all_finite(bodies: &[Body]) -> bool {
    bodies.iter().all(Body::is_state_finite)
}
