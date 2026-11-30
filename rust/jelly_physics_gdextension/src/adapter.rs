//! The `JellyPhysicsWorld` class: a batched interface to one `jelly_physics::World`.
//!
//! Particle data crosses the boundary as whole packed arrays, never per particle.
//! A call with a bad handle or inconsistent array sizes reports a Godot error,
//! changes nothing and returns `false`, `-1` or an empty array.

use std::sync::atomic::{AtomicI64, Ordering};
use std::time::Instant;

use godot::prelude::*;
use jelly_physics::{Body, BodyId, Params, Rect2 as CoreRect, Structure, Vec2, World};

/// Instances currently alive, for leak tests.
static LIVE: AtomicI64 = AtomicI64::new(0);

fn core_vec(v: Vector2) -> Vec2 {
    Vec2::new(v.x, v.y)
}

fn godot_vec(v: Vec2) -> Vector2 {
    Vector2::new(v.x, v.y)
}

fn packed(points: &[Vec2]) -> PackedVector2Array {
    points.iter().map(|&p| godot_vec(p)).collect()
}

fn copy_into(target: &mut [Vec2], source: &PackedVector2Array) {
    for (to, &from) in target.iter_mut().zip(source.as_slice()) {
        *to = core_vec(from);
    }
}

fn replace(target: &mut Vec<Vec2>, source: &PackedVector2Array) {
    target.clear();
    target.extend(source.as_slice().iter().map(|&v| core_vec(v)));
}

fn core_params(values: &PackedFloat64Array) -> Option<Params> {
    let params = Params::from_slice(values.as_slice());
    if params.is_none() {
        godot_error!(
            "JellyPhysicsWorld: params need {} values, got {}",
            Params::FIELD_COUNT,
            values.len()
        );
    }
    params
}

#[derive(GodotClass)]
#[class(base = RefCounted)]
pub struct JellyPhysicsWorld {
    world: World,
    /// Scratch buffers for converting arrays, reused between calls.
    scratch_a: Vec<Vec2>,
    scratch_b: Vec<Vec2>,
    last_step_usec: i64,
}

#[godot_api]
impl IRefCounted for JellyPhysicsWorld {
    fn init(_base: Base<RefCounted>) -> Self {
        LIVE.fetch_add(1, Ordering::Relaxed);
        JellyPhysicsWorld {
            world: World::default(),
            scratch_a: Vec::new(),
            scratch_b: Vec::new(),
            last_step_usec: 0,
        }
    }
}

impl Drop for JellyPhysicsWorld {
    fn drop(&mut self) {
        LIVE.fetch_sub(1, Ordering::Relaxed);
    }
}

impl JellyPhysicsWorld {
    fn id(&self, handle: i64) -> Option<BodyId> {
        let id = u32::try_from(handle)
            .ok()
            .map(BodyId)
            .filter(|&id| self.world.index_of(id).is_some());
        if id.is_none() {
            godot_error!("JellyPhysicsWorld: no body with handle {handle}");
        }
        id
    }

    fn body(&self, handle: i64) -> Option<&Body> {
        let id = self.id(handle)?;
        self.world.body(id)
    }
}

#[godot_api]
impl JellyPhysicsWorld {
    /// Number of worlds alive in the process.
    #[func]
    fn live_instances() -> i64 {
        LIVE.load(Ordering::Relaxed)
    }

    /// Version of the physics core.
    #[func]
    fn core_version() -> GString {
        env!("CARGO_PKG_VERSION").into()
    }

    // --- bodies -----------------------------------------------------------

    /// Creates a jelly around `center`. `params` holds the 11 values of
    /// `SoftBodyParams` in declaration order. Returns its handle, or -1.
    #[func]
    fn add_body(&mut self, params: PackedFloat64Array, center: Vector2) -> i64 {
        match core_params(&params) {
            Some(p) => i64::from(self.world.add_body(Body::new(p, core_vec(center))).0),
            None => -1,
        }
    }

    #[func]
    fn remove_body(&mut self, handle: i64) -> bool {
        match self.id(handle) {
            Some(id) => self.world.remove_body(id).is_some(),
            None => false,
        }
    }

    /// Removes every body and releases the grab.
    #[func]
    fn clear(&mut self) {
        self.world.clear();
    }

    #[func]
    fn body_count(&self) -> i64 {
        self.world.len() as i64
    }

    #[func]
    fn has_body(&self, handle: i64) -> bool {
        u32::try_from(handle).is_ok_and(|h| self.world.index_of(BodyId(h)).is_some())
    }

    /// Recreates a body's particles and constraints as a circle around `center`.
    #[func]
    fn rebuild_body(&mut self, handle: i64, center: Vector2, initial_rotation: f64) -> bool {
        let Some(id) = self.id(handle) else {
            return false;
        };
        if let Some(body) = self.world.body_mut(id) {
            body.build(core_vec(center), initial_rotation);
        }
        true
    }

    #[func]
    fn set_params(&mut self, handle: i64, params: PackedFloat64Array) -> bool {
        let (Some(id), Some(p)) = (self.id(handle), core_params(&params)) else {
            return false;
        };
        if let Some(body) = self.world.body_mut(id) {
            body.params = p;
        }
        true
    }

    /// Replaces the rest configuration. If the particle count changes, follow with
    /// `set_state`.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_structure(
        &mut self,
        handle: i64,
        particle_radius: f64,
        rest_area: f64,
        winding_sign: f64,
        rest_offsets: PackedVector2Array,
        edge_rest: PackedFloat32Array,
        bend_rest: PackedFloat32Array,
    ) -> bool {
        let Some(id) = self.id(handle) else {
            return false;
        };
        replace(&mut self.scratch_a, &rest_offsets);
        let structure = Structure {
            particle_radius,
            rest_area,
            winding_sign,
            rest_offsets: &self.scratch_a,
            edge_rest: edge_rest.as_slice(),
            bend_rest: bend_rest.as_slice(),
        };
        match self.world.body_mut(id).map(|b| b.set_structure(structure)) {
            Some(Ok(())) => true,
            Some(Err(error)) => {
                godot_error!("JellyPhysicsWorld.set_structure: {error}");
                false
            }
            None => false,
        }
    }

    /// Replaces particle state. The three arrays must match the particle count.
    #[func]
    fn set_state(
        &mut self,
        handle: i64,
        positions: PackedVector2Array,
        prev_positions: PackedVector2Array,
        inv_masses: PackedFloat32Array,
    ) -> bool {
        let Some(id) = self.id(handle) else {
            return false;
        };
        let Some(body) = self.world.body_mut(id) else {
            return false;
        };
        let n = body.particle_count();
        if positions.len() != n || prev_positions.len() != n || inv_masses.len() != n {
            godot_error!(
                "JellyPhysicsWorld.set_state: body {handle} has {n} particles, got {}, {}, {}",
                positions.len(),
                prev_positions.len(),
                inv_masses.len()
            );
            return false;
        }
        copy_into(body.positions_mut(), &positions);
        copy_into(body.prev_positions_mut(), &prev_positions);
        body.inv_masses_mut().copy_from_slice(inv_masses.as_slice());
        true
    }

    /// Sets the solve order. `handles` must list every body exactly once.
    #[func]
    fn set_order(&mut self, handles: PackedInt64Array) -> bool {
        let order: Option<Vec<BodyId>> = handles
            .as_slice()
            .iter()
            .map(|&h| u32::try_from(h).ok().map(BodyId))
            .collect();
        let ok = order.is_some_and(|order| self.world.set_order(&order));
        if !ok {
            godot_error!("JellyPhysicsWorld.set_order: not a permutation of the bodies");
        }
        ok
    }

    // --- state readback ---------------------------------------------------

    #[func]
    fn positions(&self, handle: i64) -> PackedVector2Array {
        self.body(handle)
            .map_or_else(PackedVector2Array::new, |b| packed(b.positions()))
    }

    #[func]
    fn prev_positions(&self, handle: i64) -> PackedVector2Array {
        self.body(handle)
            .map_or_else(PackedVector2Array::new, |b| packed(b.prev_positions()))
    }

    #[func]
    fn inv_masses(&self, handle: i64) -> PackedFloat32Array {
        self.body(handle).map_or_else(PackedFloat32Array::new, |b| {
            PackedFloat32Array::from(b.inv_masses())
        })
    }

    #[func]
    fn particle_radius(&self, handle: i64) -> f64 {
        self.body(handle).map_or(0.0, Body::particle_radius)
    }

    /// `[centroid.x, centroid.y, rotation, aabb.x, aabb.y, aabb.w, aabb.h]`.
    #[func]
    fn derived(&self, handle: i64) -> PackedFloat64Array {
        let Some(b) = self.body(handle) else {
            return PackedFloat64Array::new();
        };
        let (c, r) = (b.centroid(), b.aabb());
        PackedFloat64Array::from(&[
            f64::from(c.x),
            f64::from(c.y),
            b.rotation(),
            f64::from(r.position.x),
            f64::from(r.position.y),
            f64::from(r.size.x),
            f64::from(r.size.y),
        ])
    }

    /// Contact points of the last substep; only the first `contact_count` entries
    /// of the reference buffer are returned.
    #[func]
    fn contacts(&self) -> PackedVector2Array {
        packed(self.world.contacts().points())
    }

    // --- world ------------------------------------------------------------

    /// Play area and solver settings (`SoftBodyWorld` properties).
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn set_config(
        &mut self,
        bounds: Rect2,
        gravity: f64,
        iterations: i64,
        substeps: i64,
        recovery_cap_factor: f64,
        contact_passes: i64,
        recovery_passes: i64,
        shell_target_factor: f64,
        shell_gate_factor: f64,
    ) {
        let c = &mut self.world.config;
        c.bounds = CoreRect::new(core_vec(bounds.position), core_vec(bounds.size));
        c.gravity = gravity;
        c.iterations = iterations;
        c.substeps = substeps;
        c.recovery_cap_factor = recovery_cap_factor;
        c.contact_passes = contact_passes;
        c.recovery_passes = recovery_passes;
        c.shell_target_factor = shell_target_factor;
        c.shell_gate_factor = shell_gate_factor;
    }

    /// Changes only the play area.
    #[func]
    fn set_bounds(&mut self, bounds: Rect2) {
        self.world.config.bounds = CoreRect::new(core_vec(bounds.position), core_vec(bounds.size));
    }

    /// Advances one tick. Returns the handles of bodies that had non-finite state
    /// and were rebuilt.
    #[func]
    fn step(&mut self, dt: f64) -> PackedInt64Array {
        let start = Instant::now();
        self.world.step(dt);
        self.last_step_usec = start.elapsed().as_micros() as i64;
        self.world
            .rebuilt()
            .iter()
            .map(|id| i64::from(id.0))
            .collect()
    }

    /// Time spent inside the solver during the last `step`, in microseconds.
    #[func]
    fn last_step_usec(&self) -> i64 {
        self.last_step_usec
    }

    /// `[particle contacts, edge-skin moves, recovered particles]` of the last step.
    #[func]
    fn stats(&self) -> PackedInt64Array {
        let s = self.world.stats();
        PackedInt64Array::from(&[
            s.contacts as i64,
            s.edge_skin_moves as i64,
            s.recovered_particles as i64,
        ])
    }

    // --- grab -------------------------------------------------------------

    /// Starts dragging a body at `point`, choosing the grabbed particles.
    #[func]
    fn grab_begin(&mut self, handle: i64, point: Vector2) -> bool {
        match self.id(handle) {
            Some(id) => self.world.grab_begin(id, core_vec(point)),
            None => false,
        }
    }

    #[func]
    fn grab_set_target(&mut self, point: Vector2) {
        self.world.grab_mut().target = core_vec(point);
    }

    #[func]
    fn grab_release(&mut self) {
        self.world.grab_mut().release();
    }

    #[func]
    fn grab_configure(&mut self, strength: f64, max_step_factor: f64) {
        let grab = self.world.grab_mut();
        grab.strength = strength;
        grab.max_step_factor = max_step_factor;
    }

    /// Takes over a grabbed patch chosen in GDScript.
    #[func]
    fn grab_set_patch(
        &mut self,
        handle: i64,
        indices: PackedInt32Array,
        offsets: PackedVector2Array,
        weights: PackedFloat32Array,
    ) -> bool {
        let Some(id) = self.id(handle) else {
            return false;
        };
        let indices = indices.as_slice();
        if indices.iter().any(|&i| i < 0) {
            godot_error!("JellyPhysicsWorld.grab_set_patch: negative particle index");
            return false;
        }
        replace(&mut self.scratch_b, &offsets);
        let ok = self.world.grab_mut().set_patch(
            id,
            indices.iter().map(|&i| i as usize),
            &self.scratch_b,
            weights.as_slice(),
        );
        if !ok {
            godot_error!("JellyPhysicsWorld.grab_set_patch: array lengths differ");
        }
        ok
    }

    #[func]
    fn grab_active(&self) -> bool {
        self.world.grab().is_active()
    }
}
