extends Node3D
## Isolated C03 render benchmark; no terrain, AI or skeleton cost.
const Model = preload("res://voxel3d/taskabuk_mesh.gd")
const N := 100
const TRIANGLES := 8430
const WARMUP := 3.0
const DURATION := 30.0
var group := Node3D.new()
var batch := MultiMeshInstance3D.new()
var cam := Camera3D.new()
var sun := DirectionalLight3D.new()
var label := Label.new()
var status := Label.new()
var save_dialog := FileDialog.new()
var button := Button.new()
var instances: Array[MeshInstance3D] = []
var transforms: Array[Transform3D] = []
var lines := PackedStringArray()
var frame_ms := PackedFloat64Array()
var started := 0
var previous := 0
var next_sample := 0
var mode := 0
var running := false
var complete := false
var dialog_open := false
var report := ""

func _ready() -> void:
	if not Model.load_source():
		push_error("FAIL: C03 source")
		get_tree().quit(1)
		return
	Engine.max_fps = 60
	add_child(group)
	add_child(batch)
	add_child(cam)
	add_child(sun)
	cam.current = true
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.far = 300.0
	sun.rotation_degrees = Vector3(-58, -28, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.17, 0.21, 0.19)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.82, 0.85, 0.79)
	env.environment.ambient_light_energy = 0.65
	add_child(env)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Model.shared_mesh
	mm.instance_count = N
	batch.multimesh = mm
	for i: int in range(N):
		var m := Model.instantiate_model()
		if m == null or m.mesh != mm.mesh:
			push_error("FAIL: C03 shared mesh")
			get_tree().quit(1)
			return
		group.add_child(m)
		instances.append(m)
	_layout()
	get_viewport().size_changed.connect(_on_resize)
	_ui()
	_begin()
	if "--c03-smoke" in OS.get_cmdline_user_args():
		await get_tree().process_frame
		_check_scene()
		return

func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var aspect := maxf(view.x / maxf(view.y, 1.0), 0.25)
	var cols := clampi(roundi(sqrt(N * aspect * 1.1)), 5, 15)
	var rows := ceili(float(N) / cols)
	transforms.clear()
	for i: int in range(N):
		var pos := Vector3((float(i % cols) - (cols - 1) * 0.5) * 4.3, 0, (float(i / cols) - (rows - 1) * 0.5) * 6.1)
		pos.z = (float(floori(float(i) / cols)) - (rows - 1) * 0.5) * 6.1
		var t := Transform3D(Basis(Vector3.UP, PI if i % 2 == 0 else 0.0), pos)
		transforms.append(t)
		instances[i].transform = t
		batch.multimesh.set_instance_transform(i, t)
	cam.position = Vector3(0, 105, 49)
	cam.look_at(Vector3(0, 1, 0))
	var rect := Model.shared_mesh.get_aabb()
	var needed := 0.0
	for t: Transform3D in transforms:
		for e: int in range(8):
			var p := cam.global_transform.affine_inverse() * (t * rect.get_endpoint(e))
			needed = maxf(needed, maxf(absf(p.y) * 2.0, absf(p.x) * 2.0 / aspect))
	cam.size = needed * 1.24

func _on_resize() -> void:
	if instances.size() != N:
		return
	_layout()
	if running:
		_begin()

func _ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := Control.new()
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := VBoxContainer.new()
	ui.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 8
	top.offset_right = -8
	top.offset_top = 8
	label.add_theme_font_size_override("font_size", 17)
	top.add_child(label)
	var bottom := VBoxContainer.new()
	ui.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -100
	bottom.offset_bottom = -8
	bottom.offset_left = 8
	bottom.offset_right = -8
	status.add_theme_font_size_override("font_size", 15)
	bottom.add_child(status)
	var bar := HBoxContainer.new()
	bottom.add_child(bar)
	button.text = "TXT kaydet"
	button.disabled = true
	bar.add_child(button)
	button.pressed.connect(_export)
	var restart := Button.new()
	restart.text = "Tekrar test"
	bar.add_child(restart)
	restart.pressed.connect(_begin)
	save_dialog.access = FileDialog.ACCESS_FILESYSTEM
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	save_dialog.use_native_dialog = true
	save_dialog.filters = PackedStringArray(["*.txt ; Text ; text/plain"])
	save_dialog.current_file = "TAMU-C03-performance.txt"
	add_child(save_dialog)
	save_dialog.file_selected.connect(_save_to)
	save_dialog.canceled.connect(func() -> void: dialog_open = false)

func _begin() -> void:
	if dialog_open:
		return
	lines.clear()
	var size := get_viewport().get_visible_rect().size
	lines.append("TAMU C03 100 shared static meshes; 843000 model triangles; no animation/AI/terrain; shadows off; 60 FPS cap")
	lines.append("date=%s device=%s os=%s gpu=%s renderer=%s viewport=%s window=%s" % [Time.get_datetime_string_from_system(), OS.get_model_name(), OS.get_name(), RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method(), str(size), str(DisplayServer.window_get_size())])
	lines.append("mode,elapsed_s,fps,mean_frame_ms,p95_frame_ms,p99_frame_ms,max_frame_ms,process_ms,physics_ms,draw_calls,objects,primitives,static_mem_bytes,video_mem_bytes,texture_mem_bytes,buffer_mem_bytes")
	button.disabled = true
	status.text = "Isinma dahil iki mod: 66 saniye"
	complete = false
	mode = 0
	_start_mode()

func _start_mode() -> void:
	group.visible = mode == 0
	batch.visible = mode == 1
	frame_ms.clear()
	started = Time.get_ticks_usec()
	previous = started
	next_sample = started + int((WARMUP + 1.0) * 1000000)
	running = true

func _mode_name() -> String:
	return "individual" if mode == 0 else "multimesh"

func _stats(a: PackedFloat64Array) -> Array[float]:
	if a.is_empty():
		return [0.0, 0.0, 0.0, 0.0]
	var sorted := a.duplicate()
	sorted.sort()
	var total := 0.0
	for v: float in sorted:
		total += v
	var n := sorted.size()
	return [total / n, sorted[clampi(ceili(n * 0.95) - 1, 0, n-1)], sorted[clampi(ceili(n * 0.99) - 1, 0, n-1)], sorted[n-1]]

func _sample(elapsed: float, samples: PackedFloat64Array) -> void:
	var a := _stats(samples)
	var fps := 1000.0 / maxf(a[0], 0.001)
	lines.append("%s,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%d,%d,%d,%d,%d,%d" % [
		_mode_name(), elapsed, fps, a[0], a[1], a[2], a[3],
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))])
	label.text = "100 Taskabuk | %s\nFPS %.1f | p95 %.1f ms | %.0f/30 s" % [_mode_name(), fps, a[1], elapsed]

func _process(_delta: float) -> void:
	if not running:
		return
	var now := Time.get_ticks_usec()
	var elapsed := float(now - started) / 1000000.0
	var ms := float(now - previous) / 1000.0
	previous = now
	if elapsed < WARMUP:
		label.text = "100 Taskabuk | %s | Isinma" % _mode_name()
		return
	frame_ms.append(ms)
	if now >= next_sample:
		_sample(elapsed - WARMUP, frame_ms)
		next_sample = now + 1000000
	if elapsed >= WARMUP + DURATION:
		_sample(elapsed - WARMUP, frame_ms)
		var s := _stats(frame_ms)
		lines.append("SUMMARY %s frames=%d avg_fps=%.3f mean_ms=%.3f p95_ms=%.3f p99_ms=%.3f max_ms=%.3f" % [_mode_name(), frame_ms.size(), 1000.0 / maxf(s[0], 0.001), s[0], s[1], s[2], s[3]])
		if mode == 0:
			mode = 1
			_start_mode()
		else:
			running = false
			complete = true
			report = "\n".join(lines) + "\n"
			button.disabled = false
			status.text = "Test tamam. TXT kaydet > Downloads."
			_write("user://TAMU-C03-performance.txt")

func _write(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(report)
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	return ok

func _export() -> void:
	if not complete or dialog_open:
		return
	dialog_open = true
	save_dialog.current_file = "TAMU-C03-performance.txt"
	save_dialog.popup_centered_ratio(0.85)

func _save_to(path: String) -> void:
	dialog_open = false
	status.text = "TXT kaydedildi." if _write(path) else "Kaydetme hatasi; user:// yedegi mevcut."

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and running:
		running = false
		status.text = "Test durdu. Tekrar test ile baslatin."

func _check_scene() -> void:
	var ok := instances.size() == N and batch.multimesh.instance_count == N
	ok = ok and Model.shared_mesh.surface_get_array_index_len(0) == TRIANGLES * 3
	for i: int in range(N):
		ok = ok and instances[i].mesh == Model.shared_mesh and transforms[i].is_equal_approx(batch.multimesh.get_instance_transform(i))
		var box := Model.shared_mesh.get_aabb()
		for k: int in range(8):
			var p := cam.unproject_position(transforms[i] * box.get_endpoint(k))
			ok = ok and get_viewport().get_visible_rect().has_point(p)
	if not ok:
		push_error("FAIL: C03 100 mesh layout")
		get_tree().quit(1)
		return
	mode = 1
	_start_mode()
	await get_tree().process_frame
	ok = batch.visible and not group.visible
	var png := get_viewport().get_texture().get_image()
	if png != null and not png.is_empty():
		png.save_png("user://c03-100.png")
	report = "C03 smoke\n"
	ok = ok and _write("user://c03-smoke.txt")
	ok = ok and FileAccess.get_file_as_string("user://c03-smoke.txt") == report
	if ok:
		print("C03_BENCHMARK_SMOKE_OK instances=100 triangles=843000")
		get_tree().quit(0)
	else:
		push_error("FAIL: C03 benchmark mode or log")
		get_tree().quit(1)
