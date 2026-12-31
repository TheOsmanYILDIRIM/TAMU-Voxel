extends SceneTree
const Runtime=preload("res://voxel3d/tamu3d_runtime.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const SEED=20261205
const RIDGE=Vector2i(-2,6)
const EAST=Vector2i(-1,6)
const DETAILS=["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]
class FactsPage extends Node3D:
	var sector: Vector2i
	var generator: Source
	var heights: Dictionary={}
var stage: Node3D
var cam: Camera3D
var runtime: Runtime
var out: String
var failures:=0
var rows: Dictionary={}
var facts: Dictionary={}
var base: Dictionary={}
var debug_shader: Shader
var ordinary_shader: Shader
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+label)
func digest(bytes: PackedByteArray) -> String:
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
func world_offset(k: Vector2i) -> Vector3:
	return Vector3(k.x*64.0,0,k.y*64.0)
func frame_at(origin: Vector2i, at: Vector3, view: Vector3, direction: Vector3, zoom: float) -> void:
	cam.size=zoom
	var local:=view-world_offset(origin)
	cam.position=local+direction
	cam.look_at(local,Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP))>0.99 else Vector3.UP)
	runtime.set_frame(origin,at-world_offset(origin),38.0,40.0,cam,false)
	for i: int in range(6): await process_frame
func set_shader(shader: Shader, mode: int=0) -> void:
	var mat: Object=runtime.surface.terrain.get("material")
	mat.set("shader_override",shader)
	for name: String in DETAILS: mat.call("set_shader_param",name,load("res://voxel3d/"+name+".png"))
	mat.call("set_shader_param","terrain_v4",true)
	mat.call("set_shader_param","diagnostic_simple",false)
	mat.call("set_shader_param","grass_detail_strength",1.0)
	mat.call("set_shader_param","grass_tile_metres",2.0)
	runtime.surface._refresh_materials()
	if shader==debug_shader: mat.call("set_shader_param","a1_probe_mode",mode)
	for node: Node3D in runtime.surface.water_nodes.values(): node.visible=shader==ordinary_shader
	for i: int in range(4): await process_frame
func snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	check(im.save_png(out+"/"+tag+".png")==OK,"capture "+tag)
func data_snapshot() -> Dictionary:
	var result: Dictionary={}
	for key: Vector2i in [RIDGE,EAST]:
		var src: Source=facts[key]
		var page: Dictionary=runtime.surface.pages[key]
		var bytes:=PackedByteArray()
		for buf: PackedFloat32Array in page.region_heights: bytes.append_array(buf.to_byte_array())
		var native_bytes:=PackedByteArray()
		if runtime.surface.active.has(key):
			var native: Dictionary=runtime.surface.terrain.get("data").call("get_regions_all")
			var loc: Vector2i=(key-runtime.surface.origin_sector)*2-Vector2i.ONE
			for z: int in range(2):
				for x: int in range(2):
					var region: Object=native.get(loc+Vector2i(x,z))
					check(region!=null,"native region exists")
					if region!=null:
						var im: Image=region.get("height_map")
						native_bytes.append_array(im.get_data())
		var row: Dictionary={"base":digest(src.base_levels),"raw":digest(src.raw_levels_m.to_byte_array()),"ids":digest(src.land_types),"render_ids":digest(page.ids),"region_buffers":digest(bytes),"native_maps":digest(native_bytes)}
		if not native_bytes.is_empty(): check(bytes==native_bytes,"native uploaded height bytes "+str(key))
		result[str(key)]=row
	return result
func sample_points() -> Array:
	var out_rows: Array=[]
	for x: float in [-12.25,-4.25,0.25,4.25,12.25,30.75,31.75,32.25,33.25,40.25]:
		var point:=world_offset(RIDGE)+Vector3(x,0,0.25)
		var key:=RIDGE if x<32.0 else EAST
		var p:=Vector2i(floori((point.x-key.x*64.0)/0.2),floori((point.z-key.y*64.0)/0.2))
		var src: Source=facts[key]
		var level:=src.base_height(p)
		var h:=runtime.render_height(point)
		check(is_finite(h),"native sample finite "+str(x))
		out_rows.append({"point":str(point),"raw":src.raw_height_m(p),"gameplay":level*0.2,"id":src.surface_type(p,level),"native_data_height":h})
	return out_rows
func record(tag: String) -> void:
	var f:=data_snapshot()
	var samples:=sample_points()
	rows[tag]={"maps":f,"samples":samples,"origin":str(runtime.origin),"anchor":str(runtime.anchor),"focus":str(runtime.surface.focus.position),"camera":str(cam.position),"stats":runtime.surface.statistics()}
	check(f==base.maps and samples==base.samples,"fixed facts and native heights "+tag)
func run() -> void:
	out=OS.get_environment("MOTION_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	stage=Node3D.new()
	root.add_child(stage)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(1,0,1)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	sun.shadow_enabled=true
	sun.directional_shadow_max_distance=28.0
	stage.add_child(sun)
	cam=Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.current=true
	stage.add_child(cam)
	runtime=Runtime.new()
	stage.add_child(runtime)
	runtime.configure(SEED,false,false,RIDGE)
	runtime.set_frame(RIDGE,Vector3.ZERO,38,40,cam,false)
	# Generate exactly the real 2 pages and their cardinal/NW halos, not a whole game.
	var needed: Dictionary={}
	for k: Vector2i in [RIDGE,EAST]:
		for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1)]: needed[k+d]=true
	for k: Vector2i in needed:
		var src:=Source.new()
		check(src.configure_cached(SEED,false,{},false,k,runtime.cache,runtime.cache.epoch()),"immutable facts "+str(k))
		facts[k]=src
	for k: Vector2i in [RIDGE,EAST]:
		var page:=FactsPage.new()
		page.sector=k
		page.generator=facts[k]
		stage.add_child(page)
		runtime.register_page(page)
	var center:=world_offset(RIDGE)+Vector3(0,float(facts[RIDGE].base_height(Vector2i.ZERO))*0.2,0)
	cam.position=center-world_offset(RIDGE)+Vector3.UP*60
	cam.look_at(center-world_offset(RIDGE),Vector3.FORWARD)
	runtime.set_frame(RIDGE,center-world_offset(RIDGE),38,40,cam,true)
	var deadline:=Time.get_ticks_msec()+120000
	while Time.get_ticks_msec()<deadline:
		if runtime.surface.active.has(RIDGE) and runtime.surface.active.has(EAST) and runtime.worker==null and runtime.pending_surface.is_empty() and runtime.surface.queue.is_empty(): break
		await process_frame
	check(runtime.surface.active.has(RIDGE) and runtime.surface.active.has(EAST) and runtime.errors.is_empty(),"two native pages settled")
	if failures>0:
		quit(1)
		return
	base={"maps":data_snapshot(),"samples":sample_points()}
	ordinary_shader=load("res://voxel3d/tamu3d_surface.gdshader")
	var code:=ordinary_shader.code
	check(code.contains("ROUGHNESS=1.0;") and code.contains("render_mode blend_mix"),"exact shader instrumentation anchors")
	# Only the diagnostic output changes. The actual vertex/morph and UV logic are unchanged.
	code=code.replace("render_mode blend_mix","render_mode unshaded,blend_mix")
	code=code.replace("uniform bool terrain_v4=false;","uniform int a1_probe_mode=0;\nuniform bool terrain_v4=false;")
	code=code.replace("ROUGHNESS=1.0;","ROUGHNESS=1.0;\n if(a1_probe_mode==1){ float q=floor(v_vertex.y*1000.0+0.5); ALBEDO=vec3(floor(q/256.0),mod(q,256.0),0.0)/255.0; } else if(a1_probe_mode==2){ ALBEDO=world_normal*0.5+0.5; } else if(a1_probe_mode==3){ ALBEDO=vec3(terrain_id/255.0,0.0,0.0); }")
	debug_shader=Shader.new()
	debug_shader.code=code
	# Matched real land view: four yaw plus top at both zooms.
	await set_shader(ordinary_shader)
	for zoom: float in [14.0,24.0]:
		for yaw: int in range(4):
			await frame_at(RIDGE,center,center,Vector3(17,17.4,17).rotated(Vector3.UP,float(yaw)*PI*0.5),zoom)
			await snap("land-"+str(int(zoom))+"-yaw"+str(yaw))
		await frame_at(RIDGE,center,center,Vector3.UP*60,zoom)
		await snap("land-"+str(int(zoom))+"-top")
	# A fixed observer isolates actual GPU surface changes from changing perspective.
	for mode: int in [1,2,3]:
		await set_shader(debug_shader,mode)
		for row: Array in [["start",0.0],["subcell",0.25],["two",2.0],["lod12",12.0],["lod24",24.0],["return",0.0]]:
			var at:=center+Vector3(float(row[1]),0,0)
			await frame_at(RIDGE,at,center,Vector3.UP*60,24.0)
			await snap("probe-"+str(mode)+"-"+str(row[0]))
			if mode==1: record(str(row[0]))
	# Real camera moves with stream focus, then returns; no diagnostic output.
	await set_shader(ordinary_shader)
	for x: float in [0.0,0.25,2.0,6.0,12.0,24.0,0.0]:
		var at:=center+Vector3(x,0,0)
		at.y=runtime.render_height(at)
		await frame_at(RIDGE,at,at,Vector3(17,17.4,17),24.0)
		await snap("move-"+str(x)+"-"+str(rows.size()))
		rows["move-"+str(rows.size())]={"x":x,"y":at.y}
	# Same physical seam observer and anchor, only coordinate origin changes.
	var seam:=world_offset(RIDGE)+Vector3(32.0,center.y,0.0)
	for mode: int in [0,1,2,3]:
		await frame_at(RIDGE,seam,seam,Vector3.UP*60,24.0)
		await set_shader(ordinary_shader if mode==0 else debug_shader,mode)
		await snap("seam-"+str(mode)+"-before")
		await frame_at(EAST,seam,seam,Vector3.UP*60,24.0)
		await set_shader(ordinary_shader if mode==0 else debug_shader,mode)
		await snap("seam-"+str(mode)+"-rebased")
		record("rebase-"+str(mode))
	# Preserve exact resident buffers across actual backend park/resume.
	await frame_at(RIDGE,center,center,Vector3.UP*60,24.0)
	await set_shader(ordinary_shader)
	await snap("park-before")
	runtime.set_page_visible(EAST,false)
	for i: int in range(6): await process_frame
	check(not runtime.surface.active.has(EAST),"east parked")
	await snap("park-east")
	runtime.set_page_visible(EAST,true)
	for i: int in range(6): await process_frame
	check(runtime.surface.active.has(EAST),"east resumed")
	record("resumed")
	await snap("park-resumed")
	# Existing accepted edit delta only; verify exact restoration, not a changed save.
	var nav:=RIDGE*80+Vector2i(4,4)
	check(runtime.apply_patch(nav,1),"existing patch apply")
	for i: int in range(6): await process_frame
	await snap("edit")
	check(runtime.apply_patch(nav,-1),"existing patch restore")
	for i: int in range(6): await process_frame
	record("edit-restored")
	await snap("edit-restored")
	var f:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"failures":failures,"base":base,"observations":rows,"runtime":runtime.statistics()}))
	print("TAMU_MOTION_FAILURES=",failures)
	stage.free()
	quit(0 if failures==0 else 1)
