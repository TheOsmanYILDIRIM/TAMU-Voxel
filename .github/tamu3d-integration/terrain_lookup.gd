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
var scale_shader: Shader
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+label)
func digest(bytes: PackedByteArray) -> String:
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty(): check(ctx.update(bytes)==OK,"hash nonempty payload")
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
		if runtime.surface.active.has(key) and not runtime.surface.fixed_trial:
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
func timed(tag: String) -> void:
	for i: int in range(8): await RenderingServer.frame_post_draw
	var times: Array[float]=[]
	var tris: Array[float]=[]
	var draws: Array[float]=[]
	for i: int in range(30):
		var began:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		times.append(float(Time.get_ticks_usec()-began)/1000.0)
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	times.sort(); tris.sort(); draws.sort()
	rows[tag]={"p50":times[15],"p95":times[28],"tri_p50":tris[15],"draw_p50":draws[15],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC)}
	
func wait_lookup(on: bool) -> void:
	var limit:=Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<limit:
		var stats: Dictionary=runtime.surface.statistics()
		if int(stats.lookup_ready_pages)==(runtime.surface.active.size() if on else 0) and int(stats.lookup_pending_pages)==0: return
		await process_frame
	check(false,"lookup readiness "+str(on))

func compare_images(a: Image,b: Image,label: String) -> void:
	check(a.get_size()==b.get_size(),"matched dimensions "+label)
	var aa:=a.get_data()
	var bb:=b.get_data()
	var stride:=4 if a.get_format()==Image.FORMAT_RGBA8 else 3
	var changed:=0
	var sum:=0
	var peak:=0
	var count:=0
	for i: int in range(0,mini(aa.size(),bb.size()),stride):
		var mx:=0
		for j: int in range(3):
			var d:=absi(int(aa[i+j])-int(bb[i+j]))
			mx=maxi(mx,d)
			sum+=d
		changed+=int(mx>2)
		peak=maxi(peak,mx)
		count+=1
	rows[label]={"pixels":count,"over2":changed,"max":peak,"mean_rgb":float(sum)/float(maxi(1,count*3))}
	# This is an opt-in candidate, not exact visual acceptance. A major
	# mismatch must fail the proof rather than disappear behind a fallback.
	check(float(sum)/float(maxi(1,count*3))<3.0 and float(changed)/float(maxi(1,count))<0.30,"bounded candidate visual error "+label)

func shot(tag: String) -> Image:
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	im.convert(Image.FORMAT_RGB8)
	check(im.save_png(out+"/"+tag+".png")==OK,"capture "+tag)
	return im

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
	runtime.fixed_surface_trial=true
	runtime.configure(SEED,false,false,RIDGE)
	runtime.set_frame(RIDGE,Vector3.ZERO,38,40,cam,false)
	# Generate exactly the real 2 pages and their cardinal/NW halos, not a whole game.
	var needed: Dictionary={}
	for k: Vector2i in [RIDGE,EAST]:
		for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1),Vector2i.ONE,Vector2i(-1,1),Vector2i(1,-1)]: needed[k+d]=true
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
	check(runtime.surface.active.has(RIDGE) and runtime.surface.active.has(EAST) and runtime.errors.is_empty(),"two fixed pages settled")
	if failures>0:
		quit(1)
		return
	base={"maps":data_snapshot(),"samples":sample_points()}
	check(runtime.surface.fixed_trial and runtime.surface.terrain==null,"fixed route")
	check(not runtime.surface.fixed_lookup_requested,"default unchanged")
	var original_tiles: int=runtime.surface.counters.fixed_tiles_built
	var views: Dictionary={}
	for mode: bool in [false,true]:
		check(runtime.surface.set_fixed_lookup(mode),"lookup toggle")
		await wait_lookup(mode)
		if mode:
			for row: Dictionary in runtime.surface.fixed_pages.values():
				check(row.mat.shader==runtime.surface.fixed_lookup_shader and row.lookup_viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"actual lookup bound, bake disabled")
			rows["cold_lookup"]=runtime.surface.statistics()
		var tag: String="lookup" if mode else "original"
		# Exclude dynamic water from static terrain pixel comparison, not from timed render.
		for zoom: float in [14.0,24.0]:
			for yaw: int in range(5):
				var direction:=Vector3.UP*60 if yaw==4 else Vector3(17,17.4,17).rotated(Vector3.UP,float(yaw)*PI*0.5)
				await frame_at(RIDGE,center,center,direction,zoom)
				for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
				var key:=str(int(zoom))+"-"+str(yaw)
				var im:=await shot(tag+"-"+key)
				if mode: compare_images(views[key],im,"visual-"+key)
				else: views[key]=im
		# Timed A/B uses actual dynamic water, unchanged direct light/shadows.
		for node: Node3D in runtime.surface.water_nodes.values(): node.show()
		await frame_at(RIDGE,center,center,Vector3(17,17.4,17),24.0)
		await timed(tag+"-lit")
		await snap(tag+"-water")
		sun.shadow_enabled=false
		await timed(tag+"-no-shadow")
		sun.shadow_enabled=true
		for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
		await timed(tag+"-dry")
		for node: Node3D in runtime.surface.water_nodes.values(): node.show()
	# Actual page mask geometry, rebase, edit/restore, no cache rebuild.
	check(int(runtime.surface.counters.fixed_tiles_built)==original_tiles,"no geometry change on lookup activation")
	var builds: int=runtime.surface.counters.lookup_builds
	var seam:=world_offset(RIDGE)+Vector3(32.0,center.y,0)
	for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
	await frame_at(RIDGE,seam,seam,Vector3.UP*60,24)
	var before:=await shot("lookup-seam")
	await frame_at(EAST,seam,seam,Vector3.UP*60,24)
	var after:=await shot("lookup-seam-rebase")
	compare_images(before,after,"rebase")
	record("rebase-facts")
	await frame_at(RIDGE,center,center,Vector3.UP*60,24)
	for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
	var original:=await shot("lookup-before-edit")
	var nav:=RIDGE*80+Vector2i(4,4)
	check(runtime.apply_patch(nav,1),"edit")
	await snap("lookup-edit")
	check(runtime.apply_patch(nav,-1),"restore")
	for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
	var restored:=await shot("lookup-restored")
	compare_images(original,restored,"restore")
	record("restore-facts")
	check(int(runtime.surface.counters.lookup_builds)==builds,"no lookup rebuild after rebase/edit")
	runtime.set_page_visible(EAST,false)
	check(not runtime.surface.fixed_pages.has(EAST),"park releases lookup")
	runtime.set_page_visible(EAST,true)
	await wait_lookup(true)
	record("resume-facts")
	await snap("lookup-resume")
	check(runtime.surface.set_fixed_lookup(false),"rollback")
	await wait_lookup(false)
	check(int(runtime.surface.statistics().lookup_color_payload_bytes)==0,"lookup released")
	for node: Node3D in runtime.surface.water_nodes.values(): node.hide()
	var rolled:=await shot("original-return")
	compare_images(views["24-4"],rolled,"rollback")
	await timed("original-return-dry")
	var file:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"failures":failures,"base":base,"observations":rows,"runtime":runtime.statistics(),"renderer":RenderingServer.get_current_rendering_method()}))
	print("TAMU_MOTION_FAILURES=",failures)
	stage.free()
	quit(0 if failures==0 else 1)
