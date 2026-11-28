package renderer

import "core:math"
import mu "vendor:microui"

// 5x7 bitmap font; bit 4 of each row is the leftmost column.

GLYPH_W     :: 5
GLYPH_H     :: 7
GLYPH_ADV   :: GLYPH_W + 1

@(private, rodata)
FONT_LETTERS := [26][GLYPH_H]u8{
	{0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001}, // A
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110}, // B
	{0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110}, // C
	{0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110}, // D
	{0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111}, // E
	{0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000}, // F
	{0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111}, // G
	{0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001}, // H
	{0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110}, // I
	{0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100}, // J
	{0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001}, // K
	{0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111}, // L
	{0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001}, // M
	{0b10001, 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001}, // N
	{0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110}, // O
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000}, // P
	{0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101}, // Q
	{0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001}, // R
	{0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110}, // S
	{0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100}, // T
	{0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110}, // U
	{0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100}, // V
	{0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b10101, 0b01010}, // W
	{0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001}, // X
	{0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100}, // Y
	{0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111}, // Z
}

@(private, rodata)
FONT_DIGITS := [10][GLYPH_H]u8{
	{0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110},
	{0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110},
	{0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111},
	{0b11111, 0b00010, 0b00100, 0b00010, 0b00001, 0b10001, 0b01110},
	{0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010},
	{0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110},
	{0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110},
	{0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000},
	{0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110},
	{0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100},
}

@(private)
glyph :: proc(c: u8) -> (rows: [GLYPH_H]u8, ok: bool) {
	switch c {
	case 'A' ..= 'Z': return FONT_LETTERS[c - 'A'], true
	case 'a' ..= 'z': return FONT_LETTERS[c - 'a'], true
	case '0' ..= '9': return FONT_DIGITS[c - '0'], true
	case '-':         return {0, 0, 0, 0b11111, 0, 0, 0}, true
	case ':':         return {0, 0b01100, 0b01100, 0, 0b01100, 0b01100, 0}, true
	case '<':         return {0b00010, 0b00100, 0b01000, 0b10000, 0b01000, 0b00100, 0b00010}, true
	case '?':         return {0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0, 0b00100}, true
	case '>':         return {0b01000, 0b00100, 0b00010, 0b00001, 0b00010, 0b00100, 0b01000}, true
	case '/':         return {0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000}, true
	case '+':         return {0, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0}, true
	case '%':         return {0b11000, 0b11001, 0b00010, 0b00100, 0b01000, 0b10011, 0b00011}, true
	case '(':         return {0b00010, 0b00100, 0b01000, 0b01000, 0b01000, 0b00100, 0b00010}, true
	case ')':         return {0b01000, 0b00100, 0b00010, 0b00010, 0b00010, 0b00100, 0b01000}, true
	}
	return {}, false
}

text_width :: proc(s: string, px: f32) -> f32 {
	return f32(len(s)) * GLYPH_ADV * px - px
}

draw_text :: proc(s: string, top_left: Vec2, px: f32, color: Color) {
	x := top_left.x
	for i in 0 ..< len(s) {
		if rows, ok := glyph(s[i]); ok {
			for row, ry in rows {
				for cx in 0 ..< GLYPH_W {
					if (row >> uint(GLYPH_W - 1 - cx)) & 1 == 0 do continue
					sp := Vec2{x + f32(cx) * px + px * 0.5, top_left.y + f32(ry) * px + px * 0.5}
					push_screen(.Box, sp, {px, px}, color)
				}
			}
		}
		x += GLYPH_ADV * px
	}
}

draw_text_centered :: proc(s: string, top_center: Vec2, px: f32, color: Color) {
	draw_text(s, {top_center.x - text_width(s, px) * 0.5, top_center.y}, px, color)
}

// Proportional ASCII font from microui's built-in atlas, for free-form text the 5x7 font cannot show.
UI_FONT_H :: 17

@(private)
ui_glyph :: proc(c: u8) -> mu.Rect {
	ch := c if c >= ' ' && c <= '~' else '?'
	return mu.default_atlas[mu.DEFAULT_ATLAS_FONT + int(ch)]
}

ui_text_width :: proc(s: string, scale: f32 = 1) -> f32 {
	w: i32
	for i in 0 ..< len(s) do w += ui_glyph(s[i]).w
	return f32(w) * scale
}

// Snaps to whole points so nearest sampling never splits a texel.
draw_ui_text :: proc(s: string, top_left: Vec2, color: Color, scale: f32 = 1) {
	x, y := math.round(top_left.x), math.round(top_left.y)
	for i in 0 ..< len(s) {
		r := ui_glyph(s[i])
		size := Vec2{f32(r.w), f32(r.h)} * scale
		if s[i] != ' ' {
			push_instance(
				Instance {
					pos = screen_to_world({x, y} + size * 0.5),
					size = size,
					dir = {1, 0},
					kind = .Glyph,
					color = color,
					uv = {f32(r.x), f32(r.y), f32(r.w), f32(r.h)},
				},
			)
		}
		x += size.x
	}
}
