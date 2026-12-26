extends SceneTree
# Isolated native cubic terrain test; never changes the gameplay lattice.
const S=preload("res://voxel3d/scale.gd")
const Generator=preload("res://voxel3d/terrain.gd")
const Rules=preload("res://voxel3d/world_rules.gd")

# The 20cm path uses the original generator unmodified. Coarse paths sample
# the identical original columns at cell centres and quantize top elevations.
# No rescaling of the original world, noise, shader or camera.
class CoarseGenerator extends VoxelGeneratorScript:
	var source: Variant
	var ratio: float=2.0
	var half: int=80
	func fine_at(x: int,z: int) -> Vector2i:
		return Vector2i(floori((float(x)+0.5)*ratio),floori((float(z)+0.5)*ratio))
	func coarse_height(p: Vector2i) -> int:
		return maxi(1,roundi(float(source.height_at(p))/ratio))
	func _get_used_channels_mask() -> int:
		return 1 << VoxelBuffer.CHANNEL_COLOR
	func _generate_block(buffer: VoxelBuffer,origin: Vector3i,lod: int) -> void:
		if lod!=0: return
		var size:=buffer.get_size()
		for z: int in range(size.z):
			var gz:=origin.z+z
			if gz < -half or gz >= half: continue
			for x: int in range(size.x):
				var gx:=origin.x+x
				if gx < -half or gx >= half: continue
				var p:=fine_at(gx,gz)
				var fine_h: int=source.height_at(p)
				var h:=coarse_height(p)
				var lo:=maxi(0,-origin.y)
				var hi:=mini(size.y,h-origin.y)
				if hi<=lo: continue
				# Deep rock is uniform for the surface generator. Preserve the
				# original top and sample the actual material for upper cells.
				var deep_end:=clampi(floori(float(fine_h-4)/ratio)-origin.y,lo,hi)
				if deep_end>lo:
					var rock: int=source.rock_types[source.index_of(p)]
					buffer.fill_area(rock,Vector3i(x,lo,z),Vector3i(x+1,deep_end,z+1),VoxelBuffer.CHANNEL_COLOR)
				for y: int in range(deep_end,hi):
					var gy:=origin.y+y
					var fy:=clampi(floori((float(gy)+0.5)*ratio),0,fine_h-1)
					if gy==h-1: fy=fine_h-1
					buffer.set_voxel(source.type_at(p,fy,fine_h),x,y,z,VoxelBuffer.CHANNEL_COLOR)

func _initialize() -> void:
	call_deferred("run")

func material() -> ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.shader=preload("res://voxel3d/terrain.gdshader")
	for name: String in ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]:
		mat.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
	mat.set_shader_parameter("grass_detail_strength",1.0)
	mat.set_shader_parameter("grass_tile_metres",2.0)
	mat.set_shader_parameter("terrain_v4",true)
	mat.set_shader_parameter("diagnostic_simple",false)
	return mat

func fine_height(gen: Generator,x: float,z: float) -> float:
	return float(gen.height_at(Vector2i(floori(x/S.VOXEL_M),floori(z/S.VOXEL_M))))*S.VOXEL_M

func coarse_height(gen: Generator,step: float,x: float,z: float) -> float:
	if is_equal_approx(step,S.VOXEL_M): return fine_height(gen,x,z)
	var q:=Vector2i(floori(x/step),floori(z/step))
	var p:=Vector2i(floori((float(q.x)+0.5)*step/S.VOXEL_M),floori((float(q.y)+0.5)*step/S.VOXEL_M))
	return float(maxi(1,roundi(float(gen.height_at(p))*S.VOXEL_M/step)))*step

func facts(gen: Generator,step: float) -> Dictionary:
	var count:=0
	var total:=0.0
	var worst:=0.0
	var over40:=0
	var step_mismatch:=0
	var edges:=0
	# Sample identical original 20cm columns inside a 48m square.
	for z: int in range(-120,120):
		for x: int in range(-120,120):
			var px:=(float(x)+0.5)*S.VOXEL_M
			var pz:=(float(z)+0.5)*S.VOXEL_M
			var original:=fine_height(gen,px,pz)
			var candidate:=coarse_height(gen,step,px,pz)
			var error:=absf(original-candidate)
			count+=1; total+=error; worst=maxf(worst,error)
			if error>0.4001: over40+=1
	# Only a height-step proxy, not actual navigation or combat parity.
	for z: int in range(-28,28):
		for x: int in range(-28,28):
			var px:=(float(x)+0.5)*S.NAV_M
			var pz:=(float(z)+0.5)*S.NAV_M
			for offset: Vector2 in [Vector2(S.NAV_M,0),Vector2(0,S.NAV_M)]:
				var original:=absf(fine_height(gen,px,pz)-fine_height(gen,px+offset.x,pz+offset.y))<=0.4001
				var candidate:=absf(coarse_height(gen,step,px,pz)-coarse_height(gen,step,px+offset.x,pz+offset.y))<=0.4001
				edges+=1
				if original!=candidate: step_mismatch+=1
	return {"samples":count,"mae_m":total/float(count),"max_error_m":worst,"over_40cm":over40,"height_step_edges":edges,"height_step_mismatch":step_mismatch}

func rugged(gen: Generator) -> Vector2:
	var best:=Vector2(8,-8)
	var max_range:=-1.0
	for z: int in range(-8,9,4):
		for x: int in range(-8,9,4):
			if absi(x)+absi(z)<8: continue
			var lo:=INF
			var hi:=-INF
			for dz: int in range(-5,6):
				for dx: int in range(-5,6):
					var h:=fine_height(gen,float(x+dx),float(z+dz))
					lo=minf(lo,h); hi=maxf(hi,h)
			if hi-lo>max_range:
				max_range=hi-lo
				best=Vector2(x,z)
	return best

func visible_ground(scene: Node3D,cam: Camera3D,diagnose: bool=false) -> bool:
	var size:=root.get_visible_rect().size
	for y: float in [0.08,0.3,0.5,0.7,0.92]:
		for x: float in [0.08,0.3,0.5,0.7,0.92]:
			var at:=Vector2(size.x*x,size.y*y)
			var origin:=cam.project_ray_origin(at)
			var direction:=cam.project_ray_normal(at)
			var ray:=PhysicsRayQueryParameters3D.create(origin,origin+direction*160.0,1)
			if scene.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				if diagnose:
					print("TAMU_TERRAIN_GRID_MISSING_RAY pixel=",at," origin=",origin," direction=",direction)
				return false
	return true

# A diagnostic magenta background exposes actual raster coverage. Unlike an
# oblique physics ray along voxel seams, it directly measures visible holes.
func missing_pixels(img: Image) -> int:
	if img==null or img.is_empty(): return -1
	img.convert(Image.FORMAT_RGBA8)
	var bytes:=img.get_data()
	var holes:=0
	for i: int in range(0,bytes.size(),4):
		if bytes[i]>200 and bytes[i+1]<40 and bytes[i+2]>200: holes+=1
	return holes

# Separate structural coverage for a timing experiment from strict zero-defect
# visual acceptance. The unmodified 20cm baseline has 13 isolated raster cracks.
# Never hide them: retain the sentinel frame, count, component and strict flag.
func raster_facts(img: Image) -> Dictionary:
	if img==null or img.is_empty(): return {"missing":-1,"largest_component":-1,"timing_coverage":false,"strict_zero":false}
	img.convert(Image.FORMAT_RGBA8)
	var bytes:=img.get_data()
	var width:=img.get_width()
	var height:=img.get_height()
	var limit:=floori(float(width*height)*0.0005)
	var points: Dictionary={}
	var holes:=0
	for i: int in range(0,bytes.size(),4):
		if bytes[i]>200 and bytes[i+1]<40 and bytes[i+2]>200:
			holes+=1
			if holes<=limit: points[i>>2]=true
	if holes>limit:
		return {"missing":holes,"largest_component":-1,"timing_coverage":false,"strict_zero":false}
	var largest:=0
	while not points.is_empty():
		var seed: int=points.keys()[0]
		points.erase(seed)
		var pending: Array[int]=[seed]
		var count:=0
		while not pending.is_empty():
			var index: int=pending.pop_back()
			count+=1
			var x:=index%width
			var y:=floori(float(index)/float(width))
			for dy: int in [-1,0,1]:
				for dx: int in [-1,0,1]:
					var nx:=x+dx
					var ny:=y+dy
					if nx<0 or nx>=width or ny<0 or ny>=height: continue
					var next:=ny*width+nx
					if points.has(next):
						points.erase(next)
						pending.append(next)
		largest=maxi(largest,count)
	return {"missing":holes,"largest_component":largest,"timing_coverage":largest<=4,"strict_zero":holes==0}

func collision_height_facts(scene: Node3D,gen: Generator,step: float,at: Vector2) -> Dictionary:
	var misses:=0
	var mismatches:=0
	var worst:=0.0
	for dz: int in [-8,-4,0,4,8]:
		for dx: int in [-8,-4,0,4,8]:
			# Probe cell interiors rather than shared voxel/triangle edges.
			var x:=(floorf((at.x+float(dx))/step)+0.37)*step
			var z:=(floorf((at.y+float(dz))/step)+0.61)*step
			var ray:=PhysicsRayQueryParameters3D.create(Vector3(x,60,z),Vector3(x,-1,z),1)
			var hit:=scene.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty():
				misses+=1
				continue
			var p: Vector3=hit["position"]
			var error:=absf(p.y-coarse_height(gen,step,x,z))
			worst=maxf(worst,error)
			if error>0.04: mismatches+=1
	return {"samples":25,"missing":misses,"height_mismatches":mismatches,"max_height_error_m":worst}

func metric(id: int) -> float:
	return Performance.get_monitor(id)

func capture_view(scene: Node3D,terrain: VoxelTerrain,viewer: VoxelViewer,cam: Camera3D,gen: Generator,environment: Environment,step: float,at: Vector2,zoom: float,tag: String,out: String) -> Dictionary:
	var focus:=Vector3(at.x,fine_height(gen,at.x,at.y),at.y)
	# A full resident 64m page is identical in physical coverage for every
	# cell size. The fixed orthographic view can move independently of viewer.
	viewer.position=Vector3(0,22.4,0)
	cam.size=zoom
	# Move along the identical view axis to avoid starting top-screen rays
	# inside a slope. Orthographic composition and pitch do not change.
	var aim:=focus+Vector3(0,0.5,0)
	cam.position=aim+Vector3(17,16.9,17)*2.0
	cam.look_at(focus+Vector3(0,0.5,0),Vector3.UP)
	var normal_background:=environment.background_color
	environment.background_color=Color.MAGENTA
	var began:=Time.get_ticks_usec()
	var ready:=false
	var coverage: Dictionary={}
	var holes:=-1
	while Time.get_ticks_usec()-began<90000000:
		await create_timer(0.25).timeout
		await RenderingServer.frame_post_draw
		coverage=raster_facts(root.get_texture().get_image())
		holes=int(coverage["missing"])
		if bool(coverage["timing_coverage"]):
			ready=true
			break
	if not ready:
		root.get_texture().get_image().save_png(out+"/"+tag+"-coverage-failed.png")
		print("TAMU_TERRAIN_GRID_MISSING_PIXELS ",holes)
		print("TAMU_TERRAIN_GRID_MISSING_STATS ",JSON.stringify(terrain.get_statistics()))
		push_error("TAMU_TERRAIN_GRID_FAIL visible coverage "+tag)
		return {}
	var ready_ms:=float(Time.get_ticks_usec()-began)/1000.0
	# Allow the entire resident page to finish native block publication.
	var settle_start:=Time.get_ticks_msec()
	var quiet_since:=settle_start
	while Time.get_ticks_msec()-quiet_since<2500:
		await process_frame
		var stats: Dictionary=terrain.get_statistics()
		if int(stats.get("updated_blocks",0))>0: quiet_since=Time.get_ticks_msec()
		if Time.get_ticks_msec()-settle_start>90000:
			push_error("TAMU_TERRAIN_GRID_FAIL native blocks did not settle "+tag)
			return {}
	await physics_frame
	var oblique_rays_ok:=visible_ground(scene,cam,true)
	var collision_facts:=collision_height_facts(scene,gen,step,at)
	print("TAMU_TERRAIN_GRID_COLLISION ",tag," ",JSON.stringify(collision_facts)," oblique_rays_ok=",oblique_rays_ok)
	await RenderingServer.frame_post_draw
	var coverage_img:=root.get_texture().get_image()
	coverage=raster_facts(coverage_img)
	holes=int(coverage["missing"])
	if not bool(coverage["timing_coverage"]):
		coverage_img.save_png(out+"/"+tag+"-coverage-failed.png")
		push_error("TAMU_TERRAIN_GRID_FAIL lost structural coverage "+tag+" "+JSON.stringify(coverage))
		return {}
	if not bool(coverage["strict_zero"]):
		if coverage_img.save_png(out+"/"+tag+"-raster-defects.png")!=OK:
			push_error("TAMU_TERRAIN_GRID_FAIL defect evidence save "+tag)
			return {}
		print("TAMU_TERRAIN_GRID_RASTER_DEFECTS ",tag," ",JSON.stringify(coverage))
	environment.background_color=normal_background
	await process_frame
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	if img==null or img.is_empty() or img.save_png(out+"/"+tag+".png")!=OK:
		push_error("TAMU_TERRAIN_GRID_FAIL image "+tag)
		return {}
	var times: Array[float]=[]
	var draws:=0.0
	var primitives:=0.0
	var start:=Time.get_ticks_usec()
	var last:=start
	while Time.get_ticks_usec()-start<6000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		times.append(float(now-last)/1000.0)
		last=now
		draws+=metric(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		primitives+=metric(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	times.sort()
	var n:=times.size()
	var result:={"view":tag,"focus":[at.x,at.y],"zoom":zoom,"ready_ms":ready_ms,"missing_render_pixels":holes,"raster_quality":coverage,"oblique_ray_coverage_ok":oblique_rays_ok,"collision_height_facts":collision_facts,"frames":n,"fps":float(n)*1000000.0/float(last-start),"p95_ms":times[clampi(ceili(float(n)*0.95)-1,0,n-1)],"p99_ms":times[clampi(ceili(float(n)*0.99)-1,0,n-1)],"draw_calls_mean":draws/float(n),"primitives_mean":primitives/float(n),"native_stats":terrain.get_statistics()}
	print("TAMU_TERRAIN_GRID_VIEW ",JSON.stringify(result))
	return result

func run() -> void:
	var cm:=int(OS.get_environment("TAMU_TERRAIN_CM"))
	if cm not in [20,40,50,100]:
		push_error("TAMU_TERRAIN_GRID_FAIL invalid cell size"); quit(1); return
	var step:=float(cm)/100.0
	var out:=OS.get_environment("TAMU_TERRAIN_OUTPUT")
	var tag:=OS.get_environment("TAMU_TERRAIN_TAG")
	var gen:=Generator.new()
	var gen_start:=Time.get_ticks_usec()
	gen.configure(20261205,false,{})
	var gen_ms:=float(Time.get_ticks_usec()-gen_start)/1000.0
	var scene:=Node3D.new()
	root.add_child(scene)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#777f70")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	scene.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-64,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	sun.shadow_enabled=true
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=28.0
	scene.add_child(sun)
	var cam:=Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect=Camera3D.KEEP_HEIGHT
	cam.far=160.0
	scene.add_child(cam)
	cam.current=true
	# Verify the sentinel against an empty actual frame before any terrain.
	var normal_background:=env.environment.background_color
	env.environment.background_color=Color.MAGENTA
	await process_frame
	await RenderingServer.frame_post_draw
	var empty_img:=root.get_texture().get_image()
	if empty_img==null or missing_pixels(empty_img)<int(empty_img.get_width()*empty_img.get_height()*0.99):
		push_error("TAMU_TERRAIN_GRID_FAIL coverage detector calibration"); quit(1); return
	env.environment.background_color=normal_background
	var palette:=VoxelColorPalette.new()
	palette.set_color(0,Color(0,0,0,0))
	for i: int in range(Rules.COLORS.size()):
		palette.set_color(i+1,Rules.COLORS[i])
	var mesher:=VoxelMesherCubes.new()
	mesher.palette=palette
	mesher.color_mode=VoxelMesherCubes.COLOR_SHADER_PALETTE
	mesher.greedy_meshing_enabled=true
	mesher.opaque_material=material()
	var terrain:=VoxelTerrain.new()
	var half:=roundi(float(S.VOXEL_HALF)*S.VOXEL_M/step)
	terrain.scale=Vector3.ONE*step
	terrain.bounds=AABB(Vector3(-half,0,-half),Vector3(half*2,ceili(float(Rules.MAX_Y)*S.VOXEL_M/step),half*2))
	terrain.mesh_block_size=S.MESH_SIZE
	terrain.max_view_distance=ceili(64.0/step)+16
	terrain.mesher=mesher
	terrain.stream=VoxelStreamMemory.new()
	terrain.generate_collisions=true
	terrain.collision_layer=1
	if cm==20:
		terrain.generator=gen
	else:
		var coarse:=CoarseGenerator.new()
		coarse.source=gen
		coarse.ratio=step/S.VOXEL_M
		coarse.half=half
		terrain.generator=coarse
	scene.add_child(terrain)
	var viewer:=VoxelViewer.new()
	viewer.view_distance=64
	viewer.position=Vector3(0,22.4,0)
	scene.add_child(viewer)
	var height_facts:=facts(gen,step)
	if cm==20 and (height_facts["mae_m"]!=0.0 or height_facts["height_step_mismatch"]!=0):
		push_error("TAMU_TERRAIN_GRID_FAIL baseline facts"); quit(1); return
	var views: Array=[]
	for site: Dictionary in [{"name":"center","at":Vector2.ZERO},{"name":"rugged","at":rugged(gen)}]:
		for zoom: float in [14.0,24.0]:
			var result:=await capture_view(scene,terrain,viewer,cam,gen,env.environment,step,site["at"],zoom,tag+"-"+str(site["name"])+"-"+str(int(zoom)),out)
			if result.is_empty(): quit(1); return
			views.append(result)
	var result:={"cell_cm":cm,"seed":20261205,"original_generator_ms":gen_ms,"page_cells_horizontal":half*2,"height_facts":height_facts,"views":views,"strict_visual_accepted":false,"scope":"surface native terrain timing only; isolated raster defects are reported, not accepted; no water, plants, animals, movement or save changes"}
	var file:=FileAccess.open(out+"/"+tag+".json",FileAccess.WRITE)
	if file==null:
		push_error("TAMU_TERRAIN_GRID_FAIL report"); quit(1); return
	file.store_string(JSON.stringify(result,"  "))
	file.close()
	print("TAMU_TERRAIN_GRID_OK ",cm)
	quit(0)
