//! Edge, bending, area and shape constraints.

mod common;

use common::*;
use jelly_physics::constraints::{
    iteration_stiffness, solve_area, solve_edges, solve_ring_distance, solve_shape,
};
use jelly_physics::{Body, Params, Vec2};

fn mass_weighted_displacement(before: &[Vec2], body: &Body) -> (f32, f32) {
    let mut sum = (0.0, 0.0);
    for ((p, q), w) in body.positions().iter().zip(before).zip(body.inv_masses()) {
        sum.0 += (p.x - q.x) / w;
        sum.1 += (p.y - q.y) / w;
    }
    sum
}

#[test]
fn iteration_stiffness_composes_to_the_requested_value() {
    for k in [0.05, 0.35, 0.5, 0.9] {
        for n in [1, 2, 6, 20] {
            let per = iteration_stiffness(k, n);
            let total = 1.0 - (1.0 - per).powi(n as i32);
            assert!((total - k).abs() < 1e-12, "k {k} n {n}: {total}");
        }
    }
    assert_eq!(iteration_stiffness(1.5, 6), 1.0);
    assert_eq!(iteration_stiffness(-1.0, 6), 0.0);
    assert_eq!(iteration_stiffness(0.5, 0), iteration_stiffness(0.5, 1));
}

#[test]
fn a_distance_constraint_restores_its_rest_length_mass_weighted() {
    // Two constraints (0,1) and (1,0) over two particles, with rest 10.
    let mut positions = [v(0.0, 0.0), v(20.0, 0.0)];
    let inv = [3.0, 1.0];
    solve_ring_distance(&mut positions, &inv, &[10.0, 10.0], 1, 1.0);
    assert!((positions[0].distance_to(positions[1]) - 10.0).abs() < 1e-4);
    // The lighter particle (larger inverse mass) moves three times as far.
    assert!((positions[0].x - 7.5).abs() < 1e-4);
    assert!((positions[1].x - 17.5).abs() < 1e-4);
}

#[test]
fn zero_stiffness_and_coincident_particles_change_nothing() {
    let mut positions = [v(0.0, 0.0), v(20.0, 0.0)];
    solve_ring_distance(&mut positions, &[1.0, 1.0], &[10.0, 10.0], 1, 0.0);
    assert_eq!(positions, [v(0.0, 0.0), v(20.0, 0.0)]);
    let mut same = [v(5.0, 5.0), v(5.0, 5.0)];
    solve_ring_distance(&mut same, &[1.0, 1.0], &[10.0, 10.0], 1, 1.0);
    assert_eq!(same, [v(5.0, 5.0), v(5.0, 5.0)]);
}

#[test]
fn edges_pull_a_stretched_ring_back() {
    let mut body = body_at(240.0, 200.0);
    let rest = body.structure().edge_rest.to_vec();
    for p in body.positions_mut() {
        p.x = 240.0 + (p.x - 240.0) * 1.5;
    }
    let error = |b: &Body| -> f32 {
        let n = b.particle_count();
        (0..n)
            .map(|i| (b.positions()[i].distance_to(b.positions()[(i + 1) % n]) - rest[i]).abs())
            .sum()
    };
    let before = error(&body);
    for _ in 0..50 {
        solve_edges(&mut body, 1.0);
    }
    assert!(error(&body) < before * 0.05, "{before} -> {}", error(&body));
}

#[test]
fn area_constraint_restores_area_and_conserves_momentum() {
    for scale in [0.7_f32, 1.3] {
        let mut body = body_at(240.0, 200.0);
        for p in body.positions_mut() {
            p.y = 200.0 + (p.y - 200.0) * scale;
        }
        let before = body.positions().to_vec();
        for _ in 0..20 {
            solve_area(&mut body, 1.0, 1.0);
        }
        let ratio = body.compute_signed_area() / body.rest_area();
        assert!((ratio - 1.0).abs() < 1e-3, "scale {scale}: {ratio}");
        let (x, y) = mass_weighted_displacement(&before, &body);
        assert!(x.abs() < 0.01 && y.abs() < 0.01, "{x} {y}");
    }
}

#[test]
fn pressure_sets_the_target_area() {
    let mut body = body_at(240.0, 200.0);
    for _ in 0..40 {
        solve_area(&mut body, 1.0, 1.2);
    }
    let ratio = body.compute_signed_area() / body.rest_area();
    assert!((ratio - 1.2).abs() < 1e-3, "{ratio}");
}

#[test]
fn shape_matching_restores_shape_without_net_force_or_torque() {
    let mut body = body_at(240.0, 200.0);
    body.positions_mut()[0].x += 25.0;
    body.positions_mut()[7].y -= 10.0;
    let before = body.positions().to_vec();
    let center = body.compute_centroid();
    solve_shape(&mut body, 0.5);
    let (x, y) = mass_weighted_displacement(&before, &body);
    assert!(x.abs() < 0.01 && y.abs() < 0.01, "net force {x} {y}");
    let torque: f32 = body
        .positions()
        .iter()
        .zip(&before)
        .map(|(p, q)| {
            let r = *q - center;
            let d = *p - *q;
            r.x * d.y - r.y * d.x
        })
        .sum();
    assert!(torque.abs() < 0.5, "net torque {torque}");
}

#[test]
fn rotation_estimate_follows_a_rotated_body() {
    let mut body = Body::new(Params::default(), v(0.0, 0.0));
    body.build(v(0.0, 0.0), 0.7);
    assert!((body.rotation() - 0.7).abs() < 1e-4, "{}", body.rotation());
}

#[test]
fn a_single_body_stays_stable_at_extreme_settings() {
    let cases: [fn(&mut jelly_physics::World); 8] = [
        |w| w.bodies_mut()[0].params.stiffness = 0.5,
        |w| w.bodies_mut()[0].params.edge_stiffness = 1.0,
        |w| w.config.iterations = 1,
        |w| w.config.iterations = 20,
        |w| w.config.substeps = 1,
        |w| w.config.gravity = 4000.0,
        |w| w.bodies_mut()[0].params.damping = 0.0,
        |w| {
            let p = &mut w.bodies_mut()[0].params;
            p.area_stiffness = 0.0;
            p.stiffness = 0.0;
            p.bending_stiffness = 0.0;
        },
    ];
    for (index, apply) in cases.iter().enumerate() {
        let mut world = pile(3);
        apply(&mut world);
        steps(&mut world, 400);
        assert!(
            world.bodies().iter().all(|b| b.is_state_finite()),
            "case {index}"
        );
        assert!(world.rebuilt().is_empty(), "case {index}");
        for body in world.bodies() {
            assert!(body.aabb().size.x < 600.0, "case {index}");
        }
        assert_in_bounds(&world);
    }
}

#[test]
fn a_dropped_body_keeps_its_area_and_settles() {
    let mut world = jelly_physics::World::default();
    world.add_body(body_at(240.0, 240.0));
    let mut min_ratio = f64::MAX;
    for _ in 0..720 {
        world.step(DT);
        let b = &world.bodies()[0];
        min_ratio = min_ratio.min(b.compute_signed_area() / b.rest_area());
    }
    let body = &world.bodies()[0];
    assert!(min_ratio > 0.7, "minimum area ratio {min_ratio}");
    assert!(body.mean_step_speed() < 0.05, "{}", body.mean_step_speed());
    let aspect = body.aabb().size.y / body.aabb().size.x;
    assert!(aspect > 0.75 && aspect < 1.05, "aspect {aspect}");
}
