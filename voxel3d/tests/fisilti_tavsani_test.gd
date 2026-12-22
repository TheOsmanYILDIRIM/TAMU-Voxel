extends SceneTree
const Visual = preload("res://voxel3d/fisilti_tavsani.gd")
const C = preload("res://voxel3d/mob_config.gd")
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1; push_error("FAIL: "+label)
func floor_at(_at: Vector3) -> float:
	return 0.0
func run() -> void:
	check(Visual.load_source(),"C01 native archive loads")
	if failures>0: print("C01_FAILURES=",failures); quit(1); return
	var animal := Visual.new(); root.add_child(animal)
	check(animal.rig.get_bone_count()==31,"31 original rigid parts")
	var skin := Visual.shared_material.get_shader_parameter("skin_atlas") as Texture2D
	var blink := Visual.shared_material.get_shader_parameter("blink_atlas") as Texture2D
	check(skin != null and skin.get_size()==Vector2(256,256),"256px runtime albedo")
	check(blink != null and blink.get_size()==Vector2(128,1152),"original nine blink frames")
	check(Visual.data["vertices"].size()==4516 and Visual.data["indices"].size()==6774,"approved mesh counts")
	check(Visual.data["frames"]==6117,"all V19 baked samples")
	for name: String in Visual.data["clips"]:
		var c: Dictionary=Visual.data["clips"][name]
		for k: int in range(25):
			var p := Visual.sample(name,float(c["duration"])*float(k)/24.0)
			check(p.size()==31,"clip bone count "+name)
			for tr: Transform3D in p: check(tr.is_finite() and absf(tr.basis.determinant()-1.0)<0.001,"finite rigid pose "+name)
			for leg: Dictionary in Visual.data["legs"]:
				var ids: Array=leg["bones"]; var b := Visual.vec(leg["b"]); var foot := Visual.vec(leg["paw"])
				check((p[int(ids[0])]*b).distance_to(p[int(ids[1])]*b)<0.001 and (p[int(ids[1])]*foot).distance_to(p[int(ids[2])]*foot)<0.001,"continuous rigid joint "+name)
	for gait: String in Visual.GAITS:
		var c: Dictionary=Visual.data["clips"][gait]
		check(is_equal_approx(float(c["speed"]),float(C.C01_SPEEDS[gait])),"game speed matches approved bank "+gait)
		for mode: String in Visual.TERRAIN_CLIPS:
			for k: int in range(49):
				var z := -1.2+2.4*float(k)/48.0
				animal.terrain_pose(mode,Vector3(0,0,z),Vector3.ZERO,0.0,floor_at,gait)
				check(animal.pose.size()==31,"terrain sample "+mode+gait)
	animal.reset_motion(Vector3.ZERO,floor_at)
	for i: int in range(60): animal.advance(Vector3(0,0,float(i)*0.36/60.0),1.0/60.0,"walk",floor_at)
	animal.die(); animal.advance(Vector3.ZERO,2.0,"death",floor_at)
	check(animal.dead and animal.death_time>=1.8 and animal.clip=="death","nonlooping corpse pose")
	animal.free()
	print("C01_FAILURES=",failures); quit(0 if failures==0 else 1)
