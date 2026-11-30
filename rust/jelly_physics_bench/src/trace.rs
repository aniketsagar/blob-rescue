//! Reader for the traces written by `tests/parity/trace_writer.gd`.

use jelly_physics::{Params, Rect2, Vec2, WorldConfig};

pub mod op {
    pub const END: u8 = 0;
    pub const CONFIG: u8 = 1;
    pub const ADD: u8 = 2;
    pub const REMOVE: u8 = 3;
    pub const REBUILD: u8 = 4;
    pub const PARAMS: u8 = 5;
    pub const MASS: u8 = 6;
    pub const SET_PARTICLE: u8 = 7;
    pub const GRAB_BEGIN: u8 = 8;
    pub const GRAB_TARGET: u8 = 9;
    pub const GRAB_RELEASE: u8 = 10;
    pub const GRAB_CONFIG: u8 = 11;
    pub const STEP: u8 = 12;
    pub const STRUCTURE: u8 = 13;
}

pub mod phase {
    pub const END: u8 = 0;
    pub const LOAD: u8 = 1;
    pub const UPDATE_DERIVED: u8 = 2;
    pub const INTEGRATE: u8 = 3;
    pub const BOUNDS_RESPONSE: u8 = 4;
    pub const BENDING: u8 = 5;
    pub const SHAPE: u8 = 6;
    pub const EDGES: u8 = 7;
    pub const AREA: u8 = 8;
    pub const PROJECT: u8 = 9;
    pub const PAIR: u8 = 10;
    pub const SHELL: u8 = 11;
    pub const RECOVER: u8 = 12;
    pub const GRAB: u8 = 13;
    pub const STIFFNESS: u8 = 14;
    pub const POLYGON: u8 = 15;

    pub fn name(code: u8) -> &'static str {
        match code {
            UPDATE_DERIVED => "derived state",
            INTEGRATE => "integrate",
            BOUNDS_RESPONSE => "bounds response",
            BENDING => "bending",
            SHAPE => "shape matching",
            EDGES => "edges",
            AREA => "area",
            PROJECT => "bounds projection",
            PAIR => "particle contacts",
            SHELL => "edge skin",
            RECOVER => "penetration recovery",
            GRAB => "grab",
            STIFFNESS => "iteration stiffness",
            POLYGON => "point in polygon",
            _ => "unknown",
        }
    }
}

#[derive(Debug, Clone)]
pub struct StructureData {
    pub particle_radius: f64,
    pub rest_area: f64,
    pub winding_sign: f64,
    pub rest_offsets: Vec<Vec2>,
    pub edge_rest: Vec<f32>,
    pub bend_rest: Vec<f32>,
}

#[derive(Debug, Clone)]
pub struct StateData {
    pub positions: Vec<Vec2>,
    pub prev_positions: Vec<Vec2>,
    pub inv_masses: Vec<f32>,
    pub centroid: Vec2,
    pub rotation: f64,
    pub aabb: Rect2,
}

pub struct Reader<'a> {
    data: &'a [u8],
    at: usize,
}

impl<'a> Reader<'a> {
    /// Checks the four-byte magic.
    pub fn new(data: &'a [u8], magic: &str) -> Result<Reader<'a>, String> {
        if data.len() < 4 || &data[..4] != magic.as_bytes() {
            return Err(format!("not a {magic} file"));
        }
        Ok(Reader { data, at: 4 })
    }

    pub fn offset(&self) -> usize {
        self.at
    }

    fn take(&mut self, n: usize) -> Result<&'a [u8], String> {
        let end = self.at.checked_add(n).filter(|&e| e <= self.data.len());
        let end = end.ok_or_else(|| format!("truncated at byte {}", self.at))?;
        let slice = &self.data[self.at..end];
        self.at = end;
        Ok(slice)
    }

    pub fn u8(&mut self) -> Result<u8, String> {
        Ok(self.take(1)?[0])
    }

    pub fn u32(&mut self) -> Result<u32, String> {
        Ok(u32::from_le_bytes(
            self.take(4)?.try_into().expect("4 bytes"),
        ))
    }

    pub fn f32(&mut self) -> Result<f32, String> {
        Ok(f32::from_le_bytes(
            self.take(4)?.try_into().expect("4 bytes"),
        ))
    }

    pub fn f64(&mut self) -> Result<f64, String> {
        Ok(f64::from_le_bytes(
            self.take(8)?.try_into().expect("8 bytes"),
        ))
    }

    pub fn vec(&mut self) -> Result<Vec2, String> {
        Ok(Vec2::new(self.f32()?, self.f32()?))
    }

    pub fn rect(&mut self) -> Result<Rect2, String> {
        Ok(Rect2::new(self.vec()?, self.vec()?))
    }

    pub fn vecs_n(&mut self, n: usize) -> Result<Vec<Vec2>, String> {
        (0..n).map(|_| self.vec()).collect()
    }

    pub fn vecs(&mut self) -> Result<Vec<Vec2>, String> {
        let n = self.u32()? as usize;
        self.vecs_n(n)
    }

    pub fn floats(&mut self) -> Result<Vec<f32>, String> {
        let n = self.u32()? as usize;
        (0..n).map(|_| self.f32()).collect()
    }

    pub fn params(&mut self) -> Result<Params, String> {
        let mut values = [0.0; Params::FIELD_COUNT];
        for v in &mut values {
            *v = self.f64()?;
        }
        Params::from_slice(&values).ok_or_else(|| "bad params".to_string())
    }

    pub fn config(&mut self) -> Result<WorldConfig, String> {
        Ok(WorldConfig {
            bounds: self.rect()?,
            gravity: self.f64()?,
            iterations: i64::from(self.u32()?),
            substeps: i64::from(self.u32()?),
            recovery_cap_factor: self.f64()?,
            contact_passes: i64::from(self.u32()?),
            recovery_passes: i64::from(self.u32()?),
            shell_target_factor: self.f64()?,
            shell_gate_factor: self.f64()?,
        })
    }

    pub fn structure(&mut self) -> Result<StructureData, String> {
        Ok(StructureData {
            particle_radius: self.f64()?,
            rest_area: self.f64()?,
            winding_sign: self.f64()?,
            rest_offsets: self.vecs()?,
            edge_rest: self.floats()?,
            bend_rest: self.floats()?,
        })
    }

    pub fn state(&mut self) -> Result<StateData, String> {
        Ok(StateData {
            positions: self.vecs()?,
            prev_positions: self.vecs()?,
            inv_masses: self.floats()?,
            centroid: self.vec()?,
            rotation: self.f64()?,
            aabb: self.rect()?,
        })
    }

    /// Contact points.
    pub fn contacts(&mut self) -> Result<Vec<Vec2>, String> {
        self.vecs()
    }
}
