extends Node
## Proximity voice chat for co-op, with Steam's voice (it records the microphone chosen in Steam, cuts noise and
## compresses the sound). Hold V to talk; the others hear you from your character's head, quieter with distance
## and gone past HEAR_RANGE, and see a microphone over your head while you talk; you see sound waves on your own
## screen while you talk. Switched from the game's own SETTINGS ("Voice chat"), on by default.
## Packets go through the host: it forwards them to players whose loader has voice chat.
## A dedicated host only forwards packets; only players capture and play them through Steam.
## Lives at /root/HoodModLoader/HoodVoice on every PC (RPC path).

const SETTINGS := "user://hood_mods/settings.json"
const PTT_KEY := KEY_V        # free in HOOD (G, B, T are the game's)
const READ_EVERY := 0.1       # seconds between reads of what Steam recorded
const TAIL := 0.4             # keep reading this long after V is let go: Steam hands over the last words
const HEAR_RANGE := 45.0      # metres
const MAX_PACKET := 8192      # bytes; 0.1 s of Steam voice is a few hundred
const SHOW_MS := 350          # a speaker's microphone stays up this long after their last packet
const HEAD_ICON := "mic.webp"     # hood_modloader/voice/: over the head of whoever is talking
const HUD_ICON := "waves.png"     # on my own screen while I talk
const HEAD_ICON_AT_1M := 0.1      # same size on screen at any distance (~30 px at 720p), like other games
const HUD_ICON_PX := 56

var loader
var relay_only := false  # set before adding this node to the tree
var enabled := true
var sent := 0
var heard := 0
var _steam: Object = null
var _rate := 24000
var _talking := false
var _tail := 0.0
var _read_in := 0.0
var _voices := {}             # peer id -> {"player": AudioStreamPlayer3D, "playback": AudioStreamGeneratorPlayback, "icon": Sprite3D, "at": msec}
var _hud: TextureRect
var _head_tex: Texture2D


func _ready() -> void:
	name = "HoodVoice"
	if relay_only:
		set_process(false)
		return
	multiplayer.peer_disconnected.connect(_release_voice)
	multiplayer.server_disconnected.connect(_clear_voices)
	var game_net := get_node_or_null("/root/Net")
	if game_net != null and game_net.has_signal("session_ended"):
		game_net.connect("session_ended", _on_session_ended)
	enabled = bool(_read().get("voice_chat", true))
	if Engine.has_singleton("Steam"):
		_steam = Engine.get_singleton("Steam")
		if _steam.has_method("getVoiceOptimalSampleRate"):
			var r := int(_steam.call("getVoiceOptimalSampleRate"))
			if r >= 8000:
				_rate = r
	_head_tex = _icon(HEAD_ICON, 64)
	var layer := CanvasLayer.new()
	layer.layer = 126
	add_child(layer)
	_hud = TextureRect.new()
	_hud.texture = _icon(HUD_ICON, HUD_ICON_PX)
	_hud.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hud.anchor_top = 1.0
	_hud.anchor_bottom = 1.0
	_hud.offset_left = 24.0
	_hud.offset_top = -130.0 - HUD_ICON_PX
	_hud.offset_bottom = -130.0
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.visible = false
	layer.add_child(_hud)


func _exit_tree() -> void:
	_clear_voices()


func _on_session_ended(_reason) -> void:
	_clear_voices()


func _clear_voices() -> void:
	for peer in _voices.keys():
		_release_voice(peer)


func _release_voice(peer: int) -> void:
	var voice: Dictionary = _voices.get(peer, {})
	_voices.erase(peer)
	var player = voice.get("player")
	if is_instance_valid(player):
		player.stop()
		player.queue_free()
	var icon = voice.get("icon")
	if is_instance_valid(icon):
		icon.queue_free()


## One of the icons in hood_modloader/voice/, drawn on a white background: shrunk, the white made transparent and
## cropped to the drawing, `height` px tall. Made once, then read from user://hood_cache/.
func _icon(file: String, height: int) -> Texture2D:
	var cached := "user://hood_cache/voice_%s_%d.png" % [file.get_basename(), height]
	var img: Image = null
	if FileAccess.file_exists(cached):
		img = Image.load_from_file(cached)
	if img == null or img.is_empty():
		var src := OS.get_executable_path().get_base_dir().path_join("hood_modloader/voice").path_join(file)
		img = Image.load_from_file(src) if FileAccess.file_exists(src) else null
		if img == null or img.is_empty():
			return null
		img.convert(Image.FORMAT_RGBA8)
		var s := 256.0 / maxf(img.get_width(), img.get_height())
		img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_BILINEAR)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if minf(c.r, minf(c.g, c.b)) > 0.86:
					img.set_pixel(x, y, Color(0, 0, 0, 0))   # the white background and its light haze
		var used := img.get_used_rect()
		if used.size.x < 2 or used.size.y < 2:
			return null
		img = img.get_region(used)
		img.resize(maxi(1, roundi(img.get_width() * float(height) / img.get_height())), height, Image.INTERPOLATE_BILINEAR)
		DirAccess.make_dir_recursive_absolute(cached.get_base_dir())
		img.save_png(cached)
	return ImageTexture.create_from_image(img)


func available() -> bool:
	return _steam != null and _steam.has_method("getVoice") and _steam.has_method("decompressVoice")


func set_enabled(on: bool) -> void:
	enabled = on
	var s := _read()
	s["voice_chat"] = on
	DirAccess.make_dir_recursive_absolute(SETTINGS.get_base_dir())
	var f := FileAccess.open(SETTINGS, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(s, "\t"))
	if loader != null:
		loader.log_info("voice chat " + ("on" if on else "off"))


func _online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not multiplayer.get_peers().is_empty()


## Who gets my voice: the host sends it to every player whose loader has voice chat, a player sends it to the host.
func _targets() -> Array:
	var net = loader.net if loader != null else null
	if net == null:
		return []
	var out := []
	if multiplayer.is_server():
		for id in net.loader_peers:
			if net.loader_peers[id].get("voice", false):
				out.append(int(id))
	elif net.host_info.get("voice", false):
		out.append(1)
	return out


func _can_talk() -> bool:
	if not get_window().has_focus():
		return false
	var f := get_viewport().gui_get_focus_owner()
	return not (f is LineEdit or f is TextEdit)   # typing a V is not talking


func _process(delta: float) -> void:
	var on := enabled and available() and _online()
	var want := on and Input.is_physical_key_pressed(PTT_KEY) and _can_talk()
	if want != _talking:
		_talking = want
		if want:
			_steam.call("startVoiceRecording")
		else:
			_steam.call("stopVoiceRecording")
			_tail = TAIL
	if not _talking and _tail > 0.0:
		_tail -= delta
	if _talking or _tail > 0.0:
		_read_in -= delta
		if _read_in <= 0.0:
			_read_in = READ_EVERY
			_send_recorded()
	_show(on)


func _send_recorded() -> void:
	var got = _steam.call("getVoice", MAX_PACKET)
	if not got is Dictionary or int(got.get("result", -1)) != 0:
		return   # 1 / 2 = nothing recorded yet (Steam skips silence)
	var buf: PackedByteArray = got.get("buffer", PackedByteArray())
	var n := int(got.get("size", got.get("written", 0)))   # GodotSteam 4: "size" (older builds: "written")
	if n <= 0 or n > MAX_PACKET:
		return
	if n < buf.size():
		buf = buf.slice(0, n)
	var me := multiplayer.get_unique_id()
	for id in _targets():
		_voice.rpc_id(int(id), me, buf)
	sent += 1


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _voice(speaker: int, data: PackedByteArray) -> void:
	var from := multiplayer.get_remote_sender_id()
	if data.size() > MAX_PACKET:
		return
	if multiplayer.is_server():
		speaker = from   # a player only speaks for themselves
		for id in _targets():
			if int(id) != from:
				_voice.rpc_id(int(id), from, data)
	elif from != 1:
		return   # players only take voice from the host
	if not relay_only and enabled and available():
		play(speaker, data)


## Steam voice bytes from `speaker` -> their character's head.
func play(speaker: int, data: PackedByteArray) -> void:
	var out = _steam.call("decompressVoice", data, _rate, 65536)
	if not out is Dictionary or int(out.get("result", -1)) != 0:
		return
	var pcm: PackedByteArray = out.get("uncompressed", out.get("buffer", PackedByteArray()))
	var bytes := mini(int(out.get("size", out.get("written", pcm.size()))), pcm.size())
	var v := _voice_of(speaker)
	if v.is_empty():
		return
	var pb: AudioStreamGeneratorPlayback = v["playback"]
	var frames := mini(bytes / 2, pb.get_frames_available())
	for i in frames:
		var s := pcm.decode_s16(i * 2) / 32768.0
		pb.push_frame(Vector2(s, s))
	v["at"] = Time.get_ticks_msec()
	heard += 1


func _voice_of(peer: int) -> Dictionary:
	var v: Dictionary = _voices.get(peer, {})
	if not v.is_empty():
		var player = v.get("player")
		if is_instance_valid(player) and player.is_inside_tree() and not player.is_queued_for_deletion():
			return v
		_release_voice(peer)
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and ((p as Node).get_multiplayer_authority() == peer or String((p as Node).name) == str(peer)):
			return _attach(peer, p)
	return {}


## A voice (3D sound) and a microphone icon on `body`'s head (or 2.2 m over its feet when it has no head node).
func _attach(peer: int, body: Node3D) -> Dictionary:
	var head := body.get_node_or_null(^"CameraPivot/Head") as Node3D
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _rate
	gen.buffer_length = 0.5
	var player := AudioStreamPlayer3D.new()
	player.name = "HoodVoice%d" % peer
	player.stream = gen
	player.unit_size = 6.0
	player.max_distance = HEAR_RANGE
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	(head if head != null else body).add_child(player)
	player.play()
	var icon := Sprite3D.new()
	icon.name = "HoodVoiceIcon"
	icon.texture = _head_tex
	icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	icon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	icon.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	icon.shaded = false
	icon.fixed_size = true
	icon.pixel_size = HEAD_ICON_AT_1M / float(_head_tex.get_height()) if _head_tex != null else 0.001
	icon.top_level = true   # placed in world space each frame: characters can be scaled or tilted
	icon.visible = false
	(head if head != null else body).add_child(icon)
	var v := {"player": player, "playback": player.get_stream_playback(), "icon": icon, "at": 0,
		"anchor": head if head != null else body, "lift": 0.55 if head != null else 2.2}
	_voices[peer] = v
	return v


## Microphones over the heads of whoever is talking; sound waves on my screen while I talk.
func _show(on: bool) -> void:
	_hud.visible = on and _talking
	var now := Time.get_ticks_msec()
	for peer in _voices.keys():
		var v: Dictionary = _voices[peer]
		var icon = v.get("icon")
		var body = v.get("anchor")
		if not is_instance_valid(icon) or not icon.is_inside_tree() or not is_instance_valid(body) or body.is_queued_for_deletion():
			_release_voice(peer)
			continue
		(icon as Sprite3D).visible = now - int(v["at"]) < SHOW_MS
		if (icon as Sprite3D).visible:
			(icon as Sprite3D).global_position = (v["anchor"] as Node3D).global_position + Vector3.UP * float(v["lift"])


func _read() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS))
	return d if d is Dictionary else {}
