extends "res://voxel3d/woodland_deer_population.gd"
## C03 live visual-test admission. Shared grazer records, movement and scheduler.
const TaskabukVisual = preload("res://voxel3d/taskabuk.gd")
const MOUTH_REACH := 1.8471

func _init() -> void:
	definition.id=&"core:taskabuk"
	definition.label="Taşkabuk"
	definition.temperament="defensive"
	definition.social=false
	definition.max_health=C.C03_HEALTH
	definition.walk_speed=C.C03_WALK
	definition.trot_speed=C.C03_WALK
	definition.run_speed=C.C03_RUN
	definition.alert_range=4.0
	definition.panic_range=2.0
	definition.safe_range=8.0
	definition.memory_seconds=C.C03_MEMORY
	definition.home_radius=20.0
	definition.herd_distance=12.0
	definition.spawn_count=1

# Wider body can require a clearing beyond the starter herds. Search only
# legal dry sites with a flat centre and bounded peripheral relief.
# Interim visual review tolerates two 20 cm voxels of surrounding relief;
# collision clearance is unchanged and ordinary movement still has max_step=0.
func setup(target: World,consumed: Dictionary,protected: Vector2i,seed_value: int,group: int=0,saved: Variant=null) -> void:
	if saved is Dictionary:
		super.setup(target,consumed,protected,seed_value,group,saved)
		return
	group_index=group; world=target; removed=consumed; rng.seed=seed_value
	var id := C.group_member_id(mob_species(),group,0)
	if id.is_empty() or removed.has(id) or world.cave: return
	for radius: int in range(5,S.NAV_HALF*2):
		for z: int in range(-radius,radius+1):
			for x: int in (range(-radius,radius+1) if absi(z)==radius else [-radius,radius]):
				var p := protected+Vector2i(x,z)
				if not world.inside(p) or not flat(p) or not site_ok(p): continue
				if not C.VISUAL_REVIEW_FREE_SPAWN and not food_at(p): continue
				spawn(id,p)
				if animals.has(id):
					print("C03_INITIAL_SPAWN ",p)
					return
	print("C03_INITIAL_SPAWN_NO_LEGAL_SITE ",target.sector)

func make_visual() -> Node3D:
	return TaskabukVisual.new()

func spawn(id: String,p: Vector2i) -> void:
	if not TaskabukVisual.load_source(): return
	super.spawn(id,p)
	if animals.has(id):
		animals[id]["age"]="adult"
		animals[id]["body"].set_meta("age_class","adult")

func pick_size() -> Vector3:
	return Vector3(2.12,2.22,4.13)

func pick_offset() -> Vector3:
	return Vector3(0,1.11,0)

func body_kind() -> String:
	return "taskabuk"

func body_name(id: String) -> String:
	return "Taskabuk_"+id.get_slice(":",2)

func gait_speed(_a: Dictionary,gait: String) -> float:
	return C.C03_RUN if gait in ["run","flee"] else C.C03_WALK

func gait_acceleration(a: Dictionary) -> float:
	return C.C03_FLEE_ACCEL if a["state"]=="flee" else C.C03_ACCEL

func gait_brake() -> float:
	return C.C03_BRAKE

func gait_turn_rate() -> float:
	return C.C03_TURN

func change(a: Dictionary,state: String,requested: String) -> void:
	# There is no separately approved trot clip for this heavy animal.
	if requested=="trot": requested="walk"
	elif requested=="flee": requested="run"
	super.change(a,state,requested)

func death_duration() -> float:
	return TaskabukVisual.DEATH_DURATION

func site_ok(p: Vector2i,except: String="") -> bool:
	if not super.site_ok(p,except): return false
	if runtime!=null and runtime.initialized: return true
	var radius := int(C.movement_profile(mob_species())["radius"])
	if Runtime.within_cells(p,world.player_cell,radius): return false
	for key: Variant in world.objects:
		if key==except: continue
		var obj: Variant=world.objects[key]
		if not is_instance_valid(obj): continue
		var other: String=str(obj.get_meta("species_id",""))
		var pad := radius+int(C.movement_profile(other)["radius"])
		if Runtime.within_cells(p,obj.get_meta("cell",Vector2i(999,999)),pad): return false
	return true

func water_at(p: Vector2i) -> bool:
	for d: Vector2i in DIRECTIONS:
		var q := p+d*4
		if world.inside(q) and not world.dry(q): return true
	return false

func nearest_danger(body: Node3D,player_at: Vector3,other_threats: Dictionary) -> Vector3:
	# A passing player is not an attacker; only actual injury opens a fight.
	var id: String=body.get_meta("id","")
	var a: Dictionary=animals.get(id,{})
	if float(a.get("threat_memory",0.0))<=0.0: return body.position+Vector3(1000,0,1000)
	var key: String=a.get("attacker_id","")
	if key=="player": return player_at
	if other_threats.has(key): return other_threats[key]
	return a.get("threat_at",body.position+Vector3(1000,0,1000))

func reacts_on_edge(a: Dictionary,_at: Vector3) -> bool:
	return float(a["threat_memory"])>0.0

func weak(a: Dictionary) -> bool:
	return float(a["health"])<=C.life_health(C.SPECIES[mob_species()],str(a.get("age","adult")))*C.C03_FLEE_FRACTION

func raise_flight(a: Dictionary,at: Vector3) -> void:
	a["threat_at"]=at
	if weak(a): change(a,"flee","run")
	elif a["state"]!="attack": change(a,"alert","idle")

static func crossed(t: float,dt: float,event: float) -> bool:
	return t-dt<event and t>=event

func mouth_at(a: Dictionary,yaw: float) -> Vector3:
	var body: Node3D=a["body"]
	return body.position+Basis(Vector3.UP,yaw)*Vector3(0,0,MOUTH_REACH)

func turn_to(a: Dictionary,yaw: float,dt: float) -> void:
	var visual: Variant=a["visual"]
	visual.heading=rotate_toward(float(visual.heading),yaw,C.C03_TURN*dt)
	visual.rotation.y=visual.heading

func attack_aligned(a: Dictionary,at: Vector3) -> bool:
	var delta: Vector3=at-a["body"].position
	return delta.length()<=C.C03_REACH and absf(angle_difference(float(a["visual"].heading),atan2(delta.x,delta.z)))<0.32

func decide(id: String,a: Dictionary,focus: Vector3) -> void:
	var body: Node3D=a["body"]
	var cell: Vector2i=a["cell"]
	if float(a["threat_memory"])>0.0:
		if body.position.distance_to(focus)>definition.safe_range:
			a["threat_memory"]=0.0
		elif weak(a):
			change(a,"flee","run")
			a["target"]=choose_neighbor(id,a,"flee",focus)
			if a["target"]==cell: change(a,"alert","idle")
			return
		else:
			if a["state"]=="attack" and float(a["time"])<C.C03_ATTACK_DURATION: return
			if attack_aligned(a,focus) and not str(a.get("attacker_id","")).is_empty():
				change(a,"attack","attack"); a["time"]=0.0; a["strike_target"]=a["attacker_id"]
			else:
				change(a,"defend","idle")
			return
	if a["state"] in ["attack","defend","alert","flee"]: change(a,"idle","idle")
	if a["state"]=="graze" and float(a["time"])<C.C03_FEED_DURATION: return
	if a["state"]=="graze": change(a,"idle","idle")
	if float(a["thirst"])>0.55 and water_at(cell):
		change(a,"drink","drink"); return
	if float(a["hunger"])>0.45:
		if a["state"]=="forage_align" and absf(angle_difference(float(a["visual"].heading),float(a.get("forage_yaw",0.0))))>0.10: return
		var vegetation: Variant=world.vegetation
		if is_instance_valid(vegetation):
			var heading: float=a["visual"].heading
			var key: Variant=vegetation.forage_key(mouth_at(a,heading))
			if key!=null:
				change(a,"graze","graze")
				a["time"]=0.0; a["food_key"]=key; a["plucked"]=false
				return
			for i: int in range(1,8):
				var yaw := heading+float(i)*PI/4.0
				if vegetation.forage_key(mouth_at(a,yaw))!=null:
					a["forage_yaw"]=yaw; change(a,"forage_align","idle"); return
		a["target"]=choose_neighbor(id,a,"food",focus)
		if a["target"]!=cell: change(a,"food","walk")
		else: change(a,"idle","idle")
		return
	super.decide(id,a,body.position+Vector3(1000,0,1000))
	# The deer fallback can graze terrain by type; C03 requires a real plant.
	if a["state"]=="graze": change(a,"idle","idle"); a.erase("food_key")

func advance_needs(a: Dictionary,dt: float) -> void:
	var state: String=a["state"]
	var t: float=a["time"]
	if state!="graze":
		super.advance_needs(a,dt)
	else:
		# Nutrition is credited once, after a real plant was removed.
		a["hunger"]=clampf(float(a["hunger"])+definition.hunger_rate*dt,0.0,1.0)
		a["thirst"]=clampf(float(a["thirst"])+definition.thirst_rate*dt,0.0,1.0)
		a["energy"]=minf(1.0,float(a["energy"])+0.008*dt)
		if crossed(t,dt,C.C03_FEED_PLUCK) and is_instance_valid(world.vegetation) and a.get("food_key") is Vector2i:
			a["plucked"]=world.vegetation.pluck_grass(a["food_key"],mouth_at(a,a["visual"].heading))
		if crossed(t,dt,C.C03_FEED_CONSUME) and bool(a.get("plucked",false)):
			a["hunger"]=maxf(0.0,float(a["hunger"])-0.40)
			a["thirst"]=maxf(0.0,float(a["thirst"])-0.12)
			a["plucked"]=false
	if state=="forage_align": turn_to(a,float(a.get("forage_yaw",a["visual"].heading)),dt)
	if state=="defend":
		var delta: Vector3=a["threat_at"]-a["body"].position
		turn_to(a,atan2(delta.x,delta.z),dt)
	if state=="attack" and crossed(t,dt,C.C03_STRIKE_TIME): a["strike_pending"]=true

func advance_visual(a: Dictionary,visual: Variant,pose: Vector3,dt: float,precise: bool) -> void:
	visual.action_clock=float(a["time"])
	super.advance_visual(a,visual,pose,dt,precise)

func hurt(id: String,damage: float,attacker: Vector3,attacker_id: String="") -> Dictionary:
	if not animals.has(id) or not is_finite(damage) or damage<=0.0: return {"ok":false}
	var a: Dictionary=animals[id]
	# Directional armour proxy: the shared hurt API has attacker origin,
	# not a hit triangle. No separate plate HP or invented belly hit point.
	var direction: Vector3=attacker-a["body"].position
	var forward := Basis(Vector3.UP,float(a["visual"].heading))*Vector3.BACK
	var protection := 0.70 if forward.dot(direction.normalized())>0.5 else 0.45
	a["attacker_id"]=attacker_id
	return super.hurt(id,damage*protection,attacker,attacker_id)

func prey_vulnerability(id: String) -> float:
	return -0.65+0.65*(1.0-float(animals[id]["health"])/C.C03_HEALTH)

func mob_tick(dt: float,at: Vector3,_health: float,threats: Dictionary,defend: Callable) -> float:
	# Attacker identity comes from the actual damage event, never proximity.
	for id: String in animals:
		var a: Dictionary=animals[id]
		if float(a["health"])<=0.0 or float(a["threat_memory"])<=0.0: continue
		var key: String=a.get("attacker_id","")
		if key=="player": a["threat_at"]=at
		elif threats.has(key): a["threat_at"]=threats[key]
	super.tick(dt,at,threats)
	var player_damage := 0.0
	for id: String in animals:
		var a: Dictionary=animals[id]
		if not bool(a.get("strike_pending",false)): continue
		a.erase("strike_pending")
		if float(a["health"])<=0.0: continue
		var key: String=a.get("strike_target","")
		if key=="player" and attack_aligned(a,at): player_damage+=C.C03_STRIKE
		elif threats.has(key) and defend.is_valid() and attack_aligned(a,threats[key]):
			defend.call(key,C.C03_STRIKE,a["body"].position)
	return player_damage

# Cooperative initial setup for a non-active streamed page; synchronous setup remains the reference.
func setup_sliced(target: World,consumed: Dictionary,protected: Vector2i,seed_value: int,group: int=0,saved: Variant=null) -> void:
	if saved is Dictionary:
		await super.setup_sliced(target,consumed,protected,seed_value,group,saved)
		return
	group_index=group; world=target; removed=consumed; rng.seed=seed_value
	var id := C.group_member_id(mob_species(),group,0)
	if id.is_empty() or removed.has(id) or world.cave: return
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
					print("C03_INITIAL_SPAWN ",p)
					return
	print("C03_INITIAL_SPAWN_NO_LEGAL_SITE ",target.sector)
