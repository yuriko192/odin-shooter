package game

import "core:math"
import "core:math/rand"
import "../renderer"

Cell :: [2]int

Dir :: enum {
	North,
	East,
	South,
	West,
}

@(rodata)
DIR_STEP := [Dir]Cell {
	.North = {0, -1},
	.East  = {1, 0},
	.South = {0, 1},
	.West  = {-1, 0},
}

Room_Kind :: enum {
	Normal,
	Start,
	Boss,
}

Room_State :: enum {
	Unvisited,
	Active,
	Cleared,
}

Room :: struct {
	cell:    Cell,
	kind:    Room_Kind,
	state:   Room_State,
	depth:   int,
	doors:   [Dir]bool,
	visited: bool,
}

Corridor :: struct {
	// Reaches CORRIDOR_OVERLAP into both rooms so the walkable rects overlap at each doorway.
	rect: Rect,
	a, b: int,
}

Level :: struct {
	rooms:     [dynamic]Room,
	corridors: [dynamic]Corridor,
	grid:      [GRID_SIZE][GRID_SIZE]int, // room index, -1 when empty
	// Rebuilt whenever doors seal or open, so per-entity collision never filters corridors.
	open:      [dynamic]Rect,
	current:   int, // room the player was last inside
	active:    int, // room with sealed doors, -1 when none
	to_spawn:  int,
	spawn_cd:  f32,
}

START_CELL :: Cell{GRID_SIZE / 2, GRID_SIZE / 2}

level_destroy :: proc(lv: ^Level) {
	delete(lv.rooms)
	delete(lv.corridors)
	delete(lv.open)
}

level_generate :: proc(lv: ^Level) {
	clear(&lv.rooms)
	clear(&lv.corridors)
	for &row in lv.grid do for &c in row do c = -1
	lv.active = -1
	lv.to_spawn = 0

	start := add_room(lv, START_CELL, .Start, -1)
	lv.rooms[start].state = .Cleared
	lv.rooms[start].visited = true
	lv.current = start

	// Carving the boss path first guarantees the border cell is reachable before branches can crowd it out.
	boss := random_border_cell()
	cur := start
	for lv.rooms[cur].cell != boss {
		c := lv.rooms[cur].cell
		delta := boss - c
		step: Cell
		// Weighting the axis by remaining distance makes the path wander instead of forming an L.
		if rand.int_max(abs(delta.x) + abs(delta.y)) < abs(delta.x) {
			step = {1 if delta.x > 0 else -1, 0}
		} else {
			step = {0, 1 if delta.y > 0 else -1}
		}
		next := c + step
		cur = add_room(lv, next, .Boss if next == boss else .Normal, cur)
	}

	// Branches never grow from the boss room, so it stays a dead end with a single door.
	for attempts := 0; len(lv.rooms) < ROOM_COUNT && attempts < 1000; attempts += 1 {
		parent := rand.int_max(len(lv.rooms))
		if lv.rooms[parent].kind == .Boss do continue
		next := lv.rooms[parent].cell + DIR_STEP[rand.choice_enum(Dir)]
		if !in_grid(next) || lv.grid[next.y][next.x] >= 0 do continue
		add_room(lv, next, .Normal, parent)
	}

	level_rebuild_open(lv)
}

@(private = "file")
random_border_cell :: proc() -> Cell {
	i := rand.int_max(GRID_SIZE)
	edge := GRID_SIZE - 1 if rand.float32() < 0.5 else 0
	return {i, edge} if rand.float32() < 0.5 else {edge, i}
}

@(private = "file")
add_room :: proc(lv: ^Level, cell: Cell, kind: Room_Kind, parent: int) -> int {
	idx := len(lv.rooms)
	room := Room{cell = cell, kind = kind}
	if parent >= 0 {
		pc := lv.rooms[parent].cell
		for d in Dir {
			if pc + DIR_STEP[d] != cell do continue
			lv.rooms[parent].doors[d] = true
			room.doors[Dir((int(d) + 2) % 4)] = true
		}
		room.depth = lv.rooms[parent].depth + 1
		append(&lv.corridors, Corridor{rect = corridor_rect(pc, cell), a = parent, b = idx})
	}
	append(&lv.rooms, room)
	lv.grid[cell.y][cell.x] = idx
	return idx
}

in_grid :: proc(c: Cell) -> bool {
	return c.x >= 0 && c.x < GRID_SIZE && c.y >= 0 && c.y < GRID_SIZE
}

room_at :: proc(lv: ^Level, c: Cell) -> int {
	return lv.grid[c.y][c.x] if in_grid(c) else -1
}

room_center :: proc(cell: Cell) -> Vec2 {
	return Vec2{f32(cell.x - START_CELL.x), f32(cell.y - START_CELL.y)} * CELL_SPACING
}

room_rect :: proc(room: Room) -> Rect {
	return {room_center(room.cell) - ROOM_HALF, ROOM_HALF * 2}
}

cell_of :: proc(pos: Vec2) -> Cell {
	return {int(math.round(pos.x / CELL_SPACING.x)) + START_CELL.x, int(math.round(pos.y / CELL_SPACING.y)) + START_CELL.y}
}

@(private = "file")
corridor_rect :: proc(a, b: Cell) -> Rect {
	ca, cb := room_center(a), room_center(b)
	lo, hi := ca, cb
	if cb.x + cb.y < ca.x + ca.y do lo, hi = cb, ca
	if a.y == b.y {
		x0 := lo.x + ROOM_HALF.x - CORRIDOR_OVERLAP
		x1 := hi.x - ROOM_HALF.x + CORRIDOR_OVERLAP
		return {{x0, lo.y - DOOR_HALF}, {x1 - x0, DOOR_HALF * 2}}
	}
	y0 := lo.y + ROOM_HALF.y - CORRIDOR_OVERLAP
	y1 := hi.y - ROOM_HALF.y + CORRIDOR_OVERLAP
	return {{lo.x - DOOR_HALF, y0}, {DOOR_HALF * 2, y1 - y0}}
}

// The corridor part between the two room walls.
@(private = "file")
corridor_gap :: proc(c: Corridor) -> Rect {
	r := c.rect
	if r.size.x > r.size.y {
		r.pos.x += CORRIDOR_OVERLAP
		r.size.x -= CORRIDOR_OVERLAP * 2
	} else {
		r.pos.y += CORRIDOR_OVERLAP
		r.size.y -= CORRIDOR_OVERLAP * 2
	}
	return r
}

level_rebuild_open :: proc(lv: ^Level) {
	clear(&lv.open)
	for room in lv.rooms do append(&lv.open, room_rect(room))
	for c in lv.corridors {
		if c.a != lv.active && c.b != lv.active do append(&lv.open, c.rect)
	}
}

rect_inset :: proc(r: Rect, m: f32) -> Rect {
	return {r.pos + Vec2{m, m}, r.size - Vec2{m, m} * 2}
}

// Inclusive on all edges, unlike rect_contains, so a point clamped onto an edge still counts as inside.
rect_holds :: proc(r: Rect, p: Vec2) -> bool {
	return p.x >= r.pos.x && p.x <= r.pos.x + r.size.x && p.y >= r.pos.y && p.y <= r.pos.y + r.size.y
}

rect_clamp :: proc(r: Rect, p: Vec2) -> Vec2 {
	return {clamp(p.x, r.pos.x, r.pos.x + r.size.x), clamp(p.y, r.pos.y, r.pos.y + r.size.y)}
}

level_point_open :: proc(lv: ^Level, p: Vec2) -> bool {
	for r in lv.open do if rect_holds(r, p) do return true
	return false
}

// Moves a circle of radius r from `from` toward `to` through open space, sliding along walls.
level_move :: proc(lv: ^Level, from, to: Vec2, r: f32) -> Vec2 {
	for o in lv.open do if rect_holds(rect_inset(o, r), to) do return to
	for o in lv.open {
		ir := rect_inset(o, r)
		if rect_holds(ir, from) do return rect_clamp(ir, to)
	}
	// Reached only when something pushed the circle out of open space, such as enemy separation.
	best := to
	best_d := max(f32)
	for o in lv.open {
		p := rect_clamp(rect_inset(o, r), to)
		d := (p.x - to.x) * (p.x - to.x) + (p.y - to.y) * (p.y - to.y)
		if d < best_d do best, best_d = p, d
	}
	return best
}

level_draw :: proc(g: ^Game) {
	lv := &g.level
	grid_col := Color{0.15, 0.25, 0.5, 0.6}
	wall_col := Color{0.3, 0.6, 1.0, 0.9}

	for c in lv.corridors {
		r := corridor_gap(c)
		renderer.push(.Grid, rect_center(r), r.size, grid_col)
		x0, y0 := r.pos.x, r.pos.y
		x1, y1 := r.pos.x + r.size.x, r.pos.y + r.size.y
		if r.size.x > r.size.y {
			wall_line({x0, y0}, {x1, y0}, wall_col)
			wall_line({x0, y1}, {x1, y1}, wall_col)
		} else {
			wall_line({x0, y0}, {x0, y1}, wall_col)
			wall_line({x1, y0}, {x1, y1}, wall_col)
		}
	}

	for room, i in lv.rooms {
		rr := room_rect(room)
		c := rect_center(rr)
		renderer.push(.Grid, c, rr.size, grid_col)
		col := with_alpha(COL_BOSS, 0.9) if room.kind == .Boss else wall_col
		sealed := i == lv.active
		pulse := 0.6 + 0.4 * math.sin(g.time * 8)
		for d in Dir {
			step := DIR_STEP[d]
			normal := Vec2{f32(step.x), f32(step.y)}
			along := Vec2{-normal.y, normal.x}
			half_len := abs(along.x) * ROOM_HALF.x + abs(along.y) * ROOM_HALF.y
			mid := c + normal * ROOM_HALF
			if !room.doors[d] {
				wall_line(mid - along * half_len, mid + along * half_len, col)
				continue
			}
			wall_line(mid - along * half_len, mid - along * DOOR_HALF, col)
			wall_line(mid + along * DOOR_HALF, mid + along * half_len, col)
			if sealed {
				renderer.push(.Glow, mid, Vec2{DOOR_HALF, DOOR_HALF} * 3, with_alpha(COL_CHASER, 0.3 * pulse))
				wall_line(mid - along * DOOR_HALF, mid + along * DOOR_HALF, with_alpha(COL_CHASER, pulse), 10)
			}
		}
	}
}

@(private = "file")
wall_line :: proc(a, b: Vec2, col: Color, thickness: f32 = 6) {
	size := Vec2{abs(b.x - a.x) + thickness, abs(b.y - a.y) + thickness}
	renderer.push(.Box, (a + b) * 0.5, size, col)
}
