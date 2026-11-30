//! One soft body: a closed ring of particles (`soft_body_2d.gd`).

use std::f64::consts::{PI, TAU};
use std::fmt;

use crate::math::{maxf, Rect2, Vec2};
use crate::params::Params;

/// Smallest ring a body may have when its data is supplied from outside. `build`
/// never makes fewer than [`Body::MIN_BUILD_PARTICLES`].
pub const MIN_PARTICLES: usize = 3;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BodyError {
    TooFewParticles,
    LengthMismatch,
}

impl fmt::Display for BodyError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            BodyError::TooFewParticles => {
                write!(f, "a body needs at least {MIN_PARTICLES} particles")
            }
            BodyError::LengthMismatch => write!(f, "particle array lengths do not match"),
        }
    }
}

impl std::error::Error for BodyError {}

/// The rest configuration of a body, fixed between two calls to `build`.
#[derive(Clone, Copy, Debug)]
pub struct Structure<'a> {
    /// Collision radius shared by all particles.
    pub particle_radius: f64,
    /// Signed rest area; the sign encodes winding.
    pub rest_area: f64,
    /// +1 or -1: turns the `(t.y, -t.x)` edge normal outward.
    pub winding_sign: f64,
    /// Particle offsets from the centroid in the rest pose.
    pub rest_offsets: &'a [Vec2],
    /// Rest length of edge `(i, i+1)`.
    pub edge_rest: &'a [f32],
    /// Rest length of the bending pair `(i, i+2)`.
    pub bend_rest: &'a [f32],
}

/// Particle state plus rest configuration. Every per-particle array has the same
/// length. Nothing here allocates during a step.
#[derive(Clone, Debug)]
pub struct Body {
    /// Live material parameters. Structural ones apply on the next `build`.
    pub params: Params,

    pub(crate) positions: Vec<Vec2>,
    pub(crate) prev_positions: Vec<Vec2>,
    pub(crate) inv_masses: Vec<f32>,

    pub(crate) particle_radius: f64,
    pub(crate) rest_offsets: Vec<Vec2>,
    pub(crate) rest_area: f64,
    pub(crate) winding_sign: f64,
    pub(crate) edge_rest: Vec<f32>,
    pub(crate) bend_rest: Vec<f32>,
    /// Scratch buffer of the area constraint.
    pub(crate) gradients: Vec<Vec2>,

    /// Derived state, refreshed by `update_derived` / `update_bounds`.
    pub(crate) centroid: Vec2,
    pub(crate) rotation: f64,
    pub(crate) aabb: Rect2,
}

impl Body {
    pub const MIN_BUILD_PARTICLES: i64 = 6;

    /// A new circular body around `center`.
    pub fn new(params: Params, center: Vec2) -> Body {
        let mut body = Body::empty(params);
        body.build(center, 0.0);
        body
    }

    fn empty(params: Params) -> Body {
        Body {
            params,
            positions: Vec::new(),
            prev_positions: Vec::new(),
            inv_masses: Vec::new(),
            particle_radius: 0.0,
            rest_offsets: Vec::new(),
            rest_area: 0.0,
            winding_sign: 1.0,
            edge_rest: Vec::new(),
            bend_rest: Vec::new(),
            gradients: Vec::new(),
            centroid: Vec2::ZERO,
            rotation: 0.0,
            aabb: Rect2::default(),
        }
    }

    /// A body from state computed elsewhere (the Godot adapter and parity replay).
    /// Derived state is refreshed from the positions.
    pub fn from_parts(
        params: Params,
        structure: Structure<'_>,
        positions: &[Vec2],
        prev_positions: &[Vec2],
        inv_masses: &[f32],
    ) -> Result<Body, BodyError> {
        let mut body = Body::empty(params);
        body.set_structure(structure)?;
        body.set_state(positions, prev_positions, inv_masses)?;
        body.update_derived();
        Ok(body)
    }

    /// Replaces the rest configuration. If the particle count changes, the particle
    /// state is cleared to zero and must be supplied with `set_state`.
    pub fn set_structure(&mut self, s: Structure<'_>) -> Result<(), BodyError> {
        let n = s.rest_offsets.len();
        if n < MIN_PARTICLES {
            return Err(BodyError::TooFewParticles);
        }
        if s.edge_rest.len() != n || s.bend_rest.len() != n {
            return Err(BodyError::LengthMismatch);
        }
        self.particle_radius = s.particle_radius;
        self.rest_area = s.rest_area;
        self.winding_sign = s.winding_sign;
        replace(&mut self.rest_offsets, s.rest_offsets);
        replace(&mut self.edge_rest, s.edge_rest);
        replace(&mut self.bend_rest, s.bend_rest);
        self.positions.resize(n, Vec2::ZERO);
        self.prev_positions.resize(n, Vec2::ZERO);
        self.inv_masses.resize(n, 0.0);
        self.gradients.resize(n, Vec2::ZERO);
        Ok(())
    }

    /// Replaces particle state. Does not allocate.
    pub fn set_state(
        &mut self,
        positions: &[Vec2],
        prev_positions: &[Vec2],
        inv_masses: &[f32],
    ) -> Result<(), BodyError> {
        let n = self.particle_count();
        if positions.len() != n || prev_positions.len() != n || inv_masses.len() != n {
            return Err(BodyError::LengthMismatch);
        }
        self.positions.copy_from_slice(positions);
        self.prev_positions.copy_from_slice(prev_positions);
        self.inv_masses.copy_from_slice(inv_masses);
        Ok(())
    }

    /// (Re)creates particles and constraints as a circle around `center`. Allocates
    /// when the particle count grows.
    pub fn build(&mut self, center: Vec2, initial_rotation: f64) {
        let n = self.params.particle_count.max(Self::MIN_BUILD_PARTICLES) as usize;
        let nf = n as f64;
        // Ring radius and particle radius are chosen so that neighbouring particle
        // circles just touch and ring + r equals the requested radius.
        let ring_radius = self.params.radius / (1.0 + PI / nf);
        self.particle_radius = ring_radius * PI / nf;

        self.positions.resize(n, Vec2::ZERO);
        self.prev_positions.resize(n, Vec2::ZERO);
        self.inv_masses.resize(n, 0.0);
        self.rest_offsets.resize(n, Vec2::ZERO);
        self.gradients.resize(n, Vec2::ZERO);
        for i in 0..n {
            let angle = TAU * i as f64 / nf + initial_rotation;
            let offset = Vec2::from_f64(angle.cos(), angle.sin()).scaled(ring_radius);
            self.positions[i] = center + offset;
            self.prev_positions[i] = center + offset;
            let rest_angle = TAU * i as f64 / nf;
            self.rest_offsets[i] =
                Vec2::from_f64(rest_angle.cos(), rest_angle.sin()).scaled(ring_radius);
        }
        self.update_mass();

        self.rest_area = self.compute_signed_area();
        self.winding_sign = if self.rest_area >= 0.0 { 1.0 } else { -1.0 };

        self.edge_rest.clear();
        self.bend_rest.clear();
        for i in 0..n {
            let j = (i + 1) % n;
            let k = (i + 2) % n;
            self.edge_rest
                .push(self.positions[i].distance_to(self.positions[j]));
            self.bend_rest
                .push(self.positions[i].distance_to(self.positions[k]));
        }

        self.update_derived();
    }

    /// Re-applies `params.mass` without rebuilding geometry.
    pub fn update_mass(&mut self) {
        let inv = (self.particle_count() as f64 / maxf(self.params.mass, 0.001)) as f32;
        self.inv_masses.fill(inv);
    }

    pub fn particle_count(&self) -> usize {
        self.positions.len()
    }

    pub fn positions(&self) -> &[Vec2] {
        &self.positions
    }

    pub fn positions_mut(&mut self) -> &mut [Vec2] {
        &mut self.positions
    }

    pub fn prev_positions(&self) -> &[Vec2] {
        &self.prev_positions
    }

    pub fn prev_positions_mut(&mut self) -> &mut [Vec2] {
        &mut self.prev_positions
    }

    pub fn inv_masses(&self) -> &[f32] {
        &self.inv_masses
    }

    pub fn inv_masses_mut(&mut self) -> &mut [f32] {
        &mut self.inv_masses
    }

    pub fn structure(&self) -> Structure<'_> {
        Structure {
            particle_radius: self.particle_radius,
            rest_area: self.rest_area,
            winding_sign: self.winding_sign,
            rest_offsets: &self.rest_offsets,
            edge_rest: &self.edge_rest,
            bend_rest: &self.bend_rest,
        }
    }

    pub fn particle_radius(&self) -> f64 {
        self.particle_radius
    }

    pub fn rest_area(&self) -> f64 {
        self.rest_area
    }

    pub fn centroid(&self) -> Vec2 {
        self.centroid
    }

    /// Best-fit rotation of the current shape relative to the rest shape (radians).
    pub fn rotation(&self) -> f64 {
        self.rotation
    }

    /// Axis-aligned bounds including the particle radius.
    pub fn aabb(&self) -> Rect2 {
        self.aabb
    }

    /// Shoelace formula.
    pub fn compute_signed_area(&self) -> f64 {
        let Some(&last) = self.positions.last() else {
            return 0.0;
        };
        let mut twice_area = 0.0;
        let mut a = last;
        for &b in &self.positions {
            twice_area += a.xd() * b.yd() - b.xd() * a.yd();
            a = b;
        }
        twice_area * 0.5
    }

    pub fn compute_centroid(&self) -> Vec2 {
        centroid_of(&self.positions)
    }

    /// Least-squares rotation angle mapping rest offsets onto current offsets:
    /// `theta = atan2(sum(q x p), sum(q . p))`, `q` rest offset, `p` current - centre.
    pub fn compute_rotation(&self, center: Vec2) -> f64 {
        rotation_of(&self.positions, &self.rest_offsets, center)
    }

    pub fn update_bounds(&mut self) {
        let Some(&first) = self.positions.first() else {
            return;
        };
        let mut min_p = first;
        let mut max_p = first;
        for &p in &self.positions[1..] {
            min_p = min_p.min(p);
            max_p = max_p.max(p);
        }
        let r = Vec2::from_f64(self.particle_radius, self.particle_radius);
        self.aabb = Rect2::new(min_p - r, max_p - min_p + r.scaled(2.0));
    }

    /// Refreshes centroid, rotation and bounds (once per tick).
    pub fn update_derived(&mut self) {
        self.centroid = self.compute_centroid();
        self.rotation = self.compute_rotation(self.centroid);
        self.update_bounds();
    }

    /// Restores derived state recorded elsewhere. Derived state is refreshed once
    /// per tick, so between ticks it may differ from what the positions imply.
    pub fn set_derived(&mut self, centroid: Vec2, rotation: f64, aabb: Rect2) {
        self.centroid = centroid;
        self.rotation = rotation;
        self.aabb = aabb;
    }

    /// Mean per-step displacement (Verlet velocity * dt).
    pub fn mean_step_velocity(&self) -> Vec2 {
        let mut sum = Vec2::ZERO;
        for (&p, &q) in self.positions.iter().zip(&self.prev_positions) {
            sum += p - q;
        }
        sum.divided(self.particle_count() as f64)
    }

    /// Average particle speed in pixels per step.
    pub fn mean_step_speed(&self) -> f64 {
        let mut sum = 0.0;
        for (&p, &q) in self.positions.iter().zip(&self.prev_positions) {
            sum += f64::from(p.distance_to(q));
        }
        sum / self.particle_count() as f64
    }

    pub fn translate(&mut self, delta: Vec2) {
        for p in &mut self.positions {
            *p += delta;
        }
        for p in &mut self.prev_positions {
            *p += delta;
        }
    }

    /// Sets a uniform velocity expressed as displacement per step.
    pub fn set_step_velocity(&mut self, step_velocity: Vec2) {
        for (q, &p) in self.prev_positions.iter_mut().zip(&self.positions) {
            *q = p - step_velocity;
        }
    }

    pub fn is_state_finite(&self) -> bool {
        self.positions.iter().all(|p| p.is_finite())
            && self.prev_positions.iter().all(|p| p.is_finite())
    }

    /// Bytes held in this body's particle and constraint buffers.
    pub fn buffer_bytes(&self) -> usize {
        use std::mem::size_of;
        (self.positions.capacity()
            + self.prev_positions.capacity()
            + self.rest_offsets.capacity()
            + self.gradients.capacity())
            * size_of::<Vec2>()
            + (self.inv_masses.capacity() + self.edge_rest.capacity() + self.bend_rest.capacity())
                * size_of::<f32>()
    }
}

#[inline]
pub(crate) fn centroid_of(positions: &[Vec2]) -> Vec2 {
    let mut sum = Vec2::ZERO;
    for &p in positions {
        sum += p;
    }
    sum.divided(positions.len() as f64)
}

#[inline]
pub(crate) fn rotation_of(positions: &[Vec2], rest: &[Vec2], center: Vec2) -> f64 {
    let mut cross_sum = 0.0;
    let mut dot_sum = 0.0;
    for (&pos, &q) in positions.iter().zip(rest) {
        let p = pos - center;
        cross_sum += q.xd() * p.yd() - q.yd() * p.xd();
        dot_sum += q.xd() * p.xd() + q.yd() * p.yd();
    }
    f64::atan2(cross_sum, dot_sum)
}

fn replace<T: Clone>(target: &mut Vec<T>, source: &[T]) {
    target.clear();
    target.extend_from_slice(source);
}
