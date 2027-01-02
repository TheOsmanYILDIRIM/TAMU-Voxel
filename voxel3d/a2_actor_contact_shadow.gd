extends MultiMeshInstance3D
## Experimental moving contact shadows, one bounded instanced draw per provider.
## No world bake, no physics, no frame polling, no save/animation ownership.
## Receiver contract: global XZ Rect2 + actor global Y -> validated flat DRY
## visible surface global Y, or NAN for unsupported terrain, cave, water,
## unloaded/rebasing page, or uncertain alpha/receiver ownership.
const CONTACT_SHADER=preload("res://voxel3d/a2_actor_contact_shadow.gdshader")
const CAPACITY:int=16
const FLOOR_EPS:float=0.012
const MAX_ROOT_GAP:float=0.14
static var live_enabled:bool=false
var suppressed:Array[MeshInstance3D]=[]
var last_buffer:=PackedFloat32Array()
var last_count:int=0
var last_opacity:float=-1.0
var material:ShaderMaterial
var upload_bytes:int=0
var uploads:int=0
var receiver_checks:int=0

func _ready()->void:
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func _exit_tree()->void:
	restore()

func restore()->void:
	hide()
	for m:MeshInstance3D in suppressed:
		if is_instance_valid(m) and m.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	suppressed.clear()
	last_count=0

func init_batch()->void:
	if multimesh!=null: return
	var plane:=PlaneMesh.new()
	plane.size=Vector2(2.0,2.0)
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=plane
	mm.instance_count=CAPACITY
	mm.visible_instance_count=0
	multimesh=mm
	material=ShaderMaterial.new()
	material.shader=CONTACT_SHADER
	material.render_priority=-1
	material_override=material
	last_buffer.resize(CAPACITY*12)

# Existing daylight/sun direction, no change to the light itself. Continuous
# clock wraps at midnight. Only the contact approximation uses this opacity.
static func daylight(clock:float)->float:
	return 0.625-0.375*cos(fposmod(clock,1.0)*TAU)

static func shadow_offset(clock:float)->Vector3:
	var d:=daylight(clock)
	var ray:Vector3=-Basis.from_euler(Vector3(deg_to_rad(-38.0-d*28.0),deg_to_rad(-40.0),0.0)).z
	return Vector3(ray.x,0.0,ray.z)*(0.24/maxf(0.1,-ray.y))

# Entries: mesh, center (interpolated global root), yaw (global), half (metres),
# visible (authoritative visual ancestor), batched (model hidden BY VAT only).
# A caller must restore on park/disable, and never change cast_shadow while
# this node owns it. A different pre-existing casting mode is never overridden.
func sync(entries:Array[Dictionary],clock:float,receiver:Callable,enabled:bool)->void:
	if not enabled or not receiver.is_valid() or not is_finite(clock):
		restore()
		return
	var selected:Array[MeshInstance3D]=[]
	var transforms:Array[Transform3D]=[]
	var offset:=shadow_offset(clock)
	var inverse:=global_transform.affine_inverse()
	var bounds:=AABB()
	for e:Dictionary in entries:
		if selected.size()>=CAPACITY: break
		var m:MeshInstance3D=e.get("mesh")
		if not is_instance_valid(m) or not bool(e.get("visible",false)) or selected.has(m): continue
		if not m.visible and not bool(e.get("batched",false)): continue
		if m.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_ON and not (suppressed.has(m) and m.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF): continue
		if m.layers!=1 or m.transparency!=0.0: continue
		var center:Vector3=e["center"]
		var half:Vector2=e["half"]
		var yaw:float=e["yaw"]
		if not center.is_finite() or not half.is_finite() or not is_finite(yaw) or half.x<=0.0 or half.y<=0.0: continue
		var b:=Basis(Vector3.UP,yaw)*Basis.from_scale(Vector3(half.x,1.0,half.y))
		var ext:=Vector2(absf(b.x.x)+absf(b.z.x),absf(b.x.z)+absf(b.z.z))
		var at:=center+offset
		var rect:=Rect2(Vector2(at.x,at.z)-ext,ext*2.0)
		receiver_checks+=1
		var floor_y:float=receiver.call(rect,center.y)
		if not is_finite(floor_y) or absf(floor_y-center.y)>MAX_ROOT_GAP: continue
		at.y=floor_y+FLOOR_EPS
		var t:=inverse*Transform3D(b,at)
		var aabb:=t*AABB(Vector3(-1.0,-0.01,-1.0),Vector3(2.0,0.02,2.0))
		bounds=aabb if selected.is_empty() else bounds.merge(aabb)
		selected.append(m)
		transforms.append(t)
	for old:MeshInstance3D in suppressed:
		if is_instance_valid(old) and not selected.has(old) and old.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			old.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if selected.is_empty():
		suppressed.clear()
		last_count=0
		hide()
		return
	init_batch()
	var buf:=PackedFloat32Array(); buf.resize(CAPACITY*12)
	for i:int in range(transforms.size()):
		var t:=transforms[i]
		var k:=i*12
		buf[k]=t.basis.x.x; buf[k+1]=t.basis.y.x; buf[k+2]=t.basis.z.x; buf[k+3]=t.origin.x
		buf[k+4]=t.basis.x.y; buf[k+5]=t.basis.y.y; buf[k+6]=t.basis.z.y; buf[k+7]=t.origin.y
		buf[k+8]=t.basis.x.z; buf[k+9]=t.basis.y.z; buf[k+10]=t.basis.z.z; buf[k+11]=t.origin.z
	if last_count==0 or buf!=last_buffer:
		multimesh.buffer=buf
		last_buffer=buf
		uploads+=1
		upload_bytes+=CAPACITY*48
	if bounds!=multimesh.custom_aabb: multimesh.custom_aabb=bounds
	if last_count!=selected.size(): multimesh.visible_instance_count=selected.size()
	var opacity:=0.18+0.28*daylight(clock)
	if opacity!=last_opacity:
		material.set_shader_parameter("opacity",opacity)
		last_opacity=opacity
	for m:MeshInstance3D in selected:
		if m.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	suppressed=selected
	last_count=selected.size()
	show()
