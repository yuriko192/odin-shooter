struct Uniforms {
    cam:    vec2f,
    extent: vec2f,
    time:   f32,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var font_tex: texture_2d<f32>;
@group(0) @binding(2) var font_smp: sampler;

struct VOut {
    @builtin(position) pos: vec4f,
    @location(0) local: vec2f,
    @location(1) @interpolate(flat) extent: vec2f,
    @location(2) @interpolate(flat) kind: u32,
    @location(3) color: vec4f,
    @location(4) world: vec2f,
    @location(5) uv: vec2f,
};

const SHAPE_BOX:  u32 = 1u;
const SHAPE_RING: u32 = 2u;
const SHAPE_SHIP: u32 = 3u;
const SHAPE_GRID: u32 = 4u;
const SHAPE_GLOW: u32 = 5u;
const SHAPE_GLYPH: u32 = 6u;

// Must match the microui default atlas size.
const FONT_ATLAS: f32 = 128.0;

@vertex
fn vs(
    @builtin(vertex_index) vi: u32,
    @location(0) ipos:  vec2f,
    @location(1) isize: vec2f,
    @location(2) irot:  f32,
    @location(3) ikind: u32,
    @location(4) icol:  vec4f,
    @location(5) idir:  vec2f,
    @location(6) iuv:   vec4f,
) -> VOut {
    var corners = array<vec2f, 6>(
        vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
        vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0),
    );
    let extent = isize * 0.5;
    let local = corners[vi] * extent;
    let l = length(idir);
    let d = select(vec2f(1.0, 0.0), idir / max(l, 1e-5), l > 1e-5);
    let ca = cos(irot);
    let sa = sin(irot);
    // Compose angle and direction so callers can use either one alone.
    let c = ca * d.x - sa * d.y;
    let s = sa * d.x + ca * d.y;
    let world = ipos + vec2f(local.x * c - local.y * s, local.x * s + local.y * c);
    let ndc = (world - u.cam) / u.extent;

    var o: VOut;
    o.pos   = vec4f(ndc.x, -ndc.y, 0.0, 1.0);
    o.local = local;
    o.extent = extent;
    o.kind  = ikind;
    o.color = icol;
    o.world = world;
    o.uv    = (iuv.xy + (corners[vi] * 0.5 + 0.5) * iuv.zw) / FONT_ATLAS;
    return o;
}

@fragment
fn fs(v: VOut) -> @location(0) vec4f {
    let p = v.local;
    let h = v.extent;
    let k = v.kind;

    // All SDFs are evaluated unconditionally: fwidth() must run in uniform control flow.
    let d_circle = length(p) - h.x;

    let r = min(h.x, h.y) * 0.3;
    let q = abs(p) - (h - vec2f(r));
    let d_box = length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - r;

    let d_ring = abs(length(p) - h.x * 0.8) - h.x * 0.14;

    let n = normalize(vec2f(h.y, 2.0 * h.x));
    let d_ship = max(-p.x - h.x, dot(vec2f(p.x - h.x, abs(p.y)), n));

    var d = d_circle;
    d = select(d, d_box,  k == SHAPE_BOX);
    d = select(d, d_ring, k == SHAPE_RING);
    d = select(d, d_ship, k == SHAPE_SHIP);
    let w = max(fwidth(d), 1e-4);
    var a = clamp(0.5 - d / w, 0.0, 1.0);

    let g = clamp(1.0 - length(p / h), 0.0, 1.0);

    let gw = v.world / 64.0;
    let gf = abs(fract(gw - 0.5) - 0.5) / max(fwidth(gw), vec2f(1e-4));
    let grid = 1.0 - min(min(gf.x, gf.y), 1.0);

    a = select(a, g * g * 1.8, k == SHAPE_GLOW);
    a = select(a, grid,  k == SHAPE_GRID);
    // Explicit LOD: implicit-derivative sampling would need uniform control flow like fwidth().
    let glyph = textureSampleLevel(font_tex, font_smp, v.uv, 0.0).r;
    a = select(a, glyph, k == SHAPE_GLYPH);

    let alpha = a * v.color.a;
    // Premultiplied output; glow writes zero alpha so the blend becomes additive.
    let out_a = select(alpha, 0.0, k == SHAPE_GLOW);
    return vec4f(v.color.rgb * alpha, out_a);
}
