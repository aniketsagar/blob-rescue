//! Fixed-capacity buffers, so a step allocates nothing.

use crate::math::Vec2;

pub const CONTACT_CAPACITY: usize = 512;
pub const SHELL_CAPACITY: usize = 256;

/// Contact points kept for debug drawing. Points beyond the capacity are dropped.
#[derive(Clone, Debug)]
pub struct ContactBuffer {
    points: Box<[Vec2; CONTACT_CAPACITY]>,
    count: usize,
}

impl ContactBuffer {
    pub fn new() -> ContactBuffer {
        ContactBuffer {
            points: Box::new([Vec2::ZERO; CONTACT_CAPACITY]),
            count: 0,
        }
    }

    pub fn clear(&mut self) {
        self.count = 0;
    }

    pub fn add(&mut self, point: Vec2) {
        if self.count < CONTACT_CAPACITY {
            self.points[self.count] = point;
            self.count += 1;
        }
    }

    /// The recorded points.
    pub fn points(&self) -> &[Vec2] {
        &self.points[..self.count]
    }
}

impl Default for ContactBuffer {
    fn default() -> ContactBuffer {
        ContactBuffer::new()
    }
}

/// A particle found far inside the contact distance of another body's particle.
/// Bodies are identified by their index in the slice being solved.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ShellCandidate {
    pub own: usize,
    pub index: usize,
    pub other: usize,
    /// The particle of `other` that triggered the candidate.
    pub near: usize,
}

/// Edge-skin candidates of one contact pass. Candidates beyond the capacity are
/// dropped for that pass.
#[derive(Clone, Debug)]
pub struct ShellBuffer {
    entries: Box<[ShellCandidate; SHELL_CAPACITY]>,
    count: usize,
}

impl ShellBuffer {
    pub fn new() -> ShellBuffer {
        ShellBuffer {
            entries: Box::new([ShellCandidate::default(); SHELL_CAPACITY]),
            count: 0,
        }
    }

    pub fn clear(&mut self) {
        self.count = 0;
    }

    pub fn add(&mut self, candidate: ShellCandidate) {
        if self.count < SHELL_CAPACITY {
            self.entries[self.count] = candidate;
            self.count += 1;
        }
    }

    pub fn candidates(&self) -> &[ShellCandidate] {
        &self.entries[..self.count]
    }
}

impl Default for ShellBuffer {
    fn default() -> ShellBuffer {
        ShellBuffer::new()
    }
}
