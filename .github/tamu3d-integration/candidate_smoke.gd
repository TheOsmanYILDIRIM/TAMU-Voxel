extends SceneTree
const S = preload("res://voxel3d/scale.gd")
const MobConfig = preload("res://voxel3d/mob_config.gd")
const World = preload("res://voxel3d/world.gd")
const Trees = preload("res://voxel3d/voxel_trees.gd")
const VoxelRocks = preload("res://voxel3d/voxel_rocks.gd")
# Original native smoke remains immutable and runs on pinned main.
# Native mesher/buffer-specific assertions are replaced ONLY in this separate
# candidate fixture by real backend checks; independent A2/A3 parity remains open.
var failures := 0

func wait_terrain(game) -> bool:
	var deadline:=Time.get_ticks_msec()+180000
	while Time.get_ticks_msec()<deadline:
		var p: Vector3=game.player.position
		if game.world.terrain_ready(AABB(p-Vector3(1,0,1),Vector3(2,1,2)),true): return true
		await process_frame
	return false

func wait_entry(game,d: Vector2i) -> bool:
	var deadline:=Time.get_ticks_msec()+180000
	while Time.get_ticks_msec()<deadline:
		game.pump_sector_stream()
		var page: World=game.stream_pages.get(game.active_sector+d)
		if is_instance_valid(page):
			var cell: Vector2i=game.world.player_cell+d-d*S.SECTOR_WIDTH
			var p: Vector3=page.center(cell)
			if page.terrain_ready(AABB(p-Vector3(0.2,0,0.2),Vector3(0.4,1,0.4)),true): return true
		await process_frame
	return false

func water_mesh(game) -> MeshInstance3D:
	var rt=game.terrain_runtime
	if game.region=="surface" and is_instance_valid(rt.surface):
		return rt.surface.water_nodes.get(game.active_sector)
	for node in rt.cave_group:
		if node.page==game.active_sector: return node.water
	return null
func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: "+description)
	else:
		print("PASS: "+description)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var scene := load("res://voxel3d/main.tscn") as PackedScene
	var game = scene.instantiate()
	game.legacy_generation=true
	game.paused_game=true
	root.add_child(game)
	await process_frame
	await physics_frame
	check(game.ready_world,"world startup")
	check(await wait_terrain(game),"V3 real surface renderer ready")
	game.paused_game=false
	check(is_equal_approx(float(game.world.grass_material.get_shader_parameter("grass_detail_strength")),1.0),"approved grass detail at full strength")
	check(game.world.decoration_count>0 and game.world.decor_root.get_child_count()<150,"spatial MultiMesh vegetation batches")
	var all_multimesh:=true
	for child: Node in game.world.decor_root.get_children():
		if not child is MultiMeshInstance3D: all_multimesh=false
	check(all_multimesh,"decor uses native MultiMesh, not per-plant nodes")
	if not game.ready_world:
		quit(1)
		return
	var families: Dictionary = {}
	var valid_trees := true
	for value: Variant in game.world.objects.values():
		var node := value as StaticBody3D
		var family := str(node.get_meta("tree_family",""))
		if node.get_meta("kind","")!="tree": continue
		if family not in Trees.ACTIVE_FAMILIES:
			valid_trees=false
			continue
		families[family] = int(families.get(family,0)) + 1
		var crown := node.get_node_or_null("VoxelFoliage") as MeshInstance3D
		var wood := node.get_node_or_null("VoxelWood") as MeshInstance3D
		var visual_id := str(node.get_meta("voxel_tree_v2",""))
		if crown == null or wood == null or visual_id != Trees.Hybrid.variant(node.get_meta("cell"),family):
			valid_trees = false
			continue
		var data := Trees.source(visual_id)
		if not is_same(crown.mesh,data["foliage"]) or not is_same(wood.mesh,data["wood"]) or crown.scale != Vector3.ONE or wood.scale != Vector3.ONE:
			valid_trees = false
	check(families.size()==Trees.ACTIVE_FAMILIES.size() and valid_trees,"world uses four cached 5cm hybrid tree families")
	var rock_families: Dictionary = {}
	for value: Variant in game.world.objects.values():
		var body := value as Node3D
		var family := str(body.get_meta("rock_family",""))
		if family in VoxelRocks.FAMILIES:
			var rock := body.get_node_or_null("VoxelRock") as MeshInstance3D
			if rock != null and is_same(rock.mesh,VoxelRocks.get_mesh(family)):
				rock_families[family]=true
	check(rock_families.size()==VoxelRocks.FAMILIES.size(),"world uses both new Froxel rock meshes")
	var canopy: MeshInstance3D = game.world.tree_canopies.get("surface:tree:2:0")
	check(is_instance_valid(canopy),"starter oak has independent canopy")
	var canopy_center: Vector3 = canopy.to_global(canopy.get_aabb().get_center())
	# Place the focus strictly below the actual expanded canopy AABB.
	var bounds := canopy.get_aabb()
	var below := Vector3(bounds.get_center().x,bounds.position.y-0.6,bounds.get_center().z)
	var actor := canopy.to_global(below) - Vector3(0,0.8,0)
	game.world.update_tree_visibility(canopy_center + Vector3(0,10,0),actor)
	check(not canopy.visible,"camera hides player-occluding canopy")
	game.world.update_tree_visibility(actor - Vector3(0,10,0),actor)
	check(canopy.visible,"canopy restored when not occluding")
	game.camera_follow()
	var gen = game.world.generator
	var same = load("res://voxel3d/terrain.gd").new()
	same.configure(20261205,false,{},true)
	check(gen.base_levels==same.base_levels and gen.land_types==same.land_types,"seed deterministic")
	var wet_count: int = game.world.wet_columns
	check(wet_count>3000 and wet_count<13000,"water occupies only river corridor")
	check(game.world.water_quads>0 and game.world.water_quads<wet_count,"river surface merged into row runs")
	var connected := true
	var previous: Array[int] = []
	var paths: int = 0
	for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		var row: Array[int] = []
		for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			var p := Vector2i(x,z)
			if gen.base_height(p)<=S.WATER_HEIGHT: row.append(x)
			if gen.surface_type(p,gen.base_height(p))==7: paths+=1
		if row.is_empty():
			connected=false
		else:
			if row[-1]-row[0]+1!=row.size(): connected=false
			if not previous.is_empty() and (row[-1]<previous[0] or previous[-1]<row[0]): connected=false
		previous=row
	check(connected,"single continuous river across every row")
	check(paths>1000,"organic path material generated")
	check(is_instance_valid(water_mesh(game)) and water_mesh(game).material_override is ShaderMaterial,"real derived water shader")
	check(game.world.dry(Vector2i.ZERO),"dry starter clearing")
	var alternate = load("res://voxel3d/terrain.gd").new()
	alternate.configure(20261206,false,{},true)
	check(alternate.base_levels!=gen.base_levels,"different seed changes landscape")
	check(is_equal_approx(S.VOXEL_M,0.2) and game.world.generator.base_levels.size()==320*320,"authoritative voxel grid is 20cm")
	check(game.terrain_runtime.surface.terrain.get("vertex_spacing")==0.5 and game.terrain_runtime.surface.terrain.get("mesh_size")==32 and S.SECTOR_VOXELS==320,"320 gameplay voxel page / native 50cm mesh32")
	check(game.world.cell_at(game.world.center(Vector2i(-2,3)))==Vector2i(-2,3),"negative coordinate roundtrip")
	check(is_equal_approx(game.world.center(Vector2i(1,0)).x-game.world.center(Vector2i.ZERO).x,0.8),"navigation cell is 80cm")
	var surface=game.terrain_runtime.surface
	check(gen.type_at(Vector2i.ZERO,0,gen.base_height(Vector2i.ZERO))==3 and gen.type_at(Vector2i.ZERO,15,gen.base_height(Vector2i.ZERO))==0,"shallow V3 palette generation")
	check(surface.active.has(Vector2i.ZERO) and surface.statistics().collision_shapes==0,"actual Terrain3D page active with exact analytic collision")
	check(ClassDB.class_exists("Terrain3D") and not ClassDB.class_exists("VoxelTerrain"),"only candidate extension present")
	check(not game.world.path(Vector2i.ZERO,Vector2i(1,0)).is_empty(),"3D surface path")
	check(game.world.can_step(Vector2i.ZERO,Vector2i(1,0)) and not game.world.can_step(Vector2i.ZERO,Vector2i(2,0)),"only adjacent walkable patches connect")
	check(game.world.nav_last_expanded<20,"nearby direct route visits only necessary nodes")
	var rev: int = game.world.nav_revision
	game.world.path(Vector2i.ZERO,Vector2i(1,0))
	check(game.world.nav_revision==rev,"repeat path preserves topology revision")
	await verify_async_navigation(game)
	# Exercise a corner with leftover movement time; no navigation-grid pause.
	var origin: Vector3 = game.player.position
	var first := Vector2i(1,0)
	var second := Vector2i(1,-1)
	check(game.world.can_step(first,second),"movement regression fixture is walkable")
	game.route = PackedVector2Array([Vector2(first),Vector2(second)])
	game.motion_previous = origin
	game.advance_player(0.2,Vector2i.ZERO)
	var corner: Vector3 = game.world.center(first)
	check(game.world.player_cell==first and game.route.size()==1 and absf(game.player.position.z-(corner.z-0.1))<0.002,"unused physics time continues around next waypoint")
	game.render_motion(0.008,0.5)
	var expected: Vector3 = origin.lerp(game.player.position,0.5)
	var visible: Vector3 = game.player_visual.global_position
	check(Vector2(visible.x,visible.z).distance_to(Vector2(expected.x,expected.z))<0.001,"rendered Core interpolates physics samples")
	check((game.camera.position-visible).distance_to(game.CAMERA_OFFSET)>0.1,"camera is independent of actor render pose")
	var focus: Vector3 = game.camera_focus
	game.update_camera(focus+Vector3(0.2,0,0),0.016)
	check(game.camera_focus.is_equal_approx(focus),"camera holds inside horizontal dead zone")
	game.update_camera(focus+Vector3(3,0.2,0),0.016)
	check(game.camera_focus.x>focus.x and game.camera_focus.x<focus.x+0.3 and game.camera_focus.y<focus.y+0.03,"camera approaches target smoothly on both axes")
	for i: int in range(180):
		game.update_camera(focus+Vector3(3,0.2,0),1.0/60.0)
	check(absf(game.camera_focus.x-(focus.x+3-game.CAMERA_DEAD_ZONE))<0.01,"camera converges without overshoot")
	check(game.world.can_travel(Vector2i.ZERO,Vector2i(1,-1)),"clear diagonal is traversable")
	check(game.world.path(Vector2i.ZERO,Vector2i(1,-1)).size()==2,"AStar uses direct diagonal instead of zigzag")
	game.world.occupied[Vector2i(0,-1)]="test_corner"
	check(not game.world.can_travel(Vector2i.ZERO,Vector2i(1,-1)),"diagonal cannot cut occupied corner")
	game.world.occupied.erase(Vector2i(0,-1))
	check(is_instance_valid(game.enemy_visual),"enemy has separate render node")
	var saved_enemy: Vector3 = game.enemy.position
	game.enemy_previous = saved_enemy
	game.enemy.position.x += 0.1
	game.render_motion(0.008,0.5)
	check(absf(game.enemy_visual.global_position.x-(saved_enemy.x+0.05))<0.001,"enemy interpolates independently of collision")
	game.enemy.position = saved_enemy
	game.enemy_previous = saved_enemy
	game.motion_previous = game.player.position
	game.visual_height = game.player.position.y-0.2
	game.render_motion(0.008,1.0)
	check(game.visual_height>game.player.position.y-0.2 and game.visual_height<game.player.position.y,"voxel height changes are smoothed visually")
	game.route.clear()
	game.player.position = origin
	game.world.player_cell = Vector2i.ZERO
	game.camera_follow()
	check(game.player_visual.position==Vector3.ZERO and game.motion_previous==origin and game.camera_focus==origin,"spawn reset clears actor and camera history")
	check(is_equal_approx(game.world.visual_surface_y(origin),origin.y),"continuous support agrees with flat starter terrain")
	check(Engine.max_fps==60,"60 FPS frame cap configured")
	check(game.performance_hud.visible and game.performance_hud.mouse_filter==Control.MOUSE_FILTER_IGNORE,"performance display visible and touch transparent")
	game.toggle_performance()
	check(not game.performance_hud.visible,"performance display can be hidden")
	game.toggle_performance()
	check(game.performance_hud.visible,"performance display can be restored")
	# Drive the existing harvest state through the native render hook before
	# committing the inventory change. No extra reward or gameplay event.
	if is_instance_valid(game.player_character):
		game.selected="surface:tree:2:0"
		game.harvest={"id":game.selected,"kind":"tree","elapsed":0.75,"duration":1.5}
		var target: Node3D=game.world.objects.get(game.selected)
		var aim: Vector3=target.global_position-game.player.position
		game.player_character.heading=atan2(aim.x,aim.z)
		game.player_character.reset_motion(game.player.position,Callable(game.world,"surface_y_at"))
		game.update_player_action_visual(game.player.position,1.0/60.0)
		check(game.player_character.action_player.prop_nodes.size()>0,"live harvest renders authored tool")
		game.harvest.clear()
		game.update_player_action_visual(game.player.position,1.0/60.0)
		var hidden := true
		for prop in game.player_character.action_player.prop_nodes: hidden=hidden and not prop.visible
		check(hidden,"live action props removed on cancel")
	check(game.finish_harvest("surface:tree:2:0","tree"),"harvest")
	check(game.inventory.count(game.inventory.bag)==3,"wood credit")
	check(not game.finish_harvest("surface:tree:2:0","tree"),"duplicate harvest rejected")
	game.begin_craft(&"core:planks_from_log")
	for i: int in range(6):
		game.crafting.tick(0.1)
	check(game.inventory.count_item(game.inventory.bag,&"core:wood_plank")==4,"timed crafting")
	game.begin_craft(&"core:bench_from_planks")
	for i: int in range(12):
		game.crafting.tick(0.1)
	check(game.inventory.count_item(game.inventory.bag,&"core:workbench")==1,"workbench crafting")
	game.placement="bench"
	check(game.place(Vector2i(1,1)),"valid placement")
	check(game.inventory.count_item(game.inventory.bag,&"core:workbench")==0,"one item consumed")
	game.placement="bench"
	check(not game.place(Vector2i(1,1)),"overlap rejected")
	game.placement=""
	game.switch_region("cave",Vector2i.ZERO)
	check(game.region=="cave" and game.world.cave,"independent cave")
	check(game.world.decoration_count==0,"no surface plants in cave")
	check(not is_instance_valid(game.terrain_runtime.surface),"separate cave has no surface renderer or river")
	game.switch_region("surface",Vector2i.ZERO)
	check(game.world.occupied.has(Vector2i(1,1)),"surface placement survives travel")
	var saved: Dictionary = game.snapshot()
	check(game.restore(saved)==OK,"snapshot roundtrip")
	check(game.restore({"format":"old"})!=OK,"old save rejected")
	var old_format: Dictionary = saved.duplicate(true)
	old_format["format"]="tamu-voxel-v2"
	check(game.restore(old_format)!=OK,"previous landscape save preserved/rejected")
	check(game.save_game(9876)==OK,"disk save")
	var loaded = game.load_game(9876)
	print("SAVE_RESTORE_RESULT=",error_string(loaded))
	check(loaded==OK,"disk load")
	game.show_bag()
	game.show_craft()
	game.show_build()
	game.show_quest()
	game.show_map()
	game.show_settings()
	check(game.overlay.get_child_count()==1,"simple screens")
	game.clear_panel()
	game.paused_game=true
	var meshed := false
	for attempt: int in range(10800):
		await physics_frame
		if game.world.terrain.is_area_meshed(AABB(Vector3(-10,0,-10),Vector3(25,16,25))):
			meshed=true
			break
	check(meshed,"native terrain mesh loaded")
	if meshed:
		await physics_frame
		var ray := PhysicsRayQueryParameters3D.create(Vector3(0.4,12,0.4),Vector3(0.4,-1,0.4),1)
		var hit: Dictionary = game.terrain_pick(ray)
		check(not hit.is_empty(),"native terrain collision")
		if not hit.is_empty(): check(absf(float(hit.position.y)-2.0)<0.08,"scaled terrain collision height")
		var before: int = game.world.height_at(Vector2i(-1,1))
		check(game.world.edit(Vector2i(-1,1),-1),"shallow terrain edit")
		check(not game.world.edit(Vector2i(-1,1),-1),"dig limit")
		game.state()["edits"]=game.world.heights.duplicate(true)
		game.switch_region("cave",Vector2i.ZERO)
		game.switch_region("surface",Vector2i.ZERO)
		check(game.world.height_at(Vector2i(-1,1))==before-1,"edit persisted across regions")
		check(is_equal_approx(game.world.center(Vector2i(-1,1)).y,(before-1)*0.2),"edit is exactly 20cm")
		var native_ready := false
		for attempt: int in range(10800):
			await physics_frame
			if game.world.terrain.is_area_meshed(AABB(Vector3(-10,0,-10),Vector3(25,16,25))):
				native_ready=true
				break
		check(native_ready,"edited native mesh reloaded")
		if native_ready:
			await physics_frame
			var edit_center: Vector3 = game.world.center(Vector2i(-1,1))
			var edit_ray := PhysicsRayQueryParameters3D.create(edit_center+Vector3(0,4,0),edit_center-Vector3(0,4,0),1)
			var edit_hit: Dictionary = game.terrain_pick(edit_ray)
			check(not edit_hit.is_empty() and absf(float(edit_hit.position.y)-edit_center.y)<0.08,"persisted edit agrees with native collider")
	game.free()
	await process_frame
	await verify_v4(scene)
	print("TAMU_VOXEL_SMOKE_FAILURES=",failures)
	quit(1 if failures else 0)

func verify_v4(scene: PackedScene) -> void:
	var game = scene.instantiate()
	root.add_child(game)
	game.paused_game=true
	await process_frame
	check(await wait_terrain(game),"V4 real surface renderer ready")
	var gen = game.world.generator
	check(not gen.legacy and game.snapshot()["format"]=="tamu-voxel-v4","new game uses V4 world and save schema")
	check(gen.base_levels.size()==320*320 and gen.rock_types.size()==gen.base_levels.size(),"immutable V4 height/geology tables")
	var unique: Dictionary = {}
	for m: int in gen.land_types: unique[m]=true
	check(unique.size()>=4,"surface erosion/climate produces multiple terrain materials")
	check(game.world.dry(Vector2i.ZERO) and not game.world.path(Vector2i.ZERO,Vector2i(1,0)).is_empty(),"V4 dry traversable starter")
	check(game.world.wet_columns>0 and game.world.water_quads<game.world.wet_columns,"V4 actual water runs")
	check(is_equal_approx(game.player_travel_speed(true,0.0),MobConfig.PLAYER_WALK) and is_equal_approx(game.player_travel_speed(false,0.2),MobConfig.PLAYER_WADE) and is_equal_approx(game.player_travel_speed(true,game.SWIM_DEPTH),MobConfig.PLAYER_SWIM),"O01 same speed profile on dry land, shallow water and swimming")
	check(MobConfig.PLAYER_WALK>MobConfig.KABUK_SPEEDS["charge"] and MobConfig.PLAYER_WALK>MobConfig.C03_RUN and MobConfig.PLAYER_WALK<MobConfig.C01_SPEEDS["flee"] and MobConfig.PLAYER_WALK<MobConfig.C05_RUN and MobConfig.PLAYER_WALK<MobConfig.DEER_ESCAPE_TIRED,"human normal travel is faster than armored mobs but slower than fleeing prey and hunter")
	var start: Vector3=game.player.position
	var start_cell: Vector2i=game.world.player_cell
	var dry_neighbor := start_cell
	for d: Vector2i in MobConfig.DIRECTIONS:
		var q := start_cell+d
		if game.world.can_travel(start_cell,q) and game.world.dry(q):
			dry_neighbor=q
			break
	check(dry_neighbor!=start_cell,"O01 dry speed fixture has a legal neighboring cell")
	if dry_neighbor!=start_cell:
		game.route=PackedVector2Array([Vector2(dry_neighbor)])
		game.advance_player(0.1,Vector2i.ZERO)
		var moved := Vector2(game.player.position.x-start.x,game.player.position.z-start.z).length()
		check(absf(moved-MobConfig.PLAYER_WALK*0.1)<0.001 and game.world.player_cell==start_cell,"actual V4 movement consumes 1.4 metres per second, not legacy 4.5")
		game.route.clear()
		game.player.position=start
		game.motion_previous=start
		game.world.set_terrain_anchor(start)
	await verify_v4_navigation(game)
	var ready := false
	for attempt: int in range(10800):
		await physics_frame
		var v: Vector3 = game.player.position/S.VOXEL_M
		if game.world.terrain.is_area_meshed(AABB(v-Vector3(8,8,8),Vector3(16,16,16))):
			ready=true
			break
	check(ready,"V4 native terrain meshed")
	if ready:
		await physics_frame
		var origin: Vector3 = game.player.position
		var ray := PhysicsRayQueryParameters3D.create(origin+Vector3(0,4,0),origin-Vector3(0,4,0),1)
		var hit: Dictionary = game.terrain_pick(ray)
		check(not hit.is_empty() and absf(float(hit.position.y)-origin.y)<0.08,"V4 native collision agrees with height")
	var rules = load("res://voxel3d/world_rules.gd").new(1337)
	var sample: Vector4 = rules.raw(-13.2,9.4)
	check(sample.is_finite() and sample==rules.raw(-13.2,9.4),"erosion deterministic and finite")
	# Reference values executed from the approved HTML JS raw() with seed 1337, strength .14.
	check(sample.distance_to(Vector4(0.46193496,-0.58422612,0.52945386,0.57275060))<0.005 and rules.raw(9.2,-17.4).distance_to(Vector4(0.13943405,0.22520236,0.54875784,0.48823861))<0.005,"surface erosion matches original HTML at signed world coordinates")
	check(rules.COLORS.size()==25,"24 terrain materials plus black cave cut material")
	var rules2 = load("res://voxel3d/world_rules.gd").new(1337)
	rules.prepare_water(Rect2(-32,-32,64,64))
	rules2.prepare_water(Rect2(-16,-16,64,64))
	check(rules.water_at(-7.0,-7.0,sample.x).is_equal_approx(rules2.water_at(-7.0,-7.0,sample.x)),"drainage shared coordinate stable")
	game.set_character_appearance({"hair":6,"beard":7,"hair_color":2,"beard_color":4})
	var hunter_id := "surface:iz_avcisi:0"
	check(game.hunting.hunters.has(hunter_id),"save fixture has actual native predator")
	if game.hunting.hunters.has(hunter_id):
		var before_sleep: Dictionary=game.hunting.capture_live_record(hunter_id)
		check(game.hibernate_mob(hunter_id) and game.dormant_mobs.has(hunter_id) and not game.hunting.hunters.has(hunter_id),"central safe suspension keeps one inactive record")
		check(game.wake_mob(hunter_id) and not game.dormant_mobs.has(hunter_id) and game.hunting.capture_live_record(hunter_id)==before_sleep,"central wake preserves identity and health")
		check(not game.materialize_mob(hunter_id,before_sleep),"central lifecycle rejects duplicate active ID")
		game.hunting.hurt(hunter_id,7.0,game.player.position)
		check(not game.hibernate_mob(hunter_id),"active wounded predator cannot be suspended")
		game.hunting.hunters[hunter_id]["sated_until"]=game.hunting.elapsed+12.0
	var saved: Dictionary = game.snapshot()
	check(saved.regions.surface.has("mob_state"),"V4 includes versioned regional mob state")
	var live_actors: Dictionary=saved.regions.surface.mob_state.actors
	check(live_actors.has(hunter_id) and is_equal_approx(float(live_actors.get(hunter_id,{}).get("health",0.0)),78.0),"wounded predator health in snapshot")
	if live_actors.has(hunter_id):
		var invalid_mob: Dictionary=saved.duplicate(true)
		invalid_mob.regions.surface.mob_state.actors[hunter_id]["health"]=999.0
		check(game.restore(invalid_mob)==ERR_INVALID_DATA and is_equal_approx(float(game.hunting.hunters[hunter_id]["health"]),78.0),"invalid mob save rejected before mutation")
	check(saved.appearance.hair==6 and saved.appearance.beard==7,"appearance included in V4 save")
	var invalid_appearance: Dictionary = saved.duplicate(true)
	invalid_appearance.appearance.hair=99
	check(game.restore(invalid_appearance)==ERR_INVALID_DATA and game.character_appearance.hair==6,"invalid appearance rejected without mutation")
	var old: Dictionary = saved.duplicate(true)
	old["format"]="tamu-voxel-v3"
	check(game.restore(old)!=OK,"V4 refuses V3 world data without migration")
	game.switch_region("cave",Vector2i.ZERO)
	gen=game.world.generator
	check(game.world.cave and game.world.inside(Vector2i.ZERO) and not game.world.path(Vector2i.ZERO,Vector2i(1,0)).is_empty(),"V4 independent cave, walkable entrance")
	check(game.camera.position.is_equal_approx(game.player.position+game.CAVE_CAMERA_OFFSET),"cave camera uses steeper view without changing terrain")
	await verify_v4_navigation(game)
	var opens := 0
	var closed := 0
	var round_roof := 0
	var ores := 0
	var fluids := 0
	for z: int in range(-160,160):
		for x: int in range(-160,160):
			var p := Vector2i(x,z)
			var h: int = gen.base_height(p)
			if gen.cave_clearance(p)>=8:
				opens+=1
				var roof: int = h+gen.cave_clearance(p)
				if gen.full_cave_type(p,h)==0 and gen.full_cave_type(p,roof)>0: round_roof+=1
			else:
				closed+=1
			var m: int = gen.surface_type(p,h)
			if m>=17 and m<=21: ores+=1
			if gen.fluid_at(p,h)!=-32768: fluids+=1
	check(opens>1000 and closed>1000 and round_roof==opens,"squared noise generates real floor and ceiling spans plus solid rock")
	check(ores>0,"V4 cave contains exposed ore materials")
	check(await wait_terrain(game),"V4 cave backend ready")
	var cave_backend=null
	for node in game.terrain_runtime.cave_group:
		if node.page==game.active_sector: cave_backend=node
	check(is_instance_valid(cave_backend),"real cave page published")
	var material_match:=true
	for z: int in range(-8,8):
		for x: int in range(-8,8):
			var p:=Vector2i(x,z)
			for y: int in range(16):
				if gen.full_cave_type(p,y)!=gen.type_at(p,y,gen.base_height(p)): material_match=false
	check(material_match,"V4 cave column material queries agree")
	check(fluids>0 and is_instance_valid(water_mesh(game)) and game.world.wet_columns==fluids,"V4 generated fluid columns agree with separate fluid mesh")
	var wet := false
	var hot := false
	for z: int in range(-320,321,8):
		for x: int in range(-320,321,8):
			var sample_c: Vector4i = rules.cave_column(x,z)
			wet=wet or sample_c.w==9
			hot=hot or sample_c.w==-9
	check(wet and hot,"world-coordinate cave rules generate water and lava basins")
	print("TAMU_V4_STATS opens=",opens," closed=",closed," ore=",ores," fluid=",fluids," surface_materials=",unique.keys())
	check(game.restore(saved)==OK,"V4 save roundtrip")
	var restored_actors: Dictionary=game.snapshot().regions.surface.mob_state.actors
	check(restored_actors==live_actors,"mob ID, safe cell, health, needs, armor and satiety roundtrip")
	check(game.hunting.hunters.has(hunter_id),"legal saved predator rematerialized")
	check(game.character_appearance==saved.appearance and game.player_character.rig.get_node("HairSocket").visible,"appearance restored on rebuilt player")
	var old_save: Dictionary=saved.duplicate(true)
	old_save.erase("appearance")
	for r: String in ["surface","cave"]: old_save.regions[r].erase("mob_state")
	check(game.restore(old_save)==OK and game.character_appearance.hair==1 and game.character_appearance.beard==0,"old V4 save gets default appearance")
	# Directional events, idle render and water classification in actual world.
	game.player_character.reset_motion(game.player.position,Callable(game.world,"surface_y_at"))
	game.ambient.hear(game.player_character.heading-0.8)
	game.ambient.update(1.0/60.0,false,false,false,false,NAN,game.player_character.heading)
	check(game.ambient.clip=="listen_left","live left noise selector")
	game.update_ambient_visual(game.player.position,0.1,false,false,false,Vector2(-INF,0.0))
	check(game.player_character.position==Vector3.ZERO,"ambient preserves visual host root")
	check(game.world.swim_profile(game.player.position).y<game.SWIM_DEPTH,"dry starter is not swimming")
	# Test the real damage path and render hook, without changing HP rules.
	check(not is_instance_valid(game.enemy),"V4 starts without the old test enemy")
	check(game.spawn_test_enemy(),"explicit V4 test enemy spawn")
	if is_instance_valid(game.enemy):
		game.enemy.position=game.player.position+Vector3(0,0,1)
		game.hp=100.0
		game.enemy_mode="windup"
		game.enemy_timer=0.0
		game.tick_enemy(1.0/60.0)
		check(game.hp==92.0 and game.hurt_visual_time==0.0,"enemy hit triggers visual once and preserves damage")
		game.update_player_action_visual(game.player.position,0.12)
		check(game.hurt_visual_time>0.0,"live damage reaction advances")
		var dead_save: Dictionary=game.snapshot()
		dead_save["hp"]=0.0
		check(game.restore(dead_save)==OK and game.death,"dead save restores")
		game.update_player_death_visual(1.0/60.0)
		check(game.death_visual_done and absf(game.player_character.rig.get_bone_pose_rotation(0).x)>0.6,"dead save restores settled corpse")
		check(game.restore(saved)==OK and not game.death and not game.death_visual_done,"living load clears death state")
	# Configure a second slot only in this fixture; actual default stays one.
	if game.hunting.hunters.has(hunter_id):
		var first_record: Dictionary=game.hunting.capture_live_record(hunter_id)
		var first_cell := Vector2i(int(first_record.cell[0]),int(first_record.cell[1]))
		var second_record := first_record.duplicate(true)
		second_record["health"]=61.0; second_record["satiety"]=0.0
		var found := false
		for radius: int in range(2,8):
			for z: int in range(-radius,radius+1):
				for x: int in range(-radius,radius+1):
					if maxi(absi(x),absi(z))!=radius: continue
					var p := first_cell+Vector2i(x,z)
					if game.hunting.c05_open(p) and game.hunting.c05_spawn_clear(p):
						second_record["cell"]=[p.x,p.y]; found=true; break
				if found: break
			if found: break
		check(found,"second configured predator has legal spawn site")
		if found:
			game.state()["mob_counts"]={"core:iz_avcisi":2}
			var second: String=game.spawn_mob("core:iz_avcisi",second_record)
			check(second=="surface:iz_avcisi:1" and game.hunting.hunters.has(second),"central spawn allocates next configured stable ID")
			check(game.mob_runtime.population_count("core:iz_avcisi")==2,"shared hunter source counts actual species")
			check(game.spawn_mob("core:iz_avcisi",second_record).is_empty(),"central spawn respects species capacity")
			var extra_saved: Dictionary=game.snapshot()
			check(game.restore(extra_saved)==OK and game.hunting.hunters.has(second) and game.hunting.capture_live_record(second)==second_record,"second predator survives actual save restore")
	await verify_sector_stream(game)
	game.free()

func verify_async_navigation(game) -> void:
	var world: World=game.world
	var was_paused: bool=game.paused_game
	game.paused_game=true
	var expected: PackedVector2Array=world.path(Vector2i.ZERO,Vector2i(1,-1))
	var token: int=world.request_path("fixture",Vector2i.ZERO,[Vector2i(1,-1)])
	var response: Dictionary={}
	for frame: int in range(240):
		await process_frame
		world.pump_navigation()
		response=world.take_path("fixture",token)
		if not response.is_empty(): break
	check(not response.is_empty() and response.get("path")==expected,"worker async path matches synchronous solver")
	var first: int=world.request_path("fixture",Vector2i.ZERO,[Vector2i(39,39)])
	var latest: int=world.request_path("fixture",Vector2i.ZERO,[Vector2i(1,0)])
	response={}
	for frame: int in range(240):
		await process_frame
		world.pump_navigation()
		response=world.take_path("fixture",latest)
		if not response.is_empty(): break
	check(first!=latest and not response.is_empty() and response.get("path",PackedVector2Array()).size()==2,"new tap supersedes older worker request")
	var stale: int=world.request_path("fixture",Vector2i.ZERO,[Vector2i(39,39)])
	world.rebuild_navigation()
	for frame: int in range(20):
		await process_frame
		world.pump_navigation()
	check(world.take_path("fixture",stale).is_empty(),"topology invalidation rejects stale worker route")
	var start := Time.get_ticks_usec()
	var far: int=world.request_path("fixture",Vector2i.ZERO,[Vector2i(-39,-39)])
	var submit := Time.get_ticks_usec()-start
	response={}
	var frames := 0
	for frame: int in range(360):
		await process_frame
		frames+=1
		world.pump_navigation()
		response=world.take_path("fixture",far)
		if not response.is_empty(): break
	check(not response.is_empty(),"long worker search completes while frames continue")
	check(submit<20000,"long route dispatch stays below 20 ms desktop budget")
	var route: PackedVector2Array=response.get("path",PackedVector2Array())
	var valid := true
	for k: int in range(1,route.size()):
		if not world.can_travel(Vector2i(route[k-1]),Vector2i(route[k])): valid=false
	check(valid,"worker path preserves fine terrain and diagonal collision rules")
	print("TAMU_NAV_BENCH submit_usec=",submit," worker_usec=",world.nav_last_usec," nodes=",world.nav_last_expanded," frames=",frames," route=",route.size())
	game.paused_game=was_paused

# The removed full-graph build is reproduced only in this benchmark, using
# original authoritative collision predicates. No legacy graph in gameplay.
func reference_graph(world: World) -> AStar2D:
	var graph := AStar2D.new()
	for z: int in range(-S.NAV_HALF,S.NAV_HALF):
		for x: int in range(-S.NAV_HALF,S.NAV_HALF):
			var p := Vector2i(x,z)
			if world.passable(p): graph.add_point(world.id_at(p),Vector2(p))
	for z: int in range(-S.NAV_HALF,S.NAV_HALF):
		for x: int in range(-S.NAV_HALF,S.NAV_HALF):
			var p := Vector2i(x,z)
			if not graph.has_point(world.id_at(p)): continue
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i(1,1),Vector2i(-1,1)]:
				var q := p+d
				if S.valid_nav(q) and world.can_travel(p,q): graph.connect_points(world.id_at(p),world.id_at(q))
	return graph

func verify_v4_navigation(game) -> void:
	var world: World=game.world
	var origin := Vector2i.ZERO
	for frame: int in range(600):
		world.pump_navigation()
		if not world.nav_index.is_empty(): break
		await process_frame
	check(not world.nav_index.is_empty(),"HPA background index available")
	var start := Time.get_ticks_usec()
	var graph := reference_graph(world)
	var old_usec := Time.get_ticks_usec()-start
	# Select the furthest reachable and furthest disconnected passable point,
	# not a blocked target that returns trivially.
	var far := Vector2i(1,0)
	var unreachable := Vector2i.ZERO
	var far_dist := 0
	var unreachable_dist := 0
	var seen: Dictionary = {world.id_at(origin):true}
	var queue: Array[int]=[world.id_at(origin)]
	var cursor := 0
	while cursor<queue.size():
		var i := queue[cursor]
		cursor+=1
		for j: int in graph.get_point_connections(i):
			if seen.has(j): continue
			seen[j]=true
			queue.append(j)
	for i: int in graph.get_point_ids():
		var p := Vector2i(graph.get_point_position(i))
		var d := p.length_squared()
		if seen.has(i):
			if d>far_dist:
				far=p
				far_dist=d
		elif d>unreachable_dist:
			unreachable=p
			unreachable_dist=d
	var targets: Array[Vector2i]=[far]
	if unreachable_dist>0: targets.append(unreachable)
	var saw_hierarchy := false
	for target: Vector2i in targets:
		var began := Time.get_ticks_usec()
		var token := world.request_path("bench",origin,[target])
		var dispatch := Time.get_ticks_usec()-began
		var response: Dictionary={}
		var frames := 0
		var max_poll := 0
		for frame: int in range(360):
			await process_frame
			frames+=1
			var t0 := Time.get_ticks_usec()
			world.pump_navigation()
			response=world.take_path("bench",token)
			max_poll=maxi(max_poll,Time.get_ticks_usec()-t0)
			if not response.is_empty(): break
		var actual: PackedVector2Array=response.get("path",PackedVector2Array())
		var expected := graph.get_point_path(world.id_at(origin),world.id_at(target))
		check(not response.is_empty() and actual.is_empty()==expected.is_empty(),"V4 HPA worker agrees with old graph reachability")
		saw_hierarchy=saw_hierarchy or world.nav_last_mode=="HPA*"
		if expected.is_empty(): check(world.nav_last_mode=="HPA*" and world.nav_last_expanded==0,"HPA rejects disconnected target without fine search")
		var valid := actual.is_empty() or (Vector2i(actual[0])==origin and Vector2i(actual[-1])==target)
		for k: int in range(1,actual.size()):
			if not world.can_travel(Vector2i(actual[k-1]),Vector2i(actual[k])): valid=false
		check(valid,"V4 worker path obeys authoritative terrain constraints")
		check(dispatch<20000 and max_poll<20000,"V4 worker dispatch and poll stay below desktop frame budget")
		print("TAMU_HPA_V4 ", "cave" if world.cave else "surface"," reachable=",not expected.is_empty()," target=",target," old_build_usec=",old_usec," worker_usec=",world.nav_last_usec," dispatch_usec=",dispatch," max_poll_usec=",max_poll," nodes=",world.nav_last_expanded," abstract=",world.nav_last_abstract," mode=",world.nav_last_mode," frames=",frames," route=",actual.size())
	check(saw_hierarchy,"real world query exercises hierarchical search")
	# Exercise the actual player entry point while normal simulation is paused.
	var near_targets: Array[Vector2i]=[Vector2i(1,0)]
	game.request_player_path(near_targets)
	for frame: int in range(120):
		await process_frame
		world.pump_navigation()
		game.accept_player_path()
		if game.player_path_token<0: break
	check(game.player_path_token<0 and game.route.size()==1 and Vector2i(game.route[0])==Vector2i(1,0),"V4 actual player receives asynchronous route")
	game.cancel_player_path()
	await verify_hpa_prefix(world,far)

func verify_hpa_prefix(world: World, goal: Vector2i) -> void:
	var solver=load("res://voxel3d/nav_search.gd").new(world.navigation_snapshot(),world.nav_index)
	var goals: Array[Vector2i]=[goal]
	var full: PackedVector2Array=solver.solve(Vector2i.ZERO,goals,true)
	var partial: PackedVector2Array=solver.take_prefix()
	check(not full.is_empty(),"HPA refinement yields complete route")
	if solver.mode=="HPA*" and solver.abstract_expanded>1:
		check(partial.size()>1 and partial.size()<=full.size(),"HPA publishes first safe cluster segment")
		var prefix_ok := true
		for k: int in range(partial.size()):
			if partial[k]!=full[k]: prefix_ok=false
		check(prefix_ok and solver.first_usec<=solver.elapsed_usec,"partial segment is exact prefix of final route")
	print("TAMU_HPA_PREFIX first_usec=",solver.first_usec," total_usec=",solver.elapsed_usec," prefix=",partial.size()," full=",full.size())

# Real native scene, two adjacent generated pages, worker publication,
# legal edge transfer and persistent page-scoped state after JSON roundtrip.
func verify_sector_stream(game) -> void:
	game.switch_region("surface",Vector2i.ZERO)
	game.set_process(false); game.set_physics_process(false)
	game.paused_game=true
	check(S.sector_at(Vector2i(40,0))==Vector2i.RIGHT and S.sector_local(Vector2i(40,0))==Vector2i(-40,0) and S.sector_at(Vector2i(-41,0))==Vector2i.LEFT,"signed global sector mapping")
	var original_base: PackedByteArray=game.world.generator.base_levels
	var original_id := "surface:tree:2:0"
	game.state()["removed"][original_id]=true
	game.world.remove_object(original_id)
	await process_frame
	var original_world: World=game.world
	var edge := Vector2i(39,0)
	game.world.player_cell=edge; game.player.position=game.world.center(edge)
	game.request_sector_preview(Vector2i.RIGHT)
	var deadline := Time.get_ticks_msec()+120000
	while (not is_instance_valid(game.sector_preview) or not game.sector_preview.static_ready) and Time.get_ticks_msec()<deadline:
		game.pump_sector_stream()
		await process_frame
	check(is_instance_valid(game.sector_preview) and game.preview_sector==Vector2i.RIGHT and game.stream_peak_workers==1,"one asynchronous adjacent terrain worker publishes native preview")
	if not is_instance_valid(game.sector_preview): return
	var preview: World=game.sector_preview
	check(preview.generator.voxel_origin==Vector2i(S.SECTOR_VOXELS,0) and preview.generator.base_levels!=original_base,"neighbor uses distinct global terrain")
	check(preview.viewer==null and preview.static_ready and not preview.pick_enabled,"neighbor reuses native static assets without a second viewer")
	# Static-ready precedes atomic ecology publication in a cooperative build.
	deadline=Time.get_ticks_msec()+120000
	while preview.ecology.is_empty() and Time.get_ticks_msec()<deadline:
		await process_frame
		game.pump_sector_stream()
	check(not preview.ecology.is_empty(),"neighbor inside gameplay circle materializes its native ecology before entry")
	var next_runtime: Variant=preview.ecology.get("runtime")
	var previous_runtime: Variant=game.mob_runtime
	var old_now: float=next_runtime.now if next_runtime!=null else -1.0
	game.simulate_window(1.0/60.0)
	check(next_runtime!=null and next_runtime.now>old_now and game.window_simulated_pages>=2,"gameplay circle simulates across backing page boundary")
	check(game.window_decisions<=4 and game.window_paths<=1,"cross-page AI and path request budget is shared")
	check(game.visual_radius_for_aspect(1.0)==60.0 and game.visual_radius_for_aspect(8.0)>60.0,"wide viewport expands static radius only")
	check(load("res://voxel3d/mob_config.gd").SIM_FAR==40.0,"gameplay radius independent of screen")
	check(game.terrain_runtime.collision_radius==40.0 and game.world.collision_viewer==null and game.terrain_runtime.surface.statistics().collision_shapes==0,"exact terrain query and independent 40 m simulation radius")
	var found := false
	for z: int in range(-39,40):
		edge=Vector2i(39,z)
		game.world.player_cell=edge; game.player.position=game.world.center(edge)
		if game.legal_sector_edge(Vector2i.RIGHT): found=true; break
	check(found,"real adjacent fine-column seam is walkable")
	if not found: return
	var destination := Vector2i(-40,edge.y)
	var global_before: Vector2i=S.global_nav(game.active_sector,edge)
	check(await wait_entry(game,Vector2i.RIGHT),"destination actual terrain ready before seam")
	check(game.try_cross_sector(Vector2i.RIGHT),"actual game begins legal sector seam movement")
	var travelled := 0.0
	var previous: Vector2=Vector2(game.player.position.x,game.player.position.z)+Vector2(game.active_sector)*S.SECTOR_METRES
	var frames := 0
	var continuous := true
	while game.active_sector==Vector2i.ZERO and frames<180:
		game.motion_previous=game.player.position
		game.advance_player(1.0/60.0,Vector2i.ZERO)
		var current: Vector2=Vector2(game.player.position.x,game.player.position.z)+Vector2(game.active_sector)*S.SECTOR_METRES
		var step := previous.distance_to(current)
		if step>MobConfig.PLAYER_WALK/60.0+0.001: continuous=false
		travelled+=step; previous=current; frames+=1
	check(continuous and frames>1 and absf(travelled-S.NAV_M)<0.001,"sector seam is walked at real speed without teleporting")
	check(game.active_sector==Vector2i.RIGHT and game.world.player_cell==destination and S.global_nav(game.active_sector,destination)==global_before+Vector2i.RIGHT,"global player moves exactly one navigation cell")
	check(game.sector_preview==original_world and original_world.viewer==null and not original_world.pick_enabled,"previous page stays resident behind seam")
	check(game.mob_runtime==next_runtime and original_world.ecology.get("runtime")==previous_runtime,"live provider and HP identity survive page crossing")
	check(not original_world.ecology.is_empty(),"old page remains simulated within gameplay radius")
	check(not game.state()["removed"].has(original_id) and game.regions.surface.removed.has(original_id),"same local IDs isolated by sector")
	var page_save: Dictionary=JSON.parse_string(JSON.stringify(game.snapshot()))
	check(Vector2i(int(page_save["sector"][0]),int(page_save["sector"][1]))==Vector2i.RIGHT,"JSON sector coordinates")
	check(page_save["streamed_regions"].has("surface:1:0") and page_save["streamed_regions"]["surface:1:0"].has("mob_state") and page_save.regions.surface.removed.has(original_id),"snapshot contains active and inactive page state")
	var invalid: Dictionary=page_save.duplicate(true)
	invalid["streamed_regions"]["surface:0001:0"]=invalid["streamed_regions"]["surface:1:0"].duplicate(true)
	check(game.restore(invalid)==ERR_INVALID_DATA and game.active_sector==Vector2i.RIGHT,"invalid sector key rejected before mutation")
	check(game.restore(page_save)==OK and game.active_sector==Vector2i.RIGHT and game.world.player_cell==destination,"actual JSON save/load in non-origin sector")
	game.set_process(false); game.set_physics_process(false); game.paused_game=true
	game.request_sector_preview(Vector2i.LEFT)
	deadline=Time.get_ticks_msec()+120000
	while (not is_instance_valid(game.sector_preview) or not game.sector_preview.static_ready) and Time.get_ticks_msec()<deadline:
		game.pump_sector_stream()
		await process_frame
	check(is_instance_valid(game.sector_preview) and game.preview_sector==Vector2i.ZERO,"return terrain prepared asynchronously")
	if is_instance_valid(game.sector_preview):
		game.world.player_cell=destination; game.player.position=game.world.center(destination)
		deadline=Time.get_ticks_msec()+120000
		while game.sector_preview.ecology.is_empty() and Time.get_ticks_msec()<deadline:
			await process_frame
			game.pump_sector_stream()
		check(not game.sector_preview.ecology.is_empty(),"return ecology published before entry")
		check(await wait_entry(game,Vector2i.LEFT),"return actual terrain ready before seam")
		check(game.try_cross_sector(Vector2i.LEFT),"return starts through same real terrain edge")
		for frame: int in range(180):
			if game.active_sector==Vector2i.ZERO: break
			game.motion_previous=game.player.position
			game.advance_player(1.0/60.0,Vector2i.ZERO)
		check(game.active_sector==Vector2i.ZERO and game.world.player_cell==edge,"return completes through same real terrain edge")
		check(game.state()["removed"].has(original_id) and game.world.generator.base_levels==original_base,"return preserves origin harvest and deterministic terrain")
		check(game.world.nav_snapshot.is_empty() or game.world.nav_snapshot["base"].size()==S.SECTOR_VOXELS*S.SECTOR_VOXELS,"navigation allocation remains page bounded")
		print("TAMU_STREAM_PAGE activation_usec=",game.stream_last_activation_usec," peak_static_slice_usec=",game.preview_peak_slice_usec," prepared=",game.stream_prepared_count," workers=",game.stream_peak_workers)
	# Both adjacent side pages and their diagonal must exist at a corner,
	# without adding a second active mob provider or an unbounded cache.
	game.world.player_cell=Vector2i(39,39); game.player.position=game.world.center(game.world.player_cell)
	deadline=Time.get_ticks_msec()+120000
	var corner_ready := false
	while Time.get_ticks_msec()<deadline:
		game.pump_sector_stream()
		var all_ready := true
		for key: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
			if not game.stream_pages.has(key) or not game.stream_pages[key].static_ready: all_ready=false
		if all_ready:
			corner_ready=true
			break
		await process_frame
	check(corner_ready and game.stream_pages.has(Vector2i.RIGHT) and game.stream_pages.has(Vector2i.DOWN) and game.stream_pages.has(Vector2i.ONE),"corner keeps both side pages and the diagonal")
	check(game.stream_peak_pages<=game.MAX_STREAM_PREVIEWS and game.stream_peak_workers==1,"visual window cache and worker are bounded")
	if corner_ready:
		var diagonal: World=game.stream_pages[Vector2i.ONE]
		var point:=Vector2i(S.VOXEL_HALF,S.VOXEL_HALF)
		check(game.world.voxel_height(point)==diagonal.voxel_height(point-Vector2i.ONE*S.SECTOR_VOXELS),"diagonal terrain support uses native neighbor sample")
		for target: World in game.stream_pages.values():
			check(target.viewer==null and not target.pick_enabled,"neighbor pages have no independent viewer")
		check(game.terrain_runtime.errors.is_empty(),"terrain runtime reports no publication errors")
	if corner_ready:
		var cached_world: World=game.stream_pages[Vector2i.ONE]
		var cached_generator: Variant=cached_world.generator
		var old_builds: int=game.stream_prepared_count
		var old_hits: int=game.stream_cache_hits
		var wanted: Array[Vector2i]=[]
		for key: Vector2i in game.stream_pages:
			if key!=Vector2i.ONE: wanted.append(key)
		game.prune_stream_pages(wanted)
		check(not game.stream_pages.has(Vector2i.ONE) and game.stream_warm_pages.get(Vector2i.ONE)==cached_world and not cached_world.visible,"distant page parked hidden, not destroyed")
		game.request_sector_preview(Vector2i.ONE)
		check(game.stream_pages.get(Vector2i.ONE)==cached_world and cached_world.generator==cached_generator and cached_world.visible and game.stream_cache_hits==old_hits+1 and game.stream_prepared_count==old_builds,"warm return reuses exact scene and generator without cold build")
		check(game.stream_warm_pages.size()<=game.MAX_WARM_PAGES,"warm cache bounded")
	game.world.player_cell=Vector2i(-39,-39); game.player.position=game.world.center(game.world.player_cell)
	for i: int in range(game.MAX_STREAM_PREVIEWS+5):
		await process_frame
		game.pump_sector_stream()
		if not game.stream_pages.has(Vector2i.ONE): break
	check(not game.stream_pages.has(Vector2i.ONE),"distant visual page leaves active set")
	print("TAMU_STREAM_PROFILE ",JSON.stringify({"slice_peak_usec":game.preview_peak_slice_usec,"stage_peak_usec":game.preview_stage_peaks,"stage_total_usec":game.preview_stage_total,"stage_calls":game.preview_stage_calls,"pump_peak_usec":game.stream_peak_pump_usec,"publish_peak_usec":game.stream_peak_publish_usec,"ecology_peak_usec":game.stream_peak_ecology_usec,"prune_peak_usec":game.stream_peak_prune_usec,"pages":game.stream_prepared_count}))
	check(game.window_peak_decisions<=4 and game.window_peak_paths<=1 and game.window_peak_poses<=16,"global scheduler budget stays fixed")


