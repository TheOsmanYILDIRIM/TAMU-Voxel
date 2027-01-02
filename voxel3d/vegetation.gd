extends Node3D
## B01–B03. Immutable ground cards, sparse swept-contact index, bounded shared
## curved mesh pool. No physics, per-plant nodes, save entries or dynamic shadows.
const S = preload("res://voxel3d/scale.gd")
const ATLAS = preload("res://voxel3d/vegetation_atlas.png")
const STEP := 0.4
const REGION_CELLS := 16
const RECOVERY := 4.0
const TICK := 1.0 / 12.0
const POOL_LIMIT := 128
const ASPECTS := [1.53,1.18,1.57,1.41,1.41,0.66,0.68,0.67,0.68,0.69,0.96,1.05,1.03,1.07,0.96]
var records: Dictionary = {}
var batches: Dictionary = {}
var active: Dictionary = {}
# Temporary forage removal, bounded and shared; no permanent per-plant save state.
const GRAZE_LIMIT := 128
const REGROW_SECONDS := 60.0
var grazed: Dictionary = {}
var active_keys: Array[Vector2i] = []
var previous: Dictionary = {}
var plant_count := 0
var family_counts := [0,0,0]
var peak_active := 0
var checked_last := 0
var static_mesh: ArrayMesh
var curved_mesh: ArrayMesh
var pool: MultiMesh
var pool_node: MultiMeshInstance3D
var shadow_mesh: PlaneMesh
var elapsed := 0.0
var tick_accum := 0.0
var patches := FastNoiseLite.new()
var palettes := FastNoiseLite.new()
var world_ref: Variant
var build_cursor := 100
static var bulk_default:=false
# Opt-in diagnostic candidate; the accepted 4-triangle cards are default.
static var silhouette_default:=false
static var tight_default:=false
static var tight_profiles:=PackedVector4Array()
const TIGHT_MIPS:=10
var tight_cards:=false
static var render_batch_cells_default:=REGION_CELLS
static var silhouette_profiles:=PackedVector2Array()
const SILHOUETTE_SEGMENTS:=3
var silhouette_cards:=false
var render_batch_cells:=REGION_CELLS
var silhouette_area_ratio:=1.0

# Derive conservative coverage from every mip of the actual lossless atlas.
# A bilinear/trilinear result >= .45 requires at least one supporting texel
# >= .45. Its footprint extends one texel from the center in both axes.
# Every band's two boundaries contain the full band footprint, so remapping
# UV and XY together preserves the original sampled plane without clipping.
static func atlas_profiles() -> PackedVector2Array:
	if silhouette_profiles.size()==15*(SILHOUETTE_SEGMENTS+1): return silhouette_profiles
	var image:=ATLAS.get_image()
	if image==null or image.get_format()!=Image.FORMAT_RGBA8 or image.get_size()!=Vector2i(640,384): return PackedVector2Array()
	var bytes:=image.get_data()
	var bounds:=PackedVector2Array()
	for id: int in range(15):
		var bands:=PackedVector2Array()
		bands.resize(SILHOUETTE_SEGMENTS)
		for j: int in range(SILHOUETTE_SEGMENTS): bands[j]=Vector2(1,0)
		var offset:=Vector2(128*(id%5)+8.5,128*floori(float(id)/5.0)+8.5)
		for mip: int in range(image.get_mipmap_count()+1):
			var width:=maxi(1,640>>mip)
			var height:=maxi(1,384>>mip)
			var base_byte:=image.get_mipmap_offset(mip)
			var first:=Vector2i((offset/Vector2(640,384)*Vector2(width,height)-Vector2.ONE*2.0).floor()).max(Vector2i.ZERO)
			var last:=Vector2i(((offset+Vector2.ONE*111.0)/Vector2(640,384)*Vector2(width,height)+Vector2.ONE*2.0).ceil()).min(Vector2i(width-1,height-1))
			for y: int in range(first.y,last.y+1):
				var low_y:=((float(y)-0.5)*384.0/height-offset.y)/111.0-0.001
				var high_y:=((float(y)+1.5)*384.0/height-offset.y)/111.0+0.001
				if high_y<0.0 or low_y>1.0: continue
				for x: int in range(first.x,last.x+1):
					if bytes[base_byte+(y*width+x)*4+3]<115: continue
					var lo:=clampf(((float(x)-0.5)*640.0/width-offset.x)/111.0-0.001,0.0,1.0)
					var hi:=clampf(((float(x)+1.5)*640.0/width-offset.x)/111.0+0.001,0.0,1.0)
					for j: int in range(SILHOUETTE_SEGMENTS):
						if high_y<float(j)/SILHOUETTE_SEGMENTS or low_y>float(j+1)/SILHOUETTE_SEGMENTS: continue
						bands[j]=Vector2(minf(bands[j].x,lo),maxf(bands[j].y,hi))
		for j: int in range(SILHOUETTE_SEGMENTS+1):
			var span:=Vector2(1,0)
			for band: int in [j-1,j]:
				if band<0 or band>=SILHOUETTE_SEGMENTS: continue
				if bands[band].x<=bands[band].y: span=Vector2(minf(span.x,bands[band].x),maxf(span.y,bands[band].y))
			if span.x>span.y: span=Vector2(0.499,0.501)
			bounds.append(span)
	silhouette_profiles=bounds
	return bounds
# Each level contains the cumulative bilinear support of all finer mips.
# Never alter the source atlas, threshold, or the original UV/position mapping.
static func atlas_tight_profiles() -> PackedVector4Array:
	if tight_profiles.size()==15*TIGHT_MIPS: return tight_profiles
	var image:=ATLAS.get_image()
	if image==null or image.get_format()!=Image.FORMAT_RGBA8 or image.get_size()!=Vector2i(640,384): return PackedVector4Array()
	var bytes:=image.get_data()
	var result:=PackedVector4Array()
	for id: int in range(15):
		var rect:=Vector4(1,1,0,0)
		var offset:=Vector2(128*(id%5)+8.5,128*floori(float(id)/5.0)+8.5)
		for mip: int in range(TIGHT_MIPS):
			if mip>image.get_mipmap_count():
				result.append(Vector4(0,0,1,1))
				continue
			var width:=maxi(1,640>>mip)
			var height:=maxi(1,384>>mip)
			var base_byte:=image.get_mipmap_offset(mip)
			var scale:=Vector2(640.0/width,384.0/height)
			var first:=Vector2i((offset/scale-Vector2.ONE*2.0).floor()).max(Vector2i.ZERO)
			var last:=Vector2i(((offset+Vector2.ONE*111.0)/scale+Vector2.ONE*2.0).ceil()).min(Vector2i(width-1,height-1))
			for y: int in range(first.y,last.y+1):
				for x: int in range(first.x,last.x+1):
					# 114 is deliberately conservative at the .45 threshold.
					if bytes[base_byte+(y*width+x)*4+3]<114: continue
					var lo:=((Vector2(x,y)-Vector2.ONE*0.5)*scale-offset)/111.0-Vector2.ONE*0.002
					var hi:=((Vector2(x,y)+Vector2.ONE*1.5)*scale-offset)/111.0+Vector2.ONE*0.002
					if lo.x>1.0 or lo.y>1.0 or hi.x<0.0 or hi.y<0.0: continue
					rect=Vector4(minf(rect.x,clampf(lo.x,0,1)),minf(rect.y,clampf(lo.y,0,1)),maxf(rect.z,clampf(hi.x,0,1)),maxf(rect.w,clampf(hi.y,0,1)))
			result.append(rect if rect.x<rect.z and rect.y<rect.w else Vector4(0,0,1,1))
	tight_profiles=result
	return result

var bulk_upload:=false
var publish_usec:=0
var publish_peak_usec:=0

static func card_mesh(segments: int, indexed: bool=false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for plane: int in range(2):
		var across := Vector3.RIGHT if plane == 0 else Vector3.BACK
		var normal := Vector3.BACK if plane == 0 else Vector3.LEFT
		for j: int in range(segments):
			var lo := float(j)/float(segments)
			var hi := float(j+1)/float(segments)
			for uv: Vector2 in [Vector2(0,1-lo),Vector2(1,1-lo),Vector2(1,1-hi),Vector2(0,1-lo),Vector2(1,1-hi),Vector2(0,1-hi)]:
				st.set_uv(uv)
				st.set_normal(normal)
				st.add_vertex(across*(uv.x-0.5)+Vector3.UP*(1.0-uv.y))
	if indexed: st.index()
	return st.commit()

# Row-major 3x4 transform, then RGBA custom data (Godot MultiMesh buffer).
static func write_transform(buffer: PackedFloat32Array, offset: int, tr: Transform3D) -> void:
	buffer[offset]=tr.basis.x.x; buffer[offset+1]=tr.basis.y.x; buffer[offset+2]=tr.basis.z.x; buffer[offset+3]=tr.origin.x
	buffer[offset+4]=tr.basis.x.y; buffer[offset+5]=tr.basis.y.y; buffer[offset+6]=tr.basis.z.y; buffer[offset+7]=tr.origin.y
	buffer[offset+8]=tr.basis.x.z; buffer[offset+9]=tr.basis.y.z; buffer[offset+10]=tr.basis.z.z; buffer[offset+11]=tr.origin.z

func build(world: Variant,incremental: bool=false) -> void:
	world_ref = world
	bulk_upload=bulk_default
	render_batch_cells=render_batch_cells_default if render_batch_cells_default in [4,8,16] else REGION_CELLS
	silhouette_cards=silhouette_default
	tight_cards=tight_default and not silhouette_cards
	publish_usec=0
	publish_peak_usec=0
	var material := ShaderMaterial.new()
	material.shader = preload("res://voxel3d/vegetation.gdshader")
	material.set_shader_parameter("atlas", ATLAS)
	var profiles:=atlas_profiles() if silhouette_cards else PackedVector2Array()
	silhouette_cards=silhouette_cards and profiles.size()==15*(SILHOUETTE_SEGMENTS+1)
	static_mesh = card_mesh(SILHOUETTE_SEGMENTS if silhouette_cards else 1,true)
	if silhouette_cards:
		var trimmed:=material.duplicate() as ShaderMaterial
		trimmed.set_shader_parameter("trim_cards",true)
		trimmed.set_shader_parameter("trim_bounds",profiles)
		static_mesh.surface_set_material(0,trimmed)
		var area:=0.0
		for id: int in range(15):
			for j: int in range(SILHOUETTE_SEGMENTS):
				var a:=profiles[id*(SILHOUETTE_SEGMENTS+1)+j]
				var b:=profiles[id*(SILHOUETTE_SEGMENTS+1)+j+1]
				area+=(a.y-a.x+b.y-b.x)*0.5/SILHOUETTE_SEGMENTS
		silhouette_area_ratio=area/15.0
	elif tight_cards:
		var tight:=atlas_tight_profiles()
		tight_cards=tight.size()==15*TIGHT_MIPS
		var cropped:=material.duplicate() as ShaderMaterial
		cropped.set_shader_parameter("tight_cards",tight_cards)
		if tight_cards: cropped.set_shader_parameter("tight_bounds",tight)
		static_mesh.surface_set_material(0,cropped)
	else:
		static_mesh.surface_set_material(0,material)
	curved_mesh = card_mesh(4,true)
	curved_mesh.surface_set_material(0,material)
	shadow_mesh = PlaneMesh.new()
	shadow_mesh.size=Vector2.ONE
	var shadow_material := ShaderMaterial.new()
	shadow_material.shader=preload("res://voxel3d/vegetation_shadow.gdshader")
	shadow_mesh.material=shadow_material
	pool_node=make_batch(curved_mesh,POOL_LIMIT,true)
	pool_node.name="TemporaryBentPlants"
	pool=pool_node.multimesh
	pool.visible_instance_count=0
	pool_node.hide()
	# Pool is visible only when it contains visible contacts. Conservative bounds.
	pool.custom_aabb=AABB(Vector3(-33,-1,-33),Vector3(66,60,66))
	patches.seed=world.seed_value+271
	patches.frequency=0.19
	palettes.seed=world.seed_value+272
	palettes.frequency=0.075
	build_cursor=0
	if not incremental:
		while not advance_build(100,1000000000): pass

# Spatial batches are published under a small per-frame budget. A single
# region is the minimum work unit and no expensive loop is run on activation.
func advance_build(max_regions: int=3,budget_usec: int=2500) -> bool:
	var began := Time.get_ticks_usec()
	var built := 0
	while build_cursor<100 and built<max_regions and (built==0 or Time.get_ticks_usec()-began<budget_usec):
		var p := Vector2i(build_cursor%10-5,int(build_cursor/10)-5)
		build_region(p)
		build_cursor+=1; built+=1
	return build_cursor>=100

func reset_contacts() -> void:
	for key: Vector2i in active_keys.duplicate(): release(key)
	previous.clear()

func make_batch(mesh: Mesh, count: int, custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_custom_data=custom
	mm.mesh=mesh
	mm.instance_count=count
	var node := MultiMeshInstance3D.new()
	node.multimesh=mm
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

static func custom_data(id: int, palette: int, direction: float = 0.0, amount: float = 0.0) -> Color:
	# Compatibility stores custom channels as 16-bit floats; shader decodes integer IDs by rounding.
	return Color(float(id)/255.0,float(palette)/255.0,fposmod(direction,TAU)/TAU,clampf(amount,0,1))

func build_region(region: Vector2i) -> void:
	var world: Variant=world_ref
	var rng := RandomNumberGenerator.new()
	rng.seed=world.sector_seed+region.x*73856093+region.y*19349663+789
	var keys: Array[Vector2i]=[]
	var data: Array[Dictionary]=[]
	for z: int in range(REGION_CELLS):
		for x: int in range(REGION_CELLS):
			var key := region*REGION_CELLS+Vector2i(x,z)
			var xz := (Vector2(key)+Vector2(0.5,0.5))*STEP+Vector2(rng.randf_range(-0.11,0.11),rng.randf_range(-0.11,0.11))
			var chance := rng.randf()
			var variant := rng.randi_range(0,4)
			var yaw := rng.randf_range(0,TAU)
			var size := rng.randf_range(0.82,1.18)
			var fern_chance := rng.randf()
			var p := Vector3(xz.x,0,xz.y)
			var nav := S.nav_at(p)
			var voxel := S.voxel_at(p)
			if not world.passable(nav) or world.reserved.has(nav) or world.wet_voxel(voxel): continue
			var h: int=world.voxel_height(voxel)
			if not world.generator.surface_type(voxel,h) in [1,6,8]: continue
			var global_xz: Vector2=xz+Vector2(world.sector)*S.SECTOR_METRES
			var field := patches.get_noise_2d(global_xz.x,global_xz.y)
			var family := 0
			if field>0.14 and chance<clampf((field-0.10)*3.1,0.0,0.9): family=1
			elif field< -0.10 and fern_chance<0.035: family=2
			elif chance>0.93: continue
			var id := family*5+variant
			var height := float([0.33,1.06,0.76][family])*size
			var width := height*float(ASPECTS[id])
			p.y=float(h)*S.VOXEL_M+0.004
			var palette := clampi(floori((palettes.get_noise_2d(global_xz.x,global_xz.y)*1.65+1.0)*2.5),0,4)
			var basis := Basis(Vector3.UP,yaw)*Basis.from_scale(Vector3(width,height,width))
			var tr := Transform3D(basis,p)
			keys.append(key)
			data.append({"transform":tr,"id":id,"family":family,"palette":palette,"yaw":yaw,"width":width,"height":height,"region":region,"slot":keys.size()-1})
			family_counts[family]+=1
	if keys.is_empty(): return
	if render_batch_cells==REGION_CELLS:
		_publish_batch(region,keys,data)
		return
	# Preserve the approved generator's original 16-cell RNG sequence.
	# Only render membership changes; records keep their original world keys.
	var groups: Dictionary={}
	for i: int in range(keys.size()):
		var key:=keys[i]
		var group:=Vector2i(floori(float(key.x)/render_batch_cells),floori(float(key.y)/render_batch_cells))
		if not groups.has(group): groups[group]={"keys":[],"data":[]}
		var row: Dictionary=groups[group]
		var item: Dictionary=data[i]
		item.region=group
		item.slot=row.keys.size()
		row.keys.append(key)
		row.data.append(item)
	for group: Vector2i in groups:
		var row: Dictionary=groups[group]
		var gkeys: Array[Vector2i]=[]
		var gdata: Array[Dictionary]=[]
		gkeys.assign(row.keys)
		gdata.assign(row.data)
		_publish_batch(group,gkeys,gdata)

func _publish_batch(region: Vector2i,keys: Array[Vector2i],data: Array[Dictionary]) -> void:
	var publish_start:=Time.get_ticks_usec()
	var cards := make_batch(static_mesh,keys.size(),true)
	var shadows := make_batch(shadow_mesh,keys.size(),false)
	cards.name="Plants_%d_%d" % [region.x,region.y]
	shadows.name="PlantShadows_%d_%d" % [region.x,region.y]
	batches[region]={"cards":cards,"shadows":shadows,"keys":keys}
	# Upload each immutable region once per MultiMesh, not three server calls
	# per plant. Keep a CPU copy of the shadow transform for forage restoration.
	var card_buffer := PackedFloat32Array()
	var shadow_buffer := PackedFloat32Array()
	if bulk_upload:
		card_buffer.resize(keys.size()*16)
		shadow_buffer.resize(keys.size()*12)
	var card_box := AABB()
	var shadow_box := AABB()
	for i: int in range(keys.size()):
		var item: Dictionary=data[i]
		var tr: Transform3D=item.transform
		records[keys[i]]=item
		var custom := custom_data(item.id,item.palette)
		if bulk_upload:
			write_transform(card_buffer,i*16,tr)
			card_buffer[i*16+12]=custom.r; card_buffer[i*16+13]=custom.g
			card_buffer[i*16+14]=custom.b; card_buffer[i*16+15]=custom.a
		else:
			cards.multimesh.set_instance_transform(i,tr)
			cards.multimesh.set_instance_custom_data(i,custom)
		var bounds: AABB=tr*static_mesh.get_aabb()
		card_box=bounds if i==0 else card_box.merge(bounds)
		var diameter: float=clampf(float(item.width)*0.76,0.08,0.34)
		# Keep the baked contact spot within its own 20cm terrain column.
		var vx := S.voxel_at(tr.origin)
		var vcenter := (Vector2(vx)+Vector2(0.5,0.5))*S.VOXEL_M
		var shadow_pos := Vector3(vcenter.x,tr.origin.y+0.003,vcenter.y)
		var shadow_tr:=Transform3D(Basis.from_scale(Vector3(minf(diameter,0.18),1,minf(diameter,0.18))),shadow_pos)
		item["shadow_transform"]=shadow_tr
		if bulk_upload: write_transform(shadow_buffer,i*12,shadow_tr)
		else: shadows.multimesh.set_instance_transform(i,shadow_tr)
		var sb: AABB=shadow_tr*shadow_mesh.get_aabb()
		shadow_box=sb if i==0 else shadow_box.merge(sb)
	# Hiding/restoring contacts never moves an instance beyond the original
	# region bounds. Fixed conservative AABBs avoid invalidation/recalculation.
	cards.multimesh.custom_aabb=card_box.grow(0.001)
	shadows.multimesh.custom_aabb=shadow_box.grow(0.001)
	if bulk_upload:
		cards.multimesh.buffer=card_buffer
		shadows.multimesh.buffer=shadow_buffer
	plant_count+=keys.size()
	var cost:=Time.get_ticks_usec()-publish_start
	publish_usec+=cost
	publish_peak_usec=maxi(publish_peak_usec,cost)

func rebuild_near(nav: Vector2i, extent: int) -> void:
	var first := Vector2(nav-Vector2i.ONE*extent)*S.NAV_M
	var last := Vector2(nav+Vector2i.ONE*(extent+1))*S.NAV_M
	var a := Vector2i(floori(first.x/(STEP*REGION_CELLS)),floori(first.y/(STEP*REGION_CELLS)))
	var b := Vector2i(floori((last.x-0.001)/(STEP*REGION_CELLS)),floori((last.y-0.001)/(STEP*REGION_CELLS)))
	for z: int in range(a.y,b.y+1):
		for x: int in range(a.x,b.x+1):
			var region := Vector2i(x,z)
			var split:=floori(float(REGION_CELLS)/render_batch_cells)
			for sz: int in range(split):
				for sx: int in range(split):
					var group:=region*split+Vector2i(sx,sz)
					if not batches.has(group): continue
					var batch: Dictionary=batches[group]
					for key: Vector2i in batch["keys"]:
						if active.has(key): release(key)
						family_counts[records[key].family]-=1
						grazed.erase(key)
						records.erase(key)
						plant_count-=1
					batch.cards.free()
					batch.shadows.free()
					batches.erase(group)
			if absi(x)<=5 and absi(z)<=5 and x<5 and z<5: build_region(region)

func visible_plant(item: Dictionary, camera: Camera3D) -> bool:
	if camera==null: return true
	var tr: Transform3D=item.transform
	return camera.is_position_in_frustum(tr.origin+Vector3.UP*float(item.height)*0.5)

func activate(key: Vector2i, direction: Vector2, strength: float) -> void:
	if grazed.has(key): return
	var item: Dictionary=records[key]
	if not active.has(key):
		if active_keys.size()>=POOL_LIMIT: return
		var index := active_keys.size()
		active_keys.append(key)
		active[key]={"slot":index,"until":elapsed+RECOVERY,"strength":strength,"angle":0.0,"last_custom":null}
		var cards: MultiMesh=batches[item.region].cards.multimesh
		var tr: Transform3D=item.transform
		cards.set_instance_transform(item.slot,Transform3D(Basis.from_scale(Vector3.ONE*0.00001),tr.origin))
		pool.set_instance_transform(index,tr)
		pool.visible_instance_count=active_keys.size()
		if index==0: pool_node.show()
	var entry: Dictionary=active[key]
	entry.until=elapsed+RECOVERY
	entry.strength=maxf(float(entry.strength),strength)
	# Convert a world-space outward heading to the card's local yaw frame.
	entry.angle=atan2(direction.y,direction.x)+float(item.yaw)
	peak_active=maxi(peak_active,active_keys.size())

func release(key: Vector2i) -> void:
	var item: Dictionary=records[key]
	var cards: MultiMesh=batches[item.region].cards.multimesh
	cards.set_instance_transform(item.slot,item.transform)
	var index: int=active[key].slot
	var last: Vector2i=active_keys.pop_back()
	active.erase(key)
	if last!=key:
		active_keys[index]=last
		active[last].slot=index
		var other: Dictionary=records[last]
		pool.set_instance_transform(index,other.transform)
		var other_entry: Dictionary=active[last]
		var amount := float(other_entry.strength)*smoothstep(0.0,RECOVERY,float(other_entry.until)-elapsed)
		var custom:=custom_data(other.id,other.palette,other_entry.angle,amount)
		pool.set_instance_custom_data(index,custom)
		other_entry["last_custom"]=custom
	pool.visible_instance_count=active_keys.size()
	if active_keys.is_empty(): pool_node.hide()

func contact_segment(from: Vector3, to: Vector3, camera: Camera3D) -> void:
	var a := Vector2(from.x,from.z)
	var b := Vector2(to.x,to.z)
	var motion := b-a
	var motion_sq:=motion.length_squared()
	if motion_sq<0.000225: return
	# Teleports/region switches are not swept across the world.
	if motion_sq>4.0: return
	var lo := a.min(b)-Vector2.ONE*0.95
	var hi := a.max(b)+Vector2.ONE*0.95
	for z: int in range(floori(lo.y/STEP),floori(hi.y/STEP)+1):
		for x: int in range(floori(lo.x/STEP),floori(hi.x/STEP)+1):
			var key := Vector2i(x,z)
			if not records.has(key): continue
			var item: Dictionary=records[key]
			if not visible_plant(item,camera): continue
			checked_last+=1
			var tr: Transform3D=item.transform
			var t := clampf((Vector2(tr.origin.x,tr.origin.z)-a).dot(motion)/motion_sq,0,1)
			if absf(tr.origin.y-lerpf(from.y,to.y,t))>0.45: continue
			var outward := Vector2(tr.origin.x,tr.origin.z)-(a+motion*t)
			var distance := outward.length()
			var reach := 0.30+float(item.width)*0.55
			if distance>=reach: continue
			if distance<0.001: outward=Vector2(-motion.y,motion.x).normalized() if posmod(x+z,2)==0 else Vector2(motion.y,-motion.x).normalized()
			else: outward/=distance
			var strength := clampf(1.0-distance/reach,0.25,1.0)
			# Tall grass opens laterally and never lies flat; short grass squashes more.
			activate(key,outward,strength)

# Look only at nearby existing grass cards, not arbitrary terrain colour.
func forage_key(at: Vector3,reach: float=0.38) -> Variant:
	var best := reach*reach
	var found: Variant=null
	var mid := Vector2i(floori(at.x/STEP),floori(at.z/STEP))
	for z: int in range(-2,3):
		for x: int in range(-2,3):
			var key := mid+Vector2i(x,z)
			if not records.has(key) or grazed.has(key): continue
			var item: Dictionary=records[key]
			if int(item["family"])>1: continue
			var tr: Transform3D=item["transform"]
			var d := Vector2(tr.origin.x-at.x,tr.origin.z-at.z).length_squared()
			if absf(tr.origin.y-at.y)<=0.24 and d<best:
				best=d; found=key
	return found

func pluck_grass(key: Vector2i,at: Vector3) -> bool:
	if grazed.size()>=GRAZE_LIMIT or not records.has(key) or grazed.has(key): return false
	var item: Dictionary=records[key]
	if int(item["family"])>1: return false
	var tr: Transform3D=item["transform"]
	if Vector2(tr.origin.x-at.x,tr.origin.z-at.z).length()>0.38 or absf(tr.origin.y-at.y)>0.24: return false
	if active.has(key): release(key)
	var cards: MultiMesh=batches[item["region"]]["cards"].multimesh
	var shadows: MultiMesh=batches[item["region"]]["shadows"].multimesh
	var slot := int(item["slot"])
	grazed[key]={"until":elapsed+REGROW_SECONDS,"shadow":item["shadow_transform"]}
	var hidden := Transform3D(Basis.from_scale(Vector3.ONE*0.00001),tr.origin)
	cards.set_instance_transform(slot,hidden)
	shadows.set_instance_transform(slot,hidden)
	return true

func regrow_grass() -> void:
	for key: Vector2i in grazed.keys():
		var entry: Dictionary=grazed[key]
		if float(entry["until"])>elapsed: continue
		if records.has(key):
			var item: Dictionary=records[key]
			var cards: MultiMesh=batches[item["region"]]["cards"].multimesh
			var shadows: MultiMesh=batches[item["region"]]["shadows"].multimesh
			var slot := int(item["slot"])
			cards.set_instance_transform(slot,item["transform"])
			shadows.set_instance_transform(slot,entry["shadow"])
		grazed.erase(key)

func contacts_due(delta: float) -> bool:
	return tick_accum+delta>=TICK

func tick(delta: float, actors: Dictionary, camera: Camera3D) -> void:
	elapsed+=delta
	tick_accum+=delta
	if tick_accum<TICK: return
	tick_accum=0.0
	regrow_grass()
	checked_last=0
	for id: Variant in previous.keys():
		if not actors.has(id): previous.erase(id)
	for id: Variant in actors:
		var pose: Vector3=actors[id]
		if previous.has(id): contact_segment(previous[id],pose,camera)
		previous[id]=pose
	for key: Vector2i in active_keys.duplicate():
		var item: Dictionary=records[key]
		var entry: Dictionary=active[key]
		var time_left: float=float(entry.until)-elapsed
		if time_left<=0.0 or not visible_plant(item,camera):
			release(key)
			continue
		var amount := float(entry.strength)*smoothstep(0.0,RECOVERY,time_left)
		var custom:=custom_data(item.id,item.palette,entry.angle,amount)
		if entry["last_custom"]!=custom:
			pool.set_instance_custom_data(entry.slot,custom)
			entry["last_custom"]=custom
