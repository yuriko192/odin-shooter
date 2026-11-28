package game

import "../renderer"
import "core:fmt"
import "core:math/linalg"

hud_draw :: proc(g: ^Game) {
	p := g.player
	screen := g.half * 2

	renderer.draw_text("HP", {20, 20}, 3, COL_WHITE)
	hp := p.hp / player_max_hp(p)
	hp_col := linalg.lerp(Color{1, 0.2, 0.2, 1}, COL_HEAL, hp)
	renderer.rect_screen({60, 20}, {204, 21}, {0.1, 0.1, 0.15, 0.85})
	renderer.rect_screen({62, 22}, {200 * hp, 17}, hp_col)

	renderer.draw_text("DASH", {20, 52}, 2, COL_UI_DIM)
	dash := clamp(1 - p.dash_cd / player_dash_cooldown(p), 0, 1)
	dash_col := COL_PLAYER if dash >= 1 else Color{0.3, 0.4, 0.6, 1}
	renderer.rect_screen({72, 52}, {120, 14}, {0.1, 0.1, 0.15, 0.85})
	renderer.rect_screen({74, 54}, {116 * dash, 10}, dash_col)

	score := fmt.tprintf("SCORE %d", g.score)
	renderer.draw_text(score, {screen.x - 20 - renderer.text_width(score, 3), 20}, 3, COL_WHITE)
	best := fmt.tprintf("BEST %d", max(g.best, g.score))
	renderer.draw_text(best, {screen.x - 20 - renderer.text_width(best, 2), 52}, 2, COL_UI_DIM)

	cleared, total := rooms_progress(&g.level)
	rooms := fmt.tprintf("FLOOR %d   ROOMS %d/%d", g.floor, cleared, total)
	renderer.draw_text_centered(rooms, {g.half.x, 20}, 3, COL_UI_DIM)

	minimap_draw(g, {screen.x - 20, 84})
	boss_bar_draw(g)

	if g.banner_t > 0 && !g.over && !g.upgrade.active {
		a := min(g.banner_t, 1)
		renderer.draw_text_centered(
			g.banner,
			{g.half.x, g.half.y - 140},
			8,
			with_alpha(g.banner_col, a),
		)
	}

	if g.over {
		renderer.rect_screen({0, 0}, screen, {0, 0, 0, 0.55})
		renderer.draw_text_centered("GAME OVER", {g.half.x, g.half.y - 80}, 10, COL_CHASER)
		renderer.draw_text_centered(
			fmt.tprintf("SCORE %d   FLOOR %d", g.score, g.floor),
			{g.half.x, g.half.y + 20},
			4,
			COL_WHITE,
		)
		renderer.draw_text_centered("PRESS R TO RETRY", {g.half.x, g.half.y + 70}, 3, COL_UI_DIM)
	}

	if g.retry_t > 0 && !g.over && !g.paused {
		a := min(g.retry_t / 0.3, 1)
		renderer.draw_text_centered(
			"PRESS R AGAIN TO RETRY",
			{g.half.x, g.half.y + 120},
			3,
			with_alpha(COL_SHOOTER, a),
		)
	}

	in_start := g.level.rooms[g.level.current].kind == .Start
	if in_start && g.floor == 1 && cleared == 0 && !g.over && !g.paused {
		controls := "WASD MOVE   MOUSE AIM   CLICK SHOOT   SPACE DASH   ESC PAUSE"
		renderer.draw_text_centered(
			controls,
			{g.half.x, screen.y - 50},
			2,
			with_alpha(COL_UI_DIM, 0.8),
		)
	}

	if g.upgrade.active do upgrade_draw(g)
	if g.paused do menu_draw(g)
}

rooms_progress :: proc(lv: ^Level) -> (cleared, total: int) {
	for room in lv.rooms {
		if room.kind == .Start do continue
		total += 1
		if room.state == .Cleared do cleared += 1
	}
	return
}

// Shows visited rooms plus their door neighbors, so unexplored exits are visible but the rest of the map is not.
minimap_draw :: proc(g: ^Game, top_right: Vec2) {
	lv := &g.level
	cell := Vec2{20, 13}
	gap: f32 = 6
	step := cell + Vec2{gap, gap}
	size := step * GRID_SIZE - Vec2{gap, gap}
	origin := top_right - Vec2{size.x, 0}
	renderer.rect_screen(origin - Vec2{6, 6}, size + Vec2{12, 12}, {0.02, 0.03, 0.08, 0.6})

	link_col := Color{0.4, 0.5, 0.7, 0.7}
	for room, i in lv.rooms {
		if !room_known(lv, room) do continue
		p := origin + Vec2{f32(room.cell.x), f32(room.cell.y)} * step
		col := Color{0.4, 0.45, 0.6, 0.5}
		if room.visited do col = with_alpha(COL_PLAYER, 0.55)
		if room.kind == .Boss do col = with_alpha(COL_BOSS, 1 if room.visited else 0.7)
		if i == lv.current do col = COL_WHITE
		renderer.rect_screen(p, cell, col)

		// Only east and south links are drawn so each door is drawn once.
		if room.doors[.East] &&
		   room_known(lv, lv.rooms[room_at(lv, room.cell + DIR_STEP[.East])]) {
			renderer.rect_screen(p + Vec2{cell.x, cell.y * 0.5 - 1.5}, {gap, 3}, link_col)
		}
		if room.doors[.South] &&
		   room_known(lv, lv.rooms[room_at(lv, room.cell + DIR_STEP[.South])]) {
			renderer.rect_screen(p + Vec2{cell.x * 0.5 - 1.5, cell.y}, {3, gap}, link_col)
		}
	}
}

room_known :: proc(lv: ^Level, room: Room) -> bool {
	if room.visited do return true
	for d in Dir {
		if !room.doors[d] do continue
		if n := room_at(lv, room.cell + DIR_STEP[d]); n >= 0 && lv.rooms[n].visited do return true
	}
	return false
}

boss_bar_draw :: proc(g: ^Game) {
	for e in g.enemies {
		if e.kind != .Boss do continue
		w: f32 = 500
		pos := Vec2{g.half.x - w * 0.5, g.half.y * 2 - 50}
		renderer.draw_text_centered("BOSS", {g.half.x, pos.y - 30}, 2, COL_BOSS)
		renderer.rect_screen(pos - Vec2{2, 2}, {w + 4, 18}, {0.1, 0.1, 0.15, 0.85})
		renderer.rect_screen(pos, {w * e.hp / e.max_hp, 14}, COL_BOSS)
		return
	}
}
