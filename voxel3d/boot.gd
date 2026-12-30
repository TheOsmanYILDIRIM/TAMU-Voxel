extends Node
# No game preloads here: the first loading frame can render independently.
var game: Node
var layer: CanvasLayer
var phase: Label
var elapsed: Label
var progress: ProgressBar
var started: int
var finished := false
var failed := false
var delayed := false

func _ready() -> void:
	started=Time.get_ticks_msec()
	layer=CanvasLayer.new()
	layer.layer=100
	add_child(layer)
	var background:=ColorRect.new()
	background.color=Color("#131b17")
	layer.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin:=MarginContainer.new()
	background.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,32)
	var center:=CenterContainer.new()
	margin.add_child(center)
	var box:=VBoxContainer.new()
	center.add_child(box)
	box.add_theme_constant_override("separation",18)
	box.custom_minimum_size.x=minf(400.0,get_viewport().get_visible_rect().size.x-64.0)
	var title:=Label.new()
	title.text="T A M U"
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size",36)
	title.add_theme_color_override("font_color",Color("#ded5ae"))
	box.add_child(title)
	var subtitle:=Label.new()
	subtitle.text="Fısıltı Ormanı"
	subtitle.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size",20)
	subtitle.add_theme_color_override("font_color",Color("#91a995"))
	box.add_child(subtitle)
	phase=Label.new()
	phase.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	phase.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	phase.add_theme_font_size_override("font_size",19)
	box.add_child(phase)
	progress=ProgressBar.new()
	progress.max_value=3.0
	progress.show_percentage=false
	progress.custom_minimum_size.y=12
	box.add_child(progress)
	elapsed=Label.new()
	elapsed.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	elapsed.add_theme_color_override("font_color",Color("#91a995"))
	box.add_child(elapsed)
	stage(0,"Oyun kaynakları yükleniyor…")
	# Two process frames leave a real frame for the loading UI before scene I/O.
	await get_tree().process_frame
	await get_tree().process_frame
	var scene:=load("res://voxel3d/main.tscn") as PackedScene
	if scene==null:
		fail("Oyun kaynakları açılamadı.")
		return
	stage(1,"Dünya ve karakter hazırlanıyor…")
	await get_tree().process_frame
	await get_tree().process_frame
	game=scene.instantiate()
	game.set("paused_game",true)
	game.set("startup_async",true)
	add_child(game)
	while is_instance_valid(game) and bool(game.get("startup_in_progress")):
		var runtime: Node=game.get("terrain_runtime")
		var stats: Dictionary=runtime.call("statistics")
		var bake: Dictionary=stats.get("prebake",{})
		var total:=int(bake.get("total",0))
		var done:=int(bake.get("done",0))
		if total>0:
			progress.value=1.0+0.8*float(done)/float(total)
			phase.text="Arazi hazırlanıyor: %d / %d sektör" % [done,total]
		if String(game.get("startup_phase"))=="center": phase.text="Başlangıç sektörü hazırlanıyor…"
		if not delayed and Time.get_ticks_msec()-started>120000:
			delayed=true
			push_warning("TAMU_BOOT_DELAYED")
		await get_tree().process_frame
	if not is_instance_valid(game): return
	if not String(game.get("startup_error")).is_empty():
		fail(String(game.get("startup_error")))
		return
	if not bool(game.get("ready_world")):
		fail("Dünya başlatılamadı.")
		return
	stage(2,"Arazi ve görseller hazırlanıyor…")
	while is_instance_valid(game):
		var world: Node=game.get("world")
		var player: Node3D=game.get("player")
		var terrain_ready:=false
		if is_instance_valid(world) and is_instance_valid(player):
			var v: Vector3=world.to_local(player.global_position)
			var area:=AABB(Vector3(v.x-10.0,maxf(0.0,v.y-1.6),v.z-10.0),Vector3(20,3.2,20))
			terrain_ready=bool(world.call("terrain_ready",area,true))
		if terrain_ready and bool(game.get("tree_bake_finished")):
			stage(3,"Dünya hazır.")
			await get_tree().process_frame
			await get_tree().process_frame
			game.set("paused_game",false)
			finished=true
			layer.queue_free()
			set_process(false)
			print("TAMU_BOOT_READY")
			return
		if not delayed and Time.get_ticks_msec()-started>120000:
			delayed=true
			stage(2,"Yükleme gecikti. Arazi ve görseller bekleniyor…")
			push_warning("TAMU_BOOT_DELAYED")
		await get_tree().process_frame

func stage(value: int, label: String) -> void:
	progress.value=float(value)
	phase.text=label
	print("TAMU_BOOT_STAGE ",value," ",label)

func fail(reason: String) -> void:
	failed=true
	phase.text=reason+" Uygulamayı yeniden aç veya logu incele."
	push_error("TAMU_BOOT_FAILED "+reason)

func _process(_delta: float) -> void:
	if is_instance_valid(elapsed):
		elapsed.text="%d sn · %s" % [int((Time.get_ticks_msec()-started)/1000), "Hata" if failed else "Yükleniyor"]
