//! Whole-step behaviour: piles, dragging, lifecycle, bad input and determinism.

mod common;

use common::*;
use jelly_physics::metrics::{
    all_finite, crossings, inside_stats, max_mean_speed, max_particle_speed,
};
use jelly_physics::{Body, Params, World};

fn assert_clean(world: &World, label: &str) {
    let inside = inside_stats(world.bodies());
    assert_eq!(
        inside.count, 0,
        "{label}: embedded particles, depth {}",
        inside.max_depth
    );
    assert_eq!(crossings(world.bodies()), 0, "{label}: crossing edges");
}

#[test]
fn piles_of_every_size_stay_finite_and_in_bounds() {
    for count in [1, 2, 4, 8, 16, 24, 32] {
        let mut world = pile(count);
        steps(&mut world, 600);
        assert_eq!(world.len(), count);
        assert!(all_finite(world.bodies()), "{count} jellies");
        assert!(world.rebuilt().is_empty(), "{count} jellies");
        assert_in_bounds(&world);
        assert_clean(&world, &format!("{count} jellies"));
    }
}

#[test]
fn fast_drags_out_of_a_pile_leave_nothing_embedded() {
    for speed in [20.0, 40.0, 80.0, 160.0] {
        for seed in 1..=3 {
            let mut world = collision_pile(seed);
            steps(&mut world, 480);
            let id = lowest_covered_body(&world);
            drag(&mut world, id, speed, 120, |w| {
                assert!(all_finite(w.bodies()))
            });
            steps(&mut world, 600);
            assert_clean(&world, &format!("speed {speed} seed {seed}"));
            assert_in_bounds(&world);
        }
    }
}

#[test]
fn repeated_rapid_drags_stay_stable() {
    let mut world = collision_pile(2);
    steps(&mut world, 480);
    let limit = 3.0 * world.bodies()[0].particle_radius();
    let mut peak: f64 = 0.0;
    for d in 0..20 {
        let id = world.ids()[(d * 5) % world.len()];
        drag(&mut world, id, 80.0, 60, |w| {
            peak = peak.max(max_particle_speed(w.bodies()));
            assert!(all_finite(w.bodies()));
        });
        steps(&mut world, 20);
    }
    steps(&mut world, 600);
    assert!(peak <= limit, "peak {peak} > {limit}");
    assert!(max_mean_speed(world.bodies()) < 0.05);
    assert_clean(&world, "after 20 drags");
    assert_in_bounds(&world);
}

#[test]
fn heavily_overlapping_spawns_separate_without_blowing_up() {
    let mut world = World::default();
    for i in 0..6 {
        world.add_body(body_at(240.0 + i as f32 * 3.0, 500.0 + i as f32 * 2.0));
    }
    for _ in 0..600 {
        world.step(DT);
        assert!(all_finite(world.bodies()));
    }
    assert!(world.rebuilt().is_empty());
    assert_in_bounds(&world);
}

#[test]
fn mixed_sizes_masses_and_particle_counts_stay_stable() {
    let mut world = World::default();
    let variants = [
        (54.0, 1.0, 20),
        (30.0, 0.4, 12),
        (80.0, 4.0, 32),
        (40.0, 10.0, 8),
    ];
    for (i, &(radius, mass, particle_count)) in variants.iter().cycle().take(8).enumerate() {
        let params = Params {
            radius,
            mass,
            particle_count,
            ..Params::default()
        };
        let x = 100.0 + (i % 3) as f32 * 140.0;
        world.add_body(Body::new(params, v(x, 700.0 - (i / 3) as f32 * 170.0)));
    }
    let id = world.ids()[0];
    steps(&mut world, 300);
    drag(&mut world, id, 40.0, 120, |w| {
        assert!(all_finite(w.bodies()))
    });
    steps(&mut world, 600);
    assert!(all_finite(world.bodies()));
    assert_in_bounds(&world);
}

#[test]
fn an_isolated_non_finite_body_is_rebuilt_alone() {
    for bad in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY] {
        let mut world = World::default();
        let broken = world.add_body(body_at(380.0, 600.0));
        steps(&mut world, 60);
        // High above, so the two never share a height band (see the next test).
        let first = world.add_body(body_at(80.0, 150.0));
        let centre = world.body(first).unwrap().centroid();
        world.grab_begin(broken, world.body(broken).unwrap().centroid());
        world.body_mut(broken).unwrap().positions_mut()[4].x = bad;
        world.step(DT);
        assert_eq!(world.rebuilt(), [broken], "{bad}");
        assert!(!world.grab().is_active());
        assert!(all_finite(world.bodies()), "{bad}");
        assert!(world.body(first).unwrap().centroid().distance_to(centre) < 2.0);
        steps(&mut world, 120);
        assert!(world.rebuilt().is_empty());
        assert!(all_finite(world.bodies()));
    }
}

/// Reference behaviour, kept on purpose: NaN passes every rejection comparison of
/// the bounds test and the pair pass, so one bad particle can contaminate other
/// jellies (those it touches, or any sharing a height band when only x is NaN). All
/// of them are then rebuilt.
#[test]
fn a_nan_particle_in_a_pile_spreads_and_every_affected_body_is_rebuilt() {
    let mut world = pile(4);
    steps(&mut world, 60);
    let id = world.ids()[2];
    world.body_mut(id).unwrap().positions_mut()[4].x = f32::NAN;
    world.step(DT);
    assert!(world.rebuilt().contains(&id));
    assert!(world.rebuilt().len() > 1, "{:?}", world.rebuilt());
    assert!(all_finite(world.bodies()));
    // The rebuilt jellies start on top of each other and must separate again.
    for _ in 0..600 {
        world.step(DT);
        assert!(all_finite(world.bodies()));
    }
    assert_in_bounds(&world);
}

#[test]
fn a_non_finite_previous_position_is_also_caught() {
    let mut world = pile(2);
    world.bodies_mut()[0].prev_positions_mut()[0].y = f32::NAN;
    world.step(DT);
    assert_eq!(world.rebuilt().len(), 1);
    assert!(all_finite(world.bodies()));
}

#[test]
fn degenerate_geometry_and_settings_do_not_panic() {
    // All particles of one body on a single point.
    let mut world = pile(2);
    let point = v(240.0, 500.0);
    world.bodies_mut()[0].positions_mut().fill(point);
    world.bodies_mut()[0].prev_positions_mut().fill(point);
    steps(&mut world, 120);
    assert!(all_finite(world.bodies()));

    // Zero iterations and substeps behave as one; zero mass and tiny rings work.
    let mut world = World::default();
    world.config.iterations = 0;
    world.config.substeps = -3;
    world.config.contact_passes = 0;
    world.config.recovery_passes = 0;
    let params = Params {
        particle_count: 1,
        mass: 0.0,
        ..Params::default()
    };
    world.add_body(Body::new(params, v(200.0, 400.0)));
    world.add_body(Body::new(params, v(210.0, 400.0)));
    assert_eq!(world.bodies()[0].particle_count(), 6);
    steps(&mut world, 60);
    assert!(all_finite(world.bodies()));

    // A huge time step is limited by the per-substep clamp.
    let mut world = pile(3);
    world.step(10.0);
    assert!(all_finite(world.bodies()));

    // An empty world.
    World::default().step(DT);
}

#[test]
fn from_parts_rejects_inconsistent_arrays() {
    let source = body_at(0.0, 0.0);
    let s = source.structure();
    let p = source.positions();
    let w = source.inv_masses();
    assert!(Body::from_parts(source.params, s, p, p, w).is_ok());
    assert!(Body::from_parts(source.params, s, &p[1..], p, w).is_err());
    assert!(Body::from_parts(source.params, s, p, p, &w[1..]).is_err());
    let mut short = s;
    short.edge_rest = &s.edge_rest[1..];
    assert!(Body::from_parts(source.params, short, p, p, w).is_err());
    let mut tiny = s;
    tiny.rest_offsets = &s.rest_offsets[..2];
    assert!(Body::from_parts(source.params, tiny, &p[..2], &p[..2], &w[..2]).is_err());
}

#[test]
fn body_order_can_be_changed_and_is_validated() {
    let mut world = pile(4);
    let ids = world.ids().to_vec();
    let order = [ids[2], ids[0], ids[3], ids[1]];
    let centres: Vec<_> = order
        .iter()
        .map(|&id| world.body(id).unwrap().centroid())
        .collect();
    assert!(world.set_order(&order));
    assert_eq!(world.ids(), order);
    for (body, centre) in world.bodies().iter().zip(centres) {
        assert_eq!(body.centroid(), centre);
    }
    assert!(!world.set_order(&order[..3]));
    assert!(!world.set_order(&[ids[0], ids[0], ids[1], ids[2]]));
}

#[test]
fn identical_runs_produce_identical_bits() {
    let run = || {
        let mut world = pile(12);
        steps(&mut world, 200);
        let id = world.ids()[0];
        drag(&mut world, id, 40.0, 120, |_| {});
        steps(&mut world, 100);
        state_bits(&world)
    };
    assert_eq!(run(), run());
}

#[test]
fn bodies_can_be_added_and_removed_while_running() {
    let mut world = World::default();
    let mut ids = Vec::new();
    for i in 0..200 {
        if i % 3 == 0 && ids.len() < 12 {
            ids.push(world.add_body(body_at(60.0 + (i % 7) as f32 * 55.0, 100.0)));
        }
        if i % 17 == 16 {
            let id = ids.remove(i % ids.len());
            assert!(world.remove_body(id).is_some());
        }
        world.step(DT);
        assert!(all_finite(world.bodies()));
        assert_eq!(world.len(), ids.len());
    }
}

#[test]
fn collision_statistics_are_reported() {
    let mut world = pile(8);
    steps(&mut world, 300);
    assert!(world.stats().contacts > 0);
    assert!(!world.contacts().points().is_empty());
}
