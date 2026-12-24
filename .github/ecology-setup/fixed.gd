extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false)
	var records: Array=game.ecology_diag_records
	if records.is_empty(): push_error("FAIL: no initial ecology"); quit(1); return
	print("TAMU_ECOLOGY_FIXED ",JSON.stringify({"mode":OS.get_environment("HISTORY_MODE"),"records":records}))
	var out:=FileAccess.open(OS.get_environment("FIXED_OUTPUT"),FileAccess.WRITE)
	if out==null: quit(1); return
	out.store_string(JSON.stringify(records)); out.close()
	game.queue_free()
	await process_frame
	quit(0)
