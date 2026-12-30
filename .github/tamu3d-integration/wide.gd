extends SceneTree
const Surface=preload("res://voxel3d/tamu3d_surface_backend.gd")
const Runtime=preload("res://voxel3d/tamu3d_runtime.gd")
var failures:=0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, description: String) -> void:
	if not ok:
		failures+=1
		push_error("WIDE_FAIL "+description)
func capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var output:=OS.get_environment("TAMU_WIDE_OUTPUT")
	DirAccess.make_dir_recursive_absolute(output)
	check(root.get_texture().get_image().save_png(output+"/"+tag+".png")==OK,"capture "+tag)

func run() -> void:
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	game.set("paused_game",true)
	root.add_child(game)
	var camera: Camera3D=game.get("camera")
	camera.size=24.0
	var runtime: Node=game.get("terrain_runtime")
	var started:=Time.get_ticks_msec()
	var deadline:=started+300000
	var progress: Array[Dictionary]=[]
	var last_count:=-1
	var ready:=false
	var wanted: Array[Vector2i]=[]
	while Time.get_ticks_msec()<deadline:
		game.call("pump_sector_stream")
		wanted=game.call("desired_stream_pages")
		var surface: Surface=runtime.get("surface")
		if is_instance_valid(surface) and float(runtime.get("visual_radius"))>48.0:
			if surface.active.size()!=last_count:
				last_count=surface.active.size()
				progress.append({"elapsed_ms":Time.get_ticks_msec()-started,"active":last_count,"registered":runtime.get("records").size(),"wanted":wanted.size()})
			var complete:=surface.active.has(Vector2i.ZERO)
			for key: Vector2i in wanted:
				if not surface.active.has(key): complete=false
			if complete:
				ready=true
				break
		await process_frame
	check(ready,"actual wide game requested terrain pages ready")
	check(float(runtime.get("visual_radius"))>48.0,"wide radius not silently clamped")
	check(runtime.get("errors").is_empty(),"wide game publication errors")
	print("TAMU3D_WIDE_PROGRESS ",JSON.stringify(progress))
	print("TAMU3D_WIDE_GAME ",JSON.stringify(runtime.call("statistics")))
	await capture("wide-real-game")
	# Compare exact full source and compact border preparation using real V4 world
	# facts, including the corner required by the bilinear surface and water halos.
	if ready:
		var full: Dictionary={}
		var compact: Dictionary={}
		for key: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1)]:
			var src: RefCounted=runtime.call("_snapshot",key)
			check(src!=null,"real halo source "+str(key))
			if src==null: continue
			full[key]=src
			compact[key]=src if key==Vector2i.ZERO else Runtime.HaloBorder.new(src)
		if full.size()==6:
			var a:=Surface.prepare_page(full,full[Vector2i.ZERO].edits,"surface",Vector2i.ZERO,0)
			var b:=Surface.prepare_page(compact,full[Vector2i.ZERO].edits,"surface",Vector2i.ZERO,0)
			check(not a.is_empty() and not b.is_empty(),"full and compact halo prepare")
			if not a.is_empty() and not b.is_empty():
				for field: String in ["smooth","region_heights","halo","wet_levels","wet_depths","water","ids"]:
					check(a[field]==b[field],"exact compact halo parity "+field)
			var stats: Dictionary=runtime.call("statistics")
			check(int(stats.halo_cache.pages)<=Runtime.HALO_LIMIT,"bounded compact halo cache")
			check(int(stats.halo_cache.hits)>0,"actual wide game reused compact halos")
			print("TAMU3D_HALO_PARITY ",JSON.stringify({"failures":failures,"cache":stats.halo_cache}))
	game.queue_free()
	await process_frame
	await process_frame
	# Isolate native capacity with constant height pages (NOT procedural parity).
	var stage:=Node3D.new()
	root.add_child(stage)
	var surface:=Surface.new()
	surface.native_collision_enabled=false
	surface.integration_origin_locked=true
	stage.add_child(surface)
	var view:=Camera3D.new()
	stage.add_child(view)
	view.position=Vector3(100,180,100)
	view.look_at(Vector3.ZERO)
	view.projection=Camera3D.PROJECTION_ORTHOGONAL
	view.size=260.0
	view.current=true
	surface.set_camera(view)
	var heights:=PackedFloat32Array()
	heights.resize(64*64)
	heights.fill(2.0)
	var ids:=PackedByteArray()
	ids.resize(320*320)
	ids.fill(1)
	for z: int in range(-2,3):
		for x: int in range(-2,3):
			var key:=Vector2i(x,z)
			surface.pages[key]={"region_heights":[heights,heights,heights,heights],"ids":ids,"water":{"vertices":PackedVector3Array()}}
	surface.set_view(Vector3.ZERO,120.0,28.0)
	check(surface.active.size()==25,"25 active pages at 120m")
	check(int(surface.statistics().native_regions_retained)==100,"100 native regions")
	await capture("wide-capacity")
	# Compare the previous mark-every-region reset with the new discard-only
	# path on the same renderer, alternating directions and order.
	var previous: Array[int]=[]
	var current: Array[int]=[]
	for round_index: int in range(6):
		for mode: int in [round_index%2,1-round_index%2]:
			surface.diagnostic_mark_discarded_regions=mode==0
			var next:=Vector2i.RIGHT if surface.origin_sector==Vector2i.ZERO else Vector2i.ZERO
			var start:=Time.get_ticks_usec()
			surface.set_game_origin(next)
			var elapsed:=Time.get_ticks_usec()-start
			if mode==0: previous.append(elapsed)
			else: current.append(elapsed)
			check(surface.active.size()==25 and int(surface.statistics().native_regions_retained)==100,"100-region rebase keeps exact coverage")
			await process_frame
			await RenderingServer.frame_post_draw
	surface.diagnostic_mark_discarded_regions=false
	previous.sort()
	current.sort()
	print("TAMU3D_WIDE_CAPACITY ",JSON.stringify({"previous_us":previous,"discard_us":current,"stats":surface.statistics()}))
	await capture("wide-capacity-rebase")
	# Match the originally identified 48-retained-region reset separately.
	# 12 synthetic pages, same native map resolution and collision setting.
	for key: Vector2i in surface.pages.keys():
		if key.x<-1 or key.x>1 or key.y<-1 or key.y>2:
			if surface.active.has(key): surface._remove_page(key)
			surface.pages.erase(key)
	surface.set_game_origin(Vector2i.RIGHT)
	check(surface.active.size()==12 and int(surface.statistics().native_regions_retained)==48,"48-region fixture ready")
	previous.clear()
	current.clear()
	for round_index: int in range(6):
		for mode: int in [round_index%2,1-round_index%2]:
			surface.diagnostic_mark_discarded_regions=mode==0
			var next:=Vector2i.RIGHT if surface.origin_sector==Vector2i.ZERO else Vector2i.ZERO
			var start:=Time.get_ticks_usec()
			surface.set_game_origin(next)
			var elapsed:=Time.get_ticks_usec()-start
			if mode==0: previous.append(elapsed)
			else: current.append(elapsed)
			check(surface.active.size()==12 and int(surface.statistics().native_regions_retained)==48,"48-region rebase exact coverage")
			await process_frame
			await RenderingServer.frame_post_draw
	surface.diagnostic_mark_discarded_regions=false
	previous.sort()
	current.sort()
	print("TAMU3D_48_REBASE ",JSON.stringify({"previous_us":previous,"discard_us":current,"stats":surface.statistics()}))
	await capture("48-region-rebase")
	stage.queue_free()
	await process_frame
	print("TAMU3D_WIDE_FAILURES=",failures)
	quit(0 if failures==0 else 1)
