extends RefCounted
## GL-only event-time light-space raster + supersampled receiver lightmaps.
## Input meshes are immutable snapshots; capture must never run from frame/camera callbacks.
## Actual geometry, including the surrounding halo; alpha-cutout needs explicit source.
const VERSION: String="a3-gpu-receiver-4"
const DEPTH_RES: int=3072
const GROUND: int=642
const VOL_W: int=162
const VOL_H: int=2592
const HEIGHT_N: int=131
const CACHE_N: int=4
const MAX_BYTES: int=GROUND*GROUND*4+VOL_W*VOL_H*4+HEIGHT_N*HEIGHT_N*4
const MAX_MESHES: int=768
const DEPTH_SHADER=preload("res://voxel3d/a3_gpu_depth.gdshader")
const RESOLVE_SHADER=preload("res://voxel3d/a3_gpu_resolve.gdshader")
const INCLUDE=preload("res://voxel3d/a3_gpu_receiver.gdshaderinc")
var expected: Dictionary={}
var resident: Dictionary={}
var order: Array[Vector2i]=[]
var active: bool=false
var bakes: int=0
var uploads: int=0
var disk_hits: int=0
var dir: String="user://a3_gpu_receiver_4"

static func daylight(t: float) -> float: return 0.625-0.375*cos(t*TAU)
static func sun_basis(t: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(-38.0-daylight(t)*28.0),deg_to_rad(-40.0),0.0))
static func halo_required(ymin: float,ymax: float) -> float:
	var d: Vector3=sun_basis(0.0).z
	return ceil((ymax-ymin)*Vector2(d.x,d.z).length()/d.y)+1.0
static func key(seed: int,generator: String,page: Vector2i,static_rev: Dictionary,edit_rev: Dictionary) -> String:
	return JSON.stringify([VERSION,seed,generator,page.x,page.y,static_rev,edit_rev], "", true).sha256_text()
static func digest(data: PackedByteArray) -> String:
	var h: HashingContext=HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish().hex_encode()

func invalidate(page: Vector2i) -> void:
	expected.erase(page)
	resident.erase(page)
	order.erase(page)
func park(page: Vector2i) -> void: expected.erase(page)
func get_ready(page: Vector2i,k: String) -> Dictionary:
	if expected.get(page,"")!=k or not resident.has(page) or resident[page].key!=k:return {}
	return resident[page]
func publish(page: Vector2i,k: String,row: Dictionary) -> bool:
	if expected.get(page,"")!=k:return false
	var g: PackedByteArray=row.g
	var v: PackedByteArray=row.v
	var h: PackedByteArray=row.h
	if g.size()!=GROUND*GROUND*4 or v.size()!=VOL_W*VOL_H*4 or h.size()!=HEIGHT_N*HEIGHT_N*4:return false
	resident[page]={"key":k,"ground":ImageTexture.create_from_image(Image.create_from_data(GROUND,GROUND,false,Image.FORMAT_RGBA8,g)),"volume":ImageTexture.create_from_image(Image.create_from_data(VOL_W,VOL_H,false,Image.FORMAT_RGBA8,v)),"heights":ImageTexture.create_from_image(Image.create_from_data(HEIGHT_N,HEIGHT_N,false,Image.FORMAT_RF,h))}
	order.erase(page);order.append(page)
	while order.size()>CACHE_N: resident.erase(order.pop_front())
	uploads+=1
	return true
func disk_read(k: String) -> Dictionary:
	if not k.is_valid_hex_number() or k.length()!=64:return {}
	var path: String=dir+"/"+k+".bin"
	if not FileAccess.file_exists(path):return {}
	var f: FileAccess=FileAccess.open(path,FileAccess.READ)
	if f==null or f.get_length()>MAX_BYTES+4096:return {}
	var record: Variant=f.get_var(false)
	if not record is Dictionary:return {}
	if record.get("key")!=k or record.get("version")!=VERSION:return {}
	for item: String in ["g","v","h"]:
		if not record.get(item) is PackedByteArray or digest(record[item])!=record.get(item+"_sha"):return {}
	if record.g.size()!=GROUND*GROUND*4 or record.v.size()!=VOL_W*VOL_H*4 or record.h.size()!=HEIGHT_N*HEIGHT_N*4:return {}
	return record
func disk_write(k: String,row: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir)!=OK:return false
	var path: String=dir+"/"+k+".bin"
	var tmp: String=path+".tmp"
	var f: FileAccess=FileAccess.open(tmp,FileAccess.WRITE)
	if f==null:return false
	var record: Dictionary={"version":VERSION,"key":k}
	for item: String in ["g","v","h"]:
		record[item]=row[item]
		record[item+"_sha"]=digest(row[item])
	f.store_var(record,false);f.flush();f.close()
	if DirAccess.rename_absolute(tmp,path)!=OK:return false
	var files: Array[String]=[]
	for name: String in DirAccess.get_files_at(dir):
		if name.length()==68 and name.ends_with(".bin") and name.left(64).is_valid_hex_number():files.append(name)
	files.sort_custom(func(a: String,b: String)->bool:return FileAccess.get_modified_time(dir+"/"+a)<FileAccess.get_modified_time(dir+"/"+b))
	while files.size()>CACHE_N:
		var old: String=files.pop_front()
		if old==k+".bin" and not files.is_empty():old=files.pop_front();files.append(k+".bin")
		DirAccess.remove_absolute(dir+"/"+old)
	return true

static func depth_material(source: Material,explicit: Dictionary) -> ShaderMaterial:
	var mat: ShaderMaterial=ShaderMaterial.new()
	mat.shader=DEPTH_SHADER
	if not explicit.is_empty():
		if not explicit.get("texture") is Texture2D:return null
		mat.set_shader_parameter("cutout",true)
		mat.set_shader_parameter("cutout_tex",explicit.texture)
		mat.set_shader_parameter("cutoff",float(explicit.get("cutoff",0.5)))
		mat.set_shader_parameter("uv_scale",explicit.get("uv_scale",Vector2.ONE))
		mat.set_shader_parameter("uv_offset",explicit.get("uv_offset",Vector2.ZERO))
		return mat
	if source is BaseMaterial3D:
		var bm: BaseMaterial3D=source
		if bm.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			if bm.albedo_texture==null:return null
			mat.set_shader_parameter("cutout",true)
			mat.set_shader_parameter("cutout_tex",bm.albedo_texture)
			mat.set_shader_parameter("cutoff",bm.alpha_scissor_threshold)
			mat.set_shader_parameter("alpha_factor",bm.albedo_color.a)
			mat.set_shader_parameter("vertex_alpha",bm.vertex_color_use_as_albedo)
			mat.set_shader_parameter("uv_scale",Vector2(bm.uv1_scale.x,bm.uv1_scale.y))
			mat.set_shader_parameter("uv_offset",Vector2(bm.uv1_offset.x,bm.uv1_offset.y))
		elif bm.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED:return null
	# ShaderMaterial sources must be explicitly certified opaque by caller.
	return mat

static func viewport(parent: Node,size: Vector2i) -> SubViewport:
	var vp: SubViewport=SubViewport.new()
	vp.size=size
	vp.own_world_3d=true
	vp.transparent_bg=false
	vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
	parent.add_child(vp)
	return vp
static func one_shot(vp: SubViewport) -> Image:
	vp.render_target_update_mode=SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var im: Image=vp.get_texture().get_image()
	im.convert(Image.FORMAT_RGBA8)
	return im
static func resolve(parent: Node,depth: Texture2D,pose: Transform3D,h: ImageTexture,page_min: Vector2,res: int,layers: int) -> PackedByteArray:
	var pitch: int=res+2
	var vp: SubViewport=viewport(parent,Vector2i(pitch,pitch*layers))
	vp.transparent_bg=true
	var rect: ColorRect=ColorRect.new()
	rect.size=Vector2(vp.size)
	var mat: ShaderMaterial=ShaderMaterial.new()
	mat.shader=RESOLVE_SHADER
	rect.material=mat
	vp.add_child(rect)
	mat.set_shader_parameter("hmap",h)
	mat.set_shader_parameter("page_min",page_min)
	mat.set_shader_parameter("res",res)
	mat.set_shader_parameter("layers",layers)
	mat.set_shader_parameter("receiver_step",64.0/float(res))
	mat.set_shader_parameter("d0",depth)
	mat.set_shader_parameter("pos0",pose.origin)
	mat.set_shader_parameter("right0",pose.basis.x)
	mat.set_shader_parameter("up0",pose.basis.y)
	mat.set_shader_parameter("back0",pose.basis.z)
	var im: Image=await one_shot(vp)
	var bytes: PackedByteArray=im.get_data()
	vp.free()
	# Keep only one channel; alpha sentinel detects an unexecuted resolve.
	var channel: PackedByteArray=PackedByteArray()
	channel.resize(bytes.size()/4)
	for i: int in range(channel.size()):
		if absi(int(bytes[i*4+3])-128)>1:return PackedByteArray()
		channel[i]=bytes[i*4]
	return channel

static func light_pose(center: Vector3,basis: Basis) -> Transform3D:
	# Canonical light-space texel grid and depth quantization origin.
	var q: Vector3=basis.inverse()*(center+basis.z*110.0)
	var pitch: float=128.0/float(DEPTH_RES)
	var depth_pitch: float=256.0/65535.0
	q.x=roundf(q.x/pitch)*pitch
	q.y=roundf(q.y/pitch)*pitch
	q.z=roundf(q.z/depth_pitch)*depth_pitch
	return Transform3D(basis,basis*q)

static func covered(pose: Transform3D,page_min: Vector2,ymin: float,ymax: float,receiver_max: float) -> bool:
	# Rays from every receiver XZ corner (including resolve gutter) to the
	# highest potential caster preserve projected XY. Check both depth ends.
	var inv: Transform3D=pose.affine_inverse()
	var sun: Vector3=pose.basis.z
	for x: float in [-0.4,64.4]:
		for z: float in [-0.4,64.4]:
			for y: float in [ymin,receiver_max]:
				var p: Vector3=Vector3(page_min.x+x,y,page_min.y+z)
				var q: Vector3=inv*p
				var end: Vector3=inv*(p+sun*maxf(0.0,(ymax-y)/sun.y))
				if absf(q.x)>63.9 or absf(q.y)>63.9 or -q.z>255.9 or -end.z<0.1:return false
	return true

## Exact 131² corner heights cover the 64m page plus 0.5m gutter.
## Source nodes must be in canonical coordinates and immutable until returned.
func request(parent: Node,page: Vector2i,k: String,page_min: Vector2,grid: PackedFloat32Array,sources: Array[MeshInstance3D],ymin: float,ymax: float,halo: float,opaque_shaders: Array[Shader],alpha: Dictionary={}) -> Dictionary:
	if k.length()!=64 or not k.is_valid_hex_number() or grid.size()!=HEIGHT_N*HEIGHT_N or sources.is_empty() or sources.size()>MAX_MESHES or halo<halo_required(ymin,ymax) or halo>64.0 or ymax-ymin>40.0:return {"error":"snapshot bounds/halo"}
	if not expected.has(page) and expected.size()>=25:return {"error":"page budget"}
	expected[page]=k
	if not get_ready(page,k).is_empty():return {"hit":"ram"}
	if active:return {"error":"busy"}
	active=true
	var started: int=Time.get_ticks_usec()
	var cached: Dictionary=disk_read(k)
	if not cached.is_empty():
		var ok: bool=publish(page,k,cached)
		active=false
		if ok:disk_hits+=1
		return {"hit":"disk","ok":ok,"io_ms":float(Time.get_ticks_usec()-started)/1000.0}
	var vp: SubViewport=viewport(parent,Vector2i(DEPTH_RES,DEPTH_RES))
	var env: WorldEnvironment=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color.WHITE
	vp.add_child(env)
	var cam: Camera3D=Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=128.0;cam.near=0.05;cam.far=256.0
	vp.add_child(cam);cam.current=true
	var triangle_count: int=0
	for source: MeshInstance3D in sources:
		if not is_instance_valid(source) or source.mesh==null:vp.free();active=false;return {"error":"invalid caster"}
		var n: MeshInstance3D=MeshInstance3D.new()
		n.mesh=source.mesh
		vp.add_child(n);n.global_transform=source.global_transform
		triangle_count+=int(source.mesh.get_faces().size()/3)
		for s: int in range(source.mesh.get_surface_count()):
			var m: Material=source.get_active_material(s)
			var a: Dictionary=alpha.get([source.get_instance_id(),s],{})
			if m is ShaderMaterial and not opaque_shaders.has(m.shader) and a.is_empty():vp.free();active=false;return {"error":"uncertified shader caster"}
			var dm: ShaderMaterial=depth_material(m,a)
			if dm==null:vp.free();active=false;return {"error":"unsupported alpha caster"}
			n.set_surface_override_material(s,dm)
	var h: PackedByteArray=grid.to_byte_array()
	var height_tex: ImageTexture=ImageTexture.create_from_image(Image.create_from_data(HEIGHT_N,HEIGHT_N,false,Image.FORMAT_RF,h))
	var g: PackedByteArray=PackedByteArray()
	var v: PackedByteArray=PackedByteArray()
	g.resize(GROUND*GROUND*4)
	v.resize(VOL_W*VOL_H*4)
	var center: Vector3=Vector3(page_min.x+32.0,(ymin+ymax)*0.5,page_min.y+32.0)
	var receiver_max: float=-INF
	for height: float in grid:
		if not is_finite(height) or height<ymin-0.01 or height>ymax+0.01:
			vp.free();active=false;return {"error":"receiver height bounds"}
		receiver_max=maxf(receiver_max,height+7.5)
	for hour: int in range(3):
		var pose: Transform3D=light_pose(center,sun_basis(float(hour)/4.0))
		if not covered(pose,page_min,ymin,ymax,receiver_max):
			vp.free();active=false;return {"error":"light frustum coverage"}
		cam.global_transform=pose
		# One GPU depth target is reused; resolve before the next raster.
		vp.render_target_update_mode=SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var depth: Texture2D=vp.get_texture()
		var cg: PackedByteArray=await resolve(parent,depth,pose,height_tex,page_min,640,1)
		var cv: PackedByteArray=await resolve(parent,depth,pose,height_tex,page_min,160,16)
		if cg.size()!=GROUND*GROUND or cv.size()!=VOL_W*VOL_H:
			vp.free();active=false;return {"error":"receiver resolve failed"}
		for i: int in range(cg.size()):
			g[i*4+hour]=cg[i]
			if hour==1:g[i*4+3]=cg[i]
		for i: int in range(cv.size()):
			v[i*4+hour]=cv[i]
			if hour==1:v[i*4+3]=cv[i]
	vp.free()
	bakes+=1
	if g.size()!=GROUND*GROUND*4 or v.size()!=VOL_W*VOL_H*4:
		active=false
		return {"error":"receiver resolve failed"}
	var row: Dictionary={"g":g,"v":v,"h":h}
	if expected.get(page,"")!=k:active=false;return {"error":"stale"}
	var ok: bool=publish(page,k,row)
	var stored: bool=ok and disk_write(k,row)
	active=false
	return {"ok":ok,"disk":stored,"bake_ms":float(Time.get_ticks_usec()-started)/1000.0,"triangles":triangle_count,"bytes":MAX_BYTES,"ground_bytes":GROUND*GROUND*4,"volume_bytes":VOL_W*VOL_H*4,"depth_color_target_bytes":DEPTH_RES*DEPTH_RES*4}

static func adapt_shader(source: Shader,terrain: bool) -> Shader:
	var code: String=source.code
	if code.contains("void light("):return null
	var inc: String=INCLUDE.code
	var idx: int=code.find("void vertex()")
	if idx<0:
		idx=code.find("void fragment()")
		code=code.insert(idx,"void vertex(){a3_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}\n")
	else:
		var brace: int=code.find("{",idx)
		code=code.insert(brace+1,"a3_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;")
	idx=code.find("void vertex()")
	code=code.insert(idx,inc+"\n")
	idx=code.find("{",code.find("void fragment()"))
	code=code.insert(idx+1,"a3_visibility=a3_sample(a3_world+vec3(a3_rebase.x,0.0,a3_rebase.y));")
	var out: Shader=Shader.new();out.code=code
	return out

static func bind(mat: ShaderMaterial,row: Dictionary,page_min: Vector2,clock: float,terrain: bool,rebase: Vector2=Vector2.ZERO) -> void:
	mat.set_shader_parameter("a3_ready",not row.is_empty())
	mat.set_shader_parameter("a3_page_min",page_min)
	mat.set_shader_parameter("a3_clock",clock)
	mat.set_shader_parameter("a3_terrain_receiver",terrain)
	mat.set_shader_parameter("a3_rebase",rebase)
	if row.is_empty():return
	mat.set_shader_parameter("a3_ground",row.ground)
	mat.set_shader_parameter("a3_volume",row.volume)
	mat.set_shader_parameter("a3_heights",row.heights)
