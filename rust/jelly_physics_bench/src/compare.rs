//! Comparison of Rust results with recorded reference results.

use std::collections::BTreeMap;

use jelly_physics::{Body, Vec2};

use crate::trace::{StateData, StructureData};

#[derive(Debug, Default, Clone, Copy)]
pub struct FieldDiff {
    pub values: u64,
    pub differing: u64,
    pub max_abs: f64,
}

/// Differences accumulated over many comparisons. Two values are identical when
/// their bits match or both are NaN.
#[derive(Debug, Default, Clone)]
pub struct Diff {
    /// Scalar values compared.
    pub values: u64,
    /// Scalar values that were not identical.
    pub differing: u64,
    /// Largest absolute difference of a finite pair, in the value's unit (pixels,
    /// pixels per step, radians).
    pub max_abs: f64,
    /// Pairs where only one side is finite, or lengths, counts or results differ.
    pub structural: u64,
    /// Description of the first difference.
    pub first: Option<String>,
    /// The same figures per kind of value.
    pub fields: BTreeMap<&'static str, FieldDiff>,
}

impl Diff {
    pub fn is_identical(&self) -> bool {
        self.differing == 0 && self.structural == 0
    }

    /// Within `tolerance` and no structural mismatch.
    pub fn within(&self, tolerance: f64) -> bool {
        self.structural == 0 && self.max_abs <= tolerance
    }

    pub fn merge(&mut self, other: &Diff) {
        self.values += other.values;
        self.differing += other.differing;
        self.structural += other.structural;
        self.max_abs = self.max_abs.max(other.max_abs);
        if self.first.is_none() {
            self.first.clone_from(&other.first);
        }
        for (name, field) in &other.fields {
            let mine = self.fields.entry(name).or_default();
            mine.values += field.values;
            mine.differing += field.differing;
            mine.max_abs = mine.max_abs.max(field.max_abs);
        }
    }

    /// A difference that no tolerance covers.
    pub fn mismatch(&mut self, what: impl Fn() -> String) {
        self.structural += 1;
        if self.first.is_none() {
            self.first = Some(what());
        }
    }

    fn scalar(
        &mut self,
        field: &'static str,
        got: f64,
        want: f64,
        same_bits: bool,
        what: impl Fn() -> String,
    ) {
        self.values += 1;
        let entry = self.fields.entry(field).or_default();
        entry.values += 1;
        if same_bits || (got.is_nan() && want.is_nan()) {
            return;
        }
        entry.differing += 1;
        self.differing += 1;
        if got.is_finite() && want.is_finite() {
            let d = (got - want).abs();
            entry.max_abs = entry.max_abs.max(d);
            self.max_abs = self.max_abs.max(d);
        } else {
            self.structural += 1;
        }
        if self.first.is_none() {
            self.first = Some(format!(
                "{} {field}: got {got:?}, reference {want:?}",
                what()
            ));
        }
    }

    pub fn f32(&mut self, field: &'static str, got: f32, want: f32, what: impl Fn() -> String) {
        self.scalar(
            field,
            f64::from(got),
            f64::from(want),
            got.to_bits() == want.to_bits(),
            what,
        );
    }

    pub fn f64(&mut self, field: &'static str, got: f64, want: f64, what: impl Fn() -> String) {
        self.scalar(field, got, want, got.to_bits() == want.to_bits(), what);
    }

    pub fn vec(&mut self, field: &'static str, got: Vec2, want: Vec2, what: impl Fn() -> String) {
        self.f32(field, got.x, want.x, || format!("{} x", what()));
        self.f32(field, got.y, want.y, || format!("{} y", what()));
    }

    pub fn vecs(
        &mut self,
        field: &'static str,
        got: &[Vec2],
        want: &[Vec2],
        what: impl Fn() -> String,
    ) {
        if got.len() != want.len() {
            self.mismatch(|| {
                format!(
                    "{} {field}: {} values, reference {}",
                    what(),
                    got.len(),
                    want.len()
                )
            });
            return;
        }
        for (i, (&g, &w)) in got.iter().zip(want).enumerate() {
            self.vec(field, g, w, || format!("{}[{i}]", what()));
        }
    }

    pub fn floats(
        &mut self,
        field: &'static str,
        got: &[f32],
        want: &[f32],
        what: impl Fn() -> String,
    ) {
        if got.len() != want.len() {
            self.mismatch(|| {
                format!(
                    "{} {field}: {} values, reference {}",
                    what(),
                    got.len(),
                    want.len()
                )
            });
            return;
        }
        for (i, (&g, &w)) in got.iter().zip(want).enumerate() {
            self.f32(field, g, w, || format!("{}[{i}]", what()));
        }
    }

    /// Particle and derived state. Derived velocity (position - previous position)
    /// is compared as its own field.
    pub fn body(&mut self, got: &Body, want: &StateData, what: impl Fn() -> String) {
        self.vecs("position", got.positions(), &want.positions, &what);
        self.vecs(
            "previous position",
            got.prev_positions(),
            &want.prev_positions,
            &what,
        );
        if got.positions().len() == want.positions.len() {
            let pairs = got.positions().iter().zip(got.prev_positions());
            let reference = want.positions.iter().zip(&want.prev_positions);
            for (i, ((&p, &q), (&wp, &wq))) in pairs.zip(reference).enumerate() {
                self.vec("velocity", p - q, wp - wq, || format!("{}[{i}]", what()));
            }
        }
        self.floats("inverse mass", got.inv_masses(), &want.inv_masses, &what);
        self.vec("centroid", got.centroid(), want.centroid, &what);
        self.f64("rotation", got.rotation(), want.rotation, &what);
        self.vec("bounds", got.aabb().position, want.aabb.position, &what);
        self.vec("bounds", got.aabb().size, want.aabb.size, &what);
    }

    pub fn structure(&mut self, got: &Body, want: &StructureData, what: impl Fn() -> String) {
        let s = got.structure();
        self.f64(
            "particle radius",
            s.particle_radius,
            want.particle_radius,
            &what,
        );
        self.f64("rest area", s.rest_area, want.rest_area, &what);
        self.f64("winding", s.winding_sign, want.winding_sign, &what);
        self.vecs("rest offset", s.rest_offsets, &want.rest_offsets, &what);
        self.floats("edge rest length", s.edge_rest, &want.edge_rest, &what);
        self.floats("bend rest length", s.bend_rest, &want.bend_rest, &what);
    }
}
