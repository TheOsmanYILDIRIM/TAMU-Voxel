extends SceneTree
# Isolated actual Godot asset loader/preview. No game/world/save mutation.
const ASSET := "res://voxel3d/data/northern_forest/northern_tree_preview.glb"
const MANIFEST := "res://voxel3d/data/northern_forest/manifest.json"
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var out := OS.get_environment("A3_TREE_EVIDENCE")
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	var resource := load(ASSET) as PackedScene
	if resource == null or info.is_empty():
		push_error("A3 missing asset/manifest")
		quit(1)
		return
	var models: Node3D = resource.instantiate()
	var stage := Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#414a40")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_energy=0.82
	sun.shadow_enabled=true
	stage.add_child(sun)
	var floor_node := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size=Vector2(60,60)
	floor_node.mesh=plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color=Color("#646d4e")
	floor_node.material_override=mat
	floor_node.position.y=-0.02
	stage.add_child(floor_node)
	var camera := Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.current=true
	root.size=Vector2i(540,960)
	var species: Array[String]=["oak","pine","birch"]
	for i: int in range(12):
		var key := species[i%3]+"_adult_preview"
		var source := models.find_child(key,true,false) as Node3D
		if source==null:
			push_error("A3 missing model "+key)
			models.free()
			quit(1)
			return
		var tree := source.duplicate() as Node3D
		stage.add_child(tree)
		tree.position=Vector3(float(i%3-1)*4.8,0,float(i/3-1.5)*3.7)
		tree.rotation.y=float(i)*0.83
		if not tree.scale.is_equal_approx(Vector3.ONE):
			push_error("A3 unexpected runtime scale "+key)
			models.free()
			quit(1)
			return
		if tree.find_children("*","MeshInstance3D",true,false).is_empty():
			push_error("A3 missing mesh "+key)
			models.free()
			quit(1)
			return
	models.free()
	camera.position=Vector3(17,17.4,17)
	camera.look_at(Vector3(0,0.5,0))
	for span: int in [14,24]:
		camera.size=float(span)
		for i: int in range(4):
			await RenderingServer.frame_post_draw
		var im := root.get_texture().get_image()
		if im==null or im.is_empty() or im.save_png(out+"/godot_forest_"+str(span)+".png")!=OK:
			quit(1)
			return
	print("A3_NORTHERN_GODOT_OK 12 trees; 3 species; 14m/24m")
	quit(0)
