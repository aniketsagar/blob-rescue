//! Owns the bodies and runs the step schedule (`soft_body_world.gd`).
//!
//! One tick is split into `substeps`. Each substep:
//! 1. every body: Verlet integration, boundary response, bending and shape matching;
//! 2. `iterations` times: edges and area per body, the grab, boundary projection;
//! 3. with two or more bodies: refresh bounds, then `contact_passes` times
//!    (pair contacts, edge skin, up to `recovery_passes` recovery rounds while the
//!    previous round recovered something), then boundary projection.
//!
//! Afterwards each body is checked for non-finite state (and rebuilt at the top
//! centre) and its derived state refreshed.

use crate::body::Body;
use crate::boundary::{project_bounds, resolve_bounds_with_response};
use crate::collision::{
    recover_embedded, resolve_shell_contacts, solve_body_pair, ContactBuffer, ShellBuffer,
    ShellGate,
};
use crate::constraints::{iteration_stiffness, solve_area, solve_edges, solve_substep};
use crate::grab::Grab;
use crate::integrator::integrate;
use crate::math::{Rect2, Vec2};
use crate::probe::{NoProbe, Phase, Probe};

/// World parameters; defaults match `SoftBodyWorld`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct WorldConfig {
    /// Floor is the bottom edge, walls are left and right, the top is open.
    pub bounds: Rect2,
    pub gravity: f64,
    pub iterations: i64,
    pub substeps: i64,
    /// Largest recovery movement per particle per call, in particle radii. 0 = off.
    pub recovery_cap_factor: f64,
    pub contact_passes: i64,
    pub recovery_passes: i64,
    /// Edge-skin distance as a fraction of the contact distance. 0 = off.
    pub shell_target_factor: f64,
    pub shell_gate_factor: f64,
}

impl Default for WorldConfig {
    fn default() -> WorldConfig {
        WorldConfig {
            bounds: Rect2::new(Vec2::new(14.0, -4000.0), Vec2::new(452.0, 4778.0)),
            gravity: 1400.0,
            iterations: 6,
            substeps: 4,
            recovery_cap_factor: 1.0,
            contact_passes: 1,
            recovery_passes: 2,
            shell_target_factor: 1.0,
            shell_gate_factor: 0.75,
        }
    }
}

/// Stable handle of a body in a world. Handles are never reused.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct BodyId(pub u32);

/// What the contact stages did during the last step.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct StepStats {
    pub contacts: usize,
    pub edge_skin_moves: usize,
    pub recovered_particles: usize,
}

pub struct World {
    pub config: WorldConfig,
    /// Solve order. Contacts are order dependent.
    bodies: Vec<Body>,
    ids: Vec<BodyId>,
    next_id: u32,
    grab: Grab,
    contacts: ContactBuffer,
    shell: ShellBuffer,
    /// Bodies rebuilt by the last step because their state was not finite.
    rebuilt: Vec<BodyId>,
    stats: StepStats,
}

impl Default for World {
    fn default() -> World {
        World::new(WorldConfig::default())
    }
}

impl World {
    pub fn new(config: WorldConfig) -> World {
        World {
            config,
            bodies: Vec::new(),
            ids: Vec::new(),
            next_id: 1,
            grab: Grab::default(),
            contacts: ContactBuffer::new(),
            shell: ShellBuffer::new(),
            rebuilt: Vec::new(),
            stats: StepStats::default(),
        }
    }

    pub fn add_body(&mut self, body: Body) -> BodyId {
        let id = BodyId(self.next_id);
        self.next_id += 1;
        self.bodies.push(body);
        self.ids.push(id);
        self.rebuilt.reserve(self.bodies.len());
        id
    }

    /// Removes a body, keeping the order of the others. Releases a grab on it.
    pub fn remove_body(&mut self, id: BodyId) -> Option<Body> {
        let index = self.index_of(id)?;
        if self.grab.body() == Some(id) {
            self.grab.release();
        }
        self.ids.remove(index);
        Some(self.bodies.remove(index))
    }

    pub fn clear(&mut self) {
        self.bodies.clear();
        self.ids.clear();
        self.grab.release();
        self.contacts.clear();
        self.rebuilt.clear();
    }

    pub fn len(&self) -> usize {
        self.bodies.len()
    }

    pub fn is_empty(&self) -> bool {
        self.bodies.is_empty()
    }

    /// Bodies in solve order.
    pub fn bodies(&self) -> &[Body] {
        &self.bodies
    }

    pub fn bodies_mut(&mut self) -> &mut [Body] {
        &mut self.bodies
    }

    /// Handles in solve order.
    pub fn ids(&self) -> &[BodyId] {
        &self.ids
    }

    pub fn index_of(&self, id: BodyId) -> Option<usize> {
        self.ids.iter().position(|&other| other == id)
    }

    pub fn body(&self, id: BodyId) -> Option<&Body> {
        self.index_of(id).map(|i| &self.bodies[i])
    }

    pub fn body_mut(&mut self, id: BodyId) -> Option<&mut Body> {
        self.index_of(id).map(move |i| &mut self.bodies[i])
    }

    /// Rearranges the solve order. `order` must contain every handle exactly once.
    pub fn set_order(&mut self, order: &[BodyId]) -> bool {
        if order.len() != self.ids.len() {
            return false;
        }
        if order.iter().any(|&id| self.index_of(id).is_none()) {
            return false;
        }
        for (i, &id) in order.iter().enumerate() {
            if order[..i].contains(&id) {
                return false;
            }
        }
        for (target, &id) in order.iter().enumerate() {
            let current = self.index_of(id).expect("checked above");
            self.ids.swap(target, current);
            self.bodies.swap(target, current);
        }
        true
    }

    pub fn grab(&self) -> &Grab {
        &self.grab
    }

    pub fn grab_mut(&mut self) -> &mut Grab {
        &mut self.grab
    }

    /// Starts dragging a body at `point`.
    pub fn grab_begin(&mut self, id: BodyId, point: Vec2) -> bool {
        match self.index_of(id) {
            Some(i) => self.grab.begin(id, &self.bodies[i], point),
            None => false,
        }
    }

    /// Contact points of the last substep of the last step.
    pub fn contacts(&self) -> &ContactBuffer {
        &self.contacts
    }

    /// Bodies rebuilt by the last step because their state was not finite.
    pub fn rebuilt(&self) -> &[BodyId] {
        &self.rebuilt
    }

    pub fn stats(&self) -> StepStats {
        self.stats
    }

    /// Advances the simulation by `dt` seconds. Does not allocate.
    pub fn step(&mut self, dt: f64) {
        self.step_probed(dt, &mut NoProbe);
    }

    /// `step` with per-phase timing.
    pub fn step_probed<P: Probe>(&mut self, dt: f64, probe: &mut P) {
        let cfg = self.config;
        let steps = cfg.substeps.max(1);
        let iters = cfg.iterations.max(1);
        let h = dt / steps as f64;
        let gravity = Vec2::from_f64(0.0, cfg.gravity);
        self.contacts.clear();
        self.rebuilt.clear();
        self.stats = StepStats::default();
        let grabbed = self.grab.body().and_then(|id| self.index_of(id));

        for s in 0..steps {
            let record = s == steps - 1;
            for body in &mut self.bodies {
                // At most one particle radius per substep (anti-tunnelling).
                probe.enter();
                let max_step = body.particle_radius;
                integrate(body, gravity, h, max_step);
                probe.leave(Phase::Integrate);
                probe.enter();
                resolve_bounds_with_response(
                    body,
                    cfg.bounds,
                    record.then_some(&mut self.contacts),
                );
                probe.leave(Phase::BoundsResponse);
                probe.enter();
                solve_substep(body);
                probe.leave(Phase::Smoothing);
            }

            self.grab.begin_substep();
            for _ in 0..iters {
                for body in &mut self.bodies {
                    let p = body.params;
                    probe.enter();
                    solve_edges(body, iteration_stiffness(p.edge_stiffness, iters));
                    probe.leave(Phase::Edges);
                    probe.enter();
                    solve_area(
                        body,
                        iteration_stiffness(p.area_stiffness, iters),
                        p.pressure,
                    );
                    probe.leave(Phase::Area);
                }
                if let Some(i) = grabbed {
                    probe.enter();
                    self.grab.solve(&mut self.bodies[i], iters);
                    probe.leave(Phase::Grab);
                }
                probe.enter();
                for body in &mut self.bodies {
                    project_bounds(body, cfg.bounds);
                }
                probe.leave(Phase::ProjectIterations);
            }

            if self.bodies.len() > 1 {
                self.solve_contacts(record, probe);
            }
        }

        probe.enter();
        for i in 0..self.bodies.len() {
            if !self.bodies[i].is_state_finite() {
                self.rebuild_non_finite(i);
            }
            self.bodies[i].update_derived();
        }
        probe.leave(Phase::Finalize);
    }

    fn solve_contacts<P: Probe>(&mut self, record: bool, probe: &mut P) {
        let cfg = self.config;
        let count = self.bodies.len();
        probe.enter();
        for body in &mut self.bodies {
            body.update_bounds();
        }
        probe.leave(Phase::UpdateBounds);

        for _ in 0..cfg.contact_passes {
            let use_shell = cfg.shell_target_factor > 0.0;
            self.shell.clear();
            probe.enter();
            for a in 0..count {
                for b in (a + 1)..count {
                    let (pa, pb) = two_mut(&mut self.bodies, a, b);
                    let gate = if use_shell {
                        let g = (pa.particle_radius + pb.particle_radius) * cfg.shell_gate_factor;
                        Some(ShellGate {
                            buffer: &mut self.shell,
                            a,
                            b,
                            gate_sq: g * g,
                        })
                    } else {
                        None
                    };
                    self.stats.contacts +=
                        solve_body_pair(pa, pb, record.then_some(&mut self.contacts), gate);
                }
            }
            probe.leave(Phase::PairPass);
            if use_shell {
                probe.enter();
                self.stats.edge_skin_moves += resolve_shell_contacts(
                    &mut self.bodies,
                    &self.shell,
                    cfg.shell_target_factor,
                    cfg.recovery_cap_factor,
                );
                probe.leave(Phase::EdgeSkin);
            }
            // A repeat only runs while the previous round recovered something: with
            // nothing embedded positions are unchanged, so skipping it is exact.
            probe.enter();
            for _ in 0..cfg.recovery_passes {
                let mut recovered = 0;
                for a in 0..count {
                    for b in (a + 1)..count {
                        let (pa, pb) = two_mut(&mut self.bodies, a, b);
                        recovered += recover_embedded(
                            pa,
                            pb,
                            record.then_some(&mut self.contacts),
                            cfg.recovery_cap_factor,
                        );
                        recovered += recover_embedded(
                            pb,
                            pa,
                            record.then_some(&mut self.contacts),
                            cfg.recovery_cap_factor,
                        );
                    }
                }
                self.stats.recovered_particles += recovered;
                if recovered == 0 {
                    break;
                }
            }
            probe.leave(Phase::Recovery);
        }
        probe.enter();
        for body in &mut self.bodies {
            project_bounds(body, cfg.bounds);
        }
        probe.leave(Phase::ProjectContacts);
    }

    /// Safety net: a body with NaN or infinite state is rebuilt at the top centre.
    fn rebuild_non_finite(&mut self, index: usize) {
        let id = self.ids[index];
        if self.grab.body() == Some(id) {
            self.grab.release();
        }
        let x = self.config.bounds.center().x;
        let y = (self.config.bounds.end().yd() - 500.0) as f32;
        self.bodies[index].build(Vec2::new(x, y), 0.0);
        self.rebuilt.push(id);
    }

    /// Bytes held in body and contact buffers.
    pub fn buffer_bytes(&self) -> usize {
        use crate::collision::{ShellCandidate, CONTACT_CAPACITY, SHELL_CAPACITY};
        use std::mem::size_of;
        self.bodies.iter().map(Body::buffer_bytes).sum::<usize>()
            + self.bodies.capacity() * size_of::<Body>()
            + CONTACT_CAPACITY * size_of::<Vec2>()
            + SHELL_CAPACITY * size_of::<ShellCandidate>()
    }
}

/// Mutable access to two different bodies, returned in argument order.
pub(crate) fn two_mut(bodies: &mut [Body], a: usize, b: usize) -> (&mut Body, &mut Body) {
    assert!(a != b, "two_mut needs two different bodies");
    if a < b {
        let (low, high) = bodies.split_at_mut(b);
        (&mut low[a], &mut high[0])
    } else {
        let (low, high) = bodies.split_at_mut(a);
        (&mut high[0], &mut low[b])
    }
}
