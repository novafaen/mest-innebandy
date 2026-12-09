extends Node

const ProceduralGraphics := preload("res://scripts/core/procedural_graphics.gd")

var assets_root: String = ""

var _tex_cache: Dictionary = {}
var _font_cache: Dictionary = {}
var _wav_cache: Dictionary = {}
var _json_cache: Dictionary = {}


func _ready() -> void:
	refresh_root()


func refresh_root() -> void:
	if FileAccess.file_exists("user://assets/.extracted_v1"):
		assets_root = "user://assets"
	elif FileAccess.file_exists("res://assets/teams/teams.json"):
		assets_root = "res://assets"
	else:
		assets_root = ""


func is_ready() -> bool:
	return not assets_root.is_empty()


func clear_caches() -> void:
	_tex_cache.clear()
	_font_cache.clear()
	_wav_cache.clear()
	_json_cache.clear()


func _norm_rel(path: String) -> String:
	var p: String = path.replace("\\", "/")
	if p.begins_with("res://assets/"):
		p = p.substr(13)
	elif p.begins_with("user://assets/"):
		p = p.substr(14)
	elif p.begins_with("assets/"):
		p = p.substr(7)
	return p


func resolve_path(rel_path: String) -> String:
	if assets_root.is_empty() or rel_path.is_empty():
		return ""
	return assets_root.path_join(_norm_rel(rel_path))


func _is_mest_graphics() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	return gs != null and gs.is_mest_graphics()


func asset_exists(rel_path: String) -> bool:
	var norm: String = _norm_rel(rel_path)
	if _is_mest_graphics() and (norm.begins_with("ui/") or norm.begins_with("logos/")):
		return true
	var full: String = resolve_path(rel_path)
	if full.is_empty():
		return false
	if assets_root == "res://assets" and ResourceLoader.exists(full):
		return true
	return FileAccess.file_exists(full) or FileAccess.file_exists(ProjectSettings.globalize_path(full))


func load_json(rel_path: String) -> Dictionary:
	var key: String = _norm_rel(rel_path)
	if _json_cache.has(key):
		return _json_cache[key]
	var full: String = resolve_path(key)
	if full.is_empty():
		return {}
	var f := FileAccess.open(full, FileAccess.READ)
	if f == null:
		push_error("AssetLoader: Missing JSON " + full)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var d: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_json_cache[key] = d
	return d


func load_texture(rel_path: String) -> Texture2D:
	var key: String = _norm_rel(rel_path)
	if key.is_empty():
		return null
	if _tex_cache.has(key):
		return _tex_cache[key]
	if _is_mest_graphics():
		var proc_tex: Texture2D = ProceduralGraphics.make_ui_texture(key)
		_tex_cache[key] = proc_tex
		return proc_tex
	var full: String = resolve_path(key)
	if full.is_empty():
		return null
	if assets_root == "res://assets" and ResourceLoader.exists(full):
		var tex_res: Texture2D = load(full)
		if tex_res != null:
			_tex_cache[key] = tex_res
			return tex_res
	var abs_path: String = ProjectSettings.globalize_path(full)
	if not FileAccess.file_exists(abs_path):
		push_warning("AssetLoader: Missing texture " + abs_path)
		return null
	var img := Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		push_warning("AssetLoader: Failed to decode PNG " + abs_path)
		return null
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


func load_wav(rel_path: String) -> AudioStream:
	var key: String = _norm_rel(rel_path)
	if key.is_empty():
		return null
	if _wav_cache.has(key):
		return _wav_cache[key]
	var full: String = resolve_path(key)
	if full.is_empty():
		return null
	if assets_root == "res://assets" and ResourceLoader.exists(full):
		var st_res: AudioStream = load(full)
		if st_res != null:
			_wav_cache[key] = st_res
			return st_res
	var abs_path: String = ProjectSettings.globalize_path(full)
	if not FileAccess.file_exists(abs_path):
		return null
	var wav: AudioStreamWAV = AudioStreamWAV.load_from_file(abs_path)
	if wav != null:
		_wav_cache[key] = wav
	return wav


func load_font(font_name: String) -> Font:
	if _is_mest_graphics():
		return ThemeDB.fallback_font
	var norm: String = _norm_rel(font_name)
	if not norm.contains("/"):
		norm = "fonts/%s.fnt" % norm
	if _font_cache.has(norm):
		return _font_cache[norm]
	var full: String = resolve_path(norm)
	if full.is_empty():
		return ThemeDB.fallback_font
	if assets_root == "res://assets" and ResourceLoader.exists(full):
		var fres: Font = load(full)
		if fres != null:
			_font_cache[norm] = fres
			return fres

	var abs_path: String = ProjectSettings.globalize_path(full)
	if not FileAccess.file_exists(abs_path):
		push_warning("AssetLoader: Missing font " + abs_path)
		return ThemeDB.fallback_font

	var ff := FontFile.new()
	var err: Error = ff.load_bitmap_font(abs_path)
	if err == OK:
		_font_cache[norm] = ff
		return ff

	# Manual BMFont fallback if load_bitmap_font cannot resolve external page path
	var manual: FontFile = _load_bmfont_manual(abs_path)
	if manual != null:
		_font_cache[norm] = manual
		return manual
	push_warning("AssetLoader: Failed to load bitmap font " + abs_path)
	return ThemeDB.fallback_font


func _load_bmfont_manual(fnt_abs_path: String) -> FontFile:
	var txt: String = FileAccess.get_file_as_string(fnt_abs_path)
	if txt.is_empty():
		return null
	var base_dir: String = fnt_abs_path.get_base_dir()
	var page_file: String = ""
	var line_h: float = 16.0
	var base_h: float = 14.0
	var font_sz: int = 14
	var glyphs: Array = []

	for raw_line in txt.split("\n"):
		var line: String = raw_line.strip_edges()
		if line.begins_with("info "):
			var sz_s: String = _bm_kv(line, "size")
			if not sz_s.is_empty():
				font_sz = absi(int(sz_s))
		elif line.begins_with("common "):
			var lh_s: String = _bm_kv(line, "lineHeight")
			var bh_s: String = _bm_kv(line, "base")
			if not lh_s.is_empty():
				line_h = float(lh_s)
			if not bh_s.is_empty():
				base_h = float(bh_s)
		elif line.begins_with("page "):
			page_file = _bm_kv(line, "file")
		elif line.begins_with("char "):
			var cid: int = int(_bm_kv(line, "id"))
			var gx: int = int(_bm_kv(line, "x"))
			var gy: int = int(_bm_kv(line, "y"))
			var gw: int = int(_bm_kv(line, "width"))
			var gh: int = int(_bm_kv(line, "height"))
			var xo: int = int(_bm_kv(line, "xoffset"))
			var yo: int = int(_bm_kv(line, "yoffset"))
			var xa: int = int(_bm_kv(line, "xadvance"))
			glyphs.append([cid, gx, gy, gw, gh, xo, yo, xa])

	if page_file.is_empty():
		return null
	var atlas_img := Image.load_from_file(base_dir.path_join(page_file))
	if atlas_img == null or atlas_img.is_empty():
		return null

	var ff := FontFile.new()
	ff.fixed_size = font_sz
	var sz_vec := Vector2i(font_sz, 0)
	ff.set_texture_image(0, sz_vec, 0, atlas_img)
	ff.set_cache_ascent(0, font_sz, base_h)
	ff.set_cache_descent(0, font_sz, maxf(1.0, line_h - base_h))
	for g in glyphs:
		var cid: int = int(g[0])
		var gx: float = float(g[1])
		var gy: float = float(g[2])
		var gw: float = float(g[3])
		var gh: float = float(g[4])
		var xo: float = float(g[5])
		var yo: float = float(g[6])
		var xa: float = float(g[7])
		ff.set_glyph_texture_idx(0, sz_vec, cid, 0)
		ff.set_glyph_uv_rect(0, sz_vec, cid, Rect2(gx, gy, gw, gh))
		ff.set_glyph_size(0, sz_vec, cid, Vector2(gw, gh))
		ff.set_glyph_offset(0, sz_vec, cid, Vector2(xo, yo - base_h))
		ff.set_glyph_advance(0, font_sz, cid, Vector2(xa, 0.0))
	return ff


func _bm_kv(line: String, key: String) -> String:
	var needle: String = key + "="
	var idx: int = line.find(" " + needle)
	if idx < 0:
		if line.begins_with(needle):
			idx = 0
		else:
			return ""
	else:
		idx += 1
	var start: int = idx + needle.length()
	if start >= line.length():
		return ""
	if line[start] == '"':
		var end_q: int = line.find('"', start + 1)
		return line.substr(start + 1, end_q - start - 1) if end_q > start else ""
	var end_sp: int = line.find(" ", start)
	return line.substr(start, end_sp - start) if end_sp > start else line.substr(start)


func run_extraction(data_dir: String, on_step: Callable = Callable()) -> Dictionary:
	var out_abs: String = ProjectSettings.globalize_path("user://assets")
	var extractor := AssetExtractor.new()
	var res: Dictionary = extractor.extract_all(data_dir, out_abs, on_step)
	if bool(res.get("ok", false)):
		clear_caches()
		refresh_root()
	return res
