extends RefCounted
class_name UIThemeLegacy
const FONT_MD := 16
const FONT_LG := 24
const ACCENT := Color.WHITE
const TEXT := Color.WHITE
const TEXT_DIM := Color.GRAY
static func apply_text_button(_b, _s): pass
static func font_title(): return ThemeDB.fallback_font
