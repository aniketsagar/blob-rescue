//! Material parameters (`soft_body_params.gd`). Meanings and defaults are identical.

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Params {
    /// Structural: particles on the ring. Applied by `Body::build`.
    pub particle_count: i64,
    /// Structural: outer visual radius in pixels.
    pub radius: f64,
    /// Total mass.
    pub mass: f64,
    /// Firmness: per-substep pull toward the rotated rest shape.
    pub stiffness: f64,
    /// Perimeter edge stiffness, independent of the iteration count.
    pub edge_stiffness: f64,
    /// Stiffness of the "skip one" bending edges.
    pub bending_stiffness: f64,
    /// How strongly the enclosed area is held at its target.
    pub area_stiffness: f64,
    /// Target area multiplier.
    pub pressure: f64,
    /// Internal damping per second.
    pub damping: f64,
    /// Restitution against static boundaries.
    pub elasticity: f64,
    /// Tangential velocity removed per boundary contact substep.
    pub friction: f64,
}

impl Params {
    /// Number of values in [`Params::to_array`].
    pub const FIELD_COUNT: usize = 11;

    /// Flat form used by the Godot adapter and the parity traces. The order is the
    /// declaration order above.
    pub fn to_array(self) -> [f64; Self::FIELD_COUNT] {
        [
            self.particle_count as f64,
            self.radius,
            self.mass,
            self.stiffness,
            self.edge_stiffness,
            self.bending_stiffness,
            self.area_stiffness,
            self.pressure,
            self.damping,
            self.elasticity,
            self.friction,
        ]
    }

    pub fn from_slice(v: &[f64]) -> Option<Params> {
        if v.len() != Self::FIELD_COUNT {
            return None;
        }
        Some(Params {
            particle_count: v[0] as i64,
            radius: v[1],
            mass: v[2],
            stiffness: v[3],
            edge_stiffness: v[4],
            bending_stiffness: v[5],
            area_stiffness: v[6],
            pressure: v[7],
            damping: v[8],
            elasticity: v[9],
            friction: v[10],
        })
    }
}

impl Default for Params {
    fn default() -> Params {
        Params {
            particle_count: 20,
            radius: 54.0,
            mass: 1.0,
            stiffness: 0.015,
            edge_stiffness: 0.35,
            bending_stiffness: 0.12,
            area_stiffness: 0.5,
            pressure: 1.0,
            damping: 1.2,
            elasticity: 0.35,
            friction: 0.06,
        }
    }
}
