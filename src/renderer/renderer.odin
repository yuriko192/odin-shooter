package renderer

import "base:runtime"
import "core:fmt"
import "core:sync"
import mu "vendor:microui"
import "vendor:wgpu"

SHADER :: #load("../../assets/shaders/shapes.wgsl", string)

CLEAR_COLOR :: wgpu.Color{0.015, 0.015, 0.04, 1}

@(private)
Uniforms :: struct {
	cam:  Vec2,
	half: Vec2,
	time: f32,
	_:    [3]f32,
}

@(private)
GPU :: struct {
	instance:     wgpu.Instance,
	surface:      wgpu.Surface,
	adapter:      wgpu.Adapter,
	device:       wgpu.Device,
	queue:        wgpu.Queue,
	config:       wgpu.SurfaceConfiguration,
	pipeline:     wgpu.RenderPipeline,
	uniform_buf:  wgpu.Buffer,
	instance_buf: wgpu.Buffer,
	bind_group:   wgpu.BindGroup,
	font_tex:     wgpu.Texture,
	font_view:    wgpu.TextureView,
	font_sampler: wgpu.Sampler,
}

@(private)
gpu: GPU

@(private)
setup: struct {
	framebuffer:      [2]i32,
	device_requested: bool,
	done:             bool,
}

// Starts setup; the adapter and device arrive through callbacks, so call `poll_ready` until it reports true.
init :: proc(create_surface: proc(instance: wgpu.Instance) -> wgpu.Surface, framebuffer: [2]i32) {
	gpu.instance = wgpu.CreateInstance(nil)
	gpu.surface = create_surface(gpu.instance)
	setup = {framebuffer = framebuffer}

	wgpu.InstanceRequestAdapter(
		gpu.instance,
		&{compatibleSurface = gpu.surface, powerPreference = .HighPerformance},
		{mode = .AllowProcessEvents, callback = on_adapter},
	)
}

// Browsers deliver the callbacks only between frames, so setup advances one step per call instead of blocking.
poll_ready :: proc() -> bool {
	if setup.done do return true
	when ODIN_OS != .JS do wgpu.InstanceProcessEvents(gpu.instance)
	if gpu.adapter == nil do return false
	if !setup.device_requested {
		setup.device_requested = true
		wgpu.AdapterRequestDevice(
			gpu.adapter,
			&{uncapturedErrorCallbackInfo = {callback = on_device_error}},
			{mode = .AllowProcessEvents, callback = on_device},
		)
	}
	if gpu.device == nil do return false
	finish_init()
	setup.done = true
	return true
}

@(private)
finish_init :: proc() {
	gpu.queue = wgpu.DeviceGetQueue(gpu.device)

	configure_surface(setup.framebuffer)
	create_pipeline()

	gpu.uniform_buf = wgpu.DeviceCreateBuffer(
		gpu.device,
		&{usage = {.Uniform, .CopyDst}, size = size_of(Uniforms)},
	)
	gpu.instance_buf = wgpu.DeviceCreateBuffer(
		gpu.device,
		&{usage = {.Vertex, .CopyDst}, size = MAX_INSTANCES * size_of(Instance)},
	)

	create_font_texture()

	entries := [3]wgpu.BindGroupEntry {
		{binding = 0, buffer = gpu.uniform_buf, size = size_of(Uniforms)},
		{binding = 1, textureView = gpu.font_view},
		{binding = 2, sampler = gpu.font_sampler},
	}
	gpu.bind_group = wgpu.DeviceCreateBindGroup(
		gpu.device,
		&{
			layout = wgpu.RenderPipelineGetBindGroupLayout(gpu.pipeline, 0),
			entryCount = len(entries),
			entries = &entries[0],
		},
	)

	frames_init()
}

shutdown :: proc() {
	frames_destroy()
	wgpu.BindGroupRelease(gpu.bind_group)
	wgpu.SamplerRelease(gpu.font_sampler)
	wgpu.TextureViewRelease(gpu.font_view)
	wgpu.TextureRelease(gpu.font_tex)
	wgpu.BufferRelease(gpu.instance_buf)
	wgpu.BufferRelease(gpu.uniform_buf)
	wgpu.RenderPipelineRelease(gpu.pipeline)
	wgpu.SurfaceUnconfigure(gpu.surface)
	wgpu.QueueRelease(gpu.queue)
	wgpu.DeviceRelease(gpu.device)
	wgpu.AdapterRelease(gpu.adapter)
	wgpu.SurfaceRelease(gpu.surface)
	wgpu.InstanceRelease(gpu.instance)
	gpu = {}
}

render_frame :: proc() {
	sync.lock(&frame_mutex)
	framebuffer := latest_framebuffer
	sync.unlock(&frame_mutex)

	if framebuffer.x == 0 || framebuffer.y == 0 do return
	if u32(framebuffer.x) != gpu.config.width || u32(framebuffer.y) != gpu.config.height {
		gpu.config.width, gpu.config.height = u32(framebuffer.x), u32(framebuffer.y)
		wgpu.SurfaceConfigure(gpu.surface, &gpu.config)
	}

	st := wgpu.SurfaceGetCurrentTexture(gpu.surface)
	switch st.status {
	case .SuccessOptimal, .SuccessSuboptimal:
	case .Timeout, .Outdated, .Lost:
		if st.texture != nil do wgpu.TextureRelease(st.texture)
		wgpu.SurfaceConfigure(gpu.surface, &gpu.config)
		return
	case .Occluded:
		return
	case .Error:
		panic("failed to acquire surface texture")
	}
	// The browser backend never sets a status, so it stays zero and matches no case above.
	defer wgpu.TextureRelease(st.texture)

	take_frame()
	u := Uniforms {
		cam  = front.camera,
		half = front.half_extent,
		time = front.time,
	}
	wgpu.QueueWriteBuffer(gpu.queue, gpu.uniform_buf, 0, &u, size_of(u))
	n := len(front.instances)
	if n > 0 {
		wgpu.QueueWriteBuffer(
			gpu.queue,
			gpu.instance_buf,
			0,
			raw_data(front.instances),
			uint(n * size_of(Instance)),
		)
	}

	view := wgpu.TextureCreateView(st.texture, nil)
	defer wgpu.TextureViewRelease(view)

	enc := wgpu.DeviceCreateCommandEncoder(gpu.device, nil)
	defer wgpu.CommandEncoderRelease(enc)

	att := wgpu.RenderPassColorAttachment {
		view       = view,
		depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
		loadOp     = .Clear,
		storeOp    = .Store,
		clearValue = CLEAR_COLOR,
	}
	pass := wgpu.CommandEncoderBeginRenderPass(
		enc,
		&{colorAttachmentCount = 1, colorAttachments = &att},
	)
	if n > 0 {
		wgpu.RenderPassEncoderSetPipeline(pass, gpu.pipeline)
		wgpu.RenderPassEncoderSetBindGroup(pass, 0, gpu.bind_group)
		wgpu.RenderPassEncoderSetVertexBuffer(
			pass,
			0,
			gpu.instance_buf,
			0,
			u64(n * size_of(Instance)),
		)
		wgpu.RenderPassEncoderDraw(pass, 6, u32(n), 0, 0)
	}
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)

	cmd := wgpu.CommandEncoderFinish(enc, nil)
	defer wgpu.CommandBufferRelease(cmd)
	wgpu.QueueSubmit(gpu.queue, {cmd})
	wgpu.SurfacePresent(gpu.surface)
}

@(private)
configure_surface :: proc(framebuffer: [2]i32) {
	caps, status := wgpu.SurfaceGetCapabilities(gpu.surface, gpu.adapter)
	if status != .Success || caps.formatCount == 0 do panic("surface has no supported formats")
	defer wgpu.SurfaceCapabilitiesFreeMembers(caps)

	// Prefer a non-sRGB format so hand-picked neon colors appear as authored.
	format := caps.formats[0]
	for f in caps.formats[:caps.formatCount] {
		if f == .BGRA8Unorm || f == .RGBA8Unorm {
			format = f
			break
		}
	}

	gpu.config = wgpu.SurfaceConfiguration {
		device      = gpu.device,
		format      = format,
		usage       = {.RenderAttachment},
		width       = u32(framebuffer.x),
		height      = u32(framebuffer.y),
		alphaMode   = caps.alphaModes[0],
		presentMode = .Fifo,
	}
	wgpu.SurfaceConfigure(gpu.surface, &gpu.config)
}

@(private)
create_pipeline :: proc() {
	module := wgpu.DeviceCreateShaderModule(
		gpu.device,
		&{nextInChain = &wgpu.ShaderSourceWGSL{sType = .ShaderSourceWGSL, code = SHADER}},
	)
	defer wgpu.ShaderModuleRelease(module)

	attrs := [7]wgpu.VertexAttribute {
		{format = .Float32x2, offset = u64(offset_of(Instance, pos)), shaderLocation = 0},
		{format = .Float32x2, offset = u64(offset_of(Instance, size)), shaderLocation = 1},
		{format = .Float32, offset = u64(offset_of(Instance, rot)), shaderLocation = 2},
		{format = .Uint32, offset = u64(offset_of(Instance, kind)), shaderLocation = 3},
		{format = .Float32x4, offset = u64(offset_of(Instance, color)), shaderLocation = 4},
		{format = .Float32x2, offset = u64(offset_of(Instance, dir)), shaderLocation = 5},
		{format = .Float32x4, offset = u64(offset_of(Instance, uv)), shaderLocation = 6},
	}
	layout := wgpu.VertexBufferLayout {
		stepMode       = .Instance,
		arrayStride    = size_of(Instance),
		attributeCount = len(attrs),
		attributes     = &attrs[0],
	}
	// Premultiplied alpha; the shader emits zero alpha for additive glows.
	blend := wgpu.BlendState {
		color = {operation = .Add, srcFactor = .One, dstFactor = .OneMinusSrcAlpha},
		alpha = {operation = .Add, srcFactor = .One, dstFactor = .OneMinusSrcAlpha},
	}
	target := wgpu.ColorTargetState {
		format    = gpu.config.format,
		blend     = &blend,
		writeMask = wgpu.ColorWriteMaskFlags_All,
	}
	fragment := wgpu.FragmentState {
		module      = module,
		entryPoint  = "fs",
		targetCount = 1,
		targets     = &target,
	}

	gpu.pipeline = wgpu.DeviceCreateRenderPipeline(
		gpu.device,
		&{
			vertex = {module = module, entryPoint = "vs", bufferCount = 1, buffers = &layout},
			fragment = &fragment,
			primitive = {topology = .TriangleList},
			multisample = {count = 1, mask = 0xFFFFFFFF},
		},
	)
}

@(private)
create_font_texture :: proc() {
	size := wgpu.Extent3D{mu.DEFAULT_ATLAS_WIDTH, mu.DEFAULT_ATLAS_HEIGHT, 1}
	gpu.font_tex = wgpu.DeviceCreateTexture(
		gpu.device,
		&{
			usage = {.TextureBinding, .CopyDst},
			dimension = ._2D,
			size = size,
			format = .R8Unorm,
			mipLevelCount = 1,
			sampleCount = 1,
		},
	)
	wgpu.QueueWriteTexture(
		gpu.queue,
		&{texture = gpu.font_tex},
		&mu.default_atlas_alpha[0],
		len(mu.default_atlas_alpha),
		&{bytesPerRow = mu.DEFAULT_ATLAS_WIDTH, rowsPerImage = mu.DEFAULT_ATLAS_HEIGHT},
		&size,
	)
	gpu.font_view = wgpu.TextureCreateView(gpu.font_tex, nil)
	// Nearest keeps the pixel font crisp; text is only drawn at whole-number scales.
	gpu.font_sampler = wgpu.DeviceCreateSampler(
		gpu.device,
		&{
			addressModeU = .ClampToEdge,
			addressModeV = .ClampToEdge,
			addressModeW = .ClampToEdge,
			magFilter = .Nearest,
			minFilter = .Nearest,
			mipmapFilter = .Nearest,
			maxAnisotropy = 1,
		},
	)
}

@(private)
on_adapter :: proc "c" (
	status: wgpu.RequestAdapterStatus,
	adapter: wgpu.Adapter,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	context = runtime.default_context()
	if status != .Success do fmt.panicf("request adapter failed: %s", message)
	gpu.adapter = adapter
}

@(private)
on_device :: proc "c" (
	status: wgpu.RequestDeviceStatus,
	device: wgpu.Device,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	context = runtime.default_context()
	if status != .Success do fmt.panicf("request device failed: %s", message)
	gpu.device = device
}

@(private)
on_device_error :: proc "c" (
	device: ^wgpu.Device,
	type: wgpu.ErrorType,
	message: wgpu.StringView,
	userdata1, userdata2: rawptr,
) {
	context = runtime.default_context()
	fmt.eprintfln("wgpu error (%v): %s", type, message)
}
