package renderer

import "core:sync"

MAX_INSTANCES :: 32768

Vec2 :: [2]f32
Color :: [4]f32

// Must match the SHAPE_* constants in assets/shaders/shapes.wgsl.
Shape :: enum u32 {
	Circle,
	Box,
	Ring,
	Ship,
	Grid,
	Glow,
	Glyph,
}

Instance :: struct {
	pos:   Vec2,
	size:  Vec2,
	rot:   f32,
	dir:   Vec2, // Raw facing vector; the shader normalizes it and composes it with `rot` so the CPU does no trig or sqrt.
	kind:  Shape,
	color: Color,
	// Font atlas rect in texels {x, y, w, h}; only read by .Glyph.
	uv:    [4]f32,
}

Frame :: struct {
	instances:   [dynamic]Instance,
	camera:      Vec2,
	half_extent: Vec2,
	time:        f32,
	framebuffer: [2]i32,
}

// Triple buffer: the game thread fills `back`, `ready` holds the newest finished frame, the render thread draws `front`.
// {back, ready, front}
@(private)
frames: [3]Frame
@(private)
back, ready, front: ^Frame
@(private)
frame_mutex: sync.Mutex
@(private)
has_new: bool
// Read before the swapchain acquire, which must happen before taking `ready` so the freshest frame is drawn.
@(private)
latest_framebuffer: [2]i32

@(private)
frames_init :: proc() {
	for &f in frames do reserve(&f.instances, MAX_INSTANCES)
	back, ready, front = &frames[0], &frames[1], &frames[2]
}

@(private)
frames_destroy :: proc() {
	for &f in frames do delete(f.instances)
}

// Game thread: starts building the next frame.
begin_frame :: proc(cam: Vec2, window_size: Vec2, time: f32, framebuffer: [2]i32) {
	clear(&back.instances)
	back.camera = cam
	back.half_extent = window_size * 0.5
	back.time = time
	back.framebuffer = framebuffer
}

// Game thread: hands the built frame to the render thread, replacing any frame it has not taken yet.
publish_frame :: proc() {
	sync.lock(&frame_mutex)
	back, ready = ready, back
	has_new = true
	latest_framebuffer = ready.framebuffer
	sync.unlock(&frame_mutex)
}

@(private)
take_frame :: proc() {
	sync.lock(&frame_mutex)
	if has_new {
		ready, front = front, ready
		has_new = false
	}
	sync.unlock(&frame_mutex)
}

push :: proc(kind: Shape, pos, size: Vec2, color: Color, rot: f32 = 0) {
	push_instance(
		Instance{pos = pos, size = size, rot = rot, dir = {1, 0}, kind = kind, color = color},
	)
}

// Faces the shape along `dir`; any length works, zero falls back to unrotated.
push_dir :: proc(kind: Shape, pos, size: Vec2, color: Color, dir: Vec2) {
	push_instance(Instance{pos = pos, size = size, dir = dir, kind = kind, color = color})
}

@(private)
push_instance :: proc(inst: Instance) {
	if len(back.instances) >= MAX_INSTANCES do return
	append(&back.instances, inst)
}

screen_to_world :: proc(sp: Vec2) -> Vec2 {
	return back.camera - back.half_extent + sp
}

push_screen :: proc(kind: Shape, pos, size: Vec2, color: Color, rot: f32 = 0) {
	push(kind, screen_to_world(pos), size, color, rot)
}

rect_screen :: proc(top_left, size: Vec2, color: Color) {
	push_screen(.Box, top_left + size * 0.5, size, color)
}
