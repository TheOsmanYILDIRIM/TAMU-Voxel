extends Node3D
## Isolated 20cm cave cutaway. Facts remain owned by the caller (A2 sampler).
## No native voxel classes, new save state, edits or terrain resampling.
const S = preload("res://voxel3d/scale.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const CHUNK: int = 32
const DETAILS: Array[String] = ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]

class Builder:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var area: int = 0

	# An index is shared only for an identical integer-lattice position,
	# face normal and material. Triangle order/winding stays unchanged.
	var indexed: bool = false
	var collision_only: bool = false
	var vertex_keys: Dictionary = {}
	var faces := PackedVector3Array()

	func quad(a: Vector3,u: Vector3,v: Vector3,n: Vector3,id: int) -> void:
		var corners: Array[Vector3]=[a,a+u,a+u+v,a+v]
		var order := PackedInt32Array([0,1,2,0,2,3]) if u.cross(v).dot(n)<0.0 else PackedInt32Array([0,2,1,0,3,2])
		area+=roundi(u.length()*v.length())
		if collision_only:
			for i: int in order: faces.append(corners[i]*S.VOXEL_M)
			return
		var slots: Array[int]=[]
		var axis := 0 if n.x!=0 else (1 if n.y!=0 else 2)
		var face := axis*2+(1 if n[axis]>0 else 0)
		for point: Vector3 in corners:
			var key := Vector4i(roundi(point.x),roundi(point.y),roundi(point.z),face*32+id)
			if indexed and vertex_keys.has(key):
				slots.append(int(vertex_keys[key]))
				continue
			var slot := vertices.size()
			if indexed: vertex_keys[key]=slot
			slots.append(slot)
			vertices.append(point*S.VOXEL_M)
			normals.append(n)
			colors.append(Color(float(id)/255.0,0,0,1))
		for i: int in order: indices.append(slots[i])

	func rectangles(mask: PackedInt32Array,w: int,h: int,origin: Vector3,u: Vector3,v: Vector3,n: Vector3,top: bool=false) -> void:
		for y: int in range(h):
			var x := 0
			while x<w:
				var key := mask[y*w+x]
				if key==0:
					x+=1
					continue
				var width := 1
				while x+width<w and mask[y*w+x+width]==key: width+=1
				var height := 1
				while y+height<h:
					var same := true
					for dx: int in range(width):
						if mask[(y+height)*w+x+dx]!=key:
							same=false
							break
					if not same: break
					height+=1
				var a := origin+u*x+v*y
				if top: a.y=float(key>>5)
				quad(a,u*width,v*height,n,key&31)
				for dy: int in range(height):
					for dx: int in range(width): mask[(y+dy)*w+x+dx]=0
				x+=width

	func arrays() -> Array:
		var a: Array=[]
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=vertices
		a[Mesh.ARRAY_NORMAL]=normals
		a[Mesh.ARRAY_COLOR]=colors
		a[Mesh.ARRAY_INDEX]=indices
		return a

var facts: RefCounted
var page := Vector2i.ZERO
var epoch: int = -1
var chunks: Array[Dictionary]=[]
var water: MeshInstance3D
var parked: bool = false
var published: bool = false
var metrics: Dictionary={}
var visual_radius: float = 38.0
var collision_radius: float = 38.0
var anchor := Vector3.ZERO
var staging: bool = false
var staged: bool = false
var minimum_epoch: int = -1
var pending: Array = []
var pending_water: Dictionary = {}
var neighbor_facts: Dictionary = {}
var publish_samples: Array[int] = []
var staged_material: ShaderMaterial
var collision_ready_frame: int = 0
const DIRECTIONS: Array[Vector2i] = [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const MAX_CHUNKS_PER_PUMP: int = 2
const DEFAULT_BUDGET_US: int = 2000

# Neighbors are immutable cardinal snapshots, keyed by absolute sector.
# A closed standalone page retains its original outer wall. Linked pages
# expose only the taller column's riser, never two overlapping solid walls.
static func neighbor_source(source: RefCounted,p: Vector2i,neighbors: Dictionary) -> RefCounted:
	if S.valid_voxel(p): return source
	var d := Vector2i(floori(float(p.x+S.VOXEL_HALF)/S.SECTOR_VOXELS),floori(float(p.y+S.VOXEL_HALF)/S.SECTOR_VOXELS))
	return neighbors.get(Vector2i(source.voxel_origin)/S.SECTOR_VOXELS+d)

static func linked_height(source: RefCounted,p: Vector2i,neighbors: Dictionary) -> int:
	var other := neighbor_source(source,p,neighbors)
	if other==null: return 0
	return column_height(other,p+source.voxel_origin-other.voxel_origin)

static func column_height(source: RefCounted,p: Vector2i) -> int:
	return int(source.height_at(p)) if S.valid_voxel(p) else 0

# Pure packed arrays; worker-safe. Chunks own only their exposed faces.
# At internal chunk seams sample the same page, never emit internal walls.
static func cached_height(heights: PackedByteArray,p: Vector2i) -> int:
	var stride := S.SECTOR_VOXELS+2
	return int(heights[(p.y+S.VOXEL_HALF+1)*stride+p.x+S.VOXEL_HALF+1])

static func prepare_page(source: RefCounted,edits: Dictionary,layer: String,sector: Vector2i,revision: int,neighbors: Dictionary={},memory_mode: String="optimized") -> Dictionary:
	if memory_mode not in ["optimized","baseline","index_only","collision_only","direct"]: return {}
	var index_geometry := memory_mode in ["optimized","index_only"]
	var simplify_collision := memory_mode in ["optimized","collision_only"]
	if source==null or not source.cave or layer!="cave" or source.edits!=edits: return {}
	if not source.legacy and source.voxel_origin!=sector*S.SECTOR_VOXELS: return {}
	for key: Variant in neighbors:
		if not key is Vector2i or source.legacy: return {}
		var other: RefCounted=neighbors[key]
		if other==null or not other.cave or other.legacy or key-sector not in DIRECTIONS or other.voxel_origin!=key*S.SECTOR_VOXELS: return {}
	var start := Time.get_ticks_usec()
	var result: Array[Dictionary]=[]
	var total_triangles := 0
	var total_vertices := 0
	var total_area := 0
	var total_collision_triangles := 0
	var total_collision_bytes := 0
	var stride := S.SECTOR_VOXELS+2
	var heights := PackedByteArray()
	heights.resize(stride*stride)
	for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			heights[(z+S.VOXEL_HALF+1)*stride+x+S.VOXEL_HALF+1]=column_height(source,Vector2i(x,z))
	# Populate only cardinal halo samples; diagonal cells never own a face.
	for i: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		for p: Vector2i in [Vector2i(-S.VOXEL_HALF-1,i),Vector2i(S.VOXEL_HALF,i),Vector2i(i,-S.VOXEL_HALF-1),Vector2i(i,S.VOXEL_HALF)]:
			heights[(p.y+S.VOXEL_HALF+1)*stride+p.x+S.VOXEL_HALF+1]=linked_height(source,p,neighbors)
	for z0: int in range(-S.VOXEL_HALF,S.VOXEL_HALF,CHUNK):
		for x0: int in range(-S.VOXEL_HALF,S.VOXEL_HALF,CHUNK):
			var b := Builder.new(); b.indexed=index_geometry
			var c := Builder.new(); c.collision_only=true
			var top := PackedInt32Array()
			var bottom := PackedInt32Array()
			top.resize(CHUNK*CHUNK); bottom.resize(CHUNK*CHUNK)
			for z: int in range(CHUNK):
				for x: int in range(CHUNK):
					var p := Vector2i(x0+x,z0+z)
					var h := cached_height(heights,p)
					if h<=0: continue
					top[z*CHUNK+x]=(h<<5)|int(source.type_at(p,h-1,h))
					bottom[z*CHUNK+x]=int(source.type_at(p,0,h))
			var origin := Vector3(x0,0,z0)
			if simplify_collision:
				var ctop := top.duplicate()
				var cbottom := bottom.duplicate()
				for i: int in range(ctop.size()):
					if ctop[i]!=0: ctop[i]=(ctop[i]&~31)|1
					if cbottom[i]!=0: cbottom[i]=1
				c.rectangles(ctop,CHUNK,CHUNK,origin,Vector3.RIGHT,Vector3.BACK,Vector3.UP,true)
				c.rectangles(cbottom,CHUNK,CHUNK,origin,Vector3.RIGHT,Vector3.BACK,Vector3.DOWN)
			b.rectangles(top,CHUNK,CHUNK,origin,Vector3.RIGHT,Vector3.BACK,Vector3.UP,true)
			b.rectangles(bottom,CHUNK,CHUNK,origin,Vector3.RIGHT,Vector3.BACK,Vector3.DOWN)
			for direction: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				for plane: int in range(CHUNK):
					var low := 256
					var high := 0
					for u: int in range(CHUNK):
						var p := Vector2i(x0+plane,z0+u) if direction.x!=0 else Vector2i(x0+u,z0+plane)
						var h := cached_height(heights,p)
						var other := cached_height(heights,p+direction)
						if h>other:
							low=mini(low,other)
							high=maxi(high,h)
					if high<=low: continue
					var span := high-low
					var mask := PackedInt32Array()
					mask.resize(CHUNK*span)
					for u: int in range(CHUNK):
						var p := Vector2i(x0+plane,z0+u) if direction.x!=0 else Vector2i(x0+u,z0+plane)
						var h := cached_height(heights,p)
						var other := cached_height(heights,p+direction)
						for y: int in range(other,h):
							mask[(y-low)*CHUNK+u]=int(source.type_at(p,y,h))
					var n := Vector3(direction.x,0,direction.y)
					var o := Vector3(x0+plane+(1 if direction.x>0 else 0),0,z0) if direction.x!=0 else Vector3(x0,0,z0+plane+(1 if direction.y>0 else 0))
					if simplify_collision:
						var cmask := mask.duplicate()
						for i: int in range(cmask.size()):
							if cmask[i]!=0: cmask[i]=1
						c.rectangles(cmask,CHUNK,span,o+Vector3.UP*low,Vector3.BACK if direction.x!=0 else Vector3.RIGHT,Vector3.UP,n)
					b.rectangles(mask,CHUNK,span,o+Vector3.UP*low,Vector3.BACK if direction.x!=0 else Vector3.RIGHT,Vector3.UP,n)
			total_triangles+=b.indices.size()/3
			total_vertices+=b.vertices.size()
			total_area+=b.area
			var entry := {"origin":Vector2i(x0,z0),"arrays":b.arrays()}
			if simplify_collision:
				assert(c.area==b.area)
				entry["collision_faces"]=c.faces
				total_collision_triangles+=c.faces.size()/3
				total_collision_bytes+=c.faces.size()*12
			else:
				total_collision_triangles+=b.indices.size()/3
				if memory_mode=="direct":
					# Same exact triangles, but avoid ArrayMesh's cached TriangleMesh.
					var direct_faces := PackedVector3Array()
					direct_faces.resize(b.indices.size())
					for i: int in range(b.indices.size()): direct_faces[i]=b.vertices[b.indices[i]]
					entry["collision_faces"]=direct_faces
					total_collision_bytes+=direct_faces.size()*12
			result.append(entry)
	var fluid := water_data(source,neighbors)
	return {"chunks":result,"water":fluid,"facts":source,"neighbors":neighbors.duplicate(),"page":sector,"epoch":revision,"metrics":{"triangles":total_triangles,"vertices":total_vertices,"unit_face_area":total_area,"prepare_us":Time.get_ticks_usec()-start,"geometry_bytes":total_vertices*40+total_triangles*12,"collision_triangles":total_collision_triangles,"collision_transfer_bytes":total_collision_bytes,"memory_mode":memory_mode}}

static func fluid_at(source: RefCounted,p: Vector2i,neighbors: Dictionary={}) -> int:
	if S.valid_voxel(p): return int(source.fluid_at(p,column_height(source,p)))
	var other := neighbor_source(source,p,neighbors)
	if other==null: return Rules.NO_FLUID
	var local: Vector2i=p+source.voxel_origin-other.voxel_origin
	return int(other.fluid_at(local,column_height(other,local)))

static func style(source: RefCounted,p: Vector2i,level: int,neighbors: Dictionary={}) -> Color:
	var depth := clampf(float(absi(level)-column_height(source,p)+1)/4.0,0.0,1.0)
	var edge := false
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if fluid_at(source,p+d,neighbors)!=level: edge=true
	return Color(depth,1.0 if edge else 0.0,1.0 if level<0 else 0.0)

static func water_data(source: RefCounted,neighbors: Dictionary={}) -> Dictionary:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var wet := 0
	var quads := 0
	if not source.legacy:
		for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			var x := -S.VOXEL_HALF
			while x<S.VOXEL_HALF:
				var p := Vector2i(x,z)
				var level := fluid_at(source,p,neighbors)
				if level==Rules.NO_FLUID:
					x+=1
					continue
				var first := x
				var c := style(source,p,level,neighbors)
				x+=1
				while x<S.VOXEL_HALF and fluid_at(source,Vector2i(x,z),neighbors)==level and style(source,Vector2i(x,z),level,neighbors)==c: x+=1
				var y := float(absi(level))*S.VOXEL_M+0.025
				var a := Vector3(first*S.VOXEL_M,y,z*S.VOXEL_M)
				var b := Vector3(x*S.VOXEL_M,y,z*S.VOXEL_M)
				var d := Vector3(first*S.VOXEL_M,y,(z+1)*S.VOXEL_M)
				var e := Vector3(x*S.VOXEL_M,y,(z+1)*S.VOXEL_M)
				for point: Vector3 in [a,b,e,a,e,d]:
					vertices.append(point); colors.append(c); normals.append(Vector3.UP)
				wet+=x-first
				quads+=1
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_NORMAL]=normals
	return {"arrays":arrays,"wet":wet,"quads":quads}

static func material(legacy: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader=preload("res://voxel3d/tamu3d_cave.gdshader")
	for name: String in DETAILS: mat.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
	mat.set_shader_parameter("terrain_v4",not legacy)
	mat.set_shader_parameter("grass_detail_strength",1.0)
	mat.set_shader_parameter("grass_tile_metres",2.0)
	return mat

# Begin only; transfer ownership of prepared arrays to this instance.
# Caller pumps at most once per frame across the connected group.
# No visual or layer-1 collider is admitted before explicit group commit.
func publish_page(data: Dictionary,expected_epoch: int) -> bool:
	if data.is_empty() or int(data.epoch)!=expected_epoch or expected_epoch<minimum_epoch or published or staging or staged: return false
	var start := Time.get_ticks_usec()
	facts=data.facts
	page=data.page
	epoch=expected_epoch
	minimum_epoch=epoch
	neighbor_facts=data.neighbors
	pending=data.chunks
	pending_water=data.water
	metrics=data.metrics.duplicate()
	metrics["wet_columns"]=pending_water.wet
	metrics["water_quads"]=pending_water.quads
	staged_material=material(facts.legacy)
	publish_samples.clear()
	staging=true
	publish_samples.append(Time.get_ticks_usec()-start)
	return true

func stage_chunk(entry: Dictionary) -> void:
	var mesh_start := Time.get_ticks_usec()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,entry.arrays)
	var instance := MeshInstance3D.new()
	instance.mesh=mesh; instance.material_override=staged_material
	instance.visible=false
	add_child(instance)
	metrics["stage_mesh_us"]=int(metrics.get("stage_mesh_us",0))+Time.get_ticks_usec()-mesh_start
	var collision_start := Time.get_ticks_usec()
	var body := StaticBody3D.new()
	body.collision_layer=0; body.collision_mask=0
	var shape := CollisionShape3D.new()
	if entry.has("collision_faces"):
		var exact := ConcavePolygonShape3D.new()
		exact.set_faces(entry.collision_faces)
		shape.shape=exact
	else:
		shape.shape=mesh.create_trimesh_shape()
	body.add_child(shape); add_child(body)
	metrics["stage_collision_us"]=int(metrics.get("stage_collision_us",0))+Time.get_ticks_usec()-collision_start
	chunks.append({"mesh":instance,"shape":shape,"body":body,"bounds":Rect2(Vector2(entry.origin)*S.VOXEL_M,Vector2.ONE*CHUNK*S.VOXEL_M)})

func stage_water() -> void:
	if int(pending_water.quads)>0:
		water=MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,pending_water.arrays)
		water.mesh=mesh
		var mat_water := ShaderMaterial.new()
		mat_water.shader=preload("res://voxel3d/water.gdshader")
		water.material_override=mat_water
		water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.visible=false
		add_child(water)
	pending_water={}

# Soft microsecond budget plus hard chunk cap. One mesh/collider operation
# is indivisible; report actual measured overrun, never promise a hard time cap.
func pump_publish(expected_epoch: int,max_chunks: int=1,budget_us: int=DEFAULT_BUDGET_US) -> bool:
	if not staging: return staged and epoch==expected_epoch
	if expected_epoch!=epoch:
		cancel_publish(maxi(expected_epoch,epoch+1))
		return false
	var start := Time.get_ticks_usec()
	var count := 0
	while count<clampi(max_chunks,1,MAX_CHUNKS_PER_PUMP):
		if not pending.is_empty():
			var entry: Dictionary=pending.pop_back()
			stage_chunk(entry)
		elif not pending_water.is_empty():
			stage_water()
		else: break
		count+=1
		if Time.get_ticks_usec()-start>=maxi(1,budget_us): break
	if pending.is_empty() and pending_water.is_empty():
		staging=false
		staged=true
		staged_material=null
		metrics["chunks"]=chunks.size()
	publish_samples.append(Time.get_ticks_usec()-start)
	return staged

func cancel_publish(next_epoch: int) -> bool:
	if published: return false
	minimum_epoch=maxi(minimum_epoch,next_epoch)
	pending=[]; pending_water={}; neighbor_facts={}
	for entry: Dictionary in chunks:
		entry.mesh.free(); entry.body.free()
	chunks.clear()
	if is_instance_valid(water): water.free()
	water=null; staged_material=null; facts=null
	staging=false; staged=false
	return true

# Validate complete reciprocal topology before touching any active node.
# Connected sets are a transaction: park/evict/replacement must affect the
# whole linked component; missing neighbors require a new closed snapshot.
static func valid_group(group: Array,expected_epoch: int,require_staged: bool) -> bool:
	if group.is_empty(): return false
	var pages: Dictionary={}
	for node: Variant in group:
		if not is_instance_valid(node) or node.epoch!=expected_epoch or pages.has(node.page): return false
		if require_staged and (not node.staged or node.published): return false
		if not require_staged and not node.published: return false
		if node.position!=Vector3(node.page.x*S.SECTOR_METRES,0,node.page.y*S.SECTOR_METRES): return false
		pages[node.page]=node
	for node: Variant in group:
		for d: Vector2i in DIRECTIONS:
			var key: Vector2i=node.page+d
			var other: Variant=pages.get(key)
			if other==null:
				if node.neighbor_facts.has(key): return false
			elif node.neighbor_facts.get(key)!=other.facts or other.neighbor_facts.get(node.page)!=node.facts: return false
	return true

static func commit_group(group: Array,expected_epoch: int) -> bool:
	if not valid_group(group,expected_epoch,true): return false
	var start := Time.get_ticks_usec()
	for node: Variant in group:
		node.staged=false; node.published=true
		node.set_view(node.anchor,node.visual_radius,node.collision_radius)
		node.collision_ready_frame=Engine.get_physics_frames()+2
	var elapsed := Time.get_ticks_usec()-start
	for node: Variant in group:
		node.publish_samples.append(elapsed)
		node.metrics["commit_group_us"]=elapsed
	return true

static func park_group(group: Array,expected_epoch: int,parked_value: bool) -> bool:
	if not valid_group(group,expected_epoch,false): return false
	for node: Variant in group:
		node.parked=parked_value
		node.set_view(node.anchor,node.visual_radius,node.collision_radius)
		node.collision_ready_frame=Engine.get_physics_frames()+2
	return true

static func evict_group(group: Array,expected_epoch: int) -> bool:
	if not park_group(group,expected_epoch,true): return false
	for node: Variant in group:
		node.published=false
		node.queue_free()
	return true

func distance_to(bounds: Rect2,p: Vector2) -> float:
	return p.distance_to(p.clamp(bounds.position,bounds.end))

func set_view(anchor_m: Vector3,visual_radius_m: float,collision_radius_m: float) -> void:
	anchor=anchor_m; visual_radius=visual_radius_m; collision_radius=collision_radius_m
	var p := Vector2(anchor.x,anchor.z)
	for entry: Dictionary in chunks:
		var d := distance_to(entry.bounds,p)
		var instance: MeshInstance3D=entry.mesh
		var body: StaticBody3D=entry.body
		instance.visible=published and not parked and d<=visual_radius
		var layer: int = 1 if published and not parked and d<=collision_radius else 0
		if body.collision_layer!=layer:
			body.collision_layer=layer
			collision_ready_frame=Engine.get_physics_frames()+2
	if is_instance_valid(water): water.visible=published and not parked

func is_ready(bounds_m: AABB,needs_collision: bool) -> bool:
	if not published or parked or (needs_collision and Engine.get_physics_frames()<collision_ready_frame): return false
	var bounds := Rect2(Vector2(bounds_m.position.x,bounds_m.position.z),Vector2(bounds_m.size.x,bounds_m.size.z))
	if not Rect2(-Vector2.ONE*S.VOXEL_HALF*S.VOXEL_M,Vector2.ONE*S.SECTOR_METRES).encloses(bounds): return false
	for entry: Dictionary in chunks:
		if not bounds.intersects(entry.bounds,true): continue
		if needs_collision and entry.body.collision_layer!=1: return false
		if not needs_collision and not entry.mesh.visible: return false
	return true

func apply_patch(_nav_cell: Vector2i,_delta: int,_revision: int) -> bool:
	return false # Existing cave gameplay rejects digging and filling.

func park() -> bool:
	return park_group([self],epoch,true)

func resume() -> bool:
	return park_group([self],epoch,false)

func dispose() -> bool:
	if published: return evict_group([self],epoch)
	cancel_publish(epoch+1)
	queue_free()
	return true

func statistics() -> Dictionary:
	var result:=metrics.duplicate()
	var sorted:=publish_samples.duplicate()
	sorted.sort()
	var total:=0
	for us: int in sorted: total+=us
	result["publish_us"]=total
	result["publish_calls"]=sorted.size()
	result["publish_max_us"]=sorted.back() if not sorted.is_empty() else 0
	result["publish_p95_us"]=sorted[ceili(sorted.size()*0.95)-1] if not sorted.is_empty() else 0
	return result
