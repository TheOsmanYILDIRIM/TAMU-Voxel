extends Node3D
## Native Kırıkdiş V7 visual; original V6 60 Hz motion bank and gameplay retained.
const Mobile = preload("res://voxel3d/mob_mobile_assets.gd")
const PATH := "res://voxel3d/data/kirikdis_v7.zip"
const SOURCE_SHA := "e4ec07737b1bddfd2df0cc03b76d81ccf69065da04063fba75d841fb9755ee64"
const MOTION_SOURCE_SHA := "39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3"
const BONES := 38
const VERTICES := 1577
const TRIANGLES := 915
const FRAMES := 1195
const CLIPS := ["idle","walk","run","attack","feed","drink","alert","hit","death","step_up","step_down"]
static var shared_mesh: ArrayMesh
static var shared_skin: Skin
static var shared_material: StandardMaterial3D
static var data: Dictionary = {}
const PoseCache=preload("res://voxel3d/mob_pose_cache.gd")
static var decoded_frames:=PoseCache.new()
static var samples := PackedFloat32Array()
var published_positions:=PackedVector3Array()
var published_rotations: Array[Quaternion]=[]
static var rest_local: Array[Transform3D] = []
var skeleton: Skeleton3D
var model: MeshInstance3D
var clip := "idle"
var elapsed := 0.0

static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]),float(a[1]),float(a[2]))

static func load_source() -> bool:
	if shared_mesh!=null: return true
	var z := ZIPReader.new()
	if z.open(PATH)!=OK: return false
	var value: Variant=JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var p := z.read_file("positions.f32").to_float32_array()
	var n := z.read_file("normals.f32").to_float32_array()
	var uv := z.read_file("uv.f32").to_float32_array()
	var tangents := z.read_file("tangents.f32").to_float32_array()
	var idx := z.read_file("indices.i32").to_int32_array()
	var joints := z.read_file("joints.i32").to_int32_array()
	var weights := z.read_file("weights.f32").to_float32_array()
	var bank := z.read_file("poses.f32").to_float32_array()
	var image := Image.new()
	var err := image.load_png_from_buffer(z.read_file("skin.png"))
	var normal_image := Image.new()
	var normal_err := normal_image.load_png_from_buffer(z.read_file("normal.png"))
	z.close()
	if not value is Dictionary or err!=OK or normal_err!=OK or image.get_size()!=Vector2i(512,512) or normal_image.get_size()!=Vector2i(512,512): return false
	var m: Dictionary=value
	if int(m.get("version",0))!=2 or str(m.get("source_sha256",""))!=SOURCE_SHA or str(m.get("motion_source_sha256",""))!=MOTION_SOURCE_SHA or int(m.get("vertices",0))!=VERTICES or int(m.get("triangles",0))!=TRIANGLES or int(m.get("bones",0))!=BONES or int(m.get("frames",0))!=FRAMES: return false
	if p.size()!=VERTICES*3 or n.size()!=p.size() or uv.size()!=VERTICES*2 or tangents.size()!=VERTICES*4 or joints.size()!=VERTICES*4 or weights.size()!=joints.size() or idx.size()!=TRIANGLES*3 or bank.size()!=FRAMES*BONES*7: return false
	if m["names"].size()!=BONES or m["parents"].size()!=BONES or m["rest"].size()!=BONES or m["clips"].size()!=CLIPS.size(): return false
	var local: Array[Transform3D]=[]
	var global_rest: Array[Transform3D]=[]
	var skin := Skin.new()
	for i: int in range(BONES):
		var parent := int(m["parents"][i])
		if (i==0 and parent!=-1) or (i>0 and (parent<0 or parent>=i)): return false
		var tr := Transform3D(Basis.IDENTITY,vec(m["rest"][i]))
		if not tr.origin.is_finite(): return false
		local.append(tr)
		var g := tr if parent<0 else global_rest[parent]*tr
		global_rest.append(g)
		skin.add_bind(i,g.affine_inverse())
	var next := 0
	for name: String in CLIPS:
		if not m["clips"].has(name): return false
		var c: Dictionary=m["clips"][name]
		if int(c["start"])!=next or int(c["count"])<2 or float(c["duration"])<=0.0: return false
		next+=int(c["count"])
	if next!=FRAMES: return false
	for i: int in range(0,bank.size(),7):
		var v := Vector3(bank[i],bank[i+1],bank[i+2])
		var q := Quaternion(bank[i+3],bank[i+4],bank[i+5],bank[i+6])
		if not v.is_finite() or not q.is_finite() or absf(q.length_squared()-1.0)>0.0001: return false
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var texcoords := PackedVector2Array()
	for i: int in range(VERTICES):
		var v := Vector3(p[i*3],p[i*3+1],p[i*3+2])
		var normal := Vector3(n[i*3],n[i*3+1],n[i*3+2])
		var t := Vector2(uv[i*2],uv[i*2+1])
		if not v.is_finite() or not normal.is_finite() or not t.is_finite() or t.x<0.0 or t.x>1.0 or t.y<0.0 or t.y>1.0: return false
		var tangent := Vector3(tangents[i*4],tangents[i*4+1],tangents[i*4+2])
		if not tangent.is_finite() or absf(tangent.length_squared()-1.0)>0.0001 or absf(tangent.dot(normal))>0.03 or absf(tangents[i*4+3])!=1.0: return false
		var total := 0.0
		for j: int in range(4):
			var k := i*4+j
			if joints[k]<0 or joints[k]>=BONES or not is_finite(weights[k]) or weights[k]<0.0: return false
			total+=weights[k]
		if absf(total-1.0)>0.0001: return false
		positions.append(v); normals.append(normal); texcoords.append(t)
	for i: int in idx:
		if i<0 or i>=VERTICES: return false
	var variant := Mobile.read_variant(PATH, "res://voxel3d/data/kirikdis_mobile.zip", idx, 512)
	if not variant.is_empty(): idx = variant["indices"]
	var mobile_albedo := OS.has_feature("android") and not variant.is_empty()
	var active_image: Image = variant["image"] if mobile_albedo else image
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=positions
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=texcoords
	arrays[Mesh.ARRAY_TANGENT]=tangents
	arrays[Mesh.ARRAY_BONES]=joints
	arrays[Mesh.ARRAY_WEIGHTS]=weights
	arrays[Mesh.ARRAY_INDEX]=idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var material := StandardMaterial3D.new()
	image.generate_mipmaps()
	material.albedo_texture=ImageTexture.create_from_image(active_image)
	material.roughness=0.94
	normal_image.generate_mipmaps(true)
	material.normal_enabled=true
	material.normal_texture=ImageTexture.create_from_image(normal_image)
	material.normal_scale=1.0
	material.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.texture_repeat=false
	mesh.surface_set_material(0,material)
	var lo := vec(m["bounds_min"]); var hi := vec(m["bounds_max"])
	if not lo.is_finite() or not hi.is_finite() or hi.x<=lo.x or hi.y<=lo.y or hi.z<=lo.z: return false
	mesh.custom_aabb=AABB(lo,hi-lo)
	data=m; samples=bank; rest_local=local
	shared_skin=skin; shared_mesh=mesh; shared_material=material
	return true

func _ready() -> void:
	if not load_source():
		push_error("Kırıkdiş V7 native source invalid")
		return
	skeleton=Skeleton3D.new(); skeleton.name="Rig"; add_child(skeleton)
	for i: int in range(BONES):
		skeleton.add_bone(str(data["names"][i]))
		var parent := int(data["parents"][i])
		if parent>=0: skeleton.set_bone_parent(i,parent)
		skeleton.set_bone_rest(i,rest_local[i])
	model=MeshInstance3D.new(); model.mesh=shared_mesh; model.skin=shared_skin
	add_child(model); model.skeleton=model.get_path_to(skeleton)
	seek("idle",0.0)

func seek(name: String,t: float) -> void:
	if not is_instance_valid(skeleton) or name not in CLIPS: return
	var c: Dictionary=data["clips"][name]
	var duration := float(c["duration"])
	elapsed=clampf(t,0.0,duration); clip=name
	var f := elapsed/duration*float(int(c["count"])-1)
	var k := mini(floori(f),int(c["count"])-1)
	var start := int(c["start"])
	var a := start+k; var b := start+mini(k+1,int(c["count"])-1)
	var w := f-float(k)
	var left:=decoded_frames.read_components(samples,BONES,a)
	var right:=left if a==b else decoded_frames.read_components(samples,BONES,b)
	var lp: PackedVector3Array=left[0]; var rp: PackedVector3Array=right[0]
	var lq: Array[Quaternion]=left[1]; var rq: Array[Quaternion]=right[1]
	var first:=published_positions.size()!=BONES
	if first:
		published_positions.resize(BONES)
		published_rotations.resize(BONES)
	for bone: int in range(BONES):
		var p:=lp[bone].lerp(rp[bone],w)
		var q:=lq[bone].slerp(rq[bone],w).normalized()
		if first or p!=published_positions[bone]:
			skeleton.set_bone_pose_position(bone,p)
			published_positions[bone]=p
		if first or q!=published_rotations[bone]:
			skeleton.set_bone_pose_rotation(bone,q)
			published_rotations[bone]=q

func advance_preview(dt: float) -> void:
	if not is_instance_valid(skeleton) or dt<=0.0: return
	var c: Dictionary=data["clips"][clip]
	var duration := float(c["duration"])
	seek(clip,fposmod(elapsed+dt,duration) if bool(c["loop"]) else minf(elapsed+dt,duration))
