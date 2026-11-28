package game

import "core:math"
import "core:math/linalg"
import "../renderer"

Pickup :: struct {
	pos:  Vec2,
	life: f32,
}

drop_pickup :: proc(g: ^Game, pos: Vec2) {
	append(&g.pickups, Pickup{pos = pos, life = PICKUP_LIFETIME})
}

pickups_update :: proc(g: ^Game, dt: f32) {
	p := &g.player
	for i := len(g.pickups) - 1; i >= 0; i -= 1 {
		pk := &g.pickups[i]
		pk.life -= dt
		if !g.over && linalg.length(pk.pos - p.pos) < 30 {
			p.hp = min(p.hp + HEAL_AMOUNT, player_max_hp(p^))
			burst(g, pk.pos, COL_HEAL, 20, 250)
			unordered_remove(&g.pickups, i)
		} else if pk.life <= 0 {
			unordered_remove(&g.pickups, i)
		}
	}
}

pickups_draw :: proc(g: ^Game) {
	for pk in g.pickups {
		// Blink during the last seconds to warn the player it is about to expire.
		if pk.life < 3 && math.mod(pk.life, 0.25) < 0.12 do continue
		pulse := 1 + 0.15 * math.sin(g.time * 6)
		renderer.push(.Glow, pk.pos, Vec2{60, 60} * pulse, with_alpha(COL_HEAL, 0.5))
		renderer.push(.Box, pk.pos, {22, 7}, COL_HEAL)
		renderer.push(.Box, pk.pos, {7, 22}, COL_HEAL)
	}
}
