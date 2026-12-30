extends SceneTree
var failures:=0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool,desc: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+desc)
func digest(data: PackedByteArray) -> String:
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()
func run() -> void:
	var out:=OS.get_environment("TAMU_BOOT_OUTPUT")
	var warm:=OS.get_environment("TAMU_BOOT_WARM")=="1"
	var boot: Node=load("res://voxel3d/boot.tscn").instantiate()
	root.add_child(boot)
	var start:=Time.get_ticks_msec()
	var last:=start
	var intervals: Array[float]=[]
	var progress_frames:=0
	var seen:=false
	while not bool(boot.get("finished")) and not bool(boot.get("failed")) and Time.get_ticks_msec()-start<300000:
		await process_frame
		var now:=Time.get_ticks_msec()
		var running_game: Node=boot.get("game")
		if is_instance_valid(running_game) and bool(running_game.get("startup_in_progress")):
			if String(running_game.get("startup_phase"))=="prebake":
				intervals.append(float(now-last))
				progress_frames+=1
				if not seen:
					var label: Label=boot.get("phase")
					if label.text.contains("sektör"):
						await RenderingServer.frame_post_draw
						check(root.get_texture().get_image().save_png(out+"/progress.png")==OK,"progress capture")
						seen=true
		last=now
	check(bool(boot.get("finished")) and not bool(boot.get("failed")),"actual boot complete")
	var game: Node=boot.get("game")
	check(is_instance_valid(game) and bool(game.get("ready_world")),"world ready")
	if failures>0:
		quit(1)
		return
	var bake: Dictionary=game.get("startup_prebake_stats")
	check(int(bake.get("total",0))==9 and int(bake.get("done",0))==9,"nine finite sectors")
	check(int(bake.get("generated",-1))==(0 if warm else 9),"cold vs disk reopen exact generation")
	check(progress_frames>0 and seen,"loading UI rendered while worker running")
	var world: Node=game.get("world")
	var gen: Object=world.get("generator")
	var runtime: Node=game.get("terrain_runtime")
	var stats: Dictionary=runtime.call("statistics")
	check(stats.errors.is_empty(),"no backend errors")
	var player: Node3D=game.get("player")
	var area:=AABB(player.position-Vector3(0.2,0.0,0.2),Vector3(0.4,1,0.4))
	check(bool(world.call("terrain_ready",area,true)),"native spawn ready")
	game.set("paused_game",true)
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(out+"/spawn.png")==OK,"spawn capture")
	intervals.sort()
	var result: Dictionary={"warm":warm,"elapsed_ms":Time.get_ticks_msec()-start,"prebake":bake,"progress_frames":progress_frames,"prebake_frame_p95_ms":intervals[int((intervals.size()-1)*0.95)] if not intervals.is_empty() else -1,"base_sha":digest(gen.get("base_levels")),"id_sha":digest(gen.get("land_types")),"spawn":str(player.position),"stats":stats,"failures":failures}
	var file:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(result,"  "))
	print("TAMU_BOOT_FIXTURE ",JSON.stringify(result))
	boot.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
