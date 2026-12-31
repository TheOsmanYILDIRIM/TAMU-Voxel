extends Node3D
## C04 approved HY3D V3 mesh and adapted eight clips; weighted native skin.
const Mobile = preload("res://voxel3d/mob_mobile_assets.gd")
const REST_PATH := "res://voxel3d/data/yosun_gezgincigi_v3.zip"
const PATH := "res://voxel3d/data/yosun_gezgincigi_v3_animation.zip"
const REST_SHA := "ead5020b998cafe14802784a5e0496bdca4a5520f2feb396d11f293afb736e27"
const ANIM_SHA := "f951ac65ffdc41ec2d4614fee5a7a4aee579dd76f1f95c2090c1a4427637dad2"
const BONES := 24
const VERTICES := 1668
const TRIANGLES := 556
const FRAMES := 568
const CLIPS := ["idle", "walk", "run", "feed", "drink", "defend", "hurt", "death"]
static var shared_mesh: ArrayMesh
static var shared_material: StandardMaterial3D
static var shared_skin: Skin
static var data: Dictionary = {}
const PoseCache=preload("res://voxel3d/mob_pose_cache.gd")
static var decoded_frames:=PoseCache.new()
static var samples := PackedFloat32Array()
var published_positions:=PackedVector3Array()
var published_rotations: Array[Quaternion]=[]
static var rest_local: Array[Transform3D] = []
static var owners := PackedInt32Array()
var skeleton: Skeleton3D
var model: MeshInstance3D
var clip := "idle"
var elapsed := 0.0

static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func quat(a: Array) -> Quaternion:
	return Quaternion(float(a[3]), float(a[4]), float(a[5]), float(a[6]))

static func load_source() -> bool:
	if shared_mesh != null:
		return true
	if FileAccess.get_sha256(REST_PATH) != REST_SHA or FileAccess.get_sha256(PATH) != ANIM_SHA:
		push_error("C04 archive hash mismatch")
		return false
	var z := ZIPReader.new()
	if z.open(REST_PATH) != OK:
		return false
	var rest_value: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var p := z.read_file("positions.f32").to_float32_array()
	var n := z.read_file("normals.f32").to_float32_array()
	var uv := z.read_file("uv.f32").to_float32_array()
	var idx := z.read_file("indices.i32").to_int32_array()
	var part := z.read_file("part_indices.i32").to_int32_array()
	var image := Image.new()
	var err := image.load_webp_from_buffer(z.read_file("skin.webp"))
	z.close()
	if not rest_value is Dictionary or err != OK or image.get_size() != Vector2i(512, 512):
		return false
	var rm: Dictionary = rest_value
	if int(rm.get("vertex_count",0)) != VERTICES or int(rm.get("triangles",0)) != TRIANGLES or rm["part_keys"].size() != BONES:
		return false
	if p.size() != VERTICES*3 or n.size() != p.size() or uv.size() != VERTICES*2 or idx.size() != TRIANGLES*3 or part.size() != VERTICES:
		return false
	if z.open(PATH) != OK:
		return false
	var value: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var bank := z.read_file("poses.f32").to_float32_array()
	var joints := z.read_file("joints.i32").to_int32_array()
	var weights := z.read_file("weights.f32").to_float32_array()
	z.close()
	if not value is Dictionary:
		return false
	var m: Dictionary = value
	if int(m.get("version",0)) != 2 or str(m.get("rest_sha256","")) != REST_SHA or int(m.get("vertex_count",0)) != VERTICES or int(m.get("triangles",0)) != TRIANGLES:
		return false
	if int(m.get("bone_count",0)) != BONES or int(m.get("frame_count",0)) != FRAMES or bank.size() != FRAMES*BONES*7 or int(m.get("fps",0)) != 30:
		return false
	if m["names"].size() != BONES or m["parents"].size() != BONES or m["part_to_bone"].size() != BONES or m["rest_local"].size() != BONES or m["clips"].size() != CLIPS.size():
		return false
	var local_rest: Array[Transform3D] = []
	var global_rest: Array[Transform3D] = []
	var skin := Skin.new()
	var seen := {}
	for i: int in range(BONES):
		var bone := int(m["part_to_bone"][i])
		if bone < 0 or bone >= BONES or seen.has(bone) or m["names"][bone] != rm["part_keys"][i]:
			return false
		seen[bone] = true
		var parent := int(m["parents"][i])
		if (i == 0 and parent != -1) or (i > 0 and (parent < 0 or parent >= i)):
			return false
		var a: Array = m["rest_local"][i]
		var v := vec(a)
		var q := quat(a)
		if not v.is_finite() or not q.is_finite() or absf(q.length_squared()-1.0) > 0.0001:
			return false
		var tr := Transform3D(Basis(q.normalized()), v)
		local_rest.append(tr)
		var g := tr if parent < 0 else global_rest[parent]*tr
		global_rest.append(g)
		skin.add_bind(i, g.affine_inverse())
	var next := 0
	for name: String in CLIPS:
		if not m["clips"].has(name):
			return false
		var c: Dictionary = m["clips"][name]
		var count := int(c["count"])
		if int(c["start"]) != next or count < 2 or absf(float(c["duration"])-float(count-1)/30.0) > 0.00001:
			return false
		next += count
	if next != FRAMES:
		return false
	for i: int in range(0, bank.size(), 7):
		var v := Vector3(bank[i],bank[i+1],bank[i+2])
		var q := Quaternion(bank[i+3],bank[i+4],bank[i+5],bank[i+6])
		if not v.is_finite() or not q.is_finite() or absf(q.length_squared()-1.0) > 0.0001:
			return false
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var texcoords := PackedVector2Array()
	if joints.size() != VERTICES*4 or weights.size() != joints.size(): return false
	var bone_owners := PackedInt32Array()
	for i: int in range(VERTICES):
		var v := Vector3(p[i*3], p[i*3+1], p[i*3+2])
		var normal := Vector3(n[i*3], n[i*3+1], n[i*3+2])
		var t := Vector2(uv[i*2], uv[i*2+1])
		if not v.is_finite() or not normal.is_finite() or not t.is_finite() or part[i] < 0 or part[i] >= BONES:
			return false
		if absf(normal.length_squared()-1.0) > 0.001 or t.x < 0.0 or t.x > 1.0 or t.y < 0.0 or t.y > 1.0:
			return false
		var bone := int(m["part_to_bone"][part[i]])
		vertices.append(v); normals.append(normal); texcoords.append(t); bone_owners.append(bone)
		var total := 0.0
		var dominant := 0
		for j: int in range(4):
			var q := i*4+j
			if joints[q]<0 or joints[q]>=BONES or not is_finite(weights[q]) or weights[q]<0.0: return false
			total+=weights[q]
			if weights[q]>weights[i*4+dominant]: dominant=j
		if absf(total-1.0)>0.0001 or joints[i*4+dominant]!=bone: return false
	for index: int in idx:
		if index < 0 or index >= VERTICES:
			return false
	for i: int in range(0, idx.size(), 3):
		var a := idx[i]; var b := idx[i+1]; var c := idx[i+2]
		if a == b or b == c or a == c or (vertices[b]-vertices[a]).cross(vertices[c]-vertices[a]).dot(normals[a]) >= 0.0:
			return false
	var variant := Mobile.read_variant(REST_PATH, "res://voxel3d/data/yosun_mobile.zip", idx, 512)
	if not variant.is_empty(): idx = variant["indices"]
	var mobile_albedo := OS.has_feature("android") and not variant.is_empty()
	var active_image: Image = variant["image"] if mobile_albedo else image
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = texcoords
	arrays[Mesh.ARRAY_INDEX] = idx
	arrays[Mesh.ARRAY_BONES] = joints
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(active_image)
	material.roughness = 1.0
	# Moss and soil are matte; disable the default glossy highlight.
	material.metallic = 0.0
	material.metallic_specular = 0.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.normal_enabled = false
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if mobile_albedo else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material.texture_repeat = false
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var lo := vec(m["bounds_min"]); var hi := vec(m["bounds_max"])
	if not lo.is_finite() or not hi.is_finite() or (hi-lo).x <= 0 or (hi-lo).y <= 0 or (hi-lo).z <= 0:
		return false
	mesh.custom_aabb = AABB(lo, hi-lo)
	data=m; samples=bank; rest_local=local_rest; owners=bone_owners
	shared_skin=skin; shared_material=material; shared_mesh=mesh
	return true

func _ready() -> void:
	if not load_source():
		push_error("C04 native animation load failed")
		return
	# Scale the whole candidate visual and rig together, never individual bones or the actor root.
	# The approved source mesh/pose archive remains unmodified.
	scale=Vector3.ONE*C.C04_MODEL_SCALE
	skeleton=Skeleton3D.new(); skeleton.name="Rig"; add_child(skeleton)
	for i: int in range(BONES):
		skeleton.add_bone(str(data["names"][i]))
		var parent := int(data["parents"][i])
		if parent >= 0: skeleton.set_bone_parent(i,parent)
		skeleton.set_bone_rest(i,rest_local[i])
	model=MeshInstance3D.new(); model.mesh=shared_mesh; model.skin=shared_skin
	add_child(model); model.skeleton=model.get_path_to(skeleton)
	seek("idle",0.0)

static func frame_pair(name: String,t: float) -> Vector3:
	var c: Dictionary=data["clips"][name]
	var duration := float(c["duration"]); var count := int(c["count"]); var start := int(c["start"])
	var local := fposmod(t,duration) if bool(c["loop"]) else clampf(t,0.0,duration)
	var at := local/duration*float(count-1); var k := mini(floori(at),count-1)
	return Vector3(start+k,start+mini(k+1,count-1),at-float(k))

static func nlerp(a: Quaternion,b: Quaternion,t: float) -> Quaternion:
	# Blender's dense local quaternion channels use normalized linear interpolation.
	var sign_b := -1.0 if a.dot(b) < 0.0 else 1.0
	return Quaternion(lerpf(a.x,b.x*sign_b,t),lerpf(a.y,b.y*sign_b,t),lerpf(a.z,b.z*sign_b,t),lerpf(a.w,b.w*sign_b,t)).normalized()

func seek(name: String,t: float) -> void:
	if not is_instance_valid(skeleton) or name not in CLIPS:
		return
	clip=name; elapsed=t
	var pair := frame_pair(name,t)
	var left:=decoded_frames.read_components(samples,BONES,int(pair.x))
	var right:=left if pair.x==pair.y else decoded_frames.read_components(samples,BONES,int(pair.y))
	var lp: PackedVector3Array=left[0]; var rp: PackedVector3Array=right[0]
	var lq: Array[Quaternion]=left[1]; var rq: Array[Quaternion]=right[1]
	var first:=published_positions.size()!=BONES
	if first:
		published_positions.resize(BONES)
		published_rotations.resize(BONES)
	for b: int in range(BONES):
		var pos:=lp[b].lerp(rp[b],pair.z)
		var q:=nlerp(lq[b],rq[b],pair.z)
		if first or pos!=published_positions[b]:
			skeleton.set_bone_pose_position(b,pos)
			published_positions[b]=pos
		if first or q!=published_rotations[b]:
			skeleton.set_bone_pose_rotation(b,q)
			published_rotations[b]=q

func advance_preview(dt: float) -> void:
	if not is_instance_valid(skeleton) or dt <= 0.0:
		return
	var c: Dictionary=data["clips"][clip]
	var duration := float(c["duration"])
	seek(clip,fposmod(elapsed+dt,duration) if bool(c["loop"]) else minf(elapsed+dt,duration))

# Live provider adapter: +X source forward maps to the shared +Z heading.
# The approved pose bank and preview seek implementation above are unchanged.
const C = preload("res://voxel3d/mob_config.gd")
const DEATH_DURATION := 2.8
var heading := 0.0
var precise_ground := true
var death_time := -1.0
var action_clock := -1.0
var last_position := Vector3.ZERO
var initialized := false

func reset_motion(at: Vector3,_ground: Callable) -> void:
	last_position=at; initialized=true; rotation.y=heading-PI/2.0

func advance(at: Vector3,dt: float,requested: String,_ground: Callable,precise: bool=true) -> void:
	if not is_instance_valid(skeleton) or dt<=0.0: return
	if not initialized: reset_motion(at,_ground)
	precise_ground=precise
	var delta := at-last_position; delta.y=0.0; last_position=at
	if death_time>=0.0:
		death_time=minf(DEATH_DURATION,death_time+dt); seek("death",death_time); return
	var name := requested
	if delta.length()>0.00001:
		heading=rotate_toward(heading,atan2(delta.x,delta.z),C.C04_TURN*dt)
		name="run" if requested in ["run","flee"] else "walk"
	elif name in ["walk","run","trot","flee"]: name="idle"
	if name=="graze": name="feed"
	if name=="attack": name="defend"
	if name not in CLIPS: name="idle"
	rotation.y=heading-PI/2.0
	var t := elapsed if clip==name else 0.0
	if name in ["walk","run"]:
		t+=delta.length()/(C.C04_NATIVE_RUN if name=="run" else C.C04_NATIVE_WALK)
	elif name in ["feed","drink","defend","hurt"] and action_clock>=0.0: t=action_clock
	else: t+=dt
	var duration := float(data["clips"][name]["duration"])
	seek(name,fposmod(t,duration) if bool(data["clips"][name]["loop"]) else minf(t,duration))

func die() -> void:
	if death_time>=0.0: return
	death_time=0.0; seek("death",0.0)
