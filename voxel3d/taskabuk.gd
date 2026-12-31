extends Node3D
## C03 V6 native skin; V2 motion tracks adapted to the approved replacement. One shared mesh, per-visible-actor 18 bone poses.
const Rest = preload("res://voxel3d/taskabuk_model.gd")
const Impostor = preload("res://voxel3d/taskabuk_impostor.gd")
const C = preload("res://voxel3d/mob_config.gd")
const PATH := "res://voxel3d/data/taskabuk_v6_animation.zip"
const TERRAIN_CLIPS := ["step_up","step_down"]
const CLIPS := ["idle","walk","run","attack","death","feed","step_up","step_down"]
# These are source stride / source period, NOT gameplay cruise speeds.
const WALK_SPEED := C.C03_NATIVE_WALK
const RUN_SPEED := C.C03_NATIVE_RUN
const STEP_SPEED := C.C03_NATIVE_STEP
const DEATH_DURATION := 3.2
const BONE_COUNT := 18
static var data: Dictionary = {}
static var shared_mesh: ArrayMesh
static var shared_skin: Skin
const PoseCache=preload("res://voxel3d/mob_pose_cache.gd")
static var decoded_frames:=PoseCache.new()
static var samples := PackedFloat32Array()
var published_positions:=PackedVector3Array()
var published_rotations: Array[Quaternion]=[]
var skeleton: Skeleton3D
var model: MeshInstance3D
# -1 uses session-only trial switch; 0 native; 1 explicit comparison.
var impostor_mode := -1
var impostor: Impostor
var heading := 0.0
var death_time := -1.0
var precise_ground := true
var clip := "idle"
var elapsed := 0.0
var action_clock := -1.0
var last_position := Vector3.ZERO
var initialized := false
var blend_left := 0.0
var previous_p := PackedVector3Array()
var previous_q: Array[Quaternion] = []

static func load_source() -> bool:
	if shared_mesh != null: return true
	if not Rest.load_source(): return false
	if FileAccess.get_sha256(PATH)!="11c3ac540676e95fe297730a6c2833da7f6aff58b35336445caf3f2fdf0e4d95":
		push_error("C03 V6 animation archive hash mismatch")
		return false
	var z := ZIPReader.new()
	if z.open(PATH) != OK:
		push_error("C03 approved animation archive missing")
		return false
	var decoded: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var joints := z.read_file("joints.i32").to_int32_array()
	var weights := z.read_file("weights.f32").to_float32_array()
	var values := z.read_file("poses.f32").to_float32_array()
	z.close()
	if not decoded is Dictionary: return false
	var m: Dictionary = decoded
	if int(m.get("version",0))!=4 or int(m.get("vertex_count",0))!=2730 or int(m.get("triangles",0))!=910 or int(m.get("bone_count",0))!=BONE_COUNT: return false
	if str(m.get("rest_sha256",""))!="bc8784a6729e99e9c7275559e72da32b48015e233ab2e280666a5311c465c3c5": return false
	if joints.size()!=2730*4 or weights.size()!=joints.size() or values.size()!=int(m["frame_count"])*BONE_COUNT*7: return false
	if m["names"].size()!=BONE_COUNT or m["parents"].size()!=BONE_COUNT or m["pivots"].size()!=BONE_COUNT or m["clips"].size()!=CLIPS.size(): return false
	if m["names"] != Rest.manifest["part_keys"]: return false
	var skin := Skin.new()
	for i: int in range(BONE_COUNT):
		var parent := int(m["parents"][i])
		if (i==0 and parent!=-1) or (i>0 and (parent<0 or parent>=i)): return false
		var a: Array=m["pivots"][i]
		var p := Vector3(float(a[0]),float(a[1]),float(a[2]))
		if not p.is_finite(): return false
		skin.add_bind(i,Transform3D(Basis.IDENTITY,-p))
	for i: int in range(2730):
		if joints[i*4] != Rest.part_indices[i]: return false
		var total := 0.0
		for k: int in range(4):
			var j := i*4+k
			if joints[j]<0 or joints[j]>=BONE_COUNT or not is_finite(weights[j]) or weights[j]<0.0: return false
			total+=weights[j]
		if absf(total-1.0)>0.0001: return false
	var next := 0
	for name: String in CLIPS:
		if not m["clips"].has(name): return false
		var c: Dictionary=m["clips"][name]
		if int(c["start"])!=next or int(c["count"])<2 or not is_finite(float(c["duration"])) or float(c["duration"])<=0.0: return false
		next+=int(c["count"])
	if next!=int(m["frame_count"]): return false
	for i: int in range(0,values.size(),7):
		var p := Vector3(values[i],values[i+1],values[i+2])
		var q := Quaternion(values[i+3],values[i+4],values[i+5],values[i+6])
		if not p.is_finite() or not q.is_finite() or absf(q.length_squared()-1.0)>0.0001: return false
	var arrays: Array=Rest.shared_mesh.surface_get_arrays(0)
	arrays[Mesh.ARRAY_BONES]=joints
	arrays[Mesh.ARRAY_WEIGHTS]=weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,Rest.shared_material)
	# Includes the approved lateral collapse and both terrain offsets.
	mesh.custom_aabb=AABB(Vector3(-2.1,-0.25,-2.6),Vector3(4.2,3.1,5.2))
	data=m; samples=values; shared_skin=skin; shared_mesh=mesh
	return true

func _ready() -> void:
	if not load_source(): return
	skeleton=Skeleton3D.new(); skeleton.name="Rig"; add_child(skeleton)
	for i: int in range(BONE_COUNT):
		skeleton.add_bone(str(data["names"][i]))
		var parent := int(data["parents"][i])
		if parent>=0: skeleton.set_bone_parent(i,parent)
		var p := pivot(i)
		if parent>=0: p-=pivot(parent)
		skeleton.set_bone_rest(i,Transform3D(Basis.IDENTITY,p))
		skeleton.set_bone_pose_position(i,p)
	model=MeshInstance3D.new(); model.mesh=shared_mesh; model.skin=shared_skin
	add_child(model); model.skeleton=model.get_path_to(skeleton)
	previous_p.resize(BONE_COUNT); previous_q.resize(BONE_COUNT)
	seek("idle",0.0)

static func pivot(i: int) -> Vector3:
	var a: Array=data["pivots"][i]
	return Vector3(float(a[0]),float(a[1]),float(a[2]))

static func sample_indices(name: String,t: float) -> Vector3:
	var c: Dictionary=data["clips"][name]
	var duration := float(c["duration"])
	var local := fposmod(t,duration) if bool(c["loop"]) else clampf(t,0.0,duration)
	var at := local/duration*float(int(c["count"])-1)
	var k := mini(floori(at),int(c["count"])-1)
	return Vector3(int(c["start"])+k,int(c["start"])+mini(k+1,int(c["count"])-1),at-float(k))

func apply_sample(name: String,t: float,vertical_offset: float=0.0,blend: float=1.0) -> void:
	if not is_instance_valid(skeleton) or name not in CLIPS: return
	var trial := impostor_mode==1 or (impostor_mode<0 and Impostor.live_enabled)
	var cam: Camera3D=get_viewport().get_camera_3d() if trial else null
	if trial and blend>=0.9999 and is_zero_approx(vertical_offset) and Impostor.COUNTS.has(name) and Impostor.supports_camera(cam):
		if not is_instance_valid(impostor):
			impostor=Impostor.new()
			add_child(impostor)
		var forward := global_basis.z
		if impostor.display_pose(name,t,data["clips"][name],atan2(forward.x,forward.z),cam):
			model.hide()
			return
	if is_instance_valid(impostor): impostor.hide()
	model.show()
	_apply_native_sample(name,t,vertical_offset,blend)

func _apply_native_sample(name: String,t: float,vertical_offset: float=0.0,blend: float=1.0) -> void:
	var indices := sample_indices(name,t)
	var left:=decoded_frames.read_components(samples,BONE_COUNT,int(indices.x))
	var right:=left if indices.x==indices.y else decoded_frames.read_components(samples,BONE_COUNT,int(indices.y))
	var lp: PackedVector3Array=left[0]; var rp: PackedVector3Array=right[0]
	var lq: Array[Quaternion]=left[1]; var rq: Array[Quaternion]=right[1]
	var first:=published_positions.size()!=BONE_COUNT
	if first:
		published_positions.resize(BONE_COUNT)
		published_rotations.resize(BONE_COUNT)
	for b: int in range(BONE_COUNT):
		var p:=lp[b].lerp(rp[b],indices.z)
		var q:=lq[b].slerp(rq[b],indices.z)
		if b==0: p.y+=vertical_offset
		if blend<1.0:
			p=previous_p[b].lerp(p,blend); q=previous_q[b].slerp(q,blend)
		if first or p!=published_positions[b]:
			skeleton.set_bone_pose_position(b,p)
			published_positions[b]=p
		if first or q!=published_rotations[b]:
			skeleton.set_bone_pose_rotation(b,q)
			published_rotations[b]=q

func seek(name: String,t: float) -> void:
	if name not in CLIPS: return
	clip=name; elapsed=t; blend_left=0.0
	apply_sample(clip,elapsed)

func transition(name: String) -> void:
	if name==clip or not is_instance_valid(skeleton): return
	# Refresh the hidden rig at the last exact sample before a real cross-fade.
	if is_instance_valid(impostor) and impostor.visible:
		_apply_native_sample(clip,elapsed)
	for b: int in range(BONE_COUNT):
		previous_p[b]=skeleton.get_bone_pose_position(b)
		previous_q[b]=skeleton.get_bone_pose_rotation(b)
	clip=name; elapsed=0.0; blend_left=0.16

func reset_motion(at: Vector3,_ground: Callable) -> void:
	last_position=at; initialized=true
	if death_time<0.0 and clip in TERRAIN_CLIPS: seek("idle",0.0)

func advance(at: Vector3,dt: float,requested: String,_ground: Callable,_precise: bool=true) -> void:
	if not is_instance_valid(skeleton): return
	if not initialized: reset_motion(at,_ground)
	var delta := at-last_position; delta.y=0.0; last_position=at
	if death_time>=0.0:
		death_time=minf(DEATH_DURATION,death_time+dt)
		requested="death"; elapsed=death_time
	else:
		if delta.length()>0.00001:
			heading=rotate_toward(heading,atan2(delta.x,delta.z),dt*C.C03_TURN); rotation.y=heading
			requested="run" if requested in ["run","flee"] else "walk"
		elif requested in ["walk","run","trot","flee"]: requested="idle"
		if requested in ["graze","drink"]: requested="feed"
		if requested not in CLIPS: requested="idle"
		transition(requested)
		if clip in ["walk","run"]: elapsed+=delta.length()/(WALK_SPEED if clip=="walk" else RUN_SPEED)
		elif clip in ["attack","feed"] and action_clock>=0.0: elapsed=action_clock
		else: elapsed+=dt
	blend_left=maxf(0.0,blend_left-dt)
	apply_sample(clip,elapsed,0.0,smoothstep(0.0,1.0,1.0-blend_left/0.16))

func terrain_pose(name: String,at: Vector3,origin: Vector3,yaw: float,_ground: Callable,_gait: String="walk") -> void:
	if name not in TERRAIN_CLIPS or death_time>=0.0: return
	heading=yaw; rotation.y=yaw; last_position=at; initialized=true
	# Source rises at world Z=1.60; runtime origin is the actual riser.
	# The down clip was authored from the upper tread, while runtime uses lower Y.
	var phase := (Basis(Vector3.UP,yaw).inverse()*(at-origin)).z
	clip=name; elapsed=clampf((phase+1.60)/STEP_SPEED,0.0,6.6); blend_left=0.0
	apply_sample(clip,elapsed,0.20 if name=="step_down" else 0.0)

func die() -> void:
	if death_time>=0.0: return
	death_time=0.0; transition("death")
