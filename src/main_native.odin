#+build !js
package main

import "core:sync"
import "core:thread"
import "core:time"
import "game"
import "platform"
import "renderer"

main :: proc() {
	if !platform.init(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE) do return
	defer platform.shutdown()

	// Surface creation touches AppKit, so init stays on the main thread; only drawing moves to the render thread.
	renderer.init(platform.create_surface, platform.framebuffer_size())
	for !renderer.poll_ready() {}
	defer renderer.shutdown()

	g: game.Game
	game.init(&g, {WINDOW_WIDTH, WINDOW_HEIGHT})
	defer game.destroy(&g)

	quit: bool
	render_thread := thread.create_and_start_with_poly_data(&quit, render_loop)

	// GLFW input and window calls must run on the main thread, so game logic lives here.
	now := platform.time()
	for !platform.should_close() {
		defer free_all(context.temp_allocator)

		next := now + LOGIC_DT
		input := platform.poll()
		// The window manager may resize the window after a mode change has returned, e.g. entering fullscreen.
		size := platform.logical_size()
		g.window_size = {f32(size.x), f32(size.y)}
		game.update(&g, input, f32(LOGIC_DT))

		renderer.begin_frame(g.cam_render, g.window_size, g.time, platform.framebuffer_size())
		game.draw(&g)
		renderer.publish_frame()

		now = platform.time()
		if next > now {
			time.sleep(time.Duration((next - now) * f64(time.Second)))
			now = next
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
