package game

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "../renderer"

Enemy_Kind :: enum {
	Chaser,
	Shooter,
	Tank,
	Boss,
}

Enemy :: struct {
	kind:     Enemy_Kind,
	pos, vel: Vec2,
	hp:       f32,
	max_hp:   f32,
	radius:   f32,
	fire_cd:  f32,
	flash:    f32,
	strafe:   f32,
	attack:   int,
}

Enemy_Stats :: struct {
	color:          Color,
	hp:             f32,
	radius:         f32,
	score:          int,
	contact_damage: f32,
	drop_chance:    f32,
	knockback:      f32,
}

@(rodata)
ENEMY_STATS := [Enemy_Kind]Enemy_Stats{
	.Chaser  = {color = COL_CHASER,  hp = 2,  radius = 13, score = 10, contact_damage = 12, drop_chance = 0.06, knockback = 120},
	.Shooter = {color = COL_SHOOTER, hp = 4,  radius = 16, score = 25, contact_damage = 10, drop_chance = 0.06, knockback = 120},
	.Tank    = {color = COL_TANK,    hp = 16, radius = 30, score = 75, contact_damage = 25, drop_chance = 0.5,  knockback = 20},
	.Boss    = {color = COL_BOSS,    hp = 350, radius = 56, score = 1000, contact_damage = 30, drop_chance = 0, knockback = 0},
}

make_enemy :: proc(g: ^Game, kind: Enemy_Kind, pos: Vec2) -> Enemy {
	stats := ENEMY_STATS[kind]
	e := Enemy{
		kind   = kind,
		pos    = pos,
		hp     = stats.hp,
		radius = stats.radius,
		strafe = 1 if rand.float32() < 0.5 else -1,
	}
	switch kind {
	case .Chaser:
	case .Shooter:
		e.fire_cd = rand.float32_range(0.8, 1.8)
	case .Tank:
		e.hp += f32(g.threat)
		e.fire_cd = 2.0
	case .Boss:
		e.fire_cd = 1.5
	}
	e.hp *= floor_hp_mult(g.floor)
	e.max_hp = e.hp
	return e
}

enemies_update :: proc(g: ^Game, dt: f32) {
	p := &g.player
	for &e in g.enemies {
		to_p := p.pos - e.pos
		dist := linalg.length(to_p)
		dir := safe_norm(to_p)
		desired: Vec2

		switch e.kind {
		case .Chaser:
			desired = dir * min(150 + f32(g.threat) * 6, 300)
		case .Shooter:
			perp := Vec2{-dir.y, dir.x} * e.strafe
			if dist > 380 {
				desired = dir * 130
			} else if dist < 260 {
				desired = -dir * 130
			} else {
				desired = perp * 110
			}
			e.fire_cd -= dt
			if e.fire_cd <= 0 && !g.over {
				e.fire_cd = rand.float32_range(1.3, 2.0)
				fire_enemy_bullet(g, e.pos + dir * e.radius, dir * 330, COL_SHOOTER)
			}
		case .Tank:
			desired = dir * 60
			e.fire_cd -= dt
			if e.fire_cd <= 0 && !g.over {
				e.fire_cd = 3.0
				n := 10
				off := rand.float32_range(0, math.TAU)
				for k in 0 ..< n {
					a := off + f32(k) / f32(n) * math.TAU
					d := Vec2{math.cos(a), math.sin(a)}
					fire_enemy_bullet(g, e.pos + d * e.radius, d * 220, COL_TANK)
				}
			}
		case .Boss:
			// Orbiting at mid range leaves the player space to read and dodge each pattern.
			perp := Vec2{-dir.y, dir.x} * e.strafe
			desired = perp * 90 + dir * clamp(dist - 320, -200, 200) * 0.5
			e.fire_cd -= dt
			if e.fire_cd <= 0 && !g.over {
				enraged := e.hp < e.max_hp * 0.5
				boss_attack(g, &e, dir, enraged)
				e.attack += 1
				e.fire_cd = 1.1 if enraged else 1.6
			}
		}
		if g.over do desired = -dir * 80

		e.vel = linalg.lerp(e.vel, desired, smooth(4, dt))
		e.pos = level_move(&g.level, e.pos, e.pos + e.vel * dt, e.radius)
		e.flash -= dt

		if !g.over && dist < e.radius + 14 {
			damage_player(g, ENEMY_STATS[e.kind].contact_damage * floor_damage_mult(g.floor))
			e.vel = -dir * 400
		}
	}
}

boss_attack :: proc(g: ^Game, e: ^Enemy, dir: Vec2, enraged: bool) {
	switch e.attack % 3 {
	case 0:
		n := 24 if enraged else 16
		off := rand.float32_range(0, math.TAU)
		for k in 0 ..< n {
			a := off + f32(k) / f32(n) * math.TAU
			d := Vec2{math.cos(a), math.sin(a)}
			fire_enemy_bullet(g, e.pos + d * e.radius, d * 200, COL_BOSS)
		}
	case 1:
		n := 7 if enraged else 5
		base := math.atan2(dir.y, dir.x)
		for k in 0 ..< n {
			a := base + (f32(k) - f32(n - 1) * 0.5) * 0.18
			d := Vec2{math.cos(a), math.sin(a)}
			fire_enemy_bullet(g, e.pos + d * e.radius, d * 360, COL_BOSS)
		}
	case 2:
		// Capped so a long fight cannot flood the room with minions.
		if len(g.enemies) + len(g.spawns) > 12 do return
		for _ in 0 ..< (4 if enraged else 3) {
			target := e.pos + rand_dir() * rand.float32_range(120, 220)
			queue_spawn(g, .Chaser, level_move(&g.level, e.pos, target, ENEMY_STATS[.Chaser].radius))
		}
	}
}

// Keeps enemies from stacking into one blob.
enemies_separate :: proc(g: ^Game) {
	for i in 0 ..< len(g.enemies) {
		for j in i + 1 ..< len(g.enemies) {
			a, b := &g.enemies[i], &g.enemies[j]
			d := b.pos - a.pos
			l := linalg.length(d)
			min_d := a.radius + b.radius
			if l < min_d && l > 1e-4 {
				push := d / l * (min_d - l) * 0.5
				a.pos -= push
				b.pos += push
			}
		}
	}
}

hit_enemy :: proc(g: ^Game, idx: int, damage: f32, hit_pos, hit_dir: Vec2) {
	e := &g.enemies[idx]
	stats := ENEMY_STATS[e.kind]
	e.hp -= damage
	e.flash = 0.06
	e.vel += hit_dir * stats.knockback
	burst(g, hit_pos, stats.color, 4, 200, 3)
	if e.hp <= 0 do kill_enemy(g, idx)
}

kill_enemy :: proc(g: ^Game, idx: int) {
	e := g.enemies[idx]
	stats := ENEMY_STATS[e.kind]
	g.score += stats.score
	burst(g, e.pos, stats.color, int(e.radius * 2), e.radius * 18, 5)
	burst(g, e.pos, COL_WHITE, 6, 300, 3)
	add_shake(g, 12 if e.kind == .Tank else 3)
	if siphon := g.player.upgrades[.Siphon]; siphon > 0 && !g.over {
		g.player.hp = min(g.player.hp + f32(siphon), player_max_hp(g.player))
	}
	if rand.float32() < stats.drop_chance do drop_pickup(g, e.pos)
	unordered_remove(&g.enemies, idx)
	if e.kind == .Boss do boss_defeated(g, e.pos)
}

floor_hp_mult :: proc(floor: int) -> f32 {
	return 1 + FLOOR_HP_SCALE * f32(floor - 1)
}

floor_damage_mult :: proc(floor: int) -> f32 {
	return 1 + FLOOR_DAMAGE_SCALE * f32(floor - 1)
}

enemies_draw :: proc(g: ^Game) {
	for e in g.enemies {
		col := ENEMY_STATS[e.kind].color
		body := COL_WHITE if e.flash > 0 else col
		renderer.push(.Glow, e.pos, Vec2{e.radius, e.radius} * 5, with_alpha(col, 0.35))
		switch e.kind {
		case .Chaser:
			renderer.push(.Box, e.pos, Vec2{e.radius, e.radius} * 1.5, body, g.time * 5)
		case .Shooter:
			renderer.push_dir(.Ship, e.pos, Vec2{e.radius * 2.2, e.radius * 1.8}, body, g.player.pos - e.pos)
		case .Tank:
			renderer.push(.Ring, e.pos, Vec2{e.radius, e.radius} * 2.2, body)
			renderer.push(.Box, e.pos, Vec2{e.radius, e.radius}, body, -g.time * 2)
		case .Boss:
			r := Vec2{e.radius, e.radius}
			renderer.push(.Ring, e.pos, r * 2.6, body)
			renderer.push(.Ring, e.pos, r * 1.7, body)
			renderer.push(.Box, e.pos, r * 1.1, body, g.time * 1.5)
			renderer.push(.Box, e.pos, r * 1.1, body, g.time * 1.5 + math.PI / 4)
			renderer.push(.Circle, e.pos, r * 0.5, COL_WHITE)
		}
	}
}
