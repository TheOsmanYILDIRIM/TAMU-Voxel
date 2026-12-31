extends Node3D
## C01 V19 native shared rigid voxel mesh and distance-keyed pose bank.
## Coordinates: +Z forward, +Y up; the gameplay provider owns world movement.
const PATH := "res://voxel3d/data/fisilti_tavsani_animation.zip"
const SHADER = preload("res://voxel3d/fisilti_tavsani.gdshader")
const GAITS := ["walk","hop","run","flee"]
const TERRAIN_CLIPS := ["step_up","step_down"]
const TERRAIN_HALF_SPAN := 1.2
static var data: Dictionary = {}
const PoseCache=preload("res://voxel3d/mob_pose_cache.gd")
static var decoded_frames:=PoseCache.new()
static var bank := PackedFloat32Array()
var published_pose: Array[Transform3D]=[]
static var shared_mesh: ArrayMesh
static var shared_skin: Skin
static var shared_material: ShaderMaterial
var rig: Skeleton3D
var model: MeshInstance3D
var clip := "idle"
var time := 0.0
var heading := 0.0
var death_time := -1.0
var dead := false
var previous_at := Vector3.ZERO
var initialized := false
var precise_ground := true
var pose: Array[Transform3D] = []
var prior: Array[Transform3D] = []
var blend := 1.0
var lid := 0.0
var prior_lid := 0.0
var published_lid: float=NAN
var planted: Array[bool] = [false,false,false,false]
var anchors: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO,Vector3.ZERO,Vector3.ZERO]
var paw_basis: Array[Basis] = [Basis.IDENTITY,Basis.IDENTITY,Basis.IDENTITY,Basis.IDENTITY]
var reach_error := 0.0

static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]),float(a[1]),float(a[2]))

static func load_source() -> bool:
	if shared_mesh != null: return true
	var z := ZIPReader.new()
	if z.open(PATH)!=OK:
		push_error("C01 source bake missing")
		return false
	var value: Variant=JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var raw := z.read_file("poses.f32")
	var img := Image.new()
	var blink_img := Image.new()
	var err := img.load_webp_from_buffer(z.read_file("skin.webp"))
	var blink_err := blink_img.load_png_from_buffer(z.read_file("blink.png"))
	z.close()
	if not value is Dictionary or err!=OK or blink_err!=OK or img.get_size()!=Vector2i(256,256) or blink_img.get_size()!=Vector2i(128,1152): return false
	data=value
	var count := int(data["keys"].size())
	if int(data["version"])!=1 or count!=31 or raw.size()!=int(data["frames"])*count*28 or data["legs"].size()!=4: return false
	for name: String in ["idle","listen","graze","drink","death"]+GAITS:
		if not data["clips"].has(name): return false
	for prefix: String in TERRAIN_CLIPS:
		for gait: String in GAITS:
			if not data["clips"].has(prefix+"_"+gait): return false
	bank=raw.to_float32_array()
	var positions := PackedVector3Array(); var normals := PackedVector3Array(); var uv := PackedVector2Array(); var uv2 := PackedVector2Array()
	var weights := PackedFloat32Array(); var bones := PackedInt32Array(); var indices := PackedInt32Array()
	for i: int in range(data["vertices"].size()):
		positions.append(vec(data["vertices"][i])); normals.append(vec(data["normals"][i]))
		var u: Array=data["uv"][i]; uv.append(Vector2(float(u[0]),float(u[1])))
		var u2: Array=data["uv2"][i]; uv2.append(Vector2(float(u2[0]),float(u2[1])))
		bones.append_array(PackedInt32Array([int(data["bones"][i]),0,0,0])); weights.append_array(PackedFloat32Array([1,0,0,0]))
	for i: Variant in data["indices"]: indices.append(int(i))
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=positions; arrays[Mesh.ARRAY_NORMAL]=normals; arrays[Mesh.ARRAY_TEX_UV]=uv; arrays[Mesh.ARRAY_TEX_UV2]=uv2
	arrays[Mesh.ARRAY_BONES]=bones; arrays[Mesh.ARRAY_WEIGHTS]=weights; arrays[Mesh.ARRAY_INDEX]=indices
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.custom_aabb=AABB(Vector3(-1.2,-0.4,-1.4),Vector3(2.4,2.4,2.8))
	shared_skin=Skin.new()
	for i: int in range(count): shared_skin.add_bind(i,Transform3D.IDENTITY)
	shared_material=ShaderMaterial.new(); shared_material.shader=SHADER
	shared_material.set_shader_parameter("skin_atlas",ImageTexture.create_from_image(img))
	shared_material.set_shader_parameter("blink_atlas",ImageTexture.create_from_image(blink_img))
	shared_mesh=mesh
	return true

func _ready() -> void:
	if not load_source():
		push_error("C01 invalid runtime archive")
		return
	rig=Skeleton3D.new(); rig.name="Rig"; add_child(rig)
	for key: Variant in data["keys"]:
		var index := rig.get_bone_count(); rig.add_bone(str(key)); rig.set_bone_rest(index,Transform3D.IDENTITY)
	model=MeshInstance3D.new(); model.mesh=shared_mesh; model.skin=shared_skin; model.material_override=shared_material
	add_child(model); model.skeleton=model.get_path_to(rig)
	pose=sample("idle",0.0); prior=pose.duplicate(); publish()

static func frame_pair(name: String,t: float) -> Vector3:
	var c: Dictionary=data["clips"][name]; var duration := float(c["duration"])
	var count := int(c["count"]); var start := int(c["start"])
	var local := fposmod(t,duration) if bool(c["loop"]) else clampf(t,0.0,duration)
	var f := local/duration*float(count-1); var i := mini(floori(f),count-1)
	return Vector3(start+i,start+mini(i+1,count-1),f-float(i))

static func frame_pose(frame: int,bone: int) -> Transform3D:
	var i: int=(frame*31+bone)*7
	return Transform3D(Basis(Quaternion(bank[i],bank[i+1],bank[i+2],bank[i+3]).normalized()),Vector3(bank[i+4],bank[i+5],bank[i+6]))

static func sample(name: String,t: float) -> Array[Transform3D]:
	var f := frame_pair(name,t); var result: Array[Transform3D]=[]
	var left:=decoded_frames.read_transforms(bank,31,int(f.x))
	var right:=left if f.x==f.y else decoded_frames.read_transforms(bank,31,int(f.y))
	for i: int in range(31): result.append(left[i].interpolate_with(right[i],f.z))
	# Transform interpolation alone disconnects independently weighted rigid limbs.
	# Interpolate the actual ankle points, then reconstruct the same signed knee plane.
	if name in GAITS or name.begins_with("step_"):
		for i: int in range(4):
			var goal := vec(data["feet"][int(f.x)][i]).lerp(vec(data["feet"][int(f.y)][i]),f.z)
			reconnect_leg(result,i,goal)
	return result

static func limb_frame(v: Vector3) -> Basis:
	var x := v.normalized()
	var side := Vector3.RIGHT-x*x.x
	if side.length_squared()<0.00000001: side=Vector3.UP-x*x.y
	var y := side.normalized()
	return Basis(x,y,x.cross(y))

static func reconnect_leg(result: Array[Transform3D],i: int,goal: Vector3) -> void:
	var leg: Dictionary=data["legs"][i]; var ids: Array=leg["bones"]
	var upper := int(ids[0]); var lower := int(ids[1]); var foot := int(ids[2])
	var a0 := vec(leg["a"]); var b0 := vec(leg["b"]); var c0 := vec(leg["paw"])
	var hip: Vector3=result[0]*a0; var diff := goal-hip
	var u := diff.normalized()
	if diff.length_squared()<0.00000001: u=(result[0].basis*(c0-a0)).normalized()
	var l := a0.distance_to(b0); var m := b0.distance_to(c0)
	var d := clampf(diff.length(),absf(l-m)+0.000001,l+m-0.000001)
	goal=hip+u*d
	var ref := c0-a0; var old := b0-a0; var pref := old-ref*(old.dot(ref)/ref.length_squared())
	var sign := 1.0 if Vector3.RIGHT.cross(ref).dot(pref)>=0.0 else -1.0
	var pole := sign*(result[0].basis*Vector3.RIGHT).cross(u)
	if pole.length_squared()<0.00000001: pole=result[0].basis*pref; pole-=u*pole.dot(u)
	var x := (l*l+d*d-m*m)/(2.0*d)
	var knee := hip+u*x+pole.normalized()*sqrt(maxf(0.0,l*l-x*x))
	var ur := limb_frame(knee-hip)*limb_frame(b0-a0).inverse()
	var lr := limb_frame(goal-knee)*limb_frame(c0-b0).inverse()
	var fr := result[foot].basis
	result[upper]=Transform3D(ur,hip-ur*a0); result[lower]=Transform3D(lr,knee-lr*b0); result[foot]=Transform3D(fr,goal-fr*c0)


static func sample_lid(name: String,t: float) -> float:
	var f := frame_pair(name,t)
	return lerpf(float(data["blink"][int(f.x)]),float(data["blink"][int(f.y)]),f.z)

func publish() -> void:
	if rig==null: return
	var first:=published_pose.size()!=pose.size()
	if first: published_pose.resize(pose.size())
	for i: int in range(pose.size()):
		var next: Transform3D=pose[i]
		var old: Transform3D=published_pose[i]
		if first or next.origin!=old.origin: rig.set_bone_pose_position(i,next.origin)
		if first or next.basis!=old.basis: rig.set_bone_pose_rotation(i,next.basis.get_rotation_quaternion())
		published_pose[i]=next
	if lid!=published_lid:
		model.set_instance_shader_parameter("blink_level",lid*8.0)
		published_lid=lid

func reset_motion(at: Vector3,_ground: Callable) -> void:
	previous_at=at; initialized=true; planted.fill(false)

func phase_for(name: String) -> float:
	if name not in GAITS: return 0.0
	var c: Dictionary=data["clips"][name]; var best := INF; var index := 0
	var old_feet:=PackedVector3Array()
	for i: int in range(4):
		var leg: Dictionary=data["legs"][i]; var foot := int(leg["bones"][-1]); var p := vec(leg["paw"])
		old_feet.append(pose[foot]*p)
	for k: int in range(0,int(c["count"])-1,3):
		var score := 0.0
		for i: int in range(4):
			score+=old_feet[i].distance_squared_to(vec(data["feet"][int(c["start"])+k][i]))
		if score<best: best=score; index=k
	return float(index)*float(c["duration"])/float(int(c["count"])-1)

# Bounded support correction at near LOD; never scale limbs or move gameplay root.
func correct_leg(i: int,goal: Vector3,foot_r: Basis) -> bool:
	var leg: Dictionary=data["legs"][i]; var ids: Array=leg["bones"]
	var upper := int(ids[0]); var lower := int(ids[1]); var foot := int(ids[2])
	var a0 := vec(leg["a"]); var b0 := vec(leg["b"]); var c0 := vec(leg["paw"])
	var a: Vector3=pose[upper]*a0; var b: Vector3=pose[lower]*b0; var c: Vector3=pose[foot]*c0
	var diff := goal-a; var dist := diff.length(); var l := a0.distance_to(b0); var m := b0.distance_to(c0)
	if dist<0.00001 or dist>l+m-0.000001 or dist<absf(l-m)+0.000001: return false
	var u := diff/dist; var pole := b-a; pole-=u*pole.dot(u)
	if pole.length_squared()<0.00000001: return false
	var x := (l*l+dist*dist-m*m)/(2.0*dist)
	var mid := a+u*x+pole.normalized()*sqrt(maxf(0.0,l*l-x*x))
	var ur := Basis(Quaternion((b-a).normalized(),(mid-a).normalized()))*pose[upper].basis
	var lr := Basis(Quaternion((c-b).normalized(),(goal-mid).normalized()))*pose[lower].basis
	pose[upper]=Transform3D(ur,a-ur*a0); pose[lower]=Transform3D(lr,mid-lr*b0); pose[foot]=Transform3D(foot_r,goal-foot_r*c0)
	return true

func ground_feet(at: Vector3,ground: Callable) -> void:
	var f := frame_pair(clip,time); var yaw := Basis(Vector3.UP,heading); var inv := yaw.inverse()
	for i: int in range(4):
		var leg: Dictionary=data["legs"][i]; var foot := int(leg["bones"][-1]); var p := vec(leg["paw"]); var sole := vec(leg["sole"])
		var target: Vector3=pose[foot]*p; var world_at := at+yaw*target
		var support: bool=bool(data["support"][int(f.x)][i]) and bool(data["support"][int(f.y)][i])
		if not support: planted[i]=false; continue
		if not planted[i]:
			anchors[i]=world_at; anchors[i].y=float(ground.call(world_at))+p.y-sole.y
			paw_basis[i]=yaw*pose[foot].basis
		var local := inv*(anchors[i]-at)
		if local.distance_to(target)>0.12 or not correct_leg(i,local,inv*paw_basis[i]): planted[i]=false
		else: planted[i]=true

func advance(at: Vector3,dt: float,requested: String,ground: Callable,precise: bool=true) -> void:
	if rig==null or dt<=0.0: return
	if not initialized: reset_motion(at,ground)
	precise_ground=precise
	var delta := at-previous_at; previous_at=at
	var distance := Vector2(delta.x,delta.z).length()
	if dead: requested="death"; death_time=minf(1.8,death_time+dt)
	elif distance>0.0001:
		heading=rotate_toward(heading,atan2(delta.x,delta.z),dt*5.5); rotation.y=heading
	elif requested in GAITS: requested="idle"
	if not data["clips"].has(requested): requested="idle"
	if requested!=clip:
		prior=pose.duplicate(); prior_lid=lid; blend=0.0; time=phase_for(requested); clip=requested; planted.fill(false)
	var c: Dictionary=data["clips"][clip]
	if clip in GAITS: time+=distance/float(c["speed"])
	elif dead: time=death_time
	else: time+=dt
	var target := sample(clip,time); blend=minf(1.0,blend+dt/0.16)
	var weight := smoothstep(0.0,1.0,blend)
	for i: int in range(target.size()): pose[i]=prior[i].interpolate_with(target[i],weight) if blend<1.0 else target[i]
	if blend<1.0 and not dead:
		for i: int in range(4):
			var leg: Dictionary=data["legs"][i]; var foot := int(leg["bones"][-1]); var ankle: Vector3=pose[foot]*vec(leg["paw"])
			reconnect_leg(pose,i,ankle)
	lid=lerpf(prior_lid,sample_lid(clip,time),weight)
	if clip in GAITS and precise and blend>=1.0: ground_feet(at,ground)
	else: planted.fill(false)
	publish()

func terrain_pose(name: String,at: Vector3,origin: Vector3,yaw: float,_ground: Callable,base_gait: String="walk") -> void:
	if rig==null or name not in TERRAIN_CLIPS or dead: return
	var gait := "hop" if base_gait=="trot" else base_gait
	if gait not in GAITS: gait="walk"
	var key := name+"_"+gait; var c: Dictionary=data["clips"][key]
	heading=yaw; rotation.y=yaw; previous_at=at; initialized=true
	var p := (Basis(Vector3.UP,yaw).inverse()*(at-origin)).z
	pose=sample(key,clampf((p+TERRAIN_HALF_SPAN)/(2.0*TERRAIN_HALF_SPAN),0.0,1.0)*float(c["duration"]))
	clip=gait; time=fposmod(p+float(c["phase_offset"]),float(c["stride"]))/float(c["speed"])
	lid=0.0; blend=1.0; planted.fill(false); publish()

func die() -> void:
	if dead: return
	dead=true; death_time=0.0; planted.fill(false)
