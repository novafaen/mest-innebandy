class_name AssetExtractor
extends RefCounted

const CANONICAL_TEAMS := [
	{"id": "ibka", "bin": "IBKA.BIN", "display": "IBK ALBA", "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1D4ED8", "logo_cell": 2},
	{"id": "ibk", "bin": "IBK.BIN", "display": "LOCKERUD", "shirt": "shwhite", "shorts": "trblack", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1F2937", "logo_cell": 0},
	{"id": "ibke", "bin": "IBKE.BIN", "display": "IBK SUCCÉ", "shirt": "shredwhi", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#F8FAFC", "logo_cell": 6},
	{"id": "ibks", "bin": "IBKS.BIN", "display": "IBK SUNDSVALL", "shirt": "shyelpur", "shorts": "trpurple", "socks": "sopurple", "primary": "#EAB308", "secondary": "#7E22CE", "logo_cell": 1},
	{"id": "ifk", "bin": "IFK.BIN", "display": "IFK VÄSTERÅS", "shirt": "shred", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#FFFFFF", "logo_cell": 7},
	{"id": "uci", "bin": "UCI.BIN", "display": "UMEÅ CITY", "shirt": "shblue", "shorts": "trblack", "socks": "soblue", "primary": "#2563EB", "secondary": "#111827", "logo_cell": 5},
	{"id": "jik", "bin": "JIK.BIN", "display": "JÖNKÖPING", "shirt": "shyellow", "shorts": "trwhite", "socks": "sowhite", "primary": "#FACC15", "secondary": "#1E3A8A", "logo_cell": 8},
	{"id": "osk", "bin": "OSK.BIN", "display": "ÖRNSKÖLDSVIK", "shirt": "shblue", "shorts": "trwhite", "socks": "soblue", "primary": "#2563EB", "secondary": "#F8FAFC", "logo_cell": 11},
	{"id": "nbk", "bin": "NBK.BIN", "display": "NB-87", "shirt": "shred", "shorts": "trblue", "socks": "sowhite", "primary": "#DC2626", "secondary": "#1D4ED8", "logo_cell": 3},
	{"id": "fib", "bin": "FIB.BIN", "display": "FORNUDDEN", "shirt": "shwhite", "shorts": "trred", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#DC2626", "logo_cell": 10},
	{"id": "pix", "bin": "PIX.BIN", "display": "PIXBO", "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#B91C1C", "logo_cell": 4},
	{"id": "boik", "bin": "BOIK.BIN", "display": "BALROG", "shirt": "shblue", "shorts": "trblue", "socks": "soblue", "primary": "#1D4ED8", "secondary": "#FACC15", "logo_cell": 9},
]

const STATIC_FIELD_MESHES := {
	"golv": true, "golvreklam": true, "inre_band": true, "yttre_band": true,
	"stripes": true, "sarggolv": true, "goal_redblue": true, "goal_white": true,
	"lights": true, "publik": true, "pelare1": true, "pelare2": true,
	"pelare3": true, "pelare4": true, "jumbo": true, "jumboram": true, "jumbostag": true,
}

const COLOR_KEY_INDEX0_TEXTURES := {
	"goalba": true, "goalle": true, "goalri": true, "goalto": true,
}

const CHROMA_GREEN_TEXTURES := {
	"goalfr": true,
}

const KIT_SLOT_NAMES := {
	"armu": true, "tback202": true, "tside": true, "ttop": true,
	"short2": true, "short3": true, "shorts": true, "ben": true,
}


static func _find_child_ci(dir_path: String, target_name: String) -> String:
	var direct: String = dir_path.path_join(target_name)
	if FileAccess.file_exists(direct) or DirAccess.dir_exists_absolute(direct):
		return direct
	var da := DirAccess.open(dir_path)
	if da == null:
		return ""
	var low_target: String = target_name.to_lower()
	for d in da.get_directories():
		if d.to_lower() == low_target:
			return dir_path.path_join(d)
	for f in da.get_files():
		if f.to_lower() == low_target:
			return dir_path.path_join(f)
	return ""


static func _resolve_ci(root: String, parts: Array[String]) -> String:
	var cur: String = root
	for p in parts:
		cur = _find_child_ci(cur, p)
		if cur.is_empty():
			return ""
	return cur


static func validate_data_dir_detailed(dir_path: String) -> PackedStringArray:
	var missing := PackedStringArray()
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		missing.append("Mappen finns inte")
		return missing
	var required: Array[Array] = [
		["DATA", "IBKA.BIN"],
		["DATA", "MENU1.COL"],
		["DATA_MER", "MODELLER", "FIELD.L3D"],
		["DATA_MER", "SOUND", "0_MENY"],
	]
	for parts_raw in required:
		var parts: Array[String] = []
		for p in parts_raw:
			parts.append(str(p))
		if _resolve_ci(dir_path, parts).is_empty():
			missing.append("/".join(parts))
	return missing


static func validate_data_dir(dir_path: String) -> bool:
	return validate_data_dir_detailed(dir_path).is_empty()


static func find_data_dir() -> String:
	var candidates: Array[String] = []
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	candidates.append(exe_dir.path_join("DATA"))
	candidates.append(exe_dir)

	var res_dir: String = ProjectSettings.globalize_path("res://").simplify_path()
	if res_dir.ends_with("/"):
		res_dir = res_dir.left(res_dir.length() - 1)
	var parent_dir: String = res_dir.get_base_dir()
	if not parent_dir.is_empty():
		candidates.append(parent_dir.path_join("DATA"))
		candidates.append(parent_dir)

	var user_dir: String = ProjectSettings.globalize_path("user://")
	candidates.append(user_dir.path_join("DATA"))
	candidates.append(res_dir.path_join("DATA"))

	for c in candidates:
		if validate_data_dir(c):
			return c
		var child: String = _find_child_ci(c, "DATA")
		if not child.is_empty() and validate_data_dir(child):
			return child
	return ""


static func resolve_picked_data_dir(picked_path: String) -> String:
	if validate_data_dir(picked_path):
		return picked_path
	var sub: String = _find_child_ci(picked_path, "DATA")
	if not sub.is_empty() and validate_data_dir(sub):
		return sub
	return ""


func extract_all(data_dir: String, out_root: String, on_step: Callable = Callable()) -> Dictionary:
	if not validate_data_dir(data_dir):
		return {"ok": false, "error": "Ogiltig DATA-mapp: " + data_dir}

	var mk: Error = DirAccess.make_dir_recursive_absolute(out_root)
	if mk != OK:
		return {"ok": false, "error": "Kunde inte skapa utdatamapp: " + out_root}

	var steps := [
		["Extraherar lag & spelare...", Callable(self, "extract_teams")],
		["Extraherar menybilder & klubbmärken...", Callable(self, "extract_pics")],
		["Extraherar pixeltypsnitt...", Callable(self, "extract_fonts")],
		["Extraherar arena- & spelartexturer...", Callable(self, "extract_textures")],
		["Konverterar 3D-modeller & animationer...", Callable(self, "extract_models")],
		["Kopierar arenaljud & kommentarer...", Callable(self, "extract_audio")],
	]

	for i in range(steps.size()):
		if on_step.is_valid():
			on_step.call(i + 1, steps.size(), str(steps[i][0]))
		var cb: Callable = steps[i][1]
		var err_msg: String = cb.call(data_dir, out_root)
		if not err_msg.is_empty():
			return {"ok": false, "error": err_msg}

	var marker := FileAccess.open(out_root.path_join(".extracted_v1"), FileAccess.WRITE)
	if marker == null:
		return {"ok": false, "error": "Kunde inte skriva .extracted_v1 i " + out_root}
	marker.store_string("version=1\nsource=" + data_dir + "\n")
	marker.close()
	return {"ok": true, "out_root": out_root}


func _bytes_to_latin1_z(b: PackedByteArray, off: int, max_len: int) -> String:
	var limit: int = mini(off + max_len, b.size())
	var out: String = ""
	for i in range(off, limit):
		var c: int = b[i]
		if c == 0:
			break
		out += String.chr(c)
	return out


func _decode_uds_swedish(raw_str: String) -> String:
	return raw_str.replace("a", "Å").replace("e", "Ä").replace("o", "Ö").strip_edges()


func _round3(v: float) -> float:
	return roundf(v * 1000.0) / 1000.0


func _round4(v: float) -> float:
	return roundf(v * 10000.0) / 10000.0


func _round5(v: float) -> float:
	return roundf(v * 100000.0) / 100000.0


func extract_teams(data_dir: String, out_root: String) -> String:
	var out_dir: String = out_root.path_join("teams")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var data_sub: String = _find_child_ci(data_dir, "DATA")
	if data_sub.is_empty():
		return "Saknar undermapp DATA"

	var teams: Array = []
	for idx in range(CANONICAL_TEAMS.size()):
		var meta: Dictionary = CANONICAL_TEAMS[idx]
		var bin_path: String = _find_child_ci(data_sub, str(meta["bin"]))
		if bin_path.is_empty():
			return "Saknar lagfil: " + str(meta["bin"])
		var b: PackedByteArray = FileAccess.get_file_as_bytes(bin_path)
		if b.size() != 2108:
			return "Ovänad filstorlek i %s (%d)" % [str(meta["bin"]), b.size()]
		var raw_name: String = _bytes_to_latin1_z(b, 0, 256)
		var player_count: int = b.decode_u32(256)
		var players: Array = []
		var stat_sum: float = 0.0
		for pi in range(player_count):
			var off: int = 260 + pi * 308
			var number: int = b.decode_u32(off)
			var pname_raw: String = _bytes_to_latin1_z(b, off + 4, 256)
			var stats: Array = []
			for si in range(6):
				var sv: float = float(b.decode_double(off + 260 + si * 8))
				stats.append(_round3(sv))
				stat_sum += sv / 6.0
			players.append({
				"index": pi,
				"role": "GK" if pi == 0 else "FIELD",
				"number": number,
				"name": _decode_uds_swedish(pname_raw),
				"raw_name": pname_raw,
				"stats": stats,
			})
		var avg_rating: float = _round3(stat_sum / maxf(1.0, float(players.size())))
		teams.append({
			"index": idx,
			"id": meta["id"],
			"name": meta["display"],
			"raw_name": raw_name,
			"rating": avg_rating,
			"kit": {
				"shirt": meta["shirt"],
				"shorts": meta["shorts"],
				"socks": meta["socks"],
			},
			"colors": {
				"primary": meta["primary"],
				"secondary": meta["secondary"],
			},
			"logo": "ui/logos/cell_%02d.png" % int(meta["logo_cell"]),
			"players": players,
		})

	var f := FileAccess.open(out_dir.path_join("teams.json"), FileAccess.WRITE)
	if f == null:
		return "Kunde inte skriva teams.json"
	f.store_string(JSON.stringify({"teams": teams}, "  "))
	f.close()
	return ""


func _decode_pic(pic_path: String, transparent_zero: bool) -> Image:
	var b: PackedByteArray = FileAccess.get_file_as_bytes(pic_path)
	if b.size() < 846:
		return null
	var magic: int = b.decode_u16(4)
	if magic != 0x9500:
		push_error("AssetExtractor: Bad PIC magic in %s: 0x%X" % [pic_path, magic])
		return null
	var w: int = b.decode_u16(6)
	var h: int = b.decode_u16(8)
	if b.size() < 846 + w * h:
		return null

	var pal_off: int = 78
	var pix_off: int = 846
	if transparent_zero:
		var rgba := PackedByteArray()
		rgba.resize(w * h * 4)
		for i in range(w * h):
			var o: int = i * 4
			var idx: int = b[pix_off + i]
			if idx == 0:
				rgba[o] = 0
				rgba[o + 1] = 0
				rgba[o + 2] = 0
				rgba[o + 3] = 0
			else:
				var po: int = pal_off + idx * 3
				rgba[o] = b[po]
				rgba[o + 1] = b[po + 1]
				rgba[o + 2] = b[po + 2]
				rgba[o + 3] = 255
		return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)

	var rgb := PackedByteArray()
	rgb.resize(w * h * 3)
	for i in range(w * h):
		var o: int = i * 3
		var po: int = pal_off + b[pix_off + i] * 3
		rgb[o] = b[po]
		rgb[o + 1] = b[po + 1]
		rgb[o + 2] = b[po + 2]
	return Image.create_from_data(w, h, false, Image.FORMAT_RGB8, rgb)


func extract_pics(data_dir: String, out_root: String) -> String:
	var ui_dir: String = out_root.path_join("ui")
	var logos_dir: String = ui_dir.path_join("logos")
	DirAccess.make_dir_recursive_absolute(ui_dir)
	DirAccess.make_dir_recursive_absolute(logos_dir)

	var data_sub: String = _find_child_ci(data_dir, "DATA")
	var da := DirAccess.open(data_sub)
	if da == null:
		return "Kunde inte öppna DATA-mappen"

	var laglogo_alpha: Image = null
	var files: PackedStringArray = da.get_files()
	files.sort()
	for fn in files:
		if not fn.to_lower().ends_with(".pic"):
			continue
		var stem: String = fn.get_basename().to_lower()
		var pic_path: String = data_sub.path_join(fn)
		var img_opaque: Image = _decode_pic(pic_path, false)
		if img_opaque == null:
			return "Kunde inte avkoda PIC: " + fn
		img_opaque.save_png(ui_dir.path_join(stem + ".png"))

		if stem != "menuback" and stem != "playoff":
			var img_alpha: Image = _decode_pic(pic_path, true)
			if img_alpha == null:
				return "Kunde inte avkoda PIC-alfa: " + fn
			if stem in ["interfac", "domare", "innanim"]:
				for yy in range(img_alpha.get_height()):
					for xx in range(img_alpha.get_width()):
						var c: Color = img_alpha.get_pixel(xx, yy)
						if c.a > 0.0 and c.g8 >= 150 and float(c.g8) > float(c.r8) * 1.8 and float(c.g8) > float(c.b8) * 1.8:
							img_alpha.set_pixel(xx, yy, Color(0, 0, 0, 0))
			img_alpha.save_png(ui_dir.path_join(stem + "_alpha.png"))
			if stem == "laglogo":
				laglogo_alpha = img_alpha

	if laglogo_alpha != null:
		var cw: int = laglogo_alpha.get_width() / 4
		var ch: int = laglogo_alpha.get_height() / 3
		for r in range(3):
			for c in range(4):
				var idx: int = r * 4 + c
				var crop: Image = laglogo_alpha.get_region(Rect2i(c * cw, r * ch, cw, ch))
				crop.save_png(logos_dir.path_join("cell_%02d.png" % idx))
	return ""


func extract_fonts(data_dir: String, out_root: String) -> String:
	var fonts_dir: String = out_root.path_join("fonts")
	DirAccess.make_dir_recursive_absolute(fonts_dir)

	var col_path: String = _resolve_ci(data_dir, ["DATA", "MENU1.COL"])
	if col_path.is_empty():
		return "Saknar MENU1.COL"
	var col_b: PackedByteArray = FileAccess.get_file_as_bytes(col_path)
	if col_b.size() < 776:
		return "Ogiltig MENU1.COL"
	var pal_off: int = 8

	for fn in ["INNEBAND.LFT", "SMALL.LFT"]:
		var stem: String = fn.get_basename().to_lower()
		var lft_path: String = _resolve_ci(data_dir, ["DATA", fn])
		if lft_path.is_empty():
			return "Saknar typsnitt: " + fn
		var b: PackedByteArray = FileAccess.get_file_as_bytes(lft_path)
		if b.size() < 0x84C or b.slice(0, 4) != PackedByteArray([0x4C, 0x46, 0x54, 0x00]):
			return "Ogiltig LFT-header i " + fn

		var space_w: int = b.decode_u16(8)
		var glyph_h: int = b.decode_u16(10)

		var glyphs: Dictionary = {}
		var sorted_codes: Array[int] = []
		for i in range(224):
			var o: int = b.decode_u32(0x00C + i * 4)
			var w: int = b.decode_s16(0x68C + i * 2)
			if o == 0xFFFFFFFF or w <= 0:
				continue
			var data_start: int = 0x84C + o
			if data_start + w * glyph_h > b.size():
				continue
			var code: int = 32 + i
			glyphs[code] = [w, b.slice(data_start, data_start + w * glyph_h)]
			sorted_codes.append(code)
		sorted_codes.sort()

		var atlas_w: int = 256
		var pad: int = 2
		var x_cur: int = pad
		var y_cur: int = pad
		var positions: Dictionary = {}
		for code in sorted_codes:
			var gw: int = int(glyphs[code][0])
			if x_cur + gw + pad > atlas_w:
				x_cur = pad
				y_cur += glyph_h + pad
			positions[code] = [x_cur, y_cur, gw]
			x_cur += gw + pad

		var atlas_h: int = 1
		while atlas_h < y_cur + glyph_h + pad:
			atlas_h *= 2

		var atlas_rgba := PackedByteArray()
		atlas_rgba.resize(atlas_w * atlas_h * 4)
		atlas_rgba.fill(0)

		for code in sorted_codes:
			var pos_arr: Array = positions[code]
			var gx: int = int(pos_arr[0])
			var gy: int = int(pos_arr[1])
			var gw: int = int(pos_arr[2])
			var pix: PackedByteArray = glyphs[code][1]
			for row in range(glyph_h):
				for col in range(gw):
					var idx: int = pix[row * gw + col]
					if idx != 0:
						var po: int = pal_off + idx * 3
						var out_o: int = ((gy + row) * atlas_w + (gx + col)) * 4
						atlas_rgba[out_o] = col_b[po]
						atlas_rgba[out_o + 1] = col_b[po + 1]
						atlas_rgba[out_o + 2] = col_b[po + 2]
						atlas_rgba[out_o + 3] = 255

		var atlas_name: String = stem + "_0.png"
		var atlas_img := Image.create_from_data(atlas_w, atlas_h, false, Image.FORMAT_RGBA8, atlas_rgba)
		atlas_img.save_png(fonts_dir.path_join(atlas_name))

		var mapped: Dictionary = {}
		for code in sorted_codes:
			if code == 97 or code == 101 or code == 111:
				continue
			mapped[code] = positions[code]

		var sw_pairs := [[197, 97], [229, 97], [196, 101], [228, 101], [214, 111], [246, 111]]
		for sp in sw_pairs:
			if positions.has(sp[1]):
				mapped[sp[0]] = positions[sp[1]]
		if positions.has(69):
			mapped[201] = positions[69]
			mapped[233] = positions[69]
		for lc in range(97, 123):
			var uc: int = lc - 32
			if positions.has(uc):
				mapped[lc] = positions[uc]

		var map_codes: Array[int] = []
		for k in mapped.keys():
			map_codes.append(int(k))
		map_codes.sort()

		var char_entries: Array = []
		char_entries.append([32, 0, 0, 0, glyph_h, 0, 0, maxi(4, space_w / 2)])
		for code in map_codes:
			var p: Array = mapped[code]
			char_entries.append([code, int(p[0]), int(p[1]), int(p[2]), glyph_h, 0, 0, int(p[2]) + 1])

		var fnt_lines: PackedStringArray = [
			'info face="%s" size=-%d bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=0 padding=0,0,0,0 spacing=1,1 outline=0' % [stem, glyph_h],
			'common lineHeight=%d base=%d scaleW=%d scaleH=%d pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4' % [glyph_h + 2, glyph_h, atlas_w, atlas_h],
			'page id=0 file="%s"' % atlas_name,
			'chars count=%d' % char_entries.size(),
		]
		for ce in char_entries:
			fnt_lines.append("char id=%d x=%d y=%d width=%d height=%d xoffset=%d yoffset=%d xadvance=%d page=0 chnl=15" % ce)

		var f := FileAccess.open(fonts_dir.path_join(stem + ".fnt"), FileAccess.WRITE)
		if f == null:
			return "Kunde inte skriva %s.fnt" % stem
		f.store_string("\n".join(fnt_lines) + "\n")
		f.close()

	return ""


func _decode_paletted_tga_zero_alpha(raw: PackedByteArray) -> Image:
	if raw.size() < 18:
		return null
	var id_len: int = raw[0]
	var cmap_type: int = raw[1]
	var img_type: int = raw[2]
	var cmap_len: int = raw.decode_u16(5)
	var cmap_depth: int = raw[7]
	var w: int = raw.decode_u16(12)
	var h: int = raw.decode_u16(14)
	var bpp: int = raw[16]
	var desc: int = raw[17]
	if cmap_type != 1 or img_type != 1 or bpp != 8 or (cmap_depth != 24 and cmap_depth != 32):
		return null
	var cmap_bytes_per_entry: int = cmap_depth / 8
	var pal_off: int = 18 + id_len
	var pix_off: int = pal_off + cmap_len * cmap_bytes_per_entry
	if raw.size() < pix_off + w * h:
		return null

	var top_to_bottom: bool = (desc & 0x20) != 0
	var right_to_left: bool = (desc & 0x10) != 0
	var rgba := PackedByteArray()
	rgba.resize(w * h * 4)
	for sy in range(h):
		var dy: int = sy if top_to_bottom else (h - 1 - sy)
		for sx in range(w):
			var dx: int = (w - 1 - sx) if right_to_left else sx
			var idx: int = raw[pix_off + sy * w + sx]
			var out_o: int = (dy * w + dx) * 4
			if idx == 0:
				rgba[out_o] = 0
				rgba[out_o + 1] = 0
				rgba[out_o + 2] = 0
				rgba[out_o + 3] = 0
			else:
				var po: int = pal_off + idx * cmap_bytes_per_entry
				rgba[out_o] = raw[po + 2]
				rgba[out_o + 1] = raw[po + 1]
				rgba[out_o + 2] = raw[po]
				rgba[out_o + 3] = 255
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)


func _collect_tga_files(dir_path: String, root_len: int, out_list: Array) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	var dirs: PackedStringArray = da.get_directories()
	dirs.sort()
	for d in dirs:
		_collect_tga_files(dir_path.path_join(d), root_len, out_list)
	var files: PackedStringArray = da.get_files()
	files.sort()
	for f in files:
		if f.to_lower().ends_with(".tga"):
			var full: String = dir_path.path_join(f)
			var rel: String = full.substr(root_len).replace("\\", "/").to_lower()
			if rel.begins_with("/"):
				rel = rel.substr(1)
			out_list.append([full, rel.get_basename()])


func extract_textures(data_dir: String, out_root: String) -> String:
	var gfx_root: String = _resolve_ci(data_dir, ["DATA_MER", "GFX"])
	if gfx_root.is_empty():
		return "Saknar DATA_MER/GFX"
	var tex_out: String = out_root.path_join("textures")
	DirAccess.make_dir_recursive_absolute(tex_out)

	var entries: Array = []
	_collect_tga_files(gfx_root, gfx_root.length(), entries)

	for item in entries:
		var src_path: String = str(item[0])
		var rel_no_ext: String = str(item[1])
		var dst_path: String = tex_out.path_join(rel_no_ext + ".png")
		DirAccess.make_dir_recursive_absolute(dst_path.get_base_dir())

		var raw: PackedByteArray = FileAccess.get_file_as_bytes(src_path)
		var img: Image = null
		if COLOR_KEY_INDEX0_TEXTURES.has(rel_no_ext):
			img = _decode_paletted_tga_zero_alpha(raw)
		if img == null:
			img = Image.new()
			var err: Error = img.load_tga_from_buffer(raw)
			if err != OK:
				return "Kunde inte läsa TGA (%s): fel %d" % [rel_no_ext, err]
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			if CHROMA_GREEN_TEXTURES.has(rel_no_ext):
				for yy in range(img.get_height()):
					for xx in range(img.get_width()):
						var c: Color = img.get_pixel(xx, yy)
						if c.g8 >= 180 and float(c.g8) > float(c.r8) * 2.0 and float(c.g8) > float(c.b8) * 2.0:
							img.set_pixel(xx, yy, Color(0, 0, 0, 0))
		img.save_png(dst_path)

	return ""


func _normalize_tex_path(raw_tex: String) -> Array[String]:
	if raw_tex.is_empty():
		return ["", ""]
	var t: String = raw_tex.replace("\\", "/").strip_edges().to_lower()
	if t == "tarkett/#temp/m5":
		t = "tarkett/m5"
	elif t == "ben":
		t = "tarkett/sowhite/ben"

	var kit_slot: String = ""
	var parts: PackedStringArray = t.split("/")
	if parts.size() == 3 and parts[0] == "tarkett" and parts[1] in ["shwhite", "trwhite", "sowhite"]:
		if KIT_SLOT_NAMES.has(parts[2]):
			kit_slot = parts[2]
	return [t, kit_slot]


func _parse_l3d(l3d_path: String, bake_static_pivots: bool) -> Dictionary:
	var b: PackedByteArray = FileAccess.get_file_as_bytes(l3d_path)
	if b.size() < 6:
		return {}
	var root_tag: int = b.decode_u16(0)
	var root_sz: int = b.decode_u32(2)
	if root_tag != 0x1000 or root_sz != b.size():
		return {}

	var materials: Dictionary = {}
	var meshes: Dictionary = {}
	var pos: int = 6

	while pos + 6 <= b.size():
		var tag: int = b.decode_u16(pos)
		var size: int = b.decode_u32(pos + 2)
		if tag == 0x3000:
			var mp: int = pos + 6
			while mp + 6 <= pos + size:
				var mt: int = b.decode_u16(mp)
				var ms: int = b.decode_u32(mp + 2)
				if mt != 0x3100:
					break
				var mat := {"id": 0, "name": "", "tex": "", "kit_slot": "", "alpha": 1.0, "diffuse": [1.0, 1.0, 1.0]}
				var ip: int = mp + 6
				while ip + 6 <= mp + ms:
					var it: int = b.decode_u16(ip)
					var isz: int = b.decode_u32(ip + 2)
					var pay_off: int = ip + 6
					var pay_len: int = isz - 6
					if it == 0x8001:
						mat["name"] = _bytes_to_latin1_z(b, pay_off, pay_len)
					elif it == 0x3110:
						mat["id"] = b.decode_u32(pay_off)
					elif it == 0x3130:
						var norm: Array[String] = _normalize_tex_path(_bytes_to_latin1_z(b, pay_off, pay_len))
						mat["tex"] = norm[0]
						mat["kit_slot"] = norm[1]
					elif it == 0x3140:
						mat["alpha"] = _round4(b.decode_float(pay_off))
					elif it == 0x3150 and pay_len >= 24:
						mat["diffuse"] = [
							_round4(b.decode_float(pay_off + 12)),
							_round4(b.decode_float(pay_off + 16)),
							_round4(b.decode_float(pay_off + 20)),
						]
					ip += isz
				materials[str(mat["id"])] = mat
				mp += ms

		elif tag == 0x4000:
			var mp: int = pos + 6
			while mp + 6 <= pos + size:
				var mt: int = b.decode_u16(mp)
				var ms: int = b.decode_u32(mp + 2)
				if mt != 0x4100:
					break
				var mname: String = ""
				var pivot: Array[float] = [0.0, 0.0, 0.0]
				var verts: Array = []
				var faces: Array = []
				var uvs: Array = []
				var ip: int = mp + 6
				while ip + 6 <= mp + ms:
					var it: int = b.decode_u16(ip)
					var isz: int = b.decode_u32(ip + 2)
					var pay_off: int = ip + 6
					var pay_len: int = isz - 6
					if it == 0x8001:
						mname = _bytes_to_latin1_z(b, pay_off, pay_len)
					elif it == 0x4120 and pay_len >= 12:
						pivot = [b.decode_float(pay_off), b.decode_float(pay_off + 4), b.decode_float(pay_off + 8)]
					elif it == 0x4130 and pay_len >= 4:
						var vcnt: int = b.decode_u32(pay_off)
						for vi in range(vcnt):
							var vo: int = pay_off + 4 + vi * 12
							verts.append([b.decode_float(vo), b.decode_float(vo + 4), b.decode_float(vo + 8)])
					elif it == 0x4150 and pay_len >= 4:
						var fcnt: int = b.decode_u32(pay_off)
						for fi in range(fcnt):
							var fo: int = pay_off + 4 + fi * 16
							faces.append([b.decode_u32(fo), b.decode_u32(fo + 4), b.decode_u32(fo + 8), b.decode_u32(fo + 12)])
					elif it == 0x4160:
						var ucnt: int = pay_len / 24
						for ui in range(ucnt):
							var uo: int = pay_off + ui * 24
							uvs.append([
								b.decode_float(uo), b.decode_float(uo + 4),
								b.decode_float(uo + 8), b.decode_float(uo + 12),
								b.decode_float(uo + 16), b.decode_float(uo + 20),
							])
					ip += isz

				var use_pivot: bool = bake_static_pivots and STATIC_FIELD_MESHES.has(mname)
				var out_verts: Array = []
				for v in verts:
					var vx: float = float(v[0])
					var vy: float = float(v[1])
					var vz: float = float(v[2])
					if use_pivot:
						vx += pivot[0]
						vy += pivot[1]
						vz += pivot[2]
					out_verts.append([_round5(vx), _round5(vy), _round5(-vz)])

				var surfaces_map: Dictionary = {}
				for fi in range(faces.size()):
					var fc: Array = faces[fi]
					var mat_key: String = str(fc[0])
					var uv: Array = uvs[fi] if fi < uvs.size() else [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
					var entry: Array = [
						fc[1], fc[3], fc[2],
						_round5(float(uv[0])), _round5(float(uv[1])),
						_round5(float(uv[4])), _round5(float(uv[5])),
						_round5(float(uv[2])), _round5(float(uv[3])),
					]
					if not surfaces_map.has(mat_key):
						surfaces_map[mat_key] = []
					surfaces_map[mat_key].append(entry)

				meshes[mname] = {
					"pivot": [_round5(pivot[0]), _round5(pivot[1]), _round5(-pivot[2])],
					"verts": out_verts,
					"surfaces": surfaces_map,
				}
				mp += ms
		pos += size

	return {"materials": materials, "meshes": meshes}


func extract_models(data_dir: String, out_root: String) -> String:
	var mod_out: String = out_root.path_join("models")
	DirAccess.make_dir_recursive_absolute(mod_out)
	for spec in [["FIELD.L3D", true], ["KEEPER.L3D", false], ["PL_ANIM.L3D", false]]:
		var fn: String = str(spec[0])
		var bake_static: bool = bool(spec[1])
		var src: String = _resolve_ci(data_dir, ["DATA_MER", "MODELLER", fn])
		if src.is_empty():
			return "Saknar 3D-modell: " + fn
		var data: Dictionary = _parse_l3d(src, bake_static)
		if data.is_empty():
			return "Kunde inte tolka 3D-modell: " + fn
		var dst: String = mod_out.path_join(fn.get_basename().to_lower() + ".json")
		var f := FileAccess.open(dst, FileAccess.WRITE)
		if f == null:
			return "Kunde inte skriva modell-JSON: " + dst
		f.store_string(JSON.stringify(data))
		f.close()
	return ""


func extract_audio(data_dir: String, out_root: String) -> String:
	var snd_src: String = _resolve_ci(data_dir, ["DATA_MER", "SOUND"])
	if snd_src.is_empty():
		return "Saknar DATA_MER/SOUND"
	var snd_dst: String = out_root.path_join("audio")
	var mapping := {
		"0_MENY": "menu",
		"1_SPEL": "game",
		"2_JUMBO": "jumbo",
		"3_MATS1": "mats1",
		"4_MATS2": "mats2",
	}
	for src_sub in mapping.keys():
		var sdir: String = _find_child_ci(snd_src, str(src_sub))
		if sdir.is_empty():
			return "Saknar ljudmapp: " + str(src_sub)
		var ddir: String = snd_dst.path_join(str(mapping[src_sub]))
		DirAccess.make_dir_recursive_absolute(ddir)
		var da := DirAccess.open(sdir)
		if da == null:
			return "Kunde inte öppna ljudmapp: " + sdir
		var files: PackedStringArray = da.get_files()
		files.sort()
		for wav in files:
			if not wav.to_lower().ends_with(".wav"):
				continue
			var bytes: PackedByteArray = FileAccess.get_file_as_bytes(sdir.path_join(wav))
			if bytes.size() < 12 or bytes.slice(0, 4) != PackedByteArray([0x52, 0x49, 0x46, 0x46]) or bytes.slice(8, 12) != PackedByteArray([0x57, 0x41, 0x56, 0x45]):
				return "Ogiltig WAV-fil: " + wav
			var dst_wav: String = ddir.path_join(wav.to_lower())
			var wf := FileAccess.open(dst_wav, FileAccess.WRITE)
			if wf == null:
				return "Kunde inte skriva WAV-fil: " + dst_wav
			wf.store_buffer(bytes)
			wf.close()
	return ""
