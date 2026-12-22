extends SceneTree
const Preview = preload("res://voxel3d/taskabuk_preview.gd")
const Model = preload("res://voxel3d/taskabuk_model.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game: Node3D = load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.show_settings()
	var found := false
	for node: Node in game.overlay.find_children("*", "Button", true, false):
		if node.text == "Taşkabuk modelini incele":
			node.pressed.emit()
			found = true
			break
	if not found or not is_instance_valid(game.customization_layer):
		push_error("FAIL: C03 game settings button")
		quit(1)
		return
	var ui := game.customization_layer.get_child(0) as Preview
	await process_frame
	await process_frame
	var ok: bool = ui != null and ui.model != null and ui.model.mesh == Model.shared_mesh and game.paused_game
	if ok:
		ok = ui.viewport.own_world_3d and ui.model.mesh.surface_get_array_index_len(0) == 10008
		for i: int in range(8):
			ui._rotate(PI / 4.0)
			var box := ui.model.mesh.get_aabb()
			for j: int in range(8):
				var p := ui.camera.unproject_position(ui.model.transform * box.get_endpoint(j))
				ok = ok and ui.viewport.get_visible_rect().has_point(p)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var image := ui.viewport.get_texture().get_image()
			ok = ok and image != null and not image.is_empty()
			if ok:
				var colors := {}
				for y: int in range(0, image.get_height(), 8):
					for x: int in range(0, image.get_width(), 8):
						colors[image.get_pixel(x, y).to_html()] = true
				ok = colors.size() > 30
				ok = ok and image.save_png(OS.get_environment("RUNNER_TEMP").path_join("c03-v4-game.png")) == OK
		ui.dismissed.emit()
		ok = ok and game.customization_layer == null and not game.paused_game
	if not ok:
		push_error("FAIL: C03 actual game preview or pause restoration")
		quit(1)
	else:
		print("C03_GAME_PREVIEW_OK")
		quit()
