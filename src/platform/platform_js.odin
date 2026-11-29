package platform

import "core:fmt"
import "core:math"
import "core:sys/wasm/js"
import stdtime "core:time"
import "vendor:wgpu"

// Must match the element ids in web/index.html.
CANVAS_ID :: "canvas"
CANVAS_SELECTOR :: "#" + CANVAS_ID

// Implemented in web/index.html.
foreign import web "neon_web"

@(default_calling_convention = "contextless")
foreign web {
	@(private)
	viewport_size :: proc(out: ^[2]f64) ---
	@(private)
	fullscreen_enter :: proc() ---
	@(private)
	fullscreen_exit :: proc() ---
	@(private)
	fullscreen_active :: proc() -> bool ---
}

@(private)
start: stdtime.Tick
@(private)
mode: Window_Mode
// The mode to fall back to when the browser leaves fullscreen on its own, e.g. on Escape.
@(private)
mode_before_fullscreen: Window_Mode
@(private)
windowed_size: [2]i32
@(private)
applied: struct {
	size:        [2]i32,
	framebuffer: [2]i32,
}

@(private)
keys: struct {
	down:    [Key]bool,
	// Latched so a press and release between two polls still registers.
	pressed: [Key]bool,
	prev:    [Key]bool,
}
@(private)
mouse: struct {
	pos:      [2]f32,
	down:     bool,
	pressed:  bool,
	released: bool,
	prev:     bool,
}
@(private)
pending: struct {
	text:      [TEXT_CAP]u8,
	text_len:  int,
	backspace: int,
}

init :: proc(width, height: i32, title: cstring) -> bool {
	js.set_document_title(string(title))
	start = stdtime.tick_now()
	windowed_size = {width, height}
	// A browser tab has no fixed window to match, so fill it by default.
	mode = .Bordered_Fullscreen
	mode_before_fullscreen = mode

	js.add_window_event_listener(.Key_Down, nil, on_key_down)
	js.add_window_event_listener(.Key_Up, nil, on_key_up)
	js.add_window_event_listener(.Blur, nil, on_blur)
	js.add_window_event_listener(.Mouse_Move, nil, on_mouse_move)
	js.add_window_event_listener(.Mouse_Up, nil, on_mouse_up)
	js.add_event_listener(CANVAS_ID, .Mouse_Down, nil, on_mouse_down)
	js.add_event_listener(CANVAS_ID, .Context_Menu, nil, on_context_menu)
	js.add_document_event_listener(.Fullscreen_Change, nil, on_fullscreen_change)
	js.add_document_event_listener(.Fullscreen_Error, nil, on_fullscreen_change)
	apply_canvas()
	return true
}

shutdown :: proc() {}

create_surface :: proc(instance: wgpu.Instance) -> wgpu.Surface {
	return wgpu.InstanceCreateSurface(
		instance,
		&{
			nextInChain = &wgpu.SurfaceSourceCanvasHTMLSelector {
				sType = .SurfaceSourceCanvasHTMLSelector,
				selector = CANVAS_SELECTOR,
			},
		},
	)
}

should_close :: proc() -> bool {
	return false
}

request_close :: proc() {}

time :: proc() -> f64 {
	return stdtime.duration_seconds(stdtime.tick_since(start))
}

framebuffer_size :: proc() -> [2]i32 {
	return applied.framebuffer
}

// Logical canvas size in CSS pixels, the unit game coordinates use. Unlike native, the browser can change it at any time.
logical_size :: proc() -> [2]i32 {
	return applied.size
}

window_mode :: proc() -> Window_Mode {
	return mode
}

screen_size :: proc() -> [2]i32 {
	r := js.window_get_rect()
	return {i32(r.width), i32(r.height)}
}

max_window_size :: proc() -> [2]i32 {
	v: [2]f64
	viewport_size(&v)
	return {i32(v.x), i32(v.y)}
}

set_window_size :: proc(size: [2]i32) -> [2]i32 {
	leave_fullscreen()
	mode = .Windowed
	windowed_size = size
	apply_canvas()
	return applied.size
}

set_bordered_fullscreen :: proc() -> [2]i32 {
	leave_fullscreen()
	mode = .Bordered_Fullscreen
	apply_canvas()
	return applied.size
}

// The browser grants fullscreen asynchronously, so the size returned is the pre-fullscreen one until it takes effect.
set_fullscreen :: proc() -> [2]i32 {
	if mode != .Fullscreen do mode_before_fullscreen = mode
	mode = .Fullscreen
	fullscreen_enter()
	apply_canvas()
	return applied.size
}

@(private)
leave_fullscreen :: proc() {
	if fullscreen_active() do fullscreen_exit()
}

// Resizes the canvas to follow the mode and the browser viewport; the drawing buffer matches physical pixels.
@(private)
apply_canvas :: proc() {
	size := windowed_size if mode == .Windowed else max_window_size()
	dpr := js.device_pixel_ratio()
	fb := [2]i32{i32(math.round(f64(size.x) * dpr)), i32(math.round(f64(size.y) * dpr))}
	if size == applied.size && fb == applied.framebuffer do return
	if size != applied.size {
		js.set_element_style(CANVAS_ID, "width", fmt.tprintf("%dpx", size.x))
		js.set_element_style(CANVAS_ID, "height", fmt.tprintf("%dpx", size.y))
	}
	if fb != applied.framebuffer {
		js.set_element_key_f64(CANVAS_ID, "width", f64(fb.x))
		js.set_element_key_f64(CANVAS_ID, "height", f64(fb.y))
	}
	applied = {size, fb}
}

poll :: proc() -> (input: Input) {
	apply_canvas()
	input.text = pending.text
	input.text_len = pending.text_len
	input.backspace = pending.backspace
	pending = {}
	for k in Key {
		input.down[k] = keys.down[k]
		input.pressed[k] = keys.pressed[k] || (keys.down[k] && !keys.prev[k])
		keys.prev[k] = keys.down[k]
	}
	keys.pressed = {}
	input.mouse = mouse.pos
	input.mouse_left = mouse.down
	input.mouse_left_pressed = mouse.pressed || (mouse.down && !mouse.prev)
	input.mouse_left_released = mouse.released || (!mouse.down && mouse.prev)
	mouse.prev = mouse.down
	mouse.pressed, mouse.released = false, false
	return
}

@(private)
key_from_code :: proc(code: string) -> (Key, bool) {
	switch code {
	case "KeyW":       return .W, true
	case "KeyA":       return .A, true
	case "KeyS":       return .S, true
	case "KeyD":       return .D, true
	case "ArrowUp":    return .Up, true
	case "ArrowDown":  return .Down, true
	case "ArrowLeft":  return .Left, true
	case "ArrowRight": return .Right, true
	case "Space":      return .Space, true
	case "ShiftLeft":  return .Left_Shift, true
	case "KeyR":       return .R, true
	case "Escape":     return .Escape, true
	case "Enter":      return .Enter, true
	case "KeyM":       return .M, true
	case "Tab":        return .Tab, true
	}
	return nil, false
}

@(private)
on_key_down :: proc(e: js.Event) {
	// Leave browser shortcuts such as reload and devtools alone.
	if e.key.ctrl || e.key.meta || e.key.alt do return
	handled := false
	if k, ok := key_from_code(e.key.code); ok {
		if !keys.down[k] do keys.pressed[k] = true
		keys.down[k] = true
		handled = true
	}
	if e.key.code == "Backspace" {
		pending.backspace += 1
		handled = true
	}
	if len(e.key.key) == 1 && e.key.key[0] >= ' ' && e.key.key[0] <= '~' {
		if pending.text_len < TEXT_CAP {
			pending.text[pending.text_len] = e.key.key[0]
			pending.text_len += 1
		}
		handled = true
	}
	// Stops Tab moving focus, Space and arrows scrolling, and '/' opening Firefox's quick find.
	if handled do js.event_prevent_default()
}

@(private)
on_key_up :: proc(e: js.Event) {
	if k, ok := key_from_code(e.key.code); ok do keys.down[k] = false
}

// Key and button releases are lost while the page is unfocused, so nothing may stay held.
@(private)
on_blur :: proc(e: js.Event) {
	keys.down = {}
	if mouse.down do mouse.released = true
	mouse.down = false
}

@(private)
on_mouse_move :: proc(e: js.Event) {
	r := js.get_bounding_client_rect(CANVAS_ID)
	mouse.pos = {f32(f64(e.mouse.client.x) - r.x), f32(f64(e.mouse.client.y) - r.y)}
}

@(private)
on_mouse_down :: proc(e: js.Event) {
	if e.mouse.button != 0 do return
	on_mouse_move(e)
	if !mouse.down do mouse.pressed = true
	mouse.down = true
	js.event_prevent_default()
}

@(private)
on_mouse_up :: proc(e: js.Event) {
	if e.mouse.button != 0 || !mouse.down do return
	on_mouse_move(e)
	mouse.down = false
	mouse.released = true
}

@(private)
on_context_menu :: proc(e: js.Event) {
	js.event_prevent_default()
}

// Also handles a refused request, which leaves the page as it was.
@(private)
on_fullscreen_change :: proc(e: js.Event) {
	if mode == .Fullscreen && !fullscreen_active() do mode = mode_before_fullscreen
}
