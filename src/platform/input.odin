package platform

import "vendor:glfw"

Key :: enum {
	W,
	A,
	S,
	D,
	Up,
	Down,
	Left,
	Right,
	Space,
	Left_Shift,
	R,
	Escape,
	Enter,
	M,
	Tab,
}

Input :: struct {
	down:               [Key]bool,
	pressed:            [Key]bool,
	mouse:              [2]f32,
	mouse_left:         bool,
	mouse_left_pressed:  bool,
	mouse_left_released: bool,
	// Printable ASCII typed since the last poll, in order.
	text:               [TEXT_CAP]u8,
	text_len:           int,
	// Counts key repeats too, so holding backspace keeps deleting.
	backspace:          int,
}

TEXT_CAP :: 32

@(private)
KEY_CODES := [Key]i32{
	.W          = glfw.KEY_W,
	.A          = glfw.KEY_A,
	.S          = glfw.KEY_S,
	.D          = glfw.KEY_D,
	.Up         = glfw.KEY_UP,
	.Down       = glfw.KEY_DOWN,
	.Left       = glfw.KEY_LEFT,
	.Right      = glfw.KEY_RIGHT,
	.Space      = glfw.KEY_SPACE,
	.Left_Shift = glfw.KEY_LEFT_SHIFT,
	.R          = glfw.KEY_R,
	.Escape     = glfw.KEY_ESCAPE,
	.Enter      = glfw.KEY_ENTER,
	.M          = glfw.KEY_M,
	.Tab        = glfw.KEY_TAB,
}

@(private)
prev_down: [Key]bool
@(private)
prev_mouse_left: bool
// Filled by GLFW callbacks during PollEvents, which runs on this same thread.
@(private)
pending: struct {
	text:      [TEXT_CAP]u8,
	text_len:  int,
	backspace: int,
}

@(private)
char_callback :: proc "c" (w: glfw.WindowHandle, codepoint: rune) {
	if codepoint < ' ' || codepoint > '~' do return
	if pending.text_len >= TEXT_CAP do return
	pending.text[pending.text_len] = u8(codepoint)
	pending.text_len += 1
}

@(private)
key_callback :: proc "c" (w: glfw.WindowHandle, key, scancode, action, mods: i32) {
	if key == glfw.KEY_BACKSPACE && (action == glfw.PRESS || action == glfw.REPEAT) do pending.backspace += 1
}

poll :: proc() -> (input: Input) {
	pending = {}
	glfw.PollEvents()
	input.text = pending.text
	input.text_len = pending.text_len
	input.backspace = pending.backspace
	for k in Key {
		down := glfw.GetKey(window, KEY_CODES[k]) == glfw.PRESS
		input.down[k] = down
		input.pressed[k] = down && !prev_down[k]
		prev_down[k] = down
	}
	cx, cy := glfw.GetCursorPos(window)
	input.mouse = {f32(cx), f32(cy)}
	input.mouse_left = glfw.GetMouseButton(window, glfw.MOUSE_BUTTON_LEFT) == glfw.PRESS
	input.mouse_left_pressed = input.mouse_left && !prev_mouse_left
	input.mouse_left_released = !input.mouse_left && prev_mouse_left
	prev_mouse_left = input.mouse_left
	return
}
