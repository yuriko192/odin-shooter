package game

import "../platform"
import "../renderer"
import "core:fmt"
import "core:math"

Menu_Screen :: enum {
	Main,
	Settings,
	Controls,
	Retry,
}

Menu :: struct {
	screen:     Menu_Screen,
	sel:        int,
	last_mouse: Vec2,
	// Display choice being browsed; only reaches the window on Apply.
	pending:    Window_Option,
	// Clicks fire on release so the button is up when the menu closes; a release only counts if its press began in the menu.
	pressed:    bool,
}

Main_Item :: enum {
	Resume,
	Retry,
	Settings,
	Controls,
	Exit,
}

// Exit is last, so dropping it where quitting is impossible keeps every other item's index.
MAIN_ITEM_COUNT :: len(Main_Item) when platform.CAN_QUIT else len(Main_Item) - 1

MAIN_LABELS := [Main_Item]string {
	.Resume   = "RESUME",
	.Retry    = "RETRY",
	.Settings = "SETTINGS",
	.Controls = "CONTROLS",
	.Exit     = "EXIT",
}

// Order is left to right on screen; the confirming choice sits on the right.
Confirm_Item :: enum {
	Cancel,
	Confirm,
}

Settings_Item :: enum {
	Display,
	// Left to right on screen, matching the confirm dialog.
	Cancel,
	Apply,
}

// Sorted ascending by width then height; option stepping relies on this order.
WINDOW_PRESETS := [?][2]i32 {
	{960, 600},
	{1280, 720},
	{1280, 800},
	{1440, 900},
	{1600, 900},
	{1920, 1080},
	{2560, 1440},
}

BUTTON_SIZE :: Vec2{320, 56}
BUTTON_STEP :: 72

COL_KEY_MOVE :: COL_PLAYER
COL_KEY_COMBAT :: COL_CHASER
COL_KEY_SYSTEM :: COL_SHOOTER
COL_PANEL :: Color{0.04, 0.05, 0.1, 1}

Rect :: struct {
	pos, size: Vec2,
}

rect_contains :: proc(r: Rect, p: Vec2) -> bool {
	return p.x >= r.pos.x && p.x < r.pos.x + r.size.x && p.y >= r.pos.y && p.y < r.pos.y + r.size.y
}

rect_center :: proc(r: Rect) -> Vec2 {
	return r.pos + r.size * 0.5
}

menu_open :: proc(g: ^Game) {
	g.paused = true
	g.menu = {
		last_mouse = g.mouse,
	}
}

menu_close :: proc(g: ^Game) {
	g.paused = false
}

menu_goto :: proc(g: ^Game, screen: Menu_Screen, sel: int) {
	g.menu.screen = screen
	g.menu.sel = sel
}

menu_update :: proc(g: ^Game, input: platform.Input) {
	m := &g.menu
	// Hover only steals the selection when the cursor moves, so a parked cursor doesn't fight the keyboard.
	mouse_moved := false
	if input.mouse != m.last_mouse {
		mouse_moved = true
		m.last_mouse = input.mouse
	}

	up := input.pressed[.Up] || input.pressed[.W]
	down := input.pressed[.Down] || input.pressed[.S]
	left := input.pressed[.Left] || input.pressed[.A]
	right := input.pressed[.Right] || input.pressed[.D]
	confirm := input.pressed[.Enter] || input.pressed[.Space]
	if input.mouse_left_pressed do m.pressed = true
	mouse_click := input.mouse_left_released && m.pressed
	if input.mouse_left_released do m.pressed = false

	switch m.screen {
	case .Main:
		if input.pressed[.Escape] {
			menu_close(g)
			return
		}
		n := MAIN_ITEM_COUNT

		// A click counts as mouse input even without movement, since the cursor is usually still when clicking.
		if mouse_moved || mouse_click { 	// mouse selection
			for i in 0 ..< n {
				if !rect_contains(button_rect(g, i), input.mouse) do continue
				m.sel = i
				if mouse_click do main_activate(g, Main_Item(i))
				break
			}
		} else { 	// keyboard selection
			if up do m.sel = (m.sel + n - 1) % n
			if down do m.sel = (m.sel + 1) % n
			if confirm do main_activate(g, Main_Item(m.sel))
		}

	case .Retry:
		if input.pressed[.Escape] {
			menu_goto(g, .Main, int(Main_Item.Retry))
			return
		}
		if mouse_moved || mouse_click { 	// mouse selection
			for item in Confirm_Item {
				if !rect_contains(confirm_button_rect(g, item), input.mouse) do continue
				m.sel = int(item)
				if mouse_click do confirm_activate(g, item)
				break
			}
		} else { 	// keyboard selection
			if left || right do m.sel = 1 - m.sel
			if confirm do confirm_activate(g, Confirm_Item(m.sel))
		}

	case .Settings:
		if input.pressed[.Escape] {
			settings_cancel(g)
			return
		}
		item := Settings_Item(m.sel)
		can_apply := settings_dirty(g)
		row, dec, inc := settings_rects(g)
		step := 0
		activate: Maybe(Settings_Item)

		if mouse_moved || mouse_click { 	// mouse selection
			if rect_contains(row, input.mouse) do m.sel = int(Settings_Item.Display)
			if rect_contains(settings_button_rect(g, .Cancel), input.mouse) do m.sel = int(Settings_Item.Cancel)
			if can_apply && rect_contains(settings_button_rect(g, .Apply), input.mouse) do m.sel = int(Settings_Item.Apply)

			if mouse_click {
				switch {
				case rect_contains(dec, input.mouse):
					step = -1
				case rect_contains(inc, input.mouse), rect_contains(row, input.mouse):
					step = 1
				case rect_contains(settings_button_rect(g, .Cancel), input.mouse):
					activate = .Cancel
				case can_apply && rect_contains(settings_button_rect(g, .Apply), input.mouse):
					activate = .Apply
				}
			}
		} else { 	// keyboard selection
			if up do m.sel = int(Settings_Item.Display)
			if down && item == .Display do m.sel = int(Settings_Item.Apply if can_apply else Settings_Item.Cancel)
			if (left || right) && item != .Display && can_apply {
				m.sel = int(Settings_Item.Apply if item == .Cancel else Settings_Item.Cancel)
			}
			if item == .Display {
				if left do step = -1
				if right do step = 1
			}
			if confirm do activate = item
		}
		if step != 0 {
			if opt, ok := neighbor_option(m.pending, dir = step); ok do m.pending = opt
		}
		if act, ok := activate.?; ok {
			switch act {
			case .Display, .Apply:
				settings_apply(g)
			case .Cancel:
				settings_cancel(g)
			}
			// Both actions may have left the settings screen, so m.sel no longer indexes Settings_Item.
			if m.screen != .Settings do return
		}
		// Selection can't rest on a disabled Apply, e.g. after stepping back to the current value.
		if Settings_Item(m.sel) == .Apply && !settings_dirty(g) do m.sel = int(Settings_Item.Cancel)

	case .Controls:
		back := controls_back_rect(g)
		if input.pressed[.Escape] || confirm || (mouse_click && rect_contains(back, input.mouse)) {
			menu_goto(g, .Main, int(Main_Item.Controls))
		}

	}
}

confirm_activate :: proc(g: ^Game, item: Confirm_Item) {
	switch item {
	case .Cancel:
		menu_goto(g, .Main, int(Main_Item.Retry))
	case .Confirm:
		reset(g)
		menu_close(g)
	}
}

main_activate :: proc(g: ^Game, item: Main_Item) {
	switch item {
	case .Resume:
		menu_close(g)
	case .Retry:
		// After game over, skip the dialog.
		if g.over {
			reset(g)
			menu_close(g)
		} else {
			menu_goto(g, .Retry, int(Confirm_Item.Cancel))
		}
	case .Settings:
		menu_goto(g, .Settings, int(Settings_Item.Display))
		g.menu.pending = current_option(g)
	case .Controls:
		menu_goto(g, .Controls, 0)
	case .Exit:
		platform.request_close()
	}
}

current_window_size :: proc(g: ^Game) -> [2]i32 {
	s := g.window_size
	return {i32(math.round(s.x)), i32(math.round(s.y))}
}

size_less :: proc(a, b: [2]i32) -> bool {
	return a.x < b.x || (a.x == b.x && a.y < b.y)
}

Window_Option :: struct {
	mode: platform.Window_Mode,
	size: [2]i32,
}

// Presets that fit the detected screen, then the two fullscreen modes last.
window_options :: proc() -> [dynamic]Window_Option {
	opts := make([dynamic]Window_Option, context.temp_allocator)
	limit := platform.max_window_size()
	for preset in WINDOW_PRESETS {
		if preset.x <= limit.x && preset.y <= limit.y do append(&opts, Window_Option{.Windowed, preset})
	}
	append(
		&opts,
		Window_Option{.Bordered_Fullscreen, limit},
		Window_Option{.Fullscreen, platform.screen_size()},
	)
	return opts
}

current_option :: proc(g: ^Game) -> Window_Option {
	switch mode := platform.window_mode(); mode {
	case .Bordered_Fullscreen:
		return {mode, platform.max_window_size()}
	case .Fullscreen:
		return {mode, platform.screen_size()}
	case .Windowed:
	}
	return {.Windowed, current_window_size(g)}
}

neighbor_option :: proc(cur: Window_Option, dir: int) -> (opt: Window_Option, ok: bool) {
	opts := window_options()
	if cur.mode != .Windowed {
		for o, i in opts {
			if o.mode != cur.mode do continue
			j := i + dir
			if j < 0 || j >= len(opts) do return
			return opts[j], true
		}
		return
	}
	// The startup size may sit between presets, so step relative to its size.
	if dir > 0 {
		for o in opts {
			if o.mode != .Windowed || size_less(cur.size, o.size) do return o, true
		}
	} else {
		#reverse for o in opts {
			if o.mode == .Windowed && size_less(o.size, cur.size) do return o, true
		}
	}
	return
}

option_label :: proc(opt: Window_Option) -> string {
	switch opt.mode {
	case .Bordered_Fullscreen:
		return fmt.tprintf("%d X %d (BORDERED)", opt.size.x, opt.size.y)
	case .Fullscreen:
		return fmt.tprintf("%d X %d (FULLSCREEN)", opt.size.x, opt.size.y)
	case .Windowed:
	}
	return fmt.tprintf("%d X %d", opt.size.x, opt.size.y)
}

button_rect :: proc(g: ^Game, slot: int) -> Rect {
	return {
		{g.half.x - BUTTON_SIZE.x * 0.5, g.half.y - 110 + f32(slot) * BUTTON_STEP},
		BUTTON_SIZE,
	}
}

settings_rects :: proc(g: ^Game) -> (row, dec, inc: Rect) {
	row = {{g.half.x - 380, g.half.y - 110}, {760, 56}}
	dec = {{g.half.x - 210, row.pos.y}, {56, 56}}
	inc = {{g.half.x + 324, row.pos.y}, {56, 56}}
	return
}

settings_button_rect :: proc(g: ^Game, item: Settings_Item) -> Rect {
	slot := f32(int(item) - int(Settings_Item.Cancel))
	x := g.half.x - CONFIRM_BUTTON.x - CONFIRM_GAP * 0.5 + slot * (CONFIRM_BUTTON.x + CONFIRM_GAP)
	return {{x, g.half.y + 34}, CONFIRM_BUTTON}
}

settings_dirty :: proc(g: ^Game) -> bool {
	return g.menu.pending != current_option(g)
}

settings_apply :: proc(g: ^Game) {
	opt := g.menu.pending
	if !settings_dirty(g) do return
	size: [2]i32
	switch opt.mode {
	case .Windowed:
		size = platform.set_window_size(opt.size)
	case .Bordered_Fullscreen:
		size = platform.set_bordered_fullscreen()
	case .Fullscreen:
		size = platform.set_fullscreen()
	}
	g.window_size = {f32(size.x), f32(size.y)}
	menu_goto(g, .Main, int(Main_Item.Settings))
}

settings_cancel :: proc(g: ^Game) {
	menu_goto(g, .Main, int(Main_Item.Settings))
}

CONFIRM_BUTTON :: Vec2{220, 56}
CONFIRM_GAP :: 64
CONFIRM_TITLE_Y :: -230
CONFIRM_QUESTION_Y :: -80
CONFIRM_BUTTONS_Y :: 30

confirm_button_rect :: proc(g: ^Game, item: Confirm_Item) -> Rect {
	x :=
		g.half.x -
		CONFIRM_BUTTON.x -
		CONFIRM_GAP * 0.5 +
		f32(int(item)) * (CONFIRM_BUTTON.x + CONFIRM_GAP)
	return {{x, g.half.y + CONFIRM_BUTTONS_Y}, CONFIRM_BUTTON}
}

controls_back_rect :: proc(g: ^Game) -> Rect {
	return {{g.half.x - BUTTON_SIZE.x * 0.5, g.half.y * 2 - 96}, BUTTON_SIZE}
}

menu_draw :: proc(g: ^Game) {
	screen := g.half * 2
	// Oversized because box corners are rounded relative to their size.
	renderer.rect_screen({-200, -200}, screen + 400, {0.01, 0.02, 0.06, 0.82})

	switch g.menu.screen {
	case .Main:
		main_menu_draw(g, g.menu.sel)
		hint_draw(g, "ENTER SELECT   ESC RESUME")

	case .Retry:
		renderer.draw_text_centered("RETRY", {g.half.x, g.half.y + CONFIRM_TITLE_Y}, 8, COL_WHITE)
		confirm_draw(g)
		hint_draw(g, "LEFT RIGHT CHOOSE   ENTER SELECT   ESC BACK")

	case .Settings:
		renderer.draw_text_centered("SETTINGS", {g.half.x, g.half.y - 220}, 8, COL_WHITE)
		settings_draw(g)
		button_draw(
			settings_button_rect(g, .Cancel),
			"CANCEL",
			Settings_Item(g.menu.sel) == .Cancel,
		)
		button_draw(
			settings_button_rect(g, .Apply),
			"APPLY",
			Settings_Item(g.menu.sel) == .Apply,
			enabled = settings_dirty(g),
		)
		hint_draw(g, "LEFT RIGHT CHANGE   ENTER APPLY   ESC CANCEL")

	case .Controls:
		renderer.draw_text_centered("CONTROLS", {g.half.x, 36}, 6, COL_WHITE)
		controls_draw(g)
		button_draw(controls_back_rect(g), "BACK", true)
	}
}

main_menu_draw :: proc(g: ^Game, sel: int) {
	renderer.draw_text_centered("PAUSED", {g.half.x, g.half.y - 220}, 10, COL_WHITE)
	for item, i in Main_Item {
		if i >= MAIN_ITEM_COUNT do break
		button_draw(button_rect(g, i), MAIN_LABELS[item], sel == i)
	}
}

confirm_draw :: proc(g: ^Game) {
	renderer.draw_text_centered(
		"RESTART AND LOSE CURRENT PROGRESS?",
		{g.half.x, g.half.y + CONFIRM_QUESTION_Y},
		3,
		COL_UI_DIM,
	)
	button_draw(
		confirm_button_rect(g, .Confirm),
		"CONFIRM",
		Confirm_Item(g.menu.sel) == .Confirm,
		COL_SHOOTER,
	)
	button_draw(confirm_button_rect(g, .Cancel), "CANCEL", Confirm_Item(g.menu.sel) == .Cancel)
}

hint_draw :: proc(g: ^Game, s: string) {
	renderer.draw_text_centered(s, {g.half.x, g.half.y * 2 - 40}, 2, with_alpha(COL_UI_DIM, 0.6))
}

panel_draw :: proc(r: Rect, fill, border: Color, border_w: f32) {
	renderer.rect_screen(r.pos, r.size, border)
	renderer.rect_screen(r.pos + border_w, r.size - border_w * 2, fill)
}

text_in_rect :: proc(s: string, r: Rect, px: f32, col: Color) {
	renderer.draw_text_centered(
		s,
		{rect_center(r).x, r.pos.y + (r.size.y - renderer.GLYPH_H * px) * 0.5},
		px,
		col,
	)
}

// Largest pixel size up to base at which s fits within max_w.
fit_px :: proc(s: string, max_w, base: f32) -> f32 {
	return min(base, max_w / (f32(len(s)) * renderer.GLYPH_ADV - 1))
}

button_draw :: proc(
	r: Rect,
	label: string,
	selected: bool,
	accent := COL_PLAYER,
	enabled := true,
) {
	if !enabled {
		panel_draw(r, COL_PANEL, with_alpha(COL_UI_DIM, 0.12), 2)
		text_in_rect(label, r, 4, with_alpha(COL_UI_DIM, 0.25))
	} else if selected {
		renderer.push_screen(.Glow, rect_center(r), r.size * {1.3, 2.4}, with_alpha(accent, 0.25))
		panel_draw(r, {accent.r * 0.15, accent.g * 0.15, accent.b * 0.15 + 0.03, 1}, accent, 2)
		text_in_rect(label, r, 4, COL_WHITE)
	} else {
		panel_draw(r, COL_PANEL, with_alpha(COL_UI_DIM, 0.3), 2)
		text_in_rect(label, r, 4, with_alpha(COL_UI_DIM, 0.8))
	}
}

settings_draw :: proc(g: ^Game) {
	row, dec, inc := settings_rects(g)
	selected := Settings_Item(g.menu.sel) == .Display
	border := COL_PLAYER if selected else with_alpha(COL_UI_DIM, 0.3)
	if selected do renderer.push_screen(.Glow, rect_center(row), row.size * {1.15, 2.4}, with_alpha(COL_PLAYER, 0.2))
	panel_draw(row, {0.05, 0.14, 0.22, 1} if selected else COL_PANEL, border, 2)

	label_px :: 3
	renderer.draw_text(
		"DISPLAY",
		{row.pos.x + 24, row.pos.y + (row.size.y - renderer.GLYPH_H * label_px) * 0.5},
		label_px,
		COL_WHITE,
	)

	_, has_dec := neighbor_option(g.menu.pending, -1)
	_, has_inc := neighbor_option(g.menu.pending, 1)
	arrow_draw(dec, "<", has_dec, rect_contains(dec, g.mouse))
	arrow_draw(inc, ">", has_inc, rect_contains(inc, g.mouse))

	value := Rect {
		{dec.pos.x + dec.size.x, row.pos.y},
		{inc.pos.x - dec.pos.x - dec.size.x, row.size.y},
	}
	label := option_label(g.menu.pending)
	text_in_rect(label, value, fit_px(label, value.size.x - 16, 3), COL_PLAYER)
}

arrow_draw :: proc(r: Rect, glyph: string, enabled, hovered: bool) {
	if enabled && hovered {
		inner := Rect{r.pos + 8, r.size - 16}
		renderer.rect_screen(inner.pos, inner.size, with_alpha(COL_PLAYER, 0.25))
	}
	text_in_rect(glyph, r, 4, COL_WHITE if enabled else with_alpha(COL_UI_DIM, 0.2))
}

Key_Group :: enum {
	None,
	Move,
	Combat,
	System,
}

Arrow :: enum {
	None,
	Up,
	Down,
	Left,
	Right,
}

Callout_Side :: enum {
	Top,
	Bottom,
}

// Labels sit outside the board; tiers stagger neighbouring labels so they don't overlap.
Callout :: struct {
	text:  string,
	side:  Callout_Side,
	tier:  int,
	group: Key_Group,
}

Key_Cap :: struct {
	pos:     Vec2, // in key units
	w:       f32,
	label:   string,
	arrow:   Arrow,
	callout: Callout,
}

Keyboard_Builder :: struct {
	caps: [dynamic]Key_Cap,
	x, y: f32,
}

// Main block is 15 units wide, the arrow cluster sits 0.5 to its right, then the mouse.
BOARD_UNITS :: Vec2{22.2, 5}
CALLOUT_TOP :: 1.0
CALLOUT_BOTTOM :: 1.6
CALLOUT_GAP :: 0.45
CALLOUT_TIER :: 0.55
MOUSE_POS :: Vec2{19.6, 0.3}
MOUSE_SIZE :: Vec2{2.6, 4.4}

key_add :: proc(
	b: ^Keyboard_Builder,
	label: string,
	w: f32 = 1,
	arrow := Arrow.None,
	callout := Callout{},
) {
	append(
		&b.caps,
		Key_Cap{pos = {b.x, b.y}, w = w, label = label, arrow = arrow, callout = callout},
	)
	b.x += w
}

keys_add :: proc(b: ^Keyboard_Builder, chars: string) {
	for i in 0 ..< len(chars) do key_add(b, chars[i:i + 1])
}

key_row :: proc(b: ^Keyboard_Builder) {
	b.x = 0
	b.y += 1
}

// Leader lines run straight up or down, so each lit key's side is picked to avoid crossing another lit key.
keyboard_layout :: proc() -> []Key_Cap {
	b := Keyboard_Builder {
		caps = make([dynamic]Key_Cap, context.temp_allocator),
	}

	key_add(&b, "ESC", callout = {"PAUSE", .Top, 0, .System})
	keys_add(&b, "1234567890-=")
	key_add(&b, "DEL", 2)
	key_row(&b)

	key_add(&b, "TAB", 1.5)
	keys_add(&b, "Q")
	key_add(&b, "W", callout = {"UP", .Top, 0, .Move})
	keys_add(&b, "E")
	key_add(&b, "R", callout = {"RETRY", .Top, 0, .System})
	keys_add(&b, "TYUIOP")
	keys_add(&b, "[]\\")
	b.caps[len(b.caps) - 1].w = 1.5
	key_row(&b)

	key_add(&b, "CAPS", 1.75)
	key_add(&b, "A", callout = {"LEFT", .Bottom, 1, .Move})
	key_add(&b, "S", callout = {"DOWN", .Bottom, 0, .Move})
	key_add(&b, "D", callout = {"RIGHT", .Bottom, 1, .Move})
	keys_add(&b, "FGHJKL;'")
	key_add(&b, "ENTER", 2.25, callout = {"SELECT", .Top, 0, .System})
	key_row(&b)

	key_add(&b, "SHIFT", 2.25, callout = {"DASH", .Bottom, 0, .Combat})
	keys_add(&b, "ZXCVBN")
	key_add(&b, "M", callout = {"MAP", .Top, 0, .System})
	keys_add(&b, ",.")
	key_add(&b, "/", callout = {"CHAT", .Top, 0, .System})
	key_add(&b, "SHIFT", 2.75)
	key_row(&b)

	key_add(&b, "CTRL", 1.5)
	key_add(&b, "OPT", 1.25)
	key_add(&b, "CMD", 1.5)
	key_add(&b, "SPACE", 6.25, callout = {"DASH", .Bottom, 0, .Combat})
	key_add(&b, "CMD", 1.5)
	key_add(&b, "OPT", 1.25)
	key_add(&b, "CTRL", 1.75)

	b.x, b.y = 16.5, 3
	key_add(&b, "", arrow = .Up, callout = {"UP", .Top, 0, .Move})
	b.x, b.y = 15.5, 4
	key_add(&b, "", arrow = .Left, callout = {"LEFT", .Bottom, 0, .Move})
	key_add(&b, "", arrow = .Down, callout = {"DOWN", .Bottom, 1, .Move})
	key_add(&b, "", arrow = .Right, callout = {"RIGHT", .Bottom, 0, .Move})

	return b.caps[:]
}

group_color :: proc(group: Key_Group) -> Color {
	switch group {
	case .Move:
		return COL_KEY_MOVE
	case .Combat:
		return COL_KEY_COMBAT
	case .System:
		return COL_KEY_SYSTEM
	case .None:
	}
	return COL_UI_DIM
}

Board :: struct {
	origin: Vec2,
	u:      f32,
}

controls_draw :: proc(g: ^Game) {
	screen := g.half * 2
	top := f32(100)
	bottom := screen.y - 120
	total_h := BOARD_UNITS.y + CALLOUT_TOP + CALLOUT_BOTTOM
	u := min((screen.x - 80) / BOARD_UNITS.x, (bottom - top) / total_h, 64)
	board := Board {
		u = u,
	}
	board.origin = {
		g.half.x - BOARD_UNITS.x * u * 0.5,
		top + (bottom - top - total_h * u) * 0.5 + CALLOUT_TOP * u,
	}

	caps := keyboard_layout()
	pad := u * 0.06
	for c in caps {
		r := Rect{board.origin + c.pos * u + pad, {c.w * u - pad * 2, u - pad * 2}}
		key_draw(r, c.label, group_color(c.callout.group), c.callout.text != "", c.arrow, u)
	}
	mouse := Rect{board.origin + MOUSE_POS * u, MOUSE_SIZE * u}
	lmb := mouse_draw(mouse, u)

	// Lines go on top of the keys so a leader crossing an unused key stays traceable.
	for c in caps {
		if c.callout.text == "" do continue
		x := board.origin.x + (c.pos.x + c.w * 0.5) * u
		edge := board.origin.y + (c.pos.y if c.callout.side == .Top else c.pos.y + 1) * u
		edge += pad if c.callout.side == .Top else -pad
		callout_draw(board, x, edge, c.callout)
	}
	callout_draw(board, rect_center(lmb).x, lmb.pos.y, {"SHOOT", .Top, 0, .Combat})
	callout_draw(
		board,
		rect_center(mouse).x,
		mouse.pos.y + mouse.size.y,
		{"AIM", .Bottom, 0, .Move},
	)
}

callout_draw :: proc(b: Board, x, edge_y: f32, c: Callout) {
	u := b.u
	col := group_color(c.group)
	px := u / 28
	text_h := renderer.GLYPH_H * px
	line_w := max(1.5, u * 0.035)
	offset := (CALLOUT_GAP + f32(c.tier) * CALLOUT_TIER) * u

	label_y, line_a, line_b: f32
	switch c.side {
	case .Top:
		label_y = b.origin.y - offset - text_h
		line_a, line_b = label_y + text_h + u * 0.1, edge_y
	case .Bottom:
		label_y = b.origin.y + BOARD_UNITS.y * u + offset
		line_a, line_b = edge_y, label_y - u * 0.1
	}

	renderer.rect_screen(
		{x - line_w * 0.5, line_a},
		{line_w, line_b - line_a},
		with_alpha(col, 0.7),
	)
	renderer.push_screen(.Circle, {x, edge_y}, {u * 0.12, u * 0.12}, col)
	renderer.draw_text_centered(c.text, {x, label_y}, px, col)
}

key_draw :: proc(r: Rect, label: string, col: Color, active: bool, arrow: Arrow, u: f32) {
	if !active {
		panel_draw(r, COL_PANEL, with_alpha(COL_UI_DIM, 0.18), max(1, u * 0.03))
		if label != "" do text_in_rect(label, r, fit_px(label, r.size.x * 0.8, u / 28), with_alpha(COL_UI_DIM, 0.3))
		return
	}

	center := rect_center(r)
	renderer.push_screen(.Glow, center, r.size + u, with_alpha(col, 0.2))
	panel_draw(r, {col.r * 0.15, col.g * 0.15, col.b * 0.15 + 0.03, 1}, col, max(1.5, u * 0.04))

	if arrow != .None {
		rot: f32
		switch arrow {
		case .Right, .None:
			rot = 0
		case .Left:
			rot = math.PI
		case .Up:
			rot = -math.PI / 2
		case .Down:
			rot = math.PI / 2
		}
		renderer.push_screen(.Ship, center, {u * 0.32, u * 0.32}, COL_WHITE, rot)
	} else {
		text_in_rect(label, r, fit_px(label, r.size.x * 0.8, u / 20), COL_WHITE)
	}
}

// Returns the left-button rect so its callout can anchor to it.
mouse_draw :: proc(m: Rect, u: f32) -> (lmb: Rect) {
	renderer.push_screen(.Glow, rect_center(m), m.size * 1.6, with_alpha(COL_KEY_MOVE, 0.12))
	panel_draw(m, COL_PANEL, with_alpha(COL_KEY_MOVE, 0.8), max(1.5, u * 0.04))

	pad := u * 0.1
	button_h := m.size.y * 0.4
	half_w := m.size.x * 0.5
	lmb = Rect{m.pos + pad, {half_w - pad * 1.5, button_h - pad * 1.5}}
	rmb := Rect{{m.pos.x + half_w + pad * 0.5, lmb.pos.y}, lmb.size}
	key_draw(lmb, "LMB", COL_KEY_COMBAT, true, .None, u)
	key_draw(rmb, "RMB", COL_UI_DIM, false, .None, u)

	divider := Rect{{m.pos.x + pad, m.pos.y + button_h}, {m.size.x - pad * 2, max(1, u * 0.03)}}
	renderer.rect_screen(divider.pos, divider.size, with_alpha(COL_UI_DIM, 0.25))
	return
}
