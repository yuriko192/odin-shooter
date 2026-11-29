#+build !js
package platform

import "core:fmt"
import "vendor:glfw"
import "vendor:wgpu"
import "vendor:wgpu/glfwglue"

@(private)
window: glfw.WindowHandle

// Tracked because a non-resizable window cannot be maximized reliably, so bordered mode is a manually sized window.
@(private)
bordered: bool

init :: proc(width, height: i32, title: cstring) -> bool {
	if !glfw.Init() {
		fmt.eprintln("glfw init failed")
		return false
	}
	// WebGPU owns the swapchain, so GLFW must not create a GL context.
	glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API)
	// Size changes only go through the settings menu so the game always knows its window size.
	glfw.WindowHint(glfw.RESIZABLE, glfw.FALSE)
	window = glfw.CreateWindow(width, height, title, nil, nil)
	if window == nil {
		fmt.eprintln("window creation failed")
		glfw.Terminate()
		return false
	}
	glfw.SetCharCallback(window, char_callback)
	glfw.SetKeyCallback(window, key_callback)
	return true
}

shutdown :: proc() {
	glfw.DestroyWindow(window)
	glfw.Terminate()
}

// Surface creation touches AppKit, so it must run on the main thread.
create_surface :: proc(instance: wgpu.Instance) -> wgpu.Surface {
	return glfwglue.GetSurface(instance, window)
}

should_close :: proc() -> bool {
	return bool(glfw.WindowShouldClose(window))
}

request_close :: proc() {
	glfw.SetWindowShouldClose(window, true)
}

time :: proc() -> f64 {
	return glfw.GetTime()
}

// Physical pixel size; differs from the logical window size on HiDPI displays.
framebuffer_size :: proc() -> [2]i32 {
	w, h := glfw.GetFramebufferSize(window)
	return {i32(w), i32(h)}
}

// Logical window size in screen points, the unit game coordinates use. Window managers apply
// size and fullscreen changes asynchronously, so this can change after a setter has returned.
logical_size :: proc() -> [2]i32 {
	w, h := glfw.GetWindowSize(window)
	return {w, h}
}

window_mode :: proc() -> Window_Mode {
	if glfw.GetWindowMonitor(window) != nil do return .Fullscreen
	if bordered do return .Bordered_Fullscreen
	return .Windowed
}

@(private)
current_monitor :: proc() -> glfw.MonitorHandle {
	if m := glfw.GetWindowMonitor(window); m != nil do return m
	wx, wy := glfw.GetWindowPos(window)
	ww, wh := glfw.GetWindowSize(window)
	center := [2]i32{wx + ww / 2, wy + wh / 2}
	for m in glfw.GetMonitors() {
		mode := glfw.GetVideoMode(m)
		if mode == nil do continue
		x, y := glfw.GetMonitorPos(m)
		if center.x >= x && center.x < x + mode.width && center.y >= y && center.y < y + mode.height do return m
	}
	return glfw.GetPrimaryMonitor()
}

// Full resolution of the monitor holding the window, in screen points.
screen_size :: proc() -> [2]i32 {
	m := current_monitor()
	if m == nil do return {}
	mode := glfw.GetVideoMode(m)
	if mode == nil do return {}
	return {mode.width, mode.height}
}

// Work area of the monitor holding the window, so presets never exceed the usable screen.
@(private)
current_workarea :: proc() -> (pos, size: [2]i32) {
	if m := current_monitor(); m != nil {
		x, y, w, h := glfw.GetMonitorWorkarea(m)
		return {x, y}, {w, h}
	}
	ww, wh := glfw.GetWindowSize(window)
	return {}, {ww, wh}
}

// Largest content size that fits on screen once the title bar is accounted for.
max_window_size :: proc() -> [2]i32 {
	_, area := current_workarea()
	_, top, _, _ := glfw.GetWindowFrameSize(window)
	return {area.x, area.y - top}
}

@(private)
leave_fullscreen :: proc(size: [2]i32) {
	if glfw.GetWindowMonitor(window) == nil do return
	pos, area := current_workarea()
	glfw.SetWindowMonitor(window, nil, pos.x + (area.x - size.x) / 2, pos.y + (area.y - size.y) / 2, size.x, size.y, glfw.DONT_CARE)
}

@(private)
place_window :: proc(size: [2]i32) {
	leave_fullscreen(size)
	pos, area := current_workarea()
	glfw.SetWindowSize(window, size.x, size.y)
	_, top, _, _ := glfw.GetWindowFrameSize(window)
	glfw.SetWindowPos(window, pos.x + (area.x - size.x) / 2, pos.y + top + (area.y - size.y - top) / 2)
}

// Read back rather than trusting the request: the OS may clamp the size or pick another video mode.
@(private)
actual_size :: proc() -> [2]i32 {
	w, h := glfw.GetWindowSize(window)
	return {w, h}
}

// Setters return the resulting logical size in screen points, the unit game coordinates use.
set_window_size :: proc(size: [2]i32) -> [2]i32 {
	bordered = false
	place_window(size)
	return actual_size()
}

set_bordered_fullscreen :: proc() -> [2]i32 {
	// Frame size reads zero while fullscreen, so leave first to measure the title bar.
	leave_fullscreen(max_window_size())
	size := max_window_size()
	place_window(size)
	bordered = true
	return actual_size()
}

set_fullscreen :: proc() -> [2]i32 {
	m := current_monitor()
	if m == nil do return actual_size()
	mode := glfw.GetVideoMode(m)
	if mode == nil do return actual_size()
	bordered = false
	// Reusing the desktop video mode avoids a display mode switch.
	glfw.SetWindowMonitor(window, m, 0, 0, mode.width, mode.height, mode.refresh_rate)
	return actual_size()
}
