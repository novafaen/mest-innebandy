extends Node

const ProceduralGraphics := preload("res://scripts/core/procedural_graphics.gd")

var _field_data: Dictionary = {}
var _keeper_data: Dictionary = {}
var _pl_anim_data: Dictionary = {}

var _textures: Dictionary = {}
var _field_meshes: Dictionary = {}
var _keeper_meshes: Dictionary = {}
var _player_meshes: Dictionary = {}

const TRANSPARENT_TEX_KEYS := {
	"goalba": true,
	"goalfr": true,
	"goalle": true,
	"goalri": true,
	"goalto": true,
}

const SHADOW_TEX_KEYS := {
	"svart": true,
}

const ARENA_MESH_ORDER: Array[String] = [
	"golv",
	"golvreklam",
	"stripes",
	"sarggolv",
	"inre_band",
	"yttre_band",
	"goal_redblue",
	"goal_white",
	"publik",
	"pelare1",
	"pelare2",
	"pelare3",
	"pelare4",
	"lights",
	"jumbo",
	"jumboram",
	"jumbostag",
]


func _is_mest_graphics() -> bool:
	var gs: Node = get_node_or_null("/root/GameState")
	return gs != null and gs.is_mest_graphics()


func _ready() -> void:
	reload_models()


func reload_models() -> void:
	_textures.clear()
	_field_meshes.clear()
	_keeper_meshes.clear()
	_player_meshes.clear()
	if _is_mest_graphics():
		_field_meshes = ProceduralGraphics.build_arena_meshes()
		return
	if not AssetLoader.is_ready():
		return
	_field_data = AssetLoader.load_json("models/field.json")
	_keeper_data = AssetLoader.load_json("models/keeper.json")
	_pl_anim_data = AssetLoader.load_json("models/pl_anim.json")
	_build_all_meshes()


func _get_texture(tex_key: String) -> Texture2D:
	if tex_key.is_empty():
		return null
	if _textures.has(tex_key):
		return _textures[tex_key]
	var tex: Texture2D = AssetLoader.load_texture("textures/%s.png" % tex_key)
	if tex != null:
		_textures[tex_key] = tex
		return tex
	push_warning("Missing texture: " + tex_key)
	return null


func _make_material(mat_dict: Dictionary, kit_override: Dictionary = {}) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.88
	mat.metallic = 0.0

	var tex_key: String = str(mat_dict.get("tex", ""))
	var kit_slot: String = str(mat_dict.get("kit_slot", ""))
	if not kit_slot.is_empty() and not kit_override.is_empty():
		if kit_slot in ["armu", "tback202", "tside", "ttop"]:
			tex_key = "tarkett/%s/%s" % [str(kit_override["shirt"]), kit_slot]
		elif kit_slot in ["short2", "short3", "shorts"]:
			tex_key = "tarkett/%s/%s" % [str(kit_override["shorts"]), kit_slot]
		elif kit_slot == "ben":
			tex_key = "tarkett/%s/ben" % str(kit_override["socks"])

	if SHADOW_TEX_KEYS.has(tex_key):
		mat.albedo_color = Color(0.04, 0.05, 0.06, 0.42)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return mat

	if not tex_key.is_empty():
		var tex: Texture2D = _get_texture(tex_key)
		if tex != null:
			mat.albedo_texture = tex
			if TRANSPARENT_TEX_KEYS.has(tex_key):
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				mat.alpha_scissor_threshold = 0.5
		if tex_key == "light":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.98, 0.9)
			mat.emission_energy_multiplier = 0.7
	else:
		var diff: Array = mat_dict.get("diffuse", [1.0, 1.0, 1.0])
		mat.albedo_color = Color(float(diff[0]), float(diff[1]), float(diff[2]), 1.0)
	return mat


func _build_mesh_from_dict(model_data: Dictionary, mesh_name: String, kit_override: Dictionary = {}) -> ArrayMesh:
	var meshes_dict: Dictionary = model_data.get("meshes", {})
	var mats_dict: Dictionary = model_data.get("materials", {})
	if not meshes_dict.has(mesh_name):
		return ArrayMesh.new()
	var mdata: Dictionary = meshes_dict[mesh_name]
	var raw_verts: Array = mdata.get("verts", [])
	var verts: Array[Vector3] = []
	for rv in raw_verts:
		verts.append(Vector3(float(rv[0]), float(rv[1]), float(rv[2])))

	var surfaces: Dictionary = mdata.get("surfaces", {})
	var array_mesh := ArrayMesh.new()
	for mat_id_str in surfaces.keys():
		var tris: Array = surfaces[mat_id_str]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for tri in tris:
			var i0: int = int(tri[0])
			var i1: int = int(tri[1])
			var i2: int = int(tri[2])
			var p0: Vector3 = verts[i0]
			var p1: Vector3 = verts[i1]
			var p2: Vector3 = verts[i2]
			var face_n: Vector3 = (p2 - p0).cross(p1 - p0).normalized()
			if face_n.length_squared() < 0.0001:
				face_n = Vector3.UP

			st.set_normal(face_n)
			st.set_uv(Vector2(float(tri[3]), float(tri[4])))
			st.add_vertex(p0)

			st.set_normal(face_n)
			st.set_uv(Vector2(float(tri[5]), float(tri[6])))
			st.add_vertex(p1)

			st.set_normal(face_n)
			st.set_uv(Vector2(float(tri[7]), float(tri[8])))
			st.add_vertex(p2)

		var mat_info: Dictionary = mats_dict.get(str(mat_id_str), {})
		var mat: StandardMaterial3D = _make_material(mat_info, kit_override)
		st.set_material(mat)
		st.commit(array_mesh)
	return array_mesh


func _build_all_meshes() -> void:
	for nm in (_field_data.get("meshes", {}) as Dictionary).keys():
		_field_meshes[str(nm)] = _build_mesh_from_dict(_field_data, str(nm))

	# Prebuild default white-kit keeper & player poses; team-specific kits are cached on demand
	_keeper_meshes["default"] = {}
	for nm in (_keeper_data.get("meshes", {}) as Dictionary).keys():
		_keeper_meshes["default"][str(nm)] = _build_mesh_from_dict(_keeper_data, str(nm))

	_player_meshes["default"] = {}
	for nm in (_pl_anim_data.get("meshes", {}) as Dictionary).keys():
		_player_meshes["default"][str(nm)] = _build_mesh_from_dict(_pl_anim_data, str(nm))


func get_kit_meshes_player(kit: Dictionary) -> Dictionary:
	var key: String = "%s_%s_%s" % [str(kit["shirt"]), str(kit["shorts"]), str(kit["socks"])]
	if _player_meshes.has(key):
		return _player_meshes[key]
	if _is_mest_graphics():
		var proc: Dictionary = ProceduralGraphics.build_player_kit_meshes(kit)
		_player_meshes[key] = proc
		return proc
	var built: Dictionary = {}
	for nm in (_pl_anim_data.get("meshes", {}) as Dictionary).keys():
		built[str(nm)] = _build_mesh_from_dict(_pl_anim_data, str(nm), kit)
	_player_meshes[key] = built
	return built


func get_kit_meshes_keeper(kit: Dictionary) -> Dictionary:
	var key: String = "%s_%s_%s" % [str(kit["shirt"]), str(kit["shorts"]), str(kit["socks"])]
	if _keeper_meshes.has(key):
		return _keeper_meshes[key]
	if _is_mest_graphics():
		var proc: Dictionary = ProceduralGraphics.build_keeper_kit_meshes(kit)
		_keeper_meshes[key] = proc
		return proc
	var built: Dictionary = {}
	for nm in (_keeper_data.get("meshes", {}) as Dictionary).keys():
		built[str(nm)] = _build_mesh_from_dict(_keeper_data, str(nm), kit)
	_keeper_meshes[key] = built
	return built


func build_arena_node() -> Node3D:
	var root := Node3D.new()
	root.name = "Arena"
	for nm in ARENA_MESH_ORDER:
		if not _field_meshes.has(nm):
			continue
		var mi := MeshInstance3D.new()
		mi.name = nm
		mi.mesh = _field_meshes[nm]
		root.add_child(mi)
	return root


func get_field_prop_mesh(mesh_name: String) -> ArrayMesh:
	return _field_meshes.get(mesh_name, ArrayMesh.new())
