package main

import "game"
import "platform"
import "renderer"

// Long enough to catch up a slow display's frame, short enough that returning to a hidden tab does not fast-forward the run.
MAX_FRAME_LAG :: 0.1

@(private = "file")
g: game.Game
@(private = "file")
lag: f64

// Returns right after setup: the browser owns the loop and drives it through `step`.
main :: proc() {
	if !platform.init(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE) do return
	renderer.init(platform.create_surface, platform.framebuffer_size())
	game.init(&g, to_vec2(platform.logical_size()))
}

// Called by odin.js once per animation frame. There are no threads, so logic and drawing share it.
@(export)
step :: proc(dt: f64) -> (keep_going: bool) {
	defer free_all(context.temp_allocator)
	if !renderer.poll_ready() do return true

	lag = min(lag + dt, MAX_FRAME_LAG)
	for lag >= LOGIC_DT {
		lag -= LOGIC_DT
		input := platform.poll()
		// The browser resizes the canvas behind the game's back, e.g. when the tab resizes or fullscreen ends.
		g.window_size = to_vec2(platform.logical_size())
		game.update(&g, input, f32(LOGIC_DT))
	}

	renderer.begin_frame(g.cam_render, g.window_size, g.time, platform.framebuffer_size())
	game.draw(&g)
	renderer.publish_frame()
	renderer.render_frame()
	return true
}

@(private = "file")
to_vec2 :: proc(v: [2]i32) -> [2]f32 {
	return {f32(v.x), f32(v.y)}
}
