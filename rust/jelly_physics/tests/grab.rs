//! Pointer dragging.

mod common;

use common::*;
use jelly_physics::{BodyId, Vec2, World};

fn lone(y: f32) -> (World, BodyId) {
    let mut world = World::default();
    let id = world.add_body(body_at(240.0, y));
    (world, id)
}

#[test]
fn begin_takes_the_nearest_particle_and_its_neighbours() {
    let (mut world, id) = lone(400.0);
    let target = world.bodies()[0].positions()[0] + v(3.0, 0.0);
    assert!(world.grab_begin(id, target));
    let (indices, offsets, weights) = world.grab().patch();
    assert_eq!(indices, [18, 19, 0, 1, 2]); // 20 particles: spread 2
    assert_eq!(offsets.len(), 5);
    assert_eq!(weights[2], 1.0);
    assert!((weights[0] - 1.0 / 3.0).abs() < 1e-6);
    assert!((weights[1] - 2.0 / 3.0).abs() < 1e-6);
}

#[test]
fn begin_on_an_unknown_body_or_non_finite_point_fails() {
    let (mut world, id) = lone(400.0);
    assert!(!world.grab_begin(BodyId(999), v(0.0, 0.0)));
    assert!(!world.grab_begin(id, v(f32::NAN, 0.0)));
    assert!(!world.grab().is_active());
}

#[test]
fn the_limiter_caps_the_grab_displacement_per_substep() {
    let (mut world, id) = lone(400.0);
    let radius = world.bodies()[0].particle_radius();
    let start = world.bodies()[0].centroid();
    world.grab_begin(id, start);
    world.grab_mut().target = start + v(0.0, -2000.0);
    let before = world.bodies()[0].positions().to_vec();
    let mut grab = world.grab().clone();
    let body = &mut world.bodies_mut()[0];
    grab.begin_substep();
    for _ in 0..6 {
        grab.solve(body, 6);
    }
    for (p, q) in body.positions().iter().zip(&before) {
        assert!(f64::from(p.distance_to(*q)) <= radius + 1e-3);
    }
    assert!(body.positions() != &before[..]);
    // Without the limit the same pull moves much further.
    let mut free = grab.clone();
    free.max_step_factor = 0.0;
    free.begin_substep();
    let before = body.positions().to_vec();
    free.solve(body, 6);
    assert!(body
        .positions()
        .iter()
        .zip(&before)
        .any(|(p, q)| f64::from(p.distance_to(*q)) > radius * 3.0));
}

#[test]
fn a_far_pointer_is_reached_in_bounded_time() {
    let (mut world, id) = lone(600.0);
    steps(&mut world, 120);
    let start = world.bodies()[0].centroid();
    world.grab_begin(id, start);
    let goal = start + v(0.0, -300.0);
    let mut reached = None;
    for tick in 0..240 {
        world.grab_mut().target = goal;
        world.step(DT);
        if reached.is_none() && world.bodies()[0].centroid().distance_to(goal) < 30.0 {
            reached = Some(tick);
        }
    }
    let reached = reached.expect("pointer reached");
    assert!(reached <= 84, "{reached} ticks");
}

#[test]
fn release_keeps_the_velocity() {
    let (mut world, id) = lone(600.0);
    steps(&mut world, 360);
    let start = world.bodies()[0].centroid();
    world.grab_begin(id, start);
    for i in 0..10 {
        world.grab_mut().target = start + Vec2::new(3.0, -14.0).scaled(f64::from(i + 1));
        world.step(DT);
    }
    world.grab_mut().release();
    assert!(!world.grab().is_active());
    let released = world.bodies()[0].centroid().y;
    let velocity = world.bodies()[0].mean_step_velocity().y / (DT / 4.0) as f32;
    let mut peak = released;
    for _ in 0..30 {
        world.step(DT);
        peak = peak.min(world.bodies()[0].centroid().y);
    }
    assert!(velocity < -300.0, "vy {velocity}");
    assert!(peak < released - 20.0, "rose {}", released - peak);
}

#[test]
fn removing_the_grabbed_body_releases_the_grab() {
    let (mut world, id) = lone(400.0);
    let other = world.add_body(body_at(80.0, 400.0));
    world.grab_begin(id, v(240.0, 400.0));
    assert!(world.remove_body(other).is_some());
    assert!(world.grab().is_active());
    assert!(world.remove_body(id).is_some());
    assert!(!world.grab().is_active());
    assert!(world.remove_body(id).is_none());
    steps(&mut world, 3);
}

#[test]
fn a_patch_can_be_supplied_from_outside() {
    let (mut world, id) = lone(400.0);
    let other = lone(400.0);
    let mut reference = other.0;
    let point = v(250.0, 350.0);
    reference.grab_begin(other.1, point);
    let (indices, offsets, weights) = reference.grab().patch();
    assert!(world
        .grab_mut()
        .set_patch(id, indices.iter().copied(), offsets, weights));
    world.grab_mut().target = point;
    assert!(!world
        .grab_mut()
        .set_patch(id, [1usize].into_iter(), offsets, weights));
    for tick in 0..30 {
        let target = point + v(0.0, -4.0 * tick as f32);
        world.grab_mut().target = target;
        reference.grab_mut().target = target;
        world.step(DT);
        reference.step(DT);
    }
    assert_eq!(state_bits(&world), state_bits(&reference));
}
