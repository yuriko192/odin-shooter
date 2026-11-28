package game

import "../renderer"
import "core:math/linalg"
import "core:math/rand"

Spawn :: struct {
	pos:  Vec2,
	t:    f32,
	kind: Enemy_Kind,
}

encounter_update :: proc(g: ^Game, dt: f32) {
	lv := &g.level
	if idx := room_at(lv, cell_of(g.player.pos)); idx >= 0 {
		room := &lv.rooms[idx]
		if rect_holds(room_rect(room^), g.player.pos) do lv.current = idx
		// The inset keeps the player clear of the doorway so sealing never traps them in the corridor.
		if room.state == .Unvisited &&
		   rect_holds(rect_inset(room_rect(room^), ENTER_INSET), g.player.pos) {
			enter_room(g, idx)
		}
	}

	if lv.active < 0 do return
	room := &lv.rooms[lv.active]
	if lv.to_spawn > 0 {
		lv.spawn_cd -= dt
		if lv.spawn_cd <= 0 {
			queue_spawn(g, pick_kind(g.threat), spawn_point(g, room^))
			lv.to_spawn -= 1
			lv.spawn_cd = max(0.15, 0.9 - f32(g.threat) * 0.06)
		}
	} else if len(g.enemies) == 0 && len(g.spawns) == 0 {
		room.state = .Cleared
		lv.active = -1
		level_rebuild_open(lv)
		if !g.floor_cleared do show_banner(g, "ROOM CLEARED", COL_HEAL)
	}
}

enter_room :: proc(g: ^Game, idx: int) {
	lv := &g.level
	room := &lv.rooms[idx]
	room.visited = true
	room.state = .Active
	lv.active = idx
	lv.to_spawn = 0
	lv.spawn_cd = 0.6
	// Each floor shifts the whole depth curve up, bringing tougher enemy mixes and denser waves.
	g.threat = room.depth + g.floor - 1
	level_rebuild_open(lv)

	if room.kind == .Boss {
		queue_spawn(g, .Boss, room_center(room.cell))
		show_banner(g, "BOSS", COL_BOSS)
	} else {
		lv.to_spawn = 4 + g.threat * 3
	}
}

boss_defeated :: proc(g: ^Game, pos: Vec2) {
	for e in g.enemies do burst(g, e.pos, ENEMY_STATS[e.kind].color, 20, 300)
	clear(&g.enemies)
	clear(&g.spawns)
	// Expired rather than removed: this runs from inside bullets_update's loop, which must not see the array shrink.
	for &b in g.bullets do if !b.friendly do b.life = 0
	g.floor_cleared = true
	g.floor_clear_t = FLOOR_CLEAR_DELAY
	show_banner(g, "FLOOR CLEARED", COL_BOSS)
	g.shake = MAX_SHAKE
	burst(g, pos, COL_BOSS, 200, 800, 7)
	burst(g, pos, COL_WHITE, 60, 500, 4)
}

show_banner :: proc(g: ^Game, text: string, col: Color) {
	g.banner = text
	g.banner_col = col
	g.banner_t = 2.0
}

pick_kind :: proc(depth: int) -> Enemy_Kind {
	roll := rand.float32()
	if depth >= 3 && roll < 0.06 + f32(depth) * 0.02 do return .Tank
	if depth >= 2 && roll < 0.4 do return .Shooter
	return .Chaser
}

spawn_point :: proc(g: ^Game, room: Room) -> Vec2 {
	r := rect_inset(room_rect(room), 80)
	pos: Vec2
	for _ in 0 ..< 16 {
		pos = r.pos + Vec2{rand.float32(), rand.float32()} * r.size
		if linalg.length(pos - g.player.pos) > SPAWN_MIN_DIST do break
	}
	return pos
}

queue_spawn :: proc(g: ^Game, kind: Enemy_Kind, pos: Vec2) {
	append(&g.spawns, Spawn{pos = pos, t = SPAWN_TELEGRAPH, kind = kind})
}

// Spawns are telegraphed before the enemy appears so the player is never hit by surprise.
spawns_update :: proc(g: ^Game, dt: f32) {
	for i := len(g.spawns) - 1; i >= 0; i -= 1 {
		s := &g.spawns[i]
		s.t -= dt
		if s.t <= 0 {
			append(&g.enemies, make_enemy(g, s.kind, s.pos))
			burst(g, s.pos, ENEMY_STATS[s.kind].color, 12, 200)
			unordered_remove(&g.spawns, i)
		}
	}
}

spawns_draw :: proc(g: ^Game) {
	for s in g.spawns {
		col := ENEMY_STATS[s.kind].color
		k := 1 - s.t / SPAWN_TELEGRAPH
		size: f32 = 200 if s.kind == .Boss else 80
		renderer.push(
			.Ring,
			s.pos,
			Vec2{size, size} * (1.2 - k),
			with_alpha(col, 0.3 + 0.7 * k),
			g.time * 4,
		)
	}
}
