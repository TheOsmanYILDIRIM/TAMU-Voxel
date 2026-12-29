extends SceneTree
# Unlike standalone --check-only, this runs with actual project autoloads.
func _initialize() -> void:
	call_deferred("verify")

func verify() -> void:
	if root.get_node_or_null("SaveManager")==null:
		push_error("SaveManager autoload missing")
		quit(1)
		return
	for name: String in ["boot","game","world","terrain","a2_terrain_sampler","tamu3d_runtime","tamu3d_page","tamu3d_surface_backend","tamu3d_cave_backend"]:
		var script:=load("res://voxel3d/"+name+".gd") as Script
		if script==null or not script.can_instantiate():
			push_error("Runtime script cannot instantiate: "+name)
			quit(1)
			return
	for name: String in ["boot","main"]:
		var scene:=load("res://voxel3d/"+name+".tscn") as PackedScene
		if scene==null or not scene.can_instantiate():
			push_error("Runtime scene cannot instantiate: "+name)
			quit(1)
			return
	print("TAMU3D_RUNTIME_GRAPH_OK")
	quit(0)
