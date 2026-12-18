extends RefCounted
# Libreria dei materiali: texture generate da tools/make_assets.py, salvate come PNG in .dat.
static var cache := {}

static func tex(n: String) -> Texture2D:
	var key := "t_" + n
	if cache.has(key): return cache[key]
	var img := Image.new(); img.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/%s.dat" % n))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	cache[key] = t; return t

static func _std(t: String, meters: float, rough := 0.92) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if t != "": m.albedo_texture = tex(t)
	m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
	m.roughness = rough; m.metallic_specular = 0.2
	m.uv1_scale = Vector3.ONE / meters
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func get_mat(k: String) -> Material:
	if cache.has(k): return cache[k]
	var m: Material
	match k:
		"plaster": m = _std("plaster", 3.0)
		"brick": m = _std("brick", 2.2)
		"roof": m = _std("roof", 2.4, 0.85)
		"wood": m = _std("wood", 1.6)
		"floor": m = _std("wood", 2.0)
		"bark": m = _std("bark", 1.4)
		"birch": m = _std("birch", 1.2)
		"rock": m = _std("rock", 3.0)
		"needles": m = _std("needles", 1.6)
		"dirt": m = _std("dirt", 4.0)
		"stone": m = _std("rock", 1.5)
		"metal":
			var s := _std("", 1.0, 0.5); s.metallic = 0.6; m = s
		"plain": m = _std("", 1.0)
		"leaves":
			var s := _std("leaves", 1.0, 0.95)
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; s.alpha_scissor_threshold = 0.45
			s.cull_mode = BaseMaterial3D.CULL_DISABLED; s.uv1_scale = Vector3.ONE
			s.backlight_enabled = false
			m = s
		"tuft":
			var s := _std("grass_tuft", 1.0, 1.0)
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; s.alpha_scissor_threshold = 0.5
			s.cull_mode = BaseMaterial3D.CULL_DISABLED; s.uv1_scale = Vector3.ONE
			m = s
		"terrain": m = _terrain()
		"water": m = _water()
		_: m = _std("", 1.0)
	cache[k] = m
	return m

static func _terrain() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;
uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 uv = wp.xz / 4.0;
	float macro = texture(detail, wp.xz / 70.0).r;
	float macro2 = texture(detail, wp.xz / 23.0 + 0.37).r;
	vec3 g = texture(grass, uv).rgb;
	g = mix(g, texture(grass, wp.xz / 13.7 + 0.21).rgb, 0.45);
	g *= mix(0.78, 1.18, macro) * mix(0.92, 1.06, macro2);
	vec3 d = texture(dirt, wp.xz / 3.2).rgb * mix(0.85, 1.1, macro2);
	vec3 m = texture(mud, wp.xz / 3.0).rgb;
	float r = clamp(COLOR.r + (macro2 - 0.5) * 0.5 * step(0.05, COLOR.r), 0.0, 1.0);
	vec3 c = mix(g, d, smoothstep(0.25, 0.75, r));
	c = mix(c, m, smoothstep(0.2, 0.8, COLOR.g));
	ALBEDO = c;
	ROUGHNESS = 0.96;
	SPECULAR = 0.15;
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("grass", tex("grass")); m.set_shader_parameter("dirt", tex("dirt"))
	m.set_shader_parameter("mud", tex("mud")); m.set_shader_parameter("detail", tex("detail"))
	return m

static func _water() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 f = vec2(TIME * 0.018, TIME * 0.011);
	float a = texture(detail, wp.xz / 9.0 + f).r;
	float b = texture(detail, wp.xz / 5.3 - f * 1.3).r;
	float ax = texture(detail, wp.xz / 9.0 + f + vec2(0.004, 0.0)).r;
	float az = texture(detail, wp.xz / 9.0 + f + vec2(0.0, 0.004)).r;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3((a - ax) * 6.0, 1.0, (a - az) * 6.0)), 0.0)).xyz);
	vec3 deep = vec3(0.10, 0.17, 0.15);
	vec3 shallow = vec3(0.24, 0.32, 0.26);
	ALBEDO = mix(deep, shallow, a * 0.6 + b * 0.4);
	ROUGHNESS = 0.08;
	SPECULAR = 0.7;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALPHA = clamp(0.78 + fres * 0.2, 0.0, 0.97);
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("detail", tex("detail"))
	return m
