extends SceneTree
const C = preload("res://voxel3d/mob_config.gd")
const Hunting = preload("res://voxel3d/hunting.gd")
const Visual = preload("res://voxel3d/kirikdis_visual.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok: failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"native source")
	if failures>0: quit(1); return
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false)
	game.paused_game=false
	await process_frame
	var hunt: Hunting=game.hunting
	check(is_instance_valid(hunt) and hunt.hunters.has(Hunting.C05_ID) and hunt.hunters.has(Hunting.KIRIKDIS_ID),"both independent live hunters")
	if failures>0: quit(1); return
	var a: Dictionary=hunt.hunters[Hunting.KIRIKDIS_ID]
	var body: Node3D=a["body"]
	var v := a["visual"] as Visual
	check(body.get_meta("species_id")==&"core:kirikdis" and v!=null and v.model!=null,"species and native model")
	if failures>0: quit(1); return
	check(v.skeleton.get_bone_count()==38 and v.model.mesh.surface_get_array_index_len(0)==2745 and v.model.mesh.surface_get_array_len(0)==1577 and Visual.shared_material.albedo_texture.get_size()==Vector2(512,512),"38 bones, 915 triangles, 1577 vertices, 512 albedo")
	check(Visual.shared_material.normal_enabled and Visual.shared_material.normal_texture!=null and Visual.shared_material.normal_texture.get_size()==Vector2(512,512) and v.model.mesh.surface_get_arrays(0)[Mesh.ARRAY_TANGENT].size()==1577*4,"512 normal map and MikkTSpace tangents")
	var last := body.position
	var moved := 0.0
	var clips := {}
	for frame: int in range(1200):
		game._physics_process(1.0/60.0); game.render_motion(1.0/60.0,1.0)
		moved+=body.position.distance_to(last); last=body.position
		clips[v.clip]=true
	check(moved>0.5 and (clips.has("walk") or clips.has("run")),"live movement and animation")
	check(not a.has("terrain_motion"),"unapproved step profile disabled")
	check(hunt.hurt(Hunting.KIRIKDIS_ID,10000.0,body.position),"kill via shared authority")
	for frame: int in range(200):
		game._physics_process(1.0/60.0); game.render_motion(1.0/60.0,1.0)
	check(hunt.carcasses.has(Hunting.KIRIKDIS_ID) and v.clip=="death","own corpse and death clip")
	check(hunt.hunters.has(Hunting.C05_ID),"C05 preserved")
	# A consumed corpse can remain in the provider dictionary after its
	# scene nodes are freed. The render callbacks must safely skip it.
	body.free()
	await process_frame
	hunt.render_catalog(1.0/60.0,1.0,false)
	check(not is_instance_valid(a.get("body")),"freed remains fixture")
	print("KIRIKDIS_GAMEPLAY_FAILURES=",failures)
	game.queue_free(); await process_frame
	quit(0 if failures==0 else 1)
