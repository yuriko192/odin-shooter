package game

import "core:math"
import "core:math/linalg"
import "core:math/rand"

rand_dir :: proc() -> Vec2 {
	a := rand.float32_range(0, math.TAU)
	return {math.cos(a), math.sin(a)}
}

safe_norm :: proc(v: Vec2) -> Vec2 {
	l := linalg.length(v)
	return v / l if l > 1e-5 else {}
}

rotate :: proc(v: Vec2, angle: f32) -> Vec2 {
	c, s := math.cos(angle), math.sin(angle)
	return {v.x * c - v.y * s, v.x * s + v.y * c}
}

with_alpha :: proc(c: Color, a: f32) -> Color {
	return {c.r, c.g, c.b, a}
}

// Frame-rate independent exponential smoothing factor.
smooth :: proc(rate, dt: f32) -> f32 {
	return 1 - math.exp(-dt * rate)
}
