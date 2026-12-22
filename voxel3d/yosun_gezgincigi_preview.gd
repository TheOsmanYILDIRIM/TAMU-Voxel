extends Control
## Actual C04 native skin in a private, animated game preview. No wildlife spawn.
signal dismissed
const Visual = preload("res://voxel3d/yosun_gezgincigi.gd")
const C = preload("res://voxel3d/mob_config.gd")
const LABELS := ["Bekleme", "Yürüme", "Kaçış", "Beslenme", "Su içme", "Savunma V2", "Darbe", "Ölüm"]
var viewport: SubViewport
var animal: Visual
var camera: Camera3D
var selector: OptionButton
var yaw := 0.0
var playing := true

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color("#18241f")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margins := MarginContainer.new()
	margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left","right","top","bottom"]:
		margins.add_theme_constant_override("margin_"+side,12)
	add_child(margins)
	var stack := VBoxContainer.new(); margins.add_child(stack)
	var title := Label.new(); title.text="Yosun Gezginciği — animasyonlar"
	title.add_theme_font_size_override("font_size",22); stack.add_child(title)
	var info := Label.new(); info.text="3.276 üçgen · 256² albedo · 8 klip\nBoyut adayı: 1,09 m × 0,61 m · 0,74 m yükseklik"
	stack.add_child(info)
	var host := SubViewportContainer.new(); host.custom_minimum_size=Vector2(0,220)
	host.size_flags_vertical=Control.SIZE_EXPAND_FILL; host.stretch=true; stack.add_child(host)
	viewport=SubViewport.new(); viewport.own_world_3d=true; viewport.size=Vector2i(480,340)
	viewport.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE; host.add_child(viewport)
	var stage := Node3D.new(); viewport.add_child(stage)
	var env := WorldEnvironment.new(); env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR; env.environment.background_color=Color("#34473b")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.65; stage.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees=Vector3(-48,-40,0); sun.light_color=Color("#fff0d5"); sun.light_energy=1.0; stage.add_child(sun)
	animal=Visual.new(); stage.add_child(animal)
	if animal.model==null: info.text="Yosun Gezginciği model yükleme hatası."
	camera=Camera3D.new(); camera.projection=Camera3D.PROJECTION_ORTHOGONAL; stage.add_child(camera)
	camera.position=Vector3(4,3,-3); camera.look_at(Vector3(0,0.86*C.C04_MODEL_SCALE,0)); camera.current=true
	host.resized.connect(_fit_camera); _fit_camera()
	selector=OptionButton.new(); selector.custom_minimum_size=Vector2(0,52); stack.add_child(selector)
	for caption: String in LABELS: selector.add_item(caption)
	selector.item_selected.connect(_select)
	var row := HBoxContainer.new(); stack.add_child(row)
	_action(row,"↶",func(): _rotate(-PI/4.0))
	_action(row,"↷",func(): _rotate(PI/4.0))
	_action(row,"Baştan",func(): _select(selector.selected))
	_action(row,"Oynat/Dur",func(): playing=not playing)
	_action(stack,"Kapat",func(): dismissed.emit())

func _action(parent: Control,caption: String,action: Callable) -> void:
	var b := Button.new(); b.text=caption; b.custom_minimum_size=Vector2(48,52)
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL; b.focus_mode=Control.FOCUS_NONE
	b.pressed.connect(action); parent.add_child(b)

func _select(index: int) -> void:
	if index>=0 and index<Visual.CLIPS.size():
		animal.seek(Visual.CLIPS[index],0.0); playing=true

func _process(delta: float) -> void:
	if playing and is_instance_valid(animal): animal.advance_preview(delta)

func _rotate(amount: float) -> void:
	yaw+=amount
	if is_instance_valid(animal): animal.rotation.y=yaw
	_fit_camera()

func _fit_camera() -> void:
	if not is_instance_valid(camera) or not is_instance_valid(animal) or animal.model==null: return
	var aspect := maxf(float(viewport.size.x)/maxf(float(viewport.size.y),1.0),0.1)
	var box: AABB = Visual.shared_mesh.custom_aabb
	var needed := 0.0
	for i: int in range(8):
		var pt := camera.global_transform.affine_inverse()*(animal.transform*box.get_endpoint(i))
		needed=maxf(needed,maxf(absf(pt.y)*2.0,absf(pt.x)*2.0/aspect))
	camera.size=needed*1.18
