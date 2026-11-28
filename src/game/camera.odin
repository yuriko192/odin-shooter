package game

import "core:math"
import "core:math/linalg"

camera_update :: proc(g: ^Game, mouse_world: Vec2, dt: f32) {
	// Lead slightly toward the cursor so the player sees where they aim.
	target := g.player.pos + (mouse_world - g.player.pos) * 0.15
	g.cam = linalg.lerp(g.cam, target, smooth(8, dt))
	g.shake *= math.exp(-dt * 10)
	g.cam_render = g.cam + rand_dir() * g.shake
}
