extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
const S=preload("res://voxel3d/scale.gd")
var game: Node3D
var out: String
var failures:=0
var report: Dictionary={}
func _initialize() -> void: call_deferred("run")
func check(ok: bool,why: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+why)
func capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(out+"/"+tag+".png")==OK,"capture "+tag)
func measure(tag: String) -> void:
	for i: int in range(20): await RenderingServer.frame_post_draw
	var frames: Array[float]=[]
	var draws: Array[float]=[]
	var tris: Array[float]=[]
	for i: int in range(90):
		var start:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		frames.append((Time.get_ticks_usec()-start)/1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	frames.sort(); draws.sort(); tris.sort()
	report[tag]={"frame_p50":frames[45],"frame_p95":frames[85],"draw_p50":draws[45],"tri_p50":tris[45],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC)}
	await capture(tag)
func tree_facts(world: Node3D) -> Dictionary:
	var result: Dictionary={}
	for id: String in world.get("objects"):
		var body: Node3D=world.get("objects")[id]
		if not body.has_meta("voxel_tree_v2"): continue
		var pick:=body.get_child(0) as CollisionShape3D
		result[id]={"family":body.get_meta("tree_family"),"variant":body.get_meta("voxel_tree_v2"),"position":str(body.position),"cell":str(body.get_meta("cell")),"shape":str(pick.shape.size),"pick_position":str(pick.position),"layer":body.collision_layer}
	return result
func native_visible(body: Node3D, world: Node3D) -> bool:
	var pilot:=body.get_node_or_null("NorthernPilot") as MeshInstance3D
	var stem:=body.get_node_or_null("NorthernWood") as MeshInstance3D
	if pilot==null or stem==null: return false
	if body.get_node("VoxelWood").visible or body.get_node("VoxelFoliage").visible: return false
	if bool(body.get_meta("voxel_canopy_hidden",false)):
		return stem.is_visible_in_tree() and pilot.is_visible_in_tree() and pilot.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and stem.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if stem.visible or pilot.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_ON: return false
	if pilot.is_visible_in_tree(): return true
	for group: Dictionary in world.get("northern_batches").values():
		if not group.members.has(body): continue
		var node: MultiMeshInstance3D=group.node
		var index: int=group.members.find(body)
		return node.is_visible_in_tree() and node.multimesh.mesh==pilot.mesh and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON and (node.global_transform*node.multimesh.get_instance_transform(index)).is_equal_approx(pilot.global_transform)
	return false

func run() -> void:
	out=OS.get_environment("NORTHERN_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	game=load("res://voxel3d/main.tscn").instantiate()
	game.set("paused_game",true)
	root.add_child(game)
	var world: Node3D=game.get("world")
	var camera: Camera3D=game.get("camera")
	var player: Node3D=game.get("player")
	game.get("clock").time_of_day=0.42
	game.call("apply_lighting")
	var deadline:=Time.get_ticks_msec()+210000
	while Time.get_ticks_msec()<deadline:
		if bool(game.get("tree_bake_finished")) and bool(world.call("terrain_ready",AABB(player.position-Vector3(10,0,10),Vector3(20,2,20)),true)): break
		await process_frame
	check(bool(game.get("tree_bake_ok")) and Trees.bake_origin=="packaged","original packaged batches ready")
	check(bool(world.call("terrain_ready",AABB(player.position-Vector3(10,0,10),Vector3(20,2,20)),true)),"real terrain ready")
	var facts:=tree_facts(world)
	var before: Dictionary=world.get("occupied").duplicate()
	var targets: Dictionary={}
	for id: String in facts:
		var family: String=facts[id].variant
		if Trees.northern_family(family):
			var species: String=facts[id].family
			var body: Node3D=world.get("objects")[id]
			if not targets.has(species) or body.position.distance_to(player.position)<(world.get("objects")[targets[species]] as Node3D).position.distance_to(player.position):
				targets[species]=id
	check(targets.size()==3,"all three naturally generated pilot species")
	report["natural_targets"]=targets.duplicate()
	report["tree_count"]=facts.size()
	game.set_process(false)
	var offset: Vector3=game.get("CAMERA_OFFSET")
	for mode: String in ["old","direct","batch","old-return"]:
		Trees.northern_batch_enabled=mode!="direct"
		check(bool(game.call("set_northern_trial",mode in ["direct","batch"])),"toggle "+mode)
		check(tree_facts(world)==facts and world.get("occupied")==before,"stable tree identity and physics "+mode)
		var count:=0
		var batch_count:=0
		for id: String in facts:
			var body: Node3D=world.get("objects")[id]
			var pilot:=body.get_node_or_null("NorthernPilot") as MeshInstance3D
			var expected:=mode in ["direct","batch"] and Trees.northern_family(facts[id].variant)
			check((pilot!=null)==expected,"exact adult mapping "+id)
			if pilot!=null:
				count+=1
				check(pilot.transform.is_equal_approx(Transform3D.IDENTITY) and body.get_node("NorthernWood").transform.is_equal_approx(Transform3D.IDENTITY),"unit runtime transforms")
				check(native_visible(body,world),"native full or native stem and exact shadow "+id)
		for group: Dictionary in world.get("northern_batches").values(): batch_count+=group.members.size()
		report[mode+"_counts"]={"pilot":count,"batched":batch_count,"groups":world.get("northern_batches").size(),"old_impostor_groups":world.get("tree_batches").size()}
		if mode in ["old","batch","direct"]:
			for zoom: float in [14.0,24.0]:
				camera.size=zoom
				camera.position=player.position+offset
				camera.look_at(player.position+Vector3.UP*0.5)
				await measure(mode+"-"+str(int(zoom)))
		if mode in ["old","batch"]:
			for yaw: int in range(4):
				camera.position=player.position+offset.rotated(Vector3.UP,float(yaw)*PI*0.5)
				camera.look_at(player.position+Vector3.UP*0.5)
				await process_frame
				await capture(mode+"-forest-yaw"+str(yaw))
			camera.position=player.position+Vector3.UP*50
			camera.look_at(player.position,Vector3.FORWARD)
			await process_frame
			await capture(mode+"-forest-top")
			for species: String in targets:
				var body: Node3D=world.get("objects")[targets[species]]
				var center:=body.position+Vector3.UP*2.0
				camera.size=7.0
				for yaw: int in range(4):
					camera.position=center+Vector3(9,5,9).rotated(Vector3.UP,float(yaw)*PI*0.5)
					camera.look_at(center)
					await process_frame
					await capture(mode+"-"+species+"-yaw"+str(yaw))
				camera.position=center+Vector3.UP*20
				camera.look_at(center,Vector3.FORWARD)
				await process_frame
				await capture(mode+"-"+species+"-top")
	# Separate inspection of actual meshes in the real terrain. The normal
	# views above retain gameplay occlusion; only these diagnostic views
	# suppress it so every approved model can actually be evaluated.
	var previous_hidden: Dictionary={}
	for id: String in facts:
		var body: Node3D=world.get("objects")[id]
		previous_hidden[id]=bool(body.get_meta("voxel_canopy_hidden",false))
	for mode: String in ["original-source","pilot-native"]:
		Trees.northern_batch_enabled=false
		check(bool(game.call("set_northern_trial",mode=="pilot-native")),"geometry review "+mode)
		for id: String in facts:
			var body: Node3D=world.get("objects")[id]
			if not Trees.northern_family(facts[id].variant): continue
			Trees.set_occluded(body,false)
		world.call("rebuild_tree_batches")
		if mode=="original-source":
			# The old cards are fixed-view images; source geometry is needed
			# for meaningful side and top comparison. This is not a benchmark.
			for group: Dictionary in world.get("tree_batches").values():
				group.color.hide()
				group.shadow.hide()
			for id: String in facts:
				var body: Node3D=world.get("objects")[id]
				body.get_node("VoxelWood").show()
				body.get_node("VoxelFoliage").show()
		else:
			for id: String in facts:
				var body: Node3D=world.get("objects")[id]
				if Trees.northern_family(facts[id].variant):
					var native:=body.get_node("NorthernPilot") as MeshInstance3D
					check(native.is_visible_in_tree() and not body.get_node("VoxelWood").visible and not body.get_node("VoxelFoliage").visible,"actual native pilot visible "+id)
				else: Trees.set_occluded(body,bool(previous_hidden[id]))
			for group: Dictionary in world.get("tree_batches").values():
				group.color.show()
				group.shadow.show()
		for species: String in targets:
			var body: Node3D=world.get("objects")[targets[species]]
			var center:=body.position+Vector3.UP*2.8
			camera.size=10.0
			for yaw: int in range(4):
				camera.position=center+Vector3(9,5,9).rotated(Vector3.UP,float(yaw)*PI*0.5)
				camera.look_at(center)
				await process_frame
				await capture(mode+"-"+species+"-yaw"+str(yaw))
			camera.position=center+Vector3.UP*25
			camera.look_at(center,Vector3.FORWARD)
			await process_frame
			await capture(mode+"-"+species+"-top")
		var grove: Node3D=world.get("objects")[targets["birch"]]
		for zoom: float in [14.0,24.0]:
			camera.size=zoom
			camera.position=grove.position+offset
			camera.look_at(grove.position+Vector3.UP*0.5)
			await process_frame
			await capture(mode+"-grove-"+str(int(zoom)))
	for id: String in facts:
		var body: Node3D=world.get("objects")[id]
		Trees.set_occluded(body,bool(previous_hidden[id]))
	Trees.northern_batch_enabled=true
	world.call("rebuild_tree_batches")
	# Exercise actual occlusion callback using the authored crown AABB and a
	# camera ray through its center. This is diagnostic, not simulated path travel.
	var transitions:=0
	for species: String in targets:
		var body: Node3D=world.get("objects")[targets[species]]
		var pilot: MeshInstance3D=body.get_node("NorthernPilot")
		var bounds: AABB=pilot.mesh.get_meta("northern_crown_bounds")
		var center:=pilot.to_global(bounds.get_center())
		var actor:=body.position
		var focus:=actor+Vector3.UP*0.8
		var ray:=center-focus
		var eye:=focus+ray.normalized()*18.0
		world.call("update_tree_visibility",eye,actor)
		check(bool(body.get_meta("voxel_canopy_hidden",false)) and native_visible(body,world),"native occlusion enter "+species)
		camera.size=14.0
		camera.position=eye
		camera.look_at(focus)
		await process_frame
		await capture("occlusion-"+species+"-enter")
		# Keep camera fixed for shadow/identity comparison; only visibility changes.
		world.call("update_tree_visibility",eye,actor+Vector3(20,0,20))
		check(not bool(body.get_meta("voxel_canopy_hidden",false)) and native_visible(body,world),"native occlusion exit "+species)
		await process_frame
		await capture("occlusion-"+species+"-exit")
		transitions+=2
	report["native_occlusion_transitions"]=transitions
	game.call("camera_follow")
	# Real harvest route, unchanged 1.5s action and inventory. Position at a
	# valid interaction cell as a test setup, not an assertion of path travel.
	check(bool(game.call("set_northern_trial",true)),"pilot reenable")
	var target_id: String=""
	for id: String in targets.values():
		var body: Node3D=world.get("objects")[id]
		var cells: Array=world.call("interaction_targets",body)
		if not cells.is_empty():
			target_id=id
			var cell: Vector2i=cells[0]
			var best:=-INF
			for candidate: Vector2i in cells:
				var point: Vector3=world.call("center",candidate)
				var score: float=(point-body.position).dot(Vector3(offset.x,0,offset.z))
				if score>best:
					best=score
					cell=candidate
			player.position=world.call("center",cell)
			world.set("player_cell",cell)
			break
	check(not target_id.is_empty(),"reachable adult tree")
	if not target_id.is_empty():
		var body: Node3D=world.get("objects")[target_id]
		var inv: Object=game.get("inventory")
		var initial: int=inv.count_item(inv.bag,&"core:wood_log")
		game.call("camera_follow")
		game.set("paused_game",false)
		game.call("select_object",target_id)
		game.call("interact")
		check(not game.get("harvest").is_empty(),"real harvest started")
		game.set_physics_process(false)
		camera.size=7.0
		await process_frame
		await capture("harvest-before")
		var visible_samples:=0
		check(native_visible(body,world),"actual normal-camera native before harvest")
		for i: int in range(90):
			game.call("_physics_process_impl",1.0/60.0)
			game.call("render_motion",1.0/60.0,1.0)
			if i in [15,45,75]:
				if is_instance_valid(body) and native_visible(body,world): visible_samples+=1
				check(is_instance_valid(body) and native_visible(body,world),"actual native harvest frame "+str(i))
				await process_frame
				await capture("harvest-"+str(i))
		for i: int in range(3):
			game.call("_physics_process_impl",1.0/60.0)
		check(not world.get("objects").has(target_id) and game.call("state")["removed"].has(target_id),"harvest removed stable ID")
		check(inv.count_item(inv.bag,&"core:wood_log")==initial+3,"unchanged three wood reward")
		check(not game.call("finish_harvest",target_id,"tree"),"no duplicated harvest")
		await process_frame
		await capture("harvest-after")
		report["harvest_id"]=target_id
		report["harvest_native_visible_samples"]=visible_samples
		check(visible_samples==3,"all actual harvest intermediate frames native")
		game.set("paused_game",true)
		var snapshot: Dictionary=game.call("snapshot")
		var saved: Dictionary=JSON.parse_string(JSON.stringify(snapshot))
		check(saved.regions.surface.removed.has(target_id),"removed ID in actual JSON save")
		check(not saved.has("northern_enabled"),"pilot setting not serialized")
		check(int(game.call("restore",saved))==OK,"actual JSON restore")
		game.set("paused_game",true)
		world=game.get("world")
		check(not world.get("objects").has(target_id) and game.call("state").removed.has(target_id),"harvest removal survives restore")
		check(inv.count_item(inv.bag,&"core:wood_log")==initial+3,"wood reward survives restore")
		report["save_removed"]=not world.get("objects").has(target_id) and game.call("state").removed.has(target_id)
		check(Trees.northern_enabled,"session pilot survives restore without save schema changes")
	report["failures"]=failures
	var file:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  "))
	print("NORTHERN_GAME_REPORT ",JSON.stringify(report))
	print("NORTHERN_GAME_FAILURES=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
