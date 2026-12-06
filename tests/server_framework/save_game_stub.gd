extends Node
const SLOT_COUNT = 3
var slot_index := 0
var _autosave_acc := 0.0
func peek_slot(_index): return {"occupied": false}
func select_slot(index, _name, _overwrite): slot_index = index; return true
func save_now() -> bool: return true
