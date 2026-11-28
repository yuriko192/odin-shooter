package game

import "core:math/linalg"
import "../renderer"

Bullet :: struct {
	pos, vel: Vec2,
	life:     f32,
	radius:   f32,
	damage:   f32,
	friendly: bool,
	color:    Color,
}

fire_player_bullet :: proc(g: ^Game, pos, vel: Vec2, damage: f32) {
	append(&g.bullets, Bullet{pos = pos, vel = vel, life = 1.2, radius = 5, damage = damage, friendly = true, color = COL_BULLET})
}

fire_enemy_bullet :: proc(g: ^Game, pos, vel: Vec2, color: Color) {
	append(&g.bullets, Bullet{pos = pos, vel = vel, life = 4, radius = 7, damage = 10 * floor_damage_mult(g.floor), color = color})
}

bullets_update :: proc(g: ^Game, dt: f32) {
	p := &g.player
	bullet_loop: for i := len(g.bullets) - 1; i >= 0; i -= 1 {
		b := &g.bullets[i]
		b.pos += b.vel * dt
		b.life -= dt
		if b.life <= 0 || !level_point_open(&g.level, b.pos) {
			burst(g, b.pos, b.color, 3, 120, 3)
			unordered_remove(&g.bullets, i)
			continue
		}
		if b.friendly {
			for j := len(g.enemies) - 1; j >= 0; j -= 1 {
				e := &g.enemies[j]
				if linalg.length(e.pos - b.pos) < e.radius + b.radius {
					hit_enemy(g, j, b.damage, b.pos, safe_norm(b.vel))
					unordered_remove(&g.bullets, i)
					continue bullet_loop
				}
			}
		} else if !g.over && linalg.length(p.pos - b.pos) < 12 + b.radius {
			damage_player(g, b.damage)
			unordered_remove(&g.bullets, i)
		}
	}
}

bullets_draw :: proc(g: ^Game, friendly: bool) {
	for b in g.bullets {
		if b.friendly != friendly do continue
		if friendly {
			renderer.push(.Glow, b.pos, {36, 36}, with_alpha(b.color, 0.4))
			renderer.push_dir(.Box, b.pos, {20, 5}, b.color, b.vel)
		} else {
			renderer.push(.Glow, b.pos, {40, 40}, with_alpha(b.color, 0.6))
			renderer.push(.Circle, b.pos, {b.radius, b.radius} * 2, b.color)
			renderer.push(.Circle, b.pos, {b.radius, b.radius}, COL_WHITE)
		}
	}
}
