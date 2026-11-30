//! GDExtension entry point. The simulation lives in the `jelly_physics` crate; this
//! library only converts types and checks arguments.

mod adapter;

use godot::prelude::*;

struct JellyPhysicsExtension;

// SAFETY: required by the binding to declare the library entry point
// (`gdext_rust_init`); the implementation adds no unsafe behaviour of its own.
#[gdextension]
unsafe impl ExtensionLibrary for JellyPhysicsExtension {}
