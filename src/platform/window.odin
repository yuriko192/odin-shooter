package platform

// A browser tab cannot be closed by its page, so the web build has no way to quit.
CAN_QUIT :: ODIN_OS != .JS

Window_Mode :: enum {
	Windowed,
	// Maximized with the title bar kept, filling the monitor's work area; on the web, filling the browser tab.
	Bordered_Fullscreen,
	Fullscreen,
}
