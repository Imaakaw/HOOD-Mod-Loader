extends RefCounted
## Rebuilds readable GDScript from the game's compiled token files (.gdc, Godot 4.7, token format 101).
## It only ever reads the player's own installed HOOD.pck at runtime: no game code is shipped with the loader.
## Engine-only on purpose: this file must not mention any of the game's classes or autoloads.

const TOK := [
	"EMPTY", "ANNOTATION", "IDENTIFIER", "LITERAL",
	"<", "<=", ">", ">=", "==", "!=", "and", "or", "not", "&&", "||", "!",
	"&", "|", "~", "^", "<<", ">>", "+", "-", "*", "**", "/", "%",
	"=", "+=", "-=", "*=", "**=", "/=", "%=", "<<=", ">>=", "&=", "|=", "^=",
	"if", "elif", "else", "for", "while", "break", "continue", "pass", "return", "match", "when",
	"as", "assert", "await", "breakpoint", "class", "class_name", "const", "enum", "extends", "func",
	"in", "is", "namespace", "preload", "self", "signal", "static", "super", "trait", "var", "void", "yield",
	"[", "]", "{", "}", "(", ")", ",", ";", ".", "..", "...", ":", "$", "->", "_",
	"NEWLINE", "INDENT", "DEDENT", "PI", "TAU", "INF", "NAN", "VCS", "`", "?", "ERROR", "EOF",
]
const T_ANNOTATION := 1
const T_IDENTIFIER := 2
const T_LITERAL := 3
const T_EOF := 99

const NOSP_BEFORE := [")", "]", "}", ",", ".", ":", ";", "(", "["]
const NOSP_AFTER := ["(", "[", "{", ".", "$", "@", "!", "~"]
const OPS := [
	"<", "<=", ">", ">=", "==", "!=", "and", "or", "not", "&&", "||", "!", "&", "|", "~", "^", "<<", ">>",
	"+", "-", "*", "**", "/", "%", "=", "+=", "-=", "*=", "**=", "/=", "%=", "<<=", ">>=", "&=", "|=", "^=",
	"->", "in", "is", "as",
]
const PAREN_SPACE_EXTRA := [",", "return", "await", "if", "elif", "while", "when", "else"]
const BRACKET_SPACE_EXTRA := [",", "(", "return", ":", "["]
const UNARY_CTX_EXTRA := ["(", "[", "{", ",", ":", "return", "if", "elif", "while", "await", "", "when", "assert", "else"]
const CONT_END := [
	"+", "-", "*", "/", "%", "**", "==", "!=", "<", ">", "<=", ">=", "and", "or", "&&", "||", "&", "|", "^",
	"<<", ">>", "=", "+=", "-=", "*=", "/=", "%=", "**=", "in", "is", "as", "not", ".", "->",
]
## ("%" is not here: a line may start with a %UniqueNode access.)
const CONT_START := [
	"and", "or", "+", "-", "*", "/", "**", "==", "!=", "<", ">", "<=", ">=", "&&", "||", "|", "&", "^",
	"<<", ">>", ".", "in", "is", "as",
]


## Path of the compiled file behind a script path (follows the export .remap).
static func compiled_path(script_path: String) -> String:
	var remap := script_path + ".remap"
	if FileAccess.file_exists(remap):
		var cf := ConfigFile.new()
		if cf.parse(FileAccess.get_file_as_string(remap)) == OK:
			return str(cf.get_value("remap", "path", ""))
	var gdc := script_path.get_basename() + ".gdc"
	if FileAccess.file_exists(gdc):
		return gdc
	if FileAccess.file_exists(script_path):
		return script_path
	return ""


## Returns {ok: bool, source: String, error: String}.
static func decompile(script_path: String) -> Dictionary:
	var cp := compiled_path(script_path)
	if cp == "":
		return _fail("no compiled script for " + script_path)
	if cp.get_extension() == "gd":
		return {"ok": true, "source": FileAccess.get_file_as_string(cp), "error": ""}
	var buf := FileAccess.get_file_as_bytes(cp)
	if buf.is_empty():
		return _fail("cannot read " + cp)
	return decompile_bytes(buf)


static func decompile_bytes(buf: PackedByteArray) -> Dictionary:
	if TOK[59] != "extends" or TOK[84] != ":" or TOK[70] != "var" or TOK.size() != 100:
		return _fail("token table mismatch")
	if buf.size() < 12 or buf[0] != 0x47 or buf[1] != 0x44 or buf[2] != 0x53 or buf[3] != 0x43:
		return _fail("not a GDSC token file")
	var version := buf.decode_u32(4)
	if version != 101:
		return _fail("unsupported token format %d (expected 101)" % version)
	var dsize := buf.decode_u32(8)
	var d: PackedByteArray
	if dsize == 0:
		d = buf.slice(12)
	else:
		d = buf.slice(12).decompress(dsize, FileAccess.COMPRESSION_ZSTD)
		if d.size() != dsize:
			return _fail("zstd decompression failed")

	var r := _Reader.new(d)
	var ic := r.u32()
	var cc := r.u32()
	var lc := r.u32()
	var _tc := r.u32()

	var ids := PackedStringArray()
	for i in ic:
		var l := r.u32()
		var s := ""
		for j in l:
			var o := r.p + j * 4
			var cp := (d[o] ^ 0xb6) | ((d[o + 1] ^ 0xb6) << 8) | ((d[o + 2] ^ 0xb6) << 16) | ((d[o + 3] ^ 0xb6) << 24)
			s += String.chr(cp)
		r.p += l * 4
		ids.append(s)

	var consts := PackedStringArray()
	for i in cc:
		var text = _variant_text(r)
		if text == null:
			return _fail("unsupported constant type at byte %d" % r.p)
		consts.append(text)

	var lines := {}
	var cols := {}
	for i in lc:
		var k := r.u32()
		lines[k] = r.u32()
	for i in lc:
		var k := r.u32()
		cols[k] = r.u32()

	var types := PackedInt32Array()
	var args := PackedInt32Array()
	while r.p < d.size():
		var t: int
		if d[r.p] & 0x80:
			t = d.decode_u32(r.p)
			r.p += 4
		else:
			t = d[r.p]
			r.p += 1
		r.p += 4  # source line, unused (lines map carries the layout)
		types.append(t & 0x7F)
		args.append(t >> 8)

	return {"ok": true, "source": _render(ids, consts, lines, cols, types, args), "error": ""}


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "source": "", "error": msg}


static func _quote(s: String) -> String:
	return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\t", "\\t").replace("\r", "\\r") + "\""


static func _float_text(x: float) -> String:
	if is_nan(x):
		return "NAN"
	if is_inf(x):
		return "INF" if x > 0.0 else "-INF"
	var s := String.num(x, 17)
	if not ("." in s or "e" in s):
		s += ".0"
	return s


static func _variant_text(r: _Reader) -> Variant:
	var t := r.u32()
	var typ := t & 0xFFFF
	var f64 := (t & 0x10000) != 0
	match typ:
		0:
			return "null"
		1:
			return "true" if r.u32() != 0 else "false"
		2:
			if f64:
				var v := r.d.decode_s64(r.p)
				r.p += 8
				return str(v)
			var v32 := r.d.decode_s32(r.p)
			r.p += 4
			return str(v32)
		3:
			return _float_text(r.real(f64))
		4, 21:
			var l := r.u32()
			var s := r.d.slice(r.p, r.p + l).get_string_from_utf8()
			r.p += (l + 3) & ~3
			return ("&" if typ == 21 else "") + _quote(s)
		22:
			var nn := r.u32()
			if (nn & 0x80000000) == 0:
				return null
			nn &= 0x7FFFFFFF
			var ns := r.u32()
			var flags := r.u32()
			var parts := PackedStringArray()
			for i in nn + ns:
				var l := r.u32()
				parts.append(r.d.slice(r.p, r.p + l).get_string_from_utf8())
				r.p += (l + 3) & ~3
			var path := ("/" if flags & 1 else "") + "/".join(parts.slice(0, nn))
			for i in range(nn, nn + ns):
				path += ":" + parts[i]
			return "^" + _quote(path)
		5, 9, 12:
			var n := {5: 2, 9: 3, 12: 4}[typ] as int
			var vals := PackedStringArray()
			for i in n:
				vals.append(_float_text(r.real(f64)))
			return "%s(%s)" % [{5: "Vector2", 9: "Vector3", 12: "Vector4"}[typ], ", ".join(vals)]
		6, 10, 13:
			var n := {6: 2, 10: 3, 13: 4}[typ] as int
			var vals := PackedStringArray()
			for i in n:
				vals.append(str(r.d.decode_s32(r.p)))
				r.p += 4
			return "%s(%s)" % [{6: "Vector2i", 10: "Vector3i", 13: "Vector4i"}[typ], ", ".join(vals)]
		20:
			var vals := PackedStringArray()
			for i in 4:
				vals.append(_float_text(r.d.decode_float(r.p)))
				r.p += 4
			return "Color(%s)" % ", ".join(vals)
	return null


static func _render(ids: PackedStringArray, consts: PackedStringArray, lines: Dictionary, cols: Dictionary,
		types: PackedInt32Array, args: PackedInt32Array) -> String:
	var out := PackedStringArray()
	var cur := ""
	var prev := ""
	var pprev := ""
	var depth := 0
	var in_path := false
	for i in types.size():
		var ty := types[i]
		var s: String
		if ty == T_EOF:
			break
		elif ty == T_ANNOTATION:
			s = ids[args[i]] if ids[args[i]].begins_with("@") else "@" + ids[args[i]]
		elif ty == T_IDENTIFIER:
			s = ids[args[i]]
		elif ty == T_LITERAL:
			s = consts[args[i]]
		elif ty < TOK.size():
			s = TOK[ty]
		else:
			s = "<?%d>" % ty

		if lines.has(i):
			if cur.strip_edges() != "":
				if depth == 0 and (CONT_END.has(prev) or CONT_START.has(s)):
					cur += " \\"
				out.append(cur)
			var target: int = lines[i]
			while out.size() + 1 < target:
				out.append("")
			cur = "\t".repeat(maxi(0, int(cols.get(i, 1)) - 1))
			prev = ""
			pprev = ""
			in_path = false

		if prev == "":
			cur += s
		else:
			var sp := true
			if NOSP_BEFORE.has(s):
				sp = false
				if s == "(" and (OPS.has(prev) or PAREN_SPACE_EXTRA.has(prev)):
					sp = true
				if s == "[" and (OPS.has(prev) or BRACKET_SPACE_EXTRA.has(prev)):
					sp = true
			if NOSP_AFTER.has(prev):
				sp = false
			var prev_unary := (prev == "-" or prev == "%" or prev == "&" or prev == "^") \
				and (OPS.has(pprev) or UNARY_CTX_EXTRA.has(pprev))
			if prev_unary:
				sp = false
			if s == "(" and prev == "func":
				sp = true
			if prev == ":" and s == "=":
				cur = cur.substr(0, cur.length() - 1) + " :"
				sp = false
			if prev == "$" or (prev == "%" and prev_unary):
				in_path = true
				sp = false
			elif in_path and (s == "/" or prev == "/"):
				sp = false
			elif in_path:
				in_path = false
			cur += (" " if sp else "") + s

		if s == "(" or s == "[" or s == "{":
			depth += 1
		elif s == ")" or s == "]" or s == "}":
			depth = maxi(0, depth - 1)
		pprev = prev
		prev = s
	if cur.strip_edges() != "":
		out.append(cur)
	return "\n".join(out) + "\n"


class _Reader:
	var d: PackedByteArray
	var p := 0

	func _init(data: PackedByteArray) -> void:
		d = data

	func u32() -> int:
		var v := d.decode_u32(p)
		p += 4
		return v

	func real(is64: bool) -> float:
		if is64:
			var v := d.decode_double(p)
			p += 8
			return v
		var f := d.decode_float(p)
		p += 4
		return f
