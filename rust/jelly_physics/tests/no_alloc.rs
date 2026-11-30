//! A step must not touch the heap. This binary holds a single test so that no other
//! thread allocates while it counts.

mod common;

use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering};

use common::*;

struct Counting;

static ALLOCATIONS: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        System.alloc(layout)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        System.realloc(ptr, layout, new_size)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

#[test]
fn stepping_a_dragged_pile_does_not_allocate() {
    let mut world = pile(16);
    steps(&mut world, 120);
    let id = world.ids()[0];
    let start = world.bodies()[0].centroid();
    assert!(world.grab_begin(id, start));
    // One non-finite body exercises the rebuild path once before counting.
    world.step(DT);
    let before = ALLOCATIONS.load(Ordering::Relaxed);
    for tick in 0..300 {
        world.grab_mut().target = pointer_goal(start, tick);
        world.step(DT);
    }
    let after = ALLOCATIONS.load(Ordering::Relaxed);
    assert_eq!(after - before, 0);
}
