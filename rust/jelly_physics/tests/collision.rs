//! Particle contacts, edge skin, penetration recovery and the polygon test.
//! The recovery cases follow group 9 of `tests/run_collision_tests.gd`.

mod common;

use common::*;
use jelly_physics::collision::polygon::is_point_in_polygon;
use jelly_physics::collision::{
    recover_embedded, resolve_shell_contacts, solve_body_pair, ShellCandidate, ShellGate,
    SHELL_CAPACITY,
};
use jelly_physics::metrics::{all_finite, contains, distance_to_segment};
use jelly_physics::{Body, ContactBuffer, Params, ShellBuffer, Vec2};

const CAP: f64 = 1.0;

fn refresh(a: &mut Body, b: &mut Body) {
    a.update_bounds();
    b.update_bounds();
}

fn recover_n(a: &mut Body, b: &mut Body, calls: usize) -> usize {
    (0..calls)
        .map(|_| {
            refresh(a, b);
            recover_embedded(a, b, None, CAP)
        })
        .sum()
}

/// Body B at the centre; body A far away with particle 0 moved to `point`.
fn embedded_pair(point: Vec2) -> (Body, Body) {
    let b = body_at(240.0, 400.0);
    let mut a = body_at(540.0, 400.0);
    a.positions_mut()[0] = point;
    a.prev_positions_mut()[0] = point;
    let mut b = b;
    refresh(&mut a, &mut b);
    (a, b)
}

fn outward(b: &Body, point: Vec2) -> Vec2 {
    (point - b.compute_centroid()).normalized()
}

fn edge_mid(b: &Body, i: usize) -> Vec2 {
    (b.positions()[i] + b.positions()[i + 1]).scaled(0.5)
}

fn momentum(before: &[Vec2], body: &Body) -> Vec2 {
    let mut sum = Vec2::ZERO;
    for ((p, q), w) in body.positions().iter().zip(before).zip(body.inv_masses()) {
        sum += (*p - *q).divided(f64::from(*w));
    }
    sum
}

#[test]
fn pair_contacts_separate_particles_and_conserve_momentum() {
    let mut a = body_at(200.0, 400.0);
    let mut b = body_at(300.0, 400.0);
    refresh(&mut a, &mut b);
    let before_a = a.positions().to_vec();
    let before_b = b.positions().to_vec();
    let mut contacts = ContactBuffer::new();
    let hits = solve_body_pair(&mut a, &mut b, Some(&mut contacts), None);
    assert!(hits > 0);
    assert_eq!(contacts.points().len(), hits);
    let total = momentum(&before_a, &a) + momentum(&before_b, &b);
    assert!(total.length() < 0.01, "{total:?}");
    assert!(a.compute_centroid().x < 200.0 && b.compute_centroid().x > 300.0);
}

#[test]
fn distant_bodies_do_not_touch() {
    let mut a = body_at(80.0, 400.0);
    let mut b = body_at(400.0, 400.0);
    refresh(&mut a, &mut b);
    let before = a.positions().to_vec();
    assert_eq!(solve_body_pair(&mut a, &mut b, None, None), 0);
    assert_eq!(recover_embedded(&mut a, &mut b, None, CAP), 0);
    assert_eq!(a.positions(), &before[..]);
}

#[test]
fn deep_contacts_become_edge_skin_candidates() {
    let mut a = body_at(200.0, 400.0);
    let mut b = body_at(296.0, 400.0);
    refresh(&mut a, &mut b);
    let mut shell = ShellBuffer::new();
    let gate = (a.particle_radius() + b.particle_radius()) * 0.75;
    solve_body_pair(
        &mut a,
        &mut b,
        None,
        Some(ShellGate {
            buffer: &mut shell,
            a: 0,
            b: 1,
            gate_sq: gate * gate,
        }),
    );
    assert!(!shell.candidates().is_empty());
    assert!(shell.candidates().iter().all(|c| c.own != c.other));
}

#[test]
fn the_candidate_buffer_is_capped() {
    let mut shell = ShellBuffer::new();
    for i in 0..SHELL_CAPACITY + 20 {
        shell.add(ShellCandidate {
            own: 0,
            index: i,
            other: 1,
            near: 0,
        });
    }
    assert_eq!(shell.candidates().len(), SHELL_CAPACITY);
    shell.clear();
    assert!(shell.candidates().is_empty());
}

#[test]
fn edge_skin_pushes_an_outside_particle_away_from_an_edge() {
    let b = body_at(240.0, 400.0);
    let mid = edge_mid(&b, 4);
    let n = outward(&b, mid);
    let point = mid + n.scaled(2.0); // 2 px outside the edge
    let (mut a, b) = embedded_pair(point);
    a.update_bounds();
    let mut shell = ShellBuffer::new();
    shell.add(ShellCandidate {
        own: 0,
        index: 0,
        other: 1,
        near: 4,
    });
    let mut bodies = [a, b];
    let before_a = bodies[0].positions().to_vec();
    let before_b = bodies[1].positions().to_vec();
    let before = distance_to_segment(point, bodies[1].positions()[4], bodies[1].positions()[5]);
    assert_eq!(resolve_shell_contacts(&mut bodies, &shell, 1.0, CAP), 1);
    let after = distance_to_segment(
        bodies[0].positions()[0],
        bodies[1].positions()[4],
        bodies[1].positions()[5],
    );
    assert!(after > before + 1.0, "{before} -> {after}");
    let total = momentum(&before_a, &bodies[0]) + momentum(&before_b, &bodies[1]);
    assert!(total.length() < 0.01, "{total:?}");
    // Disabled: nothing happens.
    assert_eq!(resolve_shell_contacts(&mut bodies, &shell, 0.0, CAP), 0);
}

#[test]
fn edge_skin_ignores_particles_that_are_inside() {
    let b = body_at(240.0, 400.0);
    let mid = edge_mid(&b, 4);
    let point = mid - outward(&b, mid).scaled(3.0);
    let (a, b) = embedded_pair(point);
    let mut shell = ShellBuffer::new();
    shell.add(ShellCandidate {
        own: 0,
        index: 0,
        other: 1,
        near: 4,
    });
    let mut bodies = [a, b];
    assert_eq!(resolve_shell_contacts(&mut bodies, &shell, 1.0, CAP), 0);
}

#[test]
fn a_particle_near_a_vertex_leaves_outward() {
    let reference = body_at(240.0, 400.0);
    let vertex = reference.positions()[5];
    let out = outward(&reference, vertex);
    let start = vertex - out.scaled(2.0);
    let (mut a, mut b) = embedded_pair(start);
    assert_eq!(recover_n(&mut a, &mut b, 1), 1);
    recover_n(&mut a, &mut b, 6);
    let p = a.positions()[0];
    assert!(!contains(b.positions(), p) && p.is_finite());
    let centre = b.compute_centroid();
    assert!((p - centre).dot(out) > (start - centre).dot(out));
}

#[test]
fn a_particle_inside_an_edge_ends_outside() {
    let reference = body_at(240.0, 400.0);
    let mid = edge_mid(&reference, 10);
    let (mut a, mut b) = embedded_pair(mid - outward(&reference, mid).scaled(5.0));
    recover_n(&mut a, &mut b, 8);
    assert!(!contains(b.positions(), a.positions()[0]));
}

#[test]
fn a_deep_particle_moves_at_most_the_cap_and_still_gets_out() {
    let (mut a, mut b) = embedded_pair(v(240.0, 400.0));
    let before = a.positions()[0];
    recover_n(&mut a, &mut b, 1);
    let moved = f64::from(a.positions()[0].distance_to(before));
    assert!(moved <= a.particle_radius() * CAP + 0.001, "{moved}");
    recover_n(&mut a, &mut b, 60);
    assert!(!contains(b.positions(), a.positions()[0]));
}

#[test]
fn a_degenerate_edge_stays_finite() {
    let reference = body_at(240.0, 400.0);
    let dup = reference.positions()[0];
    let (mut a, mut b) = embedded_pair(dup - outward(&reference, dup).scaled(3.0));
    let first = b.positions()[0];
    b.positions_mut()[1] = first;
    b.prev_positions_mut()[1] = first;
    recover_n(&mut a, &mut b, 8);
    assert!(all_finite(&[a, b]));
}

#[test]
fn recovery_conserves_momentum_and_leaves_tangential_velocity() {
    let reference = body_at(240.0, 400.0);
    let mid = edge_mid(&reference, 10);
    let out = outward(&reference, mid);
    let tangent = v(-out.y, out.x);
    let (mut a, mut b) = embedded_pair(mid - out.scaled(4.0));
    let p = a.positions()[0];
    a.prev_positions_mut()[0] = p - tangent.scaled(1.5);
    let before_a = a.positions().to_vec();
    let before_b = b.positions().to_vec();
    let velocity = a.positions()[0] - a.prev_positions()[0];
    recover_embedded(&mut a, &mut b, None, CAP);
    let total = momentum(&before_a, &a) + momentum(&before_b, &b);
    assert!(total.length() < 1e-3, "{total:?}");
    let after = a.positions()[0] - a.prev_positions()[0];
    assert!(after.distance_to(velocity) < 1e-3);
}

#[test]
fn recovery_removes_approach_velocity_and_keeps_separation() {
    let reference = body_at(240.0, 400.0);
    let mid = edge_mid(&reference, 10);
    let out = outward(&reference, mid);
    let normal_speed = |a: &Body, b: &Body| -> f32 {
        let edge = ((b.positions()[10] - b.prev_positions()[10])
            + (b.positions()[11] - b.prev_positions()[11]))
            .scaled(0.5);
        ((a.positions()[0] - a.prev_positions()[0]) - edge).dot(out)
    };

    let (mut a, mut b) = embedded_pair(mid - out.scaled(4.0));
    let p = a.positions()[0];
    a.prev_positions_mut()[0] = p + out.scaled(2.0); // moving inward
    recover_embedded(&mut a, &mut b, None, CAP);
    assert!(normal_speed(&a, &b) > -0.01);

    let (mut a, mut b) = embedded_pair(mid - out.scaled(4.0));
    let p = a.positions()[0];
    a.prev_positions_mut()[0] = p - out.scaled(2.0); // already leaving
    recover_embedded(&mut a, &mut b, None, CAP);
    assert!((normal_speed(&a, &b) - 2.0).abs() < 0.1);
}

#[test]
fn a_nan_particle_does_not_corrupt_the_other_body() {
    let (mut a, mut b) = embedded_pair(v(240.0, 400.0));
    a.positions_mut()[0] = v(f32::NAN, f32::NAN);
    recover_embedded(&mut a, &mut b, None, CAP);
    assert!(b.is_state_finite());
}

#[test]
fn a_far_particle_is_not_recovered_into_a_self_crossing_outline() {
    let (mut a, mut b) = embedded_pair(v(240.0, 200.0));
    b.positions_mut().swap(2, 3);
    let before = a.positions()[0];
    assert_eq!(recover_n(&mut a, &mut b, 3), 0);
    assert!(a.positions()[0].distance_to(before) < 0.001);
}

#[test]
fn a_light_particle_moves_more_than_a_heavy_jelly() {
    let heavy = Params {
        mass: 8.0,
        ..Params::default()
    };
    let mut hb = Body::new(heavy, v(240.0, 400.0));
    let vertex = hb.positions()[7];
    let mut light = body_at(540.0, 400.0);
    let start = vertex - outward(&hb, vertex).scaled(3.0);
    light.positions_mut()[0] = start;
    light.prev_positions_mut()[0] = start;
    refresh(&mut light, &mut hb);
    let before = hb.positions().to_vec();
    recover_embedded(&mut light, &mut hb, None, CAP);
    let moved_light = light.positions()[0].distance_to(start);
    let moved_heavy = hb
        .positions()
        .iter()
        .zip(&before)
        .map(|(p, q)| p.distance_to(*q))
        .fold(0.0, f32::max);
    assert!(moved_light > moved_heavy, "{moved_light} vs {moved_heavy}");
}

#[test]
fn recovery_is_disabled_by_a_zero_cap() {
    let (mut a, mut b) = embedded_pair(v(240.0, 400.0));
    assert_eq!(recover_embedded(&mut a, &mut b, None, 0.0), 0);
}

#[test]
fn polygon_test_handles_inside_outside_edges_and_degenerate_input() {
    let square = [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0), v(0.0, 10.0)];
    assert!(is_point_in_polygon(v(5.0, 5.0), &square));
    assert!(!is_point_in_polygon(v(15.0, 5.0), &square));
    assert!(!is_point_in_polygon(v(-0.5, 5.0), &square));
    assert!(is_point_in_polygon(v(10.0, 5.0), &square), "on an edge");
    assert!(!is_point_in_polygon(v(5.0, 5.0), &square[..2]));
    assert!(!is_point_in_polygon(v(0.0, 0.0), &[]));
}

#[test]
fn polygon_test_agrees_with_the_exact_test_away_from_edges() {
    let body = body_at(240.0, 400.0);
    let outline = body.positions();
    let mut rng = Rng(7);
    let mut compared = 0;
    for _ in 0..20_000 {
        let p = v(rng.range(170.0, 310.0), rng.range(330.0, 470.0));
        let near_edge = (0..outline.len())
            .any(|k| distance_to_segment(p, outline[k], outline[(k + 1) % outline.len()]) < 0.05);
        if near_edge {
            continue;
        }
        compared += 1;
        assert_eq!(
            is_point_in_polygon(p, outline),
            contains(outline, p),
            "{p:?}"
        );
    }
    assert!(compared > 19_000);
}
