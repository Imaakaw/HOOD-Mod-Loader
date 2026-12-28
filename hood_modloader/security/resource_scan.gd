extends RefCounted

# Read Godot 4 binary resource format v6 without loading or instantiating anything.
# Can't parse it completely? The caller needs to hold it for review.
const MAX_BYTES := 64 * 1024 * 1024
const MAX_STRING := 1024 * 1024
const MAX_TEXT := 8 * 1024 * 1024
const MAX_ITEMS := 200000
const MAX_DEPTH := 32
const MAX_BLOCKS := 16384
const MAX_REVIEWS := 128
const MAX_SIGNATURE_CANDIDATES := 65536
const KNOWN_CLASSES := ["PackedScene", "ArrayMesh", "ConcavePolygonShape3D", "ConvexPolygonShape3D", "BoxShape3D", "CylinderShape3D", "SphereShape3D", "CapsuleShape3D", "StandardMaterial3D", "ORMMaterial3D", "Resource", "ShaderMaterial", "Image", "ImageTexture", "CompressedTexture2D", "Gradient", "GradientTexture2D", "Curve"]
# Only these static 3D layouts are verified; other buffers still need review.
const MESH_LAYOUTS := {0x820001017: [12, 4], 0x800001017: [20, 8]}
const PASSIVE_NODE_TYPES := ["Node", "Node2D", "Node3D", "MeshInstance3D", "StaticBody3D", "CollisionShape3D", "Sprite2D", "StaticBody2D", "CollisionShape2D", "Marker2D", "Marker3D"]
const COMMON_EXTERNAL_TYPES := ["Material", "Mesh", "Texture", "Texture2D", "Shape3D", "Shape2D", "Shader", "Script", "GDScript", "CSharpScript", "AudioStream", "Font", "Animation", "AnimationLibrary"]

static func inspect(bytes: PackedByteArray) -> Dictionary:
	var unpacked := _unpack(bytes)
	if not bool(unpacked.get("ok", false)):
		return {"ok": false, "text": "", "reason": unpacked.get("reason", "invalid binary resource"), "review": []}
	var reader := Reader.new(unpacked["data"], int(unpacked["start"]))
	reader.parse()
	return {"ok": reader.error.is_empty(), "reason": reader.error, "text": "\n".join(reader.text), "review": reader.review}

static func _bad(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}

static func _unpack(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 24 or bytes.size() > MAX_BYTES:
		return _bad("invalid or over-budget resource length")
	var magic := bytes.slice(0, 4).get_string_from_ascii()
	if magic == "RSRC":
		return {"ok": true, "data": bytes, "start": 4}
	if magic != "RSCC":
		return _bad("unrecognized binary resource header")
	if bytes.slice(bytes.size() - 4).get_string_from_ascii() != "RSCC":
		return _bad("compressed resource footer missing")
	var mode := bytes.decode_u32(4)
	var block_size := bytes.decode_u32(8)
	var total := bytes.decode_u32(12)
	if mode != FileAccess.COMPRESSION_ZSTD or block_size < 1024 or block_size > 1048576 or total < 20 or total > MAX_BYTES:
		return _bad("unsupported compression or decompression budget")
	# Exact block multiples still get a final sentinel block. Bruh.
	# Can't validate the zero-output case here, so call it unsupported instead of clean.
	if total % block_size == 0:
		return _bad("unsupported zero-output compression block")
	@warning_ignore("integer_division")
	var block_count := total / block_size + 1
	if block_count > MAX_BLOCKS or 16 + 4 * block_count > bytes.size() - 4:
		return _bad("invalid compressed block table")
	var pos := 16 + 4 * block_count
	var sizes := PackedInt32Array()
	for i in block_count:
		var size := bytes.decode_u32(16 + i * 4)
		if size <= 0 or size > bytes.size() - 4 - pos:
			return _bad("invalid compressed block length")
		sizes.append(size)
		pos += size
	if pos != bytes.size() - 4:
		return _bad("unrecognized compressed trailing data")
	pos = 16 + 4 * block_count
	var data := PackedByteArray()
	for i in block_count:
		var expected := mini(block_size, total - data.size())
		var part := bytes.slice(pos, pos + sizes[i]).decompress(expected, mode)
		if part.size() != expected:
			return _bad("compressed resource block failed validation")
		data.append_array(part)
		pos += sizes[i]
	if data.size() != total:
		return _bad("decompressed size mismatch")
	return {"ok": true, "data": data, "start": 0}

class Span extends RefCounted:
	var kind: int
	var count: int
	var position: int
	var length: int
	var checked := false
	func _init(k: int, n: int, p: int, l: int) -> void:
		kind = k
		count = n
		position = p
		length = l

class RefIndex extends RefCounted:
	var kind: int
	var index: int
	func _init(k: int, i: int) -> void:
		kind = k
		index = i

class Reader extends RefCounted:
	var data: PackedByteArray
	var pos: int
	var end: int
	var error := ""
	var text := PackedStringArray()
	var review: Array[String] = []
	var text_size := 0
	var values := 0
	var strings: Array[String] = []
	var spans: Array[Span] = []
	var external_count := 0
	var internal_count := 0
	var current_index := 0
	var real_width := 4
	func _init(b: PackedByteArray, start: int) -> void:
		data = b
		pos = start
		end = b.size() - 4
	func fail(message: String) -> void:
		if error.is_empty():
			error = "%s at byte %d" % [message, pos]
	func warn(message: String) -> void:
		if review.size() >= MAX_REVIEWS:
			if review.size() == MAX_REVIEWS:
				review.append("additional unclassified resource findings require review")
			return
		if message not in review:
			review.append(message)
	func room(n: int) -> bool:
		if not error.is_empty():
			return false
		if n < 0 or pos < 0 or n > end - pos:
			fail("truncated resource field")
			return false
		return true
	func u16() -> int:
		if not room(2): return 0
		var n := data.decode_u16(pos)
		pos += 2
		return n
	func u32() -> int:
		if not room(4): return 0
		var n := data.decode_u32(pos)
		pos += 4
		return n
	func u64() -> int:
		if not room(8): return 0
		var n := data.decode_u64(pos)
		pos += 8
		return n
	func skip(n: int) -> void:
		if room(n): pos += n
	func count(maximum: int = MAX_ITEMS, stride: int = 0) -> int:
		var n := u32()
		if n > maximum or (stride > 0 and n > (end - pos) / float(stride)):
			fail("resource element count exceeds bounds")
			return 0
		return n
	func emit(s: String) -> void:
		if s.is_empty() or not error.is_empty(): return
		if s.length() > MAX_STRING or text_size + s.length() > MAX_TEXT:
			fail("resource text scan budget exceeded")
			return
		# Keep raw lines and quoted text; the guard checks paths and hidden names too.
		var escaped := JSON.stringify(s)
		text_size += s.length() + escaped.length() + 2
		if text_size > MAX_TEXT:
			fail("resource text scan budget exceeded")
			return
		text.append(s)
		text.append(escaped)
	func string_body(n: int) -> String:
		if n == 0: return ""
		if n > MAX_STRING or not room(n):
			fail("resource string exceeds bounds")
			return ""
		if data[pos + n - 1] != 0:
			fail("resource string missing terminator")
			return ""
		var raw := data.slice(pos, pos + n - 1)
		pos += n
		if raw.has(0):
			fail("resource string contains embedded null")
			return ""
		var result := raw.get_string_from_utf8()
		if result.to_utf8_buffer() != raw:
			fail("invalid resource UTF-8")
			return ""
		emit(result)
		return result
	func str32() -> String:
		return string_body(u32())
	func str_id() -> String:
		var n := u32()
		if n & 0x80000000:
			return string_body(n & 0x7fffffff)
		if n >= strings.size():
			fail("invalid resource string reference")
			return ""
		return strings[n]
	func class_review(type_name: String) -> void:
		if type_name not in KNOWN_CLASSES:
			warn("resource type requires review: " + type_name)
	func reference_path(path: String) -> void:
		if path.is_empty():
			fail("empty external resource path")
		elif path.begins_with("uid://"):
			warn("unresolved resource UID reference requires review")
		elif not path.begins_with("res://"):
			warn("resource reference is outside the verified res:// path namespace")
		elif ".." in path.trim_prefix("res://").replace("\\", "/").split("/"):
			warn("resource reference contains a parent path segment")
	func parse() -> void:
		if data.size() < 24 or data.slice(end).get_string_from_ascii() != "RSRC":
			fail("resource footer missing")
			return
		var endian := u32()
		var old_real := u32()
		var major := u32()
		var minor := u32()
		var format := u32()
		if endian != 0 or old_real > 1 or major != 4 or minor > 8 or format != 6:
			fail("unsupported binary resource version or endian")
			return
		var root_type := str32()
		if root_type.is_empty(): fail("empty resource type")
		class_review(root_type)
		if u64() != 0:
			fail("unsupported resource import metadata")
			return
		var flags := u32()
		if flags & ~15 or not flags & 1:
			fail("unsupported binary resource flags")
			return
		real_width = 8 if flags & 4 else 4
		skip(8) # UID is data, never resolved or loaded here.
		if flags & 8:
			str32()
			warn("resource has a script class")
		for i in 11:
			if u32() != 0: fail("nonzero reserved resource header")
		for i in count(MAX_ITEMS, 4):
			strings.append(str32())
			if not error.is_empty(): return
		external_count = count(MAX_ITEMS, 8)
		for i in external_count:
			var type := str32()
			if type.is_empty(): fail("empty external resource type")
			var external_path := str32()
			reference_path(external_path)
			if type in ["Script", "GDScript", "CSharpScript"] or external_path.get_extension().to_lower() in ["gd", "gdc", "cs"]:
				warn("resource references an external script; verify the script dependency")
			if type not in KNOWN_CLASSES and type not in COMMON_EXTERNAL_TYPES:
				warn("unclassified external resource type requires review: " + type)
			if flags & 2 and u64() != -1:
				warn("external resource UID may resolve differently from its path; verify dependency")
			if not error.is_empty(): return
		internal_count = count(MAX_ITEMS, 12)
		if internal_count <= 0: fail("missing internal resource records")
		var offsets: Array[int] = []
		var paths := {}
		for i in internal_count:
			var path := str32()
			var offset := u64()
			if path.is_empty() or paths.has(path) or offset < 0 or offset >= end or (not offsets.is_empty() and offset <= offsets[-1]):
				fail("invalid internal resource offset or path")
				return
			paths[path] = true
			offsets.append(offset)
			if not error.is_empty(): return
		for i in internal_count:
			current_index = i
			if pos != offsets[i]:
				fail("internal resource offset mismatch")
				return
			var full_end := end
			end = offsets[i + 1] if i + 1 < internal_count else full_end
			var kind := str32()
			if kind.is_empty() or (i == internal_count - 1 and kind != root_type):
				fail("resource type mismatch")
				return
			class_review(kind)
			var properties := {}
			for j in count(MAX_ITEMS, 8):
				var key := str_id()
				if key.is_empty() or properties.has(key):
					fail("empty or duplicate resource property")
					return
				properties[key] = variant_value(0)
				if key == "script" and properties[key] != null:
					warn("resource has an attached script")
				if not error.is_empty(): return
			if pos != end:
				fail("resource record has trailing or unknown data")
				return
			end = full_end
			validate_resource(kind, properties)
			if not error.is_empty(): return
		if pos != end:
			fail("resource data has trailing bytes")
		for s in spans:
			if not s.checked and s.count > 0:
				warn("unclassified packed resource payload requires review")
			check_payload(s)
			if not error.is_empty(): return
	func packed(kind: int, width: int, padded: bool = false) -> Variant:
		var n := u32()
		if n > MAX_BYTES / float(width):
			fail("packed resource array exceeds bounds")
			return null
		var length := n * width
		var pad := (4 - (length % 4)) % 4 if padded else 0
		if not room(length + pad): return null
		var span := Span.new(kind, n, pos, length)
		spans.append(span)
		pos += length
		for i in pad:
			if data[pos + i] != 0: fail("nonzero packed resource padding")
		pos += pad
		return span
	func variant_value(depth: int) -> Variant:
		values += 1
		if depth > MAX_DEPTH or values > MAX_ITEMS or not error.is_empty():
			fail("resource variant budget exceeded")
			return null
		var t := u32()
		match t:
			1: return null
			2, 3, 23: return u32()
			40: return u64()
			4: skip(real_width)
			41: skip(8)
			5, 44: return str32()
			10: skip(2 * real_width)
			11, 13, 14, 50: skip(4 * real_width)
			12: skip(3 * real_width)
			15, 18: skip(6 * real_width)
			16: skip(9 * real_width)
			17: skip(12 * real_width)
			52: skip(16 * real_width)
			20, 46, 51: skip(16)
			45: skip(8)
			47: skip(12)
			22:
				var n := u16()
				var sub := u16()
				var names := PackedStringArray()
				var subnames := PackedStringArray()
				if n + (sub & 0x7fff) > MAX_ITEMS:
					fail("node path exceeds bounds")
					return null
				for i in n: names.append(str_id())
				for i in sub & 0x7fff: subnames.append(str_id())
				var path := ("/" if sub & 0x8000 else "") + "/".join(names)
				if not subnames.is_empty(): path += ":" + ":".join(subnames)
				emit(path)
				return path
			24:
				var k := u32()
				if k == 0: return null
				if k == 1:
					str32()
					reference_path(str32())
					warn("legacy external resource reference requires review")
					return RefIndex.new(k, -1)
				if k == 2 or k == 3:
					var idx := u32()
					if (k == 2 and idx >= current_index) or (k == 3 and idx >= external_count):
						fail("invalid or forward resource reference")
					return RefIndex.new(k, idx)
				fail("unsupported object variant")
			26:
				var n := u32() & 0x7fffffff
				if n > MAX_ITEMS or n > (end - pos) / 8.0:
					fail("dictionary length exceeds bounds")
					return null
				var out := {}
				for i in n:
					var key: Variant = variant_value(depth + 1)
					var v: Variant = variant_value(depth + 1)
					if not error.is_empty(): return null
					if not (key is String or key is int):
						warn("unclassified resource dictionary key requires review")
						continue
					if out.has(key):
						fail("duplicate resource dictionary key")
						return null
					out[key] = v
				return out
			30:
				var n := u32() & 0x7fffffff
				if n > MAX_ITEMS or n > (end - pos) / 4.0:
					fail("array length exceeds bounds")
					return null
				var out := []
				for i in n:
					out.append(variant_value(depth + 1))
					if not error.is_empty(): return null
				return out
			31: return packed(t, 1, true)
			32, 33: return packed(t, 4)
			35: return packed(t, 3 * real_width)
			36: return packed(t, 16)
			37: return packed(t, 2 * real_width)
			48, 49: return packed(t, 8)
			53: return packed(t, 4 * real_width)
			34:
				var out: Array[String] = []
				for i in count(MAX_ITEMS, 4):
					out.append(str32())
					if not error.is_empty(): return null
				return out
			42, 43: return null # Empty callable/signal representation in format v6.
			_: fail("unsupported binary resource variant")
		return null
	func validate_resource(kind: String, props: Dictionary) -> void:
		if kind == "ArrayMesh" and props.has("_surfaces"):
			var surfaces: Variant = props["_surfaces"]
			if not surfaces is Array: fail("invalid mesh surface array"); return
			for surface in surfaces:
				if not surface is Dictionary: fail("invalid mesh surface record"); return
				validate_surface(surface)
		elif kind == "ConcavePolygonShape3D" and props.has("data"):
			var faces: Variant = props["data"]
			if faces is Span and faces.kind == 35 and faces.count % 3 == 0 and finite_values(faces, faces.count * 3, real_width):
				faces.checked = true
			else: warn("unclassified collision mesh data")
		elif kind == "ConvexPolygonShape3D" and props.has("points"):
			var points: Variant = props["points"]
			if points is Span and points.kind == 35 and finite_values(points, points.count * 3, real_width):
				points.checked = true
			else: warn("unclassified convex mesh data")
		elif kind == "PackedScene":
			if not props.has("_bundled"):
				fail("packed scene is missing its scene bundle")
				return
			validate_scene(props["_bundled"])
	func finite_values(span: Span, value_count: int, width: int) -> bool:
		if value_count < 0 or value_count * width > span.length: return false
		for i in value_count:
			var at := span.position + i * width
			var value := data.decode_float(at) if width == 4 else data.decode_double(at)
			if not is_finite(value): return false
		return true
	func valid_span(value: Variant, kind: int, length: int) -> bool:
		return value is Span and value.kind == kind and value.length == length
	func validate_surface(surface: Dictionary) -> void:
		var format: Variant = surface.get("format")
		var vertices: Variant = surface.get("vertex_count")
		var indices: Variant = surface.get("index_count")
		if not format is int or not MESH_LAYOUTS.has(format) or not vertices is int or vertices <= 0 or vertices > MAX_ITEMS or not indices is int or indices < 0 or indices > MAX_ITEMS * 4:
			warn("unclassified mesh layout requires review")
			return
		var layout: Array = MESH_LAYOUTS[format]
		var index_width := 2 if vertices < 65536 else 4
		var primitive: Variant = surface.get("primitive")
		if not primitive is int or primitive < 0 or primitive > 4 or (primitive == 3 and indices % 3 != 0):
			warn("unclassified mesh primitive or index count")
			return
		var vertex_data: Variant = surface.get("vertex_data")
		var attr_data: Variant = surface.get("attribute_data")
		var index_data: Variant = surface.get("index_data")
		if not valid_span(vertex_data, 31, vertices * int(layout[0])) or not valid_span(attr_data, 31, vertices * int(layout[1])) or not valid_span(index_data, 31, indices * index_width):
			warn("mesh buffer length does not match verified layout")
			return
		if format == 0x800001017:
			# Uncompressed positions and primary UVs are float32; normals/tangents use the rest of the packed vertex data.
			if not finite_values(vertex_data, vertices * 3, 4) or not finite_values(attr_data, vertices * 2, 4):
				warn("mesh has non-finite numeric data")
				return
		for i in indices:
			var at: int = index_data.position + i * index_width
			var index := data.decode_u16(at) if index_width == 2 else data.decode_u32(at)
			if index >= vertices:
				warn("mesh has an out-of-range vertex index")
				return
		# These exact validated fields are geometry. Other byte buffers aren't.
		vertex_data.checked = true
		attr_data.checked = true
		index_data.checked = true
	func validate_scene(bundle: Variant) -> void:
		if not bundle is Dictionary:
			fail("invalid scene bundle")
			return
		var names: Variant = bundle.get("names")
		var variants: Variant = bundle.get("variants")
		var nodes: Variant = bundle.get("nodes")
		var ids: Variant = bundle.get("node_ids")
		var conns: Variant = bundle.get("conns")
		var num_nodes: Variant = bundle.get("node_count")
		var num_conns: Variant = bundle.get("conn_count")
		if not names is Array or not variants is Array or not nodes is Span or nodes.kind != 32 or not conns is Span or conns.kind != 32 or not num_nodes is int or num_nodes < 0 or num_nodes > MAX_ITEMS or not num_conns is int or num_conns < 0 or num_conns > MAX_ITEMS:
			fail("invalid scene bundle shape")
			return
		# Simple scenes only for now, no instances or signal connections.
		# Anything else keeps its strings but needs review.
		for scene_name in names:
			if not scene_name is String or scene_name.is_empty():
				fail("scene names contain an empty or unsupported value")
				return
		if bundle.get("version") != 3 or num_conns != 0 or conns.count != 0:
			warn("unclassified scene connections or bundle version requires review")
			return
		var p := 0
		for i in num_nodes:
			if nodes.count - p < 7:
				fail("truncated packed scene node record")
				return
			var parent := data.decode_s32(nodes.position + p * 4)
			var owner := data.decode_s32(nodes.position + (p + 1) * 4)
			var node_type := data.decode_s32(nodes.position + (p + 2) * 4)
			var name := data.decode_u32(nodes.position + (p + 3) * 4) & 0x3ffff
			var instance := data.decode_s32(nodes.position + (p + 4) * 4)
			var property_count := data.decode_s32(nodes.position + (p + 5) * 4)
			p += 6
			if parent < -1 or (i > 0 and parent < 0) or parent >= i or owner < -1 or owner >= i or node_type < 0 or node_type >= names.size() or name >= names.size() or instance != -1:
				warn("unclassified scene instance or node reference requires review")
				return
			if not names[node_type] in PASSIVE_NODE_TYPES:
				warn("scene node type requires review: " + String(names[node_type]))
			if property_count < 0 or property_count > (nodes.count - p - 1) / 2.0:
				fail("invalid scene property count")
				return
			for j in property_count:
				var property_name := data.decode_s32(nodes.position + p * 4)
				var value := data.decode_s32(nodes.position + (p + 1) * 4)
				p += 2
				if property_name < 0 or property_name >= names.size() or value < 0 or value >= variants.size():
					warn("unclassified packed scene property reference")
					return
				if names[property_name] == "script" and variants[value] != null:
					warn("scene node has an attached script")
			var group_count := data.decode_s32(nodes.position + p * 4)
			p += 1
			if group_count < 0 or group_count > nodes.count - p:
				fail("invalid packed scene group count")
				return
			for j in group_count:
				var group := data.decode_s32(nodes.position + p * 4)
				p += 1
				if group < 0 or group >= names.size():
					fail("invalid packed scene group reference")
					return
		if p != nodes.count:
			fail("scene node records have trailing data")
			return
		nodes.checked = true
		conns.checked = true
		if ids is Span and ids.kind == 32 and ids.count == num_nodes:
			ids.checked = true
		elif ids != null:
			warn("unclassified packed scene node ids")
	func has_bytes(raw: PackedByteArray, signature: PackedByteArray) -> bool:
		var start := 0
		var candidates := 0
		while start <= raw.size() - signature.size():
			var at := raw.find(signature[0], start)
			if at < 0 or at > raw.size() - signature.size(): return false
			candidates += 1
			if candidates > MAX_SIGNATURE_CANDIDATES:
				warn("packed resource signature verification exceeds work budget")
				return false
			var matched := true
			for k in range(1, signature.size()):
				if raw[at + k] != signature[k]: matched = false; break
			if matched: return true
			start = at + 1
		return false
	func check_payload(span: Span) -> void:
		if span.length < 2: return
		# Keep recognizable payload markers and long printable text for the existing checks.
		# Random geometry bytes aren't source code.
		var raw := data.slice(span.position, span.position + span.length)
		if (raw[0] == 0x4d and raw[1] == 0x5a) or has_bytes(raw, "GDSC".to_ascii_buffer()) or has_bytes(raw, "RSRC".to_ascii_buffer()) or has_bytes(raw, "RSCC".to_ascii_buffer()) or has_bytes(raw, PackedByteArray([0x50, 0x4b, 3, 4])) or has_bytes(raw, PackedByteArray([0x7f, 0x45, 0x4c, 0x46])):
			warn("packed resource data contains an embedded payload indicator")
		# Already checked numeric geometry and scene tables. Keep embedded payload warnings,
		# but wtf would we run path regexes over random float bytes for?
		if span.checked:
			for marker in ["OS.execute", "GDScript.new", "source_code", "load_resource_pack", "extends ", "func _"]:
				if has_bytes(raw, String(marker).to_ascii_buffer()):
					warn("typed resource data contains an embedded source indicator")
					break
			return
		# Walk opaque byte runs directly. NUL must not cut off the rest of the check.
		var start := -1
		for i in raw.size():
			var b := raw[i]
			if (b >= 0x20 and b <= 0x7e) or b == 9 or b == 10 or b == 13:
				if start < 0: start = i
				if i - start >= MAX_STRING:
					fail("packed resource printable data exceeds text budget")
					return
			else:
				if start >= 0 and i - start >= 8:
					emit(raw.slice(start, i).get_string_from_ascii())
					if not error.is_empty(): return
				start = -1
		if start >= 0 and raw.size() - start >= 8:
			emit(raw.slice(start).get_string_from_ascii())
