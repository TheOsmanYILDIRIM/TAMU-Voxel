extends "res://voxel3d/woodland_deer_population.gd"
## Same grazer provider, shared scheduler and save profile; only species tuning
## and C01 visuals differ. No per-mob processing or parallel health state.
const RabbitVisual = preload("res://voxel3d/fisilti_tavsani.gd")

func _init() -> void:
	definition.id=&"core:fisilti_tavsani"
	definition.label="Fısıltı Tavşanı"
	definition.max_health=C.C01_HEALTH
	definition.walk_speed=C.C01_SPEEDS["walk"]
	definition.trot_speed=C.C01_SPEEDS["hop"]
	definition.run_speed=C.C01_SPEEDS["run"]
	definition.alert_range=C.C01_ALERT
	definition.panic_range=3.0
	definition.safe_range=C.C01_SAFE
	definition.memory_seconds=C.C01_MEMORY
	definition.herd_distance=C.C01_HERD_DISTANCE
	definition.home_radius=C.C01_HOME
	definition.spawn_count=C.C01_COUNT

func make_visual() -> Node3D:
	return RabbitVisual.new()

func pick_size() -> Vector3:
	return Vector3(0.46,1.20,1.24)

func pick_offset() -> Vector3:
	return Vector3(0,0.60,0.0)

func body_kind() -> String:
	return "fisilti_tavsani"

func body_name(id: String) -> String:
	return "FisiltiTavsani_%s"%id.get_slice(":",2)

func gait_speed(_a: Dictionary,gait: String) -> float:
	return float(C.C01_SPEEDS.get(gait,C.C01_SPEEDS["walk"]))

func change(a: Dictionary,state: String,requested: String) -> void:
	if requested=="trot": requested="hop"
	if state in ["flee","hit"]:
		var threat: Vector3=a.get("threat_at",Vector3.ZERO)
		var body: Node3D=a["body"]
		requested="flee" if state=="hit" or body.position.distance_to(threat)<definition.panic_range else "run"
	if state=="alert": requested="listen"
	super.change(a,state,requested)
