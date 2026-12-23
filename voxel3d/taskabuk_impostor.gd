extends Sprite3D
## C03 fixed-view experimental directional animated cutout. Never owns simulation.
const DIRECTIONS := 16
const TILE := 128
const SPAN := 4.8
const CENTER := Vector3(0, 1.1, 0)
const VIEW_OFFSET := Vector3(17, 16.9, 17)
const COUNTS := {"idle":12,"walk":20,"run":14,"attack":20,"feed":24,"death":26}
const PREFIX := "res://voxel3d/baked/c03_v5_"
static var live_enabled := false
static var shared_textures: Dictionary = {}

static func direction_index(yaw: float) -> int:
	return posmod(roundi(fposmod(yaw, TAU)*DIRECTIONS/TAU),DIRECTIONS)

static func frame_index(t: float,duration: float,loop: bool,count: int) -> int:
	var phase := fposmod(t,duration)/duration if loop else clampf(t/duration,0.0,1.0)
	return posmod(roundi(phase*count),count) if loop else clampi(roundi(phase*(count-1)),0,count-1)

static func supports_camera(cam: Camera3D) -> bool:
	return is_instance_valid(cam) and cam.projection==Camera3D.PROJECTION_ORTHOGONAL and cam.global_basis.z.normalized().dot(VIEW_OFFSET.normalized())>0.99999

static func available() -> bool:
	for key: String in COUNTS:
		if not ResourceLoader.exists(PREFIX+key+".res","Texture2D"): return false
	return true

static func atlas(key: String) -> Texture2D:
	if not COUNTS.has(key): return null
	if shared_textures.has(key): return shared_textures[key] as Texture2D
	var path := PREFIX+key+".res"
	if not ResourceLoader.exists(path,"Texture2D"): return null
	var tex := ResourceLoader.load(path,"Texture2D") as Texture2D
	if tex==null or tex.get_width()!=DIRECTIONS*TILE or tex.get_height()!=int(COUNTS[key])*TILE: return null
	shared_textures[key]=tex
	return tex

func _ready() -> void:
	position=CENTER
	centered=true
	region_enabled=true
	pixel_size=SPAN/float(TILE)
	billboard=BaseMaterial3D.BILLBOARD_ENABLED
	alpha_cut=SpriteBase3D.ALPHA_CUT_DISCARD
	alpha_scissor_threshold=0.5
	shaded=false
	double_sided=true
	texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func display_pose(key: String,t: float,meta: Dictionary,yaw: float,cam: Camera3D) -> bool:
	if not COUNTS.has(key) or not supports_camera(cam): return false
	var tex := atlas(key)
	if tex==null: return false
	var count := int(COUNTS[key])
	var frame := frame_index(t,float(meta["duration"]),bool(meta["loop"]),count)
	texture=tex
	region_rect=Rect2(direction_index(yaw)*TILE,frame*TILE,TILE,TILE)
	# Noon-lit source; approximate day/night dimming only, no fake dynamic normals.
	var env := get_world_3d().environment
	var brightness := 1.0
	if env!=null: brightness=clampf(env.ambient_light_energy/0.62,0.45,1.0)
	modulate=Color(brightness,brightness,brightness,1.0)
	show()
	return true
