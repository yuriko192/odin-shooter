package game

import "../platform"
import "core:fmt"

Vec2 :: [2]f32
Color :: [4]f32

Game :: struct {
	player:        Player,
	enemies:       [dynamic]Enemy,
	bullets:       [dynamic]Bullet,
	particles:     [dynamic]Particle,
	pickups:       [dynamic]Pickup,
	spawns:        [dynamic]Spawn,
	cam:           Vec2,
	cam_render:    Vec2,
	// Logical size in screen points; only changes through the settings menu since the window is not resizable.
	window_size:   Vec2,
	half:          Vec2,
	mouse:         Vec2,
	shake:         f32,
	level:         Level,
	score:         int,
	best:          int,
	// Depth of the room being fought in; scales enemy stats.
	threat:        int,
	floor:         int,
	// Set when the boss dies; the upgrade screen opens once floor_done_t runs out.
	floor_cleared: bool,
	floor_clear_t: f32,
	upgrade:       Upgrade_Screen,
	banner:        string,
	// Backs banners with formatted text, which must outlive the per-frame temp allocator.
	banner_buf:    [32]u8,
	banner_col:    Color,
	banner_t:      f32,
	time:          f32,
	over:          bool,
	paused:        bool,
	// Counts down after a first retry press; a second press inside the window restarts.
	retry_t:       f32,
	menu:          Menu,
	console:       Console,
	map_open:      bool,
	// Set by /showmap; deliberately survives retries and new floors until /hidemap.
	map_reveal:    bool,
	// Console cheat; like map_reveal it survives retries until toggled off.
	god_mode:      bool,
}

init :: proc(g: ^Game, window_size: Vec2) {
	g.window_size = window_size
	reset(g)
}

destroy :: proc(g: ^Game) {
	delete(g.enemies)
	delete(g.bullets)
	delete(g.particles)
	delete(g.pickups)
	delete(g.spawns)
	level_destroy(&g.level)
}

reset :: proc(g: ^Game) {
	best := max(g.best, g.score)
	clear(&g.enemies)
	clear(&g.bullets)
	clear(&g.particles)
	clear(&g.pickups)
	clear(&g.spawns)
	g.player = {
		hp  = PLAYER_MAX_HP,
		aim = {1, 0},
	}
	g.cam = {}
	g.shake = 0
	g.score = 0
	g.best = best
	g.threat = 0
	g.floor = 1
	g.floor_cleared = false
	g.upgrade = {}
	g.banner_t = 0
	g.over = false
	level_generate(&g.level)
	g.paused = false
	g.retry_t = 0
	g.map_open = false
}

update :: proc(g: ^Game, input: platform.Input, dt: f32) {
	g.half = g.window_size * 0.5
	g.mouse = input.mouse

	if g.paused {
		menu_update(g, input)
		return
	}
	console_tick(g, dt)
	input := input
	if g.console.open {
		console_update(g, input, dt)
		// The run keeps going, but keys typed into the console must not also move, dash or retry.
		input.down, input.pressed = {}, {}
		input.text_len, input.backspace = 0, 0
	}
	if input.pressed[.Escape] {
		if g.map_open && !g.over {
			g.map_open = false
		} else {
			menu_open(g)
			return
		}
	}
	if g.upgrade.active {
		// The console is hidden behind the upgrade screen, so it must not keep capturing keys.
		g.console.open = false
		upgrade_update(g, input, dt)
		return
	}
	if console_wants_open(input) {
		console_open(g)
		return
	}
	if input.pressed[.M] do g.map_open = !g.map_open
	g.retry_t -= dt
	if input.pressed[.R] {
		if g.over || g.retry_t > 0 {
			reset(g)
		} else {
			g.retry_t = RETRY_CONFIRM_TIME
		}
	}

	g.time += dt
	mouse_world := cursor_world(g, g.cam)

	if !g.over {
		player_update(g, input, mouse_world, dt)
		encounter_update(g, dt)
	}

	// Minor delay after floor is cleared
	if g.floor_cleared && !g.over {
		g.floor_clear_t -= dt
		if g.floor_clear_t <= 0 do upgrade_open(g)
	}

	g.banner_t -= dt

	spawns_update(g, dt)
	enemies_update(g, dt)
	enemies_separate(g)
	bullets_update(g, dt)
	pickups_update(g, dt)
	particles_update(g, dt)
	camera_update(g, mouse_world, dt)
}

next_floor :: proc(g: ^Game) {
	g.floor += 1
	g.floor_cleared = false
	clear(&g.enemies)
	clear(&g.bullets)
	clear(&g.pickups)
	clear(&g.spawns)
	p := &g.player
	max_hp := player_max_hp(p^)
	p.hp = min(p.hp + max_hp * FLOOR_HEAL, max_hp)
	p.pos, p.vel = {}, {}
	p.dash_t = 0
	g.cam = {}
	g.threat = 0
	level_generate(&g.level)
	show_banner(g, fmt.bprintf(g.banner_buf[:], "FLOOR %d", g.floor), COL_PLAYER)
}

cursor_world :: proc(g: ^Game, cam: Vec2) -> Vec2 {
	return cam + g.mouse - g.half
}

add_shake :: proc(g: ^Game, amount: f32) {
	g.shake = min(g.shake + amount, MAX_SHAKE)
}
