@tool
extends EditorScript
## Import settings for assets/textures/ and the materials that use them.
##
## In the editor: File > Run. From a shell, through the small runner, because --script only takes a
## SceneTree or MainLoop (run godot --import once before, on a fresh checkout):
##   godot --headless --editor --path godot --script res://tools/run_editor_script.gd -- res://tools/setup_imports_and_materials.gd
## Add --texture-profile=mobile or web for a smaller cap. An .import file holds one size limit for
## all platforms, so run this again with the right profile before each export.

const TEXTURES := "res://assets/textures"
const MATERIALS := "res://materials"
const SUIT := TEXTURES + "/driver_suit/suit_%s.png"
const SIZE_LIMITS := {"desktop": 4096, "mobile": 2048, "web": 1024}
const VRAM_COMPRESSED := 2

var failed := false


func _run() -> void:
	var profile := "desktop"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--texture-profile="):
			profile = arg.get_slice("=", 1)
	if not SIZE_LIMITS.has(profile):
		return _fail("unknown texture profile '%s', use one of %s" % [profile, SIZE_LIMITS.keys()])
	_setup_imports(SIZE_LIMITS[profile])
	print("size limit %d (%s)" % [SIZE_LIMITS[profile], profile])
	if not failed:
		_make_materials()


func _fail(message: String) -> void:
	failed = true
	push_error(message)


# --- import settings -----------------------------------------------------------------------------

func _setup_imports(size_limit: int) -> void:
	var changed := PackedStringArray()
	var folders := DirAccess.get_directories_at(TEXTURES)
	if folders.is_empty():
		return _fail("no textures in %s, run tools/pack_textures.py first" % TEXTURES)
	for folder in folders:
		var dir := TEXTURES.path_join(folder)
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() == "png" and _configure(dir.path_join(file), size_limit):
				changed.append(dir.path_join(file))
	print("%d textures with new import settings" % changed.size())
	if changed.size() and Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().reimport_files(changed)


func _configure(path: String, size_limit: int) -> bool:
	var is_normal := path.get_basename().ends_with("_normal")
	var import_path := path + ".import"
	var config := ConfigFile.new()
	if FileAccess.file_exists(import_path) and config.load(import_path) != OK:
		_fail("cannot read " + import_path)
		return false
	var before := config.encode_to_text()
	config.set_value("remap", "importer", "texture")
	config.set_value("remap", "type", "CompressedTexture2D")
	# There is no colour space setting: the engine keeps the file's values, and the reader decides.
	# _albedo is read as sRGB (source_color in the shaders, the albedo slot in the materials), and
	# _normal and _orm as linear.
	var params := {
		"compress/mode": VRAM_COMPRESSED,
		"compress/high_quality": false,
		"compress/normal_map": 1 if is_normal else 2,  # enabled, disabled
		"mipmaps/generate": true,
		"mipmaps/limit": -1,
		"roughness/mode": 1,                 # off: roughness has its own map
		"process/normal_map_invert_y": false,  # pack_textures.py has already turned it
		"process/size_limit": size_limit,
		"detect_3d/compress_to": 0,          # nothing left for the editor to change by itself
	}
	for key: String in params:
		config.set_value("params", key, params[key])
	if config.encode_to_text() == before:
		return false
	if config.save(import_path) != OK:
		_fail("cannot write " + import_path)
		return false
	return true


# --- materials -----------------------------------------------------------------------------------

func _make_materials() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MATERIALS))
	_save(_shader_material("track_concrete", "concrete", {"albedo_tex": load("res://assets/concrete.jpg"),
		"normal_tex": load("res://assets/concrete-n.jpg"), "detail_tex": load("res://assets/concrete-d.jpg")}), "mat_track_concrete")
	_save(_shader_material("hdpe_plastic", "hdpe_plastic", {"base_color": Color(0.78, 0.05, 0.04)}), "mat_barrier_red")
	_save(_shader_material("hdpe_plastic", "hdpe_plastic", {"base_color": Color(0.90, 0.90, 0.88)}), "mat_barrier_white")

	# Paint over concrete: the red and white come from the vertex colours, which are linear.
	var curb := _pbr_material("concrete", 1.0, 0.6)
	curb.albedo_texture = null
	curb.vertex_color_use_as_albedo = true
	curb.vertex_color_is_srgb = false
	_save(curb, "mat_curb_painted")

	_save(_pbr_material("kart_tire", 1.0, 1.0), "mat_kart_tire")
	_save(_pbr_material("galvanized_steel", 1.0, 1.0), "mat_galvanized_steel")
	_save(_suit_material(), "mat_driver_suit")


## The driver's suit, from tools/make_suit_textures.py. KartView gives each kart a copy in its colours.
func _suit_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/driver_suit.gdshader")
	for slot: Array in [["albedo_tex", "albedo"], ["normal_tex", "normal"], ["orm_tex", "orm"], ["mask_tex", "mask"], ["detail_normal_tex", "weave_normal"]]:
		var path: String = SUIT % slot[1]
		if not ResourceLoader.exists(path):
			_fail("%s is not imported, run tools/make_suit_textures.py and godot --import first" % path)
			return material
		material.set_shader_parameter(slot[0], load(path))
	material.set_shader_parameter("rim_strength", 0.15)
	material.set_shader_parameter("rim_roughness", 0.6)
	material.set_shader_parameter("detail_strength", 0.5)
	return material


func _texture(material: String, kind: String) -> Texture2D:
	var path := "%s/%s/%s_%s.png" % [TEXTURES, material, material, kind]
	var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
	if texture == null:
		_fail("%s is not imported, run godot --import first" % path)
	return texture


func _shader_material(shader: String, textures: String, values: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/%s.gdshader" % shader)
	for kind: String in ["albedo", "normal", "orm"]:
		material.set_shader_parameter(kind + "_tex", _texture(textures, kind))
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


func _pbr_material(textures: String, uv_scale: float, normal_scale: float) -> ORMMaterial3D:
	var material := ORMMaterial3D.new()
	material.albedo_texture = _texture(textures, "albedo")
	material.orm_texture = _texture(textures, "orm")
	material.normal_enabled = true
	material.normal_texture = _texture(textures, "normal")
	material.normal_scale = normal_scale
	material.uv1_scale = Vector3.ONE * uv_scale
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material


func _save(material: Material, name: String) -> void:
	if failed:
		return
	var path := "%s/%s.tres" % [MATERIALS, name]
	material.resource_name = name
	var error := ResourceSaver.save(material, path)
	if error != OK:
		return _fail("cannot save %s: %s" % [path, error_string(error)])
	print("  ", path)
