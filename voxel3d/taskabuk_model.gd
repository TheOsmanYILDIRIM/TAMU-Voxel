extends RefCounted
## C03 V6 user-approved repaired organic mesh; native one-surface rest model.
const Mobile = preload("res://voxel3d/mob_mobile_assets.gd")
const PATH := "res://voxel3d/data/taskabuk_v6.zip"
static var shared_mesh: ArrayMesh
static var shared_material: StandardMaterial3D
static var part_indices := PackedInt32Array()
static var manifest: Dictionary = {}

static func load_source() -> bool:
	if shared_mesh != null:
		return true
	if FileAccess.get_sha256(PATH) != "bc8784a6729e99e9c7275559e72da32b48015e233ab2e280666a5311c465c3c5":
		push_error("C03 V6 rest archive hash mismatch")
		return false
	var z := ZIPReader.new()
	if z.open(PATH) != OK:
		push_error("C03 V6 archive missing")
		return false
	var value: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var raw_p := z.read_file("positions.f32")
	var raw_n := z.read_file("normals.f32")
	var raw_uv := z.read_file("uv.f32")
	var raw_idx := z.read_file("indices.i32")
	var raw_owner := z.read_file("part_indices.i32")
	var image := Image.new()
	var err := image.load_webp_from_buffer(z.read_file("skin.webp"))
	z.close()
	if not value is Dictionary or err != OK or image.get_size() != Vector2i(512, 512):
		push_error("C03 invalid manifest or albedo")
		return false
	var meta: Dictionary = value
	var count := int(meta.get("vertex_count", 0))
	var faces := int(meta.get("triangles", 0))
	if int(meta.get("version", 0)) != 6 or str(meta.get("revision", "")) != "hy3d_910_512_user_approved" or count != 2730 or faces != 910 or int(meta.get("texture_size", 0)) != 512 or bool(meta.get("normal_map", true)):
		return false
	if not meta.has("part_keys") or meta["part_keys"].size() != 18:
		return false
	if raw_p.size() != count * 12 or raw_n.size() != count * 12 or raw_uv.size() != count * 8 or raw_idx.size() != faces * 12 or raw_owner.size() != count * 4:
		return false
	var p := raw_p.to_float32_array()
	var n := raw_n.to_float32_array()
	var uv := raw_uv.to_float32_array()
	var idx := raw_idx.to_int32_array()
	var owners := raw_owner.to_int32_array()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var texcoords := PackedVector2Array()
	vertices.resize(count)
	normals.resize(count)
	texcoords.resize(count)
	for i: int in range(count):
		var a := Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2])
		var b := Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2])
		var t := Vector2(uv[i * 2], uv[i * 2 + 1])
		if not a.is_finite() or not b.is_finite() or not t.is_finite():
			return false
		if absf(b.length_squared() - 1.0) > 0.001 or t.x < 0.0 or t.x > 1.0 or t.y < 0.0 or t.y > 1.0 or owners[i] < 0 or owners[i] >= 18:
			return false
		vertices[i] = a
		normals[i] = b
		texcoords[i] = t
	for index: int in idx:
		if index < 0 or index >= count:
			return false
	for j: int in range(0, idx.size(), 3):
		var a := idx[j]
		var b := idx[j + 1]
		var c := idx[j + 2]
		# Welded organic surface can cross skin ownership boundaries.
		if a == b or b == c or c == a:
			return false
		if (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a]).dot(normals[a]) >= 0.0:
			return false
	var variant := Mobile.read_variant(PATH, "res://voxel3d/data/taskabuk_mobile.zip", idx, 512)
	if not variant.is_empty(): idx = variant["indices"]
	var mobile_albedo := OS.has_feature("android") and not variant.is_empty()
	var active_image: Image = variant["image"] if mobile_albedo else image
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = texcoords
	arrays[Mesh.ARRAY_INDEX] = idx
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(active_image)
	material.roughness = 1.0
	material.metallic = 0.0
	material.metallic_specular = 0.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.normal_enabled = false
	# Preserve the approved albedo and UV sampling; no unvalidated lower mips.
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if mobile_albedo else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.texture_repeat = false
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if result.get_surface_count() != 1:
		return false
	result.surface_set_material(0, material)
	manifest = meta
	part_indices = owners
	shared_material = material
	shared_mesh = result
	return true

static func instantiate_model() -> MeshInstance3D:
	if not load_source():
		return null
	var node := MeshInstance3D.new()
	node.mesh = shared_mesh
	return node
