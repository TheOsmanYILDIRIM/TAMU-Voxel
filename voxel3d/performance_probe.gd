extends RefCounted
# Opt-in, real game A/B diagnosis. Never change default quality settings.
const MODES := ["baseline","no_shadows","no_trees","no_vegetation","simple_terrain","no_nav_dispatch","no_mob_sim","no_mob_poses","no_stream_pump","baseline_end","walking_baseline"]
const PLAY_MODES := ["live_baseline","live_single_shadow","live_baseline_end"]
const NOISE_MODES := ["live_baseline","live_terrain_noise","live_baseline_end"]
const WOOD_MODES := ["live_baseline","live_wood_impostor","live_baseline_end"]
const Trees = preload("res://voxel3d/voxel_trees.gd")
const OUTPUT := "user://TAMU-performance.log"
const FILE_NAME := "TAMU-performance.log"
var running := false
var mode := ""
var index := 0
var phase_start := 0
var last_frame := 0
var warm_usec := 2500000
var sample_usec := 8000000
var buckets: Dictionary = {}
var rows: Array = []
var snapshots: Array = []
var stages: Array = []
var saved_nodes: Array = []
var saved_materials: Array = []
var saved_shadow := true
var saved_shadow_mode:=1
var stage_noise_enabled:=false
var stage_wood_enabled:=false
var stage_wood_samples:=0
var active_modes: Array=[]
var live_play:=false
var stage_motion:=0.0
var stage_attacks:=0
var stage_damage_events:=0
var stage_seam_changes:=0
var last_position:=Vector3.ZERO
var last_region:=""
var last_sector:=Vector2i.ZERO
var last_hp:=0.0
var last_attack_cooldown:=0.0
var stage_paused_us:=0
var sampled_us:=0
var report: Dictionary = {}
var initial_position := Vector3.ZERO
var download_path := ""
var backup_saved := false
var last_export_error := ""
var public_name := ""
var last_snapshot := 0
var physics_ticks := 0

func is_mode(name: String) -> bool:
	return running and mode==name
func begin() -> int:
	return Time.get_ticks_usec() if running else 0
func end(name: String,started: int) -> void:
	if not running or started==0: return
	buckets[name]=int(buckets.get(name,0))+Time.get_ticks_usec()-started
func pages(game: Node3D) -> Array:
	var out: Array=[game.world]
	for target: Variant in game.stream_pages.values():
		if is_instance_valid(target) and not out.has(target): out.append(target)
	return out
func hide_node(node: Variant) -> void:
	if not is_instance_valid(node) or not node is Node3D: return
	saved_nodes.append([weakref(node),node.visible])
	node.visible=false
func restore(game: Node3D) -> void:
	for entry: Array in saved_nodes:
		var node: Variant=entry[0].get_ref()
		if is_instance_valid(node): node.visible=bool(entry[1])
	saved_nodes.clear()
	for entry: Array in saved_materials:
		var mat: Variant=entry[0].get_ref()
		if is_instance_valid(mat): mat.set_shader_parameter("diagnostic_simple",entry[1])
	saved_materials.clear()
	game.sun.shadow_enabled=saved_shadow
	game.sun.directional_shadow_mode=saved_shadow_mode
	game.set_terrain_noise_trial(false)
	game.set_tree_wood_trial(false)
func set_mode(game: Node3D,name: String) -> void:
	restore(game)
	mode=name
	if mode=="no_shadows": game.sun.shadow_enabled=false
	if mode=="live_single_shadow": game.sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	stage_noise_enabled=false
	if mode=="live_terrain_noise": stage_noise_enabled=game.set_terrain_noise_trial(true)
	stage_wood_enabled=false
	stage_wood_samples=0
	if mode=="live_wood_impostor": stage_wood_enabled=game.set_tree_wood_trial(true)
	for target: Variant in pages(game):
		if mode=="no_trees":
			hide_node(target.tree_batch_root)
			for canopy: Variant in target.tree_canopies.values():
				if is_instance_valid(canopy): hide_node(canopy.get_parent())
		elif mode=="no_vegetation": hide_node(target.vegetation)
		elif mode=="simple_terrain" and is_instance_valid(target.grass_material):
			var mat: ShaderMaterial=target.grass_material
			saved_materials.append([weakref(mat),mat.get_shader_parameter("diagnostic_simple")==true])
			mat.set_shader_parameter("diagnostic_simple",true)
	phase_start=Time.get_ticks_usec()
	last_frame=phase_start
	last_snapshot=0
	rows.clear(); snapshots.clear(); buckets.clear(); physics_ticks=0
	stage_motion=0.0; stage_attacks=0; stage_damage_events=0; stage_seam_changes=0; stage_paused_us=0; sampled_us=0
	last_position=game.player.global_position; last_hp=game.hp; last_attack_cooldown=game.attack_cooldown
	last_sector=game.active_sector; last_region=game.region
func start(game: Node3D,warm: float=2.5,duration: float=8.0,live: bool=false,experiment: String="shadow") -> void:
	if running: stop(game)
	saved_shadow=game.sun.shadow_enabled
	saved_shadow_mode=game.sun.directional_shadow_mode
	live_play=live
	active_modes=PLAY_MODES.duplicate() if live else MODES.duplicate()
	if live and experiment=="noise": active_modes=NOISE_MODES.duplicate()
	if live and experiment=="wood": active_modes=WOOD_MODES.duplicate()
	initial_position=game.player.global_position
	warm_usec=int(warm*1000000.0); sample_usec=int(duration*1000000.0)
	stages.clear(); index=0; running=true; download_path=""; backup_saved=false
	last_export_error=""; public_name=""
	report={"schema":1,"device":OS.get_model_name(),"os":OS.get_name(),"os_version":OS.get_version(),"cpu":OS.get_processor_name(),"gpu":RenderingServer.get_video_adapter_name(),"gpu_api":RenderingServer.get_video_adapter_api_version(),"renderer":RenderingServer.get_current_rendering_method(),"godot":Engine.get_version_info().get("string",""),"started":Time.get_datetime_string_from_system(),"window_px":str(DisplayServer.window_get_size()),"viewport_px":str(game.get_viewport().get_visible_rect().size),"fps_cap":Engine.max_fps,"vsync":int(DisplayServer.window_get_vsync_mode()),"warm_seconds":warm,"sample_seconds":duration,"tree_mode":str(game.tree_bake_ok)}
	report["schema"]=2
	report["profile"]="live_play_65s" if live_play else "short_diagnostic"
	if live_play and experiment=="noise": report["profile"]="live_noise_ab_65s"
	if live_play and experiment=="wood": report["profile"]="live_wood_ab_65s"
	report["default_shadow_mode"]=saved_shadow_mode
	set_mode(game,active_modes[0])
func monitor(id: int) -> Variant:
	var value: float=Performance.get_monitor(id)
	return value if value>0.0 else null
func snapshot(game: Node3D,elapsed_ms: float) -> void:
	var actors := 0; var trees := 0; var batches := 0; var plants := 0
	var occluded_trees:=0; var wood_cards:=0
	var jobs := 0; var pending := 0; var ai_usec := 0; var pose_usec := 0
	var bands := [0,0,0]
	var index_rebuilds:=0; var index_edits:=0
	var nav_last := 0; var nav_index := 0; var page_count := 0
	var tree_transform_writes:=0; var tree_custom_writes:=0; var tree_group_creates:=0; var tree_group_syncs:=0
	var native_stats: Array=[]
	for target: Variant in pages(game):
		page_count+=1
		if is_instance_valid(target.terrain) and target.terrain.has_method("get_statistics"):
			native_stats.append({"page":str(target.sector),"stats":target.terrain.call("get_statistics")})
		trees+=int(target.tree_impostor_total); batches+=target.tree_batches.size()
		occluded_trees+=maxi(0,int(target.tree_impostor_total)-int(target.tree_impostor_count))
		tree_transform_writes+=int(target.tree_batch_transform_writes); tree_custom_writes+=int(target.tree_batch_custom_writes)
		tree_group_creates+=int(target.tree_batch_group_creates); tree_group_syncs+=int(target.tree_batch_group_syncs)
		if is_instance_valid(target.vegetation): plants+=int(target.vegetation.plant_count)
		jobs+=target.nav_jobs.size(); pending+=target.nav_pending.size()
		nav_last=maxi(nav_last,int(target.nav_last_usec)); nav_index=maxi(nav_index,int(target.nav_index_build_usec))
		var runtime: Variant=game.mob_runtime if target==game.world else target.ecology.get("runtime")
		if runtime!=null:
			var m: Dictionary=runtime.metrics()
			actors+=int(m["actors"]); ai_usec+=int(m["ai_usec"]); pose_usec+=int(m["pose_usec"])
			index_rebuilds+=int(m.get("dynamic_index_rebuilds",0)); index_edits+=int(m.get("dynamic_bucket_edits",0))
			for actor: Dictionary in runtime.records.values():
				var body: Variant=actor.get("body")
				if is_instance_valid(body) and float(actor.get("health",0.0))>0.0:
					bands[runtime.simulation_band(body.position)]+=1
	for ref: WeakRef in Trees.active_wood_shadows.values():
		var node: Variant=ref.get_ref()
		if is_instance_valid(node) and node.is_visible_in_tree(): wood_cards+=1
	if wood_cards>0: stage_wood_samples+=1
	snapshots.append({"wood_cards":wood_cards,"occluded_trees":occluded_trees,"wood_cache_families":Trees.wood_baked.size(),"elapsed_ms":elapsed_ms,"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,"draw_calls":monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"objects":monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"video_bytes":monitor(Performance.RENDER_VIDEO_MEM_USED),"texture_bytes":monitor(Performance.RENDER_TEXTURE_MEM_USED),"pages":page_count,"trees":trees,"tree_batches":batches,"tree_transform_writes_resident":tree_transform_writes,"tree_custom_writes_resident":tree_custom_writes,"tree_group_creates_resident":tree_group_creates,"tree_group_syncs_resident":tree_group_syncs,"plants":plants,"actors":actors,"live_simulation_bands":bands,"dynamic_index_rebuilds_resident":index_rebuilds,"dynamic_bucket_edits_resident":index_edits,"simulated_pages":game.window_simulated_pages,"nav_jobs":jobs,"nav_pending":pending,"nav_last_us":nav_last,"nav_index_us":nav_index,"ai_last_tick_us":ai_usec,"pose_last_frame_us":pose_usec,"paths_this_tick":game.window_paths,"decisions_this_tick":game.window_decisions,"poses_this_frame":game.window_poses,"stream_peak_us":game.stream_peak_pump_usec,"stream_cache_hits":game.stream_cache_hits,"stream_cache_misses":game.stream_cache_misses,"warm_pages":game.stream_warm_pages.size(),"stream_cache_evictions":game.stream_cache_evictions,"native_terrain":native_stats,"movement_m":game.player.global_position.distance_to(initial_position),"sector":str(game.active_sector),"position":str(game.player.global_position)})
func percentile(values: Array[float],fraction: float) -> float:
	return values[clampi(ceili(float(values.size())*fraction)-1,0,values.size()-1)] if not values.is_empty() else 0.0
func finish_stage() -> void:
	var times: Array[float]=[]
	var sum := 0.0
	var sums: Dictionary={}
	var peaks: Dictionary={}
	var slow33 := 0; var slow50 := 0
	var tick_count:=0; var tick_peak:=0; var catchup_frames:=0
	var tick_costs: Dictionary={}
	for row: Dictionary in rows:
		var ms := float(row["frame_ms"])
		times.append(ms); sum+=ms
		if ms>33.333: slow33+=1
		if ms>50.0: slow50+=1
		var ticks:=int(row.get("physics_ticks",0))
		tick_count+=ticks; tick_peak=maxi(tick_peak,ticks)
		if ticks>1: catchup_frames+=1
		for key: String in row["cpu_us"]:
			var v := float(row["cpu_us"][key])/1000.0
			sums[key]=float(sums.get(key,0.0))+v
			peaks[key]=maxf(float(peaks.get(key,0.0)),v)
			if ticks>0 and (key in ["physics_total","player_physics","mob_simulation","mob_index","mob_tick","navigation_pump","calendar"] or key.begins_with("provider_")):
				tick_costs[key]=float(tick_costs.get(key,0.0))+v
	for key: String in tick_costs: tick_costs[key]=float(tick_costs[key])/maxi(1,tick_count)
	times.sort()
	for key: String in sums: sums[key]=float(sums[key])/maxi(1,times.size())
	var summary := {"mode":mode,"frames":times.size(),"fps":1000.0*float(times.size())/maxf(sum,0.001),"p50_ms":percentile(times,0.5),"p95_ms":percentile(times,0.95),"p99_ms":percentile(times,0.99),"max_ms":percentile(times,1.0),"over_33ms":slow33,"over_50ms":slow50,"mean_cpu_ms":sums,"peak_cpu_ms":peaks}
	summary["physics_ticks_total"]=tick_count
	summary["physics_ticks_per_frame"]=float(tick_count)/maxi(1,times.size())
	summary["physics_ticks_peak"]=tick_peak
	summary["catchup_frames"]=catchup_frames
	summary["mean_cpu_ms_per_physics_tick"]=tick_costs
	summary["movement_m"]=stage_motion
	summary["attacks"]=stage_attacks
	summary["damage_events"]=stage_damage_events
	summary["sector_or_region_changes"]=stage_seam_changes
	summary["paused_seconds"]=float(stage_paused_us)/1000000.0
	summary["sampled_seconds"]=sum/1000.0
	summary["complete_sample"]=sum>=sample_usec/1000.0
	summary["noise_lattice_active"]=stage_noise_enabled
	summary["wood_impostor_active"]=stage_wood_enabled
	summary["wood_card_snapshot_count"]=stage_wood_samples
	summary["valid_live_sample"]=live_play and sum>=sample_usec/1000.0 and stage_motion>=3.0 and stage_attacks>0 and (mode!="live_terrain_noise" or stage_noise_enabled) and (mode!="live_wood_impostor" or (stage_wood_enabled and stage_wood_samples>0))
	stages.append({"summary":summary,"frames":rows.duplicate(true),"snapshots":snapshots.duplicate(true)})
	print("TAMU_PERF_STAGE ",JSON.stringify(summary))
func tick(game: Node3D) -> void:
	if not running: return
	var now := Time.get_ticks_usec()
	if live_play and (game.paused_game or game.death or not game.ready_world):
		if game.death:
			stop(game)
			return
		var gap:=maxi(0,now-last_frame)
		phase_start+=gap; stage_paused_us+=gap; last_frame=now
		last_position=game.player.global_position; last_hp=game.hp; last_attack_cooldown=game.attack_cooldown
		last_sector=game.active_sector; last_region=game.region
		buckets.clear(); physics_ticks=0
		return
	var elapsed := now-phase_start
	if elapsed>=warm_usec and last_frame>=phase_start+warm_usec:
		var at: Vector3=game.player.global_position
		if game.active_sector==last_sector and game.region==last_region:
			stage_motion+=at.distance_to(last_position)
		else: stage_seam_changes+=1
		if game.attack_cooldown>last_attack_cooldown+0.05: stage_attacks+=1
		if game.hp<last_hp: stage_damage_events+=1
		sampled_us+=now-last_frame
		rows.append({"elapsed_ms":float(elapsed)/1000.0,"frame_ms":float(now-last_frame)/1000.0,"physics_ticks":physics_ticks,"cpu_us":buckets.duplicate()})
		if last_snapshot==0 or now-last_snapshot>=1000000:
			snapshot(game,float(elapsed)/1000.0)
			last_snapshot=now
	last_position=game.player.global_position; last_hp=game.hp; last_attack_cooldown=game.attack_cooldown
	last_sector=game.active_sector; last_region=game.region
	last_frame=now
	buckets.clear(); physics_ticks=0
	if sampled_us<sample_usec: return
	finish_stage()
	index+=1
	if index>=active_modes.size(): stop(game,true)
	else: set_mode(game,active_modes[index])
func stop(game: Node3D,completed: bool=false) -> void:
	if not running: return
	# Preserve useful frame data on manual stop/death, not just completed phases.
	if not completed and not rows.is_empty():
		finish_stage()
	restore(game); running=false; mode=""
	report["completed"]=completed
	report["stages"]=stages.duplicate(true)
	report["ended"]=Time.get_datetime_string_from_system()
	report["stream_events"]=game.stream_events.duplicate(true)
	report["stream_summary"]={"hits":game.stream_cache_hits,"misses":game.stream_cache_misses,"parks":game.stream_cache_parks,"evictions":game.stream_cache_evictions,"warm_peak":game.stream_cache_peak,"reuse_peak_us":game.stream_cache_peak_reuse_usec,"provider_peak_us":game.stream_ecology_provider_peak.duplicate(),"static_stage_peak_us":game.preview_stage_peaks.duplicate(),"ecology_peak_us":game.stream_peak_ecology_usec,"prune_peak_us":game.stream_peak_prune_usec}
	backup_saved=write(OUTPUT)

# Persist only after the measurement; never write during sampled frames.
# A failed save cannot replace the last complete internal report.
func write(path: String) -> bool:
	last_export_error=""
	if report.is_empty():
		last_export_error="Rapor boş."
		return false
	var payload:=JSON.stringify(report)
	if path.begins_with("content://") and OS.get_name()=="Android":
		return write_android_uri(path,payload)
	if OS.get_name()=="Android" and path!=OUTPUT:
		var downloads:=OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS).simplify_path()
		if downloads.is_empty() or not path.simplify_path().begins_with(downloads+"/"):
			last_export_error="Android seçicisi erişilebilir bir dosya yerine geçici yol döndürdü."
			return false
	var temp:=path+".tmp"
	var file:=FileAccess.open(temp,FileAccess.WRITE)
	if file==null:
		last_export_error="Dosya açılamadı: "+str(FileAccess.get_open_error())
		return false
	file.store_string(payload)
	file.flush()
	var ok:=file.get_error()==OK
	file.close()
	if not ok or FileAccess.get_file_as_string(temp)!=payload:
		DirAccess.remove_absolute(temp)
		last_export_error="Yazılan içerik doğrulanamadı."
		return false
	var err:=DirAccess.rename_absolute(temp,path)
	if err!=OK:
		DirAccess.remove_absolute(temp)
		last_export_error="Dosya taşınamadı: "+str(err)
		return false
	if FileAccess.get_file_as_string(path)!=payload:
		last_export_error="Son dosya doğrulanamadı."
		return false
	return true

func recover_backup() -> bool:
	var file:=FileAccess.open(OUTPUT,FileAccess.READ)
	if file==null: return false
	var previous: Variant=JSON.parse_string(file.get_as_text())
	file.close()
	if not previous is Dictionary or not previous.has("stages") or not previous["stages"] is Array: return false
	report=previous
	backup_saved=true
	return true

func next_public_name() -> String:
	if public_name.is_empty():
		var stamp:=Time.get_datetime_string_from_system().replace(":","-").replace("T","_")
		public_name="TAMU-performance-"+stamp+"-"+str(Time.get_ticks_usec())+".log"
	return public_name

# Android 10+ scoped storage: write to our own MediaStore Downloads entry.
# Never request broad storage permission or mistake an app cache path for a download.
func save_public() -> bool:
	last_export_error=""
	if report.is_empty():
		last_export_error="Rapor boş."
		return false
	if OS.get_name()!="Android": return false
	if not Engine.has_singleton("AndroidRuntime") or not Engine.has_singleton("JavaClassWrapper"):
		last_export_error="Android dosya servisi yok."
		return false
	var java: Variant=Engine.get_singleton("JavaClassWrapper")
	var runtime: Variant=Engine.get_singleton("AndroidRuntime")
	var activity: Variant=runtime.getActivity()
	if activity==null:
		last_export_error="Android etkinliği yok."
		return false
	var resolver: Variant=activity.getContentResolver()
	var downloads: Variant=java.wrap("android.provider.MediaStore$Downloads")
	var values_class: Variant=java.wrap("android.content.ContentValues")
	if resolver==null or downloads==null or values_class==null:
		last_export_error="Downloads servisi kullanılamıyor."
		return false
	var collection: Variant=downloads.getContentUri("external_primary")
	if java.get_exception()!=null or collection==null:
		last_export_error="Downloads koleksiyonu açılamadı."
		return false
	var values: Variant=values_class.ContentValues()
	if values==null or java.get_exception()!=null:
		last_export_error="Dosya bilgileri oluşturulamadı."
		return false
	var filename:=next_public_name()
	values.put("_display_name",filename)
	values.put("mime_type","text/plain")
	values.put("relative_path","Download/")
	values.put("is_pending","1")
	if java.get_exception()!=null:
		last_export_error="Downloads dosya bilgileri reddedildi."
		return false
	var uri: Variant=resolver.insert(collection,values)
	if java.get_exception()!=null or uri==null:
		last_export_error="Downloads dosyası oluşturulamadı."
		return false
	var ok:=write_android_stream(java,resolver,uri,JSON.stringify(report))
	if ok:
		var published: Variant=values_class.ContentValues()
		published.put("is_pending","0")
		var count: Variant=resolver.update(uri,published,null,null)
		ok=java.get_exception()==null and count!=null and int(count)==1
		if not ok: last_export_error="Downloads dosyası yayımlanamadı."
	if not ok:
		# Delete only the pending entry created by this call, never existing reports.
		resolver.delete(uri,null,null)
		return false
	download_path="Downloads/"+filename
	print("TAMU_LOG_PUBLIC_OK ",download_path)
	return true

# Explicit native SAF fallback. Verify the bytes by reading the document through
# its granted URI, not through the temporary filesystem cache.
func write_android_uri(path: String,payload: String) -> bool:
	if not Engine.has_singleton("AndroidRuntime") or not Engine.has_singleton("JavaClassWrapper"):
		last_export_error="Android dosya servisi yok."
		return false
	var java: Variant=Engine.get_singleton("JavaClassWrapper")
	var runtime: Variant=Engine.get_singleton("AndroidRuntime")
	var activity: Variant=runtime.getActivity()
	if activity==null:
		last_export_error="Android etkinliği yok."
		return false
	var uri_class: Variant=java.wrap("android.net.Uri")
	if uri_class==null:
		last_export_error="Android belge adresi açılamadı."
		return false
	var uri: Variant=uri_class.parse(path)
	if uri==null or java.get_exception()!=null:
		last_export_error="Android belge adresi geçersiz."
		return false
	var resolver: Variant=activity.getContentResolver()
	if resolver==null:
		last_export_error="Android belge servisi yok."
		return false
	return write_android_stream(java,resolver,uri,payload)

func write_android_stream(java: Variant,resolver: Variant,uri: Variant,payload: String) -> bool:
	var stream: Variant=resolver.openOutputStream(uri,"wt")
	if stream==null or java.get_exception()!=null:
		last_export_error="Android yazma akışı açılamadı."
		return false
	stream.write(payload.to_utf8_buffer())
	var ok: bool=java.get_exception()==null
	stream.flush()
	ok=(java.get_exception()==null) and ok
	stream.close()
	ok=(java.get_exception()==null) and ok
	if not ok:
		last_export_error="Android yazma işlemi başarısız."
		return false
	var input: Variant=resolver.openInputStream(uri)
	if input==null or java.get_exception()!=null:
		last_export_error="Kaydedilen belge geri okunamadı."
		return false
	var reader_class: Variant=java.wrap("java.io.InputStreamReader")
	var buffer_class: Variant=java.wrap("java.io.BufferedReader")
	if reader_class==null or buffer_class==null:
		input.close()
		last_export_error="Android okuyucu yok."
		return false
	var reader: Variant=reader_class.InputStreamReader(input,"UTF-8")
	if reader==null or java.get_exception()!=null:
		input.close()
		last_export_error="Android okuyucu açılamadı."
		return false
	var buffer: Variant=buffer_class.BufferedReader(reader)
	if buffer==null or java.get_exception()!=null:
		reader.close()
		last_export_error="Android tamponlu okuyucu açılamadı."
		return false
	var actual: Variant=buffer.readLine()
	ok=java.get_exception()==null and actual==payload
	var trailing: Variant=buffer.readLine()
	ok=(java.get_exception()==null) and trailing==null and ok
	buffer.close()
	ok=(java.get_exception()==null) and ok
	if not ok: last_export_error="Android dosya içeriği doğrulanamadı."
	return ok
