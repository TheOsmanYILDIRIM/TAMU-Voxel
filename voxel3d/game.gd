extends Node3D
const World = preload("res://voxel3d/world.gd")
const PerfProbe = preload("res://voxel3d/performance_probe.gd")
var perf_probe := PerfProbe.new()
const VoxelTrees = preload("res://voxel3d/voxel_trees.gd")
const CharacterVisual = preload("res://voxel3d/character.gd")
const AmbientDirector = preload("res://voxel3d/o01_ambient_director.gd")
const SWIM_DEPTH := 0.63
const TREAD_DEPTH := 1.45
const WoodlandDeerPopulation = preload("res://voxel3d/woodland_deer_population.gd")
const KabukSirtiPopulation = preload("res://voxel3d/kabuk_sirti_population.gd")
const Hunting = preload("res://voxel3d/hunting.gd")
const MobConfig = preload("res://voxel3d/mob_config.gd")
const SWIM_SPEED := MobConfig.PLAYER_SWIM
const MobRuntime = preload("res://voxel3d/mob_runtime.gd")
var mob_runtime: MobRuntime
var enemy_records: Dictionary = {}
const Appearance = preload("res://voxel3d/appearance.gd")
const Customization = preload("res://voxel3d/character_customization.gd")
const TaskabukPreview = preload("res://voxel3d/taskabuk_preview.gd")
const TaskabukImpostorPreview = preload("res://voxel3d/taskabuk_impostor_preview.gd")
const YosunPreview = preload("res://voxel3d/yosun_gezgincigi_preview.gd")
const S = preload("res://voxel3d/scale.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const Inventory = preload("res://scripts/inventory_bridge.gd")
const Crafting = preload("res://scripts/crafting_adapter.gd")
const Quests = preload("res://scripts/quest_bridge.gd")
const SEED := 20261205
const RANGE := 2.8
var inventory := Inventory.new(4, 4)
var crafting := Crafting.new(inventory)
var quests := Quests.new()
var clock := DayNightClock.new()
var needs := SurvivalStats.new()
var world: World
const TerrainRuntime=preload("res://voxel3d/tamu3d_runtime.gd")
var terrain_runtime:=TerrainRuntime.new()
var wildlife: WoodlandDeerPopulation
var armored_wildlife: KabukSirtiPopulation
var prey_groups: Array[Node] = []
# Serialized records awaiting a legal materialization site; no Node, AI or
# second live health authority. Retry only on an explicit region rebuild.
var dormant_mobs: Dictionary = {}
var population_day := -1
var population_cursor := 0
var population_hunter_cursor := 0
var population_search: Dictionary={}
const POPULATION_SLICE_ATTEMPTS := 6
const POPULATION_SLICE_USEC := 2000
const POPULATION_PENDING := "__pending"
var population_live: Dictionary={}
var population_adults: Dictionary={}
var population_occupied: Dictionary={}
var population_prey := 0
var population_passes := 0
var population_site_checks := 0
# Optional bounded counters for headless population observation only.
var observe_births := false
var birth_outcomes: Dictionary={}

var hunting: Hunting
# V3 remains an explicit regression mode only; new games use isolated V4 saves.
var legacy_generation := false
var player := Node3D.new()
var player_visual: Node3D
var player_character: CharacterVisual
var ambient := AmbientDirector.new()
var ambient_threat := false
var ambient_threat_yaw := NAN
var ambient_heard := 0.0
var ambient_step_distance := 0.0
var ambient_water_weight := 0.0
var ambient_water_surface := 0.0
var ambient_water_clip := "swim"
var ambient_water_time := 0.0
var build_visual_time := -1.0
var build_visual_target := Vector3.ZERO
var hurt_visual_time := -1.0
var death_visual_time := -1.0
var death_visual_done := false
var death_start_q: Array[Quaternion] = []
var death_start_p := Vector3.ZERO
var character_appearance := Appearance.defaults()
var customization_layer: CanvasLayer
var customization_was_paused := false
var motion_previous := Vector3.ZERO
var visual_height := 0.0
var camera_focus := Vector3.ZERO
const CAMERA_DEAD_ZONE := 0.55
const CAMERA_FOLLOW_RATE := 4.0
const CAMERA_HEIGHT_RATE := 1.8
const VISUAL_HEIGHT_RATE := 12.0
var enemy_visual: Node3D
var enemy_previous := Vector3.ZERO
var enemy_visual_height := 0.0
var enemy_nav_cell := Vector2i.ZERO
var enemy_target_cell := Vector2i.ZERO
var visibility_timer := 0.0
var lighting_timer := 0.0
const CAMERA_OFFSET := Vector3(17,17.4,17)
# A steeper cave-only view keeps nearby rock walls from hiding the actor.
const CAVE_CAMERA_OFFSET := Vector3(17,54,17)
var performance_hud: Label
var performance_elapsed := 0.0
var performance_frames := 0
var performance_worst := 0.0
var performance_last_usec: int = 0
var camera := Camera3D.new()
var sun := DirectionalLight3D.new()
var env := WorldEnvironment.new()
var hud: Label
var notice: Label
var context: Button
var overlay: VBoxContainer
var selected := ""
var route := PackedVector2Array()
var player_path_token := -1
var player_path_revision := -1
var player_path_origin := Vector2i.ZERO
var player_prefix_count := 0
var player_prefix_end := Vector2i.ZERO
var player_targets: Array[Vector2i] = []
var enemy_path_token := -1
var placement := ""
var rotation_steps := 0
var preview: MeshInstance3D
var pending_cell := Vector2i.ZERO
var pending_valid := false
var select_marker: MeshInstance3D
var region := "surface"
var regions: Dictionary = {"surface":{"edits":{},"removed":{},"placed":[]}, "cave":{"edits":{},"removed":{},"placed":[]}}
# Origin saves keep their old schema. Other local IDs are qualified by page.
var active_sector := Vector2i.ZERO
var streamed_regions: Dictionary={}
var surface_return := Vector2i.ZERO
var return_sector := Vector2i.ZERO
var sector_preview: World
# At a corner, keep both side pages and their diagonal. One worker and
# one incremental static builder, at most three preview nodes in memory.
# The gameplay circle is independent of the backing page lattice.
# 120 m maximum visual radius intersects at most 24 other 64 m pages.
const MAX_STREAM_PREVIEWS := 24
var window_cursor := 0
var window_calendar_cursor := 0
var window_visual_radius := MobConfig.STATIC_RADIUS
var window_simulated_pages := 0
var window_decisions := 0
var window_paths := 0
var window_poses := 0
var window_peak_decisions := 0
var window_peak_paths := 0
var window_peak_poses := 0
var stream_pages: Dictionary={}
# Completed pages leave the visible set but retain their scene and ecology.
const MAX_WARM_PAGES := 3
var stream_warm_pages: Dictionary={}
var stream_cache_hits := 0
var stream_cache_misses := 0
var stream_cache_parks := 0
var stream_cache_evictions := 0
var stream_cache_peak := 0
var stream_cache_peak_reuse_usec := 0
var stream_ecology_provider_peak: Dictionary={}
var stream_events: Array=[]
var preview_build_page: World
var stream_peak_pages := 0
var preview_sector := Vector2i.ZERO
var stream_worker: Thread
var stream_worker_sector := Vector2i.ZERO
var stream_worker_epoch := -1
var stream_epoch := 0
var queued_cross := Vector2i.ZERO
var cross_target := Vector2i(999,999)
var stream_peak_workers := 0
var stream_prepared_count := 0
var stream_last_activation_usec := 0
var preview_build_stage := 0
var preview_build_cursor := 0
var preview_build_record: Dictionary={}
var preview_build_rng := RandomNumberGenerator.new()
var preview_held: Array[Vector2i]=[]
var preview_peak_slice_usec := 0
var preview_stage_peaks: Dictionary={}
var preview_stage_total: Dictionary={}
var preview_stage_calls: Dictionary={}
var preview_fallen_attempt := 0
var preview_fallen_site := 0
var preview_branch_parents: Array=[]
var preview_branch_records: Array=[]
var preview_branch_saved := false
var preview_branch_initialized := false
var stream_last_frame := -1
var stream_peak_pump_usec := 0
var stream_peak_publish_usec := 0
var stream_peak_ecology_usec := 0
var stream_ecology_target: World
const STREAM_ECOLOGY_SLICE_USEC := 3000
var stream_ecology_slice_peak_usec := 0
var stream_ecology_slices := 0
var stream_ecology_started_usec := 0
var stream_peak_prune_usec := 0
const STATIC_SLICE_USEC := 2000
var seam_direction := Vector2i.ZERO
var seam_after := Vector2i(999,999)
var hp: float = 100.0
var xp: int = 0
var stat_points: int = 0
var strength: int = 0
var serial: int = 0
var harvest: Dictionary = {}
var enemy: StaticBody3D
var enemy_hp: int = 30
var enemy_mode := "roam"
var enemy_timer: float = 0.0
var enemy_route := PackedVector2Array()
var enemy_repath: float = 0.0
var enemy_nav_revision: int = -1
var attack_cooldown: float = 0.0
var paused_game := false
var ready_world := false
# Boot opts in; direct main-scene fixtures retain their synchronous entry contract.
var startup_async:=false
var startup_in_progress:=false
var startup_error: String=""
var startup_worker: Thread
var startup_prebake_stats: Dictionary={}
var startup_phase: String=""
var tree_bake_finished := false
var tree_bake_ok := false
var refresh_timer: float = 0.0
var death := false

func _ready() -> void:
	clock.auto_tick = false
	needs.auto_tick = false
	needs.hunger_per_sec = 0.12
	needs.thirst_per_sec = 0.20
	clock.day_length_sec = 480.0
	add_child(clock)
	add_child(needs)
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#777f70")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#e0dfca")
	env.environment.ambient_light_energy = 0.65
	add_child(env)
	sun.rotation_degrees = Vector3(-48, -40, 0)
	sun.light_color = Color("#fff0d5")
	sun.directional_shadow_max_distance = 28.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_enabled = true
	add_child(sun)
	add_child(player)
	add_child(camera)
	add_child(terrain_runtime)
	terrain_runtime.fixed_saved_edits=Callable(self,"fixed_saved_surface_edits")
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 20.0
	camera.current = true
	make_ui()
	if startup_async and not terrain_runtime.headless:
		startup_in_progress=true
		call_deferred("_prepare_initial_world")
	else:
		switch_region("surface", Vector2i.ZERO)
		call_deferred("_prepare_tree_impostors")
	crafting.craft_finished.connect(func(result: Dictionary):
		if result.get("ok", false):
			award_xp(4)
		message("Üretim: " + String(result.get("status", ""))))
	if not startup_in_progress: refresh()

# Prepare finite immutable facts on the existing renderer worker. The
# center's derived ecology/water is built using the normal stream worker API.
func _prepare_initial_world() -> void:
	startup_phase="prebake"
	terrain_runtime.configure(SEED,false,legacy_generation,Vector2i.ZERO,true)
	if not terrain_runtime.request_prebake(Vector2i.ZERO,0 if legacy_generation else 1):
		startup_error="Arazi ön hazırlığı başlatılamadı."
		startup_in_progress=false
		return
	terrain_runtime.set_frame(Vector2i.ZERO,Vector3.ZERO,38.0,MobConfig.SIM_FAR,camera,true)
	while is_inside_tree():
		var progress: Dictionary=terrain_runtime.statistics().prebake
		if int(progress.total)>0 and int(progress.done)==int(progress.total) and not bool(progress.worker):
			startup_prebake_stats=progress.duplicate(true)
			break
		await get_tree().process_frame
	if not is_inside_tree(): return
	terrain_runtime.set_frame(Vector2i.ZERO,Vector3.ZERO,38.0,MobConfig.SIM_FAR,camera,false)
	startup_phase="center"
	var prepared: Dictionary={}
	if not legacy_generation:
		var delta: Dictionary=page_state("surface",Vector2i.ZERO)["edits"].duplicate(true)
		startup_worker=Thread.new()
		var err:=startup_worker.start(Callable(World,"prepare_sector").bind(SEED,false,delta,Vector2i.ZERO,terrain_runtime.cache,terrain_runtime.cache.epoch()),Thread.PRIORITY_LOW)
		if err!=OK:
			startup_worker=null
			startup_error="Başlangıç sektörü işçisi başlatılamadı."
			startup_in_progress=false
			return
		while startup_worker.is_alive(): await get_tree().process_frame
		var result: Variant=startup_worker.wait_to_finish()
		startup_worker=null
		if not result is Dictionary or result.is_empty():
			startup_error="Başlangıç sektörü hazırlanamadı."
			startup_in_progress=false
			return
		prepared=result
	startup_phase="world"
	switch_region("surface",Vector2i.ZERO,true,Vector2i.ZERO,null,prepared,true)
	startup_in_progress=false
	startup_phase="render"
	if not ready_world:
		startup_error="Dünya başlatılamadı."
		return
	call_deferred("_prepare_tree_impostors")
	refresh()
	if not legacy_generation: terrain_runtime.request_prebake(Vector2i.ZERO,2)
	print("TAMU_STARTUP_PREBAKE ",JSON.stringify(startup_prebake_stats))

func _prepare_tree_impostors() -> void:
	if DisplayServer.get_name() == "headless":
		tree_bake_finished = true
		return
	tree_bake_ok = await VoxelTrees.prepare(self)
	tree_bake_finished = true
	if is_instance_valid(world):
		world.refresh_tree_impostors()
		world.update_tree_visibility(camera.position,player_visual.global_position)
		for target: World in stream_pages.values():
			if target.static_ready: target.refresh_tree_impostors()
		apply_lighting()

# Renderer-only lookup; does not create a record or mutate saved edits.
func fixed_saved_surface_edits(page: Vector2i) -> Dictionary:
	return page_state("surface",page).get("edits",{})

func page_state(layer: String,page: Vector2i,create: bool=false) -> Dictionary:
	if page==Vector2i.ZERO: return regions[layer]
	var key := S.sector_key(layer,page)
	if not streamed_regions.has(key) and create:
		streamed_regions[key]={"edits":{},"removed":{},"placed":[]}
	return streamed_regions.get(key,{"edits":{},"removed":{},"placed":[]})

func state() -> Dictionary:
	return page_state(region,active_sector,true)

func reset_preview_builder() -> void:
	preview_build_page=null
	preview_build_stage=0; preview_build_cursor=0
	preview_build_record.clear(); preview_held.clear()
	preview_fallen_attempt=0; preview_fallen_site=0
	preview_branch_parents.clear(); preview_branch_records=[]
	preview_branch_initialized=false; preview_branch_saved=false

func sync_stream_neighbors() -> void:
	if not is_instance_valid(world): return
	world.neighbors.clear()
	for key: Vector2i in stream_pages:
		var target: World=stream_pages[key]
		if is_instance_valid(target): world.neighbors[key-active_sector]=target
	world.neighbor=sector_preview
	world.neighbor_direction=preview_sector-active_sector if is_instance_valid(sector_preview) else Vector2i.ZERO

func select_stream_preview(page: Vector2i) -> void:
	sector_preview=stream_pages.get(page)
	preview_sector=page if is_instance_valid(sector_preview) else Vector2i.ZERO
	sync_stream_neighbors()

func discard_preview(keep: World=null,retain: bool=false,next_page: Vector2i=Vector2i.ZERO,preserve: bool=true) -> void:
	if is_instance_valid(stream_ecology_target):
		if stream_ecology_target==keep: finish_stream_ecology()
		elif not retain: cancel_stream_ecology()
	if not retain:
		for cached: World in stream_warm_pages.values():
			if is_instance_valid(cached):
				if preserve: save_page_ecology(cached)
				cached.free()
		stream_warm_pages.clear()
	if is_instance_valid(world):
		world.neighbor=null
		world.neighbor_direction=Vector2i.ZERO
		world.neighbors.clear()
	for key: Vector2i in stream_pages.keys():
		var target: World=stream_pages[key]
		if target==keep:
			stream_pages.erase(key)
			continue
		if retain and is_instance_valid(target) and target.static_ready: continue
		if is_instance_valid(target):
			if preserve: save_page_ecology(target)
			target.free()
		stream_pages.erase(key)
	sector_preview=null
	reset_preview_builder()

func retire_active_page() -> World:
	var retired := world
	retired.disable_viewer()
	if is_instance_valid(select_marker): select_marker.free()
	if is_instance_valid(preview): preview.free()
	if not retired.ecology.is_empty():
		retired.ecology["population"]=capture_population_context()
		var id := MobConfig.initial_id("core:legacy_enemy",0,region)
		if is_instance_valid(enemy):
			retired.objects.erase(id)
			enemy.free()
		var runtime: MobRuntime=retired.ecology["runtime"]
		for i: int in range(runtime.sources.size()-1,-1,-1):
			if runtime.sources[i]["profile"]=="enemy": runtime.sources.remove_at(i)
		runtime.begin_step(0.0,retired.to_local(player.global_position))
	retired.object_revision+=1
	retired.set_pick_enabled(false)
	if is_instance_valid(retired.vegetation): retired.vegetation.reset_contacts()
	retired.prepared_branches=state().get("branches",[]).duplicate(true)
	retired.static_ready=true
	return retired

func switch_region(next: String, spawn: Vector2i,preserve_population: bool=true,page: Vector2i=Vector2i.ZERO,prepared_world: World=null, initial_facts: Dictionary={}, reuse_initial_runtime: bool=false) -> void:
	var prepared_static := is_instance_valid(prepared_world) and prepared_world.static_ready
	var same_layer := prepared_static and ready_world and next==region and preserve_population
	var old_page := active_sector
	var retired: World=null
	if preserve_population and ready_world and not legacy_generation:
		state()["mob_state"]=capture_mob_state()
	stream_epoch+=1
	discard_preview(prepared_world,same_layer,page,preserve_population)
	if same_layer: retired=retire_active_page()
	queued_cross=Vector2i.ZERO
	cross_target=Vector2i(999,999)
	seam_direction=Vector2i.ZERO; seam_after=Vector2i(999,999)
	ready_world = false
	player_path_token=-1
	player_targets.clear()
	enemy_path_token=-1
	route.clear()
	selected = ""
	placement = ""
	harvest.clear()
	preview = null
	pending_valid = false
	select_marker = null
	enemy = null
	enemy_visual = null
	wildlife = null
	armored_wildlife = null
	prey_groups.clear()
	population_day=-1; population_cursor=0; population_hunter_cursor=0; population_search={}
	hunting = null
	mob_runtime = null
	enemy_records.clear()
	enemy_route.clear()
	enemy_repath = 0.0
	enemy_nav_revision = -1
	if is_instance_valid(world) and world!=retired:
		world.free()
	region = next
	active_sector=Vector2i.ZERO if legacy_generation else page
	terrain_runtime.configure(SEED+(71 if next=="cave" else 0),next=="cave",legacy_generation,active_sector,not same_layer and not reuse_initial_runtime)
	dormant_mobs=state().get("mob_state",{}).get("actors",{}).duplicate(true) if not legacy_generation else {}
	# Old V4 automatic test enemies are retired on entry; test actors are session-local.
	if not legacy_generation: dormant_mobs.erase(MobConfig.initial_id("core:legacy_enemy",0,region))
	var saved_actors: Variant=dormant_mobs if not legacy_generation and state().has("mob_state") else null
	if is_instance_valid(prepared_world):
		world=prepared_world
		world.position=Vector3.ZERO
		world.enable_viewer()
		world.set_pick_enabled(true)
	else:
		world = World.new()
		add_child(world)
		world.setup(SEED + (71 if next == "cave" else 0), next == "cave", state()["edits"], legacy_generation,active_sector,initial_facts,false,terrain_runtime)
	select_marker = make_marker(Color(1.0,0.8,0.18,0.7))
	select_marker.hide()
	if not same_layer:
		for child: Node in player.get_children():
			child.free()
		player_visual = Node3D.new()
		player.add_child(player_visual)
		player_character = null
		ambient=AmbientDirector.new()
		ambient_threat=false
		ambient_threat_yaw=NAN
		ambient_heard=0.0
		ambient_step_distance=0.0
		ambient_water_weight=0.0
		ambient_water_time=0.0
		build_visual_time=-1.0
		hurt_visual_time=-1.0
		death_visual_time=-1.0
		death_visual_done=false
		death_start_q.clear()
		if legacy_generation:
			# Minimal recognisable TAMU core, not final character art.
			var sphere := SphereMesh.new()
			sphere.radius = 0.38
			sphere.height = 0.76
			sphere.radial_segments = 12
			sphere.rings = 6
			var mesh := MeshInstance3D.new()
			mesh.mesh = sphere
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color("#53616a")
			mat.roughness = 0.65
			mesh.material_override = mat
			mesh.position.y = 0.8
			player_visual.add_child(mesh)
			var core := MeshInstance3D.new()
			var inner := SphereMesh.new()
			inner.radius=0.24
			inner.height=0.48
			inner.radial_segments=12
			inner.rings=6
			core.mesh=inner
			var glow := StandardMaterial3D.new()
			glow.albedo_color=Color("#67d9dd")
			glow.emission_enabled=true
			glow.emission=Color("#3ebbc9")
			glow.emission_energy_multiplier=0.65
			core.material_override=glow
			core.position=Vector3(0.23,0.89,0.23)
			player_visual.add_child(core)
		else:
			player_character = CharacterVisual.new()
			player_visual.add_child(player_character)
			Appearance.apply(player_character.rig,character_appearance)
		if next=="cave" and not legacy_generation:
			var lamp := OmniLight3D.new()
			lamp.light_color=Color("#d2deea")
			lamp.light_energy=0.7
			lamp.omni_range=6.0
			lamp.position.y=1.3
			lamp.shadow_enabled=false
			player_visual.add_child(lamp)
	if prepared_static:
		if next=="surface" and not state().has("branches"): state()["branches"]=world.prepared_branches.duplicate(true)
		populate_enemy()
	else:
		populate()
		world.batch_static=true
		for value: Variant in state()["placed"]:
			world.add_structure(String(value["id"]), String(value["kind"]), Vector2i(int(value["x"]),int(value["z"])), int(value["rotation"]))
		world.batch_static=false
		if next=="surface":
			var held := hold_saved_branches(world,state())
			populate_fallen(spawn)
			for p: Vector2i in held: world.reserved.erase(p)
			populate_branches()
	if not world.passable(spawn):
		spawn = Vector2i.ZERO
	player.position = world.center(spawn)
	world.player_cell = spawn
	if next=="surface" and not legacy_generation:
		if world.ecology.is_empty():
			var population_anchor := spawn if active_sector==Vector2i.ZERO else Vector2i.ZERO
			build_page_ecology(world,state(),population_anchor,dormant_mobs,saved_actors)
		bind_page_ecology(world)
		if state().has("mob_state") or dormant_mobs.has(MobConfig.initial_id("core:legacy_enemy",0,region)): restore_saved_enemy()
	elif saved_actors is Dictionary: restore_saved_enemy()
	setup_mob_runtime()
	world.rebuild_navigation()
	if not prepared_static:
		world.rebuild_decor()
		if VoxelTrees.baked.size()==VoxelTrees.BAKE_FAMILIES.size(): world.refresh_tree_impostors()
	world.static_ready=true
	if is_instance_valid(retired):
		var relative := old_page-active_sector
		retired.position=Vector3(relative.x,0,relative.y)*S.SECTOR_METRES
		stream_pages[old_page]=retired
		for key: Vector2i in stream_pages:
			var cached: World=stream_pages[key]
			var rel := key-active_sector
			cached.position=Vector3(rel.x,0,rel.y)*S.SECTOR_METRES
		for key: Vector2i in stream_warm_pages:
			var parked: World=stream_warm_pages[key]
			var rel := key-active_sector
			parked.position=Vector3(rel.x,0,rel.y)*S.SECTOR_METRES
		select_stream_preview(old_page)
		stream_peak_pages=maxi(stream_peak_pages,stream_pages.size())
	camera_follow()
	ready_world = true
	apply_lighting()
	message("Mağara" if next == "cave" else "Fısıltı Ormanı")

func create_page_prey_groups(target: World,page_record: Dictionary,spawn: Vector2i,saved_actors: Variant) -> Array[Node]:
	var groups: Array[Node]=[]
	var counts: Dictionary=page_record.get("mob_counts",{})
	var species_ids := MobConfig.prey_species(region)
	var maximum := 0
	for species: String in species_ids:
		maximum=maxi(maximum,MobConfig.configured_groups(species,counts))
	for index: int in range(maximum):
		for species: String in species_ids:
			if index>=MobConfig.configured_groups(species,counts): continue
			var entry: Dictionary=MobConfig.SPECIES[species]
			var script := load(str(entry["provider_script"])) as Script
			if script==null:
				push_error("Missing mob provider: "+species)
				continue
			var provider: Node=script.new()
			provider.name=str(entry["provider_name"]) if index==0 else "%s_%d"%[entry["provider_name"],index]
			target.add_child(provider)
			var anchor := spawn if index==0 else spawn+Vector2i(22 if spawn.x<0 else -22,0)
			var provider_start := Time.get_ticks_usec()
			provider.setup(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)
			var provider_us := Time.get_ticks_usec()-provider_start
			stream_ecology_provider_peak[species]=maxi(int(stream_ecology_provider_peak.get(species,0)),provider_us)
			if target!=world and provider_us>=2000: stream_event("ecology_provider",target.sector,provider_us,species)
			groups.append(provider)
	return groups

# All biology providers retain their page-local save IDs and live state.
# A crossing rebinds the active interaction aliases, never recreates a herd
# that is already inside the player-centered simulation window.
func build_page_ecology(target: World,page_record: Dictionary,anchor: Vector2i,dormant: Dictionary,saved: Variant) -> void:
	target.begin_ecology_setup()
	var groups := create_page_prey_groups(target,page_record,anchor,saved)
	var hunter := Hunting.new()
	hunter.name="Hunting"; target.add_child(hunter)
	if not page_record.has("carcasses"): page_record["carcasses"]={}
	var ordered: Array[Node]=groups.duplicate()
	ordered.sort_custom(func(a: Node,b: Node) -> bool:
		var left := int(a.group_index)*100+int(MobConfig.SPECIES[a.mob_species()].get("hunt_priority",99))
		var right := int(b.group_index)*100+int(MobConfig.SPECIES[b.mob_species()].get("hunt_priority",99))
		return left<right)
	hunter.setup(target,ordered,page_record["carcasses"])
	hunter.c05_removed=page_record["removed"]
	for species: String in MobConfig.hunter_species(region):
		for slot: int in range(MobConfig.configured_slots(species,page_record.get("mob_counts",{}))):
			var id := MobConfig.instance_id(species,slot,region)
			if saved is Dictionary:
				if not saved.has(id) and not hunter.carcasses.has(id): continue
				if hunter.spawn_catalog(species,page_record["removed"],anchor,slot,saved.get(id,{})): dormant.erase(id)
			else: hunter.spawn_catalog(species,page_record["removed"],anchor,slot)
	if saved is Dictionary:
		for id: String in saved.keys():
			if MobConfig.is_birth_id(id) and MobConfig.instance_species(id,region) in MobConfig.hunter_species(region):
				if hunter.restore_live(id,saved[id]): dormant.erase(id)
	for id: String in hunter.carcasses:
		if MobConfig.is_birth_id(id) and MobConfig.instance_species(id,region) in MobConfig.hunter_species(region): hunter.spawn_catalog(MobConfig.instance_species(id,region),page_record["removed"],anchor,0,{},id)
	publish_page_ecology(target,groups,hunter,dormant)

func publish_page_ecology(target: World,groups: Array[Node],hunter: Hunting,dormant: Dictionary) -> void:
	var runtime := MobRuntime.new()
	runtime.windowed=true
	hunter.runtime=runtime
	runtime.register_source(hunter.hunters,"hunter","hunter",true,Callable(hunter,"mob_tick"),Callable(hunter,"render_catalog"),Callable(hunter,"threats"),Callable(hunter,"hurt"),"",hunter)
	for provider: Node in groups:
		provider.runtime=runtime
		var species: String=provider.mob_species()
		var entry: Dictionary=MobConfig.SPECIES[species]
		runtime.register_source(provider.animals,str(entry["profile"]),str(entry["category"]),true,Callable(provider,"mob_tick"),Callable(provider,"render"),Callable(),Callable(),species,provider,provider.mob_group())
	target.ecology={"groups":groups,"hunting":hunter,"runtime":runtime,"dormant":dormant,"population":{}}
	runtime.begin_step(0.0,target.to_local(player.global_position))
	if target!=world: target.set_pick_enabled(false)
	target.end_ecology_setup()

func create_page_prey_groups_sliced(target: World,page_record: Dictionary,spawn: Vector2i,saved_actors: Variant) -> Array[Node]:
	var groups: Array[Node]=[]
	var counts: Dictionary=page_record.get("mob_counts",{})
	var species_ids := MobConfig.prey_species(region)
	var maximum := 0
	for species: String in species_ids:
		maximum=maxi(maximum,MobConfig.configured_groups(species,counts))
	for index: int in range(maximum):
		for species: String in species_ids:
			if index>=MobConfig.configured_groups(species,counts): continue
			if target.ecology_slice_due():
				await target.ecology_slice_pause()
				if target.ecology_slice_cancelled: return []
			var entry: Dictionary=MobConfig.SPECIES[species]
			var script := load(str(entry["provider_script"])) as Script
			if script==null:
				push_error("Missing mob provider: "+species)
				continue
			var provider: Node=script.new()
			provider.name=str(entry["provider_name"]) if index==0 else "%s_%d"%[entry["provider_name"],index]
			target.add_child(provider)
			var anchor := spawn if index==0 else spawn+Vector2i(22 if spawn.x<0 else -22,0)
			var provider_start := Time.get_ticks_usec()
			await provider.setup_sliced(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)
			if target.ecology_slice_cancelled: return []
			var provider_us := Time.get_ticks_usec()-provider_start
			stream_ecology_provider_peak[species]=maxi(int(stream_ecology_provider_peak.get(species,0)),provider_us)
			if target!=world and provider_us>=2000: stream_event("ecology_provider",target.sector,provider_us,species)
			groups.append(provider)
	return groups

func build_page_ecology_sliced(target: World,page_record: Dictionary,anchor: Vector2i,dormant: Dictionary,saved: Variant) -> void:
	target.begin_ecology_setup()
	var groups: Array[Node] = await create_page_prey_groups_sliced(target,page_record,anchor,saved)
	if target.ecology_slice_cancelled:
		target.end_ecology_setup()
		return
	if target.ecology_slice_due():
		await target.ecology_slice_pause()
		if target.ecology_slice_cancelled:
			target.end_ecology_setup()
			return
	var hunter := Hunting.new()
	hunter.name="Hunting"; target.add_child(hunter)
	if not page_record.has("carcasses"): page_record["carcasses"]={}
	var ordered: Array[Node]=groups.duplicate()
	ordered.sort_custom(func(a: Node,b: Node) -> bool:
		var left := int(a.group_index)*100+int(MobConfig.SPECIES[a.mob_species()].get("hunt_priority",99))
		var right := int(b.group_index)*100+int(MobConfig.SPECIES[b.mob_species()].get("hunt_priority",99))
		return left<right)
	hunter.setup(target,ordered,page_record["carcasses"])
	hunter.c05_removed=page_record["removed"]
	for species: String in MobConfig.hunter_species(region):
		for slot: int in range(MobConfig.configured_slots(species,page_record.get("mob_counts",{}))):
			if target.ecology_slice_due():
				await target.ecology_slice_pause()
				if target.ecology_slice_cancelled:
					target.end_ecology_setup()
					return
			var id := MobConfig.instance_id(species,slot,region)
			if saved is Dictionary:
				if not saved.has(id) and not hunter.carcasses.has(id): continue
				if hunter.spawn_catalog(species,page_record["removed"],anchor,slot,saved.get(id,{})): dormant.erase(id)
			else: hunter.spawn_catalog(species,page_record["removed"],anchor,slot)
	if saved is Dictionary:
		for id: String in saved.keys():
			if target.ecology_slice_due():
				await target.ecology_slice_pause()
				if target.ecology_slice_cancelled:
					target.end_ecology_setup()
					return
			if MobConfig.is_birth_id(id) and MobConfig.instance_species(id,region) in MobConfig.hunter_species(region):
				if hunter.restore_live(id,saved[id]): dormant.erase(id)
	for id: String in hunter.carcasses:
		if target.ecology_slice_due():
			await target.ecology_slice_pause()
			if target.ecology_slice_cancelled:
				target.end_ecology_setup()
				return
		if MobConfig.is_birth_id(id) and MobConfig.instance_species(id,region) in MobConfig.hunter_species(region): hunter.spawn_catalog(MobConfig.instance_species(id,region),page_record["removed"],anchor,0,{},id)
	if target.ecology_slice_due():
		await target.ecology_slice_pause()
		if target.ecology_slice_cancelled:
			target.end_ecology_setup()
			return
	publish_page_ecology(target,groups,hunter,dormant)

func bind_page_ecology(target: World) -> void:
	prey_groups.assign(target.ecology["groups"])
	hunting=target.ecology["hunting"]
	mob_runtime=target.ecology["runtime"]
	dormant_mobs=target.ecology["dormant"]
	wildlife=null; armored_wildlife=null
	for provider: Node in prey_groups:
		if int(provider.group_index)!=0: continue
		if provider.mob_species()=="core:woodland_deer": wildlife=provider as WoodlandDeerPopulation
		elif provider.mob_species()=="core:kabuk_sirti": armored_wildlife=provider as KabukSirtiPopulation
	restore_population_context(target.ecology.get("population",{}))

func capture_population_context() -> Dictionary:
	return {"day":population_day,"cursor":population_cursor,"hunter_cursor":population_hunter_cursor,"search":population_search,"live":population_live,"adults":population_adults,"occupied":population_occupied,"prey":population_prey}

func restore_population_context(value: Dictionary) -> void:
	population_day=int(value.get("day",-1)); population_cursor=int(value.get("cursor",0))
	population_hunter_cursor=int(value.get("hunter_cursor",0)); population_search=value.get("search",{})
	population_live=value.get("live",{}); population_adults=value.get("adults",{})
	population_occupied=value.get("occupied",{}); population_prey=int(value.get("prey",0))

func save_page_ecology(target: World) -> void:
	if target.ecology.is_empty(): return
	var record := page_state(region,target.sector,true)
	var actors: Dictionary=target.ecology["dormant"].duplicate(true)
	for provider: Node in target.ecology["groups"]:
		if is_instance_valid(provider): actors.merge(provider.save_live_records(),true)
	var hunter: Hunting=target.ecology["hunting"]
	if is_instance_valid(hunter): actors.merge(hunter.save_live_records(),true)
	for id: Variant in actors.keys():
		if record["removed"].has(id): actors.erase(id)
	record["mob_state"]={"version":1,"actors":actors}

func suspend_page_ecology(target: World) -> void:
	if target.ecology.is_empty(): return
	save_page_ecology(target)
	for provider: Node in target.ecology["groups"]:
		if is_instance_valid(provider): provider.free()
	var hunter: Hunting=target.ecology["hunting"]
	if is_instance_valid(hunter): hunter.free()
	for node: Node in target.objects_root.get_children():
		var id := str(node.get_meta("id",""))
		if not MobConfig.instance_species(id,region).is_empty():
			target.objects.erase(id)
			node.free()
	target.ecology={}
	target.mob_step_reservations.clear()
	target.object_revision+=1
	target.rebuild_navigation()

func populate() -> void:
	populate_start_resources(world,state(),region)
	var rng := RandomNumberGenerator.new()
	rng.seed=world.sector_seed
	for i: int in range(95): populate_random_resource(world,state(),region,rng,i)
	populate_enemy()

func populate_start_resources(target: World,page_record: Dictionary,layer: String) -> void:
	var fixed := [[Vector2i(2,0),"tree"],[Vector2i(0,3),"stone"],[Vector2i(-3,0),"berry"],[Vector2i(0,-3),"chest"],[Vector2i(5,0),"portal"]]
	if layer == "cave":
		fixed = [[Vector2i(2,0),"stone"],[Vector2i(0,3),"stone"],[Vector2i(-3,0),"portal"]]
	if target.sector==Vector2i.ZERO:
		for entry: Array in fixed:
			spawn_resource_in(target,page_record,layer,entry[0], entry[1])
	# Starter resources and portal exist only in the original page.
	if layer == "surface" and target.sector==Vector2i.ZERO:
		var candidates: Array[Vector2i] = [Vector2i(-2,-2),Vector2i(3,-2),Vector2i(-3,2),Vector2i(2,3),Vector2i(-4,1),Vector2i(4,-1),Vector2i(-4,-2),Vector2i(3,4),Vector2i(4,-3),Vector2i(-4,3)]
		var starter: Array = [["tree","pine"],["tree","oak"],["stone","rock_v2_small"]]
		if not target.generator.legacy: starter.append_array([["tree","pine"],["tree","oak"]])
		for entry: Array in starter:
			for p: Vector2i in candidates:
				if not target.passable(p) or not target.dry(p) or target.occupied.has(p): continue
				spawn_resource_in(target,page_record,layer,p,str(entry[0]),str(entry[1]))
				candidates.erase(p)
				break

func populate_random_resource(target: World,page_record: Dictionary,layer: String,rng: RandomNumberGenerator,i: int) -> void:
	var p := Vector2i(rng.randi_range(-34,34),rng.randi_range(-34,34))
	if (target.sector==Vector2i.ZERO and p.length() < 7) or not target.passable(p) or not target.dry(p) or (not target.cave and target.generator.surface_type(S.nav_sample(p),target.base_height_at(p))==7):
		return
	var kind := "stone" if layer == "cave" or i % 4 == 0 else ("berry" if i % 5 == 0 else "tree")
	if not target.generator.legacy and kind!="stone" and not target.generator.surface_type(S.nav_sample(p),target.base_height_at(p)) in [1,6,8,22,24]: return
	if not target.generator.legacy and kind=="stone" and i%3!=0: return
	spawn_resource_in(target,page_record,layer,p, kind)

func populate_enemy() -> void:
	# Preserve the explicit V3 regression fixture, never auto-spawn in live V4.
	if not legacy_generation: return
	var enemy_id := MobConfig.initial_id("core:legacy_enemy",0,region)
	enemy_hp = MobConfig.ENEMY_HEALTH
	enemy_mode = "roam"
	enemy_timer = 0.0
	if active_sector==Vector2i.ZERO and (legacy_generation or not state().has("mob_state")) and not state()["removed"].has(enemy_id) and world.passable(Vector2i(4,3)):
		enemy = world.spawn_object(enemy_id, "enemy", Vector2i(4,3), false)
		enemy_visual = enemy.get_node("EnemyVisual") as Node3D
		enemy_nav_cell = world.cell_at(enemy.position)
		enemy_target_cell = enemy_nav_cell

# Explicit test-only actor, no auto-spawn, save record, duplicate or permanent XP.
func spawn_test_enemy() -> bool:
	if legacy_generation or not ready_world or death or mob_runtime==null:
		message("Test düşmanı için canlı dünya gerekli.")
		return false
	if is_instance_valid(enemy):
		message("Test düşmanı zaten canlı.")
		return false
	var id := MobConfig.initial_id("core:legacy_enemy",0,region)
	if world.objects.has(id):
		message("Önceki düşman henüz temizlenmedi.")
		return false
	# Bounded connected search: reachable dry position within alert range,
	# never inside the player, a resource or another actor.
	var origin := world.player_cell
	var queue: Array[Vector2i]=[origin]
	var seen: Dictionary={origin:true}
	var cursor := 0
	while cursor<queue.size():
		var p := queue[cursor]
		cursor+=1
		var distance := Vector2(p-origin).length()*S.NAV_M
		if distance>=3.0 and distance<=6.0 and world.dry(p) and not world.reserved.has(p) and not mob_runtime.mob_occupied(world,p,"core:legacy_enemy",id):
			world.cancel_path("enemy")
			enemy_path_token=-1
			enemy_route.clear()
			enemy_repath=0.0
			enemy_nav_revision=-1
			enemy_hp=MobConfig.ENEMY_HEALTH
			enemy_mode="roam"
			enemy_timer=0.0
			enemy=world.spawn_object(id,"enemy",p,false)
			enemy_visual=enemy.get_node("EnemyVisual") as Node3D
			enemy_nav_cell=p
			enemy_target_cell=p
			enemy_previous=enemy.position
			enemy_visual_height=enemy.position.y
			enemy_records[id]={"body":enemy,"health":enemy_hp}
			mob_runtime.begin_step(0.0,player.position)
			message("Test düşmanı çağrıldı.")
			return true
		for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var q := p+d
			if seen.has(q) or Vector2(q-origin).length()*S.NAV_M>6.0 or not world.can_step(p,q): continue
			seen[q]=true
			queue.append(q)
	message("Yakında güvenli doğma noktası bulunamadı.")
	return false

func restore_saved_enemy() -> void:
	if not legacy_generation: return
	var id := MobConfig.initial_id("core:legacy_enemy",0,region)
	if not dormant_mobs.has(id): return
	var record: Dictionary=dormant_mobs[id]
	var p := MobConfig.cell_value(record["cell"])
	if not world.passable(p) or world.reserved.has(p) or p==world.player_cell: return
	for object: Node3D in world.objects.values():
		if is_instance_valid(object) and object.get_meta("cell",Vector2i(999,999))==p: return
	enemy=world.spawn_object(id,"enemy",p,false)
	enemy_hp=int(record["health"])
	enemy_visual=enemy.get_node("EnemyVisual") as Node3D
	enemy_nav_cell=p; enemy_target_cell=p
	dormant_mobs.erase(id)

# Four independent persistent slots, generated after existing resources/buildings.
# A harvested slot never respawns; no standing-tree IDs or save schema change.
func populate_fallen(protected: Vector2i,target: World=null,page_record: Dictionary={},first: int=0,last: int=4) -> void:
	if target==null: target=world; page_record=state()
	var anchors: Array[Vector2i] = [Vector2i(-9,-8),Vector2i(9,-8),Vector2i(-9,8),Vector2i(9,8)]
	for slot: int in range(first,mini(last,anchors.size())):
		var id := "surface:fallen_tree:%d" % slot
		if page_record["removed"].has(id): continue
		var anchor := anchors[slot]
		var species: String = ["oak","pine","birch","willow"][slot]
		var family := VoxelTrees.Hybrid.variant(anchor,species)
		# Keep established mature oak/pine deadwood sources stable for saves.
		var adult_index := posmod(anchor.x*31+anchor.y*47,5)
		if species=="oak": family=VoxelTrees.Hybrid.OAK_VARIANTS[adult_index]
		if species=="pine": family=VoxelTrees.Hybrid.PINE_VARIANTS[adult_index]
		var placed := false
		for attempt: int in range(4):
			var turn := posmod(slot+attempt,4)
			var columns := VoxelTrees.fallen_projection(family,turn)
			for dx: int in [0,-1,1,-2,2,-3,3]:
				for dz: int in [0,-1,1,-2,2,-3,3]:
					var p := anchor+Vector2i(dx,dz)
					var layout := target.fallen_layout(p,columns,protected)
					if layout.is_empty(): continue
					target.spawn_fallen(id,p,family,turn,layout)
					placed=true
					break
				if placed: break
			if placed: break

# Persistent branch placements are initialized once per surface save, after
# all trees/buildings. Harvesting the parent does not delete loose branches.
func branch_parents(target: World) -> Array:
	var parents: Array=target.objects.values()
	parents=parents.filter(func(body: Node3D) -> bool: return body.has_meta("fallen_source") or body.has_meta("voxel_tree_v2"))
	parents.sort_custom(func(a: Node3D,b: Node3D):
		if a.has_meta("fallen_source")!=b.has_meta("fallen_source"): return a.has_meta("fallen_source")
		return str(a.get_meta("id"))<str(b.get_meta("id")))
	return parents

func populate_branches(target: World=null,page_record: Dictionary={}) -> void:
	if target==null: target=world; page_record=state()
	if page_record.has("branches"):
		for record: Dictionary in page_record["branches"]:
			if not page_record["removed"].has(record["id"]): target.spawn_branch(record)
		return
	var records: Array=[]
	for body: Node3D in branch_parents(target): populate_parent_branches(target,body,records)
	page_record["branches"]=records

func populate_parent_branches(target: World,body: Node3D,records: Array) -> void:
	var fallen := body.has_meta("fallen_source")
	if not fallen and not body.has_meta("voxel_tree_v2"): return
	var parent := str(body.get_meta("id"))
	var family := str(body.get_meta("fallen_source" if fallen else "voxel_tree_v2"))
	var origin: Vector2i = body.get_meta("cell")
	if not fallen and origin!=Vector2i(2,0) and posmod(origin.x*31+origin.y*17,3)!=0: return
	var bases: Array = body.get_meta("fallen_cells") if fallen else [origin]
	var distances: Dictionary={}
	for base: Vector2i in bases:
		for dx: int in range(-2,3):
			for dz: int in range(-2,3):
				var delta := Vector2i(dx,dz)
				if delta.length_squared()<1 or delta.length_squared()>5: continue
				var q := base+delta
				if q.length()<3.5 or not target.inside(q): continue
				distances[q]=mini(int(distances.get(q,1000)),delta.length_squared())
	var options: Array=distances.keys()
	options.sort_custom(func(a: Vector2i,b: Vector2i):
		var da := int(distances[a])
		var db := int(distances[b])
		if da!=db: return da<db
		var ha := posmod(a.x*73+a.y*101+origin.x*17,997)
		var hb := posmod(b.x*73+b.y*101+origin.x*17,997)
		if ha!=hb: return ha<hb
		return a.x<b.x if a.x!=b.x else a.y<b.y)
	var count := 0
	for q: Vector2i in options:
		if not target.branch_site(q): continue
		var style := posmod(q.x*19+q.y*31,2)
		var record := {"id":"surface:branch:%d:%d" % [q.x,q.y],"x":q.x,"z":q.y,"family":family,"style":style,"turn":posmod(q.x*23+q.y*41,8),"parent":parent}
		if target.spawn_branch(record)==null: continue
		records.append(record)
		count+=1
		if count>=(3 if fallen else 1): break


func spawn_resource(p: Vector2i, kind: String, family_override: String = "") -> void:
	spawn_resource_in(world,state(),region,p,kind,family_override)

func spawn_resource_in(target: World,page_record: Dictionary,layer: String,p: Vector2i,kind: String,family_override: String="") -> void:
	var id := "%s:%s:%d:%d"%[layer,kind,p.x,p.y]
	if not page_record["removed"].has(id) and not target.occupied.has(p) and target.inside(p) and target.dry(p):
		target.spawn_object(id,kind,p,true,family_override)

func hold_saved_branches(target: World,page_record: Dictionary) -> Array[Vector2i]:
	var held: Array[Vector2i]=[]
	for record: Dictionary in page_record.get("branches",[]):
		var p := Vector2i(int(record["x"]),int(record["z"]))
		if not page_record["removed"].has(record["id"]) and not target.reserved.has(p):
			target.reserved[p]=record["id"]; held.append(p)
	return held

# Reset only on spawn/load/region changes, not when the impostor bake completes.
func region_camera_offset() -> Vector3:
	return CAVE_CAMERA_OFFSET if region=="cave" and not legacy_generation else CAMERA_OFFSET

func camera_follow() -> void:
	motion_previous = player.position
	visual_height = player.position.y
	player_visual.position = Vector3.ZERO
	if is_instance_valid(player_character):
		player_character.reset_motion(player.position,Callable(world,"render_support_y"))
	camera_focus = player.position
	camera.position = camera_focus + region_camera_offset()
	camera.look_at(camera_focus + Vector3(0,0.5,0), Vector3.UP)
	world.set_terrain_anchor(Vector3(player.position.x,2.0 if legacy_generation else player.position.y,player.position.z))
	if is_instance_valid(enemy) and is_instance_valid(enemy_visual):
		enemy_previous = enemy.position
		enemy_visual_height = enemy.position.y
		enemy_visual.position = Vector3.ZERO
	world.update_tree_visibility(camera.position,player.position)
	visibility_timer = 0.0

func smooth_ground_height(current: float, pose: Vector3, delta: float) -> float:
	var target := world.visual_surface_y(pose)
	var height := lerpf(current,target,1.0-exp(-VISUAL_HEIGHT_RATE*delta))
	return target if absf(height-target)<0.001 else height

# Independent camera state; fixed projection still matches baked impostors.
func update_camera(pose: Vector3, delta: float) -> void:
	var offset := Vector2(pose.x-camera_focus.x,pose.z-camera_focus.z)
	var length := offset.length()
	if length>CAMERA_DEAD_ZONE:
		var change := offset*(1.0-CAMERA_DEAD_ZONE/length)*(1.0-exp(-CAMERA_FOLLOW_RATE*delta))
		camera_focus.x += change.x
		camera_focus.z += change.y
	camera_focus.y = lerpf(camera_focus.y,pose.y,1.0-exp(-CAMERA_HEIGHT_RATE*delta))
	camera.position = camera_focus+region_camera_offset()

func render_motion(delta: float, fraction: float) -> void:
	var started := perf_probe.begin()
	_render_motion_impl(delta,fraction)
	perf_probe.end("render_total",started)

func _render_motion_impl(delta: float, fraction: float) -> void:
	var player_started := perf_probe.begin()
	var alpha := clampf(fraction,0.0,1.0)
	var pose := motion_previous.lerp(player.position,alpha)
	visual_height = smooth_ground_height(visual_height,pose,delta)
	pose.y = visual_height
	player_visual.position = pose-player.position
	if is_instance_valid(player_character) and not paused_game and not death:
		var look_yaw := NAN
		var focus: Node3D = world.objects.get(selected)
		if is_instance_valid(focus):
			var aim := focus.global_position-pose
			aim.y=0.0
			var stationary := Vector2(pose.x-player_character.last_pose.x,pose.z-player_character.last_pose.z).length()<0.04*maxf(delta,0.001)
			if aim.length_squared()>0.0025 and in_range() and (stationary or selected_is_mob()):
				look_yaw=atan2(aim.x,aim.z)
		if build_visual_time>=0.0 and not is_instance_valid(focus):
			var build_aim := build_visual_target-pose
			if Vector2(build_aim.x,build_aim.z).length_squared()>0.0025: look_yaw=atan2(build_aim.x,build_aim.z)
		var motion := Vector2(pose.x-player_character.last_pose.x,pose.z-player_character.last_pose.z).length()/maxf(delta,0.001)
		var water := world.swim_profile(pose)
		var moving := motion>0.08 or not route.is_empty()
		var busy := hurt_visual_time>=0.0 or not harvest.is_empty() or (crafting.is_active() and selected_kind()=="bench" and in_range()) or build_visual_time>=0.0
		var afloat := water.y>=(SWIM_DEPTH if moving else TREAD_DEPTH)
		ambient.update(delta,busy or (moving and not afloat),afloat,moving,ambient_threat,ambient_threat_yaw,player_character.heading)
		if not busy and not moving and not is_finite(look_yaw) and is_finite(ambient.body_yaw):
			look_yaw=ambient.body_yaw
		player_character.advance(pose,delta,Callable(world,"render_support_y"),look_yaw)
		update_player_action_visual(pose,delta)
		update_ambient_visual(pose,delta,busy,afloat,moving,water)
	elif is_instance_valid(player_character) and death and not paused_game:
		update_player_death_visual(delta)
	perf_probe.end("player_animation",player_started)
	var mob_started := perf_probe.begin()
	var render_budget := {"poses":MobConfig.POSES_PER_FRAME}
	if mob_runtime!=null and not paused_game and not death:
		mob_runtime.shared_budget=render_budget
		mob_runtime.begin_render(delta,pose,camera)
	if is_instance_valid(enemy) and is_instance_valid(enemy_visual):
		if mob_runtime!=null: enemy_visual.visible=mob_runtime.drawn(str(enemy.get_meta("id")))
		var enemy_pose := enemy_previous.lerp(enemy.position,alpha)
		enemy_visual_height = smooth_ground_height(enemy_visual_height,enemy_pose,delta)
		enemy_pose.y = enemy_visual_height
		enemy_visual.position = enemy_pose-enemy.position
	if mob_runtime!=null:
		if not perf_probe.is_mode("no_mob_poses"): mob_runtime.render(delta,alpha,paused_game or death)
		mob_runtime.shared_budget={}
	if not paused_game and not death:
		for target: World in window_pages():
			if target==world: continue
			if target.ecology.is_empty(): continue
			var runtime: MobRuntime=target.ecology["runtime"]
			runtime.shared_budget=render_budget
			runtime.begin_render(delta,target.to_local(pose),camera,target.global_position)
			if not perf_probe.is_mode("no_mob_poses"): runtime.render(delta,alpha,false)
			runtime.shared_budget={}
	window_poses=MobConfig.POSES_PER_FRAME-int(render_budget["poses"])
	window_peak_poses=maxi(window_peak_poses,window_poses)
	perf_probe.end("mob_render",mob_started)
	update_camera(pose,delta)
	var vegetation_started := perf_probe.begin()
	if is_instance_valid(world.vegetation):
		var actors: Dictionary={}
		# The vegetation consumes this snapshot only at its original 12 Hz tick.
		if world.vegetation.contacts_due(delta):
			actors=mob_runtime.contact_positions() if mob_runtime!=null else {}
			actors["player"]=pose
		world.vegetation.tick(delta,actors,camera)
	perf_probe.end("vegetation_contacts",vegetation_started)
	var trees_started := perf_probe.begin()
	visibility_timer += delta
	if visibility_timer >= 0.1:
		visibility_timer = 0.0
		world.update_tree_visibility(camera.position,pose)
		for target: World in stream_pages.values():
			if page_distance_sq(target.sector)<=36.0: target.update_tree_visibility(camera.position,pose)
	perf_probe.end("tree_visibility",trees_started)

## Directional, range-limited events from actual hostile movement/windup.
## Terrain occlusion is sampled in physics time, not per render frame.
func perceive_enemy(delta: float,old_position: Vector3,old_mode: String) -> void:
	ambient_heard=maxf(0.0,ambient_heard-delta)
	ambient_threat=false
	ambient_threat_yaw=NAN
	if not is_instance_valid(player_character) or not is_instance_valid(enemy): return
	var offset := enemy.position-player.position
	var distance := Vector2(offset.x,offset.z).length()
	if distance>6.0 or distance<0.001: return
	var yaw := atan2(offset.x,offset.z)
	ambient_step_distance+=Vector2(enemy.position.x-old_position.x,enemy.position.z-old_position.z).length()
	var sound := ambient_step_distance>=0.65 or (enemy_mode=="windup" and old_mode!="windup")
	if sound:
		ambient_step_distance=0.0
		ambient.hear(yaw)
		ambient_heard=1.8
	var seen := distance<=4.0 and absf(wrapf(yaw-player_character.heading,-PI,PI))<=deg_to_rad(70.0)
	# Prevent visual alert through solid terrain or a solid object. The enemy
	# itself may be hit by the ray, which is a successful line of sight.
	if seen or (ambient_heard>0.0 and distance<=2.8):
		var eye := player.position+Vector3.UP*1.4
		var target := enemy.position+Vector3.UP*0.6
		var query := PhysicsRayQueryParameters3D.create(eye,target)
		var hit: Dictionary=terrain_pick(query)
		if hit.is_empty() or hit.get("collider")==enemy:
			ambient_threat=enemy_mode in ["chase","windup","recover"]
			if ambient_threat: ambient_threat_yaw=yaw

func update_ambient_visual(pose: Vector3,delta: float,busy: bool,afloat: bool,moving: bool,water: Vector2) -> void:
	var dt := clampf(delta,0.0,0.1)
	if busy:
		ambient_water_weight=0.0
		return
	if afloat:
		ambient_water_clip="swim" if moving else "tread"
		ambient_water_surface=water.x
		ambient_water_time+=dt
	ambient_water_weight=move_toward(ambient_water_weight,1.0 if afloat else 0.0,dt*4.0)
	if ambient_water_weight>0.0:
		player_character.action_player.apply_water(ambient_water_clip,ambient_water_time,smoothstep(0.0,1.0,ambient_water_weight),ambient_water_surface-pose.y)
		# A transition may reach a bank or a shallow bottom; lift only the
		# presentation mesh enough to avoid penetrating the actual terrain.
		if ambient_water_weight<1.0: player_character.settle_death_on_terrain(Callable(world,"render_support_y"),false)
		return
	if moving or player_character.filtered_velocity.length()>0.08 or not player_character.is_planted(0) or not player_character.is_planted(1): return
	if ambient.clip in ["swim","tread"]: return
	var weight := smoothstep(0.0,0.18,ambient.time)
	player_character.action_player.apply_stationary(ambient.clip,ambient.sample_time(),weight,world.render_support_y(pose)-pose.y)

func update_player_death_visual(delta: float) -> void:
	if death_visual_done: return
	var length := CharacterVisual.ActionPlayer.duration("death")
	if length<=0.0: return
	if death_visual_time<0.0:
		death_visual_time=0.0
		death_start_p=player_character.rig.get_bone_pose_position(0)
		death_start_q.clear()
		for i: int in range(15): death_start_q.append(player_character.rig.get_bone_pose_rotation(i))
	death_visual_time=minf(length,death_visual_time+minf(delta,0.1))
	var state := player_character.action_player.apply_exact("death",death_visual_time,false)
	if state.is_empty(): return
	var blend := smoothstep(0.0,0.20,death_visual_time)
	if death_start_q.size()==15 and blend<1.0:
		player_character.rig.set_bone_pose_position(0,death_start_p.lerp(state["pelvis"],blend))
		for i: int in range(15):
			player_character.rig.set_bone_pose_rotation(i,death_start_q[i].slerp(state["q"][i],blend))
	player_character.settle_death_on_terrain(Callable(world,"render_support_y"),death_visual_time>=length)
	death_visual_done=death_visual_time>=length

func update_player_action_visual(pose: Vector3, delta: float) -> void:
	if hurt_visual_time>=0.0:
		hurt_visual_time+=minf(delta,0.1)
		if hurt_visual_time<CharacterVisual.ActionPlayer.duration("hit"):
			var stationary := player_character.filtered_velocity.length()<=0.08 and player_character.is_planted(0) and player_character.is_planted(1)
			player_character.action_player.apply_hit(hurt_visual_time,stationary,float(world.render_support_y(pose))-pose.y)
			return
		hurt_visual_time=-1.0
	var clip := ""
	var progress := 0.0
	if build_visual_time>=0.0:
		build_visual_time+=delta
		if build_visual_time>=CharacterVisual.ActionPlayer.duration("build"): build_visual_time=-1.0
	if player_character.filtered_velocity.length()>0.08 or not player_character.is_planted(0) or not player_character.is_planted(1):
		player_character.action_player.clear_props()
		return
	if not harvest.is_empty() and in_range():
		var kind := String(harvest["kind"])
		clip="axe" if kind in ["tree","fallen_tree"] else "pick" if kind=="stone" else "pickup"
		progress=clampf(float(harvest["elapsed"])/float(harvest["duration"]),0.0,1.0)
	elif crafting.is_active() and selected_kind()=="bench" and in_range():
		clip="craft"
		progress=crafting.progress()
	elif build_visual_time>=0.0:
		clip="build"
		progress=clampf(build_visual_time/maxf(0.001,CharacterVisual.ActionPlayer.duration(clip)),0.0,1.0)
	if clip.is_empty():
		player_character.action_player.clear_props()
		return
	# Existing game timers, inventory and damage remain authoritative.
	var length := CharacterVisual.ActionPlayer.duration(clip)
	var weight := smoothstep(0.0,0.09,progress)*(1.0-smoothstep(0.91,1.0,progress))
	if not player_character.action_player.apply_stationary(clip,progress*length,weight,float(world.render_support_y(pose))-pose.y):
		player_character.action_player.clear_props()

func _process(delta: float) -> void:
	if startup_in_progress or not startup_error.is_empty(): return
	if ready_world:
		var size:=get_viewport().get_visible_rect().size
		var radius:=ceilf(clampf(camera.size*maxf(1.0,size.x/maxf(size.y,1.0))*0.75+20.0,float(S.VIEW_M),visual_stream_radius()))
		terrain_runtime.set_frame(active_sector,player.position,radius,MobConfig.SIM_FAR,camera,stream_worker==null)
	if ready_world:
		render_motion(delta,Engine.get_physics_interpolation_fraction())
	update_performance()
	var was_running := perf_probe.running
	var old_mode := perf_probe.mode
	perf_probe.tick(self)
	if perf_probe.running and perf_probe.mode!=old_mode:
		if perf_probe.live_play: message("Canlı test: "+perf_probe.mode+" — yürümeye ve savaşmaya devam et.")
		elif perf_probe.mode=="walking_baseline": message("Tanı son aşama: şimdi normal şekilde yürü.")
	if was_running and not perf_probe.running: finish_performance_probe()

func update_performance() -> void:
	var now := Time.get_ticks_usec()
	if not is_instance_valid(performance_hud) or not performance_hud.visible:
		performance_last_usec = 0
		performance_elapsed = 0.0
		performance_frames = 0
		performance_worst = 0.0
		return
	if performance_last_usec == 0:
		performance_last_usec = now
		return
	var seconds := float(now-performance_last_usec)/1000000.0
	performance_last_usec = now
	performance_elapsed += seconds
	performance_frames += 1
	performance_worst = maxf(performance_worst,seconds)
	if performance_elapsed < 0.5:
		return
	var render_stats := "Draw: —  Primitif: —"
	if DisplayServer.get_name() != "headless":
		render_stats = "Draw: %d  Primitif: %d" % [int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))]
	performance_hud.text = "FPS %d  |  %.1f ms  |  Max %.1f ms\n%s  |  RAM %.1f MiB" % [roundi(float(performance_frames)/performance_elapsed),1000.0*performance_elapsed/float(performance_frames),performance_worst*1000.0,render_stats,Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0]
	if is_instance_valid(world):
		var mode := "paket" if VoxelTrees.bake_origin=="packaged" else ("canlı" if tree_bake_ok else ("3D fallback" if tree_bake_finished else "hazırlanıyor"))
		performance_hud.text += "\nGreedy | Impostor %d/%d · %s" % [world.tree_impostor_count,world.tree_impostor_total,mode]
	if is_instance_valid(world):
		performance_hud.text += "\n%s %.1f ms | ilk %.1f ms | %d/%d" % [world.nav_last_mode,world.nav_last_usec/1000.0,world.nav_last_first_usec/1000.0,world.nav_last_abstract,world.nav_last_expanded]
	if mob_runtime!=null:
		var m := mob_runtime.metrics()
		performance_hud.text += "\nMob %d/%d | Uzak %d | Nav %d\nAI %d/%d %.2fms | Pose %d/%d %.2fms" % [m["visible"],m["actors"],m["coarse"],m["paths"],m["decisions"],m["ai_quota"],float(m["ai_usec"])/1000.0,m["poses"],m["pose_quota"],float(m["pose_usec"])/1000.0]
	if perf_probe.running: performance_hud.text += "\nTanı: %s (%d/%d)" % [perf_probe.mode,perf_probe.index+1,perf_probe.active_modes.size()]
	performance_elapsed = 0.0
	performance_frames = 0
	performance_worst = 0.0

func toggle_performance() -> void:
	performance_hud.visible = not performance_hud.visible
	if performance_hud.visible:
		performance_hud.text = "FPS ölçülüyor…"
		performance_last_usec = 0
		performance_elapsed = 0.0
		performance_frames = 0
		performance_worst = 0.0

func toggle_performance_probe() -> void:
	clear_panel()
	if perf_probe.running:
		perf_probe.stop(self)
		finish_performance_probe()
		return
	if not ready_world or paused_game or death or not tree_bake_finished:
		message("Tanı için yüklenmiş ve duraklatılmamış canlı dünya gerekli.")
		return
	performance_hud.visible=true
	perf_probe.start(self)
	message("Tanı başladı. Son yürüme aşamasına kadar aynı yerde kal.")

func toggle_live_performance_probe(experiment: String="shadow") -> void:
	clear_panel()
	if perf_probe.running:
		perf_probe.stop(self)
		finish_performance_probe()
		return
	if not ready_world or paused_game or death or not tree_bake_finished:
		message("Ölçüm için yüklenmiş ve duraklatılmamış canlı dünya gerekli.")
		return
	if experiment=="noise" and not World.prepare_terrain_noise_lattice():
		message("Arazi A/B paketi bu derlemede yok.")
		return
	if experiment=="wood" and not VoxelTrees.wood_lazy and VoxelTrees.wood_baked.is_empty():
		message("Gövde impostor paketi bu derlemede yok.")
		return
	performance_hud.visible=true
	perf_probe.start(self,5.0,65.0,true,experiment)
	var detail:="Gölge ayarı geçici."
	if experiment=="noise": detail="Orta aşama arazi noise deneyi."
	elif experiment=="wood": detail="Orta aşama gövde impostoru. Ağaçların altından geç."
	message("3 × 65 sn: aynı rotada yürü ve savaş. "+detail)

func set_northern_trial(enabled: bool) -> bool:
	if enabled and not VoxelTrees.prepare_northern(): return false
	VoxelTrees.northern_enabled=enabled
	var pages: Array=[world]
	for target: World in stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	for target: World in stream_warm_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	for target: World in pages:
		if not is_instance_valid(target): continue
		for body: Node3D in target.objects.values():
			if is_instance_valid(body) and body.has_meta("voxel_tree_v2"): VoxelTrees.apply_northern(body)
		target.rebuild_tree_batches()
	return true

func set_tree_wood_trial(enabled: bool) -> bool:
	if enabled and not VoxelTrees.wood_lazy and VoxelTrees.wood_baked.is_empty(): return false
	if VoxelTrees.wood_impostor_enabled==enabled: return true
	VoxelTrees.wood_impostor_enabled=enabled
	var pages: Array=[world]
	for target: World in stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	for target: World in stream_warm_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	for target: Variant in pages:
		if not is_instance_valid(target): continue
		for canopy: Variant in target.tree_canopies.values():
			if not is_instance_valid(canopy): continue
			var body:=canopy.get_parent() as Node3D
			if body.has_meta("voxel_tree_v2") and bool(body.get_meta("voxel_canopy_hidden",false)):
				VoxelTrees.set_occluded(body,true)
	return true

func set_terrain_noise_trial(enabled: bool) -> bool:
	if enabled and not World.prepare_terrain_noise_lattice(): return false
	World.terrain_noise_trial=enabled
	if is_instance_valid(world): world.apply_terrain_noise_trial()
	for target: World in stream_pages.values():
		if is_instance_valid(target): target.apply_terrain_noise_trial()
	for target: World in stream_warm_pages.values():
		if is_instance_valid(target): target.apply_terrain_noise_trial()
	return true

func finish_performance_probe() -> void:
	if OS.get_name()=="Android" and perf_probe.save_public():
		message("LOG kaydedildi: "+perf_probe.download_path)
		return
	# No automatic file picker: the explicit button remains available for retries.
	if OS.get_name()=="Android":
		message("LOG dışa aktarılamadı. Ayarlardan tekrar kaydet: "+perf_probe.last_export_error)
	else:
		message("Ölçüm tamamlandı. Ayarlardan LOG dosyasını kaydet.")

func export_performance_probe() -> void:
	if perf_probe.running:
		message("Önce tanıyı tamamla veya durdur.")
		return
	if perf_probe.report.is_empty():
		perf_probe.recover_backup()
	if perf_probe.report.is_empty():
		message("Henüz tanı raporu yok.")
		return
	if OS.get_name()=="Android":
		if not perf_probe.download_path.is_empty():
			message("LOG: "+perf_probe.download_path)
			return
		if perf_probe.save_public():
			message("LOG kaydedildi: "+perf_probe.download_path)
			return
		# Native SAF as a fallback, not a cache-path success.
		var err:=DisplayServer.file_dialog_show("LOG kaydet", "",perf_probe.next_public_name(),false,DisplayServer.FILE_DIALOG_MODE_SAVE_FILE,PackedStringArray(["*.log ; Log ; text/plain"]),func(ok: bool,paths: PackedStringArray,_filter: int):
			if not ok or paths.is_empty():
				message("LOG kaydetme iptal edildi.")
				return
			if perf_probe.write(paths[0]):
				message("LOG seçtiğin konuma kaydedildi ve doğrulandı.")
			else:
				message("LOG dışa aktarılamadı: "+perf_probe.last_export_error))
		if err!=OK: message("LOG seçici açılamadı: "+perf_probe.last_export_error)
		return
	var dialog:=FileDialog.new()
	dialog.access=FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	dialog.use_native_dialog=true
	dialog.filters=PackedStringArray(["*.log ; Log ; text/plain"])
	dialog.current_file=perf_probe.next_public_name()
	var downloads:=OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not downloads.is_empty() and DirAccess.dir_exists_absolute(downloads): dialog.current_dir=downloads
	add_child(dialog)
	dialog.file_selected.connect(func(path: String):
		if perf_probe.write(path): message("LOG kaydedildi ve doğrulandı.")
		else: message("LOG kaydedilemedi: "+perf_probe.last_export_error)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.85)

func message(value: String) -> void:
	if is_instance_valid(notice):
		notice.text = value

func make_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_theme_constant_override("margin_left", 12)
	outer.add_theme_constant_override("margin_right", 12)
	outer.add_theme_constant_override("margin_top", 8)
	outer.add_theme_constant_override("margin_bottom", 8)
	layer.add_child(outer)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(col)
	hud = Label.new()
	hud.add_theme_font_size_override("font_size", 19)
	hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(hud)
	notice = Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(notice)
	performance_hud = Label.new()
	performance_hud.text = "FPS ölçülüyor…"
	performance_hud.add_theme_font_size_override("font_size",14)
	performance_hud.add_theme_color_override("font_outline_color",Color(0,0,0,0.85))
	performance_hud.add_theme_constant_override("outline_size",4)
	performance_hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	performance_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(performance_hud)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)
	overlay = VBoxContainer.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(overlay)
	context = button(col,"Etkileşim",interact)
	var row := HBoxContainer.new()
	col.add_child(row)
	button(row,"Çanta",show_bag)
	button(row,"Üretim",show_craft)
	button(row,"İnşa",show_build)
	button(row,"Görev",show_quest)
	var second := HBoxContainer.new()
	col.add_child(second)
	button(second,"Su iç",drink)
	button(second,"Ye",eat)
	button(second,"Harita",show_map)
	button(second,"Ayar",show_settings)
	var zoom := HBoxContainer.new()
	col.add_child(zoom)
	button(zoom,"−",func(): camera.size = minf(24,camera.size+2))
	button(zoom,"+",func(): camera.size = maxf(14,camera.size-2))

func button(parent: Control, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size = Vector2(0,52)
	b.add_theme_font_size_override("font_size",18)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func clear_panel() -> void:
	for c: Node in overlay.get_children():
		overlay.remove_child(c)
		c.queue_free()

func panel(title: String) -> VBoxContainer:
	clear_panel()
	var frame := PanelContainer.new()
	overlay.add_child(frame)
	var box := VBoxContainer.new()
	frame.add_child(box)
	var label := Label.new()
	label.text = title
	box.add_child(label)
	button(box,"Kapat",clear_panel)
	return box

func show_bag() -> void:
	var box := panel("Çanta / Sandık")
	for id: Variant in inventory.ITEM_PATHS:
		var name_text := inventory.item_display_name(id)
		var label := Label.new()
		label.text = "%s: %d | Sandık %d" % [name_text, inventory.count_item(inventory.bag,id), inventory.count_item(inventory.chest,id)]
		box.add_child(label)
	if selected_kind() == "chest" and in_range():
		button(box,"1 odun → sandık",func(): inventory.bag_to_chest(1); show_bag())
		button(box,"1 odun → çanta",func(): inventory.chest_to_bag(1); show_bag())

func show_craft() -> void:
	var box := panel("Üretim kitabı")
	button(box,"1 odun → 4 tahta (0,5 sn)",func(): begin_craft(&"core:planks_from_log"))
	button(box,"4 tahta → 1 tezgâh (1 sn)",func(): begin_craft(&"core:bench_from_planks"))
	var hint := Label.new()
	hint.text = "Şema: Balta — henüz keşfedilmedi (taslak)"
	box.add_child(hint)

func begin_craft(id: StringName) -> void:
	serial += 1
	var result := crafting.begin("craft:%d" % serial,id)
	message("Üretim: " + String(result.get("status","")))
	clear_panel()

func show_build() -> void:
	var box := panel("İnşaat / Yüzey")
	button(box,"Tezgâh yerleştir",func(): start_placement("bench"))
	button(box,"Kulübe (8 tahta, 3×3 hücre)",func(): start_placement("cabin"))
	button(box,"Yüzeyi indir (20 cm)",func(): start_placement("dig"))
	button(box,"Yüzeyi yükselt (20 cm, 1 taş)",func(): start_placement("fill"))

func start_placement(kind: String) -> void:
	if region == "cave":
		message("Mağarada yüzey inşası kapalı.")
		return
	placement = kind
	rotation_steps = 0
	selected = ""
	cancel_player_path()
	route.clear()
	harvest.clear()
	var box := panel("Zeminde konum seç")
	button(box,"Döndür",func(): rotation_steps = (rotation_steps+1)%4; message("Dönüş: %d°" % (rotation_steps*90)))
	button(box,"Onayla",func():
		if pending_valid: place(pending_cell))
	button(box,"İptal",cancel_placement)
	pending_valid = false
	if is_instance_valid(preview): preview.queue_free()
	preview = make_marker(Color(0.2,0.9,0.5,0.55))
	preview.hide()
	message("Konumu seçmek için zemine dokun.")

func make_marker(color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(S.NAV_M*0.98,0.025,S.NAV_M*0.98)
	mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material_override = mat
	world.add_child(mesh)
	return mesh

func cancel_placement() -> void:
	placement = ""
	pending_valid = false
	if is_instance_valid(preview):
		preview.queue_free()
	preview = null
	clear_panel()

func stage_placement(p: Vector2i) -> void:
	pending_cell = p
	pending_valid = world.inside(p)
	if not pending_valid: return
	preview.position = world.center(p)+Vector3(0,0.06,0)
	preview.scale = Vector3(3,1,3) if placement=="cabin" else Vector3.ONE
	preview.show()
	message("Konum %s — onayla veya iptal et." % str(p))

func place(p: Vector2i) -> bool:
	if player.position.distance_to(world.center(p)) > 4.5 or not world.inside(p):
		message("Menzil dışında.")
		return false
	var kind := placement
	if kind == "dig" or kind == "fill":
		if kind == "fill" and inventory.count_item(inventory.bag,&"core:stone") < 1:
			message("Taş gerekli.")
			return false
		if kind == "dig" and inventory.bag_remaining_capacity_for(&"core:stone") < 1:
			message("Çanta dolu.")
			return false
		if not world.edit(p,-1 if kind == "dig" else 1):
			message("Yüzey değiştirilemez veya chunk yükleniyor.")
			return false
		if kind == "fill":
			inventory.remove_item_from_bag_atomic(&"core:stone",1)
		else:
			inventory.add_item_to_bag_atomic(&"core:stone",1)
		state()["edits"] = world.heights.duplicate(true)
	else:
		if not world.placement_ok(p,kind):
			message("Düz ve boş zemin gerekli.")
			return false
		var item: StringName = &"core:workbench" if kind == "bench" else &"core:wood_plank"
		var cost := 1 if kind == "bench" else 8
		if inventory.remove_item_from_bag_atomic(item,cost) != cost:
			message("Malzeme yetersiz.")
			return false
		serial += 1
		var id := "placed:%d" % serial
		state()["placed"].append({"id":id,"kind":kind,"x":p.x,"z":p.y,"rotation":rotation_steps})
		world.add_structure(id,kind,p,rotation_steps)
		if is_instance_valid(player_character) and player.position.distance_to(world.center(p))<=1.2:
			build_visual_time=0.0
			build_visual_target=world.center(p)
		award_xp(8)
	cancel_placement()
	message("Tamamlandı.")
	return true

func show_quest() -> void:
	var box := panel("Odun görevi: %d/%d" % [quests.progress(),quests.target()])
	button(box,"Ödülü al",func(): message("Ödül: %d" % quests.claim_reward(inventory)); show_quest())
	button(box,"Güç +1 (%d puan)" % stat_points,func():
		if stat_points > 0:
			stat_points -= 1
			strength += 1
		show_quest())

func show_map() -> void:
	var box := panel("Harita: %s · %d,%d"%[region,active_sector.x,active_sector.y])
	var image := Image.create(S.NAV_HALF*2,S.NAV_HALF*2,false,Image.FORMAT_RGB8)
	image.fill(Color.BLACK if world.cave and not legacy_generation else Color("#252e35"))
	for z: int in range(-S.NAV_HALF,S.NAV_HALF):
		for x: int in range(-S.NAV_HALF,S.NAV_HALF):
			var p := Vector2i(x,z)
			if world.inside(p):
				var color := Color("#568456").lerp(Color("#b9be84"), float(world.height_at(p)-1)/float(S.MAX_HEIGHT-1))
				if not legacy_generation:
					var id := world.generator.surface_type(S.nav_sample(p),world.height_at(p))
					color=Rules.COLORS[id-1] if id>0 else Color.BLACK
					if not world.dry(p): color=Color("#dd6b24") if world.lava_voxel(S.nav_sample(p)) else Color("#397d7c")
				elif world.cave: color = Color("#676779").lightened(float(world.height_at(p)-1)*0.02)
				elif not world.dry(p): color = Color("#397d7c")
				elif world.generator.surface_type(S.nav_sample(p),world.height_at(p))==7: color = Color("#a38b61")
				if world.reserved.has(p): color = Color("#b48b54")
				image.set_pixel(x+S.NAV_HALF,z+S.NAV_HALF,color)
	for value: Variant in world.objects.values():
		var p: Vector2i = value.get_meta("cell")
		if String(value.get_meta("kind"))=="portal":
			image.set_pixel(p.x+S.NAV_HALF,p.y+S.NAV_HALF,Color("#bd83ff"))
		var species := str(value.get_meta("species_id",""))
		if world.inside(p) and species in ["core:taskabuk","core:yosun_gezgincigi","core:kirikdis"]:
			var marker: Color={"core:taskabuk":Color("#f5a623"),"core:yosun_gezgincigi":Color("#43e67c"),"core:kirikdis":Color("#ff5555")}[species]
			for offset: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var q := p+offset
				if world.inside(q): image.set_pixel(q.x+S.NAV_HALF,q.y+S.NAV_HALF,marker)
	image.set_pixel(world.player_cell.x+S.NAV_HALF,world.player_cell.y+S.NAV_HALF,Color.WHITE)
	var map := TextureRect.new()
	map.texture = ImageTexture.create_from_image(image)
	map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map.custom_minimum_size = Vector2(220,220)
	box.add_child(map)
	var label := Label.new()
	label.text = "Beyaz: oyuncu | Mor: mağara | Kahverengi: yapı\nTuruncu: Taşkabuk | Yeşil: Yosun Gezginciği | Kırmızı: Kırıkdiş\nDünya hücresi: %s"%str(S.global_nav(active_sector,world.player_cell))
	box.add_child(label)

func show_settings() -> void:
	var box := panel("Ayarlar / Kayıt")
	if not legacy_generation:
		button(box,"Test düşmanını çağır / yeniden doğur",func():
			if spawn_test_enemy(): clear_panel())
	if not legacy_generation:
		button(box,"Karakter kişiselleştirme",show_customization)
		button(box,"Taşkabuk modelini incele",show_taskabuk_preview)
		button(box,"Taşkabuk impostor deneyi",show_taskabuk_impostor_preview)
		button(box,"Yosun Gezginciği animasyonlarını incele",show_yosun_preview)
	button(box,"Kaydet",func(): message("Kayıt: " + error_string(save_game())))
	button(box,"Yükle",func(): message("Yükleme: " + error_string(load_game())))
	button(box,"Duraklat / Sürdür",func(): paused_game = not paused_game; message("Duraklatıldı" if paused_game else "Sürüyor"))
	button(box,"Northern Forest yetişkin pilotu: "+("açık" if VoxelTrees.northern_enabled else "kapalı"),func():
		if set_northern_trial(not VoxelTrees.northern_enabled):
			clear_panel()
			message("Northern Forest pilotu "+("açık" if VoxelTrees.northern_enabled else "kapalı"))
		else: message("Pilot model paketi bulunamadı."))
	button(box,"FPS / performans aç-kapat",toggle_performance)
	button(box,"Performans tanısı: başlat / durdur",toggle_performance_probe)
	button(box,"65 sn canlı oyun testi: başlat / durdur",toggle_live_performance_probe)
	button(box,"65 sn arazi noise A/B deneyi",func(): toggle_live_performance_probe("noise"))
	button(box,"65 sn gövde impostor A/B deneyi",func(): toggle_live_performance_probe("wood"))
	button(box,"Performans LOG dosyasını kaydet",export_performance_probe)
	button(box,"Sesi aç / kapat",func(): AudioServer.set_bus_mute(0,not AudioServer.is_bus_mute(0)))

func show_taskabuk_preview() -> void:
	if legacy_generation or is_instance_valid(customization_layer): return
	clear_panel()
	customization_was_paused = paused_game
	paused_game = true
	customization_layer = CanvasLayer.new()
	customization_layer.layer = 20
	add_child(customization_layer)
	var ui := TaskabukPreview.new()
	ui.dismissed.connect(close_customization)
	customization_layer.add_child(ui)

func show_taskabuk_impostor_preview() -> void:
	if legacy_generation or is_instance_valid(customization_layer): return
	clear_panel()
	customization_was_paused=paused_game
	paused_game=true
	customization_layer=CanvasLayer.new()
	customization_layer.layer=20
	add_child(customization_layer)
	var ui := TaskabukImpostorPreview.new()
	ui.dismissed.connect(close_customization)
	customization_layer.add_child(ui)

func show_yosun_preview() -> void:
	if legacy_generation or is_instance_valid(customization_layer): return
	clear_panel()
	customization_was_paused=paused_game
	paused_game=true
	customization_layer=CanvasLayer.new()
	customization_layer.layer=20
	add_child(customization_layer)
	var ui := YosunPreview.new()
	ui.dismissed.connect(close_customization)
	customization_layer.add_child(ui)

func show_customization() -> void:
	if legacy_generation or is_instance_valid(customization_layer): return
	clear_panel()
	customization_was_paused=paused_game
	paused_game=true
	customization_layer=CanvasLayer.new()
	customization_layer.layer=20
	add_child(customization_layer)
	var ui := Customization.new()
	ui.setup(character_appearance)
	ui.accepted.connect(func(value: Dictionary):
		set_character_appearance(value)
		close_customization()
		message("Görünüm uygulandı. Ayarlar > Kaydet ile sakla."))
	ui.dismissed.connect(close_customization)
	customization_layer.add_child(ui)

func close_customization() -> void:
	if not is_instance_valid(customization_layer): return
	remove_child(customization_layer)
	customization_layer.queue_free()
	customization_layer=null
	paused_game=customization_was_paused

func set_character_appearance(value: Dictionary) -> void:
	if not Appearance.valid(value): return
	character_appearance=Appearance.canonical(value)
	if is_instance_valid(player_character): Appearance.apply(player_character.rig,character_appearance)

func selected_species() -> String:
	var node: Node3D=world.objects.get(selected)
	return str(node.get_meta("species_id","")) if is_instance_valid(node) else ""

func selected_is_mob() -> bool:
	return selected_kind() in ["enemy","hunter"] or MobConfig.SPECIES.has(selected_species())

func resource_label(kind: String) -> String:
	var species := selected_species()
	if MobConfig.SPECIES.has(species):
		var entry: Dictionary=MobConfig.SPECIES[species]
		if entry.has("label"):
			var label: String=entry["label"]
			var animal: Node3D=world.objects.get(selected)
			var age: String=str(animal.get_meta("age_class",""))
			var suffix: String={"juvenile":"Yavru","adult":"Yetişkin","old":"Yaşlı"}.get(age,"")
			return label if suffix.is_empty() else label+" · "+suffix
	return "Devrilmiş ağaç" if kind=="fallen_tree" else ("Dal" if kind=="branch" else kind)

func selected_kind() -> String:
	var node: Node3D = world.objects.get(selected)
	return "" if not is_instance_valid(node) else String(node.get_meta("kind"))

func in_range() -> bool:
	var node: Node3D = world.objects.get(selected)
	return is_instance_valid(node) and player.position.distance_to(world.interaction_position(node,player.position)) <= RANGE

func select_object(id: String) -> void:
	selected = id
	var node: Node3D = world.objects.get(id)
	if not is_instance_valid(node):
		return
	harvest.clear()
	if not in_range():
		request_player_path(world.interaction_targets(node))
	else:
		cancel_player_path()
	message("Seçili: "+resource_label(selected_kind()))
	refresh()

func interact() -> void:
	if paused_game or death or not in_range():
		message("Hedefe yaklaş.")
		return
	var kind := selected_kind()
	if is_instance_valid(hunting) and is_instance_valid(hunting.population_for(selected)):
		attack_prey()
		return
	match kind:
		"tree", "fallen_tree", "branch", "stone", "berry":
			if harvest.is_empty():
				harvest = {"id":selected,"kind":kind,"elapsed":0.0,"duration":0.5 if kind=="branch" else (2.0 if kind == "stone" else 1.5)}
				message("Toplanıyor…")
		"chest":
			show_bag()
		"portal":
			if region == "surface":
				surface_return = world.player_cell
				return_sector=active_sector
				switch_region("cave",Vector2i.ZERO)
			else:
				switch_region("surface",surface_return,true,return_sector)
		"enemy":
			attack()
		"hunter":
			if is_instance_valid(hunting) and attack_cooldown<=0.0 and hunting.hurt(selected,10.0+strength*2.0,player.position):
				attack_cooldown=0.65
				message("Saldırı")
		"bench":
			show_craft()

func finish_harvest(id: String, kind: String) -> bool:
	var node: Node3D = world.objects.get(id)
	if not is_instance_valid(node) or state()["removed"].has(id) or String(node.get_meta("kind"))!=kind or player.position.distance_to(world.interaction_position(node,player.position))>RANGE:
		return false
	var item: StringName = &"core:wood_log" if kind in ["tree","fallen_tree","branch"] else (&"core:stone" if kind == "stone" else &"tamu:berry")
	var amount := 1 if kind=="branch" else (3 if kind in ["tree","fallen_tree"] else 2)
	if inventory.add_item_to_bag_atomic(item,amount) != amount:
		message("Çanta dolu.")
		return false
	quests.record_collection(item,amount)
	state()["removed"][id] = true
	world.remove_object(id)
	award_xp(1 if kind=="branch" else 3)
	selected = ""
	message("Toplandı: %d %s" % [amount,inventory.item_display_name(item)])
	return true

func attack_prey() -> void:
	if attack_cooldown>0.0 or not is_instance_valid(hunting) or not in_range(): return
	var provider := hunting.population_for(selected)
	if not is_instance_valid(provider): return
	var entry: Dictionary=MobConfig.SPECIES[provider.mob_species()]
	var result: Dictionary=provider.hurt(selected,10.0+strength*2.0,player.position,"player")
	if not result.get("ok",false): return
	hunting.noise(player.position)
	attack_cooldown=0.65
	if result.get("dead",false):
		selected=""
		award_xp(int(entry.get("xp",0)))
	message("Saldırı")

func attack_kabuk_sirti() -> void:
	if selected_species()=="core:kabuk_sirti": attack_prey()

func attack_woodland_deer() -> void:
	if selected_species()=="core:woodland_deer": attack_prey()

func attack() -> void:
	if attack_cooldown > 0 or not is_instance_valid(enemy):
		return
	attack_cooldown = 0.65
	enemy_hp -= 10 + strength*2
	if enemy_hp <= 0:
		var id := String(enemy.get_meta("id"))
		if legacy_generation: state()["removed"][id] = true
		world.remove_object(id)
		world.cancel_path("enemy")
		enemy_path_token=-1
		enemy = null
		enemy_visual = null
		enemy_records.erase(id)
		selected = ""
		if legacy_generation: award_xp(15)
	message("Saldırı")

func tick_enemy(delta: float) -> void:
	if not is_instance_valid(enemy):
		return
	enemy_timer = maxf(0,enemy_timer-delta)
	var distance := enemy.position.distance_to(player.position)
	if enemy_mode == "windup":
		if enemy_timer <= 0:
			if distance < MobConfig.ENEMY_HIT_REACH:
				hp = maxf(0,hp-MobConfig.ENEMY_DAMAGE)
				if hp>0: hurt_visual_time=0.0
			enemy_mode = "recover"
			enemy_timer = MobConfig.ENEMY_RECOVER
		return
	if enemy_mode == "recover" and enemy_timer > 0:
		return
	if distance < MobConfig.ENEMY_ATTACK:
		enemy_mode = "windup"
		enemy_timer = MobConfig.ENEMY_WINDUP
	elif distance < MobConfig.ENEMY_ALERT:
		enemy_mode = "chase"
		advance_enemy(delta)
	else:
		if enemy_mode=="chase":
			world.cancel_path("enemy")
			enemy_path_token=-1
			enemy_nav_revision=-1
		enemy_mode = "roam"

# Replan only at a reached waypoint, not from a cell crossed mid-edge.
func advance_enemy(delta: float) -> void:
	enemy_repath -= delta
	var remaining := delta
	while remaining>0.000001:
		var at_center := Vector2(enemy.position.x,enemy.position.z).distance_to(S.nav_center(enemy_nav_cell))<0.001
		if not enemy_route.is_empty() and not (mob_runtime.travel(world,enemy_nav_cell,Vector2i(enemy_route[0])) if mob_runtime!=null else world.can_travel(enemy_nav_cell,Vector2i(enemy_route[0]))):
			enemy_route.clear()
			enemy.position = world.center(enemy_nav_cell)
			at_center = true
		if at_center and enemy_path_token>=0:
			var response := world.take_path("enemy",enemy_path_token)
			if not response.is_empty():
				enemy_path_token=-1
				if response.from==enemy_nav_cell:
					enemy_route=response.path
					if not enemy_route.is_empty(): enemy_route.remove_at(0)
		if at_center and (enemy_nav_revision!=world.nav_revision or (enemy_repath<=0.0 and enemy_target_cell!=world.player_cell)):
			if mob_runtime!=null and not mob_runtime.take_path(): break
			enemy_target_cell=world.player_cell
			enemy_route.clear()
			enemy_path_token=world.request_path("enemy",enemy_nav_cell,[enemy_target_cell])
			enemy_repath=MobConfig.ENEMY_REPATH
			enemy_nav_revision=world.nav_revision
		if enemy_path_token>=0: break
		if enemy_route.is_empty():
			break
		var next := Vector2i(enemy_route[0])
		var target := world.center(next)
		var distance := Vector2(enemy.position.x,enemy.position.z).distance_to(Vector2(target.x,target.z))
		var travel := minf(distance,remaining*MobConfig.ENEMY_SPEED)
		enemy.position = world.move_on_surface(enemy.position,target,travel)
		remaining = maxf(0.0,remaining-travel/MobConfig.ENEMY_SPEED)
		if distance-travel<=0.000001:
			enemy.position = target
			enemy_nav_cell = next
			enemy_route.remove_at(0)
		else:
			break
	enemy.set_meta("cell",world.cell_at(enemy.position))


func drink() -> void:
	for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if world.inside(world.player_cell+d) and not world.dry(world.player_cell+d) and not world.lava_voxel(S.nav_sample(world.player_cell+d)):
			needs.restore(&"thirst",40)
			message("Su içildi.")
			return
	message("Suya yaklaş.")

func eat() -> void:
	if inventory.remove_item_from_bag_atomic(&"tamu:berry",1) == 1:
		needs.restore(&"hunger",35)
		message("Meyve yenildi.")
	else:
		message("Meyve yok.")

func award_xp(amount: int) -> void:
	var old := floori(float(xp) / 25.0)
	xp += amount
	stat_points += floori(float(xp) / 25.0) - int(old)

func terrain_pick(query: PhysicsRayQueryParameters3D) -> Dictionary:
	return terrain_runtime.pick(query,world.terrain)

func _unhandled_input(event: InputEvent) -> void:
	if not ready_world or paused_game or death or seam_direction!=Vector2i.ZERO:
		return
	var screen := Vector2.ZERO
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		screen = event.position
	else:
		return
	var start := camera.project_ray_origin(screen)
	var end := start + camera.project_ray_normal(screen)*150.0
	var query := PhysicsRayQueryParameters3D.create(start,end,3 if placement.is_empty() else 1)
	var result := terrain_pick(query)
	if result.is_empty() or bool(result.get("unready",false)):
		return
	if result.collider.has_meta("id") and placement.is_empty():
		select_object(String(result.collider.get_meta("id")))
		return
	var hit: Vector3 = result.position
	var cell: Vector2i = world.cell_at(hit-Vector3(0,0.01,0))
	if not placement.is_empty():
		stage_placement(cell)
		return
	selected = ""
	harvest.clear()
	request_player_path([cell])

func cancel_player_path() -> void:
	queued_cross=Vector2i.ZERO
	cross_target=Vector2i(999,999)
	world.cancel_path("player")
	player_path_token=-1
	player_prefix_count=0
	player_targets.clear()
	route.clear()

func request_player_path(targets: Array[Vector2i]) -> void:
	if not legacy_generation and targets.size()==1 and not S.valid_nav(targets[0]):
		request_sector_path(targets[0])
		return
	var requested := targets.duplicate()
	var origin := world.player_cell
	var mid_edge := Vector2(player.position.x,player.position.z).distance_to(S.nav_center(origin))>0.001
	if mid_edge and not route.is_empty() and world.can_travel(origin,Vector2i(route[0])):
		origin=Vector2i(route[0])
	cancel_player_path()
	# Finish the current safe edge while the next path is computed.
	if origin!=world.player_cell: route.append(Vector2(origin))
	elif mid_edge: player.position=world.center(origin)
	player_targets=requested
	player_path_revision=world.nav_revision
	player_path_origin=origin
	player_path_token=world.request_path("player",origin,player_targets)

func reissue_player_path() -> void:
	var direction := queued_cross
	var destination := cross_target
	request_player_path(player_targets)
	queued_cross=direction
	cross_target=destination

func accept_player_path() -> void:
	if player_path_token<0: return
	if player_path_revision!=world.nav_revision:
		reissue_player_path()
		return
	if player_prefix_count==0 and world.player_cell!=player_path_origin:
		if route.is_empty(): reissue_player_path()
		return
	if player_prefix_count>0 and route.is_empty() and world.player_cell!=player_prefix_end:
		reissue_player_path()
		return
	var response := world.take_path("player",player_path_token)
	if response.is_empty():
		if player_prefix_count==0:
			var partial := world.take_path_prefix("player",player_path_token)
			if partial.size()>1 and Vector2i(partial[0])==world.player_cell:
				player_prefix_count=partial.size()
				player_prefix_end=Vector2i(partial[-1])
				route=partial
				route.remove_at(0)
		return
	player_path_token=-1
	player_targets.clear()
	var full: PackedVector2Array=response.path
	if player_prefix_count>0:
		# Preserve movement already performed or queued. Append only the suffix.
		if full.size()>=player_prefix_count and Vector2i(full[player_prefix_count-1])==player_prefix_end and response.from==player_path_origin:
			for k: int in range(player_prefix_count,full.size()): route.append(full[k])
		else:
			route.clear()
			queued_cross=Vector2i.ZERO
			cross_target=Vector2i(999,999)
			player.position=world.center(world.player_cell)
			message("Bu hedefe yol yok.")
		player_prefix_count=0
		return
	if response.from!=world.player_cell: return
	route=full
	if not route.is_empty(): route.remove_at(0)
	else:
		queued_cross=Vector2i.ZERO
		cross_target=Vector2i(999,999)
		message("Bu hedefe yol yok.")

func _physics_process(delta: float) -> void:
	var started := perf_probe.begin()
	_physics_process_impl(delta)
	if started!=0: perf_probe.physics_ticks+=1
	perf_probe.end("physics_total",started)

func _physics_process_impl(delta: float) -> void:
	if not ready_world:
		return
	if paused_game or death: world.pump_navigation()
	motion_previous = player.position
	if is_instance_valid(enemy):
		enemy_previous = enemy.position
	if paused_game or death:
		return
	var stream_started := perf_probe.begin()
	if not perf_probe.is_mode("no_stream_pump"): pump_sector_stream()
	perf_probe.end("stream_pump",stream_started)
	if not world.terrain_ready(AABB(player.position-Vector3(0.2,0,0.2),Vector3(0.4,1,0.4)),true): return
	var input := Vector2i.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): input.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): input.y += 1
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): input.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): input.x += 1
	if input!=Vector2i.ZERO and player_path_token>=0:
		var current_edge := PackedVector2Array()
		if not route.is_empty() and Vector2(player.position.x,player.position.z).distance_to(S.nav_center(world.player_cell))>0.001:
			current_edge.append(route[0])
		cancel_player_path()
		route=current_edge
	if input!=Vector2i.ZERO and queued_cross!=Vector2i.ZERO and seam_direction==Vector2i.ZERO:
		queued_cross=Vector2i.ZERO; cross_target=Vector2i(999,999)
	var player_started := perf_probe.begin()
	accept_player_path()
	advance_player(delta,input)
	perf_probe.end("player_physics",player_started)
	if not harvest.is_empty():
		if not in_range() or selected != harvest["id"]:
			harvest.clear()
		else:
			harvest["elapsed"] = float(harvest["elapsed"])+delta
			if harvest["elapsed"] >= harvest["duration"]:
				finish_harvest(harvest["id"],harvest["kind"])
				harvest.clear()
	attack_cooldown = maxf(0,attack_cooldown-delta)
	if mob_runtime!=null:
		if is_instance_valid(enemy):
			var id := str(enemy.get_meta("id"))
			if not enemy_records.has(id): enemy_records[id]={"body":enemy,"health":enemy_hp}
			enemy_records[id]["health"]=enemy_hp
	var sim_started := perf_probe.begin()
	if mob_runtime!=null and not perf_probe.is_mode("no_mob_sim"): simulate_window(delta)
	perf_probe.end("mob_simulation",sim_started)
	var calendar_started := perf_probe.begin()
	clock.tick(delta)
	if mob_runtime!=null and not legacy_generation:
		if mob_runtime.life_day!=clock.day or mob_runtime.life_cursor<mob_runtime.life_queue.size():
			mob_runtime.tick_life(clock.day,region)
		elif region=="surface" and population_due(clock.day):
			tick_population(clock.day)
		if region=="surface": tick_neighbor_calendar(clock.day)
	perf_probe.end("calendar",calendar_started)
	needs.tick(delta)
	if needs.hunger<=0 or needs.thirst<=0:
		hp = maxf(0,hp-delta*2.0*(int(needs.hunger<=0)+int(needs.thirst<=0)))
	lighting_timer += delta
	if lighting_timer >= 0.5:
		lighting_timer = 0.0
		var light_started := perf_probe.begin()
		apply_lighting()
		perf_probe.end("lighting_tree_shadows",light_started)
	crafting.tick(delta)
	if hp<=0:
		death = true
		message("Öldün. Ayarlar → yükle.")
	refresh_timer += delta
	if refresh_timer>=0.15:
		refresh_timer=0
		refresh()

# Consume time, including the remainder after each waypoint, so cell borders
# do not insert a one-tick pause. Navigation and terrain contact stay authoritative.
func player_travel_speed(dry: bool, depth: float) -> float:
	# Historical V3 is an explicit regression mode, not current gameplay.
	if legacy_generation: return 4.5 if dry else 2.475
	if depth>=SWIM_DEPTH: return SWIM_SPEED
	return MobConfig.PLAYER_WALK if dry else MobConfig.PLAYER_WADE

func advance_player(delta: float, input: Vector2i) -> void:
	if seam_direction!=Vector2i.ZERO:
		advance_seam(delta)
		return
	var remaining := delta
	var old_cell := world.player_cell
	while remaining > 0.000001:
		if route.is_empty() and input != Vector2i.ZERO:
			var to: Vector2i = world.player_cell+input
			if world.can_travel(world.player_cell,to):
				route.append(Vector2(to))
				harvest.clear()
			elif not legacy_generation and not S.valid_nav(to):
				var d := boundary_direction(to)
				if d!=Vector2i.ZERO and try_cross_sector(d):
					advance_seam(remaining)
					return
		if route.is_empty():
			if queued_cross!=Vector2i.ZERO and player_path_token<0:
				if try_cross_sector(queued_cross):
					advance_seam(remaining)
					return
			break
		var next := Vector2i(route[0])
		if not world.can_travel(world.player_cell,next):
			route.clear()
			player.position = world.center(world.player_cell)
			break
		var target: Vector3 = world.center(next)
		var distance := Vector2(player.position.x,player.position.z).distance_to(Vector2(target.x,target.z))
		var depth := 0.0 if legacy_generation else world.swim_profile(player.position).y
		var speed := player_travel_speed(world.dry(next),depth)
		var travel := minf(distance,remaining*speed)
		player.position = world.move_on_surface(player.position,target,travel)
		remaining = maxf(0.0,remaining-travel/speed)
		if distance-travel <= 0.000001:
			player.position = target
			world.player_cell = next
			route.remove_at(0)
		else:
			break
	var stream_position := Vector3(player.position.x,2.0 if legacy_generation else player.position.y,player.position.z)
	if world.viewer.position.distance_squared_to(stream_position)>=0.16:
		world.set_terrain_anchor(stream_position)
	if world.player_cell != old_cell:
		world.update_roofs(world.player_cell)

# One active gameplay page, up to three visible neighboring pages and one
# generation worker. Page edges are not a boundary of the global world.
func boundary_direction(p: Vector2i) -> Vector2i:
	if p.x>=S.NAV_HALF: return Vector2i.RIGHT
	if p.x< -S.NAV_HALF: return Vector2i.LEFT
	if p.y>=S.NAV_HALF: return Vector2i.DOWN
	if p.y< -S.NAV_HALF: return Vector2i.UP
	return Vector2i.ZERO

func nearest_sector_direction() -> Vector2i:
	if seam_direction!=Vector2i.ZERO: return seam_direction
	if queued_cross!=Vector2i.ZERO: return queued_cross
	var p := world.player_cell
	var best := 29
	var result := Vector2i.ZERO
	for d: Vector2i in MobConfig.DIRECTIONS:
		var gap := S.NAV_HALF-1-p.x if d.x>0 else (p.x+S.NAV_HALF if d.x<0 else (S.NAV_HALF-1-p.y if d.y>0 else p.y+S.NAV_HALF))
		if gap<best:
			best=gap; result=d
	return result

# Circle-to-AABB distance is independent of the backing page index.
func page_distance_sq(page: Vector2i) -> float:
	var offset := Vector2(page-active_sector)*S.SECTOR_METRES
	var p := Vector2(player.position.x,player.position.z)-offset
	var d := Vector2(maxf(0.0,absf(p.x)-S.SECTOR_METRES*0.5),maxf(0.0,absf(p.y)-S.SECTOR_METRES*0.5))
	return d.length_squared()

func visual_radius_for_aspect(aspect: float) -> float:
	# Orthographic height is fixed; wider screens extend only static coverage.
	var span := camera.size*maxf(1.0,aspect)
	return clampf(span*0.75+20.0,MobConfig.STATIC_RADIUS,MobConfig.STATIC_MAX)

func visual_stream_radius() -> float:
	var size := get_viewport().get_visible_rect().size
	return visual_radius_for_aspect(size.x/maxf(size.y,1.0))

var stream_selection: Array[Vector2i]=[]
var stream_selection_pos:=Vector2(INF,INF)
var stream_selection_sector:=Vector2i(2147483647,2147483647)
var stream_selection_forced:=Vector2i.ZERO
var stream_selection_radius:=-1.0

func desired_stream_pages() -> Array[Vector2i]:
	var forced := seam_direction if seam_direction!=Vector2i.ZERO else queued_cross
	var xz:=Vector2(player.position.x,player.position.z)
	var radius:=visual_stream_radius()
	if xz==stream_selection_pos and active_sector==stream_selection_sector and forced==stream_selection_forced and radius==stream_selection_radius: return stream_selection
	stream_selection_pos=xz
	stream_selection_sector=active_sector
	stream_selection_forced=forced
	stream_selection_radius=radius
	var wanted: Array[Vector2i]=[]
	if forced!=Vector2i.ZERO and S.valid_sector(active_sector+forced): wanted.append(active_sector+forced)
	var extent := ceili(radius/S.SECTOR_METRES)+1
	var candidates: Array[Vector2i]=[]
	# A sector's distance is stable throughout this synchronous sort.
	var distances: Dictionary={}
	for z: int in range(-extent,extent+1):
		for x: int in range(-extent,extent+1):
			var page := active_sector+Vector2i(x,z)
			if page==active_sector or wanted.has(page) or not S.valid_sector(page): continue
			var distance := page_distance_sq(page)
			if distance<=radius*radius:
				candidates.append(page)
				distances[page]=distance
	candidates.sort_custom(func(a: Vector2i,b: Vector2i) -> bool:
		var da: float=distances[a]
		var db: float=distances[b]
		if da!=db: return da<db
		return a.x<b.x if a.x!=b.x else a.y<b.y)
	for page: Vector2i in candidates:
		if wanted.size()>=MAX_STREAM_PREVIEWS: break
		wanted.append(page)
	stream_selection=wanted
	return wanted

func stream_event(kind: String,page: Vector2i,cost_us: int=0,detail: String="") -> void:
	if stream_events.size()>=256: stream_events.pop_front()
	stream_events.append({"ticks_ms":Time.get_ticks_msec(),"kind":kind,"page":str(page),"us":cost_us,"detail":detail,"visible_pages":stream_pages.size(),"warm_pages":stream_warm_pages.size()})

func evict_oldest_warm_page() -> bool:
	if stream_warm_pages.is_empty(): return true
	var key: Vector2i=stream_warm_pages.keys()[0]
	var target: World=stream_warm_pages[key]
	if is_instance_valid(target):
		target.nav_pending.clear()
		if target.nav_index_job!=null: target.nav_index_job.cancel()
		for row: Dictionary in target.nav_jobs.values(): row.job.cancel()
		target.pump_navigation(false)
		if target.nav_index_job!=null or not target.nav_jobs.is_empty(): return false
		var began := Time.get_ticks_usec()
		if target==stream_ecology_target: cancel_stream_ecology()
		save_page_ecology(target)
		target.nav_peers.clear()
		target.neighbors.clear()
		target.queue_free()
		stream_event("evict",key,Time.get_ticks_usec()-began)
	stream_warm_pages.erase(key)
	stream_cache_evictions+=1
	return true

func park_stream_page(page: Vector2i,target: World) -> void:
	var began := Time.get_ticks_usec()
	target.hide()
	target.terrain_visibility(false)
	target.neighbors.clear()
	target.neighbor=null
	stream_warm_pages[page]=target
	stream_cache_parks+=1
	stream_cache_peak=maxi(stream_cache_peak,stream_warm_pages.size())
	stream_event("park",page,Time.get_ticks_usec()-began)

func reuse_stream_page(page: Vector2i) -> bool:
	if not stream_warm_pages.has(page) or stream_pages.size()>=MAX_STREAM_PREVIEWS: return false
	var began := Time.get_ticks_usec()
	var target: World=stream_warm_pages[page]
	stream_warm_pages.erase(page)
	if not is_instance_valid(target): return false
	var rel := page-active_sector
	target.position=Vector3(rel.x,0,rel.y)*S.SECTOR_METRES
	target.show()
	target.terrain_visibility(true)
	stream_pages[page]=target
	stream_cache_hits+=1
	stream_peak_pages=maxi(stream_peak_pages,stream_pages.size())
	var cost := Time.get_ticks_usec()-began
	stream_cache_peak_reuse_usec=maxi(stream_cache_peak_reuse_usec,cost)
	stream_event("cache_hit",page,cost)
	return true

func prune_stream_pages(wanted: Array[Vector2i]) -> void:
	for page: Vector2i in wanted:
		if not stream_pages.has(page): reuse_stream_page(page)
	var retired := 0
	for page: Vector2i in stream_pages.keys():
		if wanted.has(page): continue
		if retired>=1: break
		var target: World=stream_pages[page]
		if is_instance_valid(target) and target.static_ready:
			if stream_warm_pages.size()>=MAX_WARM_PAGES and not evict_oldest_warm_page(): break
			stream_pages.erase(page)
			if target==sector_preview: sector_preview=null
			park_stream_page(page,target)
		else:
			if target==preview_build_page: reset_preview_builder()
			if target==sector_preview: sector_preview=null
			stream_pages.erase(page)
			if is_instance_valid(target): target.queue_free()
			stream_event("discard_incomplete",page)
		retired+=1
	sync_stream_neighbors()

func request_sector_preview(d: Vector2i) -> void:
	if legacy_generation or d==Vector2i.ZERO or not S.valid_sector(active_sector+d): return
	var destination := active_sector+d
	if stream_pages.has(destination):
		select_stream_preview(destination)
		return
	if reuse_stream_page(destination):
		select_stream_preview(destination)
		return
	if stream_worker!=null or terrain_runtime.worker_busy() or is_instance_valid(preview_build_page) or stream_pages.size()>=MAX_STREAM_PREVIEWS: return
	stream_cache_misses+=1
	stream_event("cold_request",destination)
	var record := page_state(region,destination)
	var delta: Dictionary=record["edits"].duplicate(true)
	stream_worker=Thread.new()
	stream_worker_sector=destination; stream_worker_epoch=stream_epoch
	var error := stream_worker.start(Callable(World,"prepare_sector").bind(SEED+(71 if region=="cave" else 0),region=="cave",delta,destination,terrain_runtime.cache,terrain_runtime.cache.epoch()),Thread.PRIORITY_LOW)
	if error!=OK:
		stream_worker=null
		push_warning("Sector worker: "+error_string(error))
	else: stream_peak_workers=1

func pump_sector_stream() -> void:
	if legacy_generation: return
	# Multiple catch-up physics ticks must not each spend a full streaming budget.
	var frame := Engine.get_process_frames()
	if frame==stream_last_frame: return
	stream_last_frame=frame
	var pump_start := Time.get_ticks_usec()
	var wanted := desired_stream_pages()
	prune_stream_pages(wanted)
	stream_peak_prune_usec=maxi(stream_peak_prune_usec,Time.get_ticks_usec()-pump_start)
	window_visual_radius=visual_stream_radius()
	var size := get_viewport().get_visible_rect().size
	# Keep a static preload margin, but draw only the useful screen footprint.
	var native_radius := ceili(clampf(camera.size*maxf(1.0,size.x/maxf(1.0,size.y))*0.75+20.0,float(S.VIEW_M),window_visual_radius))
	terrain_runtime.set_frame(active_sector,player.position,float(native_radius),MobConfig.SIM_FAR,camera,stream_worker==null)
	if stream_worker!=null and not stream_worker.is_alive():
		var prepared: Variant=stream_worker.wait_to_finish()
		stream_worker=null
		if stream_worker_epoch==stream_epoch and prepared is Dictionary and not prepared.is_empty() and wanted.has(stream_worker_sector) and stream_pages.size()<MAX_STREAM_PREVIEWS:
			var d := stream_worker_sector-active_sector
			if d!=Vector2i.ZERO:
				var publish_start := Time.get_ticks_usec()
				var target := World.new()
				target.position=Vector3(d.x,0,d.y)*S.SECTOR_METRES
				add_child(target)
				target.setup(SEED+(71 if region=="cave" else 0),region=="cave",page_state(region,stream_worker_sector)["edits"],false,stream_worker_sector,prepared,true,terrain_runtime)
				stream_pages[stream_worker_sector]=target
				preview_build_page=target
				preview_build_record=page_state(region,stream_worker_sector).duplicate(true)
				preview_build_rng.seed=target.sector_seed
				preview_build_stage=0; preview_build_cursor=0
				stream_prepared_count+=1
				stream_peak_pages=maxi(stream_peak_pages,stream_pages.size())
				stream_peak_publish_usec=maxi(stream_peak_publish_usec,Time.get_ticks_usec()-publish_start)
				stream_event("cold_publish",stream_worker_sector,Time.get_ticks_usec()-publish_start)
	if is_instance_valid(preview_build_page):
		advance_preview_static()
		if preview_build_page.static_ready:
			stream_event("static_ready",preview_build_page.sector)
			reset_preview_builder()
	if not wanted.is_empty():
		select_stream_preview(wanted[0])
		for page: Vector2i in wanted:
			if not stream_pages.has(page):
				if stream_worker==null and not is_instance_valid(preview_build_page): request_sector_preview(page-active_sector)
				break
	else:
		sector_preview=null
		sync_stream_neighbors()
	var ecology_start := Time.get_ticks_usec()
	update_window_membership()
	stream_peak_ecology_usec=maxi(stream_peak_ecology_usec,Time.get_ticks_usec()-ecology_start)
	stream_peak_pump_usec=maxi(stream_peak_pump_usec,Time.get_ticks_usec()-pump_start)

# Only the circle determines live ecology. Prepare at most one additional
# page per tick; far page data and visual resources never run AI.
func update_window_membership() -> void:
	if legacy_generation or region!="surface": return
	if is_instance_valid(stream_ecology_target):
		advance_stream_ecology()
		return
	for page: Vector2i in stream_pages:
		var target: World=stream_pages[page]
		if not target.static_ready: continue
		if page_distance_sq(page)<=MobConfig.SIM_FAR*MobConfig.SIM_FAR and target.ecology.is_empty():
			start_stream_ecology(target,page_state(region,page,true))
			return
	# Published ecology remains resident until its cached page is evicted.

func start_stream_ecology(target: World,record: Dictionary,budget_usec: int=STREAM_ECOLOGY_SLICE_USEC) -> void:
	assert(not is_instance_valid(stream_ecology_target))
	stream_ecology_target=target
	stream_ecology_started_usec=Time.get_ticks_usec()
	target.ecology_slice_cancelled=false
	target.ecology_slice_deadline=stream_ecology_started_usec+maxi(1,budget_usec)
	var dormant: Dictionary=record.get("mob_state",{}).get("actors",{}).duplicate(true)
	var saved: Variant=dormant if record.has("mob_state") else null
	target.player_cell=target.cell_at(target.to_local(player.global_position))
	# Starts synchronously, then suspends only on the explicitly driven signal.
	run_stream_ecology(target,record,dormant,saved)
	stream_ecology_slices+=1
	stream_ecology_slice_peak_usec=maxi(stream_ecology_slice_peak_usec,Time.get_ticks_usec()-stream_ecology_started_usec)

func run_stream_ecology(target: World,record: Dictionary,dormant: Dictionary,saved: Variant) -> void:
	await build_page_ecology_sliced(target,record,Vector2i.ZERO,dormant,saved)
	target.ecology_slice_deadline=0
	if not target.ecology_slice_cancelled:
		stream_event("ecology_build",target.sector,Time.get_ticks_usec()-stream_ecology_started_usec)
	else:
		stream_event("ecology_cancel",target.sector)
	stream_ecology_target=null

func advance_stream_ecology(budget_usec: int=STREAM_ECOLOGY_SLICE_USEC) -> void:
	var target := stream_ecology_target
	if not is_instance_valid(target): return
	var started := Time.get_ticks_usec()
	target.ecology_slice_deadline=started+maxi(1,budget_usec)
	target.ecology_slice_resume.emit()
	stream_ecology_slices+=1
	stream_ecology_slice_peak_usec=maxi(stream_ecology_slice_peak_usec,Time.get_ticks_usec()-started)

func finish_stream_ecology() -> void:
	# A direct promotion may reach the boundary before a cold page finishes.
	# Finish exactly once before binding it as the active page.
	var target := stream_ecology_target
	if not is_instance_valid(target): return
	target.ecology_slice_deadline=0
	target.ecology_slice_resume.emit()
	assert(stream_ecology_target==null and not target.ecology.is_empty())

func cancel_stream_ecology() -> void:
	# Only used immediately before the whole unfinished page is discarded.
	# No partial actor set is published or written into save state.
	var target := stream_ecology_target
	if not is_instance_valid(target): return
	target.ecology_slice_cancelled=true
	target.ecology_slice_deadline=0
	target.ecology_slice_resume.emit()
	assert(stream_ecology_target==null and target.ecology.is_empty())


func window_pages() -> Array[World]:
	var pages: Array[World]=[world]
	for page: Vector2i in stream_pages:
		var target: World=stream_pages[page]
		if not target.ecology.is_empty() and page_distance_sq(page)<=MobConfig.SIM_FAR*MobConfig.SIM_FAR: pages.append(target)
	return pages

func simulate_window(delta: float) -> void:
	var pages := window_pages()
	var peers: Array[Node]=[]
	for target: World in pages: peers.append(target)
	# Include static/cancelled workers until they actually finish.
	for target: World in stream_pages.values():
		if not peers.has(target): peers.append(target)
	for target: World in stream_warm_pages.values():
		if is_instance_valid(target) and not peers.has(target): peers.append(target)
	for target: World in peers:
		target.nav_peers=peers
		# Reap completed workers from static pages without launching new jobs.
		if not pages.has(target): target.pump_navigation(false)
	var budget := {"ai":MobConfig.DECISIONS_PER_TICK,"paths":MobConfig.PATH_REQUESTS_PER_TICK}
	window_simulated_pages=pages.size()
	for i: int in range(pages.size()):
		var target: World=pages[(window_cursor+i)%pages.size()]
		var runtime: MobRuntime=mob_runtime if target==world else target.ecology["runtime"]
		if runtime==null: continue
		var at := target.to_local(player.global_position)
		if target!=world:
			target.player_cell=target.cell_at(at)
		var nav_started := perf_probe.begin()
		target.pump_navigation(not perf_probe.is_mode("no_nav_dispatch"))
		perf_probe.end("navigation_pump",nav_started)
		runtime.shared_budget=budget
		var index_started := perf_probe.begin()
		runtime.begin_step(delta,at)
		perf_probe.end("mob_index",index_started)
		var ai_started := perf_probe.begin()
		hp=runtime.simulate(delta,at,hp,perf_probe if perf_probe.running else null)
		perf_probe.end("mob_tick",ai_started)
		runtime.shared_budget={}
	window_cursor=(window_cursor+1)%pages.size()
	window_decisions=MobConfig.DECISIONS_PER_TICK-int(budget["ai"])
	window_paths=MobConfig.PATH_REQUESTS_PER_TICK-int(budget["paths"])
	window_peak_decisions=maxi(window_peak_decisions,window_decisions)
	window_peak_paths=maxi(window_peak_paths,window_paths)

# A single bounded calendar update in a second page per tick. The helper
# switches only page-local aliases during a synchronous population operation.
func tick_neighbor_calendar(day: int) -> void:
	var pages := window_pages()
	if pages.size()<2: return
	window_calendar_cursor=(window_calendar_cursor+1)%(pages.size()-1)
	var target: World=pages[1+window_calendar_cursor]
	var runtime: MobRuntime=target.ecology["runtime"]
	if runtime.life_day!=day or runtime.life_cursor<runtime.life_queue.size():
		runtime.tick_life(day,region)
		return
	# Avoid swapping six global aliases and allocating copies every physics
	# tick after this page's daily census and population pass are complete.
	var context: Dictionary=target.ecology.get("population",{})
	var group_count: int=target.ecology["groups"].size()+int(is_instance_valid(target.ecology["hunting"]))
	if int(context.get("day",-1))==day and int(context.get("cursor",0))>=group_count: return
	var current_world := world
	var current_sector := active_sector
	var current_runtime := mob_runtime
	var current_hunter := hunting
	var current_groups: Array[Node]=prey_groups.duplicate()
	var current_dormant := dormant_mobs
	var current_population := capture_population_context()
	world=target; active_sector=target.sector
	mob_runtime=runtime; hunting=target.ecology["hunting"]
	prey_groups.assign(target.ecology["groups"])
	dormant_mobs=target.ecology["dormant"]
	restore_population_context(target.ecology.get("population",{}))
	if population_due(day): tick_population(day)
	target.ecology["population"]=capture_population_context()
	world=current_world; active_sector=current_sector
	mob_runtime=current_runtime; hunting=current_hunter
	prey_groups.assign(current_groups); dormant_mobs=current_dormant
	restore_population_context(current_population)
# Static objects are generated ahead of entry. No preview mobs or pick
# collisions; the active provider registry is still the sole AI authority.

# Each candidate uses the original order, seed, terrain and geometry.
# A failed fallen-tree search is resumed rather than scanning 196 sites
# in one main-thread call.
func advance_preview_fallen(target: World,began: int) -> bool:
	var anchors: Array[Vector2i]=[Vector2i(-9,-8),Vector2i(9,-8),Vector2i(-9,8),Vector2i(9,8)]
	var offsets: Array[int]=[0,-1,1,-2,2,-3,3]
	var tested := 0
	while preview_build_cursor<4 and (tested==0 or (tested<8 and Time.get_ticks_usec()-began<STATIC_SLICE_USEC)):
		var slot := preview_build_cursor
		var id := "surface:fallen_tree:%d"%slot
		if preview_build_record["removed"].has(id):
			preview_build_cursor+=1; preview_fallen_attempt=0; preview_fallen_site=0
			continue
		var anchor := anchors[slot]
		var species: String=["oak","pine","birch","willow"][slot]
		var family := VoxelTrees.Hybrid.variant(anchor,species)
		var adult_index := posmod(anchor.x*31+anchor.y*47,5)
		if species=="oak": family=VoxelTrees.Hybrid.OAK_VARIANTS[adult_index]
		if species=="pine": family=VoxelTrees.Hybrid.PINE_VARIANTS[adult_index]
		var turn := posmod(slot+preview_fallen_attempt,4)
		var columns := VoxelTrees.fallen_projection(family,turn)
		var at := anchor+Vector2i(offsets[int(preview_fallen_site/7)],offsets[preview_fallen_site%7])
		var layout := target.fallen_layout(at,columns,Vector2i(999,999))
		tested+=1
		if not layout.is_empty():
			target.spawn_fallen(id,at,family,turn,layout)
			preview_build_cursor+=1; preview_fallen_attempt=0; preview_fallen_site=0
		else:
			preview_fallen_site+=1
			if preview_fallen_site>=49:
				preview_fallen_site=0; preview_fallen_attempt+=1
				if preview_fallen_attempt>=4:
					preview_build_cursor+=1; preview_fallen_attempt=0
	return preview_build_cursor>=4

func advance_preview_branches(target: World,began: int) -> bool:
	if not preview_branch_initialized:
		preview_branch_initialized=true
		preview_branch_saved=preview_build_record.has("branches")
		preview_branch_parents=preview_build_record["branches"].duplicate() if preview_branch_saved else branch_parents(target)
		preview_branch_records=[]
		preview_build_cursor=0
	var count := 0
	while preview_build_cursor<preview_branch_parents.size() and (count==0 or (count<4 and Time.get_ticks_usec()-began<STATIC_SLICE_USEC)):
		if preview_branch_saved:
			var record: Dictionary=preview_branch_parents[preview_build_cursor]
			if not preview_build_record["removed"].has(record["id"]): target.spawn_branch(record)
		else:
			populate_parent_branches(target,preview_branch_parents[preview_build_cursor],preview_branch_records)
		preview_build_cursor+=1; count+=1
	if preview_build_cursor<preview_branch_parents.size(): return false
	if not preview_branch_saved: preview_build_record["branches"]=preview_branch_records
	target.prepared_branches=preview_build_record.get("branches",[]).duplicate(true)
	return true

func advance_preview_static() -> void:
	var target := preview_build_page
	var began := Time.get_ticks_usec()
	var stage := preview_build_stage
	match stage:
		0:
			target.batch_static=true
			populate_start_resources(target,preview_build_record,region)
			preview_build_stage=1; preview_build_cursor=0
		1:
			var count := 0
			while preview_build_cursor<95 and count<8 and (count==0 or Time.get_ticks_usec()-began<STATIC_SLICE_USEC):
				populate_random_resource(target,preview_build_record,region,preview_build_rng,preview_build_cursor)
				preview_build_cursor+=1; count+=1
			if preview_build_cursor>=95: preview_build_stage=2; preview_build_cursor=0
		2:
			var placed: Array=preview_build_record["placed"]
			if preview_build_cursor<placed.size():
				var item: Dictionary=placed[preview_build_cursor]
				target.add_structure(str(item["id"]),str(item["kind"]),Vector2i(int(item["x"]),int(item["z"])),int(item["rotation"]))
				preview_build_cursor+=1
			else:
				target.batch_static=false
				preview_held=hold_saved_branches(target,preview_build_record)
				preview_build_stage=3; preview_build_cursor=0
		3:
			if region!="surface" or advance_preview_fallen(target,began):
				for p: Vector2i in preview_held: target.reserved.erase(p)
				preview_held.clear()
				preview_build_cursor=0
				preview_build_stage=4
		4:
			if region!="surface" or advance_preview_branches(target,began): preview_build_stage=5
		5:
			if VoxelTrees.baked.size()==VoxelTrees.BAKE_FAMILIES.size(): target.refresh_tree_impostors()
			preview_build_stage=6
		6:
			target.rebuild_decor(Vector2i(999,999),0,true)
			preview_build_stage=7
		7:
			if target.advance_decor_build():
				target.set_pick_enabled(false)
				target.static_ready=true
				preview_build_stage=8
	var elapsed := Time.get_ticks_usec()-began
	preview_peak_slice_usec=maxi(preview_peak_slice_usec,elapsed)
	preview_stage_peaks[stage]=maxi(int(preview_stage_peaks.get(stage,0)),elapsed)
	preview_stage_total[stage]=int(preview_stage_total.get(stage,0))+elapsed
	preview_stage_calls[stage]=int(preview_stage_calls.get(stage,0))+1

func request_sector_path(outside: Vector2i) -> void:
	var d := boundary_direction(outside)
	if d==Vector2i.ZERO or not S.valid_sector(active_sector+d): return
	var boundary := Vector2i(clampi(outside.x,-S.NAV_HALF,S.NAV_HALF-1),clampi(outside.y,-S.NAV_HALF,S.NAV_HALF-1))
	var local := outside-d*S.SECTOR_WIDTH
	local=Vector2i(clampi(local.x,-S.NAV_HALF,S.NAV_HALF-1),clampi(local.y,-S.NAV_HALF,S.NAV_HALF-1))
	request_player_path([boundary])
	queued_cross=d; cross_target=local
	request_sector_preview(d)

func sector_entry_clear(record: Dictionary,p: Vector2i) -> bool:
	for building: Dictionary in record.get("placed",[]):
		var at := Vector2i(int(building["x"]),int(building["z"]))
		var extent := 1 if building["kind"]=="cabin" else 0
		if maxi(absi(at.x-p.x),absi(at.y-p.y))<=extent: return false
	for branch: Dictionary in record.get("branches",[]):
		if not record["removed"].has(branch["id"]) and Vector2i(int(branch["x"]),int(branch["z"]))==p: return false
	for a: Dictionary in record.get("mob_state",{}).get("actors",{}).values():
		if MobConfig.cell_value(a["cell"])==p: return false
	for corpse: Dictionary in record.get("carcasses",{}).values():
		if MobConfig.cell_value(corpse["cell"])==p: return false
	return true

func legal_sector_edge(d: Vector2i) -> bool:
	var adjacent: World=stream_pages.get(active_sector+d)
	if not is_instance_valid(adjacent) or not adjacent.static_ready: return false
	var from := world.player_cell
	var to := from+d-S.SECTOR_WIDTH*d
	if S.valid_nav(from+d) or not S.valid_nav(to) or not world.passable(from) or not adjacent.passable(to): return false
	if not sector_entry_clear(page_state(region,active_sector+d),to): return false
	# Check the same fine-column, lava and clearance rules across both pages.
	var previous := world.height_at(from)
	if absi(previous-adjacent.height_at(to))>S.MAX_STEP: return false
	var start := S.nav_sample(from)
	for i: int in range(1,S.NAV_VOXELS+1):
		var sample := start+d*i
		var source: World=world if S.valid_voxel(sample) else adjacent
		var local := sample if source==world else sample-d*S.SECTOR_VOXELS
		var h := source.voxel_height(local)
		if absi(h-previous)>S.MAX_STEP or source.lava_voxel(local) or (source.cave and source.generator.cave_clearance(local)<8): return false
		previous=h
	return true

func try_cross_sector(d: Vector2i) -> bool:
	if legacy_generation or not ready_world or absi(d.x)+absi(d.y)!=1 or S.valid_nav(world.player_cell+d) or not S.valid_sector(active_sector+d): return false
	var adjacent: World=stream_pages.get(active_sector+d)
	if not is_instance_valid(adjacent) or not adjacent.static_ready:
		request_sector_preview(d)
		return false
	# A ready visual page is not yet a ready gameplay page. Normal pumping
	# completes the destination before the real-time seam walk begins.
	if region=="surface" and adjacent.ecology.is_empty():
		return false
	if not terrain_runtime.page_ready(adjacent.sector,AABB(Vector3(S.nav_center(world.player_cell+d-d*S.SECTOR_WIDTH).x-0.2,0,S.nav_center(world.player_cell+d-d*S.SECTOR_WIDTH).y-0.2),Vector3(0.4,1,0.4)),true): return false
	select_stream_preview(active_sector+d)
	if not legal_sector_edge(d):
		queued_cross=Vector2i.ZERO; cross_target=Vector2i(999,999)
		return false
	seam_direction=d
	seam_after=cross_target
	queued_cross=Vector2i.ZERO
	cross_target=Vector2i(999,999)
	harvest.clear()
	return true

# Walk the ordinary 0.8 m edge in real time, including the neighbor's
# fine terrain support. Rebase only after reaching the next cell center.
func advance_seam(delta: float) -> void:
	var d := seam_direction
	if d==Vector2i.ZERO or not is_instance_valid(sector_preview): return
	var destination := world.player_cell+d-d*S.SECTOR_WIDTH
	var offset := Vector3(d.x,0,d.y)*S.SECTOR_METRES
	var target := sector_preview.center(destination)+offset
	var distance := Vector2(player.position.x,player.position.z).distance_to(Vector2(target.x,target.z))
	var speed := player_travel_speed(sector_preview.dry(destination),world.swim_profile(player.position).y)
	var travel := minf(distance,delta*speed)
	player.position=world.move_on_surface(player.position,target,travel)
	world.set_terrain_anchor(player.position)
	if distance-travel>0.000001: return
	player.position=target
	var after := seam_after
	var page := active_sector+d
	var next_world := sector_preview
	var old_camera := camera.position-offset
	var old_focus := camera_focus-offset
	var old_motion := motion_previous-offset
	var old_visual_height := visual_height
	var started := Time.get_ticks_usec()
	switch_region(region,destination,true,page,next_world)
	stream_last_activation_usec=Time.get_ticks_usec()-started
	camera.position=old_camera
	camera_focus=old_focus
	motion_previous=old_motion
	visual_height=old_visual_height
	if S.valid_nav(after) and after!=destination: request_player_path([after])

func _exit_tree() -> void:
	if startup_worker!=null:
		terrain_runtime.cache.advance_epoch(false)
		startup_worker.wait_to_finish()
		startup_worker=null
	World.terrain_noise_trial=false
	VoxelTrees.wood_impostor_enabled=VoxelTrees.WOOD_TRIAL_DEFAULT
	VoxelTrees.northern_enabled=false
	VoxelTrees.northern_batch_enabled=true
	if is_instance_valid(stream_ecology_target): cancel_stream_ecology()
	if stream_worker!=null:
		stream_worker.wait_to_finish()
		stream_worker=null

func apply_lighting() -> void:
	var daylight := clock.light_level()
	sun.light_energy = 0.38 if region=="cave" else daylight*0.82
	sun.rotation_degrees.x = -38.0-daylight*28.0
	env.environment.ambient_light_energy = 0.45 if region=="cave" else 0.30+daylight*0.32
	if not legacy_generation:
		env.environment.background_color=Color("#08090b") if region=="cave" else Color("#777f70")
		env.environment.ambient_light_color=Color("#b4b9c7") if region=="cave" else Color("#e0dfca")
		if region=="cave":
			sun.light_energy=0.13
			env.environment.ambient_light_energy=0.32
	if is_instance_valid(world):
		world.update_tree_light(daylight,sun.basis)
	for target: World in stream_pages.values():
		if is_instance_valid(target): target.update_tree_light(daylight,sun.basis)

func refresh() -> void:
	var next_hud: String = "%s | Gün %d %02d:00\nCan %d   Açlık %d   Su %d\nOdun %d  Tahta %d  Taş %d  Meyve %d\nTezgâh %d  | Sv %d XP %d" % ["Mağara" if region=="cave" else "TAMU",clock.day,int(clock.time_of_day*24),hp,needs.hunger,needs.thirst,inventory.count(inventory.bag),inventory.count_item(inventory.bag,&"core:wood_plank"),inventory.count_item(inventory.bag,&"core:stone"),inventory.count_item(inventory.bag,&"tamu:berry"),inventory.count_item(inventory.bag,&"core:workbench"),1+int(xp/25),xp]
	if hud.text!=next_hud: hud.text=next_hud
	var next_context := "Etkileşim: "+resource_label(selected_kind()) if not selected.is_empty() else "Etkileşim"
	if context.text!=next_context: context.text=next_context
	var next_disabled := not in_range() or death
	if context.disabled!=next_disabled: context.disabled=next_disabled
	if is_instance_valid(select_marker):
		var node: Node3D = world.objects.get(selected)
		select_marker.visible = is_instance_valid(node) and placement.is_empty()
		if select_marker.visible: select_marker.position = world.interaction_position(node,player.position)+Vector3(0,0.08,0)

# These explicit operations are the lifecycle foundation for later regional
# simulation. No automatic distance-based suspension is introduced in A2.
func materialize_mob(id: String,record: Dictionary) -> bool:
	if not ready_world or legacy_generation or mob_runtime==null: return false
	if dormant_mobs.has(id) and dormant_mobs[id]!=record: return false
	if MobConfig.is_birth_id(id) and not dormant_mobs.has(id): return false
	var actors: Dictionary=capture_mob_state()["actors"]
	actors[id]=record
	if not MobConfig.valid_population_records(actors,state().get("carcasses",{}),region,state().get("mob_counts",{})): return false
	if not mob_runtime.activate_record(id,record,region,state().get("mob_counts",{}),state()["removed"]): return false
	dormant_mobs.erase(id)
	mob_runtime.begin_step(0.0,player.position)
	# Old records without life must round-trip unchanged on an explicit wake.
	# They join the next bounded calendar pass; saved age is advanced only
	# if the game day actually advanced while they were dormant.
	if record.has("life"): mob_runtime.advance_life_actor(id,clock.day,region)
	return true

func hibernate_mob(id: String) -> bool:
	if not ready_world or legacy_generation or mob_runtime==null or selected==id or dormant_mobs.has(id): return false
	var record := mob_runtime.deactivate_record(id,region,state().get("mob_counts",{}))
	if record.is_empty(): return false
	dormant_mobs[id]=record
	mob_runtime.begin_step(0.0,player.position)
	return true

func wake_mob(id: String) -> bool:
	if not dormant_mobs.has(id): return false
	return materialize_mob(id,dormant_mobs[id])

func spawn_mob(species: String,record: Dictionary) -> String:
	if not ready_world or legacy_generation or mob_runtime==null: return ""
	for slot: int in range(MobConfig.configured_slots(species,state().get("mob_counts",{}))):
		var id := MobConfig.instance_id(species,slot,region)
		if id.is_empty() or state()["removed"].has(id) or dormant_mobs.has(id) or mob_runtime.contains_id(id): continue
		if materialize_mob(id,record): return id
	return ""

# One census per region/day; each subsequent tick handles one group.
# No parent-pair searches, repeated save serialization or 30-second retries.
func population_due(day: int) -> bool:
	return population_day!=day or population_cursor<prey_groups.size()+int(is_instance_valid(hunting))

func census_member(id: String,a: Dictionary,dormant: bool=false) -> void:
	var species := MobConfig.instance_species(id,region)
	if species.is_empty() or species=="core:legacy_enemy" or float(a.get("health",0.0))<=0.0: return
	var key := MobConfig.population_key(id,region)
	population_live[key]=int(population_live.get(key,0))+1
	population_occupied[key]=int(population_occupied.get(key,0))+1
	var age := str(a.get("age","adult"))
	if dormant and a.has("life"): age=MobConfig.life_stage(MobConfig.SPECIES[species],int(a["life"]["days"]))
	if age=="adult": population_adults[key]=int(population_adults.get(key,0))+1
	if MobConfig.SPECIES[species]["category"]=="prey": population_prey+=1

func tick_population(day: int) -> void:
	if not ready_world or legacy_generation or region!="surface" or day!=clock.day: return
	if population_day!=day:
		population_day=day; population_cursor=0; population_hunter_cursor=0; population_search={}; population_passes+=1
		if is_instance_valid(hunting): hunting.decay_carcasses(day)
		var removed: Dictionary=state()["removed"]
		var corpses: Dictionary=state().get("carcasses",{})
		for id: Variant in removed.keys():
			if id is String and MobConfig.is_birth_id(id) and MobConfig.instance_species(id,region)!="" and int(String(id).get_slice(":",4))<day and not corpses.has(id):
				removed.erase(id)
		population_live.clear(); population_adults.clear(); population_occupied.clear(); population_prey=0
		for source: Dictionary in mob_runtime.sources:
			for id: String in source["actors"]: census_member(id,source["actors"][id])
		for id: String in dormant_mobs: census_member(id,dormant_mobs[id],true)
		for id: String in corpses:
			var key := MobConfig.population_key(id,region)
			population_occupied[key]=int(population_occupied.get(key,0))+1
	var total := prey_groups.size()+int(is_instance_valid(hunting))
	if population_cursor>=total: return
	if population_cursor<prey_groups.size():
		var provider: Node=prey_groups[population_cursor]
		if try_population(provider.mob_species(),int(provider.group_index),provider,day,true)==POPULATION_PENDING: return
		population_search={}
	else:
		var species_list := MobConfig.hunter_species(region)
		if population_hunter_cursor<species_list.size():
			if try_population(species_list[population_hunter_cursor],0,hunting,day,true)==POPULATION_PENDING: return
			population_search={}
			population_hunter_cursor+=1
			if population_hunter_cursor<species_list.size(): return
	population_cursor+=1

func birth_outcome(species: String,reason: String) -> String:
	if observe_births:
		if not birth_outcomes.has(species): birth_outcomes[species]={}
		var counts: Dictionary=birth_outcomes[species]
		counts[reason]=int(counts.get(reason,0))+1
	return ""

func population_hidden(p: Vector3) -> bool:
	p=world.to_global(p)
	if p.distance_squared_to(player.global_position)<MobConfig.POPULATION_PLAYER_CLEARANCE*MobConfig.POPULATION_PLAYER_CLEARANCE: return false
	# Conservative body/canopy margin; no appearance inside the actual camera.
	if camera.is_position_in_frustum(p+Vector3(0,1,0)): return false
	for x: float in [-2.0,2.0]:
		for z: float in [-2.0,2.0]:
			if camera.is_position_in_frustum(p+Vector3(x,1,z)): return false
	return true

func try_population(species: String,group: int,provider: Node,day: int,sliced: bool=false) -> String:
	var entry: Dictionary=MobConfig.SPECIES[species]
	var predator: bool=entry["category"]=="hunter"
	var key := species if predator else MobConfig.group_id(species,group,region)
	var counts: Dictionary=state().get("mob_counts",{})
	var limits := MobConfig.regional_population(species,counts,population_prey)
	var live := int(population_live.get(key,0))
	if live>=limits.y: return birth_outcome(species,"target")
	if int(population_occupied.get(key,0))>=limits.z: return birth_outcome(species,"capacity")
	var migrant := bool(entry["life"].get("migration_only",false)) or live<limits.x or int(population_adults.get(key,0))<2
	if live>=limits.x and day%int(entry["life"]["birth_interval"])!=0: return ""
	var born := MobConfig.birth_id(species,group,day,region)
	var arrival := MobConfig.migration_id(species,group,day,region)
	var id := arrival if migrant else born
	if id.is_empty(): return birth_outcome(species,"id_used")
	for candidate: String in [born,arrival]:
		if not candidate.is_empty() and (state()["removed"].has(candidate) or dormant_mobs.has(candidate) or mob_runtime.contains_id(candidate)): return birth_outcome(species,"id_used")
	var anchor := Vector2i.ZERO
	var has_anchor := false
	var members: Dictionary=provider.hunters if predator else provider.animals
	for member: Dictionary in members.values():
		if float(member.get("health",0.0))<=0.0: continue
		anchor=member["cell"]; has_anchor=true; break
	# Empty herds may receive an adult migrant even after every old ID died.
	# Keep the shared armored home exactly as stored, including dormant saves.
	var rng := RandomNumberGenerator.new()
	rng.seed=hash(id)+world.sector_seed
	var first := 0
	if sliced and population_search.get("id","")==id:
		first=int(population_search["attempt"])
		rng.state=int(population_search["rng"])
		anchor=population_search["anchor"]
		has_anchor=bool(population_search["has_anchor"])
	var began := Time.get_ticks_usec()
	for attempt: int in range(first,MobConfig.POPULATION_SITE_BUDGET):
		if sliced and attempt>first and (attempt-first>=POPULATION_SLICE_ATTEMPTS or Time.get_ticks_usec()-began>=POPULATION_SLICE_USEC):
			population_search={"id":id,"attempt":attempt,"rng":rng.state,"anchor":anchor,"has_anchor":has_anchor}
			return POPULATION_PENDING
		var p := Vector2i.ZERO
		if has_anchor and attempt<MobConfig.POPULATION_LOCAL_SAMPLES:
			p=anchor+Vector2i(rng.randi_range(-9,9),rng.randi_range(-9,9))
		else:
			if not migrant and has_anchor: break
			p=Vector2i(rng.randi_range(-S.NAV_HALF+1,S.NAV_HALF-2),rng.randi_range(-S.NAV_HALF+1,S.NAV_HALF-2))
		population_site_checks+=1
		if not world.inside(p) or not population_hidden(world.center(p)): continue
		if predator:
			if not hunting.c05_open(p,null,species) or not hunting.c05_spawn_clear(p): continue
		elif not provider.site_ok(p,id) or not world.flat_patch(p) or not provider.food_at(p): continue
		var home := MobConfig.cell_data(p)
		if species=="core:kabuk_sirti" and bool(provider.has_herd_home): home=MobConfig.cell_data(provider.herd_home)
		var record := MobConfig.newborn_record(species,p,home,day,migrant)
		if not mob_runtime.activate_record(id,record,region,counts,state()["removed"]): continue
		population_live[key]=live+1
		population_occupied[key]=int(population_occupied.get(key,0))+1
		if migrant: population_adults[key]=int(population_adults.get(key,0))+1
		if not predator: population_prey+=1
		mob_runtime.begin_step(0.0,world.to_local(player.global_position))
		birth_outcome(species,"migrant" if migrant else "born")
		return id
	return birth_outcome(species,"no_hidden_site")

func capture_mob_state() -> Dictionary:
	var actors := dormant_mobs.duplicate(true)
	for provider: Node in prey_groups:
		if is_instance_valid(provider): actors.merge(provider.save_live_records(),true)
	if is_instance_valid(hunting): actors.merge(hunting.save_live_records(),true)
	# Test enemy is deliberately not persisted in V4.
	actors.erase(MobConfig.initial_id("core:legacy_enemy",0,region))
	for id: Variant in actors.keys():
		if state()["removed"].has(id): actors.erase(id)
	return {"version":1,"actors":actors}

func snapshot() -> Dictionary:
	if not legacy_generation:
		for target: World in stream_pages.values(): save_page_ecology(target)
		for target: World in stream_warm_pages.values(): save_page_ecology(target)
	var result := {"format":"tamu-voxel-v3" if legacy_generation else "tamu-voxel-v4","seed":SEED,"region":region,"cell":[world.player_cell.x,world.player_cell.y],"return":[surface_return.x,surface_return.y],"regions":regions.duplicate(true),"inventory":inventory.snapshot_all(),"quests":quests.snapshot_all(),"clock":clock.to_save(),"needs":needs.to_save(),"hp":hp,"xp":xp,"points":stat_points,"strength":strength,"serial":serial}
	if not legacy_generation:
		result["appearance"]=character_appearance.duplicate(true)
		result["sector"]=[active_sector.x,active_sector.y]
		result["return_sector"]=[return_sector.x,return_sector.y]
		result["streamed_regions"]=streamed_regions.duplicate(true)
		if active_sector==Vector2i.ZERO: result["regions"][region]["mob_state"]=capture_mob_state()
		else: result["streamed_regions"][S.sector_key(region,active_sector)]["mob_state"]=capture_mob_state()
	return result

func save_game(slot: int = -1) -> Error:
	if slot<0: slot=3 if legacy_generation else 4
	if crafting.is_active() or not harvest.is_empty() or not route.is_empty() or player_path_token>=0 or queued_cross!=Vector2i.ZERO or seam_direction!=Vector2i.ZERO:
		return ERR_BUSY
	return SaveManager.save_slot(slot,snapshot(),"TAMU Voxel")

func exact_int(value: Variant, low: int, high: int) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	return float(value) == float(int(value)) and int(value)>=low and int(value)<=high

func valid_cell(v: Variant) -> bool:
	return v is Array and v.size()==2 and (v[0] is int or v[0] is float) and (v[1] is int or v[1] is float) and exact_int(v[0],-S.NAV_HALF,S.NAV_HALF-1) and exact_int(v[1],-S.NAV_HALF,S.NAV_HALF-1) and float(int(v[0]))==float(v[0]) and float(int(v[1]))==float(v[1])

func valid_sector_data(value: Variant) -> bool:
	return value is Array and value.size()==2 and exact_int(value[0],-S.SECTOR_LIMIT,S.SECTOR_LIMIT) and exact_int(value[1],-S.SECTOR_LIMIT,S.SECTOR_LIMIT)

func validate_page_record(record: Variant,r: String,day: Variant) -> Error:
	if not record is Dictionary or not record.get("edits") is Dictionary or not record.get("removed") is Dictionary or not record.get("placed") is Array:
		return ERR_INVALID_DATA
	var counts: Variant=record.get("mob_counts",{})
	if not MobConfig.valid_counts(counts,r): return ERR_INVALID_DATA
	if record.has("mob_state") and (legacy_generation or not MobConfig.valid_mob_state(record.mob_state,r,counts,record.removed)): return ERR_INVALID_DATA
	if record.has("mob_state"):
		for actor_record: Dictionary in record.mob_state.actors.values():
			if actor_record.has("life") and not MobConfig.finite_between(day,float(actor_record["life"]["day"]),2147483647.0): return ERR_INVALID_DATA
	if record.has("carcasses"):
		if not record.carcasses is Dictionary or record.carcasses.size()>MobConfig.population_capacity(r,counts,false): return ERR_INVALID_DATA
		for id: Variant in record.carcasses:
			if not id is String or not record.removed.has(id): return ERR_INVALID_DATA
			var limit := MobConfig.configured_corpse_limit(String(id),r,counts)
			if limit<=0: return ERR_INVALID_DATA
			if MobConfig.is_birth_id(id) and not MobConfig.finite_between(day,float(int(String(id).get_slice(":",4))),2147483647.0): return ERR_INVALID_DATA
			var corpse: Variant=record.carcasses[id]
			if not corpse is Dictionary or not valid_cell(corpse.get("cell")) or not exact_int(corpse.get("portions"),1,limit): return ERR_INVALID_DATA
			if corpse.has("decay_day") and not exact_int(corpse["decay_day"],1,2147483647): return ERR_INVALID_DATA
	if not MobConfig.valid_population_records(record.get("mob_state",{}).get("actors",{}),record.get("carcasses",{}),r,counts): return ERR_INVALID_DATA
	if record.has("branches"):
		if not record.branches is Array or record.branches.size()>128 or (r=="cave" and not record.branches.is_empty()): return ERR_INVALID_DATA
		var seen: Dictionary = {}
		for branch: Variant in record.branches:
			if not branch is Dictionary or not valid_cell([branch.get("x"),branch.get("z")]) or not branch.get("family") in VoxelTrees.BAKE_FAMILIES or not exact_int(branch.get("style"),0,1) or not exact_int(branch.get("turn"),0,7) or not branch.get("parent") is String: return ERR_INVALID_DATA
			var id := "surface:branch:%d:%d" % [int(branch.x),int(branch.z)]
			if branch.get("id")!=id or seen.has(id): return ERR_INVALID_DATA
			seen[id]=true
	for k: Variant in record.edits:
		var parts := String(k).split(":")
		if parts.size()!=2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not valid_cell([int(parts[0]),int(parts[1])]) or not (record.edits[k] is int or record.edits[k] is float) or not exact_int(record.edits[k],-S.EDIT_DEPTH,S.EDIT_DEPTH):
			return ERR_INVALID_DATA
	for p: Variant in record.placed:
		if not p is Dictionary or not p.get("kind") in ["bench","cabin"] or not valid_cell([p.get("x"),p.get("z")]) or not p.get("id") is String or not exact_int(p.get("rotation"),0,3):
			return ERR_INVALID_DATA
	return OK

func restore(data: Dictionary) -> Error:
	if data.get("format")!=("tamu-voxel-v3" if legacy_generation else "tamu-voxel-v4") or not exact_int(data.get("seed"),SEED,SEED) or not data.get("region") in ["surface","cave"] or not valid_cell(data.get("cell")) or not valid_cell(data.get("return")):
		return ERR_INVALID_DATA
	var appearance_value: Variant = data.get("appearance",Appearance.defaults())
	if not legacy_generation and not Appearance.valid(appearance_value): return ERR_INVALID_DATA
	for k: String in ["inventory","quests","regions","clock","needs"]:
		if not data.get(k) is Dictionary:
			return ERR_INVALID_DATA
	if inventory.validate_snapshot_all(data.inventory)!=OK or quests.validate_snapshot_all(data.quests)!=OK:
		return ERR_INVALID_DATA
	for r: String in ["surface","cave"]:
		if validate_page_record(data.regions.get(r),r,data.clock.get("day"))!=OK: return ERR_INVALID_DATA
	var saved_pages: Variant=data.get("streamed_regions",{})
	var saved_sector: Variant=data.get("sector",[0,0])
	var saved_return_sector: Variant=data.get("return_sector",[0,0])
	if not saved_pages is Dictionary or not valid_sector_data(saved_sector) or not valid_sector_data(saved_return_sector): return ERR_INVALID_DATA
	if legacy_generation and (not saved_pages.is_empty() or saved_sector!=[0,0] or saved_return_sector!=[0,0]): return ERR_INVALID_DATA
	for key: Variant in saved_pages:
		if not key is String: return ERR_INVALID_DATA
		var parts := String(key).split(":")
		if parts.size()!=3 or parts[0] not in ["surface","cave"] or not parts[1].is_valid_int() or not parts[2].is_valid_int(): return ERR_INVALID_DATA
		if absi(int(parts[1]))>S.SECTOR_LIMIT or absi(int(parts[2]))>S.SECTOR_LIMIT: return ERR_INVALID_DATA
		var page := Vector2i(int(parts[1]),int(parts[2]))
		if page==Vector2i.ZERO or not S.valid_sector(page) or S.sector_key(parts[0],page)!=key: return ERR_INVALID_DATA
		if validate_page_record(saved_pages[key],parts[0],data.clock.get("day"))!=OK: return ERR_INVALID_DATA
	var load_page := Vector2i(int(saved_sector[0]),int(saved_sector[1]))
	if load_page!=Vector2i.ZERO and not saved_pages.has(S.sector_key(String(data.region),load_page)): return ERR_INVALID_DATA
	for k: String in ["xp","points","strength","serial"]:
		if not exact_int(data.get(k),0,2147483647):
			return ERR_INVALID_DATA
	for k: String in ["time_of_day","day"]:
		if not (data.clock.get(k) is int or data.clock.get(k) is float) or not is_finite(float(data.clock[k])):
			return ERR_INVALID_DATA
	if not exact_int(data.clock.day,1,2147483647) or float(data.clock.time_of_day)<0 or float(data.clock.time_of_day)>=1:
		return ERR_INVALID_DATA
	for k: String in ["hunger","thirst"]:
		if not (data.needs.get(k) is int or data.needs.get(k) is float) or not is_finite(float(data.needs[k])) or float(data.needs[k])<0 or float(data.needs[k])>100:
			return ERR_INVALID_DATA
	for k: String in ["hp"]:
		if not (data.get(k) is int or data.get(k) is float) or not is_finite(float(data[k])) or float(data[k])<0:
			return ERR_INVALID_DATA
	if not legacy_generation: character_appearance=Appearance.canonical(appearance_value)
	inventory.restore_all(data.inventory)
	quests.restore_all(data.quests)
	regions = data.regions.duplicate(true)
	streamed_regions=saved_pages.duplicate(true)
	return_sector=Vector2i(int(saved_return_sector[0]),int(saved_return_sector[1]))
	clock.load_save(data.clock)
	needs.load_save(data.needs)
	hp = clampf(float(data.hp),0,100)
	xp=int(data.xp)
	stat_points=int(data.points)
	strength=int(data.strength)
	serial=int(data.serial)
	surface_return=Vector2i(int(data["return"][0]),int(data["return"][1]))
	crafting = Crafting.new(inventory)
	crafting.craft_finished.connect(func(result: Dictionary):
		if result.get("ok",false): award_xp(4)
		message("Üretim: "+String(result.get("status",""))))
	switch_region(String(data.region),Vector2i(int(data.cell[0]),int(data.cell[1])),false,load_page)
	death=hp<=0
	if death: death_visual_time=CharacterVisual.ActionPlayer.duration("death")
	paused_game=false
	clear_panel()
	refresh()
	return OK

func load_game(slot: int = -1) -> Error:
	if slot<0: slot=3 if legacy_generation else 4
	var result: Dictionary = SaveManager.load_slot(slot)
	if not result.get("ok",false):
		return int(result.get("err",ERR_CANT_OPEN)) as Error
	return restore(result.state)

# Region-scoped coordinator, sharing the existing authoritative dictionaries.
# New biological species register once; their own policy/HP/save remains theirs.
func setup_mob_runtime() -> void:
	if world.ecology.is_empty(): mob_runtime=MobRuntime.new()
	else: mob_runtime=world.ecology["runtime"]
	mob_runtime.windowed=not legacy_generation
	enemy_records.clear()
	if is_instance_valid(enemy):
		enemy_records[str(enemy.get_meta("id"))]={"body":enemy,"health":enemy_hp}
	mob_runtime.register_source(enemy_records,"enemy","enemy",false,Callable(self,"mob_tick_enemy"),Callable(),Callable(),Callable(),"core:legacy_enemy")
	# Keep legacy enemy first, as in the prior coordinator registration order.
	mob_runtime.sources.push_front(mob_runtime.sources.pop_back())
	mob_runtime.begin_step(0.0,player.position)

# Legacy enemy keeps its existing combat authority and real-time windup.
func mob_tick_enemy(dt: float,_at: Vector3,_health: float,_threats: Dictionary,_defend: Callable) -> float:
	if is_instance_valid(enemy) and mob_runtime.windowed and mob_runtime.simulation_band(enemy.position)>=2: return 0.0
	var before := hp
	var enemy_before := enemy.position if is_instance_valid(enemy) else Vector3.ZERO
	var mode_before := enemy_mode
	tick_enemy(dt)
	perceive_enemy(dt,enemy_before,mode_before)
	return maxf(0.0,before-hp)
