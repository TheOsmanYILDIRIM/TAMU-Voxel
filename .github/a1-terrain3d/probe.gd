extends Node3D
const Source = preload("res://voxel3d/a2_terrain_sampler.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
var STEP: float = 0.5
var N: int = 256
var pages: Dictionary = {}
var terrain: Terrain3D
var cam: Camera3D
var focus: Node3D
var failures: int = 0
var output: String
var ci: bool
var report: Dictionary = {}

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error("A1_FAIL " + reason)

func page_for(p: Vector2i) -> Source:
	var key := Vector2i(floori(float(p.x+160)/320.0),floori(float(p.y+160)/320.0))
	if not pages.has(key):
		var page := Source.new()
		page.configure(20261205,false,{},false,key)
		pages[key]=page
	return pages[key]

func grid_height(p: Vector2i, smooth: bool) -> float:
	var page := page_for(p)
	var local := page.local_cell(p)
	return page.smooth_height_m(local) if smooth else page.height_at(local)*0.2

func source_height(x: float, z: float) -> float:
	# Interpolate the actual prequantization samples at their cell centres.
	var g := Vector2(x,z)/0.2-Vector2.ONE*0.5
	var a := Vector2i(floori(g.x),floori(g.y))
	var t := g-Vector2(a)
	return lerpf(lerpf(grid_height(a,true),grid_height(a+Vector2i.RIGHT,true),t.x),lerpf(grid_height(a+Vector2i.DOWN,true),grid_height(a+Vector2i.ONE,true),t.x),t.y)

func source_color(x: float,z: float) -> Color:
	var p := Vector2i(floori(x/0.2),floori(z/0.2))
	var page := page_for(p)
	var local := page.local_cell(p)
	var c: Color = Rules.COLORS[page.surface_type(local,page.height_at(local))-1]
	c.a = 0.5
	return c

func texture_asset() -> Terrain3DTextureAsset:
	var a := Terrain3DTextureAsset.new()
	a.name = "Diagnostic neutral"
	var albedo := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	albedo.fill(Color(0.8, 0.8, 0.8, 0.5))
	albedo.generate_mipmaps()
	var normal := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	normal.fill(Color(0.5, 0.5, 1.0, 0.8))
	normal.generate_mipmaps()
	a.albedo_texture = ImageTexture.create_from_image(albedo)
	a.normal_texture = ImageTexture.create_from_image(normal)
	return a

func settle() -> void:
	for i: int in range(8):
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw

func view(at: Vector3, zoom: float, direction: Vector3) -> void:
	focus.position = at
	cam.size = zoom
	cam.position = at + direction
	cam.look_at(at + Vector3.UP * 0.5, Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP)) > 0.99 else Vector3.UP)
	await settle()

func capture(tag: String) -> Dictionary:
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	var holes: int = 0
	var hole_points: Array[Vector2i] = []
	var data := im.get_data()
	im.convert(Image.FORMAT_RGBA8)
	data = im.get_data()
	for i: int in range(0, data.size(), 4):
		if data[i] > 200 and data[i+1] < 40 and data[i+2] > 200:
			holes += 1
			if hole_points.size() < 32:
				hole_points.append(Vector2i((i>>2)%im.get_width(),floori(float(i>>2)/im.get_width())))
	check(holes==0,"visible coverage "+tag+" "+str(hole_points))
	if ci:
		check(im.save_png(output + "/" + tag + ".png") == OK, "capture " + tag)
	var start: int = Time.get_ticks_usec()
	var last: int = start
	var draws: float = 0.0
	var tris: float = 0.0
	var times: Array[float] = []
	while Time.get_ticks_usec() - start < 2000000:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now-last)/1000.0)
		last = now
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		tris += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	times.sort()
	var n: int = times.size()
	return {"tag":tag,"sentinel_pixels":holes,"frames":n,"fps":float(n)*1000000.0/float(last-start),"p95_ms":times[ceili(n*0.95)-1],"draws_mean":draws/n,"primitives_mean":tris/n,"static_memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"render_memory_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}

func probe(p: Vector3, expected: float, tag: String) -> void:
	var h: float = terrain.data.get_surface_height(p)
	check(is_finite(h) and absf(h-expected)<0.03, "map "+tag+" "+str(p)+" "+str(h)+" expected "+str(expected))
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 100, p.z),Vector3(p.x,-10,p.z),1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	check(not hit.is_empty(), "collision missing "+tag+" "+str(p))
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		check(absf(pos.y-expected)<0.08, "collision height "+tag+" "+str(p)+" "+str(pos.y)+" expected "+str(expected))

func seam_probes(level: float, tag: String) -> void:
	# Preserve the original exact 3x3 ray gate, then add epsilon and interiors.
	for z: float in [-0.25,0.0,0.25]:
		for x: float in [-0.25,0.0,0.25]:
			probe(Vector3(x,0,z),level,tag+" exact")
	for z: float in [-STEP*0.37,-0.001,0.0,0.001,STEP*0.61]:
		for x: float in [-STEP*0.37,-0.001,0.0,0.001,STEP*0.61]:
			probe(Vector3(x,0,z),level,tag+" epsilon")

func edit_patch(center: Vector3, mode: int, level: float) -> void:
	# Fixed physical 2m × 2m brush spanning both region borders.
	var start: int = Time.get_ticks_usec()
	var radius := roundi(1.0/STEP)
	for z: int in range(-radius,radius+1):
		for x: int in range(-radius,radius+1):
			var p := center + Vector3(x*STEP,0,z*STEP)
			var old: float = terrain.data.get_height(p)
			terrain.data.set_height(p, level if mode == 0 else old + level)
	terrain.data.calc_height_range(true)
	terrain.data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true)
	terrain.collision.update(Vector2i(2147483647,2147483647),true)
	report["edit_"+str(mode)+"_"+str(level)+"_ms"] = float(Time.get_ticks_usec()-start)/1000.0
	await settle()

func _ready() -> void:
	output = OS.get_environment("A1_OUTPUT")
	ci = not output.is_empty()
	var cm := OS.get_environment("A1_CM")
	if not cm.is_empty():
		STEP = float(cm)/100.0
	check(STEP in [0.25,0.5,1.0],"invalid spacing")
	N = roundi(128.0/STEP)
	var source_start := Time.get_ticks_usec()
	for z: int in range(-1,2):
		for x: int in range(-1,2):
			page_for(Vector2i(x*320,z*320))
	report["source_generation_ms"] = float(Time.get_ticks_usec()-source_start)/1000.0
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.MAGENTA
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#e0dfca")
	env.environment.ambient_light_energy = 0.62
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-64,-40,0)
	sun.light_color = Color("#fff0d5")
	sun.light_energy = 0.82
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 28.0
	add_child(sun)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.far = 160.0
	add_child(cam)
	cam.current = true
	focus = Node3D.new()
	add_child(focus)
	terrain = Terrain3D.new()
	terrain.free_editor_textures = false
	terrain.vertex_spacing = STEP
	terrain.region_size = roundi(N*0.5)
	var mesh_override := OS.get_environment("A1_MESH")
	terrain.mesh_size = int(mesh_override) if not mesh_override.is_empty() else 32
	terrain.mesh_lods = 4
	terrain.tessellation_level = 0
	add_child(terrain)
	terrain.set_camera(cam)
	terrain.set_clipmap_target(focus)
	terrain.material.max_regions = 128
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.material.auto_shader_enabled = false
	terrain.assets.set_texture_asset(0, texture_asset())
	terrain.collision.mode = Terrain3DCollision.FULL_GAME
	check(is_equal_approx(terrain.vertex_spacing, STEP),"spacing")
	var hmap := Image.create_empty(N,N,false,Image.FORMAT_RF)
	var cmap := Image.create_empty(N,N,false,Image.FORMAT_RGBA8)
	for z: int in range(N):
		for x: int in range(N):
			var px: float = (x-N/2)*STEP
			var pz: float = (z-N/2)*STEP
			hmap.set_pixel(x,z,Color(source_height(px,pz),0,0,1))
			cmap.set_pixel(x,z,source_color(px,pz))
	var maps: Array[Image] = [hmap,null,cmap]
	terrain.data.import_images(maps,Vector3(-64,0,-64))
	terrain.collision.build()
	var center := Vector3(0,source_height(0,0),0)
	await view(center,14.0,Vector3(34,33.8,34))
	check(terrain.data.region_locations.size()==4,"four 64m regions")
	report["version"] = Engine.get_version_info()
	report["renderer"] = RenderingServer.get_current_rendering_method()
	report["region_count"] = terrain.data.region_locations.size()
	report["spacing_m"] = terrain.vertex_spacing
	report["physics_engine"] = ProjectSettings.get_setting("physics/3d/physics_engine")
	report["mesh_size"] = terrain.mesh_size
	report["viewport_px"] = str(get_viewport().get_visible_rect().size)
	report["coverage_m"] = 128
	report["map_bytes_raw"] = N*N*12
	var mae: float = 0
	var max_err: float = 0
	var count: int = 0
	var discrete_mae: float = 0.0
	for z: int in range(-120,120):
		for x: int in range(-120,120):
			var px: float = (x+0.5)*0.2
			var pz: float = (z+0.5)*0.2
			var h: float = terrain.data.get_surface_height(Vector3(px,0,pz))
			var err: float = absf(h-source_height(px,pz))
			check(is_finite(err),"missing sample")
			mae += err
			discrete_mae += absf(h-grid_height(Vector2i(x,z),false))
			max_err = maxf(max_err,err)
			count += 1
	report["height_error"] = {"samples":count,"mae_m":mae/count,"max_m":max_err,"discrete_mae_m":discrete_mae/count}
	seam_probes(source_height(0,0),"seam before")
	report["before"] = await capture("before-game14")
	check(int(report["before"]["sentinel_pixels"]) == 0,"before visible coverage")
	await view(center,24.0,Vector3(34,33.8,34))
	report["before24"] = await capture("before-game24")
	check(int(report["before24"]["sentinel_pixels"]) == 0,"wide visible coverage")
	var rugged := Vector3(10,source_height(10,-8),-8)
	await view(rugged,14.0,Vector3(34,33.8,34))
	report["rugged"] = await capture("before-rugged14")
	check(int(report["rugged"]["sentinel_pixels"]) == 0,"rugged visible coverage")
	for x: float in [-0.001,0.0,0.001,10.0,10.0+STEP*0.37]:
		for z: float in [-8.0,-8.0+STEP*0.61,0.0,8.0]:
			var point := Vector3(x,0,z)
			probe(point,terrain.data.get_surface_height(point),"rugged surface collision")
	await view(center,14.0,Vector3(34,33.8,34))
	var initial: float = terrain.data.get_height(Vector3.ZERO)
	await edit_patch(Vector3.ZERO,1,-0.8)
	seam_probes(initial-0.8,"dig")
	report["dig"] = await capture("dig-game14")
	await edit_patch(Vector3.ZERO,1,1.2)
	seam_probes(initial+0.4,"fill")
	report["fill"] = await capture("fill-game14")
	await edit_patch(Vector3.ZERO,0,initial)
	seam_probes(initial,"flatten seam")
	report["after"] = await capture("after-game14")
	check(int(report["after"]["sentinel_pixels"]) == 0,"after visible coverage")
	for item: Array in [["north",Vector3(0,14,26)],["south",Vector3(0,14,-26)],["east",Vector3(26,14,0)],["west",Vector3(-26,14,0)],["top",Vector3(0,26,0)]]:
		await view(center,12.0,item[1])
		await capture("after-"+str(item[0]))
	await view(center,14.0,Vector3(34,33.8,34))
	report["failures"] = failures
	print("A1_REPORT ",JSON.stringify(report))
	if ci:
		var f := FileAccess.open(output+"/report.json",FileAccess.WRITE)
		if f == null:
			get_tree().quit(1)
			return
		f.store_string(JSON.stringify(report,"\t"))
		f.close()
		get_tree().quit(0 if failures==0 else 1)
