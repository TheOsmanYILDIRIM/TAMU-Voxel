extends Node3D
## A1 #4, opt-in only. Authoritative facts and revisions belong to the caller.
## Public coordinates are global metres/nav cells; render coordinates are rebased.
## Native classes are instantiated dynamically so legacy project import stays valid.
const S = preload("res://voxel3d/scale.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const STEP: float = 0.5
const SIDE: int = 128
const REGION: int = 64
const MAX_ACTIVE: int = 25
const MAX_VISUAL_RADIUS: float = 120.0
const NATIVE_RETAIN_NORMAL: int = 48
const NATIVE_RETAIN_WIDE: int = 112
const MAX_WARM: int = 3
const MAX_QUEUE: int = 3
const NO_FLUID: int = Rules.NO_FLUID
const SURFACE_SHADER = preload("res://voxel3d/tamu3d_surface.gdshader")
const WATER_SHADER = preload("res://voxel3d/tamu3d_surface_water.gdshader")
const DETAIL_NAMES: Array[String] = ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]
var fixed_trial:=false
# Main-thread read-only lookup into the existing live/save authority.
var fixed_border_edits: Callable
var fixed_root: Node3D
var fixed_shader: Shader
# Experimental GL-only lookup. Original fixed shader remains the default.
var fixed_lookup_requested:=false
var fixed_lookup_shader: Shader
var fixed_hash_bake_shader: Shader
const FIXED_LOOKUP_PALETTE: Array[int]=[105,115,68,105,115,68,116,86,62,115,117,109,97,87,68,82,84,94,77,98,65,140,114,80,151,144,84,152,108,80,181,163,123,150,146,135,145,139,131,73,77,80,165,161,139,164,138,101,98,110,77,54,57,58,135,101,78,102,135,122,118,159,166,54,52,62,216,222,219,148,186,196,116,119,115,0,0,0]
var fixed_pages: Dictionary={}
var fixed_indices:=PackedInt32Array()
var view_syncs:=0
var view_sync_skips:=0
var last_view_anchor:=Vector2(INF,INF)
var last_view_radius:=-1.0
var last_collision_radius:=-1.0
var terrain: Node3D
var focus: Node3D
var assigned_camera: Camera3D
var origin_sector := Vector2i.ZERO
var integration_origin_locked:=false
var legacy_palette:=false
# The real game uses exact analytic terrain queries; isolated #4 probes retain native collision.
var native_collision_enabled:=true
var restrict_pages:=false
var allowed_pages: Dictionary={}
var anchor_m := Vector3.ZERO
var visual_radius: float = 38.0
var collision_radius: float = 16.0
var epoch: int = 0
var parked: bool = false
var disposed: bool = false
var pages: Dictionary = {}
var active: Dictionary = {}
var warm: Array[Vector2i] = []
var queue: Array[Dictionary] = []
var water_nodes: Dictionary = {}
var materials: Texture2DArray
var water_material: ShaderMaterial
var collision_dirty: bool = true
var ready_after_frame: int = 0
var last_revision: int = -1
var last_collision_snap := Vector2i(2147483647,2147483647)
var counters: Dictionary = {"publishes":0,"stale":0,"evictions":0,"warm_hits":0,"max_cached":0,"publish_peak_us":0,"edit_us":0,"full_edit_us":0,"collision_shapes":0,"rebase_count":0,"native_resets":0,"native_region_peak":0}

func _ready() -> void:
	if not fixed_trial and not ClassDB.class_exists("Terrain3D"):
		push_error("A1 surface requires Terrain3D 1.1.0")
		return
	focus = Node3D.new()
	add_child(focus)
	water_material = ShaderMaterial.new()
	water_material.shader = WATER_SHADER
	if fixed_trial:
		fixed_root=Node3D.new()
		fixed_root.name="FixedSurfaceTrial"
		add_child(fixed_root)
		fixed_shader=make_fixed_shader(SURFACE_SHADER)
		fixed_lookup_requested=(bool(ProjectSettings.get_setting("tamu/fixed_surface_lookup",false)) or OS.get_cmdline_user_args().has("--fixed-surface-lookup")) and RenderingServer.get_current_rendering_method()=="gl_compatibility"
		for z: int in range(32):
			for x: int in range(32):
				var i:=z*33+x
				fixed_indices.append_array(PackedInt32Array([i,i+1,i+33,i+1,i+34,i+33]))
		water_material.set_shader_parameter("a1_origin_m",Vector2(origin_sector)*64.0)
	else: _create_native()

func renderer_ready() -> bool:
	return is_instance_valid(fixed_root) if fixed_trial else is_instance_valid(terrain)

# Exact production fragment/palette/detail logic. A page-owned R8 image
# eliminates the 25-entry per-fragment layer scan; vertices are world-fixed.
static func make_fixed_shader(source: Shader) -> Shader:
	var code:=source.code
	var start:=code.find("void vertex() {")
	var end:=code.find("void fragment()",start)
	var vertex: String="""void vertex() {
	v_camera_pos = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	v_vertex = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	v_vertex_xz_dist = 0.0;
	UV = v_vertex.xz * 2.0;
	UV2 = UV;
	a1_world_normal = normalize(mat3(MODEL_MATRIX)*NORMAL);
	VERTEX = (VIEW_MATRIX * vec4(v_vertex,1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL,0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT,0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL,0.0)).xyz);
}
"""
	if code.contains("varying float a1_probe_scale;"):
		vertex=vertex.replace("v_vertex_xz_dist = 0.0;","v_vertex_xz_dist = 0.0; a1_probe_scale=0.5;")
	code=code.substr(0,start)+vertex+code.substr(end)
	start=code.find("float a1_id(")
	end=code.find("float hash21(",start)
	code=code.substr(0,start)+"""uniform highp sampler2D fixed_ids : filter_nearest, repeat_disable;
uniform vec2 fixed_page_center;
float a1_id(vec2 local_xz) {
    ivec2 pixel=ivec2(clamp(floor((local_xz-fixed_page_center+vec2(32.0))/0.2),vec2(0.0),vec2(319.0)));
    return floor(texelFetch(fixed_ids,pixel,0).r*255.0+0.5);
}
"""+code.substr(end)
	var shader:=Shader.new()
	shader.code=code
	return shader

# One RGBA8 GPU lookup holds the broad R and grain G lattice hashes.
# Retain the original cubic interpolation, use hardware bilinear fetch.
# Full legal height range is included: edits never invalidate this lattice.
# Texture bytes are an estimate of retained color payload, not driver VRAM.
static func make_lookup_shader(source: Shader) -> Shader:
	var code:=source.code
	var start:=code.find("uniform highp sampler2D fixed_ids")
	var end:=code.find("// Varyings & Types",start)
	assert(start>=0 and end>start)
	code=code.substr(0,start)+"""uniform highp sampler2D fixed_color_ids : filter_nearest, repeat_disable;
uniform vec2 fixed_page_center;
uniform highp sampler2D fixed_hash_lattice : filter_linear, repeat_disable;
uniform vec2 fixed_broad_min;
uniform vec2 fixed_grain_min;
uniform vec2 fixed_hash_size;
vec4 a1_color_id(vec2 local_xz) {
    ivec2 pixel=ivec2(clamp(floor((local_xz-fixed_page_center+vec2(32.0))/0.2),vec2(0.0),vec2(319.0)));
    return texelFetch(fixed_color_ids,pixel,0);
}
vec2 a1_lattice_uv(vec2 p,vec2 origin) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return (i-origin+f+vec2(0.5))/fixed_hash_size;
}
"""+code.substr(end)
	assert(code.contains("float terrain_id=a1_id(v_vertex.xz);"))
	code=code.replace("float terrain_id=a1_id(v_vertex.xz);","vec4 cell=a1_color_id(v_vertex.xz);\n    float terrain_id=floor(cell.a*255.0+0.5);")
	code=code.replace("soft_noise(world_pos.xz*0.64)","textureLod(fixed_hash_lattice,a1_lattice_uv(world_pos.xz*0.64,fixed_broad_min),0.0).r")
	code=code.replace("soft_noise(world_pos.xz*5.2+world_pos.y*1.9)","textureLod(fixed_hash_lattice,a1_lattice_uv(world_pos.xz*5.2+world_pos.y*1.9,fixed_grain_min),0.0).g")
	code=code.replace("vec3 authored=palette_color(terrain_id);","vec3 authored=cell.rgb;")
	code=code.replace("vec3 matte=OUTPUT_IS_SRGB ? palette_color(terrain_id) : pow(palette_color(terrain_id),vec3(2.2));","vec3 matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));")
	code=code.replace("if (terrain_id>=17.0 && terrain_id<=21.0) matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));","")
	assert(not code.contains("hash21(") and not code.contains("soft_noise(") and not code.contains("palette_color("))
	var shader:=Shader.new()
	shader.code=code
	return shader

func _fixed_lookup_supported() -> bool:
	return fixed_trial and not legacy_palette and RenderingServer.get_current_rendering_method()=="gl_compatibility"

func set_fixed_lookup(on: bool) -> bool:
	if on and not _fixed_lookup_supported(): return false
	if fixed_lookup_requested==on: return true
	fixed_lookup_requested=on
	for k: Vector2i in fixed_pages.keys():
		if on: _start_fixed_lookup(k)
		else: _release_fixed_lookup(k)
	return true

func _lookup_color_ids(ids: PackedByteArray) -> ImageTexture:
	var rgba:=PackedByteArray()
	rgba.resize(ids.size()*4)
	for i: int in range(ids.size()):
		var id:=mini(int(ids[i]),25)
		var p:=id*3
		var q:=i*4
		rgba[q]=FIXED_LOOKUP_PALETTE[p]
		rgba[q+1]=FIXED_LOOKUP_PALETTE[p+1]
		rgba[q+2]=FIXED_LOOKUP_PALETTE[p+2]
		rgba[q+3]=id
	return ImageTexture.create_from_image(Image.create_from_data(320,320,false,Image.FORMAT_RGBA8,rgba))

func _start_fixed_lookup(k: Vector2i) -> void:
	if not _fixed_lookup_supported(): return
	var row: Dictionary=fixed_pages[k]
	if row.has("lookup_viewport"): return
	var started:=Time.get_ticks_usec()
	if fixed_lookup_shader==null: fixed_lookup_shader=make_lookup_shader(fixed_shader)
	if fixed_hash_bake_shader==null:
		fixed_hash_bake_shader=Shader.new()
		fixed_hash_bake_shader.code="""shader_type canvas_item;
render_mode unshaded,blend_disabled;
uniform vec2 broad_min;
uniform vec2 grain_min;
uniform vec2 lattice_size;
uniform vec2 broad_size;
float hash21(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*0.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
void fragment() {
    vec2 p=floor(UV*lattice_size);
    float b=0.0;
    if (all(lessThan(p,broad_size))) b=hash21(p+broad_min);
    COLOR=vec4(b,hash21(p+grain_min),0.0,1.0);
}
"""
	var mn:=Vector2(k)*64.0-Vector2.ONE*32.0
	var mx:=mn+Vector2.ONE*64.0
	# Guard both integer neighbours and float rounding at large world coords.
	var broad_min:=(mn*0.64).floor()-Vector2.ONE*4
	var broad_max:=(mx*0.64).ceil()+Vector2.ONE*4
	var grain_min:=(mn*5.2).floor()-Vector2.ONE*4
	var grain_max:=(mx*5.2+Vector2.ONE*(float(Rules.MAX_Y)*0.2*1.9)).ceil()+Vector2.ONE*4
	var dims:=Vector2i(grain_max-grain_min+Vector2.ONE)
	var vp:=SubViewport.new()
	vp.name="FixedHashLattice"
	vp.size=dims
	vp.disable_3d=true
	vp.use_hdr_2d=false
	vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
	vp.render_target_clear_mode=SubViewport.CLEAR_MODE_ONCE
	row.root.add_child(vp)
	var rect:=ColorRect.new()
	rect.size=Vector2(dims)
	var bake_mat:=ShaderMaterial.new()
	bake_mat.shader=fixed_hash_bake_shader
	bake_mat.set_shader_parameter("broad_min",broad_min)
	bake_mat.set_shader_parameter("grain_min",grain_min)
	bake_mat.set_shader_parameter("lattice_size",Vector2(dims))
	bake_mat.set_shader_parameter("broad_size",broad_max-broad_min+Vector2.ONE)
	rect.material=bake_mat
	vp.add_child(rect)
	row["lookup_viewport"]=vp
	row["lookup_color"]=_lookup_color_ids(pages[k].ids)
	row["lookup_dims"]=dims
	row["lookup_broad_min"]=broad_min
	row["lookup_grain_min"]=grain_min
	row["lookup_ready"]=false
	row["lookup_started"]=started
	row["lookup_cpu_us"]=Time.get_ticks_usec()-started
	fixed_pages[k]=row
	counters["lookup_builds"]=int(counters.get("lookup_builds",0))+1
	counters["lookup_cpu_total_us"]=int(counters.get("lookup_cpu_total_us",0))+int(row.lookup_cpu_us)
	counters["lookup_cpu_peak_us"]=maxi(int(counters.get("lookup_cpu_peak_us",0)),int(row.lookup_cpu_us))
	# No readback/stall; one offscreen draw, original shader until completion.
	# Godot compares bound callables by object/method for signal connections.
	# One callback handles all pending viewport draws in this frame.
	if not RenderingServer.frame_post_draw.is_connected(_finish_pending_fixed_lookups):
		RenderingServer.frame_post_draw.connect(_finish_pending_fixed_lookups,CONNECT_ONE_SHOT)
	vp.render_target_update_mode=SubViewport.UPDATE_ONCE

func _finish_pending_fixed_lookups() -> void:
	if not fixed_lookup_requested or disposed: return
	for k: Vector2i in fixed_pages.keys():
		var row: Dictionary=fixed_pages[k]
		if row.has("lookup_viewport") and not row.lookup_ready:
			_finish_fixed_lookup(k,row.lookup_viewport.get_instance_id())

func _finish_fixed_lookup(k: Vector2i,instance: int) -> void:
	if not fixed_lookup_requested or not fixed_pages.has(k): return
	var row: Dictionary=fixed_pages[k]
	if not row.has("lookup_viewport") or row.lookup_viewport.get_instance_id()!=instance: return
	var vp: SubViewport=row.lookup_viewport
	vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
	var mat: ShaderMaterial=row.mat
	mat.shader=fixed_lookup_shader
	# Explicitly rebind shared uniforms when the material changes shader.
	_bind_fixed_detail(mat)
	mat.set_shader_parameter("fixed_color_ids",row.lookup_color)
	mat.set_shader_parameter("fixed_hash_lattice",vp.get_texture())
	mat.set_shader_parameter("fixed_hash_size",Vector2(row.lookup_dims))
	mat.set_shader_parameter("fixed_broad_min",row.lookup_broad_min)
	mat.set_shader_parameter("fixed_grain_min",row.lookup_grain_min)
	_position_fixed(k)
	row["lookup_ready"]=true
	fixed_pages[k]=row
	counters["lookup_ready_peak_us"]=maxi(int(counters.get("lookup_ready_peak_us",0)),Time.get_ticks_usec()-int(row.lookup_started))

func _release_fixed_lookup(k: Vector2i) -> void:
	var row: Dictionary=fixed_pages[k]
	if not row.has("lookup_viewport"): return
	var mat: ShaderMaterial=row.mat
	mat.shader=fixed_shader
	_bind_fixed_detail(mat)
	mat.set_shader_parameter("fixed_ids",row.ids_texture)
	_position_fixed(k)
	row.lookup_viewport.free()
	for field: String in ["lookup_viewport","lookup_color","lookup_dims","lookup_broad_min","lookup_grain_min","lookup_ready","lookup_started","lookup_cpu_us"]: row.erase(field)
	fixed_pages[k]=row

func _bind_fixed_detail(mat: ShaderMaterial) -> void:
	for name: String in DETAIL_NAMES: mat.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
	mat.set_shader_parameter("terrain_v4",not legacy_palette)
	mat.set_shader_parameter("grass_detail_strength",1.0)
	mat.set_shader_parameter("grass_tile_metres",2.0)

func _create_native() -> void:
	terrain = ClassDB.instantiate("Terrain3D") as Node3D
	terrain.set("vertex_spacing",STEP)
	terrain.set("mesh_size",32)
	terrain.set("mesh_lods",4)
	terrain.set("tessellation_level",0)
	terrain.set("free_editor_textures",false)
	add_child(terrain)
	# Native change_region_size is a no-op until Terrain3DData exists.
	terrain.call("change_region_size",REGION)
	if int(terrain.get("region_size"))!=REGION:
		push_error("A1 native region size mismatch")
		return
	terrain.call("set_clipmap_target",focus)
	terrain.call("set_collision_target",focus)
	var m: Object = terrain.get("material")
	m.set("max_regions",128)
	m.set("world_background",0)
	m.set("auto_shader_enabled",false)
	m.set("shader_override",SURFACE_SHADER)
	m.set("shader_override_enabled",true)
	# Terrain3D injects checkered debug view whenever asset count is zero.
	# One valid native asset suppresses it; custom shader uses original detail PNGs.
	var asset: Object=ClassDB.instantiate("Terrain3DTextureAsset")
	var albedo:=Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	albedo.fill(Color(0.8,0.8,0.8,0.5))
	albedo.generate_mipmaps()
	var normal:=Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	normal.fill(Color(0.5,0.5,1.0,0.8))
	normal.generate_mipmaps()
	asset.set("albedo_texture",ImageTexture.create_from_image(albedo))
	asset.set("normal_texture",ImageTexture.create_from_image(normal))
	terrain.get("assets").call("set_texture_asset",0,asset)
	m.set("show_checkered",false)
	for name: String in DETAIL_NAMES:
		m.call("set_shader_param",name,load("res://voxel3d/"+name+".png"))
	m.call("set_shader_param","terrain_v4",not legacy_palette)
	m.call("set_shader_param","diagnostic_simple",false)
	m.call("set_shader_param","grass_detail_strength",1.0)
	m.call("set_shader_param","grass_tile_metres",2.0)
	if is_instance_valid(assigned_camera): terrain.call("set_camera",assigned_camera)
	var c: Object = terrain.get("collision")
	c.set("mode",1 if native_collision_enabled else 0)
	c.set("shape_size",16)
	c.set("radius",ceili(collision_radius/STEP))
	c.set("layer",1 if native_collision_enabled else 0)
	c.set("mask",1)

func set_camera(camera: Camera3D) -> void:
	assigned_camera=camera
	if is_instance_valid(terrain): terrain.call("set_camera",camera)

static func sector_for_world(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x+32.0)/64.0),floori((p.y+32.0)/64.0))

func local_position(p: Vector3) -> Vector3:
	return p-Vector3(origin_sector.x*64.0,0,origin_sector.y*64.0)

static func _base_sample(sources: Dictionary, p: Vector2i) -> float:
	if sources.has(Vector2i.ZERO) and bool(sources[Vector2i.ZERO].get("legacy")):
		var legacy_source: Object=sources[Vector2i.ZERO]
		var local:=Vector2i(clampi(p.x,-160,159),clampi(p.y,-160,159))
		var raw: float=legacy_source.call("raw_height_m",local)
		return clampf(raw,0.4,S.MAX_HEIGHT*0.2) if is_finite(raw) else float(legacy_source.call("base_height",local))*0.2
	var sector := Vector2i(floori(float(p.x+160)/320.0),floori(float(p.y+160)/320.0))
	if not sources.has(sector): return NAN
	var source: Object = sources[sector]
	var local := p-sector*320
	var h: float = source.call("raw_height_m",local)
	var base: int = source.call("base_height",local)
	var id: int = source.call("surface_type",local,base)
	if id==23: return base*0.2
	return clampf(h,0.4,float(Rules.MAX_Y-1)*0.2)

static func _smooth(sources: Dictionary, at: Vector2) -> float:
	var g := at/0.2-Vector2.ONE*0.5
	var p := Vector2i(floori(g.x),floori(g.y))
	var t := g-Vector2(p)
	return lerpf(lerpf(_base_sample(sources,p),_base_sample(sources,p+Vector2i.RIGHT),t.x),lerpf(_base_sample(sources,p+Vector2i.DOWN),_base_sample(sources,p+Vector2i.ONE),t.x),t.y)

## CPU-only, worker-safe. facts = dictionary of immutable A2 pages keyed by
## global sector (self, west, north, NW halo required). edits = local nav sparse keys.
## No source object retained in returned page. No scene/RenderingServer access here.
static func prepare_page(facts: Dictionary, edits: Dictionary, layer: String, sector: Vector2i, page_epoch: int,with_fixed_edge: bool=false) -> Dictionary:
	if layer!="surface" or not S.valid_sector(sector) or not facts.has(sector): return {}
	var source: Object = facts[sector]
	var legacy: bool=source.get("legacy")
	if source.get("cave") or source.get("voxel_origin")!=sector*320 or (legacy and sector!=Vector2i.ZERO): return {}
	if not legacy:
		for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i(-1,-1)]:
			if not facts.has(sector+d): return {}
	var base: PackedByteArray = source.get("base_levels")
	var ids: PackedByteArray = source.get("land_types")
	var fluid: PackedInt32Array = source.get("fluid_levels")
	if base.size()!=102400 or ids.size()!=102400 or (not legacy and fluid.size()!=102400): return {}
	if legacy:
		fluid=PackedInt32Array()
		fluid.resize(102400)
		fluid.fill(NO_FLUID)
	for k: Variant in edits:
		if absi(int(edits[k]))>1: return {}
	var heights := PackedFloat32Array()
	heights.resize(SIDE*SIDE)
	for z: int in range(SIDE):
		for x: int in range(SIDE):
			var at := Vector2(sector)*64.0-Vector2.ONE*32.0+Vector2(x,z)*STEP
			var y := _smooth(facts,at)
			if not is_finite(y): return {}
			heights[z*SIDE+x]=y
	var page: Dictionary={"sector":sector,"epoch":page_epoch,"revision":-1,"base":base.duplicate(),"ids":ids.duplicate(),"fluid":fluid.duplicate(),"smooth":heights,"edits":edits.duplicate(true)}
	page["legacy"]=legacy
	page["limit"]=int(source.call("height_limit"))
	if legacy:
		page["legacy_land"]=ids.duplicate()
		for z: int in range(320):
			for x: int in range(320):
				var v:=Vector2i(x-160,z-160)
				page.ids[z*320+x]=source.call("surface_type",v,_column_height(page,x,z))
	page["region_heights"]=_region_buffers(page)
	if with_fixed_edge:
		# Positive edge and one forward-normal sample: exact procedural 50cm
		# samples from 4-deep immutable neighbour halos (including diagonals).
		# A resident edited neighbour always overrides this unloaded-edge fallback.
		var edge:=PackedFloat32Array()
		edge.resize(2*130+2*128)
		for z: int in range(130):
			for x: int in range(128,130):
				var v:=_fixed_edge_value(facts,sector,x,z)
				if not is_finite(v): return {}
				edge[z*2+x-128]=v
		for z: int in range(128,130):
			for x: int in range(128):
				var v:=_fixed_edge_value(facts,sector,x,z)
				if not is_finite(v): return {}
				edge[260+(z-128)*128+x]=v
		page["fixed_edge"]=edge
	page["halo"]=_water_halo(facts,sector,legacy)
	page["water_rows"]=[]
	_init_water_cache(page)
	page["water"]=_water_data(page)
	return page

static func _fixed_edge_value(facts: Dictionary,sector: Vector2i,x: int,z: int) -> float:
	var at:=Vector2(sector)*64.0-Vector2.ONE*32.0+Vector2(x,z)*STEP
	var owner:=sector_for_world(at)
	var raw:=_smooth(facts,at)
	if not is_finite(raw): return NAN
	# Keep raw immutable samples; unloaded-owner edits are read from the
	# existing live/save authority at use time, never baked into a stale halo.
	return raw

static func _column_height(page: Dictionary, x: int, z: int) -> int:
	var nav := Vector2i(floori(float(x-160)/4.0),floori(float(z-160)/4.0))
	return clampi(int(page.base[z*320+x])+int(page.edits.get(S.key(nav),0)),1,int(page.get("limit",Rules.MAX_Y)))

static func _water_halo(facts: Dictionary, sector: Vector2i, legacy: bool=false) -> Dictionary:
	var result: Dictionary={}
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var src: Object=facts.get(sector+d)
		var strip:=PackedInt32Array()
		strip.resize(320)
		if legacy:
			strip.fill(NO_FLUID)
			result[d]=strip
			continue
		for i: int in range(320):
			var cell:=Vector2i(i-160,i-160)
			if d.x!=0: cell.x=159 if d.x<0 else -160
			else: cell.y=159 if d.y<0 else -160
			strip[i]=src.call("fluid_at",cell,src.call("height_at",cell))
		result[d]=strip
	return result

static func _init_water_cache(page: Dictionary) -> void:
	var levels:=PackedInt32Array()
	levels.resize(322*322)
	levels.fill(NO_FLUID)
	var depths:=PackedByteArray()
	depths.resize(320*320)
	var base: PackedByteArray=page.base
	var ids: PackedByteArray=page.ids
	var fluid: PackedInt32Array=page.fluid
	var edits: Dictionary=page.edits
	for z: int in range(320):
		var row:=z*320
		var padded:=(z+1)*322+1
		for x: int in range(320):
			var i:=row+x
			var h:=int(base[i])
			if not edits.is_empty():
				var n:=Vector2i(floori(float(x-160)/4.0),floori(float(z-160)/4.0))
				h+=int(edits.get(S.key(n),0))
			h=clampi(h,1,int(page.get("limit",Rules.MAX_Y)))
			var level:=int(fluid[i])
			if bool(page.get("legacy",false)):
				level=S.WATER_HEIGHT if h<=S.WATER_HEIGHT else NO_FLUID
			elif level==NO_FLUID and h<Rules.SEA and int(ids[i])!=23: level=Rules.SEA
			if level!=NO_FLUID and (absi(level)>h or bool(page.get("legacy",false))):
				levels[padded+x]=level
				depths[i]=clampi(absi(level)-h+1,0,4)
	for i: int in range(320):
		levels[(i+1)*322]=page.halo[Vector2i.LEFT][i]
		levels[(i+1)*322+321]=page.halo[Vector2i.RIGHT][i]
		levels[i+1]=page.halo[Vector2i.UP][i]
		levels[321*322+i+1]=page.halo[Vector2i.DOWN][i]
	page["wet_levels"]=levels
	page["wet_depths"]=depths

static func _refresh_water_columns(page: Dictionary,x0: int,z0: int) -> void:
	var levels: PackedInt32Array=page.wet_levels
	var depths: PackedByteArray=page.wet_depths
	for z: int in range(z0,z0+4):
		for x: int in range(x0,x0+4):
			var i:=z*320+x
			var h:=_column_height(page,x,z)
			var level:=int(page.fluid[i])
			if bool(page.get("legacy",false)):
				level=S.WATER_HEIGHT if h<=S.WATER_HEIGHT else NO_FLUID
			else:
				if level==NO_FLUID and h<Rules.SEA and int(page.ids[i])!=23: level=Rules.SEA
				if level==NO_FLUID or absi(level)<=h: level=NO_FLUID
			levels[(z+1)*322+x+1]=level
			depths[i]=0 if level==NO_FLUID else clampi(absi(level)-h+1,0,4)
	page.wet_levels=levels
	page.wet_depths=depths

static func _fluid(page: Dictionary,x: int,z: int) -> int:
	if x< -1 or x>320 or z< -1 or z>320: return NO_FLUID
	return page.wet_levels[(z+1)*322+x+1]

static func _set_halo(page: Dictionary,d: Vector2i,strip: PackedInt32Array) -> void:
	page.halo[d]=strip
	var levels: PackedInt32Array=page.wet_levels
	for i: int in range(320):
		var x:=0 if d.x<0 else (321 if d.x>0 else i+1)
		var z:=0 if d.y<0 else (321 if d.y>0 else i+1)
		levels[z*322+x]=strip[i]
	page.wet_levels=levels

static func _water_row(page: Dictionary,z: int) -> Dictionary:
	var vertices:=PackedVector3Array()
	var colors:=PackedColorArray()
	var x: int=0
	var wet: int=0
	var levels: PackedInt32Array=page.wet_levels
	var depths: PackedByteArray=page.wet_depths
	var padded:=(z+1)*322+1
	var row:=z*320
	var styles:=PackedByteArray()
	styles.resize(320)
	for i: int in range(320):
		var j:=padded+i
		var level:=levels[j]
		if level==NO_FLUID: continue
		var edge: bool=levels[j-1]!=level or levels[j+1]!=level or levels[j-322]!=level or levels[j+322]!=level
		styles[i]=int(depths[row+i])+(8 if edge else 0)
	while x<320:
		var level:=levels[padded+x]
		if level==NO_FLUID:
			x+=1
			continue
		var first:=x
		var code:=int(styles[x])
		x+=1
		while x<320 and levels[padded+x]==level and int(styles[x])==code: x+=1
		var style:=Color(float(code&7)/4.0,1.0 if (code&8)!=0 else 0.0,1.0 if level<0 else 0.0)
		var y:=float(absi(level))*0.2+0.025
		var a:=Vector3((first-160)*0.2,y,(z-160)*0.2)
		var b:=Vector3((x-160)*0.2,y,a.z)
		var c:=Vector3(b.x,y,a.z+0.2)
		var d:=Vector3(a.x,y,c.z)
		for point: Vector3 in [a,b,c,a,c,d]:
			vertices.append(point)
			colors.append(style)
		wet+=x-first
	return {"vertices":vertices,"colors":colors,"wet":wet}

static func _water_data(page: Dictionary,z0: int=0,z1: int=320) -> Dictionary:
	var rows: Array=page.water_rows
	if rows.size()!=320:
		rows.resize(320)
		z0=0
		z1=320
	for z: int in range(maxi(z0,0),mini(z1,320)): rows[z]=_water_row(page,z)
	var vertices:=PackedVector3Array()
	var colors:=PackedColorArray()
	var wet: int=0
	for row: Dictionary in rows:
		vertices.append_array(row.vertices)
		colors.append_array(row.colors)
		wet+=int(row.wet)
	var normals:=PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	return {"vertices":vertices,"colors":colors,"normals":normals,"wet":wet,"quads":vertices.size()/6.0}

func publish_page(page: Dictionary) -> bool:
	if disposed or parked or page.is_empty() or int(page.epoch)!=epoch or queue.size()>=MAX_QUEUE:
		counters.stale+=1
		return false
	# A producer hands off ownership; duplicate containers to protect pending revisions.
	var snapshot := page.duplicate(true)
	queue.append(snapshot)
	return true

static func _height(page: Dictionary,x: int,z: int) -> float:
	var nav := Vector2i(floori((x*STEP-32.0)/0.8+0.000001),floori((z*STEP-32.0)/0.8+0.000001))
	return clampf(float(page.smooth[z*SIDE+x])+int(page.edits.get(S.key(nav),0))*0.2,0.2,float(page.get("limit",Rules.MAX_Y))*0.2)

static func _region_buffers(page: Dictionary) -> Array:
	var buffers: Array=[]
	for rz: int in range(2):
		for rx: int in range(2):
			var heights:=PackedFloat32Array()
			heights.resize(REGION*REGION)
			for z: int in range(REGION):
				for x: int in range(REGION):
					heights[z*REGION+x]=_height(page,rx*REGION+x,rz*REGION+z)
			buffers.append(heights)
	return buffers

func _region_base(sector: Vector2i) -> Vector2i:
	return (sector-origin_sector)*2-Vector2i.ONE

func _install_page(sector: Vector2i) -> void:
	if fixed_trial:
		_install_fixed(sector)
		return
	var page: Dictionary=pages[sector]
	var base := _region_base(sector)
	var data: Object=terrain.get("data")
	for rz: int in range(2):
		for rx: int in range(2):
			var heights: PackedFloat32Array=page.region_heights[rz*2+rx]
			var heightmap := Image.create_from_data(REGION,REGION,false,Image.FORMAT_RF,heights.to_byte_array())
			var loc := base+Vector2i(rx,rz)
			var region: Object=data.call("add_region_blank",loc,false)
			if region==null or int(region.get("region_size"))!=REGION:
				push_error("A1 native blank region size mismatch "+str(loc))
				return
			region.set("height_map",heightmap)
			var actual: Image=region.get("height_map")
			if actual.get_size()!=Vector2i(REGION,REGION) or actual.get_data()!=heightmap.get_data():
				push_error("A1 height map upload mismatch "+str(loc))
				return
			region.set("edited",true)
			region.set("modified",true)
	active[sector]=true
	_install_water(sector)

func _install_water(sector: Vector2i) -> void:
	if water_nodes.has(sector):
		var old: Node3D=water_nodes[sector]
		remove_child(old)
		old.queue_free()
		water_nodes.erase(sector)
	var d: Dictionary=pages[sector].water
	if d.vertices.is_empty(): return
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=d.vertices
	arrays[Mesh.ARRAY_NORMAL]=d.normals
	arrays[Mesh.ARRAY_COLOR]=d.colors
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var node:=MeshInstance3D.new()
	node.mesh=mesh
	node.material_override=water_material
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position=Vector3((sector.x-origin_sector.x)*64.0,0,(sector.y-origin_sector.y)*64.0)
	add_child(node)
	water_nodes[sector]=node

func _remove_page(sector: Vector2i) -> void:
	if fixed_trial:
		if fixed_pages.has(sector):
			var row: Dictionary=fixed_pages[sector]
			row.root.free()
			fixed_pages.erase(sector)
	else:
		var data: Object=terrain.get("data")
		var base := _region_base(sector)
		for z: int in range(2):
			for x: int in range(2):
				data.call("remove_regionl",base+Vector2i(x,z),false)
	if water_nodes.has(sector):
		var node: Node3D=water_nodes[sector]
		remove_child(node)
		node.queue_free()
		water_nodes.erase(sector)
	active.erase(sector)

# Positive border ownership: east/south/SE own the shared lattice vertex.
# Read their current region buffer when resident (including warm edits).
func fixed_height(k: Vector2i,x: int,z: int) -> float:
	var owner:=k+Vector2i(x>>7,z>>7)
	var page: Dictionary=pages.get(owner,{})
	if not page.is_empty():
		var px:=x&127
		var pz:=z&127
		var buf: PackedFloat32Array=page.region_heights[(pz>>6)*2+(px>>6)]
		return buf[(pz&63)*64+(px&63)]
	var edge: PackedFloat32Array=pages[k].fixed_edge
	var raw: float=edge[z*2+x-128] if x>=128 else edge[260+(z-128)*128+x]
	var delta:=0
	if fixed_border_edits.is_valid():
		var edits: Dictionary=fixed_border_edits.call(owner)
		var nav:=Vector2i(floori(((x&127)*STEP-32.0)/0.8+0.000001),floori(((z&127)*STEP-32.0)/0.8+0.000001))
		delta=int(edits.get(S.key(nav),0))
	# Match _height() followed by the packed float32 region upload exactly.
	return PackedFloat32Array([clampf(raw+delta*0.2,0.2,float(Rules.MAX_Y)*0.2)])[0]

func _fixed_tile(k: Vector2i,tile: Vector2i,mat: ShaderMaterial) -> ArrayMesh:
	var verts:=PackedVector3Array()
	var normals:=PackedVector3Array()
	verts.resize(1089)
	normals.resize(1089)
	for z: int in range(33):
		for x: int in range(33):
			var gx:=tile.x*32+x
			var gz:=tile.y*32+z
			var y:=fixed_height(k,gx,gz)
			var hx:=fixed_height(k,gx+1,gz)
			var hz:=fixed_height(k,gx,gz+1)
			var i:=z*33+x
			verts[i]=Vector3(x*STEP,y,z*STEP)
			normals[i]=Vector3(y-hx,STEP,y-hz).normalized()
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=verts
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=fixed_indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,mat)
	return mesh

func _install_fixed(k: Vector2i) -> void:
	var page: Dictionary=pages[k]
	if not page.has("fixed_edge"):
		push_error("A1 fixed edge missing "+str(k))
		return
	var mat:=ShaderMaterial.new()
	mat.shader=fixed_shader
	_bind_fixed_detail(mat)
	var ids_texture:=ImageTexture.create_from_image(Image.create_from_data(320,320,false,Image.FORMAT_R8,page.ids))
	mat.set_shader_parameter("fixed_ids",ids_texture)
	var root:=Node3D.new()
	fixed_root.add_child(root)
	var tiles: Dictionary={}
	for z: int in range(4):
		for x: int in range(4):
			var tile:=Vector2i(x,z)
			var node:=MeshInstance3D.new()
			node.mesh=_fixed_tile(k,tile,mat)
			root.add_child(node)
			node.position=Vector3(x*16.0-32.0,0,z*16.0-32.0)
			tiles[tile]=node
	fixed_pages[k]={"root":root,"mat":mat,"tiles":tiles,"ids_texture":ids_texture}
	_position_fixed(k)
	active[k]=true
	_install_water(k)
	counters["fixed_tiles_built"]=int(counters.get("fixed_tiles_built",0))+16
	if fixed_lookup_requested: _start_fixed_lookup(k)

func _position_fixed(k: Vector2i) -> void:
	var row: Dictionary=fixed_pages[k]
	row.root.position=Vector3((k.x-origin_sector.x)*64.0,0,(k.y-origin_sector.y)*64.0)
	row.mat.set_shader_parameter("fixed_page_center",Vector2(k-origin_sector)*64.0)
	row.mat.set_shader_parameter("a1_origin_m",Vector2(origin_sector)*64.0)

# Only tiles whose positive halo depends on a published/edited neighbour.
# Page visibility/rebase does not touch geometry; actual edits update owner
# and its dependent western/northern borders.
func _fixed_changed(k: Vector2i,own: bool=false) -> void:
	for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.UP,Vector2i(-1,-1)]:
		if d==Vector2i.ZERO and not own: continue
		var key:=k+d
		if not fixed_pages.has(key): continue
		var row: Dictionary=fixed_pages[key]
		for tile: Vector2i in row.tiles:
			if d.x<0 and tile.x!=3: continue
			if d.y<0 and tile.y!=3: continue
			row.tiles[tile].mesh=_fixed_tile(key,tile,row.mat)
			counters["fixed_tiles_built"]=int(counters.get("fixed_tiles_built",0))+1

func _sync_fixed() -> void:
	var changed:=false
	for k: Vector2i in active.keys():
		if not _desired(k):
			_remove_page(k)
			changed=true
			warm.erase(k)
			warm.append(k)
	for k: Vector2i in pages:
		if _desired(k) and not active.has(k) and active.size()<MAX_ACTIVE:
			if warm.has(k): counters.warm_hits+=1
			warm.erase(k)
			_install_page(k)
			changed=changed or active.has(k)
		elif not active.has(k) and not warm.has(k): warm.append(k)
	while warm.size()>MAX_WARM:
		var victim: Vector2i=warm.pop_front()
		pages.erase(victim)
		_fixed_changed(victim)
		counters.evictions+=1
	focus.position=local_position(anchor_m)
	if changed: ready_after_frame=Engine.get_physics_frames()+2
	counters.max_cached=maxi(counters.max_cached,pages.size())

func _desired(sector: Vector2i) -> bool:
	if restrict_pages and not allowed_pages.has(sector): return false
	var center:=Vector2(sector)*64.0
	var anchor:=Vector2(anchor_m.x,anchor_m.z)
	var d: Vector2=(anchor-center).abs()-Vector2.ONE*32.0
	return maxf(d.x,d.y)<=visual_radius

func _refresh_materials() -> void:
	if fixed_trial:
		water_material.set_shader_parameter("a1_origin_m",Vector2(origin_sector)*64.0)
		return
	var images: Array[Image]=[]
	var keys:=PackedVector2Array()
	keys.resize(MAX_ACTIVE)
	var i: int=0
	for k: Vector2i in active:
		images.append(Image.create_from_data(320,320,false,Image.FORMAT_R8,pages[k].ids))
		keys[i]=Vector2(k-origin_sector)
		i+=1
	if images.is_empty(): images.append(Image.create_empty(320,320,false,Image.FORMAT_R8))
	materials=Texture2DArray.new()
	if materials.create_from_images(images)!=OK:
		push_error("A1 material ID array failed")
	var m: Object=terrain.get("material")
	m.call("set_shader_param","a1_material_ids",materials)
	m.call("set_shader_param","a1_page_keys",keys)
	m.call("set_shader_param","a1_page_count",active.size())
	m.call("set_shader_param","a1_origin_m",Vector2(origin_sector)*64.0)
	water_material.set_shader_parameter("a1_origin_m",Vector2(origin_sector)*64.0)

func _refresh_collision(full: bool=false) -> void:
	if not native_collision_enabled:
		ready_after_frame=Engine.get_physics_frames()+2
		collision_dirty=false
		return
	var c: Object=terrain.get("collision")
	if full: c.call("build")
	else: c.call("update",Vector2i(2147483647,2147483647),true)
	ready_after_frame=Engine.get_physics_frames()+2
	collision_dirty=false

# The legacy path is retained solely for the paired reset microbenchmark.
var diagnostic_mark_discarded_regions:=false

func _reset_native() -> void:
	# We discard the entire native object, so marking every region deleted
	# first is redundant. Keep explicit water-node teardown and active ownership.
	if diagnostic_mark_discarded_regions:
		for k: Vector2i in active.keys(): _remove_page(k)
	else:
		for node: Node3D in water_nodes.values():
			remove_child(node)
			node.queue_free()
		water_nodes.clear()
		active.clear()
	var old:=terrain
	old.get("collision").set("mode",0)
	remove_child(old)
	old.queue_free()
	_create_native()
	last_collision_snap=Vector2i(2147483647,2147483647)
	counters.native_resets+=1

func set_game_origin(sector: Vector2i) -> void:
	integration_origin_locked=true
	if sector==origin_sector: return
	if fixed_trial:
		origin_sector=sector
		for k: Vector2i in fixed_pages: _position_fixed(k)
		for k: Vector2i in water_nodes: water_nodes[k].position=Vector3((k.x-origin_sector.x)*64.0,0,(k.y-origin_sector.y)*64.0)
		_refresh_materials()
		counters.rebase_count+=1
		_sync_view()
		return
	var started:=Time.get_ticks_usec()
	var retained: Dictionary=terrain.get("data").call("get_regions_all")
	counters["rebase_retained_regions"]=retained.size()
	_reset_native()
	origin_sector=sector
	counters.rebase_count+=1
	_sync_view()
	counters["rebase_peak_us"]=maxi(int(counters.get("rebase_peak_us",0)),Time.get_ticks_usec()-started)

func _sync_view() -> void:
	if not renderer_ready() or parked or disposed: return
	view_syncs+=1
	if fixed_trial:
		_sync_fixed()
		return
	var changed:=false
	for k: Vector2i in active.keys():
		if not _desired(k):
			_remove_page(k)
			warm.erase(k)
			warm.append(k)
			changed=true
	var next_origin := sector_for_world(Vector2(anchor_m.x,anchor_m.z))
	if not integration_origin_locked and ((next_origin-origin_sector).abs().x>=4 or (next_origin-origin_sector).abs().y>=4):
		# Remove nodes before changing the native coordinate system; reset the entire native object.
		_reset_native()
		origin_sector=next_origin
		counters.rebase_count+=1
		changed=true
	var native_data: Object=terrain.get("data")
	var native_all: Dictionary=native_data.call("get_regions_all")
	var pending_regions: int=0
	for k: Vector2i in pages.keys():
		if _desired(k) and not active.has(k): pending_regions+=4
	# Normal portrait keeps the proven 48-region retention cap. Wide view can
	# legitimately request 25 pages (100 active regions), below the native 128 limit.
	var retain_limit:=NATIVE_RETAIN_NORMAL if visual_radius<=48.0 else NATIVE_RETAIN_WIDE
	if native_all.size()+pending_regions>retain_limit:
		var reset_started:=Time.get_ticks_usec()
		counters["retention_reset_regions"]=native_all.size()
		_reset_native()
		counters["retention_reset_peak_us"]=maxi(int(counters.get("retention_reset_peak_us",0)),Time.get_ticks_usec()-reset_started)
		changed=true
	focus.position=local_position(anchor_m)
	for k: Vector2i in pages.keys():
		if _desired(k) and not active.has(k) and active.size()<MAX_ACTIVE:
			if warm.has(k): counters.warm_hits+=1
			warm.erase(k)
			_install_page(k)
			changed=true
	for k: Vector2i in pages.keys():
		if not active.has(k) and not warm.has(k): warm.append(k)
	while warm.size()>MAX_WARM:
		var victim: Vector2i=warm.pop_front()
		pages.erase(victim)
		counters.evictions+=1
	if changed:
		var data: Object=terrain.get("data")
		data.call("calc_height_range",true)
		data.call("update_maps",3,true,false)
		_refresh_materials()
		_refresh_collision(true)
	counters.max_cached=maxi(counters.max_cached,pages.size())
	var all_regions: Dictionary=terrain.get("data").call("get_regions_all")
	counters.native_region_peak=maxi(counters.native_region_peak,all_regions.size())

func _reconcile_water_neighbours(k: Vector2i) -> void:
	var page: Dictionary=pages[k]
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if not pages.has(k+d): continue
		var neighbour: Dictionary=pages[k+d]
		var own_strip:=PackedInt32Array()
		var other_strip:=PackedInt32Array()
		own_strip.resize(320)
		other_strip.resize(320)
		for i: int in range(320):
			own_strip[i]=_fluid(neighbour,319 if d.x<0 else (0 if d.x>0 else i),319 if d.y<0 else (0 if d.y>0 else i))
			other_strip[i]=_fluid(page,0 if d.x<0 else (319 if d.x>0 else i),0 if d.y<0 else (319 if d.y>0 else i))
		if own_strip!=page.halo[d]:
			_set_halo(page,d,own_strip)
			var z0:=0 if d.y<=0 else 319
			var z1:=320 if d.x!=0 else z0+1
			page.water=_water_data(page,z0,z1)
		if other_strip!=neighbour.halo[-d]:
			_set_halo(neighbour,-d,other_strip)
			var z0:=0 if d.y>=0 else 319
			var z1:=320 if d.x!=0 else z0+1
			neighbour.water=_water_data(neighbour,z0,z1)
			if active.has(k+d): _install_water(k+d)

func _process(_dt: float) -> void:
	if parked or disposed or not renderer_ready(): return
	if not queue.is_empty():
		var t:=Time.get_ticks_usec()
		var p: Dictionary=queue.pop_front()
		var k: Vector2i=p.sector
		if int(p.epoch)!=epoch or (pages.has(k) and int(p.revision)<int(pages[k].revision)):
			counters.stale+=1
		else:
			if active.has(k): _remove_page(k)
			pages[k]=p
			_reconcile_water_neighbours(k)
			_sync_view()
			if fixed_trial: _fixed_changed(k)
			counters.publishes+=1
		counters.publish_peak_us=maxi(counters.publish_peak_us,Time.get_ticks_usec()-t)

func set_view(p: Vector3, visual_radius_m: float, collision_radius_m: float) -> void:
	anchor_m=p
	visual_radius=clampf(visual_radius_m,0.0,MAX_VISUAL_RADIUS)
	collision_radius=clampf(collision_radius_m,8.0,40.0)
	if not renderer_ready() or parked or disposed: return
	if not native_collision_enabled:
		# Exact stationary XZ/radius fast path; publication/visibility/rebase
		# still call _sync_view explicitly. Y does not change page membership.
		var xz:=Vector2(p.x,p.z)
		if xz==last_view_anchor and visual_radius==last_view_radius:
			view_sync_skips+=1
			focus.position=local_position(anchor_m)
			return
		last_view_anchor=xz
		last_view_radius=visual_radius
		_sync_view()
		return
	var c: Object=terrain.get("collision")
	var r:=16
	while r<ceili(collision_radius/STEP): r*=2
	var changed: bool=int(c.get("radius"))!=r
	if changed: c.set("radius",r)
	_sync_view()
	c=terrain.get("collision")
	var snap:=Vector2i(roundi(focus.position.x/8.0),roundi(focus.position.z/8.0))
	if changed or snap!=last_collision_snap:
		last_collision_snap=snap
		c.call("update")
		ready_after_frame=Engine.get_physics_frames()+2

## Readiness is conservative: actual loaded page coverage with one-vertex halo,
## and a smaller inner disk of the native snapped collision window.
func is_ready(bounds_m: AABB, needs_collision: bool) -> bool:
	if parked or disposed or not renderer_ready() or Engine.get_physics_frames()<ready_after_frame: return false
	var a:=Vector2(bounds_m.position.x,bounds_m.position.z)-Vector2.ONE*STEP
	var b:=Vector2(bounds_m.end.x,bounds_m.end.z)+Vector2.ONE*STEP
	var lo:=sector_for_world(a)
	var hi:=sector_for_world(b)
	for z: int in range(lo.y,hi.y+1):
		for x: int in range(lo.x,hi.x+1):
			if not active.has(Vector2i(x,z)): return false
	if needs_collision:
		for point: Vector2 in [a,b,Vector2(a.x,b.y),Vector2(b.x,a.y)]:
			if point.distance_to(Vector2(anchor_m.x,anchor_m.z))>maxf(0.0,collision_radius-6.0): return false
	return true

## Called only AFTER world accepted the authoritative delta. No gameplay decisions,
## inventory or save changes. delta is signed incremental +/-1, revision monotonic.
func apply_patch(nav_cell: Vector2i, delta: int, revision: int) -> bool:
	if parked or disposed or absi(delta)!=1 or revision<=last_revision: return false
	var k:=S.sector_at(nav_cell)
	if not pages.has(k) or not active.has(k): return false
	var page: Dictionary=pages[k]
	var local:=S.sector_local(nav_cell)
	var key:=S.key(local)
	var next: int=int(page.edits.get(key,0))+delta
	if absi(next)>1: return false
	var t:=Time.get_ticks_usec()
	if next==0: page.edits.erase(key)
	else: page.edits[key]=next
	page.revision=revision
	last_revision=revision
	var x0:=ceili((local.x*0.8+32.0)/STEP-0.00001)
	var z0:=ceili((local.y*0.8+32.0)/STEP-0.00001)
	var x1:=ceili(((local.x+1)*0.8+32.0)/STEP-0.00001)
	var z1:=ceili(((local.y+1)*0.8+32.0)/STEP-0.00001)
	var data: Object=null if fixed_trial else terrain.get("data")
	var base:=_region_base(k)
	var dirty: Dictionary={}
	for z: int in range(z0,z1):
		for x: int in range(x0,x1):
			if x<0 or z<0 or x>=SIDE or z>=SIDE: continue
			var pos:=Vector3((k.x-origin_sector.x)*64.0-32.0+x*STEP,0,(k.y-origin_sector.y)*64.0-32.0+z*STEP)
			var value:=_height(page,x,z)
			var idx: int=(z>>6)*2+(x>>6)
			var heights: PackedFloat32Array=page.region_heights[idx]
			heights[(z&63)*REGION+(x&63)]=value
			page.region_heights[idx]=heights
			if not fixed_trial:
				data.call("set_height",pos,value)
				dirty[base+Vector2i(x>>6,z>>6)]=true
	if fixed_trial:
		_fixed_changed(k,true)
	else:
		for loc: Vector2i in dirty:
			var region: Object=data.call("get_region",loc)
			region.set("edited",true)
			region.set("modified",true)
		data.call("calc_height_range",true)
		data.call("update_maps",0,false,false)
	_refresh_collision()
	counters.edit_us=Time.get_ticks_usec()-t
	# Water stays a separate exact 20cm mesh. Rebuild only when fluid membership/depth changes.
	var water_changed: bool=bool(page.get("legacy",false))
	if water_changed:
		for z: int in range(local.y*4+160,local.y*4+164):
			for x: int in range(local.x*4+160,local.x*4+164):
				var i:=z*320+x
				var h:=_column_height(page,x,z)
				var id: int=page.legacy_land[i]
				page.ids[i]=4 if h<=S.WATER_HEIGHT else (3 if id==4 else id)
		_refresh_materials()
	for z: int in range(local.y*4+160,local.y*4+164):
		for x: int in range(local.x*4+160,local.x*4+164):
			var i:=z*320+x
			if page.fluid[i]!=NO_FLUID or _column_height(page,x,z)<Rules.SEA+2: water_changed=true
	if water_changed:
		var row0:=local.y*4+160
		_refresh_water_columns(page,local.x*4+160,row0)
		page.water=_water_data(page,row0-1,row0+5)
		_install_water(k)
		# Border edits also change the adjacent page shoreline; update only touched rows.
		for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			if not pages.has(k+d): continue
			if (d.x<0 and local.x!=-40) or (d.x>0 and local.x!=39) or (d.y<0 and local.y!=-40) or (d.y>0 and local.y!=39): continue
			var neighbour: Dictionary=pages[k+d]
			var strip: PackedInt32Array=neighbour.halo[-d]
			var first:=local.y*4+160 if d.x!=0 else local.x*4+160
			for i: int in range(first,first+4):
				strip[i]=_fluid(page,0 if d.x<0 else (319 if d.x>0 else i),0 if d.y<0 else (319 if d.y>0 else i))
			_set_halo(neighbour,-d,strip)
			var nr0:=first if d.x!=0 else (319 if d.y<0 else 0)
			neighbour.water=_water_data(neighbour,nr0,nr0+(4 if d.x!=0 else 1))
			if active.has(k+d): _install_water(k+d)
	counters.full_edit_us=Time.get_ticks_usec()-t
	return true

# Exact old 20cm solid column support. This uses the page's authoritative
# immutable base and accepted edits, not interpolated visual heights.
# Coordinates are global; unavailable facts are NAN, never guessed.
func gameplay_height_voxel(v: Vector2i) -> float:
	if parked or disposed: return NAN
	var k:=Vector2i(floori(float(v.x+160)/320.0),floori(float(v.y+160)/320.0))
	if not active.has(k) or not pages.has(k): return NAN
	var local:=v-k*320+Vector2i(160,160)
	return _column_height(pages[k],local.x,local.y)*0.2

func gameplay_height(p: Vector3) -> float:
	return gameplay_height_voxel(S.voxel_at(p))

func visual_height(p: Vector3) -> float:
	if parked or disposed or not renderer_ready(): return NAN
	var k:=sector_for_world(Vector2(p.x,p.z))
	if not active.has(k): return NAN
	if fixed_trial:
		# Exact triangle interpolation of the candidate mesh (same diagonal
		# as _fixed_tile). Gameplay voxel facts remain unchanged.
		var uv:=(Vector2(p.x,p.z)-Vector2(k)*64.0+Vector2.ONE*32.0)/STEP
		var q:=Vector2i(floori(uv.x),floori(uv.y))
		var t:=uv-Vector2(q)
		var a:=fixed_height(k,q.x,q.y)
		var b:=fixed_height(k,q.x+1,q.y)
		var c:=fixed_height(k,q.x,q.y+1)
		var d:=fixed_height(k,q.x+1,q.y+1)
		return a+(b-a)*t.x+(c-a)*t.y if t.x+t.y<=1.0 else d+(c-d)*(1.0-t.x)+(b-d)*(1.0-t.y)
	return terrain.get("data").call("get_surface_height",local_position(p))

# Traverse the exact 20cm X/Z lattice; intersect each solid column's [0,h].
# First contact includes vertical risers as well as top faces. No second
# physics collider, no collision-layer changes. Unloaded intervals fail closed.
# This adapter is opt-in; caller combines object hits and analytic terrain hit.
func gameplay_ray(a: Vector3,b: Vector3,lookup: Callable=Callable()) -> Dictionary:
	var d:=b-a
	if d.length_squared()<1e-12: return {"status":"invalid"}
	var v:=S.voxel_at(a)
	var step:=Vector2i(int(signf(d.x)),int(signf(d.z)))
	var tx: float=INF
	var tz: float=INF
	var dx: float=INF
	var dz: float=INF
	if step.x!=0:
		tx=((v.x+(1 if step.x>0 else 0))*0.2-a.x)/d.x
		dx=0.2/absf(d.x)
	if step.y!=0:
		tz=((v.y+(1 if step.y>0 else 0))*0.2-a.z)/d.z
		dz=0.2/absf(d.z)
	var t: float=0.0
	var entry_normal:=Vector3.ZERO
	for i: int in range(4096):
		var h: float=lookup.call(v) if lookup.is_valid() else gameplay_height_voxel(v)
		if not is_finite(h): return {"status":"unready","t":t}
		var end:=minf(1.0,minf(tx,tz))
		var y:=a.y+d.y*t
		if y>=0.0 and y<=h:
			return {"status":"hit","position":a+d*t,"normal":entry_normal,"t":t,"voxel":v}
		if absf(d.y)>1e-10:
			var plane:=h if d.y<0.0 else 0.0
			var hit_t: float=(plane-a.y)/d.y
			if hit_t>=t-1e-7 and hit_t<=end+1e-7:
				return {"status":"hit","position":a+d*hit_t,"normal":Vector3.UP if d.y<0.0 else Vector3.DOWN,"t":hit_t,"voxel":v}
		if end>=1.0: return {"status":"clear"}
		t=end
		entry_normal=Vector3.ZERO
		if tx<=end+1e-8:
			v.x+=step.x
			tx+=dx
			entry_normal.x=-step.x
		if tz<=end+1e-8:
			v.y+=step.y
			tz+=dz
			entry_normal.z=-step.y
		entry_normal=entry_normal.normalized()
	return {"status":"unready","t":t}

func gameplay_los(a: Vector3,b: Vector3) -> bool:
	return gameplay_ray(a,b).status=="clear"

func park() -> void:
	if disposed or parked: return
	parked=true
	epoch+=1
	queue.clear()
	if is_instance_valid(terrain):
		terrain.hide()
		terrain.get("collision").set("mode",0)
	if is_instance_valid(fixed_root): fixed_root.hide()
	for node: Node3D in water_nodes.values(): node.hide()

func resume() -> void:
	if disposed or not parked: return
	parked=false
	if is_instance_valid(terrain):
		terrain.show()
		terrain.get("collision").set("mode",1)
		_sync_view()
		_refresh_collision(true)
	if is_instance_valid(fixed_root):
		fixed_root.show()
		_sync_view()
	for node: Node3D in water_nodes.values(): node.show()

func dispose() -> void:
	if disposed: return
	park()
	disposed=true
	pages.clear()
	active.clear()
	warm.clear()
	queue.clear()
	for node: Node3D in water_nodes.values(): node.queue_free()
	water_nodes.clear()
	if is_instance_valid(terrain): terrain.queue_free()
	if is_instance_valid(fixed_root): fixed_root.queue_free()
	fixed_pages.clear()

func statistics() -> Dictionary:
	var out:=counters.duplicate(true)
	out["active"]=active.size()
	out["warm"]=warm.size()
	out["queued"]=queue.size()
	out["cached"]=pages.size()
	out["epoch"]=epoch
	out["parked"]=parked
	out["fixed_trial"]=fixed_trial
	out["fixed_pages"]=fixed_pages.size()
	out["lookup_requested"]=fixed_lookup_requested
	out["lookup_ready_pages"]=0
	out["lookup_pending_pages"]=0
	out["lookup_color_payload_bytes"]=0
	out["lookup_lattice_pixels"]=0
	for row: Dictionary in fixed_pages.values():
		if not row.has("lookup_viewport"): continue
		out["lookup_ready_pages"]+=int(row.lookup_ready)
		out["lookup_pending_pages"]+=int(not row.lookup_ready)
		out["lookup_lattice_pixels"]+=int(row.lookup_dims.x)*int(row.lookup_dims.y)
		out["lookup_color_payload_bytes"]+=320*320*4+int(row.lookup_dims.x)*int(row.lookup_dims.y)*4
	out["view_syncs"]=view_syncs
	out["view_sync_skips"]=view_sync_skips
	out["origin_sector"]=str(origin_sector)
	out["last_revision"]=last_revision
	if is_instance_valid(terrain):
		var rid: RID=terrain.get("collision").call("get_rid")
		out["collision_shapes"]=PhysicsServer3D.body_get_shape_count(rid) if rid.is_valid() else 0
		var native_all: Dictionary=terrain.get("data").call("get_regions_all")
		out["native_regions_retained"]=native_all.size()
	return out
