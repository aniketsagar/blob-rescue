//! The parts of Godot 4.7.2's math that the solver depends on.
//!
//! Parity with the GDScript solver depends on matching its numeric types exactly:
//!
//! * `Vector2` components are 32-bit floats and vector operations are 32-bit.
//! * `Vector2 * float` first narrows the 64-bit scalar to 32 bits ([`Vec2::scaled`]).
//! * GDScript scalar arithmetic, including arithmetic on components read out of a
//!   vector, is 64-bit.
//! * `minf`, `maxf` and `clampf` are plain ternaries, which differ from
//!   `f64::min`/`max`/`clamp` for NaN input (and `clamp` panics if min > max).
//!
//! Sources: `core/math/vector2.{h,cpp}`, `core/math/rect2.h`, `core/typedefs.h`.

use std::ops::{Add, AddAssign, Neg, Sub, SubAssign};

/// GDScript `minf`.
#[inline]
pub fn minf(a: f64, b: f64) -> f64 {
    if a < b {
        a
    } else {
        b
    }
}

/// GDScript `maxf`.
#[inline]
pub fn maxf(a: f64, b: f64) -> f64 {
    if a > b {
        a
    } else {
        b
    }
}

/// GDScript `clampf`.
#[inline]
pub fn clampf(x: f64, min: f64, max: f64) -> f64 {
    if x < min {
        min
    } else if x > max {
        max
    } else {
        x
    }
}

/// Godot `Vector2` with 32-bit components.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(C)]
pub struct Vec2 {
    pub x: f32,
    pub y: f32,
}

impl Vec2 {
    pub const ZERO: Vec2 = Vec2::new(0.0, 0.0);
    /// Screen coordinates: y points down.
    pub const UP: Vec2 = Vec2::new(0.0, -1.0);
    pub const LEFT: Vec2 = Vec2::new(-1.0, 0.0);
    pub const RIGHT: Vec2 = Vec2::new(1.0, 0.0);

    #[inline]
    pub const fn new(x: f32, y: f32) -> Vec2 {
        Vec2 { x, y }
    }

    /// GDScript `Vector2(x, y)` with 64-bit arguments.
    #[inline]
    pub fn from_f64(x: f64, y: f64) -> Vec2 {
        Vec2::new(x as f32, y as f32)
    }

    /// The x component as GDScript reads it.
    #[inline]
    pub fn xd(self) -> f64 {
        f64::from(self.x)
    }

    /// The y component as GDScript reads it.
    #[inline]
    pub fn yd(self) -> f64 {
        f64::from(self.y)
    }

    /// `Vector2 * float`.
    #[inline]
    pub fn scaled(self, s: f64) -> Vec2 {
        let s = s as f32;
        Vec2::new(self.x * s, self.y * s)
    }

    /// `Vector2 / float`.
    #[inline]
    pub fn divided(self, s: f64) -> Vec2 {
        let s = s as f32;
        Vec2::new(self.x / s, self.y / s)
    }

    #[inline]
    pub fn dot(self, o: Vec2) -> f32 {
        self.x * o.x + self.y * o.y
    }

    #[inline]
    pub fn length_squared(self) -> f32 {
        self.x * self.x + self.y * self.y
    }

    #[inline]
    pub fn length(self) -> f32 {
        self.length_squared().sqrt()
    }

    #[inline]
    pub fn distance_squared_to(self, o: Vec2) -> f32 {
        (self.x - o.x) * (self.x - o.x) + (self.y - o.y) * (self.y - o.y)
    }

    #[inline]
    pub fn distance_to(self, o: Vec2) -> f32 {
        self.distance_squared_to(o).sqrt()
    }

    /// Returns zero for a non-finite or zero-length vector.
    #[inline]
    pub fn normalized(self) -> Vec2 {
        if !self.is_finite() {
            return Vec2::ZERO;
        }
        let l = self.length_squared();
        if l == 0.0 {
            Vec2::ZERO
        } else {
            let l = l.sqrt();
            Vec2::new(self.x / l, self.y / l)
        }
    }

    /// Component-wise minimum (`MIN(a, b)` is `a < b ? a : b`).
    #[inline]
    pub fn min(self, o: Vec2) -> Vec2 {
        Vec2::new(
            if self.x < o.x { self.x } else { o.x },
            if self.y < o.y { self.y } else { o.y },
        )
    }

    /// Component-wise maximum.
    #[inline]
    pub fn max(self, o: Vec2) -> Vec2 {
        Vec2::new(
            if self.x > o.x { self.x } else { o.x },
            if self.y > o.y { self.y } else { o.y },
        )
    }

    #[inline]
    pub fn is_finite(self) -> bool {
        self.x.is_finite() && self.y.is_finite()
    }
}

impl Add for Vec2 {
    type Output = Vec2;
    #[inline]
    fn add(self, o: Vec2) -> Vec2 {
        Vec2::new(self.x + o.x, self.y + o.y)
    }
}

impl Sub for Vec2 {
    type Output = Vec2;
    #[inline]
    fn sub(self, o: Vec2) -> Vec2 {
        Vec2::new(self.x - o.x, self.y - o.y)
    }
}

impl Neg for Vec2 {
    type Output = Vec2;
    #[inline]
    fn neg(self) -> Vec2 {
        Vec2::new(-self.x, -self.y)
    }
}

impl AddAssign for Vec2 {
    #[inline]
    fn add_assign(&mut self, o: Vec2) {
        *self = *self + o;
    }
}

impl SubAssign for Vec2 {
    #[inline]
    fn sub_assign(&mut self, o: Vec2) {
        *self = *self - o;
    }
}

/// Godot `Rect2`.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
#[repr(C)]
pub struct Rect2 {
    pub position: Vec2,
    pub size: Vec2,
}

impl Rect2 {
    #[inline]
    pub const fn new(position: Vec2, size: Vec2) -> Rect2 {
        Rect2 { position, size }
    }

    #[inline]
    pub fn end(self) -> Vec2 {
        self.position + self.size
    }

    #[inline]
    pub fn center(self) -> Vec2 {
        self.position + Vec2::new(self.size.x * 0.5, self.size.y * 0.5)
    }

    /// Overlap test excluding shared borders.
    #[inline]
    pub fn intersects(self, o: Rect2) -> bool {
        if self.position.x >= o.position.x + o.size.x {
            return false;
        }
        if self.position.x + self.size.x <= o.position.x {
            return false;
        }
        if self.position.y >= o.position.y + o.size.y {
            return false;
        }
        if self.position.y + self.size.y <= o.position.y {
            return false;
        }
        true
    }

    /// Note: returns true for NaN coordinates, as Godot does.
    #[inline]
    pub fn has_point(self, p: Vec2) -> bool {
        if p.x < self.position.x {
            return false;
        }
        if p.y < self.position.y {
            return false;
        }
        if p.x >= self.position.x + self.size.x {
            return false;
        }
        if p.y >= self.position.y + self.size.y {
            return false;
        }
        true
    }

    #[inline]
    pub fn grow(self, amount: f64) -> Rect2 {
        let a = amount as f32;
        Rect2::new(
            Vec2::new(self.position.x - a, self.position.y - a),
            Vec2::new(self.size.x + a * 2.0, self.size.y + a * 2.0),
        )
    }
}
