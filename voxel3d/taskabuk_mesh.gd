extends RefCounted
## Offline mesh: no voxel generation and no per-instance geometry.
const PATH := "res://voxel3d/data/taskabuk_mesh.zip"
const COUNT := 16860
const TRIANGLES := 8430
static var shared_mesh: ArrayMesh
static var part_indices := PackedByteArray()
static var manifest: Dictionary = {}

static func load_source() -> bool:
	if shared_mesh != null:
		return true
	var z := ZIPReader.new()
	if z.open(PATH) != OK:
		push_error("C03: run python tools/assemble_taskabuk_mesh.py before import")
		return false
	var meta: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var p := z.read_file("positions.f32").to_float32_array()
	var n := z.read_file("normals.f32").to_float32_array()
	var uv := z.read_file("uv.f32").to_float32_array()
	var raw_idx := z.read_file("indices.u16")
	var owner := z.read_file("owners.u8")
	var image := Image.new()
	var err := image.load_webp_from_buffer(z.read_file("skin.webp"))
	z.close()
	if not meta is Dictionary or err != OK or image.get_size() != Vector2i(2048, 2048):
		return false
	if int(meta.get("vertices", 0)) != COUNT or int(meta.get("triangles", 0)) != TRIANGLES or int(meta.get("cells", 0)) != 4048 or bool(meta.get("normal_map", true)):
		return false
	if p.size() != COUNT * 3 or n.size() != COUNT * 3 or uv.size() != COUNT * 2 or raw_idx.size() != TRIANGLES * 6 or owner.size() != COUNT:
		return false
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var texcoords := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(COUNT)
	normals.resize(COUNT)
	texcoords.resize(COUNT)
	indices.resize(TRIANGLES * 3)
	for i: int in range(COUNT):
		vertices[i] = Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2])
		normals[i] = Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2])
		texcoords[i] = Vector2(uv[i * 2], uv[i * 2 + 1])
		if not vertices[i].is_finite() or not normals[i].is_finite() or not texcoords[i].is_finite() or owner[i] >= 121:
			return false
		if absf(normals[i].length_squared() - 1.0) > 0.001 or texcoords[i].x < 0.0 or texcoords[i].x > 1.0 or texcoords[i].y < 0.0 or texcoords[i].y > 1.0:
			return false
	for i: int in range(indices.size()):
		var idx := raw_idx.decode_u16(i * 2)
		if idx >= COUNT:
			return false
		indices[i] = idx
	for j: int in range(0, indices.size(), 3):
		var a := indices[j]
		var b := indices[j + 1]
		var c := indices[j + 2]
		if owner[a] != owner[b] or owner[a] != owner[c]:
			return false
		if (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a]).dot(normals[a]) >= 0.0:
			return false
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = texcoords
	arrays[Mesh.ARRAY_INDEX] = indices
	var material := StandardMaterial3D.new()
	image.resize(128,128,Image.INTERPOLATE_LANCZOS)
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness = 1.0
	material.normal_enabled = false
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.texture_repeat = false
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	manifest = meta
	part_indices = owner
	shared_mesh = mesh
	return true

static func instantiate_model() -> MeshInstance3D:
	if not load_source():
		return null
	var node := MeshInstance3D.new()
	node.mesh = shared_mesh
	return node
