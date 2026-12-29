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

	func quad(a: Vector3,u: Vector3,v: Vector3,n: Vector3,id: int) -> void:
		var start := vertices.size()
		for point: Vector3 in [a,a+u,a+u+v,a+v]:
			vertices.append(point*S.VOXEL_M)
			normals.append(n)
			colors.append(Color(float(id)/255.0,0,0,1))
		# Godot front faces are clockwise.
		if u.cross(v).dot(n)<0.0:
			indices.append_array(PackedInt32Array([start,start+1,start+2,start,start+2,start+3]))
		else:
			indices.append_array(PackedInt32Array([start,start+2,start+1,start,start+3,start+2]))
		area+=roundi(u.length()*v.length())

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

static func column_height(source: RefCounted,p: Vector2i) -> int:
	return int(source.height_at(p)) if S.valid_voxel(p) else 0

# Pure packed arrays; worker-safe. Chunks own only their exposed faces.
# At internal chunk seams sample the same page, never emit internal walls.
static func cached_height(heights: PackedByteArray,p: Vector2i) -> int:
	var stride := S.SECTOR_VOXELS+2
	return int(heights[(p.y+S.VOXEL_HALF+1)*stride+p.x+S.VOXEL_HALF+1])

static func prepare_page(source: RefCounted,edits: Dictionary,layer: String,sector: Vector2i,revision: int) -> Dictionary:
	if source==null or not source.cave or layer!="cave" or source.edits!=edits: return {}
	if not source.legacy and source.voxel_origin!=sector*S.SECTOR_VOXELS: return {}
	var start := Time.get_ticks_usec()
	var result: Array[Dictionary]=[]
	var total_triangles := 0
	var total_vertices := 0
	var total_area := 0
	var stride := S.SECTOR_VOXELS+2
	var heights := PackedByteArray()
	heights.resize(stride*stride)
	for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			heights[(z+S.VOXEL_HALF+1)*stride+x+S.VOXEL_HALF+1]=column_height(source,Vector2i(x,z))
	for z0: int in range(-S.VOXEL_HALF,S.VOXEL_HALF,CHUNK):
		for x0: int in range(-S.VOXEL_HALF,S.VOXEL_HALF,CHUNK):
			var b := Builder.new()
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
					b.rectangles(mask,CHUNK,span,o+Vector3.UP*low,Vector3.BACK if direction.x!=0 else Vector3.RIGHT,Vector3.UP,n)
			total_triangles+=b.indices.size()/3
			total_vertices+=b.vertices.size()
			total_area+=b.area
			result.append({"origin":Vector2i(x0,z0),"arrays":b.arrays()})
	var fluid := water_data(source)
	return {"chunks":result,"water":fluid,"facts":source,"page":sector,"epoch":revision,"metrics":{"triangles":total_triangles,"vertices":total_vertices,"unit_face_area":total_area,"prepare_us":Time.get_ticks_usec()-start,"geometry_bytes":total_vertices*40+total_triangles*12}}

static func fluid_at(source: RefCounted,p: Vector2i) -> int:
	return int(source.fluid_at(p,column_height(source,p))) if S.valid_voxel(p) else Rules.NO_FLUID

static func style(source: RefCounted,p: Vector2i,level: int) -> Color:
	var depth := clampf(float(absi(level)-column_height(source,p)+1)/4.0,0.0,1.0)
	var edge := false
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if fluid_at(source,p+d)!=level: edge=true
	return Color(depth,1.0 if edge else 0.0,1.0 if level<0 else 0.0)

static func water_data(source: RefCounted) -> Dictionary:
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
				var level := fluid_at(source,p)
				if level==Rules.NO_FLUID:
					x+=1
					continue
				var first := x
				var c := style(source,p,level)
				x+=1
				while x<S.VOXEL_HALF and fluid_at(source,Vector2i(x,z))==level and style(source,Vector2i(x,z),level)==c: x+=1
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

# Main-thread publication. Epoch check prevents stale worker result activation.
func publish_page(data: Dictionary,expected_epoch: int) -> bool:
	if data.is_empty() or int(data.epoch)!=expected_epoch or published: return false
	var start := Time.get_ticks_usec()
	facts=data.facts
	page=data.page
	epoch=expected_epoch
	var mat := material(facts.legacy)
	for entry: Dictionary in data.chunks:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,entry.arrays)
		var instance := MeshInstance3D.new()
		instance.mesh=mesh; instance.material_override=mat
		add_child(instance)
		var body := StaticBody3D.new()
		body.collision_layer=1; body.collision_mask=0
		var shape := CollisionShape3D.new()
		shape.shape=mesh.create_trimesh_shape()
		body.add_child(shape); add_child(body)
		chunks.append({"mesh":instance,"shape":shape,"body":body,"bounds":Rect2(Vector2(entry.origin)*S.VOXEL_M,Vector2.ONE*CHUNK*S.VOXEL_M)})
	if int(data.water.quads)>0:
		water=MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data.water.arrays)
		water.mesh=mesh
		var mat_water := ShaderMaterial.new()
		mat_water.shader=preload("res://voxel3d/water.gdshader")
		water.material_override=mat_water
		water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(water)
	metrics=data.metrics.duplicate()
	metrics["publish_us"]=Time.get_ticks_usec()-start
	metrics["wet_columns"]=data.water.wet
	metrics["water_quads"]=data.water.quads
	metrics["chunks"]=chunks.size()
	published=true
	set_view(anchor,visual_radius,collision_radius)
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
		instance.visible=not parked and d<=visual_radius
		body.collision_layer=1 if not parked and d<=collision_radius else 0
	if is_instance_valid(water): water.visible=not parked

func is_ready(bounds_m: AABB,needs_collision: bool) -> bool:
	if not published or parked: return false
	var bounds := Rect2(Vector2(bounds_m.position.x,bounds_m.position.z),Vector2(bounds_m.size.x,bounds_m.size.z))
	if not Rect2(-Vector2.ONE*S.VOXEL_HALF*S.VOXEL_M,Vector2.ONE*S.SECTOR_METRES).encloses(bounds): return false
	for entry: Dictionary in chunks:
		if not bounds.intersects(entry.bounds,true): continue
		if needs_collision and entry.body.collision_layer!=1: return false
		if not needs_collision and not entry.mesh.visible: return false
	return true

func apply_patch(_nav_cell: Vector2i,_delta: int,_revision: int) -> bool:
	return false # Existing cave gameplay rejects digging and filling.

func park() -> void:
	parked=true
	set_view(anchor,visual_radius,collision_radius)

func resume() -> void:
	parked=false
	set_view(anchor,visual_radius,collision_radius)

func dispose() -> void:
	park()
	published=false
	queue_free()

func statistics() -> Dictionary:
	return metrics.duplicate()
