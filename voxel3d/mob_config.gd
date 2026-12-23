extends RefCounted
const S = preload("res://voxel3d/scale.gd")
## Single mobile tuning source. Metres, seconds, HP; animation geometry is separate.
const DECISIONS_PER_TICK := 4
const PATH_REQUESTS_PER_TICK := 1
const MAX_MOB_NAV_WORKERS := 2
const EDGE_CACHE_LIMIT := 2048
const FLAT_CACHE_LIMIT := 1024
const POSES_PER_FRAME := 16
# Gameplay window is measured in metres, independent of viewport pixels.
const SIM_NEAR := 20.0
const SIM_FAR := 40.0
const STATIC_RADIUS := 60.0
const STATIC_MAX := 120.0
const NEAR_DISTANCE := 24.0
const MID_DISTANCE := 30.0
const HIDE_DISTANCE := 38.0
const SHOW_DISTANCE := 35.0
const MID_POSE_INTERVAL := 0.05
const FAR_POSE_INTERVAL := 0.125
const MID_DECISION_INTERVAL := 0.70
const FAR_DECISION_INTERVAL := 1.40
const SPATIAL_METRES := 8.0
const OBJECT_BUCKET_CELLS := 4
const MAX_POSE_DT := 0.25
const HERB_DECISION := 0.20
const HERD_SENSE := 0.35
const HUNT_DECISION := 0.35
const ACTIVE_STATES := ["flee","retreat","defend","hit","chase","intercept","strike","contest","drive","aim","stalk","eat","scavenge","withdraw","investigate","windup"]
const DIRECTIONS := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
# Shared hunter policy.
const HUNT_SMELL := 12.0
const HUNT_HEARING := 18.0
const HUNT_SIGHT := 10.0
const HUNT_REACH := 1.8
const HUNT_MEAL := 120.0
# Regional regulation, not individual hunger/parent simulation.
const POPULATION_SITE_BUDGET := 96
const POPULATION_LOCAL_SAMPLES := 32
const POPULATION_PLAYER_CLEARANCE := 12.0
const PREY_PER_HUNTER := 4
const GUARD_RADIUS := 4.0
const PRESSURE_TIME := 6.0
const RECOVERY := 3.0
# Provisional ecological pacing: a bounded hunt session across target switches.
const C05_HUNT_WINDOW := 30.0
const C05_STALK_DETECT := 2.6
const C05_HUNT_REST := 30.0
const NOISE_CAP := 16
const NOISE_LIFETIME := 6.0
# C05.
const C05_HEALTH := 85.0
const C05_DAMAGE := 22.0
const C05_RUN := 2.2
const C05_TROT := 1.25
const C05_STALK := 0.58
const C05_WALK := 0.85
const C05_TURN := 1.5
const C05_ACCEL := 2.4
const C05_BITE_IMPACT := 0.43
const C05_BITE_DURATION := 1.2
const C05_FEED_IMPACT := 1.1
const C05_FEED_DURATION := 2.8
# Kabuk Sirti.
const KABUK_HEALTH := 120.0
const KABUK_PLATE_HEALTH := 24.0
const KABUK_SPEEDS := {"walk":0.45,"trot":0.8,"charge":1.25}
const KABUK_TURN := 1.0
const KABUK_ACCEL := 1.4
const KABUK_BRAKE := 1.8
const KABUK_SEGMENT := 3
const KABUK_COUNT := 5
const KABUK_AGES := ["adult","juvenile","old","adult","adult"]
const KABUK_AGE_HEALTH := {"juvenile":0.60,"adult":1.0,"old":0.75}
const KABUK_ALERT := 5.5
const KABUK_PANIC := 3.0
const KABUK_MEMORY := 8.0
const KABUK_HERD_DISTANCE := 5.0
const KABUK_DEFENSE := 2.05
const KABUK_DEFENSE_DAMAGE := 12.0
# C05 should pressure a strong adult outside its defensive strike reach.
const C05_ARMOR_STANDOFF := KABUK_DEFENSE + 0.95
const C05_ARMOR_RETREAT := KABUK_DEFENSE + 3.0
# Woodland deer.
const DEER_HEALTH := 45.0
const DEER_WALK := 0.30
const DEER_TROT := 0.62
const DEER_RUN := 1.15
# Approved ordinary gait stride remains 0.644 m. Flight changes cadence,
# not geometry. Adults outrun C05 even when tired; juveniles and elders do not.
const DEER_ESCAPE_ADULT := 2.70
const DEER_ESCAPE_TIRED := 2.35
const DEER_ESCAPE_YOUNG := 1.65
const DEER_ESCAPE_OLD := 1.85
const DEER_ESCAPE_ACCEL := 4.0
const DEER_ALERT := 6.5
const DEER_PANIC := 3.25
const DEER_SAFE := 11.5
const DEER_MEMORY := 7.0
const DEER_HOME := 27.5
const DEER_HERD_DISTANCE := 5.5
const DEER_HUNGER := 0.0015
const DEER_THIRST := 0.0012
const DEER_COUNT := 2
# C01 provisional balance; speeds from accepted stride and period.
# C03 trial tuning; approved motion speed, provisional ecology balance.
const C03_HEALTH := 180.0
# World cruise speeds (m/s), independent of the approved source stride/cadence.
const C03_WALK := 0.40
const C03_RUN := 0.95
const C03_ACCEL := 0.75
const C03_FLEE_ACCEL := 1.0
const C03_BRAKE := 1.1
# Retain native clip reference speeds for distance-driven sampling.
const C03_NATIVE_WALK := 0.57/1.65
const C03_NATIVE_RUN := 0.88/1.05
const C03_NATIVE_STEP := 0.84/1.65
const C03_STRIKE := 24.0
const C03_REACH := 3.0
const C03_MEMORY := 12.0
const C03_FLEE_FRACTION := 0.30
const C03_TURN := 0.9
const C03_FEED_PLUCK := 1.85
const C03_FEED_CONSUME := 3.6
const C03_FEED_DURATION := 5.0
const C03_STRIKE_TIME := 1.041667 # Approved attack jaw's maximum forward reach.
const C03_ATTACK_DURATION := 2.083333
const C01_HEALTH := 24.0
const C01_COUNT := 2
const C01_SPEEDS := {"walk":0.36/1.08,"hop":0.62/0.86,"run":0.90/0.70,"flee":1.04/0.60}
const C01_ALERT := 6.5
const C01_SAFE := 11.0
const C01_MEMORY := 6.0
const C01_HERD_DISTANCE := 4.0
const C01_HOME := 18.0
# C04 — provisional balance; NOT admitted until both terrain clips are visually approved.
## Explicit proportional size trial; keep original 5 cm authoring source unchanged.
## Not a live catalog admission or final smaller-lattice authoring approval.
const C04_MODEL_SCALE := 0.50
const C04_HEALTH := 52.0
const C04_WALK := 0.30*C04_MODEL_SCALE
const C04_RUN := 0.85*C04_MODEL_SCALE
const C04_ACCEL := 1.1*C04_MODEL_SCALE
const C04_FLEE_ACCEL := 2.0*C04_MODEL_SCALE
const C04_BRAKE := 1.5*C04_MODEL_SCALE
const C04_TURN := 2.0
const C04_NATIVE_WALK := C04_MODEL_SCALE*0.20/(0.72*(34.0/30.0))
const C04_NATIVE_RUN := C04_MODEL_SCALE*0.28/(0.66*(20.0/30.0))
const C04_STRIKE := 7.0
const C04_REACH := 1.25*C04_MODEL_SCALE
const C04_STRIKE_TIMES := [15.0/30.0,24.0/30.0]
const C04_ATTACK_DURATION := 1.2
const C04_HURT_DURATION := 14.0/30.0
const C04_FEED_PLUCK := 0.8
const C04_FEED_CONSUME := 3.2
const C04_FEED_DURATION := 4.8
const C04_DRINK_IMPACT := 1.4
const C04_DRINK_DURATION := 3.6
const C04_MEMORY := 7.0
const C04_FLEE_FRACTION := 0.35
# Temporary Android visual review: C03/C04 initial spawn ignores habitat,
# but terrain and collision clearance still apply. Disable after review.
const VISUAL_REVIEW_FREE_SPAWN := true
# C04 flat-ground visual-test admission: live registry uses this same definition.
# No dedicated terrain animation acceptance yet.
const C04_CANDIDATE := {"key":"yosun_gezgincigi","life":{"mature":6,"elder":24,"death":34,"birth_interval":6,"birth_extra":1},"movement":{"step_lead":0,"radius":1,"max_step":0,"max_relief":0,"dry_only":true},"label":"Yosun Gezginciği","provider_script":"res://voxel3d/yosun_gezgincigi_population.gd","provider_name":"YosunGezgincigiPopulation","seed_offset":206,"hunt_priority":2,"xp":12,"diet":"herbivore","temperament":"defensive","social":false,"bravery":0.35,"habitat":"moist_forest_floor","speeds":{"walk":C04_WALK,"trot":C04_WALK,"run":C04_RUN},"accel":C04_ACCEL,"flee_accel":C04_FLEE_ACCEL,"brake":C04_BRAKE,"turn":C04_TURN,"alert":2.6,"panic":1.5,"memory":C04_MEMORY,"visual_script":"res://voxel3d/yosun_gezgincigi.gd","region":"surface","initial_slots":1,"slot_limit":2,"group_size":1,"corpse_portions":2,"profile":"herbivore","category":"prey","health":C04_HEALTH,"save_profile":"grazer","policy":"core:yosun_defensive"}

# O01 normal player travel; same metre/second world as the mob catalogue.
# A separate sprint control is not part of the current movement contract.
const PLAYER_WALK := 1.40
const PLAYER_WADE_FACTOR := 0.55
const PLAYER_WADE := PLAYER_WALK * PLAYER_WADE_FACTOR
const PLAYER_SWIM := 0.48
# Existing non-biological enemy.
const ENEMY_HEALTH := 30
const ENEMY_SPEED := 2.0
const ENEMY_DAMAGE := 8
const ENEMY_ALERT := 7.0
const ENEMY_ATTACK := 1.8
const ENEMY_HIT_REACH := 2.2
const ENEMY_WINDUP := 0.6
const ENEMY_RECOVER := 1.2
const ENEMY_REPATH := 0.25

# ECS-Lite mobile simulation budgets. Time limits are soft (one atomic job
# can finish over budget); hard operation counts remain the safety ceiling.
const AI_BUDGET_USEC := 750
const POSE_BUDGET_USEC := 1800
const MIN_AI_QUOTA := 2
const MIN_POSE_QUOTA := 4
const FRAME_PRESSURE := 0.022
const FRAME_RECOVERY := 0.0175
const ADAPT_INTERVAL := 0.5
const COARSE_ENTER := 42.0
const COARSE_EXIT := 39.0
const COARSE_STEP := 0.20
const INTERACTION_RADIUS := 15.0
const PRIORITY_RADIUS := 10.0
const FRUSTUM_MARGIN := 3.0
const PRIORITY_STATES := ["alert","flee","retreat","defend","hit","chase","intercept","strike","contest","drive","aim","stalk","eat","scavenge","withdraw","investigate","windup"]

# Stable species catalog. Life days are provisional gameplay tuning, not
# canonical biological lifespan. Initial slots are not
# ecological carrying capacities. Preserve existing V3/V4 save IDs.
const SPECIES := {
	"core:woodland_deer": {"key":"woodland_deer","life":{"mature":6,"elder":30,"death":42,"birth_interval":3,"birth_extra":2},"movement":{"step_lead":2,"step_span":0.95,"radius":0,"max_step":0,"max_relief":0,"dry_only":true},"label":"Orman Geyiği","provider_script":"res://voxel3d/woodland_deer_population.gd","provider_name":"WoodlandDeerPopulation","seed_offset":202,"hunt_priority":1,"xp":15,"diet":"herbivore","temperament":"timid","social":true,"bravery":0.18,"speeds":{"walk":DEER_WALK,"trot":DEER_TROT,"run":DEER_RUN},"escape_speeds":{"adult":DEER_ESCAPE_ADULT,"juvenile":DEER_ESCAPE_YOUNG,"old":DEER_ESCAPE_OLD},"alert":DEER_ALERT,"panic":DEER_PANIC,"memory":DEER_MEMORY,"visual_script":"res://voxel3d/woodland_deer.gd","region":"surface","initial_slots":DEER_COUNT,"slot_limit":DEER_COUNT*2,"group_size":DEER_COUNT,"corpse_portions":2,"profile":"herbivore","category":"prey","health":DEER_HEALTH,"save_profile":"grazer","policy":"core:herd_herbivore"},
	"core:kabuk_sirti": {"key":"kabuk_sirti","life":{"mature":10,"elder":45,"death":60,"birth_interval":5,"birth_extra":2},"movement":{"step_lead":2,"step_span":1.15,"radius":1,"max_step":0,"max_relief":0,"dry_only":true},"label":"Kabuk Sırtı","provider_script":"res://voxel3d/kabuk_sirti_population.gd","provider_name":"KabukSirtiPopulation","seed_offset":203,"hunt_priority":0,"xp":25,"diet":"herbivore","temperament":"defensive","social":true,"bravery":0.75,"habitat":"streamside","speeds":KABUK_SPEEDS,"alert":KABUK_ALERT,"panic":KABUK_PANIC,"memory":KABUK_MEMORY,"visual_script":"res://voxel3d/kabuk_sirti.gd","region":"surface","initial_slots":KABUK_COUNT,"slot_limit":KABUK_COUNT*2,"group_size":KABUK_COUNT,"corpse_portions":3,"profile":"herbivore","category":"prey","health":KABUK_HEALTH,"save_profile":"armored","age_cycle":KABUK_AGES,"age_health":KABUK_AGE_HEALTH,"plate_count":14,"plate_health":KABUK_PLATE_HEALTH,"shared_home":true,"policy":"core:defensive_herbivore"},
	"core:fisilti_tavsani": {"key":"fisilti_tavsani","life":{"mature":3,"elder":15,"death":22,"birth_interval":3,"birth_extra":2},"movement":{"step_lead":2,"step_span":1.2,"radius":0,"max_step":0,"max_relief":0,"dry_only":true},"label":"Fısıltı Tavşanı","provider_script":"res://voxel3d/fisilti_tavsani_population.gd","provider_name":"FisiltiTavsaniPopulation","seed_offset":204,"hunt_priority":2,"xp":8,"diet":"herbivore","temperament":"timid","social":true,"bravery":0.10,"habitat":"forest_floor","speeds":C01_SPEEDS,"alert":C01_ALERT,"panic":3.0,"memory":C01_MEMORY,"visual_script":"res://voxel3d/fisilti_tavsani.gd","region":"surface","initial_slots":C01_COUNT,"slot_limit":C01_COUNT*2,"group_size":C01_COUNT,"corpse_portions":1,"profile":"herbivore","category":"prey","health":C01_HEALTH,"save_profile":"grazer","policy":"core:herd_herbivore"},
	"core:taskabuk": {"key":"taskabuk","life":{"mature":18,"elder":70,"death":90,"birth_interval":12,"birth_extra":1},"movement":{"step_lead":3,"step_span":1.60,"radius":3,"max_step":0,"max_relief":2,"dry_only":true},"label":"Taşkabuk","provider_script":"res://voxel3d/taskabuk_population.gd","provider_name":"TaskabukPopulation","seed_offset":205,"hunt_priority":3,"xp":50,"diet":"herbivore","temperament":"defensive","social":false,"bravery":0.90,"habitat":"forest_clearing","speeds":{"walk":C03_WALK,"trot":C03_WALK,"run":C03_RUN},"accel":C03_ACCEL,"flee_accel":C03_FLEE_ACCEL,"brake":C03_BRAKE,"turn":C03_TURN,"alert":4.0,"panic":2.0,"memory":C03_MEMORY,"visual_script":"res://voxel3d/taskabuk.gd","region":"surface","initial_slots":1,"minimum_slots":0,"slot_limit":1,"group_size":1,"corpse_portions":6,"profile":"herbivore","category":"prey","health":C03_HEALTH,"save_profile":"grazer","policy":"core:taskabuk_defensive"},
	"core:yosun_gezgincigi": C04_CANDIDATE,
	"core:iz_avcisi": {"key":"iz_avcisi","life":{"mature":8,"elder":36,"death":48,"birth_interval":7,"birth_extra":2},"movement":{"step_lead":3,"step_span":1.5,"radius":0,"max_step":0,"max_relief":0,"dry_only":true},"label":"İz Avcısı","diet":"carnivore","habitat":"deep_forest","speeds":{"walk":C05_WALK,"stalk":C05_STALK,"trot":C05_TROT,"run":C05_RUN},"sight":HUNT_SIGHT,"hearing":HUNT_HEARING,"smell":HUNT_SMELL,"visual_script":"res://voxel3d/iz_avcisi.gd","region":"surface","initial_slots":1,"slot_limit":2,"corpse_portions":2,"profile":"hunter","category":"hunter","health":C05_HEALTH,"save_profile":"hunter","satiety_cap":HUNT_MEAL,"spawn_method":"spawn_c05"},
	# Candidate balance only: no canonical biological lifespan or reproduction assumed. One adult migrant may replace a lost individual.
	"core:kirikdis": {"key":"kirikdis","life":{"mature":8,"elder":36,"death":48,"birth_interval":7,"birth_extra":1,"migration_only":true},"movement":{"step_lead":0,"radius":0,"max_step":0,"max_relief":0,"dry_only":true},"label":"Kırıkdiş","diet":"carnivore","habitat":"forest_edge","speeds":{"walk":C05_WALK,"stalk":C05_STALK,"trot":C05_TROT,"run":C05_RUN},"sight":HUNT_SIGHT,"hearing":HUNT_HEARING,"smell":HUNT_SMELL,"visual_script":"res://voxel3d/kirikdis_visual.gd","region":"surface","initial_slots":1,"slot_limit":1,"corpse_portions":2,"profile":"hunter","category":"hunter","health":C05_HEALTH,"save_profile":"hunter","satiety_cap":HUNT_MEAL,"spawn_method":"spawn_kirikdis"},
	"core:legacy_enemy": {"key":"enemy","region":"","initial_slots":1,"corpse_portions":0,"profile":"enemy","category":"enemy","health":ENEMY_HEALTH,"save_profile":"legacy"}
}

static func initial_id(species: String,slot: int,region: String="surface") -> String:
	var entry: Dictionary=SPECIES.get(species,{})
	if entry.is_empty() or slot<0 or slot>=int(entry["initial_slots"]): return ""
	return instance_id(species,slot,region)

static func instance_id(species: String,slot: int,region: String="surface") -> String:
	var entry: Dictionary=SPECIES.get(species,{})
	if entry.is_empty() or slot<0 or slot>=int(entry.get("slot_limit",entry["initial_slots"])): return ""
	if region not in ["surface","cave"]: return ""
	if species=="core:legacy_enemy": return region+":enemy"
	if entry["region"]!=region: return ""
	return "%s:%s:%d"%[region,entry["key"],slot]

# Birth identity is deterministic per herd and calendar day. It never
# aliases an original slot or a previously consumed corpse.
static func birth_id(species: String,group: int,day: int,region: String="surface") -> String:
	if bool(SPECIES.get(species,{}).get("life",{}).get("migration_only",false)): return ""
	return generated_population_id(species,group,day,region,"b")

static func generated_population_id(species: String,group: int,day: int,region: String,kind: String) -> String:
	var entry: Dictionary=SPECIES.get(species,{})
	if int(entry.get("life",{}).get("birth_extra",0))<=0 or day<1 or day>2147483647 or entry.get("region")!=region: return ""
	if entry.get("category")=="hunter":
		if group!=0: return ""
	elif group_id(species,group,region).is_empty(): return ""
	return "%s:%s:%s:%d:%d"%[region,entry["key"],kind,group,day]

# Historical helper name: all generated population IDs share the same
# capacity, tombstone, source routing and restore path.
static func is_birth_id(id: String) -> bool:
	return id.get_slice_count(":")==5 and id.get_slice(":",2) in ["b","m"]

static func migration_id(species: String,group: int,day: int,region: String="surface") -> String:
	return generated_population_id(species,group,day,region,"m")

static func is_migration_id(id: String) -> bool:
	return is_birth_id(id) and id.get_slice(":",2)=="m"

static func instance_species(id: String,region: String) -> String:
	var parts := id.split(":")
	if parts.size()==2 and id==initial_id("core:legacy_enemy",0,region): return "core:legacy_enemy"
	if parts.size()==5 and parts[0]==region and parts[2] in ["b","m"] and parts[3].is_valid_int() and parts[4].is_valid_int():
		var born_species := "core:"+parts[1]
		var born := migration_id(born_species,int(parts[3]),int(parts[4]),region) if parts[2]=="m" else birth_id(born_species,int(parts[3]),int(parts[4]),region)
		return born_species if not born.is_empty() and born==id else ""
	if parts.size()!=3 or parts[0]!=region or not parts[2].is_valid_int(): return ""
	var species := "core:"+parts[1]
	var canonical := instance_id(species,int(parts[2]),region)
	return species if not canonical.is_empty() and canonical==id else ""

static func corpse_limit(id: String,region: String) -> int:
	var species := instance_species(id,region)
	if species.is_empty(): return 0
	return int(SPECIES[species]["corpse_portions"])

static func initial_corpse_capacity(region: String) -> int:
	var count := 0
	for entry: Dictionary in SPECIES.values():
		if entry["region"]==region and int(entry["corpse_portions"])>0:
			count+=int(entry["initial_slots"])
	return count

# Optional regional configuration, not a second live population authority.
# Old V3/V4 saves have no map and retain the original starting population.
static func configured_slots(species: String,counts: Dictionary) -> int:
	var entry: Dictionary=SPECIES.get(species,{})
	return int(counts.get(species,entry.get("initial_slots",0)))

static func valid_counts(value: Variant,region: String) -> bool:
	if not value is Dictionary: return false
	for key: Variant in value:
		if not key is String or not SPECIES.has(key): return false
		var entry: Dictionary=SPECIES[key]
		if entry["region"]!=region or not entry.has("slot_limit"): return false
		var amount: Variant=value[key]
		if not (amount is int or amount is float) or not is_finite(float(amount)): return false
		if float(amount)<float(entry.get("minimum_slots",entry["initial_slots"])) or float(amount)>float(entry["slot_limit"]) or floorf(float(amount))!=float(amount): return false
		if int(amount)%int(entry.get("group_size",1))!=0: return false
	return true

static func configured_corpse_limit(id: String,region: String,counts: Dictionary) -> int:
	var species := instance_species(id,region)
	if species.is_empty() or species=="core:legacy_enemy": return 0
	if not valid_live_id(id,region,counts): return 0
	return corpse_limit(id,region)

static func configured_corpse_capacity(region: String,counts: Dictionary) -> int:
	var total := 0
	for species: String in SPECIES:
		var entry: Dictionary=SPECIES[species]
		if entry["region"]==region and int(entry["corpse_portions"])>0:
			total+=configured_slots(species,counts)
	return total

static func group_id(species: String,slot: int,region: String="surface") -> String:
	var entry: Dictionary=SPECIES.get(species,{})
	if entry.is_empty() or entry["region"]!=region or not entry.has("group_size") or slot<0: return ""
	if slot*int(entry["group_size"])>=int(entry["slot_limit"]): return ""
	return "%s:%s:herd:%d"%[region,entry["key"],slot]

static func group_member_id(species: String,group: int,member: int,region: String="surface") -> String:
	var key := group_id(species,group,region)
	if key.is_empty(): return ""
	var size := int(SPECIES[species]["group_size"])
	if member<0 or member>=size: return ""
	return instance_id(species,group*size+member,region)

static func instance_group(id: String,region: String="surface") -> String:
	var species := instance_species(id,region)
	if species.is_empty() or not SPECIES[species].has("group_size"): return ""
	if is_birth_id(id): return group_id(species,int(id.get_slice(":",3)),region)
	return group_id(species,floori(float(int(id.get_slice(":",2)))/float(SPECIES[species]["group_size"])),region)

static func configured_groups(species: String,counts: Dictionary) -> int:
	var entry: Dictionary=SPECIES.get(species,{})
	if not entry.has("group_size"): return 0
	return floori(float(configured_slots(species,counts))/float(entry["group_size"]))

# Optional V4 snapshot. The reached navigation cell is the safe restart point;
# route interpolation, pending hits and animation are transient and rebuilt.
static func cell_data(p: Vector2i) -> Array:
	return [p.x,p.y]

static func cell_value(data: Array) -> Vector2i:
	return Vector2i(int(data[0]),int(data[1]))

static func finite_between(value: Variant,low: float,high: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)>=low and float(value)<=high

static func valid_saved_cell(data: Variant) -> bool:
	if not data is Array or data.size()!=2: return false
	for value: Variant in data:
		if not finite_between(value,-S.NAV_HALF,S.NAV_HALF-1) or floorf(float(value))!=float(value): return false
	return true

static func valid_live_id(id: String,region: String,counts: Dictionary) -> bool:
	var species := instance_species(id,region)
	if species.is_empty(): return false
	if species=="core:legacy_enemy": return true
	if is_birth_id(id):
		if SPECIES[species]["category"]=="hunter": return int(id.get_slice(":",3))==0
		return int(id.get_slice(":",3))<configured_groups(species,counts)
	return int(id.get_slice(":",2))<configured_slots(species,counts)

# Provisional calendar life policy, no individual timers.
# Initial configured slots remain backward-compatible. Biological capacity
# separately allows one new offspring per configured herd.
static func population_capacity(region: String,counts: Dictionary,include_legacy: bool) -> int:
	var total := configured_actor_capacity(region,counts) if include_legacy else configured_corpse_capacity(region,counts)
	for species: String in prey_species(region):
		total+=configured_groups(species,counts)*int(SPECIES[species].get("life",{}).get("birth_extra",0))
	for species: String in hunter_species(region):
		total+=int(SPECIES[species].get("life",{}).get("birth_extra",0))
	return total

static func population_key(id: String,region: String) -> String:
	var group := instance_group(id,region)
	return group if not group.is_empty() else instance_species(id,region)

static func population_limit(species: String,counts: Dictionary) -> int:
	var entry: Dictionary=SPECIES[species]
	if entry.has("group_size"):
		return int(entry["group_size"])+int(entry.get("life",{}).get("birth_extra",0))
	return configured_slots(species,counts)+int(entry.get("life",{}).get("birth_extra",0))

static func valid_population_records(actors: Dictionary,corpses: Dictionary,region: String,counts: Dictionary) -> bool:
	var used: Dictionary={}
	for id: Variant in corpses:
		if actors.has(id): return false
	for records: Dictionary in [actors,corpses]:
		for value: Variant in records:
			if not value is String or not valid_live_id(value,region,counts): return false
			var id: String=value
			var species := instance_species(id,region)
			var key := population_key(id,region)
			used[key]=int(used.get(key,0))+1
			if int(used[key])>population_limit(species,counts): return false
	return true

# Minimum / target / hard maximum. Only the upper capacity is a save
# invariant; excess live animals are never deleted to meet the target.
static func regional_population(species: String,counts: Dictionary,prey_live: int) -> Vector3i:
	var entry: Dictionary=SPECIES[species]
	var maximum := population_limit(species,counts)
	if entry["category"]=="hunter":
		var desired := configured_slots(species,counts) if bool(entry["life"].get("migration_only",false)) else configured_slots(species,counts)+1
		var target := mini(maximum,mini(desired,floori(float(prey_live)/PREY_PER_HUNTER)))
		return Vector3i(maxi(0,target-1) if target>1 else target,target,maximum)
	var base := int(entry.get("group_size",1))
	return Vector3i(maxi(2,base-1),mini(maximum,base+1),maximum)

static func newborn_record(species: String,p: Vector2i,home: Array,day: int,migrant: bool=false) -> Dictionary:
	var entry: Dictionary=SPECIES[species]
	var age := "adult" if migrant else "juvenile"
	var days := int(entry["life"]["mature"]) if migrant else 0
	var record := {"cell":cell_data(p),"home":home.duplicate(),"health":life_health(entry,age),"life":{"days":days,"day":day}}
	match entry["save_profile"]:
		"grazer": record.merge({"hunger":0.3,"thirst":0.2,"energy":1.0})
		"armored":
			var plates: Array=[]; plates.resize(int(entry["plate_count"])); plates.fill(float(entry["plate_health"]))
			record.merge({"age":age,"plates":plates})
		"hunter":
			record.erase("home")
			record["satiety"]=0.0
		_: return {}
	return record

static func life_stage(entry: Dictionary,days: int) -> String:
	var limits: Dictionary=entry["life"]
	if days<int(limits["mature"]): return "juvenile"
	if days<int(limits["elder"]): return "adult"
	return "old"

static func life_initial_days(entry: Dictionary,age: String,id: String="") -> int:
	var limits: Dictionary=entry["life"]
	match age:
		"juvenile": return 0
		"old": return int(limits["elder"])
		_:
			var mature := int(limits["mature"])
			# Existing initial herds retain their stage, but not a synchronized
			# birthday. Persist the chosen age once; never reseed saved life.
			if entry.has("group_size") and not id.is_empty() and not is_birth_id(id):
				var size := int(entry["group_size"])
				var member := posmod(int(id.get_slice(":",2)),size)
				var fraction := lerpf(0.5 if size==2 else 0.25,0.75,float(member)/float(maxi(size-1,1)))
				return mature+floori(float(int(limits["elder"])-mature)*fraction)
			return mature

static func life_health(entry: Dictionary,age: String) -> float:
	var factors: Dictionary=entry.get("age_health",{"juvenile":0.6,"adult":1.0,"old":0.75})
	return float(entry["health"])*float(factors.get(age,1.0))

static func valid_life(entry: Dictionary,value: Variant) -> bool:
	if not entry.has("life") or not value is Dictionary or value.size()!=2: return false
	for key: String in ["days","day"]:
		var lower := 1.0 if key=="day" else 0.0
		var upper := 2147483647.0 if key=="day" else float(entry["life"]["death"])-1.0
		if not finite_between(value.get(key),lower,upper) or floorf(float(value[key]))!=float(value[key]): return false
	return true

static func life_advance(entry: Dictionary,life: Dictionary,day: int) -> Dictionary:
	var days := int(life["days"])+maxi(0,day-int(life["day"]))
	if days>=int(entry["life"]["death"]): return {}
	return {"days":days,"day":maxi(day,int(life["day"]))}

static func restore_life(id: String,a: Dictionary,record: Dictionary,region: String="surface") -> void:
	if not record.has("life"): return
	var entry: Dictionary=SPECIES[instance_species(id,region)]
	if not valid_life(entry,record["life"]): return
	a["life"]=record["life"].duplicate(true)
	var age := life_stage(entry,int(a["life"]["days"]))
	a["age"]=age
	var body: Node3D=a["body"]
	body.set_meta("age_class",age)

static func capture_actor(id: String,a: Dictionary,region: String,shared_home: Vector2i=Vector2i.ZERO,elapsed: float=0.0) -> Dictionary:
	var species := instance_species(id,region)
	if species.is_empty() or float(a.get("health",0.0))<=0.0 or not a.get("cell") is Vector2i: return {}
	var entry: Dictionary=SPECIES[species]
	var result := {"cell":cell_data(a["cell"]),"health":float(a["health"])}
	if a.has("life") and valid_life(entry,a["life"]): result["life"]=a["life"].duplicate(true)
	match entry["save_profile"]:
		"grazer":
			result.merge({"home":cell_data(a["home"]),"hunger":float(a["hunger"]),"thirst":float(a["thirst"]),"energy":float(a["energy"])})
		"armored":
			result.merge({"home":cell_data(shared_home),"age":str(a["age"]),"plates":Array(a["plates"])})
		"hunter":
			result["satiety"]=clampf(float(a.get("sated_until",0.0))-elapsed,0.0,float(entry["satiety_cap"]))
			if a.has("hunger"): result["hunger"]=float(a["hunger"])
	return result

static func valid_live_record(id: String,record: Variant,region: String,counts: Dictionary) -> bool:
	if not valid_live_id(id,region,counts) or not record is Dictionary or not valid_saved_cell(record.get("cell")): return false
	var species := instance_species(id,region)
	if is_birth_id(id):
		if not valid_life(SPECIES[species],record.get("life")): return false
		var start_age := int(SPECIES[species]["life"]["mature"]) if is_migration_id(id) else 0
		if int(record["life"]["day"])-int(record["life"]["days"])!=int(id.get_slice(":",4))-start_age: return false
	return valid_profile_record(SPECIES[species],int(id.get_slice(":",2)),record)

# Profile validation uses catalog parameters, not concrete species names.
static func valid_profile_record(entry: Dictionary,slot: int,record: Dictionary) -> bool:
	if not valid_saved_cell(record.get("cell")): return false
	var maximum := float(entry["health"])
	var extra := int(record.has("life"))
	if extra>0:
		if not valid_life(entry,record["life"]): return false
		maximum=life_health(entry,life_stage(entry,int(record["life"]["days"])))
	match entry["save_profile"]:
		"grazer":
			if record.size()!=6+extra or not valid_saved_cell(record.get("home")): return false
			for key: String in ["hunger","thirst","energy"]:
				if not finite_between(record.get(key),0.0,1.0): return false
		"armored":
			if record.size()!=5+extra or not valid_saved_cell(record.get("home")): return false
			var cycle: Array=entry["age_cycle"]
			if cycle.is_empty(): return false
			var age: String=life_stage(entry,int(record["life"]["days"])) if extra>0 else cycle[posmod(slot,cycle.size())]
			if record.get("age")!=age: return false
			if extra==0: maximum*=float(entry["age_health"][age])
			var plates: Variant=record.get("plates")
			if not plates is Array or plates.size()!=int(entry["plate_count"]): return false
			for value: Variant in plates:
				if not finite_between(value,0.0,float(entry["plate_health"])): return false
		"hunter":
			if record.size()!=3+extra+int(record.has("hunger")) or not finite_between(record.get("satiety"),0.0,float(entry["satiety_cap"])): return false
			if record.has("hunger") and not finite_between(record["hunger"],0.0,1.0): return false
		"legacy":
			if record.size()!=2 or not finite_between(record.get("health"),1.0,maximum) or floorf(float(record["health"]))!=float(record["health"]): return false
		_: return false
	# JSON decimal round trips can exceed the binary HP product by a few ULPs.
	# Keep the bound strict apart from serialization precision (not gameplay HP).
	return finite_between(record.get("health"),0.0,maximum+maxf(1.0,maximum)*1e-12) and float(record["health"])>0.0

static func valid_mob_state(value: Variant,region: String,counts: Dictionary,removed: Dictionary) -> bool:
	if not value is Dictionary or value.size()!=2 or value.get("version")!=1 or not value.get("actors") is Dictionary: return false
	var actors: Dictionary=value["actors"]
	if actors.size()>population_capacity(region,counts,true) or not valid_population_records(actors,{},region,counts): return false
	var homes: Dictionary={}
	for id: Variant in actors:
		if not id is String or removed.has(id) or not valid_live_record(id,actors[id],region,counts): return false
		if bool(SPECIES[instance_species(id,region)].get("shared_home",false)):
			var group := instance_group(id,region)
			var home: Array=actors[id]["home"]
			if homes.has(group) and homes[group]!=home: return false
			homes[group]=home
	return true

# Catalog paths are resolved only at region construction, avoiding a circular
# preload and any per-frame factory work. A new prey provider is a catalog entry
# plus the common provider contract, not another game-specific branch.
static func prey_species(region: String) -> Array[String]:
	var result: Array[String]=[]
	for id: String in SPECIES:
		var entry: Dictionary=SPECIES[id]
		if entry["region"]==region and entry["category"]=="prey" and entry.has("provider_script"): result.append(id)
	return result

static func hunter_species(region: String) -> Array[String]:
	var result: Array[String]=[]
	for id: String in SPECIES:
		var entry: Dictionary=SPECIES[id]
		if entry["region"]==region and entry["category"]=="hunter" and entry.has("spawn_method"): result.append(id)
	return result

static func configured_actor_capacity(region: String,counts: Dictionary) -> int:
	var total := 0
	for species: String in SPECIES:
		var entry: Dictionary=SPECIES[species]
		if entry["region"]==region or (species=="core:legacy_enemy" and region in ["surface","cave"]):
			total+=configured_slots(species,counts)
	return total

static func movement_profile(species: String) -> Dictionary:
	var entry: Dictionary=SPECIES.get(species,{})
	return entry.get("movement",{"radius":0,"max_step":0,"max_relief":0,"dry_only":true})

# A4 shared small-state ecology policy. No new timer or actor authority.
static func deer_escape_speed(age: String,energy: float) -> float:
	match age:
		"juvenile": return DEER_ESCAPE_YOUNG*(0.85 if energy<0.08 else 1.0)
		"old": return DEER_ESCAPE_OLD*(0.85 if energy<0.08 else 1.0)
		_: return DEER_ESCAPE_TIRED if energy<0.08 else DEER_ESCAPE_ADULT

static func grazer_need(a: Dictionary) -> String:
	if float(a["thirst"])>0.55: return "water"
	if float(a["hunger"])>0.45: return "food"
	if float(a["energy"])<0.25: return "rest"
	return "wander"

static func advance_grazer_needs(a: Dictionary,dt: float,hunger_rate: float,thirst_rate: float) -> void:
	a["hunger"]=clampf(float(a["hunger"])+hunger_rate*dt,0.0,1.0)
	a["thirst"]=clampf(float(a["thirst"])+thirst_rate*dt,0.0,1.0)
	if a["state"]=="graze":
		a["hunger"]=maxf(0.0,float(a["hunger"])-0.10*dt)
		# Moist fresh forage supplies some hydration, not an infinite drink.
		a["thirst"]=maxf(0.0,float(a["thirst"])-0.035*dt)
	if a["state"]=="drink": a["thirst"]=maxf(0.0,float(a["thirst"])-0.14*dt)
	a["energy"]=clampf(float(a["energy"])+(-0.018 if a["state"]=="flee" else 0.008)*dt,0.0,1.0)

static func herd_routine(seconds: float) -> String:
	var phase := fposmod(seconds,60.0)
	if phase<20.0: return "food"
	if phase<35.0: return "wander"
	if phase<50.0: return "water"
	return "rest"

# Bounded local snapshot; no new world queries or per-frame search.
static func nearby_guard(target: String,live: Dictionary) -> String:
	if not live.has(target) or live[target].get("age")!="juvenile": return ""
	var victim: Dictionary=live[target]
	if String(victim.get("herd","")).is_empty() or not is_instance_valid(victim.get("body")) or float(victim.get("health",1.0))<=0.0: return ""
	var body: Node3D=victim["body"]
	var best := GUARD_RADIUS*GUARD_RADIUS; var result := ""
	for id: String in live:
		var other: Dictionary=live[id]
		if id==target or other.get("age")!="adult" or other.get("herd")!=victim["herd"] or float(other.get("health",1.0))<=0.0 or not is_instance_valid(other.get("body")): continue
		var adult: Node3D=other["body"]
		var d := body.position.distance_squared_to(adult.position)
		if d<best or (is_equal_approx(d,best) and not result.is_empty() and id<result): best=d; result=id
	return result

static func take_corpse_portion(records: Dictionary,id: String) -> bool:
	if not records.has(id): return false
	var record: Dictionary=records[id]
	var portions := int(record.get("portions",0))
	if portions<=0: return false
	if portions==1: records.erase(id)
	else: record["portions"]=portions-1
	return true
