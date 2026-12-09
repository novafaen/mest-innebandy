extends Node

signal bindings_changed

const DEFAULT_CONFIG_PATH := "user://controls.cfg"
const CONFIG_SECTION := "keyboard"

var config_path: String = DEFAULT_CONFIG_PATH
var is_rebinding: bool = false

const ACTIONS: Array[Dictionary] = [
	{"action": &"p1_up", "label": "UPP", "group": "p1"},
	{"action": &"p1_down", "label": "NER", "group": "p1"},
	{"action": &"p1_left", "label": "VÄNSTER", "group": "p1"},
	{"action": &"p1_right", "label": "HÖGER", "group": "p1"},
	{"action": &"p1_pass", "label": "PASSA / BYT", "group": "p1"},
	{"action": &"p1_shoot", "label": "SKJUT / TACKLA", "group": "p1"},
	{"action": &"p2_up", "label": "UPP", "group": "p2"},
	{"action": &"p2_down", "label": "NER", "group": "p2"},
	{"action": &"p2_left", "label": "VÄNSTER", "group": "p2"},
	{"action": &"p2_right", "label": "HÖGER", "group": "p2"},
	{"action": &"p2_pass", "label": "PASSA / BYT", "group": "p2"},
	{"action": &"p2_shoot", "label": "SKJUT / TACKLA", "group": "p2"},
	{"action": &"toggle_camera", "label": "BYT KAMERA", "group": "general"},
	{"action": &"pause_game", "label": "PAUS", "group": "general"},
	{"action": &"report_bug", "label": "BUGGRAPPORT", "group": "general"},
]

var _default_key_events: Dictionary = {}


func _ready() -> void:
	_snapshot_defaults()
	load_bindings()


func _snapshot_defaults() -> void:
	_default_key_events.clear()
	for item in ACTIONS:
		var action: StringName = item["action"]
		var list: Array[InputEventKey] = []
		for ev in get_action_key_events(action):
			list.append(_clone_key_event(ev))
		_default_key_events[action] = list


func _clone_key_event(ev: InputEventKey) -> InputEventKey:
	var copy := InputEventKey.new()
	copy.device = -1
	copy.physical_keycode = ev.physical_keycode
	copy.keycode = ev.keycode
	return copy


func _normalize_key_event(raw_event: InputEventKey) -> InputEventKey:
	var clean := InputEventKey.new()
	clean.device = -1
	clean.alt_pressed = false
	clean.shift_pressed = false
	clean.ctrl_pressed = false
	clean.meta_pressed = false
	clean.pressed = false
	clean.echo = false
	if raw_event.physical_keycode != KEY_NONE:
		clean.physical_keycode = raw_event.physical_keycode
		clean.keycode = KEY_NONE
	else:
		clean.keycode = raw_event.keycode
		clean.physical_keycode = KEY_NONE
	return clean


func _effective_key(ev: InputEventKey) -> Key:
	return ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode


func _replace_action_keys(action: StringName, new_keys: Array[InputEventKey]) -> void:
	if not InputMap.has_action(action):
		return
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			InputMap.action_erase_event(action, ev)
	for kev in new_keys:
		InputMap.action_add_event(action, _clone_key_event(kev))


func _is_managed_action(action: StringName) -> bool:
	for item in ACTIONS:
		if item["action"] == action:
			return true
	return false


func get_action_key_events(action: StringName) -> Array[InputEventKey]:
	var result: Array[InputEventKey] = []
	if not InputMap.has_action(action):
		return result
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			result.append(ev)
	return result


func rebind_action_key(action: StringName, raw_event: InputEventKey) -> void:
	if not _is_managed_action(action) or raw_event == null:
		return
	var clean_ev: InputEventKey = _normalize_key_event(raw_event)
	var new_key: Key = _effective_key(clean_ev)
	if new_key == KEY_NONE:
		return

	var current_keys: Array[InputEventKey] = get_action_key_events(action)
	var old_primary: InputEventKey = _clone_key_event(current_keys[0]) if not current_keys.is_empty() else null

	# Remove conflicting key from any other managed action, swapping if it leaves that action unbound.
	for item in ACTIONS:
		var other_action: StringName = item["action"]
		if other_action == action or not InputMap.has_action(other_action):
			continue
		var removed_match := false
		for ev in InputMap.action_get_events(other_action):
			if ev is InputEventKey and _effective_key(ev) == new_key:
				InputMap.action_erase_event(other_action, ev)
				removed_match = true
		if removed_match and get_action_key_events(other_action).is_empty():
			if old_primary != null and _effective_key(old_primary) != new_key:
				InputMap.action_add_event(other_action, _clone_key_event(old_primary))

	_replace_action_keys(action, [clean_ev])
	save_bindings()
	bindings_changed.emit()


func reset_to_defaults() -> void:
	for item in ACTIONS:
		var action: StringName = item["action"]
		var defaults: Array = _default_key_events.get(action, [])
		var typed_defaults: Array[InputEventKey] = []
		for ev in defaults:
			if ev is InputEventKey:
				typed_defaults.append(ev)
		_replace_action_keys(action, typed_defaults)

	if FileAccess.file_exists(config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
	bindings_changed.emit()


func save_bindings(path: String = "") -> Error:
	var target_path: String = config_path if path.is_empty() else path
	var cfg := ConfigFile.new()
	for item in ACTIONS:
		var action: StringName = item["action"]
		var serialized: Array[Dictionary] = []
		for kev in get_action_key_events(action):
			serialized.append({
				"physical_keycode": int(kev.physical_keycode),
				"keycode": int(kev.keycode),
			})
		cfg.set_value(CONFIG_SECTION, String(action), serialized)
	return cfg.save(target_path)


func load_bindings(path: String = "") -> void:
	var target_path: String = config_path if path.is_empty() else path
	if not FileAccess.file_exists(target_path):
		return
	var cfg := ConfigFile.new()
	if cfg.load(target_path) != OK:
		return

	var loaded_any := false
	for item in ACTIONS:
		var action: StringName = item["action"]
		var key_name := String(action)
		if not cfg.has_section_key(CONFIG_SECTION, key_name):
			continue
		var raw_val: Variant = cfg.get_value(CONFIG_SECTION, key_name, [])
		if typeof(raw_val) != TYPE_ARRAY:
			continue
		var parsed_events: Array[InputEventKey] = []
		for entry in raw_val:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var phys: int = int(entry.get("physical_keycode", 0))
			var code: int = int(entry.get("keycode", 0))
			if phys == KEY_NONE and code == KEY_NONE:
				continue
			var kev := InputEventKey.new()
			kev.device = -1
			kev.physical_keycode = phys as Key
			kev.keycode = code as Key
			parsed_events.append(kev)
		if not parsed_events.is_empty():
			_replace_action_keys(action, parsed_events)
			loaded_any = true

	if loaded_any:
		bindings_changed.emit()


func _resolve_key_code(ev: InputEventKey) -> Key:
	if ev == null:
		return KEY_NONE
	if ev.physical_keycode != KEY_NONE:
		if DisplayServer.get_name() != "headless":
			var mapped: Key = DisplayServer.keyboard_get_keycode_from_physical(ev.physical_keycode)
			if mapped != KEY_NONE:
				return mapped
		return ev.physical_keycode
	return ev.keycode


func format_key_event(ev: InputEventKey, compact: bool = false) -> String:
	if ev == null:
		return "EJ BUNDEN"
	var code: Key = _resolve_key_code(ev)

	match code:
		KEY_UP:
			return "UPP" if compact else "PIL UPP"
		KEY_DOWN:
			return "NER" if compact else "PIL NER"
		KEY_LEFT:
			return "VÄN" if compact else "PIL VÄNSTER"
		KEY_RIGHT:
			return "HÖG" if compact else "PIL HÖGER"
		KEY_SPACE:
			return "SPACE"
		KEY_ENTER, KEY_KP_ENTER:
			return "ENTER"
		KEY_ESCAPE:
			return "ESC"
		KEY_TAB:
			return "TAB"
		KEY_SHIFT:
			return "SHIFT"
		KEY_CTRL:
			return "CTRL"
		KEY_ALT:
			return "ALT"
		KEY_BACKSPACE:
			return "BACK" if compact else "BACKSPACE"
		_:
			var txt: String = OS.get_keycode_string(code).to_upper().replace("_", " ")
			return txt if not txt.is_empty() else "OKÄND"


func get_action_key_label(action: StringName, primary_only: bool = true, compact: bool = false) -> String:
	var events: Array[InputEventKey] = get_action_key_events(action)
	if events.is_empty():
		return "EJ BUNDEN"
	if primary_only:
		return format_key_event(events[0], compact)
	var parts: Array[String] = []
	for ev in events:
		var lbl: String = format_key_event(ev, compact)
		if not parts.has(lbl):
			parts.append(lbl)
	return " / ".join(parts)


func _resolved_primary_code(action: StringName) -> Key:
	var events: Array[InputEventKey] = get_action_key_events(action)
	if events.is_empty():
		return KEY_NONE
	return _resolve_key_code(events[0])


func get_move_summary(prefix: String) -> String:
	var u: Key = _resolved_primary_code(StringName(prefix + "_up"))
	var d: Key = _resolved_primary_code(StringName(prefix + "_down"))
	var l: Key = _resolved_primary_code(StringName(prefix + "_left"))
	var r: Key = _resolved_primary_code(StringName(prefix + "_right"))

	if u == KEY_UP and d == KEY_DOWN and l == KEY_LEFT and r == KEY_RIGHT:
		return "PILAR"
	if u == KEY_W and d == KEY_S and l == KEY_A and r == KEY_D:
		return "WASD"

	return "%s/%s/%s/%s" % [
		get_action_key_label(StringName(prefix + "_up"), true, true),
		get_action_key_label(StringName(prefix + "_left"), true, true),
		get_action_key_label(StringName(prefix + "_down"), true, true),
		get_action_key_label(StringName(prefix + "_right"), true, true),
	]
