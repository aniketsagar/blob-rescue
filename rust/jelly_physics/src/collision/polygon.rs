//! Godot 4.7.2 `Geometry2D::is_point_in_polygon` and `segment_intersects_segment`
//! (`core/math/geometry_2d.h`), used as the pre-filter of penetration recovery.
//! Everything is 32-bit, as in the engine.
//!
//! The engine counts intersections of the outline with a segment from the point to a
//! far outside point, and treats a point on an edge as inside. A ray through a
//! vertex can be counted twice, so recovery confirms every positive with its own
//! crossing count.

use crate::math::Vec2;

const CMP_EPSILON: f64 = 0.00001;

pub fn is_point_in_polygon(point: Vec2, polygon: &[Vec2]) -> bool {
    let c = polygon.len();
    if c < 3 {
        return false;
    }
    let mut further_away = Vec2::new(-1e20, -1e20);
    let mut further_away_opposite = Vec2::new(1e20, 1e20);
    for &p in polygon {
        further_away = further_away.max(p);
        further_away_opposite = further_away_opposite.min(p);
    }
    // A point outside that avoids lining up with the outline's vertices.
    let span = further_away - further_away_opposite;
    further_away += Vec2::new(
        span.x * (1.221313_f64 as f32),
        span.y * (1.512312_f64 as f32),
    );

    let mut intersections = 0u32;
    for i in 0..c {
        let v1 = polygon[i];
        let v2 = polygon[if i + 1 < c { i + 1 } else { 0 }];
        if let Some(hit) = segment_intersects_segment(v1, v2, point, further_away) {
            intersections += 1;
            if is_equal_approx(hit.x, point.x) && is_equal_approx(hit.y, point.y) {
                return true; // on an edge
            }
        }
    }
    intersections & 1 == 1
}

/// Intersection point of segments `a` and `b`, or `None`.
pub fn segment_intersects_segment(
    from_a: Vec2,
    to_a: Vec2,
    from_b: Vec2,
    to_b: Vec2,
) -> Option<Vec2> {
    let b = to_a - from_a;
    let mut c = from_b - from_a;
    let mut d = to_b - from_a;

    let ab_len = b.dot(b);
    if ab_len <= 0.0 {
        return None;
    }
    let bn = Vec2::new(b.x / ab_len, b.y / ab_len);
    c = Vec2::new(c.x * bn.x + c.y * bn.y, c.y * bn.x - c.x * bn.y);
    d = Vec2::new(d.x * bn.x + d.y * bn.y, d.y * bn.x - d.x * bn.y);

    let eps = CMP_EPSILON as f32;
    // Fail if C x B and D x B have the same sign (segments don't intersect).
    if (c.y < -eps && d.y < -eps) || (c.y > eps && d.y > eps) {
        return None;
    }
    // Fail if the segments are parallel or collinear.
    if is_equal_approx(c.y, d.y) {
        return None;
    }
    let ab_pos = d.x + (c.x - d.x) * d.y / (d.y - c.y);
    // Written as in the engine: a NaN position must not be rejected here.
    #[allow(clippy::manual_range_contains)]
    if ab_pos < 0.0 || ab_pos > 1.0 {
        return None;
    }
    Some(from_a + Vec2::new(b.x * ab_pos, b.y * ab_pos))
}

fn is_equal_approx(left: f32, right: f32) -> bool {
    if left == right {
        return true;
    }
    let eps = CMP_EPSILON as f32;
    let mut tolerance = eps * left.abs();
    if tolerance < eps {
        tolerance = eps;
    }
    (left - right).abs() < tolerance
}
