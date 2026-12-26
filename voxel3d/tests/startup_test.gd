extends SceneTree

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
