package platform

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
