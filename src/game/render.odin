package game

import "../renderer"

// Draw order is back to front; there is no depth buffer.
draw :: proc(g: ^Game) {
	level_draw(g)
	pickups_draw(g)
	spawns_draw(g)
	particles_draw(g)
	bullets_draw(g, friendly = false)
	enemies_draw(g)
	bullets_draw(g, friendly = true)
	player_draw(g)
	hud_draw(g)
	crosshair_draw(g)
}

crosshair_draw :: proc(g: ^Game) {
	pos := cursor_world(g, g.cam_render)
	renderer.push(.Ring, pos, {26, 26}, {1, 1, 1, 0.8})
	renderer.push(.Circle, pos, {4, 4}, COL_WHITE)
}
