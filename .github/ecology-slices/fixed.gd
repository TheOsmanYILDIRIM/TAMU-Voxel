extends SceneTree
const S=preload("res://voxel3d/scale.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var mode:=OS.get_environment("HISTORY_MODE")
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false); game.paused_game=true
	var rows: Array=[]
	for dest: Vector2i in [Vector2i(-1,0),Vector2i(0,-1)]:
		game.queued_cross=dest
		game.request_sector_preview(dest)
		var deadline:=Time.get_ticks_msec()+120000
		var target: Node3D=null
		while Time.get_ticks_msec()<deadline:
			game.pump_sector_stream()
			target=game.stream_pages.get(dest)
			if is_instance_valid(target) and target.static_ready: break
			await process_frame
		if not is_instance_valid(target) or not target.static_ready or not target.ecology.is_empty():
			push_error("FAIL: static-only neighbor not ready "+str(dest)); quit(1); return
		var record: Dictionary=game.page_state(game.region,dest,true)
		var dormant: Dictionary=record.get("mob_state",{}).get("actors",{}).duplicate(true)
		var saved: Variant=dormant if record.has("mob_state") else null
		target.player_cell=target.cell_at(target.to_local(game.player.global_position))
		target.diag_ecology_begin()
		target.diag_slice_begin()
		var began:=Time.get_ticks_usec()
		if mode=="sliced_setup":
			await game.diag_sliced_build(target,record,Vector2i.ZERO,dormant,saved)
		else:
			game.diag_build_page_ecology(target,record,Vector2i.ZERO,dormant,saved)
		target.diag_slice_end()
		var elapsed:=Time.get_ticks_usec()-began
		var metrics: Dictionary=target.diag_ecology_end()
		var positions: Dictionary={}
		for id: Variant in target.ecology["runtime"].records:
			var a: Dictionary=target.ecology["runtime"].records[id]
			if is_instance_valid(a.get("body")): positions[str(id)]=str(a["body"].get_meta("cell",Vector2i.ZERO))
		var slices: Array[int]=target.diag_slice_us.duplicate()
		var sum:=0
		var peak:=0
		var overruns:=0
		for us: int in slices:
			sum+=us; peak=maxi(peak,us)
			if us>4000: overruns+=1
		var row: Dictionary={"sector":str(dest),"positions":positions,"actors":positions.size(),"wall_us":elapsed,"active_us":sum,"peak_slice_us":peak,"slice_count":slices.size(),"over_4ms":overruns,"slices_us":slices,"metrics":metrics}
		rows.append(row)
		print("TAMU_ECOLOGY_SLICE ",JSON.stringify({"mode":mode,"row":row}))
		if positions.is_empty() or (mode=="sliced_setup" and slices.size()<2):
			push_error("FAIL: missing actual sliced work"); quit(1); return
	var out:=FileAccess.open(OS.get_environment("FIXED_OUTPUT"),FileAccess.WRITE)
	if out==null: quit(1); return
	out.store_string(JSON.stringify(rows)); out.close()
	game.queue_free()
	await process_frame
	print("TAMU_ECOLOGY_SLICE_OK=1")
	quit(0)
