extends SceneTree
const C = preload("res://voxel3d/mob_config.gd")
const W = preload("res://voxel3d/world.gd")
const V = preload("res://voxel3d/vegetation.gd")
const P = preload("res://voxel3d/yosun_gezgincigi_population.gd")
const Visual = preload("res://voxel3d/yosun_gezgincigi.gd")
class FlatWorld extends W:
	func voxel_height(_p: Vector2i) -> int: return 8
	func wet_voxel(_p: Vector2i) -> bool: return false
	func lava_voxel(_p: Vector2i) -> bool: return false
	func can_travel(p: Vector2i,q: Vector2i) -> bool:
		return inside(p) and inside(q) and maxi(absi(p.x-q.x),absi(p.y-q.y))==1
class TrialProvider extends P:
	var moist := true
	func moist_ground(_p: Vector2i) -> bool: return moist
var failures := 0
func check(ok: bool,label: String) -> void:
	if ok: print("PASS: "+label)
	else: failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"approved C04 native source")
	if failures>0: quit(1); return
	var w := FlatWorld.new(); root.add_child(w)
	w.objects_root=Node3D.new(); w.add_child(w.objects_root); w.player_cell=Vector2i(-20,0)
	var p := TrialProvider.new(); w.add_child(p); p.world=w; p.removed={}
	check(not p.food_at(Vector2i.ZERO),"moist grass without tree is not habitat")
	var tree := Node3D.new(); w.objects_root.add_child(tree); tree.set_meta("kind","tree"); tree.set_meta("cell",Vector2i(4,0)); w.objects["tree_fixture"]=tree; w.occupied[Vector2i(4,0)]="tree_fixture"
	check(p.food_at(Vector2i.ZERO),"moist grass with nearby live tree is habitat")
	p.moist=false; check(not p.food_at(Vector2i.ZERO),"dry forest is not spawn habitat")
	p.moist=true; w.cave=true; check(not p.food_at(Vector2i.ZERO),"caves rejected"); w.cave=false
	check(not C.SPECIES.has("core:yosun_gezgincigi") and C.initial_id("core:yosun_gezgincigi",0).is_empty(),"unapproved terrain gate keeps normal registry closed")
	check(C.C04_CANDIDATE["region"]=="surface" and int(C.C04_CANDIDATE["movement"]["step_lead"])==0,"candidate habitat and flat-only movement profile")
	# Isolated actual visual and provider decision fixture, not an admitted world actor.
	var id := "c04_behavior_fixture"
	var body := StaticBody3D.new(); w.objects_root.add_child(body); body.position=w.center(Vector2i.ZERO)
	body.set_meta("id",id)
	var visual := Visual.new(); body.add_child(visual)
	var a := {"body":body,"visual":visual,"previous":body.position,"cell":Vector2i.ZERO,"target":Vector2i.ZERO,"home":Vector2i.ZERO,"health":C.C04_HEALTH,"hunger":0.0,"thirst":0.0,"energy":1.0,"state":"idle","clip":"idle","time":0.0,"threat_memory":0.0,"decision":0.0,"threat_at":Vector3.ZERO,"speed":0.0}
	p.animals[id]=a
	check(visual.model.mesh==Visual.shared_mesh and visual.skeleton.get_bone_count()==103,"native shared geometry")
	visual.heading=0.0; visual.reset_motion(body.position,Callable(w,"surface_y_at"))
	check((visual.basis*Vector3.RIGHT).normalized().distance_to(Vector3.BACK)<0.0001,"source +X maps to gameplay +Z")
	var player := body.position+Vector3(0,0,1.05*C.C04_MODEL_SCALE)
	check(visual.scale.is_equal_approx(Vector3.ONE*0.5),"uniform candidate size applies to entire rig")
	check(p.pick_size().is_equal_approx(Vector3(0.675,0.74,1.10)) and p.pick_offset().is_equal_approx(Vector3(0,0.37,0.025)),"scaled pick footprint and centre")
	check(is_equal_approx(p.mouth_at(a,0.0).distance_to(body.position),0.395),"scaled actual mouth reach")
	check(p.attack_aligned(a,player) and not p.attack_aligned(a,body.position+Vector3(0,0,1.05)),"new short attack reach; old reach rejected")
	check(is_equal_approx(C.C04_WALK/C.C04_NATIVE_WALK,0.30/(0.20/(0.72*(34.0/30.0)))) and is_equal_approx(C.C04_RUN/C.C04_NATIVE_RUN,0.85/(0.28/(0.66*(20.0/30.0)))),"stride cadence preserved after resize")
	a["hunger"]=0.0; a["thirst"]=0.0
	p.decide(id,a,p.nearest_danger(body,player,{}))
	check(a["state"] not in ["attack","defend","flee"],"passing player not attacked")
	a["target"]=a["cell"]; p.change(a,"idle","idle")
	p.hurt(id,5.0,player,"player")
	check(a["state"]=="hurt" and is_equal_approx(float(a["health"]),C.C04_HEALTH-5.0),"actual hit, no invented armor")
	a["time"]=C.C04_HURT_DURATION+0.01; p.decide(id,a,player)
	check(a["state"]=="attack" and a["clip"]=="defend" and a["strike_target"]=="player","retaliation locks exact attacker")
	a["time"]=C.C04_STRIKE_TIMES[0]-0.01; a["decision"]=0.0
	check(p.mob_tick(0.02,player,100.0,{},Callable())==C.C04_STRIKE,"first closing contact")
	check(p.mob_tick(0.02,player,100.0,{},Callable())==0.0,"first contact not repeated")
	a["time"]=C.C04_STRIKE_TIMES[1]-0.01; a["decision"]=0.0
	check(p.mob_tick(0.02,player,100.0,{},Callable())==C.C04_STRIKE,"second closing contact")
	check(p.mob_tick(0.02,player,100.0,{},Callable())==0.0,"second contact not repeated")
	a["time"]=0.0; a["strike_mask"]=0; a["decision"]=0.0
	check(p.mob_tick(0.85,body.position+Vector3(4,0,0),100.0,{},Callable())==0.0,"out-of-range sidestep avoids both contacts")
	p.change(a,"idle","idle"); a["threat_memory"]=0.0; a["attacker_id"]=""; a["target"]=a["cell"]
	var plants := V.new(); w.add_child(plants); w.vegetation=plants
	var mouth := p.mouth_at(a,0.0)
	var key := Vector2i(floori(mouth.x/V.STEP),floori(mouth.z/V.STEP))
	var region := Vector2i.ZERO
	var cards := plants.make_batch(V.card_mesh(1),1,true); var shadow := plants.make_batch(PlaneMesh.new(),1,false)
	var tr := Transform3D(Basis.IDENTITY,mouth)
	cards.multimesh.set_instance_transform(0,tr); shadow.multimesh.set_instance_transform(0,tr)
	plants.records[key]={"family":0,"transform":tr,"region":region,"slot":0}; plants.batches[region]={"cards":cards,"shadows":shadow,"keys":[key]}
	a["hunger"]=0.8; a["thirst"]=0.1; p.decide(id,a,body.position+Vector3(100,0,0))
	check(a["state"]=="graze" and a["food_key"]==key,"actual plant selected at mandible reach")
	a["time"]=C.C04_FEED_PLUCK-0.01; p.advance_needs(a,0.01); check(not plants.grazed.has(key),"no premature pluck")
	a["time"]=C.C04_FEED_PLUCK+0.01; p.advance_needs(a,0.02); check(plants.grazed.has(key),"real grass removed")
	var hunger: float=a["hunger"]; a["time"]=C.C04_FEED_CONSUME+0.01; p.advance_needs(a,0.02)
	check(float(a["hunger"])<hunger-0.31,"nutrition once after actual pluck")
	hunger=a["hunger"]; p.advance_needs(a,0.02); check(float(a["hunger"])>=hunger,"no duplicate nutrition")
	plants.elapsed=V.REGROW_SECONDS+1.0; plants.regrow_grass(); check(plants.forage_key(mouth)==key,"shared regrowth")
	p.change(a,"idle","idle"); a["hunger"]=0.1; a["thirst"]=0.8
	p.decide(id,a,body.position+Vector3(100,0,0)); check(a["state"]=="drink","dew on actual moist grass")
	a["time"]=C.C04_DRINK_IMPACT+0.01; p.advance_needs(a,0.02); check(float(a["thirst"])<0.51,"hydration contact")
	visual.seek("walk",0.0); visual.reset_motion(body.position,Callable(w,"surface_y_at"))
	visual.advance(body.position+Vector3(0,0,C.C04_NATIVE_WALK*0.5),0.5,"walk",Callable(w,"surface_y_at"))
	check(absf(float(visual.elapsed)-0.5)<0.0001,"distance-driven locomotion")
	p.change(a,"idle","idle"); a["health"]=10.0; p.hurt(id,1.0,player,"player")
	check(a["state"]=="flee","wounded animal retreats")
	# Death visual is the approved clip; persistent corpse/save admission remains gated.
	visual.die(); visual.advance(body.position,3.0,"death",Callable(w,"surface_y_at"))
	check(visual.clip=="death" and is_equal_approx(visual.death_time,2.8),"approved final prone death held")
	w.free(); print("C04_BEHAVIOR_FAILURES=",failures); quit(0 if failures==0 else 1)
