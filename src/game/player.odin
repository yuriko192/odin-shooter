package game

import "../platform"
import "../renderer"
import "core:math"
import "core:math/linalg"
import "core:math/rand"

Player :: struct {
	pos, vel: Vec2,
	aim:      Vec2,
	hp:       f32,
	fire_cd:  f32,
	dash_cd:  f32,
	dash_t:   f32,
	dash_dir: Vec2,
	invuln:   f32,
	upgrades: [Upgrade_Kind]int,
}

player_update :: proc(g: ^Game, input: platform.Input, mouse_world: Vec2, dt: f32) {
	p := &g.player

	move: Vec2
	if input.down[.W] || input.down[.Up] do move.y -= 1
	if input.down[.S] || input.down[.Down] do move.y += 1
	if input.down[.A] || input.down[.Left] do move.x -= 1
	if input.down[.D] || input.down[.Right] do move.x += 1
	move = safe_norm(move)

	if d := safe_norm(mouse_world - p.pos); d != {} do p.aim = d

	p.dash_cd -= dt
	p.invuln -= dt
	if (input.pressed[.Space] || input.pressed[.Left_Shift]) && p.dash_cd <= 0 {
		p.dash_t = DASH_TIME
		p.dash_cd = player_dash_cooldown(p^)
		p.dash_dir = move if move != {} else p.aim
	}

	if p.dash_t > 0 {
		p.dash_t -= dt
		p.vel = p.dash_dir * DASH_SPEED
		spawn_particle(
			g,
			Particle{pos = p.pos, life = 0.3, max_life = 0.3, size = 10, color = COL_PLAYER},
		)
	} else {
		p.vel = linalg.lerp(p.vel, move * player_speed(p^), smooth(14, dt))
	}
	p.pos = level_move(&g.level, p.pos, p.pos + p.vel * dt, 16)

	p.fire_cd -= dt
	if input.mouse_left && p.fire_cd <= 0 {
		p.fire_cd = player_fire_interval(p^)
		n := 1 + p.upgrades[.Multishot]
		damage := player_damage(p^)
		if g.god_mode do damage *= GOD_DAMAGE_MULT
		for k in 0 ..< n {
			spread := (f32(k) - f32(n - 1) * 0.5) * MULTISHOT_SPREAD
			d := rotate(p.aim, spread + rand.float32_range(-0.04, 0.04))
			fire_player_bullet(g, p.pos + d * 20, d * PLAYER_BULLET_SPEED, damage)
		}
		add_shake(g, 1.2)
	}
}

damage_player :: proc(g: ^Game, amount: f32) {
	p := &g.player
	if p.invuln > 0 || p.dash_t > 0 || g.over || g.god_mode do return
	p.hp -= amount
	p.invuln = INVULN_TIME
	add_shake(g, 12)
	burst(g, p.pos, COL_PLAYER, 14, 300)
	if p.hp <= 0 {
		p.hp = 0
		g.over = true
		g.best = max(g.best, g.score)
		g.shake = MAX_SHAKE
		burst(g, p.pos, COL_PLAYER, 120, 600, 6)
		burst(g, p.pos, COL_WHITE, 40, 400, 4)
	}
}

player_max_hp :: proc(p: Player) -> f32 {
	return PLAYER_MAX_HP + 25 * f32(p.upgrades[.Max_HP])
}

player_damage :: proc(p: Player) -> f32 {
	return 1 + 0.3 * f32(p.upgrades[.Damage])
}

player_fire_interval :: proc(p: Player) -> f32 {
	return FIRE_INTERVAL / (1 + 0.15 * f32(p.upgrades[.Fire_Rate]))
}

player_speed :: proc(p: Player) -> f32 {
	return PLAYER_SPEED * (1 + 0.1 * f32(p.upgrades[.Speed]))
}

player_dash_cooldown :: proc(p: Player) -> f32 {
	return DASH_COOLDOWN * math.pow(0.8, f32(p.upgrades[.Dash]))
}

player_draw :: proc(g: ^Game) {
	p := g.player
	if g.over do return
	if p.invuln > 0 && math.mod(p.invuln, 0.12) >= 0.06 do return
	renderer.push(.Glow, p.pos, {90, 90}, with_alpha(COL_PLAYER, 0.45))
	renderer.push_dir(.Ship, p.pos, {34, 26}, COL_PLAYER, p.aim)
	renderer.push(.Circle, p.pos, {8, 8}, COL_WHITE)
}
