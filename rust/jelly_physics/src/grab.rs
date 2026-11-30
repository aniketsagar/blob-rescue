//! Soft pointer constraint for dragging (`grab_constraint.gd`).
//!
//! The particle nearest the pointer and a few neighbours (with falloff weights) are
//! pulled toward `target + offset`. Velocity is implicit, so releasing needs no
//! extra code.
//!
//! The pull of this constraint alone on each particle is limited to
//! `particle_radius * max_step_factor` per substep, so a far pointer cannot throw
//! particles through another jelly. `begin_substep` clears that budget. Only
//! positions are written.

use crate::body::Body;
use crate::constraints::iteration_stiffness;
use crate::math::{clampf, maxf, Vec2};
use crate::world::BodyId;

#[derive(Clone, Debug)]
pub struct Grab {
    /// Per-substep pull strength in `[0, 1]` for a jelly of mass 1.
    pub strength: f64,
    /// Largest grab displacement per particle per substep, in particle radii.
    /// `<= 0` disables the limit.
    pub max_step_factor: f64,
    pub target: Vec2,
    body: Option<BodyId>,
    indices: Vec<usize>,
    offsets: Vec<Vec2>,
    weights: Vec<f32>,
    applied: Vec<Vec2>,
}

impl Default for Grab {
    fn default() -> Grab {
        Grab {
            strength: 0.35,
            max_step_factor: 1.0,
            target: Vec2::ZERO,
            body: None,
            indices: Vec::new(),
            offsets: Vec::new(),
            weights: Vec::new(),
            applied: Vec::new(),
        }
    }
}

impl Grab {
    pub fn body(&self) -> Option<BodyId> {
        self.body
    }

    pub fn is_active(&self) -> bool {
        self.body.is_some()
    }

    /// Grabbed particle indices, their offsets from the pointer and their weights.
    pub fn patch(&self) -> (&[usize], &[Vec2], &[f32]) {
        (&self.indices, &self.offsets, &self.weights)
    }

    /// Starts dragging `body` at `point`. Returns false if nothing was grabbed.
    pub fn begin(&mut self, id: BodyId, body: &Body, point: Vec2) -> bool {
        self.release();
        let n = body.particle_count();
        let mut nearest = None;
        let mut nearest_dist_sq = f64::INFINITY;
        for (i, &p) in body.positions().iter().enumerate() {
            let d = f64::from(p.distance_squared_to(point));
            if d < nearest_dist_sq {
                nearest_dist_sq = d;
                nearest = Some(i);
            }
        }
        let Some(nearest) = nearest else {
            return false;
        };
        self.body = Some(id);
        self.target = point;
        // A small patch (about a fifth of the ring), not a single spike.
        let spread = (n / 10).max(1) as isize;
        for o in -spread..=spread {
            let index = ((nearest as isize + o + n as isize) % n as isize) as usize;
            self.indices.push(index);
            self.offsets.push(body.positions()[index] - point);
            self.weights
                .push((1.0 - (o as f64).abs() / (spread + 1) as f64) as f32);
            self.applied.push(Vec2::ZERO);
        }
        true
    }

    /// Takes over a patch chosen elsewhere. The three slices must be equally long.
    /// The displacement budget starts empty. Reuses the buffers.
    pub fn set_patch(
        &mut self,
        id: BodyId,
        indices: impl ExactSizeIterator<Item = usize>,
        offsets: &[Vec2],
        weights: &[f32],
    ) -> bool {
        if indices.len() != offsets.len() || offsets.len() != weights.len() {
            return false;
        }
        self.body = Some(id);
        self.indices.clear();
        self.indices.extend(indices);
        self.offsets.clear();
        self.offsets.extend_from_slice(offsets);
        self.weights.clear();
        self.weights.extend_from_slice(weights);
        self.applied.clear();
        self.applied.resize(offsets.len(), Vec2::ZERO);
        true
    }

    pub fn release(&mut self) {
        self.body = None;
        self.indices.clear();
        self.offsets.clear();
        self.weights.clear();
        self.applied.clear();
    }

    /// Clears the displacement budget. Call once per substep.
    pub fn begin_substep(&mut self) {
        self.applied.fill(Vec2::ZERO);
    }

    /// One solver iteration. `body` must be the grabbed body.
    pub fn solve(&mut self, body: &mut Body, iterations: i64) {
        if self.body.is_none() {
            return;
        }
        let k_total = clampf(
            self.strength / maxf(body.params.mass, 0.05).sqrt(),
            0.02,
            0.95,
        );
        let k = iteration_stiffness(k_total, iterations);
        let limited = self.max_step_factor > 0.0;
        let cap = body.particle_radius * self.max_step_factor;
        let cap_sq = cap * cap;
        let n = body.particle_count();
        for g in 0..self.indices.len() {
            let i = self.indices[g];
            if i >= n {
                continue;
            }
            let goal = self.target + self.offsets[g];
            let mut delta = (goal - body.positions[i]).scaled(k * f64::from(self.weights[g]));
            if limited {
                let mut total = self.applied[g] + delta;
                if f64::from(total.length_squared()) > cap_sq {
                    total = total.normalized().scaled(cap);
                    delta = total - self.applied[g];
                }
                self.applied[g] = total;
            }
            body.positions[i] += delta;
        }
    }
}
