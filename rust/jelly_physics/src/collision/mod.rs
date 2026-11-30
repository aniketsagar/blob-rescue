//! Jelly-vs-jelly collisions (`collision_solver.gd`).
//!
//! Per substep, in this order:
//! 1. [`solve_body_pair`] for every pair: particle circle contacts, which also lists
//!    edge-skin candidates;
//! 2. [`resolve_shell_contacts`]: pushes listed particles away from nearby edges;
//! 3. [`recover_embedded`] in both directions for every pair: moves particles that
//!    are inside another outline back out.
//!
//! Contacts are order dependent: bodies are processed in world order and particles
//! in ring order, as in the reference solver.

mod buffers;
mod pair;
pub mod polygon;
mod recovery;
mod shell;

pub use buffers::{ContactBuffer, ShellBuffer, ShellCandidate, CONTACT_CAPACITY, SHELL_CAPACITY};
pub use pair::{solve_body_pair, ShellGate};
pub use recovery::recover_embedded;
pub use shell::{resolve_shell_contacts, SHELL_EDGE_WINDOW};
