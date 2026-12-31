extends "res://voxel3d/game.gd"
# Separate launch scene; no normal boot, player mesh/rig, gameplay tick, save,
# tree bake, harvest, interaction, old model preview or long performance probe.
const DiagnosticPage=preload("res://voxel3d/diagnostic_page.gd")
const DiagPlants=preload("res://voxel3d/vegetation.gd")
var renderer_button: Button
var bulk_button: Button
var renderer_request:=-1
var renderer_switching:=false
var renderer_started_us:=0
var renderer_switch_us:=0
# Only the CI fixture sets this before entering the scene.
var diagnostic_single_page:=false

func desired_stream_pages() -> Array[Vector2i]:
	if diagnostic_single_page: return []
	return super.desired_stream_pages()

func request_renderer(fixed: bool) -> void:
	if sample_active or not ready_world or renderer_request>=0 or renderer_switching or fixed==terrain_runtime.surface.fixed_trial: return
	renderer_request=int(fixed)
	renderer_button.disabled=true
	message("Arazi çizimi değiştiriliyor…")

func update_renderer_button() -> void:
	if not is_instance_valid(renderer_button): return
	renderer_button.text="Arazi: "+("Sabit mesh (deneysel)" if is_instance_valid(terrain_runtime.surface) and terrain_runtime.surface.fixed_trial else "Terrain3D")
	renderer_button.disabled=renderer_request>=0 or renderer_switching

func begin_renderer_switch() -> void:
	renderer_started_us=Time.get_ticks_usec()
	renderer_switching=true
	ready_world=false
	terrain_runtime.fixed_surface_trial=renderer_request==1
	renderer_request=-1
	terrain_runtime.configure(SEED,false,false,active_sector,true)
	for target: World in resident_pages():
		terrain_runtime.register_page(target)
		if stream_warm_pages.has(target.sector): terrain_runtime.set_page_visible(target.sector,false)
	update_renderer_button()

func set_bulk_mode(on: bool) -> void:
	if sample_active or renderer_switching or renderer_request>=0 or on==DiagPlants.bulk_default: return
	DiagPlants.bulk_default=on
	bulk_button.text="Bitki yükleme: "+("Toplu (deneysel)" if on else "Tekil")
	for target: World in resident_pages():
		var p:=target as DiagnosticPage
		if p.plants_requested:
			p.set_plants(false)
			p.set_plants(true)
			p.set_plant_shadows(bool(options.shadows))

const LOG_COMMIT="res://voxel3d/data/diagnostic_commit.json"
var options: Dictionary={"trees":true,"plants":true,"mobs":true,"shadows":true}
var terrain_only:=false
var restore_options: Dictionary={}
var mode_buttons: Dictionary={}
var settings_box: VBoxContainer
var measure_button: Button
var hud_on:=true
var heading:=0
var top_view:=false
var drag_index:=-1
var drag_origin:=Vector2.ZERO
var drag_motion:=Vector2.ZERO
var started_us:=0
var first_facts_us:=0
var first_terrain_us:=0
var first_ready_us:=0
var stage_error:=""
var sample_start:=0
var sample_last:=0
var sample_warm_until:=0
var sample_end:=0
var sample_frames: Array[float]=[]
var sample_rows: Array=[]
var sample_state: Dictionary={}
var sample_snapshot_due:=0
var sample_active:=false
var saved_log_path:=""
var mob_tick_calls:=0
var mob_render_calls:=0
var plant_tick_calls:=0
var stream_pumps:=0
var hud_due:=0
var commit_id:="unavailable"

func _ready() -> void:
	started_us=Time.get_ticks_usec()
	DiagPlants.bulk_default=false
	player.name="CameraStreamAnchor"
	add_child(player)
	# These inherited nodes are disabled and are never gameplay-ticked.
	clock.auto_tick=false
	needs.auto_tick=false
	add_child(clock)
	add_child(needs)
	clock.process_mode=Node.PROCESS_MODE_DISABLED
	needs.process_mode=Node.PROCESS_MODE_DISABLED
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#777f70")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	var daylight:=clock.light_level()
	env.environment.ambient_light_energy=0.30+daylight*0.32
	add_child(env)
	sun.rotation_degrees=Vector3(-38.0-daylight*28.0,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=daylight*0.82
	sun.directional_shadow_max_distance=28.0
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_enabled=true
	add_child(sun)
	add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=20.0
	camera.current=true
	add_child(terrain_runtime)
	terrain_runtime.fixed_saved_edits=Callable(self,"fixed_saved_surface_edits")
	if FileAccess.file_exists(LOG_COMMIT):
		var meta: Variant=JSON.parse_string(FileAccess.get_file_as_string(LOG_COMMIT))
		if meta is Dictionary: commit_id=str(meta.get("commit","unavailable"))
	make_diagnostic_ui()
	terrain_runtime.configure(SEED,false,false,Vector2i.ZERO,true)
	update_renderer_button()
	stream_worker=Thread.new()
	stream_worker_sector=Vector2i.ZERO
	stream_worker_epoch=stream_epoch
	var err:=stream_worker.start(Callable(World,"prepare_sector").bind(SEED,false,{},Vector2i.ZERO,terrain_runtime.cache,terrain_runtime.cache.epoch()),Thread.PRIORITY_LOW)
	if err!=OK:
		stream_worker=null
		stage_error="Arazi işçisi başlatılamadı."
		message(stage_error)
	place_camera()

func resident_pages() -> Array[World]:
	var pages: Array[World]=[]
	if is_instance_valid(world): pages.append(world)
	for target: World in stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	for target: World in stream_warm_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	return pages

func visible_pages_test() -> Array[World]:
	var pages: Array[World]=[]
	if is_instance_valid(world): pages.append(world)
	for target: World in stream_pages.values():
		if is_instance_valid(target): pages.append(target)
	return pages

func publish_diagnostic_page(key: Vector2i,prepared: Dictionary) -> World:
	var began:=Time.get_ticks_usec()
	var target:=DiagnosticPage.new()
	var offset:=key-active_sector
	target.position=Vector3(offset.x,0,offset.y)*S.SECTOR_METRES
	add_child(target)
	target.setup(SEED,false,{},false,key,prepared,true,terrain_runtime)
	var record:=page_state("surface",key,true)
	target.batch_static=true
	populate_start_resources(target,record,"surface")
	var rng:=RandomNumberGenerator.new()
	rng.seed=target.sector_seed
	for i: int in range(95): populate_random_resource(target,record,"surface",rng,i)
	target.batch_static=false
	# Fallen/branch generation depends on excluded old source geometry.
	target.set_pick_enabled(false)
	target.static_ready=true
	target.objects_root.visible=not terrain_only
	if not target.native_trees(bool(options.trees)):
		stage_error="Northern Forest kaynak paketi açılamadı."
		message(stage_error)
	target.set_plants(bool(options.plants))
	target.set_plant_shadows(bool(options.shadows))
	stream_event("diagnostic_publish",key,Time.get_ticks_usec()-began)
	return target

func drop_mobs(target: World) -> void:
	if not target.ecology.is_empty(): suspend_page_ecology(target)
	(target as DiagnosticPage).stop_diagnostic_nav()

func park_stream_page(key: Vector2i,target: World) -> void:
	drop_mobs(target)
	super.park_stream_page(key,target)

func update_window_membership() -> void:
	if not bool(options.mobs): return
	for target: World in visible_pages_test():
		if not target.ecology.is_empty() or page_distance_sq(target.sector)>MobConfig.SIM_FAR*MobConfig.SIM_FAR: continue
		var began:=Time.get_ticks_usec()
		var record:=page_state("surface",target.sector,true)
		var saved: Variant=record.get("mob_state",{}).get("actors") if record.has("mob_state") else null
		var dormant: Dictionary=saved.duplicate(true) if saved is Dictionary else {}
		target.player_cell=target.cell_at(target.to_local(player.global_position))
		build_page_ecology(target,record,Vector2i.ZERO,dormant,saved)
		stream_event("diagnostic_mobs",target.sector,Time.get_ticks_usec()-began)
		break

func pump_sector_stream() -> void:
	var began:=Time.get_ticks_usec()
	stream_pumps+=1
	if stream_worker!=null and not stream_worker.is_alive():
		var prepared: Variant=stream_worker.wait_to_finish()
		stream_worker=null
		if prepared is Dictionary and not prepared.is_empty() and stream_worker_epoch==stream_epoch:
			var key:=stream_worker_sector
			if not is_instance_valid(world):
				world=publish_diagnostic_page(key,prepared)
				first_facts_us=Time.get_ticks_usec()-started_us
				player.position=world.center(Vector2i.ZERO)
			elif desired_stream_pages().has(key):
				stream_pages[key]=publish_diagnostic_page(key,prepared)
				stream_prepared_count+=1
				stream_peak_pages=maxi(stream_peak_pages,stream_pages.size())
		elif not is_instance_valid(world):
			stage_error="Başlangıç arazisi hazırlanamadı."
			message(stage_error)
	if not is_instance_valid(world): return
	if renderer_request>=0 and stream_worker==null and terrain_runtime.worker==null:
		begin_renderer_switch()
	var wanted:=desired_stream_pages()
	prune_stream_pages(wanted)
	var view:=get_viewport().get_visible_rect().size
	var radius:=ceilf(clampf(camera.size*maxf(1.0,view.x/maxf(1.0,view.y))*0.75+20.0,float(S.VIEW_M),visual_stream_radius()))
	terrain_runtime.set_frame(active_sector,player.position,radius,MobConfig.SIM_FAR,camera,stream_worker==null and renderer_request<0)
	if stream_worker==null and renderer_request<0 and not renderer_switching:
		for key: Vector2i in wanted:
			if not stream_pages.has(key):
				request_sector_preview(key-active_sector)
				break
	for target: World in visible_pages_test():
		(target as DiagnosticPage).advance_plants()
	if world.terrain_ready(AABB(player.position-Vector3(0.2,0,0.2),Vector3(0.4,1,0.4)),false):
		if first_terrain_us==0: first_terrain_us=Time.get_ticks_usec()-started_us
		ready_world=true
		if renderer_switching:
			renderer_switching=false
			renderer_switch_us=Time.get_ticks_usec()-renderer_started_us
			update_renderer_button()
			message("Arazi çizimi hazır")
		if first_ready_us==0 and (world as DiagnosticPage).plants_ready and (not bool(options.mobs) or not world.ecology.is_empty()):
			first_ready_us=Time.get_ticks_usec()-started_us
			message("Sürükle: gez · +/−: yakınlık · ↻: yön")
	if ready_world: update_window_membership()
	stream_peak_pump_usec=maxi(stream_peak_pump_usec,Time.get_ticks_usec()-began)

func move_anchor(step: Vector2) -> void:
	if not ready_world or renderer_request>=0 or renderer_switching or step.is_zero_approx(): return
	var next:=player.position+Vector3(step.x,0,step.y)
	var d:=Vector2i(floori((next.x+32.0)/64.0),floori((next.z+32.0)/64.0))
	if d!=Vector2i.ZERO:
		var key:=active_sector+d
		var adjacent: World=stream_pages.get(key)
		var local:=next-Vector3(d.x,0,d.y)*64.0
		if not S.valid_sector(key) or not is_instance_valid(adjacent) or not adjacent.terrain_ready(AABB(local-Vector3(0.2,0,0.2),Vector3(0.4,1,0.4)),false):
			next.x=clampf(next.x,-31.8,31.8)
			next.z=clampf(next.z,-31.8,31.8)
		else:
			var before:=Time.get_ticks_usec()
			stream_pages.erase(key)
			stream_pages[active_sector]=world
			world=adjacent
			active_sector=key
			next=local
			for target: World in resident_pages():
				var rel:=target.sector-active_sector
				target.position=Vector3(rel.x,0,rel.y)*64.0
			stream_event("diagnostic_cross",key,Time.get_ticks_usec()-before)
	var support:=world.render_support_y(next)
	if not is_finite(support): return
	next.y=support
	player.position=next
	world.player_cell=world.cell_at(next)

func place_camera() -> void:
	var at:=player.position
	if top_view:
		var eye:=at+Vector3.UP*55
		if camera.position!=eye or camera.basis.z.dot(Vector3.UP)<0.99999:
			camera.position=eye
			camera.look_at(at,Vector3.FORWARD)
	else:
		var offset:=CAMERA_OFFSET.rotated(Vector3.UP,float(heading)*PI*0.5)
		var eye:=at+offset
		# Do not let a steep ridge put the free camera underground.
		var ground:=terrain_runtime.render_height(eye+Vector3(active_sector.x*64.0,0,active_sector.y*64.0)) if is_instance_valid(world) else NAN
		if is_finite(ground): eye.y=maxf(eye.y,ground+2.0)
		var back:=(eye-at-Vector3.UP*0.5).normalized()
		if camera.position!=eye or camera.basis.z.dot(back)<0.99999:
			camera.position=eye
			camera.look_at(at+Vector3.UP*0.5)

func _physics_process(delta: float) -> void:
	if not ready_world or not bool(options.mobs): return
	var pages:=visible_pages_test()
	var peers: Array[Node]=[]
	for target: World in pages:
		if not target.ecology.is_empty(): peers.append(target)
	var budget: Dictionary={"ai":MobConfig.DECISIONS_PER_TICK,"paths":MobConfig.PATH_REQUESTS_PER_TICK}
	for target: World in pages:
		if target.ecology.is_empty(): continue
		var runtime: MobRuntime=target.ecology.runtime
		target.nav_peers=peers
		var at:=target.to_local(player.global_position)
		target.player_cell=target.cell_at(at)
		target.pump_navigation()
		runtime.shared_budget=budget
		runtime.begin_step(delta,at)
		runtime.simulate(delta,at,100.0)
		runtime.shared_budget={}
		mob_tick_calls+=1
	window_decisions=MobConfig.DECISIONS_PER_TICK-int(budget.ai)
	window_paths=MobConfig.PATH_REQUESTS_PER_TICK-int(budget.paths)

func _process(delta: float) -> void:
	if not stage_error.is_empty(): return
	pump_sector_stream()
	var motion:=drag_motion.limit_length(1.0)
	var keys:=Vector2(float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	motion=(motion+keys).limit_length(1.0)
	var direction:=Vector3(motion.x,0,motion.y).rotated(Vector3.UP,float(heading)*PI*0.5+PI*0.25)
	move_anchor(Vector2(direction.x,direction.z)*12.0*minf(delta,0.1))
	place_camera()
	var budget: Dictionary={"poses":MobConfig.POSES_PER_FRAME}
	for target: World in visible_pages_test():
		var actors: Dictionary={}
		if bool(options.mobs) and not target.ecology.is_empty():
			var runtime: MobRuntime=target.ecology.runtime
			runtime.shared_budget=budget
			runtime.begin_render(delta,target.to_local(player.global_position),camera,target.global_position)
			runtime.render(delta,Engine.get_physics_interpolation_fraction(),false)
			runtime.shared_budget={}
			mob_render_calls+=1
			if is_instance_valid(target.vegetation) and target.vegetation.contacts_due(delta): actors=runtime.contact_positions()
		if bool(options.plants) and is_instance_valid(target.vegetation) and (target as DiagnosticPage).plants_ready:
			target.vegetation.tick(delta,actors,camera)
			plant_tick_calls+=1
	window_poses=MobConfig.POSES_PER_FRAME-int(budget.poses)
	advance_measurement()
	var now:=Time.get_ticks_usec()
	if now>=hud_due:
		hud_due=now+500000
		hud.text="TAMU · ARAZİ TESTİ   "+str(active_sector)+"\nFPS %d · %d m · %d sayfa" % [Engine.get_frames_per_second(),int(camera.size),1+stream_pages.size()]
		if not ready_world: message("Arazi yükleniyor… %d sn" % int((now-started_us)/1000000))
		elif sample_active: message("Ölçüm: %d sn" % maxi(0,ceili(float(sample_end-now)/1000000.0)))

func set_options(next: Dictionary,only: bool=false) -> void:
	if sample_active or renderer_switching or renderer_request>=0: return
	var before:=options.duplicate()
	options=next.duplicate()
	terrain_only=only
	sun.shadow_enabled=bool(options.shadows)
	for target: World in resident_pages():
		var p:=target as DiagnosticPage
		if before.trees!=options.trees and not p.native_trees(bool(options.trees)): stage_error="Native ağaç paketi eksik"
		p.set_plants(bool(options.plants))
		p.set_plant_shadows(bool(options.shadows))
		p.objects_root.visible=not only
		if not bool(options.mobs): drop_mobs(target)
	if not bool(options.trees): VoxelTrees.northern_library=null
	if not bool(options.mobs):
		window_decisions=0
		window_paths=0
		window_poses=0
	update_buttons()

func toggle_mode(key: String) -> void:
	var next:=options.duplicate()
	next[key]=not bool(next[key])
	set_options(next,false)

func toggle_terrain_only() -> void:
	if terrain_only:
		set_options(restore_options,false)
	else:
		restore_options=options.duplicate()
		set_options({"trees":false,"plants":false,"mobs":false,"shadows":false},true)

func update_buttons() -> void:
	var labels: Dictionary={"trees":"Ağaçlar","plants":"Bitkiler","mobs":"Moblar","shadows":"Gölgeler"}
	for key: String in mode_buttons:
		mode_buttons[key].text=labels[key]+": "+("Açık" if bool(options[key]) else "Kapalı")

func make_diagnostic_ui() -> void:
	var layer:=CanvasLayer.new()
	add_child(layer)
	var outer:=MarginContainer.new()
	layer.add_child(outer)
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	for side: String in ["left","right","top","bottom"]: outer.add_theme_constant_override("margin_"+side,12)
	var col:=VBoxContainer.new()
	col.mouse_filter=Control.MOUSE_FILTER_IGNORE
	outer.add_child(col)
	hud=Label.new()
	hud.add_theme_font_size_override("font_size",19)
	hud.add_theme_color_override("font_outline_color",Color.BLACK)
	hud.add_theme_constant_override("outline_size",5)
	col.add_child(hud)
	notice=Label.new()
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_outline_color",Color.BLACK)
	notice.add_theme_constant_override("outline_size",5)
	col.add_child(notice)
	var spacer:=Control.new()
	spacer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical=Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	settings_box=VBoxContainer.new()
	col.add_child(settings_box)
	var row:=HBoxContainer.new()
	settings_box.add_child(row)
	for key: String in ["trees","plants","mobs","shadows"]:
		if key=="mobs":
			row=HBoxContainer.new()
			settings_box.add_child(row)
		mode_buttons[key]=button(row,key,func(): toggle_mode(key))
	button(settings_box,"Yalnız arazi / geri",toggle_terrain_only)
	renderer_button=button(settings_box,"Arazi: Terrain3D",func():
		if is_instance_valid(terrain_runtime.surface): request_renderer(not terrain_runtime.surface.fixed_trial))
	bulk_button=button(settings_box,"Bitki yükleme: Tekil",func(): set_bulk_mode(not DiagPlants.bulk_default))
	update_buttons()
	var controls:=HBoxContainer.new()
	col.add_child(controls)
	button(controls,"Ayar",func(): settings_box.visible=not settings_box.visible)
	button(controls,"−",func(): camera.size=minf(24.0,camera.size+2.0))
	button(controls,"+",func(): camera.size=maxf(14.0,camera.size-2.0))
	button(controls,"↻",func(): heading=posmod(heading+1,4))
	button(controls,"Üst",func(): top_view=not top_view)
	button(controls,"FPS",func(): hud.visible=not hud.visible)
	measure_button=button(col,"15 sn ölç ve LOG kaydet",func():
		if sample_active: finish_measurement(false)
		elif ready_world: start_measurement())

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and drag_index<0:
			drag_index=event.index
			drag_origin=event.position
		elif not event.pressed and event.index==drag_index:
			drag_index=-1
			drag_motion=Vector2.ZERO
	elif event is InputEventScreenDrag and event.index==drag_index:
		drag_motion=((event.position-drag_origin)/75.0).limit_length(1.0)
	elif OS.get_name()!="Android" and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_index=100
			drag_origin=event.position
		else:
			drag_index=-1
			drag_motion=Vector2.ZERO
	elif OS.get_name()!="Android" and event is InputEventMouseMotion and drag_index==100:
		drag_motion=((event.position-drag_origin)/75.0).limit_length(1.0)

func actual_counts() -> Dictionary:
	var result: Dictionary={"player_visual_nodes":player.get_child_count(),"old_tree_sources":VoxelTrees.sources.size(),"old_hybrid_meshes":VoxelTrees.Hybrid.cache.size(),"old_tree_bakes":VoxelTrees.baked.size(),"old_wood_bakes":VoxelTrees.wood_baked.size(),"old_fallen_meshes":VoxelTrees.fallen_cache.size(),"old_branch_meshes":VoxelTrees.branch_cache.size(),"old_tree_batches":0,"native_instances":0,"native_groups":0,"plants":0,"plant_batches":0,"plant_pools":0,"plant_shadow_batches_visible":0,"ground_decor":0,"mob_actors":0,"mob_providers":0,"mob_bodies":0,"nav_jobs":0,"nav_pending":0,"nav_indices_running":0,"missing_trees":{},"mob_tick_calls":mob_tick_calls,"mob_render_calls":mob_render_calls,"plant_tick_calls":plant_tick_calls,"stream_pumps":stream_pumps}
	result["renderer"]="fixed" if is_instance_valid(terrain_runtime.surface) and terrain_runtime.surface.fixed_trial else "native"
	result["bulk_plants"]=DiagPlants.bulk_default
	result["plant_publish_us"]=0
	result["plant_publish_peak_us"]=0
	result["mob_metrics"]={}
	for target: World in resident_pages():
		var p:=target as DiagnosticPage
		result.old_tree_batches+=p.tree_batches.size()
		result.native_instances+=p.native_count
		result.native_groups+=p.native_groups
		result.ground_decor+=p.decoration_count
		result.nav_jobs+=p.nav_jobs.size()
		result.nav_pending+=p.nav_pending.size()
		result.nav_indices_running+=int(p.nav_index_job!=null)
		result.missing_trees[str(p.sector)]=p.missing_trees()
		for body: Node3D in p.objects.values():
			if is_instance_valid(body) and not MobConfig.instance_species(str(body.get_meta("id","")),"surface").is_empty(): result.mob_bodies+=1
		if is_instance_valid(p.vegetation):
			result.plant_publish_us+=p.vegetation.publish_usec
			result.plant_publish_peak_us=maxi(int(result.plant_publish_peak_us),p.vegetation.publish_peak_usec)
			result.plants+=p.vegetation.plant_count
			result.plant_batches+=p.vegetation.batches.size()
			result.plant_pools+=int(is_instance_valid(p.vegetation.pool_node))
			for row: Dictionary in p.vegetation.batches.values(): result.plant_shadow_batches_visible+=int(row.shadows.is_visible_in_tree())
		if not p.ecology.is_empty():
			result.mob_metrics[str(p.sector)]=p.ecology.runtime.metrics()
			result.mob_actors+=p.ecology.runtime.records.size()
			result.mob_providers+=p.ecology.groups.size()+1
	return result

func start_measurement() -> void:
	if not ready_world or sample_active or renderer_request>=0 or renderer_switching: return
	settings_box.hide()
	sample_active=true
	sample_frames.clear()
	sample_rows.clear()
	sample_state=actual_counts()
	sample_start=Time.get_ticks_usec()
	sample_warm_until=sample_start+2000000
	sample_end=sample_warm_until+15000000
	sample_snapshot_due=sample_warm_until
	sample_last=0
	saved_log_path=""
	measure_button.text="Ölçümü bitir / LOG"
	message("2 sn ısınma · sonra 15 sn ölçüm")

func advance_measurement() -> void:
	if not sample_active: return
	var now:=Time.get_ticks_usec()
	if now<sample_warm_until: return
	if sample_last>0: sample_frames.append(float(now-sample_last)/1000.0)
	sample_last=now
	if now>=sample_snapshot_due:
		sample_snapshot_due=now+500000
		sample_rows.append({"t_ms":float(now-sample_warm_until)/1000.0,"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,"draws":perf_probe.monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"triangles":perf_probe.monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"ram_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"video_bytes":perf_probe.monitor(Performance.RENDER_VIDEO_MEM_USED),"texture_bytes":perf_probe.monitor(Performance.RENDER_TEXTURE_MEM_USED),"counts":actual_counts(),"sector":str(active_sector),"anchor":str(player.position),"terrain":terrain_runtime.statistics()})
	if now>=sample_end: finish_measurement(true)

func finish_measurement(complete: bool) -> void:
	if not sample_active: return
	sample_active=false
	measure_button.text="15 sn ölç ve LOG kaydet"
	var elapsed:=maxf(0.0,float(Time.get_ticks_usec()-sample_warm_until)/1000000.0)
	var durations:=sample_frames.duplicate()
	durations.sort()
	var sum:=0.0
	for x: float in durations: sum+=x
	var valid:=complete and elapsed>=15.0 and durations.size()>=30
	perf_probe.report={"kind":"TAMU_DIAGNOSTIC_15S","commit":commit_id,"complete":valid,"sample_seconds":elapsed,"frame_count":durations.size(),"fps":float(durations.size())*1000.0/sum if sum>0 else null,"frame_ms":{"p50":perf_probe.percentile(durations,0.50) if not durations.is_empty() else null,"p95":perf_probe.percentile(durations,0.95) if not durations.is_empty() else null,"p99":perf_probe.percentile(durations,0.99) if not durations.is_empty() else null,"max":durations[-1] if not durations.is_empty() else null},"options":options.duplicate(),"renderer":"fixed" if terrain_runtime.surface.fixed_trial else "native","renderer_switch_us":renderer_switch_us,"bulk_plants":DiagPlants.bulk_default,"terrain_only":terrain_only,"zoom":camera.size,"heading":heading,"top":top_view,"resolution":str(get_viewport().get_visible_rect().size),"device":{"os":OS.get_name(),"model":OS.get_model_name(),"cpu":OS.get_processor_name(),"gpu":RenderingServer.get_video_adapter_name(),"driver":RenderingServer.get_video_adapter_api_version(),"gpu_time":"unavailable on Compatibility; memory monitors null if unsupported"},"startup_us":{"facts":first_facts_us,"terrain":first_terrain_us,"components":first_ready_us},"start_counts":sample_state,"end_counts":actual_counts(),"samples":sample_rows.duplicate(true),"stream_events":stream_events.duplicate(true),"stream_cache":{"hits":stream_cache_hits,"misses":stream_cache_misses,"parks":stream_cache_parks,"evictions":stream_cache_evictions,"peak_pump_us":stream_peak_pump_usec},"limitations":["no player actor, no normal save reads/writes, no old tree fallback","unmapped adult/age IDs and fallen candidate slots listed; loose branches omitted without old geometry","fixed time of day; mob AI observes camera anchor as proximity reference only","no physical device GPU timing claim","null monitor means unavailable or unsupported/zero"] }
	perf_probe.public_name=""
	perf_probe.download_path=""
	var filename:=perf_probe.next_public_name()
	if OS.get_name()=="Android":
		if perf_probe.save_public():
			saved_log_path=perf_probe.download_path
			message("LOG: "+saved_log_path)
		else: export_performance_probe()
	else:
		var output:=OS.get_environment("DIAGNOSTIC_OUT")
		if output.is_empty(): output=OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		if output.is_empty() or not DirAccess.dir_exists_absolute(output): output=ProjectSettings.globalize_path("user://")
		var path:=output.path_join(filename)
		if perf_probe.write(path):
			saved_log_path=path
			message("LOG: "+path)
		else: message("LOG yazılamadı: "+perf_probe.last_export_error)
	print("TAMU_DIAGNOSTIC_LOG ",saved_log_path," valid=",valid)
