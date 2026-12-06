extends CanvasLayer
## HOOD Mod Loader splash, shown right after the game's "made by" intro:
## "HOOD MOD LOADER" + "BY JuCyCaaT" slam in on the beat, then the logo is sprayed on like graffiti in
## 7 pulses that follow the song (times in splash.json). SPACE or ESC skips it.

signal finished

const DIR := "res://hood_modloader/splash/"
const SplashAssets := preload("res://hood_modloader/splash/assets.gd")
const LAYER := 61
const PURPLE := Color(0.62, 0.2, 1.0)
const YELLOW := Color(1.0, 0.83, 0.1)

const REVEAL_SHADER := """
shader_type canvas_item;
uniform float reveal : hint_range(0.0, 1.0) = 0.0;
uniform float flash = 0.0;
uniform float seed = 3.0;
uniform vec2 rect_size = vec2(1.0);
uniform vec4 overspray : source_color = vec4(0.62, 0.2, 1.0, 1.0);
varying vec2 local;

void vertex() {
	local = VERTEX / rect_size;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.0) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	// where each part of the logo gets sprayed: blotchy patches, centre first
	// smoothstep flattens the noise so each pulse sprays about the same share of the logo
	float m = (smoothstep(0.3, 0.7, fbm(local * 3.2)) * 0.75 + length(local - 0.5) * 0.25) / 0.93;
	float edge = 0.09;
	float t = reveal * (1.0 + edge + 0.1);
	float inside = clamp((t - m) / edge, 0.0, 1.0);
	// spray speckle on the fresh edge
	float dots = step(hash(floor(local * rect_size / 3.0)), inside);
	float a = inside >= 1.0 ? 1.0 : dots * inside;
	float fresh = (1.0 - inside) * dots * step(0.001, inside) + clamp(1.0 - (t - m) / (edge * 2.5), 0.0, 1.0) * step(m, t) * 0.6;
	c.rgb = mix(c.rgb, overspray.rgb, clamp(fresh * flash, 0.0, 0.85));
	c.a *= a;
	COLOR = c;
}
"""

var cfg := {}
var _player: AudioStreamPlayer
var _root: Control
var _stage: Control
var _title: HBoxContainer
var _by: Label
var _texts: Array = []      # [{label, at, done}] sprayed on their beat
var _logo: TextureRect
var _glow: TextureRect
var _hint: Label
var _mat: ShaderMaterial
var _elapsed := 0.0
var _next_pulse := 0
var _last_beat := -1
var _ending := false
var _done := false
var _loops := 0
var _last_t := 0.0
var _music_bus := -1
var _music_was_muted := false
var _assets: SplashAssets
var _logo_image: Image
var _song_bytes := PackedByteArray()


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DIR + "splash.json"))
	cfg = parsed if parsed is Dictionary else {}
	set_process(false)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(background)
	var loading := Label.new()
	loading.text = "Loading splash...  ·  SPACE / ESC to skip"
	loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_root.add_child(loading)
	_assets = SplashAssets.new()
	add_child(_assets)
	_assets.completed.connect(func(logo, song): _on_assets_ready.call_deferred(logo, song), CONNECT_ONE_SHOT)
	_assets.start(cfg)


func _on_assets_ready(logo: PackedByteArray, song: PackedByteArray) -> void:
	if _done or _ending:
		return
	var img := Image.new()
	if logo.is_empty() or song.is_empty() or _decode_logo(img, logo) != OK or img.is_empty():
		var core = get_tree().root.get_node_or_null(^"HoodModLoader")
		if core != null and core.has_method("log_error"):
			core.log_error("splash assets unavailable or invalid; intro skipped")
		_finish()
		return
	_logo_image = img
	_song_bytes = song
	_assets.queue_free()
	_root.queue_free()
	_build()
	_start_song()
	set_process(true)


static func _decode_logo(img: Image, bytes: PackedByteArray) -> Error:
	if bytes.size() >= 3 and bytes[0] == 0xff and bytes[1] == 0xd8 and bytes[2] == 0xff:
		return img.load_jpg_from_buffer(bytes)
	if bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		return img.load_webp_from_buffer(bytes)
	return img.load_png_from_buffer(bytes)


func _f(key: String, fallback: float) -> float:
	return float(cfg.get(key, fallback))


# ------------------------------------------------------------------ build

func _build() -> void:
	_root = Control.new()
	_root.name = "HoodSplash"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(black)

	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_stage)

	var view := get_viewport().get_visible_rect().size
	var logo_h := view.y * 0.5

	# purple glow behind the logo, pulses with the beat
	var grad := Gradient.new()
	grad.set_color(0, Color(PURPLE, 0.55))
	grad.set_color(1, Color(PURPLE, 0.0))
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.5, 0.5)
	gtex.fill_to = Vector2(1.0, 0.5)
	gtex.width = 256
	gtex.height = 256
	_glow = TextureRect.new()
	_glow.texture = gtex
	_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.modulate.a = 0.0
	_stage.add_child(_glow)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(center)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(column)

	# the title, one word per beat ("words" in splash.json), then "BY JuCyCaaT"
	_title = HBoxContainer.new()
	_title.alignment = BoxContainer.ALIGNMENT_CENTER
	_title.add_theme_constant_override("separation", int(view.y * 0.03))
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_title)
	var words: Array = cfg.get("words", [{"text": "HOOD", "at": 3.808}, {"text": "MOD", "at": 4.354}, {"text": "LOADER", "at": 4.899}])
	for w in words:
		var l := _make_label(String(w.get("text", "")), int(view.y * 0.115), Color.WHITE, 22)
		_title.add_child(l)
		_texts.append({"label": l, "at": float(w.get("at", 0.0)), "done": false})
	_by = _make_label(String(cfg.get("by", "BY JuCyCaaT")), int(view.y * 0.06), YELLOW, 14)
	column.add_child(_by)
	_texts.append({"label": _by, "at": _f("by_at", 5.445), "done": false})

	_logo = TextureRect.new()
	_logo.name = "Logo"
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.custom_minimum_size = Vector2(logo_h * 1.08, logo_h)
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.texture = ImageTexture.create_from_image(_logo_image)
	_mat = ShaderMaterial.new()
	_mat.shader = _reveal_shader()
	_mat.set_shader_parameter(&"reveal", 0.0)
	_mat.set_shader_parameter(&"seed", randf() * 10.0)
	_mat.set_shader_parameter(&"overspray", PURPLE)
	_logo.material = _mat
	column.add_child(_logo)

	_hint = Label.new()
	var core = get_tree().root.get_node_or_null(^"HoodModLoader")
	_hint.text = core.tr_text("SPACE  ·  SKIP", false) if core != null else "SPACE  ·  SKIP"
	_hint.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hint.add_theme_font_override("font", UITheme.font_title())
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_right = -28
	_hint.offset_bottom = -20
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hint)


func _make_label(text: String, size: int, color: Color, outline: int) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", UITheme.font_title())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_shadow_color", Color(PURPLE, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(4, size / 14))
	l.add_theme_constant_override("shadow_outline_size", outline + 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = _reveal_shader()
	mat.set_shader_parameter(&"reveal", 0.0)
	mat.set_shader_parameter(&"seed", randf() * 10.0)
	mat.set_shader_parameter(&"overspray", PURPLE)
	l.material = mat
	return l


var _shader: Shader
func _reveal_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = REVEAL_SHADER
	return _shader


func _start_song() -> void:
	var mp3 := AudioStreamMP3.new()
	mp3.data = _song_bytes
	_song_bytes.clear()
	mp3.loop = bool(cfg.get("loop", true))
	_player = AudioStreamPlayer.new()
	_player.stream = mp3
	# the game's menu music shares the Music bus: silence that bus for the splash and play the song on
	# Master at the player's music volume, so the music slider still counts
	_player.volume_db = _f("volume_db", -3.0)
	_music_bus = AudioServer.get_bus_index(&"Music")
	if _music_bus >= 0:
		_music_was_muted = AudioServer.is_bus_mute(_music_bus)
		_player.volume_db += AudioServer.get_bus_volume_db(_music_bus)
		if _music_was_muted:
			_player.volume_db = -80.0
		AudioServer.set_bus_mute(_music_bus, true)
	_player.bus = &"Master"
	add_child(_player)
	_player.play(_f("start", 0.0))


## Seconds into the song (the clock every effect follows).
func _song_time() -> float:
	if _player != null and _player.playing:
		return _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return _f("start", 0.0) + _elapsed


# ------------------------------------------------------------------ timeline

func _process(delta: float) -> void:
	_elapsed += delta
	var logo_rect := _logo.get_global_rect()
	_logo.pivot_offset = _logo.size * 0.5
	_mat.set_shader_parameter(&"rect_size", _logo.size)
	var glow_size := Vector2.ONE * logo_rect.size.y * 1.6
	_glow.size = glow_size
	_glow.position = logo_rect.get_center() - glow_size * 0.5
	for e in _texts:
		var l: Label = e["label"]
		l.pivot_offset = l.size * 0.5
		(l.material as ShaderMaterial).set_shader_parameter(&"rect_size", l.size)
	if _ending:
		return
	var t := _song_time()
	for e in _texts:
		if not bool(e["done"]) and t >= float(e["at"]):
			e["done"] = true
			_spray_text(e["label"])
	var pulses: Array = cfg.get("pulses", [])
	while _next_pulse < pulses.size() and t >= float(pulses[_next_pulse]):
		_next_pulse += 1
		_pulse(_next_pulse, pulses.size())
	# the song loops while we wait for SPACE
	if t < _last_t - 1.0:
		_loops += 1
	_last_t = t
	# after the logo is complete it keeps bouncing on every beat (the beat grid restarts with each loop)
	if _next_pulse >= pulses.size() and not pulses.is_empty() and t >= _f("beats_from", 3.75):
		var beat := _f("beat", 0.5454)
		var n := int(floor((t - float(pulses[0])) / beat)) + _loops * 100000
		if n != _last_beat:
			if _last_beat != -1:
				_bounce(0.045)
			_last_beat = n
	# "hold_until_skip": stays (song looping) until SPACE/ESC; otherwise fades out at fade_at
	if not bool(cfg.get("hold_until_skip", true)) and t >= _f("fade_at", 10.35):
		_end(maxf(_f("end_at", 10.9) - t, 0.25))


## A word sprayed on in one beat: graffiti reveal, overspray flash, a punch and spray dots.
func _spray_text(label: Label) -> void:
	var mat := label.material as ShaderMaterial
	label.scale = Vector2.ONE * 1.18
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter(&"reveal", v), 0.0, 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(v: float) -> void: mat.set_shader_parameter(&"flash", v), 1.0, 0.0, 0.5)
	tw.parallel().tween_property(label, ^"scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_shake(6.0)
	_spray_dots(label.get_global_rect(), 40)


## One spray pass: more of the logo appears, with a punch, a purple overspray flash and spray dots.
func _pulse(index: int, total: int) -> void:
	var target := float(index) / float(total)
	var tw := create_tween()
	tw.tween_method(_set_reveal, _mat.get_shader_parameter(&"reveal"), target, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(_set_flash, 1.0, 0.0, 0.45)
	_bounce(0.09 if index < total else 0.16)
	_shake(5.0 + 2.0 * index)
	_spray_dots(_logo.get_global_rect(), 90 if index == total else 60, 3 if index == total else 1)
	var glow := create_tween()
	glow.tween_property(_glow, ^"modulate:a", 0.35 + 0.65 * target, 0.06)
	glow.tween_property(_glow, ^"modulate:a", 0.25 + 0.45 * target, 0.4)


func _bounce(amount: float) -> void:
	_logo.scale = Vector2.ONE * (1.0 + amount)
	create_tween().tween_property(_logo, ^"scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var g := create_tween()
	g.tween_property(_glow, ^"self_modulate", Color(1.4, 1.4, 1.4), 0.04)
	g.tween_property(_glow, ^"self_modulate", Color.WHITE, 0.3)


func _shake(strength: float) -> void:
	var tw := create_tween()
	for i in 5:
		var k := strength * (1.0 - i / 5.0)
		tw.tween_property(_stage, ^"position", Vector2(randf_range(-k, k), randf_range(-k, k)), 0.03)
	tw.tween_property(_stage, ^"position", Vector2.ZERO, 0.05)


func _spray_dots(r: Rect2, amount: int, bursts := 1) -> void:
	if r.size.x <= 1.0:
		return
	for b in bursts:
		var p := CPUParticles2D.new()
		p.position = r.position + Vector2(randf_range(0.2, 0.8) * r.size.x, randf_range(0.15, 0.85) * r.size.y)
		p.amount = amount
		p.lifetime = 0.7
		p.one_shot = true
		p.explosiveness = 0.95
		p.spread = 180.0
		p.gravity = Vector2(0, 700)
		p.initial_velocity_min = 120.0
		p.initial_velocity_max = 560.0
		p.damping_min = 80.0
		p.damping_max = 160.0
		p.scale_amount_min = 2.0
		p.scale_amount_max = 6.0
		var ramp := Gradient.new()
		ramp.set_color(0, PURPLE if b % 2 == 0 else Color.WHITE)
		ramp.set_color(1, Color(PURPLE, 0.0))
		p.color_ramp = ramp
		_root.add_child(p)
		p.emitting = true
		get_tree().create_timer(1.2).timeout.connect(p.queue_free)


func _set_reveal(v: float) -> void:
	_mat.set_shader_parameter(&"reveal", v)


func _set_flash(v: float) -> void:
	_mat.set_shader_parameter(&"flash", v)


# ------------------------------------------------------------------ skip / end

func _input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key := (event as InputEventKey).keycode
		if key == KEY_SPACE or key == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_end(0.3)
			return
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if _music_bus >= 0 and not _done:
		AudioServer.set_bus_mute(_music_bus, _music_was_muted)


func _end(seconds: float) -> void:
	if _ending:
		return
	_ending = true
	var tw := create_tween()
	tw.tween_property(_root, ^"modulate:a", 0.0, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	if _player != null:
		tw.parallel().tween_property(_player, ^"volume_db", -40.0, seconds)
	tw.tween_callback(_finish)


func _finish() -> void:
	if _done:
		return
	_done = true
	if _player != null:
		_player.stop()
	if _music_bus >= 0:
		AudioServer.set_bus_mute(_music_bus, _music_was_muted)
	finished.emit()
	queue_free()
