extends SceneTree
const Trees = preload("res://voxel3d/voxel_trees.gd")

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> bool:
	if not ok: push_error("FAIL: "+message)
	return ok

func screenshot(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var image:=root.get_texture().get_image()
	return image!=null and image.save_png(OS.get_environment("RUNNER_TEMP")+"/"+name+".png")==OK

func run() -> void:
	var boot=load("res://voxel3d/boot.tscn").instantiate()
	root.add_child(boot)
	if not await screenshot("tamu-startup-loading"):
		quit(1); return
	var deadline:=Time.get_ticks_msec()+100000
	while not boot.finished and not boot.failed and Time.get_ticks_msec()<deadline:
		await process_frame
	if not check(boot.finished and not boot.failed,"boot waits for terrain and tree readiness"):
		quit(1); return
	var game=boot.game
	# Actual packaged resources and bounded cache, not a runtime bake.
	if not check(Trees.wood_lazy and Trees.wood_baked.is_empty() and not Trees.wood_impostor_enabled,"wood candidate not preloaded or enabled by default"):
		quit(1); return
	var tree: Node3D
	for body: Node3D in game.world.objects.values():
		if body.has_meta("voxel_tree_v2"): tree=body; break
	if not check(is_instance_valid(tree),"real packaged tree for lazy test"):
		quit(1); return
	var hidden: bool=tree.get_meta("voxel_canopy_hidden",false)
	if not check(game.set_tree_wood_trial(true),"enable packaged wood candidate"):
		quit(1); return
	Trees.set_occluded(tree,true)
	var card:=tree.get_node_or_null("VoxelWoodImpostor") as MeshInstance3D
	var shadow:=tree.get_node_or_null("VoxelWoodShadow") as MeshInstance3D
	if not check(card!=null and shadow!=null and card.visible and shadow.visible and not tree.get_node("VoxelWood").visible,"lazy packaged cards replace geometry"):
		quit(1); return
	Trees.set_occluded(tree,false)
	if not check(not card.visible and card.mesh==null and shadow.mesh==null,"hidden cards release references"):
		quit(1); return
	for i: int in range(10):
		var family: String=Trees.BAKE_FAMILIES[i]
		if not check(Trees.ensure_wood_family(family,Trees.Hybrid.wood_bounds(family)),"load exact packaged wood family "+family):
			quit(1); return
	if not check(Trees.wood_baked.size()<=Trees.WOOD_CACHE_LIMIT+Trees.active_wood_shadows.size(),"wood cache bound"):
		quit(1); return
	Trees.set_occluded(tree,true)
	if not check(card.mesh!=null and shadow.mesh!=null and not tree.get_node("VoxelWood").visible,"lazy card reacquired after eviction"):
		quit(1); return
	game.set_tree_wood_trial(false)
	if not check(tree.get_node("VoxelWood").visible and not card.visible,"restore original hidden geometry"):
		quit(1); return
	Trees.set_occluded(tree,hidden)
	game.world.sync_tree_batches()
	print("TAMU_WOOD_LAZY_OK")
	var id: String=game.MobConfig.initial_id("core:legacy_enemy",0,game.region)
	if not check(not is_instance_valid(game.enemy) and not game.world.objects.has(id),"no startup test enemy"):
		quit(1); return
	game.paused_game=true
	game.show_settings()
	if not await screenshot("tamu-startup-settings"):
		quit(1); return
	var buttons: Array[Node]=game.overlay.find_children("*","Button",true,false)
	var spawn_button: Button
	for node: Node in buttons:
		var candidate:=node as Button
		if candidate!=null and candidate.text=="Test düşmanını çağır / yeniden doğur": spawn_button=candidate
	if not check(is_instance_valid(spawn_button),"test enemy button"):
		quit(1); return
	spawn_button.pressed.emit()
	if not check(is_instance_valid(game.enemy) and game.mob_runtime.contains_id(id),"button spawns exactly one registered actor"):
		quit(1); return
	if not check(not game.spawn_test_enemy(),"duplicate rejected"):
		quit(1); return
	if not check(not game.capture_mob_state()["actors"].has(id),"test actor not saved"):
		quit(1); return
	game.enemy_hp=1
	game.attack_cooldown=0.0
	game.attack()
	if not check(not is_instance_valid(game.enemy) and not game.state()["removed"].has(id),"test kill is transient"):
		quit(1); return
	await process_frame
	if not check(game.spawn_test_enemy() and is_instance_valid(game.enemy),"test actor can respawn"):
		quit(1); return
	if not await screenshot("tamu-startup-respawn"):
		quit(1); return
	print("TAMU_STARTUP_TEST_OK")
	quit(0)
