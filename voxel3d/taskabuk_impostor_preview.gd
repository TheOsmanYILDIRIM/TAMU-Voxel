extends Control
signal dismissed
const Visual = preload("res://voxel3d/taskabuk.gd")
const Impostor = preload("res://voxel3d/taskabuk_impostor.gd")
var left: Visual
var right: Visual
var camera: Camera3D
var status: Label
var timer := 0.0
var clip := "walk"
var yaw := 0.0
var ready_for_preview := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color=Color("#18241f")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var stack := VBoxContainer.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stack)
	var title := Label.new()
	title.text="Taşkabuk | 3D (sol) / Impostor (sağ)"
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)
	var host := SubViewportContainer.new()
	host.stretch=true
	host.size_flags_vertical=Control.SIZE_EXPAND_FILL
	host.custom_minimum_size=Vector2(0,240)
	stack.add_child(host)
	var view := SubViewport.new()
	view.own_world_3d=true
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	host.add_child(view)
	var stage := Node3D.new()
	view.add_child(stage)
	var world_env := WorldEnvironment.new()
	world_env.environment=Environment.new()
	world_env.environment.background_mode=Environment.BG_COLOR
	world_env.environment.background_color=Color("#536044")
	world_env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	world_env.environment.ambient_light_color=Color("#e0dfca")
	world_env.environment.ambient_light_energy=0.62
	stage.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	stage.add_child(sun)
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=20.0
	stage.add_child(camera)
	camera.position=Vector3(0,0.5,0)+Impostor.VIEW_OFFSET
	camera.look_at(Vector3(0,0.5,0))
	camera.current=true
	var axis := camera.global_basis.x
	left=Visual.new()
	left.impostor_mode=0
	left.position=-axis*2.65
	stage.add_child(left)
	right=Visual.new()
	right.impostor_mode=1
	right.position=axis*2.65
	stage.add_child(right)
	var floor_node := MeshInstance3D.new()
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size=Vector2(30,30)
	floor_node.mesh=floor_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color=Color("#59694b")
	mat.roughness=1.0
	floor_node.material_override=mat
	floor_node.position.y=-0.02
	stage.add_child(floor_node)
	status=Label.new()
	status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(status)
	var selection := OptionButton.new()
	for key: String in Visual.CLIPS: selection.add_item(key)
	selection.select(1)
	selection.item_selected.connect(func(index: int):
		clip=Visual.CLIPS[index]
		timer=0.0)
	stack.add_child(selection)
	var row := HBoxContainer.new()
	stack.add_child(row)
	_button(row,"↶ 22,5°",func(): yaw-=TAU/16.0)
	_button(row,"↷ 22,5°",func(): yaw+=TAU/16.0)
	_button(row,"20 / 14 m",func(): camera.size=14.0 if camera.size==20.0 else 20.0)
	var trial := CheckButton.new()
	trial.text="Oyunda deneysel impostor (oturum)"
	trial.button_pressed=Impostor.live_enabled
	trial.disabled=not Impostor.available()
	trial.toggled.connect(func(on: bool): Impostor.live_enabled=on)
	stack.add_child(trial)
	_button(stack,"Kapat",func(): dismissed.emit())
	ready_for_preview=Visual.load_source()
	if not ready_for_preview: status.text="C03 kaynak yükleme hatası"

func _button(parent: Control,caption: String,callback: Callable) -> void:
	var b := Button.new()
	b.text=caption
	b.custom_minimum_size=Vector2(0,45)
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	b.pressed.connect(callback)
	parent.add_child(b)

func _process(dt: float) -> void:
	if not ready_for_preview: return
	timer+=dt
	var meta: Dictionary=Visual.data["clips"][clip]
	if not bool(meta["loop"]) and timer>float(meta["duration"])+0.7: timer=0.0
	left.rotation.y=yaw
	right.rotation.y=yaw
	left.seek(clip,timer)
	right.seek(clip,timer)
	var shown: bool=is_instance_valid(right.impostor) and right.impostor.visible
	status.text="Oyun açısı | %s | %s" % [clip,"2 üçgen / 16 yön" if shown else "Sağ: gerçek mesh (atlas yok veya basamak)"]
