//! Optional per-phase timing. With [`NoProbe`] the calls compile to nothing.

use std::time::Instant;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Integrate,
    BoundsResponse,
    Smoothing,
    Edges,
    Area,
    Grab,
    ProjectIterations,
    UpdateBounds,
    PairPass,
    EdgeSkin,
    Recovery,
    ProjectContacts,
    Finalize,
}

impl Phase {
    pub const COUNT: usize = 13;
    pub const ALL: [Phase; Phase::COUNT] = [
        Phase::Integrate,
        Phase::BoundsResponse,
        Phase::Smoothing,
        Phase::Edges,
        Phase::Area,
        Phase::Grab,
        Phase::ProjectIterations,
        Phase::UpdateBounds,
        Phase::PairPass,
        Phase::EdgeSkin,
        Phase::Recovery,
        Phase::ProjectContacts,
        Phase::Finalize,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Phase::Integrate => "integrate",
            Phase::BoundsResponse => "bounds response",
            Phase::Smoothing => "bending + shape",
            Phase::Edges => "edges",
            Phase::Area => "area",
            Phase::Grab => "grab",
            Phase::ProjectIterations => "projection (iterations)",
            Phase::UpdateBounds => "update bounds",
            Phase::PairPass => "pair pass",
            Phase::EdgeSkin => "edge skin",
            Phase::Recovery => "penetration recovery",
            Phase::ProjectContacts => "projection (contacts)",
            Phase::Finalize => "finite check + derived",
        }
    }
}

pub trait Probe {
    fn enter(&mut self);
    /// Attributes the time since the matching `enter` to `phase`.
    fn leave(&mut self, phase: Phase);
}

pub struct NoProbe;

impl Probe for NoProbe {
    #[inline(always)]
    fn enter(&mut self) {}
    #[inline(always)]
    fn leave(&mut self, _phase: Phase) {}
}

/// Accumulates nanoseconds per phase. Reading the clock costs time that is included
/// in the phases, so compare totals with an unprobed run.
pub struct TimingProbe {
    pub nanos: [u64; Phase::COUNT],
    started: Instant,
}

impl TimingProbe {
    pub fn new() -> TimingProbe {
        TimingProbe {
            nanos: [0; Phase::COUNT],
            started: Instant::now(),
        }
    }

    pub fn reset(&mut self) {
        self.nanos = [0; Phase::COUNT];
    }
}

impl Default for TimingProbe {
    fn default() -> TimingProbe {
        TimingProbe::new()
    }
}

impl Probe for TimingProbe {
    #[inline]
    fn enter(&mut self) {
        self.started = Instant::now();
    }

    #[inline]
    fn leave(&mut self, phase: Phase) {
        self.nanos[phase as usize] += self.started.elapsed().as_nanos() as u64;
    }
}
