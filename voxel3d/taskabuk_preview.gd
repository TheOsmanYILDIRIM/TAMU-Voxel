extends Control
## Actual native C03 mesh in a private viewport. No actor, AI, save or world state.
signal dismissed
const Model = preload("res://voxel3d/taskabuk_model.gd")
var viewport: SubViewport
var model: MeshInstance3D
var camera: Camera3D
var yaw := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color("#18241f")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margins := MarginContainer.new()
	margins.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 12)
	add_child(margins)
	var stack := VBoxContainer.new()
	margins.add_child(stack)
	var title := Label.new()
	title.text = "Taşkabuk — onaylı model"
	title.add_theme_font_size_override("font_size", 24)
	stack.add_child(title)
	var info := Label.new()
	info.text = "2.200 üçgen · 512² albedo · statik önizleme"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(info)
	var host := SubViewportContainer.new()
	host.custom_minimum_size = Vector2(0, 220)
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.stretch = true
	stack.add_child(host)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(480, 340)
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	host.add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#34473b")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#e0dfca")
	env.environment.ambient_light_energy = 0.65
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -40, 0)
	sun.light_color = Color("#fff0d5")
	sun.light_energy = 1.0
	stage.add_child(sun)
	model = Model.instantiate_model()
	if model != null:
		stage.add_child(model)
		model.rotation.y = yaw
	else:
		info.text = "Taşkabuk model yükleme hatası."
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.position = Vector3(6, 7, 8)
	camera.look_at(Vector3(0, 1.1, 0))
	camera.current = true
	host.resized.connect(_fit_camera)
	_fit_camera()
	var row := HBoxContainer.new()
	stack.add_child(row)
	_action(row, "↶", func(): _rotate(-PI / 4.0))
	_action(row, "↷", func(): _rotate(PI / 4.0))
	_action(stack, "Kapat", func(): dismissed.emit())

func _action(parent: Control, caption: String, action: Callable) -> void:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size = Vector2(48, 52)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)

func _rotate(amount: float) -> void:
	yaw += amount
	if is_instance_valid(model):
		model.rotation.y = yaw
	_fit_camera()

func _fit_camera() -> void:
	if not is_instance_valid(camera) or not is_instance_valid(model):
		return
	var aspect := maxf(float(viewport.size.x) / maxf(float(viewport.size.y), 1.0), 0.1)
	var box := model.mesh.get_aabb()
	var needed := 0.0
	for i: int in range(8):
		var pt := camera.global_transform.affine_inverse() * (model.transform * box.get_endpoint(i))
		needed = maxf(needed, maxf(absf(pt.y) * 2.0, absf(pt.x) * 2.0 / aspect))
	camera.size = needed * 1.18
