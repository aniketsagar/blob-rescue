//! Global area ("pressure") constraint (`area_constraint.gd`).
//!
//! `C = A - A_target`, `A = 1/2 sum(x_i y_{i+1} - x_{i+1} y_i)`, with gradient
//! `dA/dx_i = (y_{i+1} - y_{i-1}) / 2`, `dA/dy_i = (x_{i-1} - x_{i+1}) / 2`.
//! PBD step: `s = -k C / sum(w_i |grad_i|^2)`, `dp_i = s w_i grad_i`. Gradients are
//! all computed from the positions before any is moved.

use crate::body::Body;
use crate::math::Vec2;

pub fn solve_area(body: &mut Body, k: f64, pressure: f64) {
    if k <= 0.0 {
        return;
    }
    let n = body.positions.len();
    if n == 0 {
        return;
    }
    let pos = &mut body.positions[..n];
    let inv = &body.inv_masses[..n];
    let grads = &mut body.gradients[..n];

    let mut twice_area = 0.0;
    let mut denominator = 0.0;
    let mut prev = pos[n - 1];
    let mut cur = pos[0];
    for i in 0..n {
        let next = pos[if i + 1 < n { i + 1 } else { 0 }];
        twice_area += prev.xd() * cur.yd() - cur.xd() * prev.yd();
        let gradient = Vec2::from_f64(next.yd() - prev.yd(), prev.xd() - next.xd()).scaled(0.5);
        grads[i] = gradient;
        denominator += f64::from(inv[i]) * f64::from(gradient.length_squared());
        prev = cur;
        cur = next;
    }
    if denominator < 1e-9 {
        return;
    }
    let error = twice_area * 0.5 - body.rest_area * pressure;
    let s = -k * error / denominator;
    for i in 0..n {
        pos[i] += grads[i].scaled(s * f64::from(inv[i]));
    }
}
