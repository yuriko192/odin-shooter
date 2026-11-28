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
	P,
	R,
	Escape,
	Enter,
}

Input :: struct {
	down:               [Key]bool,
	pressed:            [Key]bool,
	mouse:              [2]f32,
	mouse_left:         bool,
	mouse_left_pressed:  bool,
	mouse_left_released: bool,
}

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
	.P          = glfw.KEY_P,
	.R          = glfw.KEY_R,
	.Escape     = glfw.KEY_ESCAPE,
	.Enter      = glfw.KEY_ENTER,
}

@(private)
prev_down: [Key]bool
@(private)
prev_mouse_left: bool

poll :: proc() -> (input: Input) {
	glfw.PollEvents()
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
