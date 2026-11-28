package main

import "core:sync"
import "core:thread"
import "core:time"
import "game"
import "platform"
import "renderer"

WINDOW_WIDTH :: 1280
WINDOW_HEIGHT :: 800
WINDOW_TITLE :: "Neon Arena"

TARGET_FPS :: 120
LOGIC_FPS :: 2 * TARGET_FPS
FRAME_DT :: 1.0 / f64(TARGET_FPS)
LOGIC_DT :: 1.0 / f64(LOGIC_FPS)

// After a stall, resume instead of fast-forwarding.
MAX_LOGIC_LAG :: LOGIC_DT

main :: proc() {
	if !platform.init(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE) do return
	defer platform.shutdown()

	// Surface creation touches AppKit, so init stays on the main thread; only drawing moves to the render thread.
	renderer.init(platform.window_handle())
	defer renderer.shutdown()

	g: game.Game
	game.init(&g, {WINDOW_WIDTH, WINDOW_HEIGHT})
	defer game.destroy(&g)

	quit: bool
	render_thread := thread.create_and_start_with_poly_data(&quit, render_loop)

	// GLFW input and window calls must run on the main thread, so game logic lives here.
	next := platform.time()
	for !platform.should_close() {
		defer free_all(context.temp_allocator)

		input := platform.poll()
		game.update(&g, input, f32(LOGIC_DT))

		renderer.begin_frame(g.cam_render, g.window_size, g.time, platform.framebuffer_size())
		game.draw(&g)
		renderer.publish_frame()

		next += LOGIC_DT
		now := platform.time()
		if next > now {
			time.sleep(time.Duration((next - now) * f64(time.Second)))
		} else if now - next > MAX_LOGIC_LAG {
			next = now
		}
	}

	sync.atomic_store(&quit, true)
	thread.join(render_thread)
	thread.destroy(render_thread)
}

render_loop :: proc(quit: ^bool) {
	next := platform.time()
	for !sync.atomic_load(quit) {
		// Also paces hidden windows, where presenting returns immediately and would otherwise spin a core.
		renderer.render_frame()

		next += FRAME_DT
		now := platform.time()
		if next > now {
			time.sleep(time.Duration((next - now) * f64(time.Second)))
		} else {
			// A late frame is never caught up: bursting frames would only queue behind vsync.
			next = now
		}
	}
}
