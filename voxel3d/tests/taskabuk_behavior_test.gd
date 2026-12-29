extends SceneTree
const C = preload("res://voxel3d/mob_config.gd")
const R = preload("res://voxel3d/mob_runtime.gd")
const W = preload("res://voxel3d/world.gd")
const V = preload("res://voxel3d/vegetation.gd")
const P = preload("res://voxel3d/taskabuk_population.gd")
const Visual = preload("res://voxel3d/taskabuk.gd")
class FlatWorld extends W:
	func voxel_height(_p: Vector2i) -> int: return 8
	func wet_voxel(_p: Vector2i) -> bool: return false
	func lava_voxel(_p: Vector2i) -> bool: return false
	func can_travel(p: Vector2i,q: Vector2i) -> bool:
		return inside(p) and inside(q) and maxi(absi(p.x-q.x),absi(p.y-q.y))==1
class TrialProvider extends P:
	func food_at(_p: Vector2i) -> bool: return true
var failures := 0
func check(ok: bool,label: String) -> void:
	if ok: print("PASS: "+label)
	else: failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"approved 18-bone archive loaded")
	if Visual.shared_mesh==null: quit(1); return
	check(Visual.shared_mesh.surface_get_array_index_len(0)==2730,"approved V6 replacement geometry loaded")
	check(C.configured_slots("core:taskabuk",{})==1 and C.valid_counts({"core:taskabuk":1},"surface") and C.valid_counts({"core:taskabuk":0},"surface"),"normal population enabled; prior explicit opt-out save valid")
	var w := FlatWorld.new(); root.add_child(w)
	w.objects_root=Node3D.new(); w.add_child(w.objects_root)
	w.player_cell=Vector2i(-20,0)
	var provider := TrialProvider.new(); w.add_child(provider)
	provider.world=w; provider.removed={}
	var id := C.instance_id("core:taskabuk",0)
	provider.spawn(id,Vector2i.ZERO)
	check(provider.animals.has(id),"actual C03 provider creates native actor")
	if not provider.animals.has(id): quit(1); return
	var a: Dictionary=provider.animals[id]
	var body: Node3D=a["body"]; var visual: Variant=a["visual"]
	check(visual.skeleton.get_bone_count()==18 and visual.model.mesh==Visual.shared_mesh,"actual rig and shared mesh")
	# Compare real Godot skinning against independently evaluated approved Blender vertices.
	var fixture: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://voxel3d/tests/c03_v6_pose_fixture.json"))
	var arrays: Array=Visual.shared_mesh.surface_get_arrays(0)
	var verts: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array=arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array=arrays[Mesh.ARRAY_WEIGHTS]
	var rig: Skeleton3D=visual.skeleton
	var max_pose_error := 0.0
	visual.impostor_mode=0
	check(fixture["samples"].size()==24 and fixture["indices"].size()==64,"independent C03 V6 source fixture")
	for sample: Dictionary in fixture["samples"]:
		visual.seek(str(sample["clip"]),float(sample["t"]))
		rig.force_update_all_bone_transforms()
		for i: int in range(fixture["indices"].size()):
			var index := int(fixture["indices"][i])
			var actual := Vector3.ZERO
			for j: int in range(4):
				var bone := joints[index*4+j]
				actual+=(rig.get_bone_global_pose(bone)*Visual.shared_skin.get_bind_pose(bone)*verts[index])*weights[index*4+j]
			var a_point: Array=sample["points"][i]
			var wanted := Vector3(float(a_point[0]),float(a_point[1]),float(a_point[2]))
			max_pose_error=maxf(max_pose_error,actual.distance_to(wanted))
	check(max_pose_error<0.0001,"Godot skin parity with accepted V6 Blender model")
	print("C03_V6_SOURCE_VERTEX_ERROR_M=",max_pose_error)
	visual.impostor_mode=-1
	visual.seek("idle",0.0)
	# Keep the previous ecological speed ordering; no change to other species.
	check(C.DEER_ESCAPE_ADULT>C.C05_RUN and C.DEER_ESCAPE_TIRED>C.C05_RUN and C.C05_RUN>C.C01_SPEEDS["flee"] and C.C01_SPEEDS["flee"]>C.KABUK_SPEEDS["charge"] and C.KABUK_SPEEDS["charge"]>C.C03_RUN,"species escape and pursuit speed hierarchy")
	check(C.C03_WALK<C.KABUK_SPEEDS["walk"] and C.C03_TURN<C.KABUK_TURN and C.C03_FLEE_ACCEL<C.KABUK_ACCEL,"heavy C03 acceleration and turn profile")
	var start: Vector3=body.position
	var far_probe := start+Vector3(30,0,0)
	a["target"]=a["cell"]+Vector2i(0,1)
	provider.change(a,"wander","trot")
	check(a["clip"]=="walk" and is_equal_approx(provider.gait_speed(a,"trot"),C.C03_WALK),"C03 trot request uses actual walk clip")
	provider.tick(0.1,far_probe)
	check(absf(float(a["speed"])-C.C03_ACCEL*0.1)<0.0001 and absf(body.position.distance_to(start)-C.C03_ACCEL*0.01)<0.0001,"actual world walk acceleration")
	body.position=start; a["previous"]=start; a["speed"]=0.0; a["decision"]=0.0
	provider.change(a,"flee","run")
	provider.tick(0.1,far_probe)
	check(absf(float(a["speed"])-C.C03_FLEE_ACCEL*0.1)<0.0001 and absf(body.position.distance_to(start)-C.C03_FLEE_ACCEL*0.01)<0.0001,"actual world flee acceleration")
	body.position=start; a["previous"]=start; a["target"]=a["cell"]; a["speed"]=0.0; a["decision"]=0.0
	provider.change(a,"idle","idle")
	# Moving one authored stride advances exactly one source cycle,
	# independent of the new world speed. No scaling the approved geometry.
	visual.seek("walk",0.0); visual.reset_motion(start,Callable(w,"surface_y_at"))
	visual.advance(start+Vector3(0,0,0.57),0.57/C.C03_WALK,"walk",Callable(w,"surface_y_at"))
	check(absf(float(visual.elapsed)-1.65)<0.0001,"walk distance-keyed source cycle preserved")
	visual.seek("run",0.0); visual.reset_motion(start,Callable(w,"surface_y_at"))
	visual.advance(start+Vector3(0,0,0.88),0.88/C.C03_RUN,"run",Callable(w,"surface_y_at"))
	check(absf(float(visual.elapsed)-1.05)<0.0001,"run distance-keyed source cycle preserved")
	visual.seek("idle",0.0); visual.reset_motion(start,Callable(w,"surface_y_at"))
	var runtime := R.new(); provider.runtime=runtime
	runtime.register_source(provider.animals,"herbivore","prey",true,Callable(provider,"mob_tick"),Callable(provider,"render"),Callable(),Callable(),provider.mob_species(),provider,provider.mob_group())
	runtime.begin_step(0.0,body.position)
	a["hunger"]=0.0; a["thirst"]=0.0
	var player := body.position+Vector3(0,0,2.5)
	var far := body.position+Vector3(30,0,0)
	provider.decide(id,a,provider.nearest_danger(body,player,{}))
	check(a["state"]!="attack" and a["state"]!="flee","passive approach does not provoke attack")
	a["target"]=a["cell"]; a["time"]=0.0; provider.change(a,"idle","idle")
	visual.heading=0.0; visual.rotation.y=0.0
	var plants := V.new(); w.add_child(plants); w.vegetation=plants
	var mouth := provider.mouth_at(a,0.0)
	var key := Vector2i(floori(mouth.x/V.STEP),floori(mouth.z/V.STEP))
	var region := Vector2i.ZERO
	var cards := plants.make_batch(V.card_mesh(1),1,true)
	var shadow := plants.make_batch(PlaneMesh.new(),1,false)
	var tr := Transform3D(Basis.IDENTITY,mouth)
	cards.multimesh.set_instance_transform(0,tr); shadow.multimesh.set_instance_transform(0,tr)
	plants.records[key]={"family":0,"transform":tr,"region":region,"slot":0}
	plants.batches[region]={"cards":cards,"shadows":shadow,"keys":[key]}
	a["hunger"]=0.8; a["thirst"]=0.1
	provider.decide(id,a,far)
	check(a["state"]=="graze","actual nearby grass selected for feeding")
	a["time"]=1.84; provider.advance_needs(a,0.01)
	check(not plants.grazed.has(key),"no premature pluck")
	a["time"]=1.86; provider.advance_needs(a,0.02)
	check(plants.grazed.has(key) and plants.forage_key(mouth)==null,"grass removed at pluck and cannot be reused")
	var hunger: float=a["hunger"]
	a["time"]=3.61; provider.advance_needs(a,0.02)
	check(float(a["hunger"])<hunger-0.39,"nutrition at consume event")
	hunger=a["hunger"]; a["time"]=3.63; provider.advance_needs(a,0.02)
	check(float(a["hunger"])>=hunger,"no duplicate nutrition")
	plants.elapsed=V.REGROW_SECONDS+1.0; plants.regrow_grass()
	check(plants.forage_key(mouth)==key,"temporary forage regrows")
	var before: float=a["health"]
	provider.hurt(id,10.0,player,"player")
	check(absf(float(a["health"])-(before-7.0))<0.01,"front damage proxy, no parallel HP")
	check(a["attacker_id"]=="player","exact damage source recorded")
	a["target"]=a["cell"]
	provider.decide(id,a,player)
	check(a["state"]=="attack","actual injury triggers defense")
	a["time"]=C.C03_STRIKE_TIME-0.01; a["decision"]=0.0
	runtime.begin_step(0.02,body.position)
	var damage := provider.mob_tick(0.02,player,100.0,{},Callable())
	check(damage==C.C03_STRIKE,"attack event hits exactly once")
	damage=provider.mob_tick(0.02,player,100.0,{},Callable())
	check(damage==0.0,"no repeated strike")
	# An unknown-source injury can cause caution, but cannot assign a bystander as attacker.
	provider.hurt(id,1.0,player)
	a["time"]=C.C03_ATTACK_DURATION; a["decision"]=0.0
	provider.decide(id,a,player)
	check(a["state"]=="defend" and a["attacker_id"]=="","unknown attacker cannot select a bystander")
	a["health"]=40.0; provider.hurt(id,1.0,player,"player")
	check(a["state"]=="flee","severely wounded animal retreats")
	var record := provider.capture_live_record(id)
	check(C.valid_live_record(id,JSON.parse_string(JSON.stringify(record)),"surface",{"core:taskabuk":1}),"existing grazer save roundtrip")
	provider.hurt(id,10000.0,player,"player")
	check(a["health"]==0.0 and provider.carcasses[id]["portions"]==6 and provider.removed.has(id),"shared death and corpse authority")
	visual.advance(body.position,3.3,"death",Callable(w,"surface_y_at"))
	check(visual.death_time>=3.19 and visual.clip=="death","full approved prone death held")
	w.free()
	print("C03_BEHAVIOR_FAILURES="+str(failures))
	quit(0 if failures==0 else 1)
