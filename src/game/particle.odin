package game

import "core:math"
import "core:math/rand"
import "../renderer"

Particle :: struct {
	pos, vel: Vec2,
	life:     f32,
	max_life: f32,
	size:     f32,
	color:    Color,
}

spawn_particle :: proc(g: ^Game, p: Particle) -> bool {
	if len(g.particles) >= MAX_PARTICLES do return false
	append(&g.particles, p)
	return true
}

burst :: proc(g: ^Game, pos: Vec2, color: Color, count: int, speed: f32, size: f32 = 4) {
	for _ in 0 ..< count {
		life := rand.float32_range(0.3, 0.8)
		ok := spawn_particle(g, Particle{
			pos      = pos,
			vel      = rand_dir() * rand.float32_range(0.2, 1.0) * speed,
			life     = life,
			max_life = life,
			size     = size * rand.float32_range(0.6, 1.4),
			color    = color,
		})
		if !ok do return
	}
}

particles_update :: proc(g: ^Game, dt: f32) {
	drag := math.exp(-dt * 3)
	for i := len(g.particles) - 1; i >= 0; i -= 1 {
		pt := &g.particles[i]
		pt.life -= dt
		if pt.life <= 0 {
			unordered_remove(&g.particles, i)
			continue
		}
		pt.pos += pt.vel * dt
		pt.vel *= drag
	}
}

particles_draw :: proc(g: ^Game) {
	for pt in g.particles {
		k := pt.life / pt.max_life
		renderer.push(.Glow, pt.pos, Vec2{pt.size, pt.size} * 3, with_alpha(pt.color, k * 0.9))
	}
}
