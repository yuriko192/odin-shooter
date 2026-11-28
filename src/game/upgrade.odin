package game

import "../platform"
import "../renderer"
import "core:fmt"
import "core:math/rand"

Upgrade_Kind :: enum {
	Damage,
	Fire_Rate,
	Multishot,
	Max_HP,
	Speed,
	Dash,
	Siphon,
}

Upgrade_Info :: struct {
	name:      string,
	desc:      string,
	max_level: int,
	color:     Color,
}

@(rodata)
UPGRADES := [Upgrade_Kind]Upgrade_Info {
	.Damage    = {"POWER", "+30% BULLET DAMAGE", 8, COL_CHASER},
	.Fire_Rate = {"OVERCLOCK", "+15% FIRE RATE", 6, COL_SHOOTER},
	.Multishot = {"SPLIT SHOT", "+1 BULLET PER SHOT", 3, COL_BULLET},
	.Max_HP    = {"PLATING", "+25 MAX HP AND HEAL", 6, COL_HEAL},
	.Speed     = {"THRUSTERS", "+10% MOVE SPEED", 4, COL_PLAYER},
	.Dash      = {"BLINK CORE", "-20% DASH COOLDOWN", 4, COL_TANK},
	.Siphon    = {"SIPHON", "KILLS HEAL +1 HP", 5, COL_BOSS},
}

Upgrade_Screen :: struct {
	active:     bool,
	options:    [UPGRADE_CHOICES]Upgrade_Kind,
	count:      int,
	sel:        int,
	// Input is ignored briefly so a dash or shot held from combat can't pick a card blind.
	lock_t:     f32,
	last_mouse: Vec2,
	// Same release-click rule as the menu: only a press that began on this screen counts.
	pressed:    bool,
	// Opened by /upgrade: picking only closes the screen instead of advancing the floor.
	bonus:      bool,
}

CARD_SIZE :: Vec2{280, 320}
CARD_GAP :: 30

// Returns false when every upgrade is maxed, in which case a floor-clear open skips straight to the next floor.
upgrade_open :: proc(g: ^Game, bonus := false) -> bool {
	pool: [len(Upgrade_Kind)]Upgrade_Kind
	n := 0
	for kind in Upgrade_Kind {
		if g.player.upgrades[kind] < UPGRADES[kind].max_level {
			pool[n] = kind
			n += 1
		}
	}
	if n == 0 {
		if !bonus do next_floor(g)
		return false
	}
	rand.shuffle(pool[:n])
	u := &g.upgrade
	u^ = {
		active     = true,
		lock_t     = UPGRADE_INPUT_LOCK,
		last_mouse = g.mouse,
		bonus      = bonus,
	}
	u.count = min(n, UPGRADE_CHOICES)
	copy(u.options[:], pool[:u.count])
	u.sel = u.count / 2
	return true
}

upgrade_update :: proc(g: ^Game, input: platform.Input, dt: f32) {
	u := &g.upgrade
	moved := input.mouse != u.last_mouse
	u.last_mouse = input.mouse
	u.lock_t -= dt
	if u.lock_t > 0 {
		u.pressed = false
		return
	}

	if input.mouse_left_pressed do u.pressed = true
	click := input.mouse_left_released && u.pressed
	if input.mouse_left_released do u.pressed = false

	if input.pressed[.Left] || input.pressed[.A] do u.sel = (u.sel + u.count - 1) % u.count
	if input.pressed[.Right] || input.pressed[.D] do u.sel = (u.sel + 1) % u.count

	hovered := -1
	for i in 0 ..< u.count {
		if rect_contains(card_rect(g, i, u.count), input.mouse) do hovered = i
	}
	if hovered >= 0 && moved do u.sel = hovered

	if click && hovered >= 0 {
		upgrade_pick(g, u.options[hovered])
	} else if input.pressed[.Enter] || input.pressed[.Space] {
		upgrade_pick(g, u.options[u.sel])
	}
}

upgrade_pick :: proc(g: ^Game, kind: Upgrade_Kind) {
	p := &g.player
	p.upgrades[kind] += 1
	if kind == .Max_HP do p.hp = min(p.hp + 25, player_max_hp(p^))
	g.upgrade.active = false
	if g.upgrade.bonus {
		info := UPGRADES[kind]
		console_output(g, fmt.tprintf("Picked %s (LV %d): %s", info.name, p.upgrades[kind], info.desc), info.color)
		return
	}
	next_floor(g)
}

card_rect :: proc(g: ^Game, slot, count: int) -> Rect {
	total := f32(count) * CARD_SIZE.x + f32(count - 1) * CARD_GAP
	x := g.half.x - total * 0.5 + f32(slot) * (CARD_SIZE.x + CARD_GAP)
	return {{x, g.half.y - 130}, CARD_SIZE}
}

upgrade_draw :: proc(g: ^Game) {
	u := &g.upgrade
	screen := g.half * 2
	// Oversized because box corners are rounded relative to their size.
	renderer.rect_screen({-200, -200}, screen + 400, {0.01, 0.02, 0.06, 0.82})

	title := "BONUS UPGRADE" if u.bonus else fmt.tprintf("FLOOR %d CLEARED", g.floor)
	renderer.draw_text_centered(
		title,
		{g.half.x, g.half.y - 270},
		fit_px(title, screen.x - 40, 7),
		COL_BOSS,
	)
	renderer.draw_text_centered("CHOOSE AN UPGRADE", {g.half.x, g.half.y - 190}, 3, COL_UI_DIM)

	ready := u.lock_t <= 0
	for i in 0 ..< u.count {
		card_draw(g, card_rect(g, i, u.count), u.options[i], ready && i == u.sel)
	}
	hint_draw(g, "LEFT RIGHT CHOOSE   ENTER SELECT")
}

card_draw :: proc(g: ^Game, r: Rect, kind: Upgrade_Kind, selected: bool) {
	info := UPGRADES[kind]
	col := info.color
	if selected {
		renderer.push_screen(.Glow, rect_center(r), r.size * 1.4, with_alpha(col, 0.25))
		panel_draw(r, {col.r * 0.15, col.g * 0.15, col.b * 0.15 + 0.03, 1}, col, 3)
	} else {
		panel_draw(r, COL_PANEL, with_alpha(COL_UI_DIM, 0.3), 2)
	}

	icon := Vec2{rect_center(r).x, r.pos.y + 80}
	renderer.push_screen(.Glow, icon, {120, 120}, with_alpha(col, 0.35))
	renderer.push_screen(.Ring, icon, {64, 64}, col)
	renderer.push_screen(.Box, icon, {22, 22}, COL_WHITE if selected else col)

	inner := r.size.x - 32
	name_col := COL_WHITE if selected else with_alpha(COL_WHITE, 0.8)
	renderer.draw_text_centered(
		info.name,
		{icon.x, r.pos.y + 150},
		fit_px(info.name, inner, 4),
		name_col,
	)
	renderer.draw_text_centered(
		info.desc,
		{icon.x, r.pos.y + 200},
		fit_px(info.desc, inner, 2),
		COL_UI_DIM,
	)

	lvl := g.player.upgrades[kind]
	level := fmt.tprintf("LV %d > %d", lvl, lvl + 1)
	renderer.draw_text_centered(level, {icon.x, r.pos.y + r.size.y - 50}, 2, with_alpha(col, 0.9))
}
