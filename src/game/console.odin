package game

import "../platform"
import "../renderer"
import "core:fmt"
import "core:strings"

CONSOLE_MAX :: 60
CONSOLE_LOG :: 10
CONSOLE_LINE_TIME :: 6.0
// Where the second tab-separated column starts, so /help descriptions line up despite the proportional font.
CONSOLE_COL2 :: 90

Line_Kind :: enum {
	Input,
	Output,
}

Console_Line :: struct {
	buf:  [96]u8,
	len:  int,
	kind: Line_Kind,
	col:  Color,
	t:    f32,
}

Command :: struct {
	name: string,
	desc: string,
	run:  proc(g: ^Game),
}

COMMANDS := [?]Command {
	{"/help", "List commands", cmd_help},
	{"/showmap", "Reveal the whole map", cmd_showmap},
	{"/hidemap", "Reset the map to normal", cmd_hidemap},
	{"/heal", "Restore full health", cmd_heal},
	{"/godmode", "Toggle invincibility and high damage", cmd_godmode},
	{"/upgrade", "Open the upgrade picker", cmd_upgrade},
}

Console :: struct {
	open:      bool,
	buf:       [CONSOLE_MAX]u8,
	len:       int,
	blink:     f32,
	// Newest first.
	log:       [CONSOLE_LOG]Console_Line,
	// Text the current run of Tab presses completes from; cleared by any edit.
	tab_from:  [CONSOLE_MAX]u8,
	tab_len:   int,
	tab_index: int,
	tab_armed: bool,
}

console_open :: proc(g: ^Game) {
	c := &g.console
	c.open = true
	c.buf[0] = '/'
	c.len = 1
	c.blink = 0
	c.tab_armed = false
}

// Returns true when the typed text should open the console this frame.
console_wants_open :: proc(input: platform.Input) -> bool {
	input := input
	for ch in input.text[:input.text_len] do if ch == '/' do return true
	return false
}

console_tick :: proc(g: ^Game, dt: f32) {
	for &line in g.console.log do line.t -= dt
}

console_update :: proc(g: ^Game, input: platform.Input, dt: f32) {
	input := input
	c := &g.console
	c.blink += dt
	if input.pressed[.Escape] {
		c.open = false
		return
	}
	if input.backspace > 0 || input.text_len > 0 {
		c.blink = 0
		c.tab_armed = false
	}
	c.len = max(c.len - input.backspace, 0)
	for ch in input.text[:input.text_len] {
		if c.len >= CONSOLE_MAX do break
		c.buf[c.len] = ch
		c.len += 1
	}
	if input.pressed[.Tab] do console_complete(g)
	if input.pressed[.Enter] {
		console_submit(g, strings.trim_space(string(c.buf[:c.len])))
		c.open = false
	}
}

// First press extends to the longest shared prefix and lists candidates; later presses cycle through them.
console_complete :: proc(g: ^Game) {
	c := &g.console
	c.blink = 0
	if c.tab_armed {
		matches := command_matches(string(c.tab_from[:c.tab_len]))
		if len(matches) < 2 do return
		c.tab_index = (c.tab_index + 1) % len(matches)
		c.len = copy(c.buf[:], matches[c.tab_index])
		return
	}

	typed := string(c.buf[:c.len])
	if typed == "" || typed[0] != '/' do return
	matches := command_matches(typed)
	if len(matches) == 0 do return

	shared := len(matches[0])
	for m in matches[1:] {
		n := 0
		for n < shared && n < len(m) && matches[0][n] == m[n] do n += 1
		shared = n
	}
	c.tab_len = copy(c.tab_from[:], typed)
	// -1 so the first cycling press lands on the first candidate.
	c.tab_index = -1
	c.tab_armed = true
	if len(matches) == 1 {
		c.len = copy(c.buf[:], matches[0])
		return
	}
	if shared > len(typed) do c.len = copy(c.buf[:], matches[0][:shared])
	console_output(g, strings.join(matches, "   ", context.temp_allocator), COL_UI_DIM)
}

command_matches :: proc(prefix: string) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	for cmd in COMMANDS do if has_prefix_fold(cmd.name, prefix) do append(&out, cmd.name)
	return out[:]
}

has_prefix_fold :: proc(s, prefix: string) -> bool {
	return len(s) >= len(prefix) && strings.equal_fold(s[:len(prefix)], prefix)
}

console_submit :: proc(g: ^Game, s: string) {
	if s == "" do return
	console_push(g, s, .Input, COL_WHITE)
	if s[0] != '/' do return
	for cmd in COMMANDS {
		if strings.equal_fold(s, cmd.name) {
			cmd.run(g)
			return
		}
	}
	console_output(g, fmt.tprintf("Unknown command: %s", s), COL_CHASER)
	console_output(g, "Type /help for a list of commands.", COL_UI_DIM)
}

cmd_help :: proc(g: ^Game) {
	for cmd in COMMANDS do console_output(g, fmt.tprintf("%s\t%s", cmd.name, cmd.desc), COL_UI_DIM)
	console_output(g, "Tab completes; press again to cycle.", COL_UI_DIM)
}

cmd_showmap :: proc(g: ^Game) {
	g.map_reveal = true
	console_output(g, "Map revealed.", COL_HEAL)
}

cmd_hidemap :: proc(g: ^Game) {
	g.map_reveal = false
	console_output(g, "Map reset.", COL_HEAL)
}

cmd_heal :: proc(g: ^Game) {
	if g.over {
		console_output(g, "Can't heal after game over. Press R to retry.", COL_CHASER)
		return
	}
	g.player.hp = player_max_hp(g.player)
	console_output(g, "Health restored.", COL_HEAL)
}

cmd_godmode :: proc(g: ^Game) {
	g.god_mode = !g.god_mode
	if g.god_mode {
		console_output(g, fmt.tprintf("God mode on: invincible, %dx damage.", GOD_DAMAGE_MULT), COL_HEAL)
	} else {
		console_output(g, "God mode off.", COL_HEAL)
	}
}

cmd_upgrade :: proc(g: ^Game) {
	if g.over {
		console_output(g, "Can't upgrade after game over. Press R to retry.", COL_CHASER)
		return
	}
	if !upgrade_open(g, bonus = true) do console_output(g, "All upgrades are maxed.", COL_CHASER)
}

console_output :: proc(g: ^Game, s: string, col: Color) {
	console_push(g, s, .Output, col)
}

console_push :: proc(g: ^Game, s: string, kind: Line_Kind, col: Color) {
	log := &g.console.log
	copy(log[1:], log[:CONSOLE_LOG - 1])
	line := &log[0]
	line.len = copy(line.buf[:], s)
	line.kind = kind
	line.col = col
	line.t = CONSOLE_LINE_TIME
}

console_draw :: proc(g: ^Game) {
	c := &g.console
	screen := g.half * 2
	font_h := f32(renderer.UI_FONT_H)
	bar_h := font_h + 16
	bar := Rect{{20, screen.y - 20 - bar_h}, {min(screen.x - 40, 700), bar_h}}
	prompt := "> "
	indent := renderer.ui_text_width(prompt)

	line_h := font_h + 6
	y := bar.pos.y - 10 - line_h
	for &line in c.log {
		if line.len == 0 do break
		a := f32(1) if c.open else min(line.t, 1)
		if a <= 0 do continue
		s := string(line.buf[:line.len])
		x := bar.pos.x + 10
		col1, _, col2 := strings.partition(s, "\t")

		switch line.kind {
		case .Input:
			renderer.rect_screen({bar.pos.x, y - 3}, {bar.size.x, line_h}, {0.05, 0.12, 0.2, 0.75 * a})
			renderer.rect_screen({bar.pos.x, y - 3}, {3, line_h}, with_alpha(COL_PLAYER, a))
			renderer.draw_ui_text(prompt, {x, y}, with_alpha(COL_PLAYER, a))
		case .Output:
			renderer.rect_screen({bar.pos.x, y - 3}, {bar.size.x, line_h}, {0.02, 0.03, 0.08, 0.6 * a})
		}
		renderer.draw_ui_text(col1, {x + indent, y}, with_alpha(line.col, a))
		if col2 != "" do renderer.draw_ui_text(col2, {x + indent + CONSOLE_COL2, y}, with_alpha(COL_WHITE, 0.7 * a))
		y -= line_h
	}

	if !c.open do return
	panel_draw(bar, {0.02, 0.03, 0.08, 0.85}, with_alpha(COL_PLAYER, 0.8), 2)
	text := string(c.buf[:c.len])
	pos := bar.pos + Vec2{10, 8}
	renderer.draw_ui_text(prompt, pos, COL_PLAYER)
	renderer.draw_ui_text(text, pos + {indent, 0}, COL_WHITE)
	if int(c.blink * 2) % 2 == 0 {
		x := pos.x + indent + renderer.ui_text_width(text) + 1
		renderer.rect_screen({x, pos.y}, {2, font_h}, COL_PLAYER)
	}
}
