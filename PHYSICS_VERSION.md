# Physics version

This repository carries a **frozen snapshot** of the soft-body physics (GDScript reference and Rust GDExtension). The canonical physics lives in the **Jelly Physics Sandbox** repository: physics changes are made and validated there first, and copying a new snapshot into this repository needs the owner's explicit approval (whole directories: `scripts/physics/`, `rust/`, `bin/jelly_physics.gdextension`).

| Field | Value |
|---|---|
| Source repository | `soft-body-exp` (the original single repository, kept as the historical source); the same snapshot is the starting point of Jelly Physics Sandbox |
| Source commit | `36096296fbc9a216674e18339c17eedd71403d75` (`3609629`) |
| `core_version()` | `0.1.0` (`CARGO_PKG_VERSION`; it does not change with code edits, so use the tree hashes below) |
| `rust/` tree hash | `56bd2324418e624b2e82fc08f5df24eb5832b889` |
| `scripts/physics/` tree hash | `160c3bffaeef0a1fe2863019ce6d10e633a2674c` |
| `bin/jelly_physics.gdextension` blob hash | `901a8b2316fef24845ea8ce3391e5cec40451713` |
| Last synchronisation | 2026-12-05 (repository split) |
| Local modifications | None |

The built libraries (`bin/windows/`, `bin/android/`) are not in git; build them with `pwsh rust/build.ps1` (add `-Android -NdkHome <ndk>` for the phone).

## Checking for drift

Run from the repository root. Each command prints the current hash; compare it with the table.

```bash
git rev-parse HEAD:rust
git rev-parse HEAD:scripts/physics
git rev-parse HEAD:bin/jelly_physics.gdextension
```

If a hash differs, the physics in this repository was modified locally: that breaks the snapshot rule. Record what changed and why under "Local modifications", and port the change to Jelly Physics Sandbox for validation.
