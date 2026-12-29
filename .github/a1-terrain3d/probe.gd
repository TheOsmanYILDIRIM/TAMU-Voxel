extends Node3D
const Source = preload("res://voxel3d/height_source.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const STEP: float = 0.25
const N: int = 256
var terrain: Terrain3D
var cam: Camera3D
var focus: Node3D
var source := Source.new()
var failures: int = 0
var output: String
var ci: bool
var report: Dictionary = {}

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error("A1_FAIL " + reason)

func source_height(x: float, z: float) -> float:
	var p := Vector2i(clampi(floori(x / 0.2), -160, 159), clampi(floori(z / 0.2), -160, 159))
	return float(source.height_at(p)) * 0.2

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
	var data := im.get_data()
	im.convert(Image.FORMAT_RGBA8)
	data = im.get_data()
	for i: int in range(0, data.size(), 4):
		if data[i] > 200 and data[i+1] < 40 and data[i+2] > 200:
			holes += 1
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
	var h: float = terrain.data.get_height(p)
	check(is_finite(h) and absf(h-expected)<0.03, "map "+tag+" "+str(h)+" expected "+str(expected))
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 100, p.z),Vector3(p.x,-10,p.z),1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	check(not hit.is_empty(), "collision missing "+tag)
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		check(absf(pos.y-expected)<0.08, "collision height "+tag+" "+str(pos.y)+" expected "+str(expected))

func edit_patch(center: Vector3, mode: int, level: float) -> void:
	# One 0.8m navigation-cell-sized brush spanning both region borders.
	var start: int = Time.get_ticks_usec()
	for z: int in range(-2,3):
		for x: int in range(-2,3):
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
	source.configure(20261205,false,{})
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
	terrain.region_size = Terrain3D.SIZE_128
	terrain.mesh_size = 32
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
			var p := Vector2i(clampi(floori(px/0.2),-160,159),clampi(floori(pz/0.2),-160,159))
			var h: int = source.height_at(p)
			hmap.set_pixel(x,z,Color(h*0.2,0,0,1))
			var id: int = source.surface_type(p,h)
			var c: Color = Rules.COLORS[id-1]
			c.a = 0.5
			cmap.set_pixel(x,z,c)
	var maps: Array[Image] = [hmap,null,cmap]
	terrain.data.import_images(maps,Vector3(-32,0,-32))
	terrain.collision.build()
	var center := Vector3(0,source_height(0,0),0)
	await view(center,14.0,Vector3(34,33.8,34))
	check(terrain.data.region_locations.size()==4,"four 32m regions")
	report["version"] = Engine.get_version_info()
	report["renderer"] = RenderingServer.get_current_rendering_method()
	report["region_count"] = terrain.data.region_locations.size()
	report["spacing_m"] = terrain.vertex_spacing
	report["map_bytes_raw"] = 4*128*128*12
	var mae: float = 0
	var max_err: float = 0
	var count: int = 0
	for z: int in range(-120,120):
		for x: int in range(-120,120):
			var px: float = (x+0.5)*0.2
			var pz: float = (z+0.5)*0.2
			var h: float = terrain.data.get_height(Vector3(px,0,pz))
			var err: float = absf(h-source_height(px,pz))
			check(is_finite(err),"missing sample")
			mae += err
			max_err = maxf(max_err,err)
			count += 1
	report["height_error"] = {"samples":count,"mae_m":mae/count,"max_m":max_err}
	for z: float in [-0.25,0.0,0.25]:
		for x: float in [-0.25,0.0,0.25]:
			probe(Vector3(x,0,z),source_height(x,z),"seam before")
	report["before"] = await capture("before-game14")
	check(int(report["before"]["sentinel_pixels"]) == 0,"before visible coverage")
	await view(center,24.0,Vector3(34,33.8,34))
	report["before24"] = await capture("before-game24")
	check(int(report["before24"]["sentinel_pixels"]) == 0,"wide visible coverage")
	await view(center,14.0,Vector3(34,33.8,34))
	var initial: float = terrain.data.get_height(Vector3.ZERO)
	await edit_patch(Vector3.ZERO,1,-0.8)
	probe(Vector3.ZERO,initial-0.8,"dig")
	report["dig"] = await capture("dig-game14")
	await edit_patch(Vector3.ZERO,1,1.2)
	probe(Vector3.ZERO,initial+0.4,"fill")
	report["fill"] = await capture("fill-game14")
	await edit_patch(Vector3.ZERO,0,initial)
	for z: float in [-0.25,0.0,0.25]:
		for x: float in [-0.25,0.0,0.25]:
			probe(Vector3(x,0,z),initial,"flatten seam")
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
