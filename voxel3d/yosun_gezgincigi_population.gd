extends "res://voxel3d/woodland_deer_population.gd"
## C04 live solitary surface grazer for Android visual review; flat terrain only.
const C04Visual = preload("res://voxel3d/yosun_gezgincigi.gd")
const MOUTH_REACH := 0.79*C.C04_MODEL_SCALE
const DRINK_REACH := 0.76*C.C04_MODEL_SCALE

func _init() -> void:
	definition.id=&"core:yosun_gezgincigi"
	definition.label="Yosun Gezginciği"
	definition.temperament="defensive"
	definition.social=false
	definition.max_health=C.C04_HEALTH
	definition.walk_speed=C.C04_WALK
	definition.trot_speed=C.C04_WALK
	definition.run_speed=C.C04_RUN
	definition.alert_range=2.6
	definition.panic_range=1.5
	definition.safe_range=6.0
	definition.memory_seconds=C.C04_MEMORY
	definition.home_radius=12.0
	definition.herd_distance=12.0
	definition.hunger_rate=0.0014
	definition.thirst_rate=0.0016
	definition.spawn_count=1

func make_visual() -> Node3D:
	return C04Visual.new()

func spawn(id: String,p: Vector2i) -> void:
	if C04Visual.load_source(): super.spawn(id,p)

func pick_size() -> Vector3:
	return Vector3(1.35,1.48,2.20)*C.C04_MODEL_SCALE

func pick_offset() -> Vector3:
	return Vector3(0,0.74,0.05)*C.C04_MODEL_SCALE

func body_kind() -> String:
	return "yosun_gezgincigi"

func body_name(id: String) -> String:
	return "YosunGezginciği_"+id.get_slice(":",2)

func gait_speed(_a: Dictionary,gait: String) -> float:
	return C.C04_RUN if gait in ["run","flee"] else C.C04_WALK

func gait_acceleration(a: Dictionary) -> float:
	return C.C04_FLEE_ACCEL if a["state"]=="flee" else C.C04_ACCEL

func gait_brake() -> float:
	return C.C04_BRAKE

func gait_turn_rate() -> float:
	return C.C04_TURN

func death_duration() -> float:
	return C04Visual.DEATH_DURATION

func change(a: Dictionary,state: String,requested: String) -> void:
	if requested=="trot": requested="walk"
	elif requested=="flee": requested="run"
	super.change(a,state,requested)

# Material 6 is the actual world generator's moist grass (m>0.57).
# A live tree within four metres is also required, not just green terrain.
func moist_ground(p: Vector2i) -> bool:
	return world.inside(p) and world.dry(p) and world.generator.surface_type(S.nav_sample(p),world.base_height_at(p))==6

func tree_near(p: Vector2i) -> bool:
	for z: int in range(-5,6):
		for x: int in range(-5,6):
			if x*x+z*z>25: continue
			var key: Variant=world.occupied.get(p+Vector2i(x,z))
			if key==null: continue
			var obj: Variant=world.objects.get(key)
			if is_instance_valid(obj) and obj.get_meta("kind","")=="tree": return true
	return false

func food_at(p: Vector2i) -> bool:
	return not world.cave and moist_ground(p) and tree_near(p)

func setup(target: World,consumed: Dictionary,protected: Vector2i,seed_value: int,group: int=0,saved: Variant=null) -> void:
	if not C.SPECIES.has(mob_species()): return
	if saved is Dictionary:
		super.setup(target,consumed,protected,seed_value,group,saved)
		return
	group_index=group; world=target; removed=consumed; rng.seed=seed_value
	var id := C.group_member_id(mob_species(),group,0)
	if id.is_empty() or removed.has(id) or world.cave: return
	# During Android visual review use any legal ground; restore the moist
	# forest requirement by disabling VISUAL_REVIEW_FREE_SPAWN.
	for radius: int in range(5,S.NAV_HALF*2):
		for z: int in range(-radius,radius+1):
			for x: int in (range(-radius,radius+1) if absi(z)==radius else [-radius,radius]):
				var p := protected+Vector2i(x,z)
				if not world.inside(p) or not flat(p) or not site_ok(p): continue
				if not C.VISUAL_REVIEW_FREE_SPAWN and not food_at(p): continue
				spawn(id,p)
				if animals.has(id):
					print("C04_INITIAL_SPAWN ",p)
					return
	print("C04_INITIAL_SPAWN_NO_LEGAL_SITE ",target.sector)

func site_ok(p: Vector2i,except: String="") -> bool:
	if world.cave or not super.site_ok(p,except): return false
	if runtime!=null and runtime.initialized: return true
	var radius := int(C.C04_CANDIDATE["movement"]["radius"])
	if Runtime.within_cells(p,world.player_cell,radius): return false
	for key: Variant in world.objects:
		if key==except: continue
		var obj: Variant=world.objects[key]
		if not is_instance_valid(obj): continue
		var other: String=str(obj.get_meta("species_id",""))
		if Runtime.within_cells(p,obj.get_meta("cell",Vector2i(999,999)),radius+int(C.movement_profile(other)["radius"])): return false
	return true

func mouth_at(a: Dictionary,yaw: float,reach: float=MOUTH_REACH) -> Vector3:
	return a["body"].position+Basis(Vector3.UP,yaw)*Vector3(0,0,reach)

func plant_at(a: Dictionary,yaw: float,reach: float=MOUTH_REACH) -> Variant:
	if not is_instance_valid(world.vegetation): return null
	return world.vegetation.forage_key(mouth_at(a,yaw,reach))

func drink_at(a: Dictionary,yaw: float) -> bool:
	var at := mouth_at(a,yaw,DRINK_REACH)
	var v := S.voxel_at(at)
	# Reachable water or dew on real grass in moist soil. No hydration in dry ground.
	if world.inside(world.cell_at(at)) and world.wet_voxel(v): return true
	return moist_ground(world.cell_at(at)) and plant_at(a,yaw,DRINK_REACH)!=null

func water_at(p: Vector2i) -> bool:
	# Site selection only; drinking itself checks the actual animated mouth point.
	return moist_ground(p) or super.water_at(p)

func nearest_danger(body: Node3D,player_at: Vector3,other_threats: Dictionary) -> Vector3:
	var a: Dictionary=animals.get(str(body.get_meta("id","")),{})
	if float(a.get("threat_memory",0.0))>0.0:
		var key: String=a.get("attacker_id","")
		if key=="player": return player_at
		if other_threats.has(key): return other_threats[key]
		return a.get("threat_at",body.position+Vector3(1000,0,1000))
	# A passing player is harmless. Nearby predators cause avoidance, not unprovoked damage.
	var nearest := body.position+Vector3(1000,0,1000)
	for key: String in other_threats:
		var at: Vector3=other_threats[key]
		if body.position.distance_squared_to(at)<body.position.distance_squared_to(nearest): nearest=at
	return nearest

func reacts_on_edge(a: Dictionary,at: Vector3) -> bool:
	return a["body"].position.distance_to(at)<definition.alert_range or float(a["threat_memory"])>0.0

func weak(a: Dictionary) -> bool:
	return float(a["health"])<=C.life_health(C.C04_CANDIDATE,str(a.get("age","adult")))*C.C04_FLEE_FRACTION

func raise_flight(a: Dictionary,at: Vector3) -> void:
	# Never invent an attacker ID from proximity.
	a["threat_at"]=at; a["threat_memory"]=definition.memory_seconds
	change(a,"flee","run")

func turn_to(a: Dictionary,yaw: float,dt: float) -> void:
	var visual: Variant=a["visual"]
	visual.heading=rotate_toward(float(visual.heading),yaw,C.C04_TURN*dt)
	visual.rotation.y=visual.heading-PI/2.0

func attack_aligned(a: Dictionary,at: Vector3) -> bool:
	var delta: Vector3=at-a["body"].position
	var planar := Vector2(delta.x,delta.z)
	return absf(delta.y)<=0.55*C.C04_MODEL_SCALE and planar.length()<=C.C04_REACH and planar.length()>0.001 and absf(angle_difference(float(a["visual"].heading),atan2(delta.x,delta.z)))<0.40

func begin_flee(id: String,a: Dictionary,focus: Vector3) -> void:
	change(a,"flee","run")
	a["target"]=choose_neighbor(id,a,"flee",focus)
	if a["target"]==a["cell"]: change(a,"alert","idle")

func decide(id: String,a: Dictionary,focus: Vector3) -> void:
	var body: Node3D=a["body"]
	var cell: Vector2i=a["cell"]
	var distance := body.position.distance_to(focus)
	if a["state"]=="hurt" and float(a["time"])<C.C04_HURT_DURATION: return
	if a["state"]=="attack" and float(a["time"])<C.C04_ATTACK_DURATION: return
	if float(a["threat_memory"])>0.0:
		if distance>definition.safe_range:
			a["threat_memory"]=0.0; a["attacker_id"]=""
		elif weak(a) or str(a.get("attacker_id","")).is_empty() or distance>C.C04_REACH+0.25*C.C04_MODEL_SCALE:
			begin_flee(id,a,focus); return
		else:
			if attack_aligned(a,focus):
				change(a,"attack","defend"); a["time"]=0.0; a["strike_target"]=a["attacker_id"]; a["strike_mask"]=0
			else: change(a,"defend","idle")
			return
	elif distance<definition.alert_range:
		a["attacker_id"]=""; raise_flight(a,focus); begin_flee(id,a,focus); return
	if a["state"] in ["attack","defend","alert","flee","hurt"]: change(a,"idle","idle")
	if a["state"]=="graze" and float(a["time"])<C.C04_FEED_DURATION: return
	if a["state"]=="drink" and float(a["time"])<C.C04_DRINK_DURATION: return
	if a["state"] in ["graze","drink"]: change(a,"idle","idle")
	if a["state"] in ["forage_align","drink_align"] and absf(angle_difference(float(a["visual"].heading),float(a.get("forage_yaw",0.0))))>0.10: return
	var heading: float=a["visual"].heading
	if float(a["thirst"])>0.55:
		for i: int in range(8):
			var yaw := heading+float(i)*PI/4.0
			if not drink_at(a,yaw): continue
			if i==0:
				change(a,"drink","drink"); a["time"]=0.0; a["drunk"]=false
			else:
				a["forage_yaw"]=yaw; change(a,"drink_align","idle")
			return
	if float(a["hunger"])>0.45 or float(a["thirst"])>0.55:
		for i: int in range(8):
			var yaw := heading+float(i)*PI/4.0
			var key: Variant=plant_at(a,yaw)
			if key==null: continue
			if i==0:
				change(a,"graze","feed"); a["time"]=0.0; a["food_key"]=key; a["plucked"]=false; a["pluck_attempted"]=false
			else:
				a["forage_yaw"]=yaw; change(a,"forage_align","idle")
			return
	if float(a["energy"])<0.25: change(a,"rest","idle"); return
	var mode := "food" if float(a["hunger"])>0.45 or float(a["thirst"])>0.55 or not food_at(cell) else "wander"
	if body.position.distance_to(world.center(a["home"]))>definition.home_radius: mode="home"
	if mode=="wander" and a["state"]=="idle" and a["time"]<4.0: return
	if mode=="wander" and rng.randf()<0.5: change(a,"idle","idle"); a["time"]=0.0; return
	a["target"]=choose_neighbor(id,a,mode,focus)
	if a["target"]==cell: change(a,"idle","idle")
	else: change(a,mode,"walk")

func advance_needs(a: Dictionary,dt: float) -> void:
	var state: String=a["state"]
	var t: float=a["time"]
	if state not in ["graze","drink"]:
		super.advance_needs(a,dt)
	else:
		a["hunger"]=clampf(float(a["hunger"])+definition.hunger_rate*dt,0.0,1.0)
		a["thirst"]=clampf(float(a["thirst"])+definition.thirst_rate*dt,0.0,1.0)
		a["energy"]=minf(1.0,float(a["energy"])+0.008*dt)
		if state=="graze":
			if t>=C.C04_FEED_PLUCK and not bool(a.get("pluck_attempted",false)) and is_instance_valid(world.vegetation) and a.get("food_key") is Vector2i:
				a["pluck_attempted"]=true
				a["plucked"]=world.vegetation.pluck_grass(a["food_key"],mouth_at(a,a["visual"].heading))
			if t>=C.C04_FEED_CONSUME and bool(a.get("plucked",false)):
				a["hunger"]=maxf(0.0,float(a["hunger"])-0.32); a["thirst"]=maxf(0.0,float(a["thirst"])-0.10); a["plucked"]=false
		elif t>=C.C04_DRINK_IMPACT and not bool(a.get("drunk",false)) and drink_at(a,a["visual"].heading):
			a["drunk"]=true
			a["thirst"]=maxf(0.0,float(a["thirst"])-0.30)
	if state in ["forage_align","drink_align"]: turn_to(a,float(a.get("forage_yaw",a["visual"].heading)),dt)
	if state=="defend":
		var delta: Vector3=a["threat_at"]-a["body"].position
		turn_to(a,atan2(delta.x,delta.z),dt)
	if state=="attack":
		# Separate one-shot contact events; retain locked identity even across a large dt.
		for i: int in range(C.C04_STRIKE_TIMES.size()):
			var bit := 1<<i
			if t>=float(C.C04_STRIKE_TIMES[i]) and (int(a.get("strike_mask",0))&bit)==0:
				a["strike_mask"]=int(a.get("strike_mask",0))|bit
				var pending: Array=a.get("strike_pending",[])
				pending.append(str(a.get("strike_target",""))); a["strike_pending"]=pending

func advance_visual(a: Dictionary,visual: Variant,pose: Vector3,dt: float,precise: bool) -> void:
	visual.action_clock=float(a["time"])
	super.advance_visual(a,visual,pose,dt,precise)

func hurt(id: String,damage: float,attacker: Vector3,attacker_id: String="") -> Dictionary:
	if not animals.has(id) or not is_finite(damage) or damage<=0.0 or float(animals[id]["health"])<=0.0: return {"ok":false}
	var a: Dictionary=animals[id]
	var attacking: bool=a["state"]=="attack"
	var old_time: float=a["time"]
	var old_target: String=a.get("strike_target","")
	a["attacker_id"]=attacker_id
	var result := super.hurt(id,damage,attacker,attacker_id)
	if not bool(result.get("dead",false)) and not weak(a) and a["cell"]==a["target"]:
		if attacking:
			change(a,"attack","defend"); a["time"]=old_time; a["strike_target"]=old_target
		else: change(a,"hurt","hurt"); a["time"]=0.0
	return result

func mob_tick(dt: float,at: Vector3,_health: float,threats: Dictionary,defend: Callable) -> float:
	for id: String in animals:
		var a: Dictionary=animals[id]
		if float(a["health"])<=0.0 or float(a["threat_memory"])<=0.0: continue
		var key: String=a.get("attacker_id","")
		if key=="player": a["threat_at"]=at
		elif threats.has(key): a["threat_at"]=threats[key]
	super.tick(dt,at,threats)
	var damage := 0.0
	for id: String in animals:
		var a: Dictionary=animals[id]
		var pending: Array=a.get("strike_pending",[]); a.erase("strike_pending")
		if float(a["health"])<=0.0: continue
		for key: String in pending:
			if key=="player" and attack_aligned(a,at): damage+=C.C04_STRIKE
			elif threats.has(key) and defend.is_valid() and attack_aligned(a,threats[key]): defend.call(key,C.C04_STRIKE,a["body"].position)
	return damage

# Cooperative initial setup for a non-active streamed page; synchronous setup remains the reference.
func setup_sliced(target: World,consumed: Dictionary,protected: Vector2i,seed_value: int,group: int=0,saved: Variant=null) -> void:
	if not C.SPECIES.has(mob_species()): return
	if saved is Dictionary:
		await super.setup_sliced(target,consumed,protected,seed_value,group,saved)
		return
	group_index=group; world=target; removed=consumed; rng.seed=seed_value
	var id := C.group_member_id(mob_species(),group,0)
	if id.is_empty() or removed.has(id) or world.cave: return
	# During Android visual review use any legal ground; restore the moist
	# forest requirement by disabling VISUAL_REVIEW_FREE_SPAWN.
	for radius: int in range(5,S.NAV_HALF*2):
		for z: int in range(-radius,radius+1):
			for x: int in (range(-radius,radius+1) if absi(z)==radius else [-radius,radius]):
				if world.ecology_slice_due():
					await world.ecology_slice_pause()
					if world.ecology_slice_cancelled: return
				var p := protected+Vector2i(x,z)
				if not world.inside(p) or not flat(p) or not site_ok(p): continue
				if not C.VISUAL_REVIEW_FREE_SPAWN and not food_at(p): continue
				spawn(id,p)
				if animals.has(id):
					print("C04_INITIAL_SPAWN ",p)
					return
	print("C04_INITIAL_SPAWN_NO_LEGAL_SITE ",target.sector)
