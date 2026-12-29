extends Node3D
const Backend=preload("res://voxel3d/tamu3d_surface_backend.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const S=preload("res://voxel3d/scale.gd")
const Character=preload("res://voxel3d/character.gd")
var backend: Node3D
var cam: Camera3D
var failures: int=0
var output: String
var ci: bool
var report: Dictionary={}
var sources: Dictionary={}
var worker: Thread

func check(ok: bool,reason: String) -> void:
	if not ok:
		failures+=1
		push_error("A1_FAIL "+reason)

func make_sources() -> Dictionary:
	var needed: Array[Vector2i]=[]
	for k: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i(-1,-1)]:
			if not needed.has(k+d): needed.append(k+d)
	var cache:=Source.SnapshotCache.new()
	var token:=cache.epoch()
	var coordinator:=Source.new()
	var result: Dictionary={}
	for i: int in range(0,needed.size(),9):
		var batch: Array[Vector2i]=[]
		for j: int in range(i,mini(i+9,needed.size())): batch.append(needed[j])
		# This method itself runs on a background coordinator thread.
		var items:=coordinator.prepare_batch(20261205,batch,cache,token,1)
		if items.size()!=batch.size(): return {}
		for j: int in range(batch.size()): result[batch[j]]=items[j]
	return result

func make_page(k: Vector2i, e: int) -> Dictionary:
	return Backend.prepare_page(sources,{},"surface",k,e)

func settle() -> void:
	for i: int in range(8): await get_tree().physics_frame
	await RenderingServer.frame_post_draw

func wait_worker() -> Variant:
	while worker.is_alive(): await get_tree().process_frame
	return worker.wait_to_finish()

func view(at: Vector3, zoom: float, direction: Vector3) -> void:
	backend.set_view(at,20.0,16.0)
	var p: Vector3=backend.local_position(at)
	cam.size=zoom
	cam.position=p+direction
	cam.look_at(p+Vector3.UP*0.5,Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP))>0.99 else Vector3.UP)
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


func ray_at(at: Vector3) -> float:
	var p: Vector3=backend.local_position(at)
	var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,100,p.z),Vector3(p.x,-10,p.z),1)
	var hit:=get_world_3d().direct_space_state.intersect_ray(q)
	return NAN if hit.is_empty() else float(hit.position.y)

func source_height(at: Vector3) -> float:
	var p:=S.voxel_at(at)
	var key:=Backend.sector_for_world(Vector2(at.x,at.z))
	var s: Object=sources[key]
	var page: Dictionary=backend.pages[key]
	var local:=p-key*320
	var n:=S.nav_from_voxel(local)
	return clampi(int(s.call("base_height",local))+int(page.edits.get(S.key(n),0)),1,int(s.call("height_limit")))*0.2

# Independent exact reference: physical top and exposed riser triangles
# constructed from original 20cm column facts in a small 5x5m window.
# Separate mask 4, test-only; it never affects native or production picking.
func build_legacy_reference(center: Vector3) -> StaticBody3D:
	var v0:=S.voxel_at(center)-Vector2i(13,13)
	var faces:=PackedVector3Array()
	for z: int in range(26):
		for x: int in range(26):
			var v:=v0+Vector2i(x,z)
			var at:=Vector3((v.x+0.5)*0.2,0,(v.y+0.5)*0.2)
			var h:=source_height(at)
			var a:=Vector3(v.x*0.2,h,v.y*0.2)
			var b:=a+Vector3(0.2,0,0)
			var c:=a+Vector3(0.2,0,0.2)
			var d:=a+Vector3(0,0,0.2)
			faces.append_array(PackedVector3Array([a,b,c,a,c,d]))
			for item: Array in [[Vector2i.LEFT,d,a],[Vector2i.RIGHT,b,c],[Vector2i.UP,a,b],[Vector2i.DOWN,c,d]]:
				var n: Vector2i=item[0]
				var lower:=source_height(at+Vector3(n.x*0.2,0,n.y*0.2))
				if lower>=h: continue
				var u: Vector3=item[1]
				var w: Vector3=item[2]
				var ul:=Vector3(u.x,lower,u.z)
				var wl:=Vector3(w.x,lower,w.z)
				faces.append_array(PackedVector3Array([u,ul,wl,u,wl,w]))
	var shape:=ConcavePolygonShape3D.new()
	shape.backface_collision=true
	for i: int in range(faces.size()): faces[i]=backend.local_position(faces[i])
	shape.set_faces(faces)
	var body:=StaticBody3D.new()
	body.collision_layer=4
	body.collision_mask=0
	var cs:=CollisionShape3D.new()
	cs.shape=shape
	body.add_child(cs)
	add_child(body)
	return body

func exact_reference(center: Vector3,tag: String) -> Dictionary:
	var start:=Time.get_ticks_usec()
	var body:=build_legacy_reference(center)
	var build_us:=Time.get_ticks_usec()-start
	await settle()
	var mismatches: int=0
	var max_err: float=0
	var count: int=0
	var analytic_us: int=0
	var physical_us: int=0
	var rng:=RandomNumberGenerator.new()
	rng.seed=7719
	for i: int in range(240):
		var at:=center+Vector3(rng.randf_range(-1.3,1.3),0,rng.randf_range(-1.3,1.3))
		var a:=at+Vector3(0,4,0)
		var b:=at-Vector3(0,4,0)
		if i>=80:
			# Oblique picking and low near-ground LOS, inside reference window.
			a=at+Vector3(-0.8,0.8 if i<160 else 0.08,0.13)
			b=at+Vector3(0.8,-0.8 if i<160 else 0.08,-0.13)
			if i<160:
				a.y=source_height(a)+0.8
				b.y=source_height(b)-0.8
			else:
				a.y=source_height(a)+0.08
				b.y=source_height(b)+0.08
		start=Time.get_ticks_usec()
		var exact: Dictionary=backend.gameplay_ray(a,b)
		analytic_us+=Time.get_ticks_usec()-start
		start=Time.get_ticks_usec()
		var query:=PhysicsRayQueryParameters3D.create(backend.local_position(a),backend.local_position(b),4)
		var hit:=get_world_3d().direct_space_state.intersect_ray(query)
		physical_us+=Time.get_ticks_usec()-start
		var ok: bool=(exact.status=="hit")==(not hit.is_empty())
		if exact.status=="hit" and not hit.is_empty():
			var err: float=Vector3(exact.position).distance_to(hit.position+Vector3(backend.origin_sector.x*64.0,0,backend.origin_sector.y*64.0))
			max_err=maxf(max_err,err)
			ok=ok and err<0.08
		if not ok: mismatches+=1
		count+=1
	check(mismatches==0,"exact picking/LOS "+tag+" mismatch "+str(mismatches))
	body.queue_free()
	await settle()
	return {"rays":count,"mismatches":mismatches,"max_m":max_err,"analytic_us":analytic_us,"reference_physics_us":physical_us,"reference_build_us":build_us,"second_collider_runtime_shapes":0}

func character_contact(center: Vector3) -> Dictionary:
	var chara:=Character.new()
	add_child(chara)
	var foot_fn:=Callable(backend,"visual_height")
	var gameplay_fn:=Callable(backend,"gameplay_height")
	var pose:=center
	pose.y=backend.visual_height(pose)
	chara.position=backend.local_position(pose)
	chara.reset_motion(pose,foot_fn)
	var max_penetration: float=0.0
	var max_float: float=0.0
	var gameplay_delta: float=0.0
	var samples: int=0
	for frame: int in range(120):
		pose=center+Vector3(0.4,0,-1.2+float(frame)*0.02)
		pose.y=backend.visual_height(pose)
		chara.position=backend.local_position(pose)
		chara.advance(pose,1.0/60.0,foot_fn)
		for side: int in range(2):
			if not chara.is_planted(side): continue
			var foot: Vector3=chara.foot[side]
			var floor_y:=Character.support(foot,chara.foot_yaw[side],foot_fn)
			var old_y:=Character.support(foot,chara.foot_yaw[side],gameplay_fn)
			gameplay_delta=maxf(gameplay_delta,absf(old_y-floor_y))
			# Actual skeleton ankle and sole corners, not just IK targets.
			chara.rig.force_update_all_bone_transforms()
			var bone:=8 if side==0 else 14
			var ankle: Transform3D=chara.rig.global_transform*chara.rig.get_bone_global_pose(bone)
			var low: float=INF
			for x: float in [-0.099,0.0,0.099]:
				for z: float in [-0.099,0.025,0.149]:
					var sole:=ankle*Vector3(x,-0.15,z)
					var global_sole:=sole+Vector3(backend.origin_sector.x*64.0,0,backend.origin_sector.y*64.0)
					low=minf(low,global_sole.y-backend.visual_height(global_sole))
			max_penetration=maxf(max_penetration,-low)
			max_float=maxf(max_float,low)
			samples+=1
		if frame in [0,39,79,119]:
			await view(pose,3.2,Vector3(6,5,6))
			await capture("character-"+str(frame))
	check(samples>50,"actual planted foot samples")
	check(max_penetration<0.08 and max_float<0.08,"smooth visual boot contact penetration/float "+str([max_penetration,max_float]))
	chara.queue_free()
	await settle()
	return {"planted":samples,"penetration_m":max_penetration,"float_m":max_float,"gameplay_vs_visual_sole_m":gameplay_delta}

func rays(center: Vector3,tag: String) -> Dictionary:
	var worst: float=0
	var old_worst: float=0
	var old_mae: float=0
	var outside: int=0
	var exact_max: float=0
	var n: int=0
	var data: Object=backend.terrain.get("data")
	for z: float in [-1.01,-0.8,-0.5,-0.25,-0.001,0.0,0.001,0.25,0.5,0.8,1.01]:
		for x: float in [-1.01,-0.8,-0.5,-0.25,-0.001,0.0,0.001,0.25,0.5,0.8,1.01]:
			var p:=center+Vector3(x,0,z)
			var hit:=ray_at(p)
			var smooth: float=data.call("get_surface_height",backend.local_position(p))
			check(is_finite(hit) and is_finite(smooth),"missing ray "+tag+" "+str(p))
			if not is_finite(hit) or not is_finite(smooth): continue
			var err:=absf(hit-smooth)
			check(err<0.08,"native collider vs visual "+tag+" "+str(p)+" err="+str(err))
			worst=maxf(worst,err)
			var exact: float=backend.gameplay_height(p)
			var exact_err:=absf(exact-source_height(p))
			check(is_finite(exact_err) and exact_err<0.08,"authoritative gameplay support "+tag)
			exact_max=maxf(exact_max,exact_err)
			var diff:=absf(hit-source_height(p))
			old_worst=maxf(old_worst,diff)
			old_mae+=diff
			if diff>=0.08: outside+=1
			n+=1
	return {"rays":n,"smooth_max_m":worst,"legacy_max_m":old_worst,"legacy_mae_m":old_mae/maxi(n,1),"legacy_over_8cm":outside,"exact_gameplay_max_m":exact_max}

func _ready() -> void:
	output=OS.get_environment("A1_OUTPUT")
	ci=not output.is_empty()
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color.MAGENTA
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-64,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	sun.shadow_enabled=true
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=28.0
	add_child(sun)
	cam=Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect=Camera3D.KEEP_HEIGHT
	cam.far=160.0
	add_child(cam)
	cam.current=true
	backend=Backend.new()
	add_child(backend)
	backend.set_camera(cam)
	var start:=Time.get_ticks_usec()
	worker=Thread.new()
	check(worker.start(make_sources)==OK,"source worker")
	sources=await wait_worker()
	check(sources.size()==13,"pinned A2 source batch complete")
	if sources.size()!=13:
		get_tree().quit(1)
		return
	report["source_ms"]=(Time.get_ticks_usec()-start)/1000.0
	var seam:=Vector3(32,13.2,32)
	backend.set_view(seam,20.0,16.0)
	var page_times: Array[float]=[]
	for k: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		start=Time.get_ticks_usec()
		worker=Thread.new()
		check(worker.start(make_page.bind(k,backend.epoch))==OK,"page worker")
		var page: Dictionary=await wait_worker()
		check(not page.is_empty(),"prepared page "+str(k))
		if page.is_empty():
			get_tree().quit(1)
			return
		page_times.append((Time.get_ticks_usec()-start)/1000.0)
		check(page.ids==sources[k].land_types,"material IDs immutable "+str(k))
		check(page.base==sources[k].base_levels,"base immutable "+str(k))
		check(page.fluid==sources[k].fluid_levels,"fluid immutable "+str(k))
		check(backend.publish_page(page),"publish "+str(k))
		await settle()
	report["prepare_page_ms"]=page_times
	var data: Object=backend.terrain.get("data")
	check(backend.active.size()==4,"four active pages")
	check(int(backend.terrain.get("region_size"))==64,"actual native region 64 vertices")
	check(data.get("region_locations").size()==16,"sixteen 32m native regions")
	var mat: Object=backend.terrain.get("material")
	check(not bool(mat.get("show_checkered")),"native checkered debug off")
	check(bool(mat.get("shader_override_enabled")),"custom material active")
	for k: Vector2i in backend.active:
		for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			if not backend.pages.has(k+d): continue
			var a: Dictionary=backend.pages[k]
			var b: Dictionary=backend.pages[k+d]
			for i: int in range(320):
				check(int(a.halo[d][i])==Backend._fluid(b,0 if d.x>0 else i,0 if d.y>0 else i),"water halo parity")
	for k: Vector2i in backend.active:
		var page: Dictionary=backend.pages[k]
		for z: int in [0,1,63,64,127]:
			for x: int in [0,1,63,64,127]:
				var pos:=Vector3(k.x*64.0-32.0+x*0.5,0,k.y*64.0-32.0+z*0.5)
				var actual: float=data.call("get_height",backend.local_position(pos))
				check(is_finite(actual) and absf(actual-float(page.smooth[z*128+x]))<0.0001,"published vertex parity "+str(pos)+" "+str(actual))
	seam.y=float(data.call("get_surface_height",backend.local_position(seam)))
	var center:=Vector3(0,13.2,0)
	center.y=float(data.call("get_surface_height",backend.local_position(center)))
	await view(seam,14.0,Vector3(34,33.8,34))
	var area:=AABB(seam-Vector3(0.8,0,0.8),Vector3(1.6,1,1.6))
	check(backend.is_ready(area,true),"seam collision ready")
	report["seam_before"]=rays(seam,"seam before")
	report["exact_before"]=await exact_reference(seam,"seam natural")
	report["seam14"]=await capture("seam14")
	await view(seam,24.0,Vector3(34,33.8,34))
	report["seam24"]=await capture("seam24")
	await view(center,14.0,Vector3(34,33.8,34))
	report["center14"]=await capture("center14")
	# Dry 20cm patch visible on land, in addition to the original wet corner test.
	var dry_nav:=Vector2i.ZERO
	var dry_center:=Vector3(0.4,center.y,0.4)
	var dry_original:=ray_at(dry_center)
	await view(dry_center,3.2,Vector3(34,33.8,34))
	await capture("dry-close-before")
	check(backend.apply_patch(dry_nav,-1,1),"dry dig")
	await settle()
	check(ray_at(dry_center)<dry_original-0.05,"dry dig response")
	report["dry_dig_us"]=backend.statistics().full_edit_us
	report["exact_dry"]=await exact_reference(dry_center,"dry dig")
	report["character"]=await character_contact(center)
	await view(dry_center,3.2,Vector3(34,33.8,34))
	await capture("dry-close-after")
	await view(center,14.0,Vector3(34,33.8,34))
	await capture("dry-dig14")
	check(backend.apply_patch(dry_nav,1,2),"dry restore")
	await settle()
	check(absf(ray_at(dry_center)-dry_original)<0.001,"dry restore exact")
	await view(center,24.0,Vector3(34,33.8,34))
	report["center24"]=await capture("center24")
	var rugged:=Vector3(10,0,-8)
	rugged.y=float(data.call("get_surface_height",backend.local_position(rugged)))
	await view(rugged,14.0,Vector3(34,33.8,34))
	report["rugged"]=await capture("rugged14")
	report["rugged_rays"]=rays(rugged,"rugged")
	await view(seam,14.0,Vector3(34,33.8,34))
	# The same 0.8m patch at a true sector corner: 16 gameplay columns.
	var nav:=Vector2i(40,40)
	var patch_center:=Vector3(32.4,seam.y,32.4)
	var original: float=ray_at(patch_center)
	check(backend.apply_patch(nav,-1,3),"dig")
	await settle()
	var dug: float=ray_at(patch_center)
	check(dug<original-0.05,"visible dig response")
	report["dig_rays"]=rays(seam,"dig")
	report["exact_dig"]=await exact_reference(seam,"seam dig")
	report["dig_edit_us"]=backend.statistics().edit_us
	report["dig_full_edit_us"]=backend.statistics().full_edit_us
	for k: Vector2i in backend.pages:
		var current: Dictionary=backend.pages[k]
		var fresh:=current.duplicate(true)
		Backend._init_water_cache(fresh)
		fresh.water_rows=[]
		var rebuilt:=Backend._water_data(fresh)
		check(current.wet_levels==fresh.wet_levels and current.wet_depths==fresh.wet_depths,"dirty water level parity "+str(k))
		check(current.water.vertices==rebuilt.vertices and current.water.colors==rebuilt.colors,"dirty water row parity "+str(k))
	report["dig"]=await capture("dig14")
	check(not backend.apply_patch(nav,-1,4),"depth limit")
	check(not backend.apply_patch(nav,1,3),"stale revision")
	check(backend.apply_patch(nav,1,4),"restore")
	await settle()
	check(absf(ray_at(patch_center)-original)<0.001,"exact restore")
	check(backend.apply_patch(nav,1,5),"fill")
	await settle()
	check(ray_at(patch_center)>original+0.05,"visible fill response")
	report["fill_rays"]=rays(seam,"fill")
	report["exact_fill"]=await exact_reference(seam,"seam fill")
	report["fill"]=await capture("fill14")
	check(backend.apply_patch(nav,-1,6),"restore fill")
	await settle()
	report["restore_rays"]=rays(seam,"restore")
	check(absf(ray_at(patch_center)-original)<0.001,"restored")
	# Same loaded domain and geometry, compare full native rebuild with near-window rebuild.
	var col: Object=backend.terrain.get("collision")
	col.set("mode",3)
	await settle()
	start=Time.get_ticks_usec()
	col.call("update",Vector2i(2147483647,2147483647),true)
	report["full_collision_rebuild_us"]=Time.get_ticks_usec()-start
	col.set("mode",1)
	await settle()
	start=Time.get_ticks_usec()
	col.call("update",Vector2i(2147483647,2147483647),true)
	report["dynamic_collision_rebuild_us"]=Time.get_ticks_usec()-start
	await settle()
	for item: Array in [["north",Vector3(0,14,26)],["south",Vector3(0,14,-26)],["east",Vector3(26,14,0)],["west",Vector3(-26,14,0)],["top",Vector3(0,26,0)]]:
		await view(seam,12.0,item[1])
		await capture("after-"+str(item[0]))
		await view(center,12.0,item[1])
		await capture("land-"+str(item[0]))
	await view(center,14.0,Vector3(34,33.8,34))
	check(backend.active.size()==1 and backend.warm.size()==3,"bounded warm cache")
	check(not backend.is_ready(area,true),"far collision not ready")
	check(not is_finite(ray_at(seam)),"no far collider")
	await view(seam,14.0,Vector3(34,33.8,34))
	check(backend.active.size()==4 and backend.statistics().warm_hits>=3,"warm resume")
	report["warm_rays"]=rays(seam,"warm")
	var stale: Dictionary=backend.pages[Vector2i.ZERO].duplicate(true)
	backend.park()
	await settle()
	check(not backend.is_ready(area,true),"park readiness")
	check(not is_finite(ray_at(seam)),"park collision disabled")
	backend.resume()
	await settle()
	check(not backend.publish_page(stale),"stale epoch rejected")
	report["resume_rays"]=rays(seam,"resume")
	# Travel beyond the finite native region coordinate domain, then return.
	# No new facts exist there: correct outcome is not-ready and no collision.
	backend.set_view(Vector3(320,0,320),20.0,16.0)
	await settle()
	check(not backend.is_ready(AABB(Vector3(320,0,320),Vector3.ONE),true),"far missing page")
	check(backend.statistics().native_regions_retained==0,"rebase clears native tombstones")
	check(backend.statistics().warm<=3 and backend.statistics().evictions>=1,"real bounded eviction")
	backend.set_view(seam,20.0,16.0)
	await settle()
	for k: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		if not backend.pages.has(k):
			worker=Thread.new()
			check(worker.start(make_page.bind(k,backend.epoch))==OK,"reload worker")
			var page: Dictionary=await wait_worker()
			check(backend.publish_page(page),"reload evicted page")
			await settle()
	await view(seam,14.0,Vector3(34,33.8,34))
	check(backend.is_ready(area,true),"rebased return ready")
	report["rebase_rays"]=rays(seam,"rebase return")
	check(backend.statistics().native_region_peak<=48 and backend.statistics().native_resets>=2,"bounded native retained region count")
	report["stats"]=backend.statistics()
	# Resource-only stress: relocate a prepared immutable fixture; not a terrain parity claim.
	var template: Dictionary=backend.pages[Vector2i.ZERO].duplicate(true)
	var stress_start:=Time.get_ticks_usec()
	for k: Vector2i in [Vector2i(-1,-1),Vector2i(-1,0),Vector2i(-1,1),Vector2i(0,-1),Vector2i(1,-1),Vector2i(2,-1),Vector2i(2,0),Vector2i(2,1),Vector2i(2,2),Vector2i(1,2),Vector2i(0,2),Vector2i(-1,2),Vector2i(-2,2),Vector2i(-2,1)]:
		var at:=Vector3(k.x*64.0,0,k.y*64.0)
		backend.set_view(at,0.0,8.0)
		var page:=template.duplicate(true)
		page.sector=k
		page.epoch=backend.epoch
		check(backend.publish_page(page),"stress publish")
		await settle()
		check(backend.statistics().native_regions_retained<=48,"stress native limit")
		check(backend.statistics().cached<=12 and backend.statistics().warm<=3,"stress cache limit")
	report["stress"]=backend.statistics()
	report["stress_ms"]=(Time.get_ticks_usec()-stress_start)/1000.0
	check(report.stress.native_resets>report.stats.native_resets,"native retention reset exercised")
	report["viewport"]=str(get_viewport().get_visible_rect().size)
	report["renderer"]=RenderingServer.get_current_rendering_method()
	report["physics_engine"]=ProjectSettings.get_setting("physics/3d/physics_engine")
	report["version"]=Engine.get_version_info()
	report["failures"]=failures
	print("A1_SURFACE_REPORT ",JSON.stringify(report))
	if ci:
		var f:=FileAccess.open(output+"/report.json",FileAccess.WRITE)
		f.store_string(JSON.stringify(report,"\t"))
		f.close()
		get_tree().quit(0 if failures==0 else 1)
