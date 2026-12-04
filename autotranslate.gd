extends Node
## Auto-translate for mods (OFF by default: the MODS window switch turns it on).
## A mod text with no translation for the player's language (not in the mod's lang/ files, not in the game's) is
## sent to Google Translate once; texts already in the player's language are left as they are. Results are cached
## in user://hood_cache/autotranslate.json, so each text is translated only once and works offline afterwards.
## Only mod texts are sent: never the player's data. Anything that looks like code, a path or a file name is
## skipped. %s / %d placeholders are protected.

const SETTINGS := "user://hood_mods/settings.json"
const CACHE := "user://hood_cache/autotranslate.json"
const ENDPOINT := "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&dt=t&tl=%s&q=%s"
const MAX_PER_START := 400
const GAP := 0.25

signal translated(text: String, result: String)

var loader
var enabled := false
var _cache := {}          # locale -> {source text: translation (or the same text)}
var _queue: Array = []    # [locale, text]
var _queued := {}
var _busy := false
var _sent := 0
var _dirty := false
var _http: HTTPRequest
var _names: PackedStringArray = []   # mod names, ids and authors: never translated
var _spec_re := RegEx.create_from_string("%(?:%|[-+0 ]*\\d*(?:\\.\\d+)?[sdifxXc])")
var _token_re := RegEx.create_from_string("\\{\\s*(\\d+)\\s*\\}")
var _code_re := RegEx.create_from_string("(?i)[\\\\/=_{}<>\\[\\]|#@$^*]|\\.(gd|gdc|json|cfg|png|jpg|exe|dll|pck|zip|tscn|tres|md)\\b|\\w\\(|https?:|res:|user:|\\bv?\\d+\\.\\d|\\bv\\?")
var _word_re := RegEx.create_from_string("\\p{L}{2,}")


func _ready() -> void:
	name = "HoodAutoTranslate"
	enabled = bool(_read(SETTINGS).get("auto_translate", false))
	_cache = _read(CACHE)
	for m in loader.mods:
		for key in ["name", "id", "author"]:
			var v := String(m.get(key, ""))
			if v != "" and not v in _names:
				_names.append(v)
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	add_child(_http)
	_http.request_completed.connect(_on_done)
	if enabled:
		# the game is busy loading during the first seconds: start a little later
		get_tree().create_timer(6.0, true).timeout.connect(_prefetch_mod_texts)


func set_enabled(on: bool) -> void:
	enabled = on
	var s := _read(SETTINGS)
	s["auto_translate"] = on
	_write(SETTINGS, s)
	loader.log_info("auto-translate " + ("on" if on else "off"))
	if on:
		_prefetch_mod_texts()


## The cached translation of `text`, or `text` itself (and it gets queued for translation).
func lookup(text: String) -> String:
	if not enabled:
		return text
	var locale := TranslationServer.get_locale()
	var table: Dictionary = _cache.get(locale, {})
	if table.has(text):
		return String(table[text])
	if _worth_translating(text):
		_enqueue(locale, text)
	return text


func pending() -> int:
	return _queue.size() + (1 if _busy else 0)


# ------------------------------------------------------------------ internals

func _prefetch_mod_texts() -> void:
	for m in loader.mods:
		for key in ["description"]:
			var t := String(m.get(key, ""))
			if t != "" and loader.tr_text(t, false) == t:
				lookup(t)


func _worth_translating(text: String) -> bool:
	var t := text.strip_edges()
	if t.length() < 2 or t.length() > 500:
		return false
	if _word_re.search(t) == null:
		return false
	for n in _names:
		if t == n or t.ends_with(" " + n) or t.begins_with(n + " "):
			return false   # a mod's name, or "by <author>"
	if _is_our_translation(t):
		return false   # already a translation from a lang/ file
	var plain := _spec_re.sub(t, "", true)
	return _code_re.search(plain) == null


func _enqueue(locale: String, text: String) -> void:
	var key := locale + "|" + text
	if _queued.has(key) or _sent >= MAX_PER_START:
		return
	_queued[key] = true
	_queue.append([locale, text, [], 0])   # locale, text, protected placeholders, tries
	if not _busy:
		_next.call_deferred()


func _next() -> void:
	if _busy or _queue.is_empty() or not enabled:
		if _queue.is_empty() and _dirty:
			_save()
		return
	_busy = true
	var item: Array = _queue.front()
	var specs: Array = []
	var protected := String(item[1])
	for m in _spec_re.search_all(protected):
		specs.append(m.get_string())
	var i := 0
	while _spec_re.search(protected) != null:
		var m := _spec_re.search(protected)
		protected = protected.substr(0, m.get_start()) + "{%d}" % i + protected.substr(m.get_end())
		i += 1
	item[2] = specs
	var url := ENDPOINT % [_target(String(item[0])), protected.uri_encode()]
	if _http.request(url, PackedStringArray(["User-Agent: Mozilla/5.0"])) != OK:
		_finish(String(item[1]))


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var item: Array = _queue.front()
	var source := String(item[1])
	var out := source
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var data = JSON.parse_string(body.get_string_from_utf8())
		if data is Array and data.size() > 2 and data[0] is Array:
			var detected := String(data[2]) if data[2] is String else ""
			if detected.get_slice("-", 0) == _target(String(item[0])).get_slice("-", 0):
				out = source   # already in the player's language
			else:
				var joined := ""
				for part in data[0]:
					if part is Array and part.size() > 0 and part[0] is String:
						joined += String(part[0])
				out = _restore(joined, item[2], source) if joined != "" else source
		(_cache.get_or_add(String(item[0]), {}) as Dictionary)[source] = out
		_dirty = true
		if out != source:
			translated.emit(source, out)
	elif code != 429:
		var tries := int(item[3])
		if tries < 2:
			_queue.append([item[0], item[1], [], tries + 1])   # try again at the end of the queue
		else:
			loader.log_error("auto-translate: request failed (result %d, HTTP %d); will retry on the next start" % [result, code])
	if code == 429:
		loader.log_error("auto-translate: Google asked to slow down; the rest is skipped until the next start")
		_queue.clear()
	_finish(out)


func _finish(_out: String) -> void:
	if not _queue.is_empty():
		_queue.pop_front()
	_sent += 1
	_busy = false
	await get_tree().create_timer(GAP, true).timeout
	_next()


## Puts the original %s / %d back; if the translation lost, added or renumbered one, keep the original text.
func _restore(translated_text: String, specs: Array, source: String) -> String:
	var found := _token_re.search_all(translated_text)
	if found.size() != specs.size():
		return source
	var rebuilt := ""
	var last := 0
	for m in found:
		var idx := int(m.get_string(1))
		if idx < 0 or idx >= specs.size():
			return source
		rebuilt += translated_text.substr(last, m.get_start() - last) + String(specs[idx])
		last = m.get_end()
	return rebuilt + translated_text.substr(last)


func _is_our_translation(t: String) -> bool:
	var table: Dictionary = loader._i18n.get(TranslationServer.get_locale(), {})
	for k in table:
		if String(table[k]) == t:
			return true
	return false


static func _target(locale: String) -> String:
	match locale:
		"zh_CN":
			return "zh-CN"
		"zh_TW":
			return "zh-TW"
	return locale.get_slice("_", 0)


func _save() -> void:
	_dirty = false
	_write(CACHE, _cache)


func _exit_tree() -> void:
	if _dirty:
		_save()


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


static func _write(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
