extends Node3D
## Eight approved poses + two procedural turning clips, sampled in a native vertex shader.
const GAITS := ["walk","trot","charge","turn_left","turn_right"]
## Approved HY3D mesh, shared pose atlas and per-animal frame selection. Legacy plate HP stays save-compatible; no geometry detachment.
const PATH := "res://voxel3d/data/kabuk_sirti_hy3d.zip"
const SHADER := preload("res://voxel3d/kabuk_sirti.gdshader")
static var data: Dictionary = {}
static var shared_mesh: ArrayMesh
static var pose_texture: ImageTexture
static var skin_texture: ImageTexture
var model: MeshInstance3D
var material: ShaderMaterial
var clip := "idle"
var elapsed := 0.0
var blend_time := 1.0
var published_current:=Vector3.INF
var published_previous:=Vector3.INF
var published_transition: float=NAN
var previous := Vector3.ZERO
var current := Vector3.ZERO
var broken_mask := 0
var heading := 0.0
var death_time := 0.0
var dead := false
const TERRAIN_CLIPS := ["step_up","step_down"]
const TERRAIN_HALF_SPAN := 1.15

# Root is the lower tread reference while this authored clip is active.
# One texture sample pair per vertex, just like the existing walk clip.
func terrain_pose(name: String,at: Vector3,origin: Vector3,yaw: float,_ground: Callable,_base_gait: String="walk") -> void:
	if material==null or dead or name not in TERRAIN_CLIPS: return
	heading=yaw; rotation.y=yaw
	var p := (Basis(Vector3.UP,yaw).inverse()*(at-origin)).z
	var c: Dictionary=data["clips"][name]
	var u := clampf((p+TERRAIN_HALF_SPAN)/(2.0*TERRAIN_HALF_SPAN),0.0,1.0)
	clip=name; elapsed=u*float(c["duration"])
	current=sample(clip,elapsed); previous=current; blend_time=1.0
	publish()


static func load_source() -> bool:
	if shared_mesh != null: return true
	var zip := ZIPReader.new()
	if zip.open(PATH) != OK:
		push_error("Kabuksirti HY3D native archive missing")
		return false
	var decoded: Variant = JSON.parse_string(zip.read_file("manifest.json").get_string_from_utf8())
	if not decoded is Dictionary: zip.close(); return false
	var meta: Dictionary=decoded
	if int(meta.get("version",0))!=2 or int(meta.get("triangles",0))!=800 or int(meta.get("vertex_count",0))!=1000 or str(meta.get("source_sha256",""))!="d7dd383afdeb2614854d73858134091732a302c9d730ef8130d5a5cddbc552fd": zip.close(); return false
	var w := int(meta["width"]); var h := int(meta["height"])
	var raw := zip.read_file("frames.rgba16f")
	var p := zip.read_file("positions.f32").to_float32_array()
	var n := zip.read_file("normals.f32").to_float32_array()
	var u := zip.read_file("uv.f32").to_float32_array()
	var idx := zip.read_file("indices.i32").to_int32_array()
	var skin := Image.new()
	var err := skin.load_webp_from_buffer(zip.read_file("skin.webp"))
	var etc := zip.read_file("albedo.etc2")
	zip.close()
	if w!=1024 or h!=1398 or int(meta["rows"])!=2 or raw.size()!=w*h*8 or p.size()!=3000 or n.size()!=3000 or u.size()!=2000 or idx.size()!=2400 or err!=OK or skin.get_size()!=Vector2i(256,256) or etc.size()!=43704: return false
	for k: int in idx:
		if k<0 or k>=1000: return false
	var pos := PackedVector3Array(); var normals := PackedVector3Array(); var uv := PackedVector2Array(); var ids := PackedVector2Array()
	for i: int in range(1000):
		var point := Vector3(p[i*3],p[i*3+1],p[i*3+2])
		var normal := Vector3(n[i*3],n[i*3+1],n[i*3+2])
		var texcoord := Vector2(u[i*2],u[i*2+1])
		if not point.is_finite() or not normal.is_finite() or not texcoord.is_finite(): return false
		pos.append(point); normals.append(normal); uv.append(texcoord); ids.append(Vector2(float(i),float(1000+i)))
	var pose_image := Image.create_from_data(w,h,false,Image.FORMAT_RGBAH,raw)
	if OS.has_feature("android"):
		skin=Image.create_from_data(256,256,true,Image.FORMAT_ETC2_RGB8,etc)
	else:
		skin.generate_mipmaps()
	if skin.is_empty() or pose_image.is_empty(): return false
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=pos; arrays[Mesh.ARRAY_NORMAL]=normals; arrays[Mesh.ARRAY_TEX_UV]=uv; arrays[Mesh.ARRAY_TEX_UV2]=ids; arrays[Mesh.ARRAY_INDEX]=idx
	var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var lo: Array=meta["bounds_min"]; var hi: Array=meta["bounds_max"]
	mesh.custom_aabb=AABB(Vector3(lo[0],lo[1],lo[2])-Vector3.ONE*0.002,Vector3(hi[0]-lo[0],hi[1]-lo[1],hi[2]-lo[2])+Vector3.ONE*0.004)
	pose_texture=ImageTexture.create_from_image(pose_image); skin_texture=ImageTexture.create_from_image(skin)
	data=meta; shared_mesh=mesh
	return true

func _ready() -> void:
	if not load_source(): return
	model=MeshInstance3D.new(); model.mesh=shared_mesh; add_child(model)
	material=ShaderMaterial.new(); material.shader=SHADER
	material.set_shader_parameter("pose_atlas",pose_texture); material.set_shader_parameter("skin_atlas",skin_texture)
	material.set_shader_parameter("atlas_width",int(data["width"])); material.set_shader_parameter("frame_rows",int(data["rows"]))
	model.material_override=material
	current=sample("idle",0.0); previous=current; publish()

static func sample(name: String,t: float) -> Vector3:
	var c: Dictionary=data["clips"][name]
	var duration := float(c["duration"]); var count := int(c["count"]); var start := int(c["start"])
	var local := fposmod(t,duration) if bool(c["loop"]) else clampf(t,0.0,duration)
	# Idle's approved oscillators do not close exactly. Blend its final 0.2s
	# back to the first sample without changing the source clips.
	if name=="idle" and local>duration-0.2:
		return Vector3(start+roundi((duration-0.2)/duration*float(count-1)),start,clampf((local-duration+0.2)/0.2,0,1))
	var p := local/duration*float(count-1); var k := mini(count-1,floori(p))
	return Vector3(start+k,start+mini(k+1,count-1),p-float(k))

func publish() -> void:
	if material==null: return
	if current.x!=published_current.x or current.y!=published_current.y:
		material.set_shader_parameter("frames",Vector2(current.x,current.y))
	if current.z!=published_current.z: material.set_shader_parameter("frame_mix",current.z)
	if previous.x!=published_previous.x or previous.y!=published_previous.y:
		material.set_shader_parameter("previous_frames",Vector2(previous.x,previous.y))
	if previous.z!=published_previous.z: material.set_shader_parameter("previous_mix",previous.z)
	var w:=smoothstep(0.0,1.0,blend_time)
	if w!=published_transition: material.set_shader_parameter("transition",w)
	published_current=current; published_previous=previous; published_transition=w

# Diagnostic access to the exact baked samples used by the GPU. No per-frame
# readback in production. Foot centres also select a coherent transition phase.
static func baked_foot(frame: int,leg: int) -> Vector3:
	var p: Array=data["foot_centres"][frame][leg]
	return Vector3(p[0],p[1],p[2])

static func sample_foot(frame: Vector3,leg: int) -> Vector3:
	return baked_foot(int(frame.x),leg).lerp(baked_foot(int(frame.y),leg),frame.z)

func foot_centre(leg: int) -> Vector3:
	return sample_foot(previous,leg).lerp(sample_foot(current,leg),smoothstep(0.0,1.0,blend_time))

func foot_supported(leg: int) -> bool:
	return blend_time>=1.0 and bool(data["foot_support"][int(current.x)][leg]) and bool(data["foot_support"][int(current.y)][leg])

func matching_phase(requested: String) -> float:
	if requested not in GAITS: return 0.0
	var c: Dictionary=data["clips"][requested]
	var best := 0; var error := INF
	var feet:=PackedVector3Array()
	var supported:=PackedByteArray()
	for leg: int in range(4):
		feet.append(foot_centre(leg))
		supported.append(int(foot_supported(leg)))
	for k: int in range(int(c["count"])-1):
		var score := 0.0
		for leg: int in range(4):
			var candidate := baked_foot(int(c["start"])+k,leg)
			score+=feet[leg].distance_squared_to(candidate)
			if supported[leg]!=0 and not bool(data["foot_support"][int(c["start"])+k][leg]): score+=0.001
		if score<error: error=score; best=k
	return float(best)/float(int(c["count"])-1)*float(c["duration"])

func advance_motion(dt: float,requested: String,distance: float,yaw_delta: float) -> void:
	if material==null: return
	if dead:
		death_time=minf(1.8,death_time+dt); elapsed=death_time
	else:
		# Do not restart a crossfade from its unblended destination pose.
		# Rapid herd decisions may alternate turn/idle/gait inside one blend.
		# Finish the short transition, then match the next requested phase.
		if requested!=clip and blend_time>=1.0:
			var phase := matching_phase(requested)
			previous=current; clip=requested; elapsed=phase; blend_time=0.0
		var nominal := float(data["clips"][clip]["speed"])
		if clip in ["turn_left","turn_right"]:
			elapsed+=absf(yaw_delta)/nominal
		elif clip in GAITS:
			elapsed+=maxf(0.0,distance)/nominal
		else:
			elapsed+=dt
	current=sample(clip,elapsed); blend_time=minf(1.0,blend_time+dt/0.16); publish()

# Retain the authoring preview / test interface. Live game uses actual render
# displacement instead of the last physics tick's reported velocity.
func advance(dt: float,requested: String,speed: float=0.0) -> void:
	advance_motion(dt,requested,speed*dt,speed*dt if requested in ["turn_left","turn_right"] else 0.0)

func die(alternative: int=2) -> void:
	if dead: return
	dead=true; previous=current; blend_time=0.0; death_time=0.0; elapsed=0.0
	clip="death_side" if alternative==1 else "death_collapse"

func detach_plate(index: int) -> void:
	if index>=0 and index<14: broken_mask|=1<<index # Legacy damage state only; the approved shell stays intact.
