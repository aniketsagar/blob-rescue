//! Verlet integration and boundary behaviour.

mod common;

use common::*;
use jelly_physics::boundary::{project_bounds, resolve_bounds_with_response, REST_SPEED};
use jelly_physics::integrator::integrate;
use jelly_physics::{ContactBuffer, Vec2, WorldConfig};

#[test]
fn gravity_accelerates_a_resting_body_by_g_dt_squared() {
    let mut body = body_at(240.0, 200.0);
    let dt = 1.0 / 240.0;
    let before = body.positions().to_vec();
    let radius = body.particle_radius();
    integrate(&mut body, v(0.0, 1400.0), dt, radius);
    let expected = (1400.0 * dt * dt) as f32;
    for (p, q) in body.positions().iter().zip(&before) {
        assert!((p.y - q.y - expected).abs() < 1e-4);
        assert_eq!(p.x, q.x);
    }
}

#[test]
fn damping_calms_wobble_but_keeps_the_mean_velocity() {
    let mut body = body_at(240.0, 200.0);
    body.params.damping = 8.0;
    body.set_step_velocity(v(2.0, 0.0));
    body.prev_positions_mut()[0].x -= 1.0; // one particle moves 1 px/step faster
    let mean_before = body.mean_step_velocity();
    let radius = body.particle_radius();
    integrate(&mut body, Vec2::ZERO, 1.0 / 240.0, radius);
    let mean_after = body.mean_step_velocity();
    // Only air drag (0.05 per second) slows the mean.
    assert!((mean_after.x - mean_before.x * (1.0 - 0.05 / 240.0)).abs() < 1e-4);
    let deviation = (body.positions()[0] - body.prev_positions()[0]).x - mean_after.x;
    assert!(deviation < 0.95 && deviation > 0.0, "deviation {deviation}");
}

#[test]
fn movement_per_step_is_clamped() {
    let mut body = body_at(240.0, 200.0);
    body.set_step_velocity(v(500.0, 0.0));
    let limit = body.particle_radius();
    integrate(&mut body, Vec2::ZERO, 1.0 / 240.0, limit);
    for (p, q) in body.positions().iter().zip(body.prev_positions()) {
        assert!(f64::from(p.distance_to(*q)) <= limit + 1e-3);
    }
}

#[test]
fn a_particle_with_zero_inverse_mass_stays_put() {
    let mut body = body_at(240.0, 200.0);
    body.inv_masses_mut()[3] = 0.0;
    let pinned = body.positions()[3];
    let radius = body.particle_radius();
    for _ in 0..30 {
        integrate(&mut body, v(0.0, 1400.0), 1.0 / 240.0, radius);
    }
    assert_eq!(body.positions()[3], pinned);
    assert_eq!(body.prev_positions()[3], pinned);
}

#[test]
fn projection_moves_particles_inside_and_leaves_the_top_open() {
    let bounds = WorldConfig::default().bounds;
    let mut body = body_at(240.0, 200.0);
    let r = body.particle_radius() as f32;
    body.positions_mut()[0] = v(-100.0, 900.0);
    body.positions_mut()[1] = v(900.0, -9000.0);
    project_bounds(&mut body, bounds);
    assert!((body.positions()[0].x - (14.0 + r)).abs() < 1e-3);
    assert!((body.positions()[0].y - (778.0 - r)).abs() < 1e-3);
    assert!((body.positions()[1].x - (466.0 - r)).abs() < 1e-3);
    assert_eq!(body.positions()[1].y, -9000.0);
}

#[test]
fn floor_impact_reflects_with_restitution_and_friction() {
    let bounds = WorldConfig::default().bounds;
    let mut body = body_at(240.0, 400.0);
    body.params.elasticity = 0.5;
    body.params.friction = 0.25;
    let floor = 778.0 - body.particle_radius() as f32;
    body.positions_mut()[0] = v(240.0, floor + 2.0);
    body.prev_positions_mut()[0] = v(236.0, floor - 4.0); // velocity (4, 6)
    let mut contacts = ContactBuffer::new();
    resolve_bounds_with_response(&mut body, bounds, Some(&mut contacts));
    let velocity = body.positions()[0] - body.prev_positions()[0];
    assert!((velocity.x - 3.0).abs() < 1e-3, "{velocity:?}");
    assert!((velocity.y + 3.0).abs() < 1e-3, "{velocity:?}");
    assert_eq!(contacts.points().len(), 1);
}

#[test]
fn slow_impacts_do_not_bounce() {
    let bounds = WorldConfig::default().bounds;
    let mut body = body_at(240.0, 400.0);
    let floor = 778.0 - body.particle_radius() as f32;
    let speed = REST_SPEED as f32 * 0.5;
    body.positions_mut()[0] = v(240.0, floor + 0.01);
    body.prev_positions_mut()[0] = v(240.0, floor + 0.01 - speed);
    resolve_bounds_with_response(&mut body, bounds, None);
    let velocity = body.positions()[0] - body.prev_positions()[0];
    assert!(velocity.y.abs() < 1e-3, "{velocity:?}");
}

#[test]
fn a_narrow_arena_does_not_panic() {
    let mut config = WorldConfig::default();
    config.bounds.size = v(4.0, 4778.0); // narrower than a particle diameter
    let mut world = jelly_physics::World::new(config);
    world.add_body(body_at(16.0, 400.0));
    steps(&mut world, 30);
    assert!(world.bodies()[0].is_state_finite());
}
