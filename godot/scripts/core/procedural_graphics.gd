extends RefCounted

# Same as the original FIELD model's inner boards (inre_band): 20 x 40, 1 m corner radius.
const RINK_HALF_X: float = 10.0
const RINK_HALF_Z: float = 20.0
const CORNER_R: float = 1.0
const BALL_R: float = 0.11
const GOAL_Z: float = 16.53
const GOAL_BACK_Z: float = 17.18
const GOAL_HALF_W: float = 0.80
const GOAL_H: float = 1.15

const SHIRT_COLORS := {
	"shwhite": [Color(0.95, 0.96, 0.98), Color(0.18, 0.38, 0.85)],
	"shblue": [Color(0.14, 0.36, 0.84), Color(0.95, 0.82, 0.16)],
	"shred": [Color(0.84, 0.15, 0.17), Color(0.96, 0.96, 0.98)],
	"shredwhi": [Color(0.84, 0.15, 0.17), Color(0.97, 0.97, 0.99)],
	"shyellow": [Color(0.96, 0.78, 0.12), Color(0.12, 0.24, 0.56)],
	"shyelpur": [Color(0.92, 0.74, 0.12), Color(0.48, 0.14, 0.78)],
}

const SHORTS_COLORS := {
	"trwhite": Color(0.94, 0.95, 0.97),
	"trblack": Color(0.14, 0.15, 0.18),
	"trred": Color(0.80, 0.14, 0.16),
	"trpurple": Color(0.44, 0.12, 0.70),
	"trblue": Color(0.14, 0.30, 0.76),
}

const SOCKS_COLORS := {
	"sowhite": Color(0.94, 0.95, 0.97),
	"soblue": Color(0.14, 0.34, 0.80),
	"sored": Color(0.82, 0.15, 0.18),
	"sopurple": Color(0.46, 0.14, 0.74),
}


static func _make_mat(color: Color, tex: Texture2D = null, alpha: bool = false, alpha_scissor: bool = false, unshaded: bool = false, emission: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.82
	mat.metallic = 0.0
	mat.albedo_color = color
	if tex != null:
		mat.albedo_texture = tex
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if alpha_scissor:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.45
	elif alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if emission:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.75
	return mat


static func _add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, uv_scale: Vector2 = Vector2.ONE) -> void:
	var n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
	if n.length_squared() < 0.0001:
		n = Vector3.UP
	var uv0 := Vector2(0.0, 0.0)
	var uv1 := Vector2(uv_scale.x, 0.0)
	var uv2 := Vector2(uv_scale.x, uv_scale.y)
	var uv3 := Vector2(0.0, uv_scale.y)

	st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(uv1); st.add_vertex(p1)
	st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)

	st.set_normal(n); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_uv(uv2); st.add_vertex(p2)
	st.set_normal(n); st.set_uv(uv3); st.add_vertex(p3)


static func _add_box(st: SurfaceTool, center: Vector3, size: Vector3, rx: float = 0.0, ry: float = 0.0, rz: float = 0.0) -> void:
	var h: Vector3 = size * 0.5
	var basis := Basis.from_euler(Vector3(rx, ry, rz))
	var pts: Array[Vector3] = [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
		Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z),
		Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
	]
	for i in range(8):
		pts[i] = center + basis * pts[i]
	# +Z, -Z, +X, -X, +Y, -Y
	_add_quad(st, pts[4], pts[5], pts[6], pts[7])
	_add_quad(st, pts[1], pts[0], pts[3], pts[2])
	_add_quad(st, pts[5], pts[1], pts[2], pts[6])
	_add_quad(st, pts[0], pts[4], pts[7], pts[3])
	_add_quad(st, pts[3], pts[2], pts[6], pts[7])
	_add_quad(st, pts[4], pts[5], pts[1], pts[0])


static func _commit_box_mesh(boxes: Array, mat: Material) -> ArrayMesh:
	var am := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in boxes:
		var rx: float = b[2] if b.size() > 2 else 0.0
		var ry: float = b[3] if b.size() > 3 else 0.0
		var rz: float = b[4] if b.size() > 4 else 0.0
		_add_box(st, b[0], b[1], rx, ry, rz)
	st.set_material(mat)
	st.commit(am)
	return am


static func _build_rink_perimeter() -> Array[Vector2]:
	var hx: float = RINK_HALF_X
	var hz: float = RINK_HALF_Z
	var r: float = CORNER_R
	var ix: float = hx - r
	var iz: float = hz - r
	var pts: Array[Vector2] = []
	var corners := [
		[Vector2(ix, iz), 0.0, PI * 0.5],
		[Vector2(-ix, iz), PI * 0.5, PI],
		[Vector2(-ix, -iz), PI, PI * 1.5],
		[Vector2(ix, -iz), PI * 1.5, TAU],
	]
	var steps: int = 8
	for c in corners:
		var ctr: Vector2 = c[0]
		var a0: float = float(c[1])
		var a1: float = float(c[2])
		for i in range(steps + 1):
			var ang: float = lerpf(a0, a1, float(i) / float(steps))
			pts.append(ctr + Vector2(cos(ang), sin(ang)) * r)
	return pts


static func _make_court_texture() -> ImageTexture:
	var w: int = 512
	var h: int = 1024
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var outer_col := Color(0.11, 0.21, 0.38)
	var court_col := Color(0.16, 0.44, 0.78)
	var crease_col := Color(0.12, 0.35, 0.66)
	var line_col := Color(0.95, 0.97, 1.0)
	var gold_col := Color(0.95, 0.80, 0.18)

	img.fill(outer_col)

	var map_w: float = 28.0
	var map_h: float = 48.0
	var hx: float = RINK_HALF_X
	var hz: float = RINK_HALF_Z
	var cr: float = CORNER_R
	var ix: float = hx - cr
	var iz: float = hz - cr

	for py in range(h):
		var wz: float = (float(py) / float(h - 1) - 0.5) * map_h
		var az: float = absf(wz)
		for px in range(w):
			var wx: float = (float(px) / float(w - 1) - 0.5) * map_w
			var ax: float = absf(wx)
			var inside_rink: bool = ax <= hx and az <= hz
			if inside_rink and ax > ix and az > iz:
				if Vector2(ax - ix, az - iz).length() > cr:
					inside_rink = false
			if not inside_rink:
				continue

			var col: Color = court_col
			# Subtle parquet/tarkett plank stripe
			if int(floorf((wx + 10.0) * 2.0)) % 2 == 0:
				col = col.lightened(0.03)

			# Goal creases (centered around Z = +-16.53)
			var crease_z: float = GOAL_Z - 0.25
			var in_crease: bool = az > crease_z - 1.15 and az < crease_z + 1.05 and ax < 2.05
			if in_crease:
				col = crease_col
				if absf(az - (crease_z - 1.15)) < 0.08 or (az <= crease_z + 1.05 and absf(ax - 2.05) < 0.08):
					col = line_col

			# Center line & center circle (radius 3.0m)
			if absf(wz) < 0.075:
				col = line_col
			var r_center: float = sqrt(wx * wx + wz * wz)
			if absf(r_center - 3.0) < 0.07:
				col = line_col
			elif r_center < 0.22:
				col = gold_col

			# Faceoff crosses at (+-5.5, +-11.5) and (+-5.5, 0)
			if absf(az - 11.5) < 0.14 and absf(ax - 5.5) < 0.14:
				col = line_col
			elif absf(wz) < 0.14 and absf(ax - 5.5) < 0.14:
				col = line_col

			# Dashed goal lines at +-16.53
			if absf(az - GOAL_Z) < 0.055 and ax < hx - 0.4:
				col = line_col

			img.set_pixel(px, py, col)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_net_texture() -> ImageTexture:
	var s: int = 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for y in range(s):
		for x in range(s):
			if (x % 8) <= 1 or (y % 8) <= 1:
				img.set_pixel(x, y, Color(0.95, 0.97, 1.0, 1.0))
	return ImageTexture.create_from_image(img)


static func _make_jumbo_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 96
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var t: float = float(y) / float(h)
		var bg := Color(0.06, 0.15, 0.36).lerp(Color(0.10, 0.26, 0.56), t)
		for x in range(w):
			var c: Color = bg
			if y < 8 or y >= h - 8 or x < 6 or x >= w - 6:
				c = Color(0.96, 0.80, 0.16)
			elif absf(float(y) - float(h) * 0.5) < 12.0 and ((x / 10) % 2 == 0):
				c = Color(0.98, 0.94, 0.65)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _make_crowd_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var palette: Array[Color] = [
		Color(0.14, 0.22, 0.42), Color(0.85, 0.24, 0.24),
		Color(0.95, 0.80, 0.22), Color(0.90, 0.92, 0.96),
		Color(0.22, 0.54, 0.86), Color(0.18, 0.18, 0.24),
	]
	for y in range(h):
		for x in range(w):
			var row: int = y / 8
			var seat: int = x / 6
			var c: Color = Color(0.08, 0.11, 0.18)
			if (y % 8) >= 2 and (x % 6) >= 1 and ((row * 17 + seat * 31) % 5 != 0):
				c = palette[(row * 7 + seat * 13) % palette.size()]
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _make_disc_texture(size_px: int, inner_col: Color, ring_only: bool) -> ImageTexture:
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var half: float = float(size_px - 1) * 0.5
	for y in range(size_px):
		for x in range(size_px):
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if ring_only:
				if r >= 0.68 and r <= 0.98:
					var edge: float = 1.0 - absf(r - 0.83) / 0.16
					img.set_pixel(x, y, Color(inner_col.r, inner_col.g, inner_col.b, clampf(edge * 1.15, 0.0, 1.0) * inner_col.a))
			elif r <= 1.0:
				var a: float = pow(1.0 - r, 0.85) * inner_col.a
				img.set_pixel(x, y, Color(inner_col.r, inner_col.g, inner_col.b, a))
	return ImageTexture.create_from_image(img)


static func _build_rink_boards(perim: Array[Vector2], outer_offset: float, height: float, mat: Material, is_inner: bool) -> ArrayMesh:
	var am := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = perim.size()
	for i in range(n):
		var a2: Vector2 = perim[i]
		var b2: Vector2 = perim[(i + 1) % n]
		var seg: Vector2 = b2 - a2
		if seg.length_squared() < 0.0001:
			continue
		var out_n: Vector2 = Vector2(seg.y, -seg.x).normalized()
		if out_n.dot(a2) < 0.0:
			out_n = -out_n
		var pa: Vector2 = a2 + out_n * outer_offset
		var pb: Vector2 = b2 + out_n * outer_offset
		if is_inner:
			_add_quad(
				st,
				Vector3(pa.x, 0.0, pa.y),
				Vector3(pb.x, 0.0, pb.y),
				Vector3(pb.x, height, pb.y),
				Vector3(pa.x, height, pa.y)
			)
		else:
			# Top blue cap strip + outer board face
			var pa_in: Vector2 = a2
			var pb_in: Vector2 = b2
			_add_quad(
				st,
				Vector3(pa_in.x, height, pa_in.y),
				Vector3(pb_in.x, height, pb_in.y),
				Vector3(pb.x, height, pb.y),
				Vector3(pa.x, height, pa.y)
			)
			_add_quad(
				st,
				Vector3(pb.x, 0.0, pb.y),
				Vector3(pa.x, 0.0, pa.y),
				Vector3(pa.x, height, pa.y),
				Vector3(pb.x, height, pb.y)
			)
	st.set_material(mat)
	st.commit(am)
	return am


static func build_arena_meshes() -> Dictionary:
	var out: Dictionary = {}

	# Floor
	var golv_am := ArrayMesh.new()
	var gst := SurfaceTool.new()
	gst.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(gst, Vector3(-14.0, 0.0, -24.0), Vector3(14.0, 0.0, -24.0), Vector3(14.0, 0.0, 24.0), Vector3(-14.0, 0.0, 24.0))
	gst.set_material(_make_mat(Color.WHITE, _make_court_texture()))
	gst.commit(golv_am)
	out["golv"] = golv_am

	# Rink boards
	var perim: Array[Vector2] = _build_rink_perimeter()
	out["inre_band"] = _build_rink_boards(perim, 0.0, 0.50, _make_mat(Color(0.95, 0.97, 0.99)), true)
	out["yttre_band"] = _build_rink_boards(perim, 0.14, 0.51, _make_mat(Color(0.10, 0.34, 0.78)), false)

	# Goals at Z = +-16.53..+-17.18
	var g_boxes: Array = []
	var net_am := ArrayMesh.new()
	var nst := SurfaceTool.new()
	nst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sgn in [-1.0, 1.0]:
		var zf: float = sgn * GOAL_Z
		var zb: float = sgn * GOAL_BACK_Z
		var zm: float = (zf + zb) * 0.5
		var d: float = absf(zb - zf)
		var hw: float = GOAL_HALF_W
		var gh: float = GOAL_H
		# Front posts, crossbar, back base frame, back top corners
		g_boxes.append([Vector3(-hw, gh * 0.5, zf), Vector3(0.06, gh, 0.06)])
		g_boxes.append([Vector3(hw, gh * 0.5, zf), Vector3(0.06, gh, 0.06)])
		g_boxes.append([Vector3(0.0, gh, zf), Vector3(hw * 2.0 + 0.06, 0.06, 0.06)])
		g_boxes.append([Vector3(-hw, 0.03, zm), Vector3(0.05, 0.05, d)])
		g_boxes.append([Vector3(hw, 0.03, zm), Vector3(0.05, 0.05, d)])
		g_boxes.append([Vector3(0.0, 0.03, zb), Vector3(hw * 2.0 + 0.05, 0.05, 0.05)])
		g_boxes.append([Vector3(-hw, gh * 0.5, zb), Vector3(0.04, gh, 0.04)])
		g_boxes.append([Vector3(hw, gh * 0.5, zb), Vector3(0.04, gh, 0.04)])
		g_boxes.append([Vector3(-hw, gh, zm), Vector3(0.04, 0.04, d)])
		g_boxes.append([Vector3(hw, gh, zm), Vector3(0.04, 0.04, d)])
		g_boxes.append([Vector3(0.0, gh, zb), Vector3(hw * 2.0, 0.04, 0.04)])

		# Net panels (back, left, right, top)
		_add_quad(nst, Vector3(-hw, 0.0, zb), Vector3(hw, 0.0, zb), Vector3(hw, gh, zb), Vector3(-hw, gh, zb), Vector2(4, 3))
		_add_quad(nst, Vector3(-hw, 0.0, zf), Vector3(-hw, 0.0, zb), Vector3(-hw, gh, zb), Vector3(-hw, gh, zf), Vector2(2, 3))
		_add_quad(nst, Vector3(hw, 0.0, zf), Vector3(hw, 0.0, zb), Vector3(hw, gh, zb), Vector3(hw, gh, zf), Vector2(2, 3))
		_add_quad(nst, Vector3(-hw, gh, zf), Vector3(hw, gh, zf), Vector3(hw, gh, zb), Vector3(-hw, gh, zb), Vector2(4, 2))

	out["goal_redblue"] = _commit_box_mesh(g_boxes, _make_mat(Color(0.88, 0.14, 0.16)))
	nst.set_material(_make_mat(Color.WHITE, _make_net_texture(), false, true))
	nst.commit(net_am)
	out["goal_white"] = net_am

	# Hanging Jumbotron at X=[-2,2], Y=[9,12], Z=[-2,2]
	out["jumbo"] = _commit_box_mesh(
		[[Vector3(0.0, 10.5, 0.0), Vector3(4.0, 2.7, 4.0)]],
		_make_mat(Color.WHITE, _make_jumbo_texture(), false, false, true)
	)
	out["jumboram"] = _commit_box_mesh([
		[Vector3(0.0, 11.95, 0.0), Vector3(4.25, 0.28, 4.25)],
		[Vector3(0.0, 9.05, 0.0), Vector3(4.25, 0.28, 4.25)],
	], _make_mat(Color(0.10, 0.14, 0.22)))
	out["jumbostag"] = _commit_box_mesh([
		[Vector3(-1.8, 14.0, -1.8), Vector3(0.12, 4.0, 0.12)],
		[Vector3(1.8, 14.0, -1.8), Vector3(0.12, 4.0, 0.12)],
		[Vector3(-1.8, 14.0, 1.8), Vector3(0.12, 4.0, 0.12)],
		[Vector3(1.8, 14.0, 1.8), Vector3(0.12, 4.0, 0.12)],
	], _make_mat(Color(0.24, 0.28, 0.34)))

	# Tiered bleachers / crowd around hall perimeter
	var pub_am := ArrayMesh.new()
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(pst, Vector3(-13.8, 0.2, -21.0), Vector3(-13.8, 0.2, 21.0), Vector3(-17.8, 4.8, 21.0), Vector3(-17.8, 4.8, -21.0), Vector2(8, 2))
	_add_quad(pst, Vector3(13.8, 0.2, 21.0), Vector3(13.8, 0.2, -21.0), Vector3(17.8, 4.8, -21.0), Vector3(17.8, 4.8, 21.0), Vector2(8, 2))
	_add_quad(pst, Vector3(-14.0, 0.2, -23.5), Vector3(14.0, 0.2, -23.5), Vector3(14.0, 4.8, -27.5), Vector3(-14.0, 4.8, -27.5), Vector2(6, 2))
	_add_quad(pst, Vector3(14.0, 0.2, 23.5), Vector3(-14.0, 0.2, 23.5), Vector3(-14.0, 4.8, 27.5), Vector3(14.0, 4.8, 27.5), Vector2(6, 2))
	pst.set_material(_make_mat(Color.WHITE, _make_crowd_texture()))
	pst.commit(pub_am)
	out["publik"] = pub_am

	# Hall corner pillars & ceiling light bars
	var pil_mat := _make_mat(Color(0.22, 0.28, 0.38))
	var pcoords := [Vector3(-13.5, 6.5, -23.0), Vector3(13.5, 6.5, -23.0), Vector3(-13.5, 6.5, 23.0), Vector3(13.5, 6.5, 23.0)]
	for i in range(4):
		out["pelare%d" % (i + 1)] = _commit_box_mesh([[pcoords[i], Vector3(0.9, 13.0, 0.9)]], pil_mat)

	out["lights"] = _commit_box_mesh([
		[Vector3(-5.5, 13.5, -10.0), Vector3(2.2, 0.22, 5.0)],
		[Vector3(5.5, 13.5, -10.0), Vector3(2.2, 0.22, 5.0)],
		[Vector3(-5.5, 13.5, 10.0), Vector3(2.2, 0.22, 5.0)],
		[Vector3(5.5, 13.5, 10.0), Vector3(2.2, 0.22, 5.0)],
	], _make_mat(Color(1.0, 0.98, 0.92), null, false, false, true, true))

	# Ball (white sphere r=0.11, center at y=0.11)
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	sm.radial_segments = 16
	sm.rings = 10
	var ball_am := ArrayMesh.new()
	var bst := SurfaceTool.new()
	bst.create_from(sm, 0)
	bst.set_material(_make_mat(Color(0.98, 0.98, 0.99)))
	bst.commit(ball_am)
	# Lift sphere by BALL_R? FloorballBall sets y=0.02 on reset, keep centered cleanly
	out["ball"] = ball_am

	# Shadows & selection markers
	out["ball_shadow"] = _make_floor_quad_mesh(0.32, _make_mat(Color.WHITE, _make_disc_texture(32, Color(0.03, 0.04, 0.07, 0.45), false), true, false, true))
	out["player_shadow1"] = _make_floor_quad_mesh(0.95, _make_mat(Color.WHITE, _make_disc_texture(48, Color(0.03, 0.04, 0.07, 0.42), false), true, false, true))
	out["marker1"] = _make_floor_quad_mesh(1.18, _make_mat(Color.WHITE, _make_disc_texture(64, Color(1.0, 0.88, 0.15, 0.95), true), true, false, true))
	out["marker2"] = _make_floor_quad_mesh(1.18, _make_mat(Color.WHITE, _make_disc_texture(64, Color(0.25, 0.92, 1.0, 0.95), true), true, false, true))
	return out


static func _make_floor_quad_mesh(size_m: float, mat: Material) -> ArrayMesh:
	var h: float = size_m * 0.5
	var am := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad(st, Vector3(-h, 0.0, -h), Vector3(h, 0.0, -h), Vector3(h, 0.0, h), Vector3(-h, 0.0, h))
	st.set_material(mat)
	st.commit(am)
	return am


static func _commit_colored_parts(groups: Array) -> ArrayMesh:
	# Each entry in groups: [Array of boxes, StandardMaterial3D]
	var am := ArrayMesh.new()
	for g in groups:
		var boxes: Array = g[0]
		if boxes.is_empty():
			continue
		var mat: Material = g[1]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for b in boxes:
			var rx: float = b[2] if b.size() > 2 else 0.0
			var ry: float = b[3] if b.size() > 3 else 0.0
			var rz: float = b[4] if b.size() > 4 else 0.0
			_add_box(st, b[0], b[1], rx, ry, rz)
		st.set_material(mat)
		st.commit(am)
	return am


static func _build_player_upper(shirt_col: Color, accent_col: Color, stick_rot_x: float, raise_arms: bool, stride_swing: float) -> ArrayMesh:
	var m_shirt := _make_mat(shirt_col)
	var m_acc := _make_mat(accent_col)
	var m_skin := _make_mat(Color(0.93, 0.76, 0.63))
	var m_hair := _make_mat(Color(0.22, 0.16, 0.11))
	var m_stick := _make_mat(Color(0.10, 0.11, 0.13))
	var m_blade := _make_mat(Color(0.95, 0.85, 0.18))

	var torso_tilt: float = -0.14 if not raise_arms else 0.06
	var arm_l_rx: float = -2.3 if raise_arms else (-0.25 + stride_swing)
	var arm_r_rx: float = -2.3 if raise_arms else (-0.45 - stride_swing * 0.5 + stick_rot_x)
	var stick_rx: float = -2.1 if raise_arms else (0.58 + stick_rot_x)

	var blade_y: float = 1.95 if raise_arms else (0.08 + maxf(0.0, -stick_rot_x) * 0.65)
	var blade_z: float = -0.25 if raise_arms else (-0.56 - stick_rot_x * 0.22)

	return _commit_colored_parts([
		[[[Vector3(0.0, 1.12, 0.0), Vector3(0.42, 0.50, 0.24), torso_tilt, 0.0, 0.0]], m_shirt],
		[[[Vector3(0.0, 1.16, -0.125), Vector3(0.43, 0.10, 0.02), torso_tilt, 0.0, 0.0]], m_acc],
		[[
			[Vector3(-0.27, 1.18 if not raise_arms else 1.52, -0.05 if not raise_arms else -0.12), Vector3(0.12, 0.44, 0.12), arm_l_rx, 0.0, 0.10],
			[Vector3(0.27, 1.16 if not raise_arms else 1.52, -0.10 if not raise_arms else -0.12), Vector3(0.12, 0.44, 0.12), arm_r_rx, 0.0, -0.10],
		], m_shirt],
		[[
			[Vector3(0.0, 1.54, -0.03), Vector3(0.22, 0.24, 0.22)],
			[Vector3(-0.27, 0.94 if not raise_arms else 1.74, -0.15), Vector3(0.10, 0.10, 0.10)],
			[Vector3(0.25, 0.92 if not raise_arms else 1.74, -0.22), Vector3(0.10, 0.10, 0.10)],
		], m_skin],
		[[[Vector3(0.0, 1.66, 0.0), Vector3(0.24, 0.09, 0.24)]], m_hair],
		[[[Vector3(0.16, 0.62 if not raise_arms else 1.55, -0.36 if not raise_arms else -0.22), Vector3(0.035, 1.12, 0.035), stick_rx, 0.0, 0.08]], m_stick],
		[[[Vector3(0.11, blade_y, blade_z), Vector3(0.22, 0.08, 0.04), 0.0, 0.25, 0.0]], m_blade],
	])


static func _build_player_lower(shorts_col: Color, socks_col: Color, stride: float) -> ArrayMesh:
	var m_shorts := _make_mat(shorts_col)
	var m_socks := _make_mat(socks_col)
	var m_skin := _make_mat(Color(0.93, 0.76, 0.63))
	var m_shoe := _make_mat(Color(0.95, 0.96, 0.98))

	var l_ang: float = stride
	var r_ang: float = -stride
	var lz: float = sin(l_ang) * 0.18
	var rz: float = sin(r_ang) * 0.18

	return _commit_colored_parts([
		[[
			[Vector3(0.0, 0.80, 0.0), Vector3(0.40, 0.22, 0.24)],
			[Vector3(-0.11, 0.68, lz * 0.35), Vector3(0.16, 0.18, 0.18), l_ang * 0.5, 0.0, 0.0],
			[Vector3(0.11, 0.68, rz * 0.35), Vector3(0.16, 0.18, 0.18), r_ang * 0.5, 0.0, 0.0],
		], m_shorts],
		[[
			[Vector3(-0.11, 0.50, lz * 0.75), Vector3(0.11, 0.22, 0.11), l_ang, 0.0, 0.0],
			[Vector3(0.11, 0.50, rz * 0.75), Vector3(0.11, 0.22, 0.11), r_ang, 0.0, 0.0],
		], m_skin],
		[[
			[Vector3(-0.11, 0.24, lz), Vector3(0.12, 0.30, 0.12), l_ang, 0.0, 0.0],
			[Vector3(0.11, 0.24, rz), Vector3(0.12, 0.30, 0.12), r_ang, 0.0, 0.0],
		], m_socks],
		[[
			[Vector3(-0.11, 0.06, lz - 0.04), Vector3(0.13, 0.10, 0.22)],
			[Vector3(0.11, 0.06, rz - 0.04), Vector3(0.13, 0.10, 0.22)],
		], m_shoe],
	])


static func build_player_kit_meshes(kit: Dictionary) -> Dictionary:
	var sh_pair: Array = SHIRT_COLORS.get(str(kit.get("shirt", "shblue")), SHIRT_COLORS["shblue"])
	var shirt_col: Color = sh_pair[0]
	var acc_col: Color = sh_pair[1]
	var shorts_col: Color = SHORTS_COLORS.get(str(kit.get("shorts", "trblue")), Color(0.14, 0.30, 0.76))
	var socks_col: Color = SOCKS_COLORS.get(str(kit.get("socks", "soblue")), Color(0.14, 0.34, 0.80))

	var out: Dictionary = {}
	out["still_upper"] = _build_player_upper(shirt_col, acc_col, 0.0, false, 0.0)
	out["still_lower"] = _build_player_lower(shorts_col, socks_col, 0.0)
	out["happy_upper"] = _build_player_upper(shirt_col, acc_col, 0.0, true, 0.0)

	for i in range(1, 9):
		var ph: float = (float(i - 1) / 8.0) * TAU
		var stride: float = sin(ph) * 0.55
		out["upperbody_%d" % i] = _build_player_upper(shirt_col, acc_col, 0.04 * cos(ph), false, stride * 0.45)
		out["lowerbody_%d" % i] = _build_player_lower(shorts_col, socks_col, stride)

	out["shotlow_upper"] = _build_player_upper(shirt_col, acc_col, 0.32, false, -0.25)
	out["shotlow_lower"] = _build_player_lower(shorts_col, socks_col, 0.22)
	out["shotmed_upper"] = _build_player_upper(shirt_col, acc_col, -0.35, false, 0.28)
	out["shotmed_lower"] = _build_player_lower(shorts_col, socks_col, 0.28)
	out["shothigh_upper"] = _build_player_upper(shirt_col, acc_col, -0.68, false, 0.35)
	out["shothigh_lower"] = _build_player_lower(shorts_col, socks_col, 0.32)
	return out


static func build_keeper_kit_meshes(kit: Dictionary) -> Dictionary:
	# Keeper faces +Z in local model space
	var sh_pair: Array = SHIRT_COLORS.get(str(kit.get("shirt", "shblue")), SHIRT_COLORS["shblue"])
	var shirt_col: Color = sh_pair[0]
	var acc_col: Color = sh_pair[1]
	var shorts_col: Color = SHORTS_COLORS.get(str(kit.get("shorts", "trblack")), Color(0.14, 0.15, 0.18))

	var m_shirt := _make_mat(shirt_col)
	var m_acc := _make_mat(acc_col)
	var m_pad := _make_mat(shorts_col)
	var m_helmet := _make_mat(Color(0.96, 0.97, 0.99))
	var m_cage := _make_mat(Color(0.18, 0.20, 0.24))
	var m_glove := _make_mat(Color(0.16, 0.18, 0.22))

	# Ready crouch pose (gk1)
	var gk1_upper := _commit_colored_parts([
		[[[Vector3(0.0, 0.94, 0.0), Vector3(0.50, 0.52, 0.28), 0.18, 0.0, 0.0]], m_shirt],
		[[[Vector3(0.0, 0.96, 0.145), Vector3(0.51, 0.12, 0.02), 0.18, 0.0, 0.0]], m_acc],
		[[
			[Vector3(-0.34, 0.90, 0.12), Vector3(0.15, 0.44, 0.15), -0.45, 0.0, -0.25],
			[Vector3(0.34, 0.90, 0.12), Vector3(0.15, 0.44, 0.15), -0.45, 0.0, 0.25],
		], m_shirt],
		[[
			[Vector3(-0.40, 0.72, 0.26), Vector3(0.14, 0.14, 0.14)],
			[Vector3(0.40, 0.72, 0.26), Vector3(0.14, 0.14, 0.14)],
		], m_glove],
		[[[Vector3(0.0, 1.32, 0.08), Vector3(0.27, 0.28, 0.27)]], m_helmet],
		[[[Vector3(0.0, 1.30, 0.22), Vector3(0.19, 0.16, 0.04)]], m_cage],
	])
	var gk1_lower := _commit_colored_parts([
		[[
			[Vector3(0.0, 0.62, 0.0), Vector3(0.46, 0.24, 0.26)],
			[Vector3(-0.18, 0.30, 0.04), Vector3(0.18, 0.56, 0.20), 0.0, 0.0, -0.08],
			[Vector3(0.18, 0.30, 0.04), Vector3(0.18, 0.56, 0.20), 0.0, 0.0, 0.08],
		], m_pad],
	])

	# Save/butterfly pose (gk2)
	var gk2_upper := _commit_colored_parts([
		[[[Vector3(0.0, 0.74, 0.0), Vector3(0.52, 0.50, 0.28), 0.12, 0.0, 0.0]], m_shirt],
		[[[Vector3(0.0, 0.76, 0.145), Vector3(0.53, 0.12, 0.02), 0.12, 0.0, 0.0]], m_acc],
		[[
			[Vector3(-0.44, 0.80, 0.10), Vector3(0.15, 0.48, 0.15), 0.0, 0.0, 1.15],
			[Vector3(0.44, 0.80, 0.10), Vector3(0.15, 0.48, 0.15), 0.0, 0.0, -1.15],
		], m_shirt],
		[[
			[Vector3(-0.68, 0.84, 0.12), Vector3(0.15, 0.15, 0.15)],
			[Vector3(0.68, 0.84, 0.12), Vector3(0.15, 0.15, 0.15)],
		], m_glove],
		[[[Vector3(0.0, 1.12, 0.06), Vector3(0.27, 0.28, 0.27)]], m_helmet],
		[[[Vector3(0.0, 1.10, 0.20), Vector3(0.19, 0.16, 0.04)]], m_cage],
	])
	var gk2_lower := _commit_colored_parts([
		[[
			[Vector3(0.0, 0.42, 0.0), Vector3(0.48, 0.22, 0.26)],
			[Vector3(-0.34, 0.14, 0.06), Vector3(0.48, 0.22, 0.22), 0.0, 0.12, 0.0],
			[Vector3(0.34, 0.14, 0.06), Vector3(0.48, 0.22, 0.22), 0.0, -0.12, 0.0],
		], m_pad],
	])

	return {
		"gk1_upper": gk1_upper,
		"gk1_lower": gk1_lower,
		"gk2_upper": gk2_upper,
		"gk2_lower": gk2_lower,
	}


static func make_ui_texture(rel_path: String) -> Texture2D:
	if rel_path == "ui/menuback.png" or rel_path == "ui/playoff.png":
		var bg_tex: Texture2D = _load_bundled_bg_texture()
		if bg_tex != null:
			return bg_tex
		return _make_bg_texture(rel_path == "ui/playoff.png")
	if rel_path == "ui/bollani2_alpha.png":
		return _make_ball_anim_texture()
	if rel_path == "ui/domare_alpha.png":
		return _make_ref_badge_texture()
	if rel_path.begins_with("logos/"):
		var tid: String = rel_path.get_file().get_basename()
		return _make_team_logo_texture(tid)
	return _make_bg_texture(false)


static func _load_bundled_bg_texture() -> Texture2D:
	const BG_RES_PATH := "res://resources/ui/mest_menuback.png"
	if ResourceLoader.exists(BG_RES_PATH):
		var res_tex: Texture2D = load(BG_RES_PATH)
		if res_tex != null:
			return res_tex
	var abs_path: String = ProjectSettings.globalize_path(BG_RES_PATH)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null


static func _make_bg_texture(is_playoff: bool) -> ImageTexture:
	var w: int = 640
	var h: int = 400
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var top_c: Color = Color(0.04, 0.09, 0.22) if not is_playoff else Color(0.07, 0.08, 0.20)
	var bot_c: Color = Color(0.09, 0.25, 0.54) if not is_playoff else Color(0.16, 0.22, 0.44)
	var glow_c: Color = Color(0.22, 0.52, 0.92) if not is_playoff else Color(0.88, 0.68, 0.16)
	for y in range(h):
		var ty: float = float(y) / float(h - 1)
		var base: Color = top_c.lerp(bot_c, ty)
		for x in range(w):
			var dx: float = (float(x) / float(w - 1) - 0.5) * 2.0
			var dy: float = (ty - 0.38) * 1.6
			var g: float = maxf(0.0, 1.0 - sqrt(dx * dx + dy * dy))
			var col: Color = base.lerp(glow_c, g * g * 0.28)
			if y > int(h * 0.62) and ((absf(float(y - int(h * 0.78))) < 2.0) or absf(dx) < 0.008):
				col = col.lightened(0.14)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _make_ball_anim_texture() -> ImageTexture:
	var img := Image.create(128, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for f in range(4):
		var cx: float = float(f * 32 + 16)
		var cy: float = 16.0
		var phase: float = float(f) * 0.78
		for y in range(32):
			for x in range(f * 32, (f + 1) * 32):
				var dx: float = (float(x) + 0.5 - cx) / 13.0
				var dy: float = (float(y) + 0.5 - cy) / 13.0
				var r: float = sqrt(dx * dx + dy * dy)
				if r <= 1.0:
					var shade: float = clampf(1.0 - (dx * 0.22 + dy * 0.28 + r * r * 0.18), 0.62, 1.0)
					var col := Color(0.98 * shade, 0.98 * shade, 1.0 * shade, 1.0)
					# Dimples rotating across frames
					for d_i in range(4):
						var ang: float = phase + float(d_i) * (PI * 0.5)
						var hx: float = cos(ang) * 0.48
						var hy: float = sin(ang) * 0.42
						if Vector2(dx - hx, dy - hy).length() < 0.16:
							col = Color(0.28, 0.36, 0.52, 1.0)
					img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _make_ref_badge_texture() -> ImageTexture:
	var s: int = 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var half: float = 31.5
	for y in range(s):
		for x in range(s):
			var dx: float = (float(x) - half) / 28.0
			var dy: float = (float(y) - half) / 28.0
			var r: float = sqrt(dx * dx + dy * dy)
			if r <= 1.0:
				var col: Color
				if r > 0.86:
					col = Color(0.98, 0.82, 0.16, 1.0)
				else:
					col = Color(0.96, 0.97, 0.99, 1.0) if ((x / 6) % 2 == 0) else Color(0.10, 0.12, 0.18, 1.0)
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _make_team_logo_texture(team_id: String) -> ImageTexture:
	var pri := Color(0.16, 0.38, 0.84)
	var sec := Color(0.96, 0.82, 0.16)
	var ml: MainLoop = Engine.get_main_loop()
	var gs: Node = ml.root.get_node_or_null("GameState") if ml is SceneTree else null
	if gs != null:
		for t in gs.teams:
			if str(t.get("id", "")) == team_id:
				pri = Color.from_string(str(t.get("primary", "#2563EB")), pri)
				sec = Color.from_string(str(t.get("secondary", "#FACC15")), sec)
				break

	var w: int = 96
	var h: int = 114
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var gold := Color(0.98, 0.84, 0.20, 1.0)

	for y in range(h):
		var ty: float = float(y) / float(h - 1)
		var max_dx: float = 0.88 if ty < 0.56 else lerpf(0.88, 0.0, (ty - 0.56) / 0.44)
		for x in range(w):
			var nx: float = (float(x) / float(w - 1) - 0.5) * 2.0
			if ty < 0.06 or ty > 0.95 or absf(nx) > max_dx:
				continue
			var border: bool = ty < 0.11 or ty > 0.90 or absf(nx) > max_dx - 0.09
			if border:
				img.set_pixel(x, y, gold)
			else:
				var stripe: bool = absf((nx * 0.85) + (ty - 0.48) * 1.1) < 0.18 or absf(nx) < 0.11
				img.set_pixel(x, y, sec if stripe else pri)
	return ImageTexture.create_from_image(img)
