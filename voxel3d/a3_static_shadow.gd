extends RefCounted
## Opt-in four-time top-surface visibility bake. Inputs are immutable page-local
## triangles (opaque static casters AND terrain including halo) and exact
## receiver height samples. Never include actors, contact quads or water.
## All coordinates relative to the lower-left XZ corner of the 64m page.
const SIZE: int = 320
const CELL: float = 0.2
const PAGE: float = 64.0
const MAX_FACES: int = 600000
const MAX_RASTER_VISITS: int = 40000000
const MAX_GRID: int = 1024
const CACHE_LIMIT: int = 4
const VERSION: String = "a3-shear-1"
const BIAS_M: float = 0.12
var expected: Dictionary = {}
var cache: Dictionary = {}
var order: Array[Vector2i] = []
var worker: Thread
var active_page: Vector2i
var active_key: String
var uploads: int = 0

static func daylight(clock: float) -> float:
	return 0.625-0.375*cos(clock*TAU)

static func sun_basis(clock: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(-38.0-daylight(clock)*28.0),deg_to_rad(-40.0),0.0))

static func required_halo(min_y: float,max_y: float) -> float:
	var longest: float = 0.0
	for i: int in range(4):
		var d: Vector3 = sun_basis(float(i)/4.0).z
		longest=maxf(longest,Vector2(d.x,d.z).length()/d.y)
	return ceil((max_y-min_y)*longest/CELL)*CELL+CELL*2.0

## Revision values must include ALL source pages intersecting the halo, even
## currently nonresident pages. Caller owns authoritative content identity.
static func revision_key(seed: int,generator: String,page: Vector2i,static_revisions: Dictionary,edit_revisions: Dictionary) -> String:
	return JSON.stringify([VERSION,seed,generator,page.x,page.y,static_revisions,edit_revisions], "", true).sha256_text()

static func project_vertex(p: Vector3,ratio: Vector2,min_y: float) -> Vector2:
	return Vector2(p.x,p.z)-ratio*(p.y-min_y)

## CPU projected max-height raster: one temporary depth grid per sun angle.
## It is equivalent to an orthographic ray depth test up to raster resolution,
## nearest texel and the explicit self-shadow bias; no camera dependency.
static func bake(faces: PackedVector3Array,heights: PackedFloat32Array,min_y: float,max_y: float,halo: float) -> Dictionary:
	if heights.size()!=SIZE*SIZE or faces.is_empty() or faces.size()%3!=0 or faces.size()/3>MAX_FACES:
		return {"error":"input size"}
	if not is_finite(min_y) or not is_finite(max_y) or max_y<min_y or halo<required_halo(min_y,max_y):
		return {"error":"incomplete halo or bounds"}
	for h: float in heights:
		if not is_finite(h) or h<min_y or h>max_y: return {"error":"receiver bounds"}
	for p: Vector3 in faces:
		if not p.is_finite() or p.y<min_y or p.y>max_y: return {"error":"caster bounds"}
	var rgba: PackedByteArray=PackedByteArray()
	rgba.resize(SIZE*SIZE*4)
	var visits: int=0
	var began: int=Time.get_ticks_msec()
	for hour: int in range(4):
		var d: Vector3=sun_basis(float(hour)/4.0).z
		var ratio: Vector2=Vector2(d.x,d.z)/d.y
		var offset: Vector2=-ratio*(max_y-min_y)
		var origin: Vector2=Vector2(minf(0.0,offset.x),minf(0.0,offset.y))-Vector2.ONE*CELL
		# Anchor projected grid to the canonical 0.2m lattice for neighbouring pages.
		origin=(origin/CELL).floor()*CELL
		var width: int=ceili((PAGE+maxf(0.0,offset.x)-origin.x)/CELL)+1
		var height: int=ceili((PAGE+maxf(0.0,offset.y)-origin.y)/CELL)+1
		if width>MAX_GRID or height>MAX_GRID: return {"error":"depth grid budget"}
		var depth: PackedFloat32Array=PackedFloat32Array()
		depth.resize(width*height)
		depth.fill(-INF)
		for k: int in range(0,faces.size(),3):
			var a: Vector3=faces[k]
			var b: Vector3=faces[k+1]
			var c: Vector3=faces[k+2]
			var pa: Vector2=(project_vertex(a,ratio,min_y)-origin)/CELL-Vector2.ONE*0.5
			var pb: Vector2=(project_vertex(b,ratio,min_y)-origin)/CELL-Vector2.ONE*0.5
			var pc: Vector2=(project_vertex(c,ratio,min_y)-origin)/CELL-Vector2.ONE*0.5
			var ab: Vector2=pb-pa
			var ac: Vector2=pc-pa
			var denom: float=ab.cross(ac)
			if absf(denom)<0.000001: continue
			var x0: int=maxi(0,ceili(minf(pa.x,minf(pb.x,pc.x))))
			var x1: int=mini(width-1,floori(maxf(pa.x,maxf(pb.x,pc.x))))
			var z0: int=maxi(0,ceili(minf(pa.y,minf(pb.y,pc.y))))
			var z1: int=mini(height-1,floori(maxf(pa.y,maxf(pb.y,pc.y))))
			if x1<x0 or z1<z0: continue
			visits+=(x1-x0+1)*(z1-z0+1)
			if visits>MAX_RASTER_VISITS: return {"error":"raster work budget"}
			for z: int in range(z0,z1+1):
				for x: int in range(x0,x1+1):
					var q: Vector2=Vector2(x,z)-pa
					var u: float=q.cross(ac)/denom
					var v: float=ab.cross(q)/denom
					if u>=-0.00001 and v>=-0.00001 and u+v<=1.00001:
						var at: int=z*width+x
						depth[at]=maxf(depth[at],a.y+u*(b.y-a.y)+v*(c.y-a.y))
		for z: int in range(SIZE):
			for x: int in range(SIZE):
				var at: int=z*SIZE+x
				var h: float=heights[at]
				var q: Vector2=(project_vertex(Vector3((x+0.5)*CELL,h,(z+0.5)*CELL),ratio,min_y)-origin)/CELL
				var dx: int=clampi(floori(q.x),0,width-1)
				var dz: int=clampi(floori(q.y),0,height-1)
				rgba[at*4+hour]=0 if depth[dz*width+dx]>h+BIAS_M else 255
	return {"bytes":rgba,"visits":visits,"ms":Time.get_ticks_msec()-began}

## One in-flight worker, four resident GPU textures, no disk writes.
## Caller retries on the next content event / completion, not camera frames.
func request(page: Vector2i,key: String,faces: PackedVector3Array,heights: PackedFloat32Array,min_y: float,max_y: float,halo: float) -> bool:
	if key.is_empty(): return false
	if not expected.has(page) and expected.size()>=25: return false
	expected[page]=key
	if cache.has(page) and cache[page].key==key:
		order.erase(page)
		order.append(page)
		return true
	if worker!=null: return false
	if faces.size()>MAX_FACES*3 or heights.size()!=SIZE*SIZE: return false
	active_page=page
	active_key=key
	worker=Thread.new()
	var err: Error=worker.start(_worker_bake.bind(faces,heights,min_y,max_y,halo))
	if err!=OK:
		worker=null
		return false
	return true

func _worker_bake(faces: PackedVector3Array,heights: PackedFloat32Array,min_y: float,max_y: float,halo: float) -> Dictionary:
	return bake(faces,heights,min_y,max_y,halo)

## Main thread only. Never publish results from a retired or changed revision.
func poll() -> Dictionary:
	if worker==null or worker.is_alive(): return {}
	var result: Dictionary=worker.wait_to_finish()
	worker=null
	result["page"]=active_page
	result["key"]=active_key
	if expected.get(active_page,"")!=active_key:
		return {"error":"stale","page":active_page,"key":active_key}
	if result.has("error"): return result
	var image: Image=Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RGBA8,result.bytes)
	var texture: ImageTexture=ImageTexture.create_from_image(image)
	cache[active_page]={"key":active_key,"texture":texture}
	order.erase(active_page)
	order.append(active_page)
	while order.size()>CACHE_LIMIT:
		cache.erase(order.pop_front())
	uploads+=1
	result.erase("bytes")
	return result

func texture_for(page: Vector2i,key: String) -> Texture2D:
	if expected.get(page,"")!=key or not cache.has(page) or cache[page].key!=key: return null
	return cache[page].texture

func invalidate(page: Vector2i) -> void:
	expected.erase(page)
	cache.erase(page)
	order.erase(page)

## Park without invalidating immutable content; callers re-request same key.
func park(page: Vector2i) -> void:
	expected.erase(page)

func shutdown() -> void:
	if worker!=null:
		worker.wait_to_finish()
		worker=null
	expected.clear()
	cache.clear()
	order.clear()
