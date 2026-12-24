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
		var began:=Time.get_ticks_usec()
		game.diag_build_page_ecology(target,record,Vector2i.ZERO,dormant,saved)
		var elapsed:=Time.get_ticks_usec()-began
		var metrics: Dictionary=target.diag_ecology_end()
		var positions: Dictionary={}
		for id: Variant in target.ecology["runtime"].records:
			var a: Dictionary=target.ecology["runtime"].records[id]
			if is_instance_valid(a.get("body")): positions[str(id)]=str(a["body"].get_meta("cell",Vector2i.ZERO))
		var checked:=0
		var mismatches:=0
		if mode=="worker_facts":
			for z: int in range(-S.NAV_HALF,S.NAV_HALF):
				for x: int in range(-S.NAV_HALF,S.NAV_HALF):
					var p:=Vector2i(x,z)
					if not target.diag_facts_valid(p):
						push_error("FAIL: missing worker facts"); quit(1); return
					var i: int=target.diag_fact_index(p)
					if bool(target.diag_facts_flat[i])!=target.diag_original_flat_patch(p): mismatches+=1
					if bool(target.diag_facts_dry[i])!=target.diag_original_dry(p): mismatches+=1
					checked+=2
			# A changed page must use the original path, not stale facts.
			target.heights["0:0"]=1
			if target.diag_facts_valid(Vector2i.ZERO): mismatches+=1
			target.heights.erase("0:0")
		var row: Dictionary={"sector":str(dest),"positions":positions,"actors":positions.size(),"setup_us":elapsed,"worker_us":target.diag_facts_worker_us,"checked":checked,"mismatches":mismatches,"metrics":metrics}
		rows.append(row)
		print("TAMU_ECOLOGY_FACTS_FIXED ",JSON.stringify({"mode":mode,"row":row}))
		if positions.is_empty() or mismatches!=0 or (mode=="worker_facts" and checked!=12800):
			push_error("FAIL: facts parity"); quit(1); return

	var out:=FileAccess.open(OS.get_environment("FIXED_OUTPUT"),FileAccess.WRITE)
	if out==null: quit(1); return
	out.store_string(JSON.stringify(rows)); out.close()
	game.queue_free()
	await process_frame
	print("TAMU_ECOLOGY_FACTS_FIXED_OK=1")
	quit(0)
