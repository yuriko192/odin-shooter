package main

WINDOW_WIDTH :: 1280
WINDOW_HEIGHT :: 800
WINDOW_TITLE :: "Neon Arena"

TARGET_FPS :: 120
LOGIC_FPS :: 2 * TARGET_FPS
FRAME_DT :: 1.0 / f64(TARGET_FPS)
LOGIC_DT :: 1.0 / f64(LOGIC_FPS)

// After a stall, resume instead of fast-forwarding.
MAX_LOGIC_LAG :: LOGIC_DT
