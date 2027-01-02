extends RefCounted
## CPU-only event-time exact triangle-ray receiver bake.
## Input meshes are immutable snapshots; capture must never run from frame/camera callbacks.
## Actual geometry, including the surrounding halo; alpha-cutout needs explicit source.
const VERSION: String="a3-cpu-bvh-3"
const GROUND: int=642
const VOL_W: int=162
const VOL_H: int=2592
const HEIGHT_N: int=131
const CACHE_N: int=4
const MAX_BYTES: int=GROUND*GROUND*4+VOL_W*VOL_H*4+HEIGHT_N*HEIGHT_N*4
const MAX_MESHES: int=768
const INCLUDE=preload("res://voxel3d/a3_gpu_receiver.gdshaderinc")
var expected: Dictionary={}
var resident: Dictionary={}
var order: Array[Vector2i]=[]
var active: bool=false
var bakes: int=0
var uploads: int=0
var disk_hits: int=0
var dir: String="user://a3_cpu_bvh_3"

static func daylight(t: float) -> float: return 0.625-0.375*cos(t*TAU)
static func sun_basis(t: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(-38.0-daylight(t)*28.0),deg_to_rad(-40.0),0.0))
static func halo_required(ymin: float,ymax: float) -> float:
	var d: Vector3=sun_basis(0.0).z
	return ceil((ymax-ymin)*Vector2(d.x,d.z).length()/d.y)+1.0
static func key(seed: int,generator: String,page: Vector2i,static_rev: Dictionary,edit_rev: Dictionary) -> String:
	return JSON.stringify([VERSION,seed,generator,page.x,page.y,static_rev,edit_rev], "", true).sha256_text()
static func digest(data: PackedByteArray) -> String:
	var h: HashingContext=HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish().hex_encode()

func invalidate(page: Vector2i) -> void:
	expected.erase(page)
	resident.erase(page)
	order.erase(page)
func park(page: Vector2i) -> void: expected.erase(page)
func get_ready(page: Vector2i,k: String) -> Dictionary:
	if expected.get(page,"")!=k or not resident.has(page) or resident[page].key!=k:return {}
	return resident[page]
func publish(page: Vector2i,k: String,row: Dictionary) -> bool:
	if expected.get(page,"")!=k:return false
	var g: PackedByteArray=row.g
	var v: PackedByteArray=row.v
	var h: PackedByteArray=row.h
	if g.size()!=GROUND*GROUND*4 or v.size()!=VOL_W*VOL_H*4 or h.size()!=HEIGHT_N*HEIGHT_N*4:return false
	resident[page]={"key":k,"ground":ImageTexture.create_from_image(Image.create_from_data(GROUND,GROUND,false,Image.FORMAT_RGBA8,g)),"volume":ImageTexture.create_from_image(Image.create_from_data(VOL_W,VOL_H,false,Image.FORMAT_RGBA8,v)),"heights":ImageTexture.create_from_image(Image.create_from_data(HEIGHT_N,HEIGHT_N,false,Image.FORMAT_RF,h))}
	order.erase(page);order.append(page)
	while order.size()>CACHE_N: resident.erase(order.pop_front())
	uploads+=1
	return true
func disk_read(k: String) -> Dictionary:
	if not k.is_valid_hex_number() or k.length()!=64:return {}
	var path: String=dir+"/"+k+".bin"
	if not FileAccess.file_exists(path):return {}
	var f: FileAccess=FileAccess.open(path,FileAccess.READ)
	if f==null or f.get_length()>MAX_BYTES+4096:return {}
	var record: Variant=f.get_var(false)
	if not record is Dictionary:return {}
	if record.get("key")!=k or record.get("version")!=VERSION:return {}
	for item: String in ["g","v","h"]:
		if not record.get(item) is PackedByteArray or digest(record[item])!=record.get(item+"_sha"):return {}
	if record.g.size()!=GROUND*GROUND*4 or record.v.size()!=VOL_W*VOL_H*4 or record.h.size()!=HEIGHT_N*HEIGHT_N*4:return {}
	return record
func disk_write(k: String,row: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir)!=OK:return false
	var path: String=dir+"/"+k+".bin"
	var tmp: String=path+".tmp"
	var f: FileAccess=FileAccess.open(tmp,FileAccess.WRITE)
	if f==null:return false
	var record: Dictionary={"version":VERSION,"key":k}
	for item: String in ["g","v","h"]:
		record[item]=row[item]
		record[item+"_sha"]=digest(row[item])
	f.store_var(record,false);f.flush();f.close()
	if DirAccess.rename_absolute(tmp,path)!=OK:return false
	var files: Array[String]=[]
	for name: String in DirAccess.get_files_at(dir):
		if name.length()==68 and name.ends_with(".bin") and name.left(64).is_valid_hex_number():files.append(name)
	files.sort_custom(func(a: String,b: String)->bool:return FileAccess.get_modified_time(dir+"/"+a)<FileAccess.get_modified_time(dir+"/"+b))
	while files.size()>CACHE_N:
		var old: String=files.pop_front()
		if old==k+".bin" and not files.is_empty():old=files.pop_front();files.append(k+".bin")
		DirAccess.remove_absolute(dir+"/"+old)
	return true


const MAX_TRIANGLES:int=600000
const MAX_ALPHA_BYTES:int=16777216
const RAY_EPS:float=0.004
var guard:Mutex=Mutex.new()
var serial:int=0
var worker:Thread
var last_stats:Dictionary={}

# No Nodes, meshes, or mutable resources are touched by the worker.
static func alpha_info(source:Material,explicit:Dictionary)->Dictionary:
	var tex:Texture2D
	var cutoff:float=0.5
	var factor:float=1.0
	var scale:Vector2=Vector2.ONE
	var offset:Vector2=Vector2.ZERO
	var vertex_alpha:bool=false
	if not explicit.is_empty():
		tex=explicit.get("texture") as Texture2D
		if tex==null:return {"error":"missing alpha texture"}
		cutoff=float(explicit.get("cutoff",0.5))
		scale=explicit.get("uv_scale",Vector2.ONE)
		offset=explicit.get("uv_offset",Vector2.ZERO)
	elif source is BaseMaterial3D:
		var bm:BaseMaterial3D=source
		if bm.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED:return {}
		if bm.transparency!=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:return {"error":"unsupported alpha"}
		tex=bm.albedo_texture
		cutoff=bm.alpha_scissor_threshold
		factor=bm.albedo_color.a
		vertex_alpha=bm.vertex_color_use_as_albedo
		scale=Vector2(bm.uv1_scale.x,bm.uv1_scale.y)
		offset=Vector2(bm.uv1_offset.x,bm.uv1_offset.y)
		if tex==null:return {"error":"missing alpha texture"}
	else:return {}
	var im:Image=tex.get_image()
	if im==null or im.is_empty():return {"error":"empty alpha texture"}
	if im.is_compressed() and im.decompress()!=OK:return {"error":"alpha decompress"}
	im.convert(Image.FORMAT_RGBA8)
	im.clear_mipmaps()
	return {"data":im.get_data(),"w":im.get_width(),"h":im.get_height(),"cutoff":cutoff,"factor":factor,"scale":scale,"offset":offset,"vertex_alpha":vertex_alpha}

static func snapshot(sources:Array[MeshInstance3D],opaque:Array[Shader],explicit:Dictionary)->Dictionary:
	var points:PackedVector3Array=PackedVector3Array()
	var uv:PackedVector2Array=PackedVector2Array()
	var va:PackedFloat32Array=PackedFloat32Array()
	var ids:PackedInt32Array=PackedInt32Array()
	var mats:Array[Dictionary]=[]
	var mat_cache:Dictionary={}
	var alpha_bytes:int=0
	for n:MeshInstance3D in sources:
		if not is_instance_valid(n) or n.mesh==null:return {"error":"invalid source"}
		var xf:Transform3D=n.global_transform
		for s:int in range(n.mesh.get_surface_count()):
			var m:Material=n.get_active_material(s)
			var info:Dictionary=explicit.get([n.get_instance_id(),s],{})
			if m is ShaderMaterial and not opaque.has(m.shader) and info.is_empty():return {"error":"uncertified caster shader"}
			var cache_key:String=str(m.get_instance_id() if m!=null else 0) if info.is_empty() else ""
			var material:int=-1
			var ai:Dictionary={}
			if not cache_key.is_empty() and mat_cache.has(cache_key):
				material=mat_cache[cache_key]
				if material>=0:ai=mats[material]
			else:
				ai=alpha_info(m,info)
				if ai.has("error"):return ai
				if not ai.is_empty():
					alpha_bytes+=ai.data.size()
					if alpha_bytes>MAX_ALPHA_BYTES:return {"error":"alpha budget"}
					material=mats.size();mats.append(ai)
				if not cache_key.is_empty():mat_cache[cache_key]=material
			var arr:Array=n.mesh.surface_get_arrays(s)
			var verts:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
			var indexes:PackedInt32Array=arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX]!=null else PackedInt32Array()
			var coords:PackedVector2Array=arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV]!=null else PackedVector2Array()
			var colors:PackedColorArray=arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR]!=null else PackedColorArray()
			var count:int=verts.size() if indexes.is_empty() else indexes.size()
			if count%3!=0 or ids.size()+count/3>MAX_TRIANGLES:return {"error":"triangle budget or primitive"}
			if material>=0 and coords.size()!=verts.size():return {"error":"missing alpha UV"}
			for i:int in range(0,count,3):
				for j:int in range(3):
					var vi:int=i+j if indexes.is_empty() else indexes[i+j]
					var p:Vector3=xf*verts[vi]
					if not p.is_finite():return {"error":"nonfinite triangle"}
					points.append(p)
					uv.append(coords[vi] if material>=0 else Vector2.ZERO)
					va.append(colors[vi].a if material>=0 and ai.vertex_alpha and colors.size()==verts.size() else 1.0)
				ids.append(material)
	return {"points":points,"uv":uv,"va":va,"ids":ids,"mats":mats,"alpha_bytes":alpha_bytes}

class RayTree:
	# Direction-specific projected BVH: projection along the ray preserves
	# both barycentrics and exact intersection Y. No raster/depth encoding.
	var src:Dictionary
	var d:Vector3
	var ratio:Vector2
	var px:PackedFloat64Array=PackedFloat64Array()
	var pz:PackedFloat64Array=PackedFloat64Array()
	var ys:PackedFloat64Array=PackedFloat64Array()
	var ratio_x:float
	var ratio_z:float
	var inv_det:PackedFloat64Array=PackedFloat64Array()
	var bounds:Array[Rect2]=[]
	var tops:PackedFloat32Array=PackedFloat32Array()
	var nodes:Array[Dictionary]=[]
	var leaves:PackedInt32Array=PackedInt32Array()
	var root_id:int=-1
	var bins:Dictionary={}
	var bin_offsets:PackedInt32Array=PackedInt32Array()
	var bin_items:PackedInt32Array=PackedInt32Array()
	var bin_min:Vector2i
	var bin_size:Vector2i
	const BIN_STEP:float=1.0
	const BIN_LIMIT:int=8000000
	var use_bins:bool=false
	func project(p:Vector3)->Vector2:return Vector2(p.x,p.z)-ratio*p.y
	func build(data:Dictionary,sun:Vector3)->void:
		src=data;d=sun;ratio=Vector2(d.x,d.z)/d.y
		var pts:PackedVector3Array=src.points
		ratio_x=float(d.x)/float(d.y);ratio_z=float(d.z)/float(d.y)
		px.resize(pts.size());pz.resize(pts.size());ys.resize(pts.size())
		var n:int=src.ids.size()
		inv_det.resize(n);tops.resize(n)
		var all:Array[int]=[]
		for t:int in range(n):
			var i:int=t*3
			for j:int in range(3):
				var p:Vector3=pts[i+j]
				px[i+j]=float(p.x)-ratio_x*float(p.y)
				pz[i+j]=float(p.z)-ratio_z*float(p.y)
				ys[i+j]=float(p.y)
			var aa:Vector2=Vector2(px[i],pz[i])
			var bb:Vector2=Vector2(px[i+1],pz[i+1])
			var cc:Vector2=Vector2(px[i+2],pz[i+2])
			# Bounds are float32 broadphase only; pad for coordinate rounding
			# and the barycentric edge tolerance in the actual double test.
			var pad:float=0.002+maxf(aa.abs().length(),maxf(bb.abs().length(),cc.abs().length()))*0.0000005+(bb-aa).length()*0.000002+(cc-aa).length()*0.000002
			var lo:Vector2=aa.min(bb).min(cc)-Vector2.ONE*pad
			var hi:Vector2=aa.max(bb).max(cc)+Vector2.ONE*pad
			bounds.append(Rect2(lo,hi-lo))
			tops[t]=maxf(ys[i],maxf(ys[i+1],ys[i+2]))
			var det:float=(px[i+1]-px[i])*(pz[i+2]-pz[i])-(pz[i+1]-pz[i])*(px[i+2]-px[i])
			if absf(det*float(d.y))>0.000000001:
				inv_det[t]=1.0/det;all.append(t)
		if not all.is_empty():root_id=split(all)
		if n>128 and root_id>=0:build_bins(all)
	func build_bins(items:Array[int])->void:
		var bb:Rect2=nodes[root_id].bb
		bin_min=Vector2i((bb.position/BIN_STEP).floor())
		var hi:Vector2i=Vector2i((bb.end/BIN_STEP).floor())
		bin_size=hi-bin_min+Vector2i.ONE
		if bin_size.x<=0 or bin_size.y<=0 or bin_size.x*bin_size.y>500000:return
		var counts:PackedInt32Array=PackedInt32Array()
		counts.resize(bin_size.x*bin_size.y)
		var total:int=0
		for t:int in items:
			var lo:Vector2i=Vector2i((bounds[t].position/BIN_STEP).floor())-bin_min
			var end:Vector2i=Vector2i((bounds[t].end/BIN_STEP).floor())-bin_min
			total+=(end.x-lo.x+1)*(end.y-lo.y+1)
			if total>BIN_LIMIT:return
			for z:int in range(lo.y,end.y+1):
				for x:int in range(lo.x,end.x+1):counts[z*bin_size.x+x]+=1
		bin_offsets.resize(counts.size()+1)
		for i:int in range(counts.size()):bin_offsets[i+1]=bin_offsets[i]+counts[i]
		bin_items.resize(total)
		var cursor:PackedInt32Array=bin_offsets.duplicate()
		for t:int in items:
			var lo:Vector2i=Vector2i((bounds[t].position/BIN_STEP).floor())-bin_min
			var end:Vector2i=Vector2i((bounds[t].end/BIN_STEP).floor())-bin_min
			for z:int in range(lo.y,end.y+1):
				for x:int in range(lo.x,end.x+1):
					var k:int=z*bin_size.x+x
					bin_items[cursor[k]]=t;cursor[k]+=1
		use_bins=true
	func blocked_bvh(p:Vector3)->bool:
		var qx:float=float(p.x)-ratio_x*float(p.y)
		var qz:float=float(p.z)-ratio_z*float(p.y)
		return root_id>=0 and visit(root_id,Vector2(qx,qz),qx,qz,float(p.y)+RAY_EPS*float(d.y))
	func split(items:Array[int])->int:
		var bb:Rect2=bounds[items[0]]
		var top:float=-INF
		for t:int in items:
			bb=bb.merge(bounds[t]);top=maxf(top,tops[t])
		var id:int=nodes.size();nodes.append({})
		if items.size()<=6:
			var start:int=leaves.size()
			for t:int in items:leaves.append(t)
			nodes[id]={"bb":bb,"top":top,"start":start,"count":items.size(),"l":-1,"r":-1}
		else:
			var axis:int=0 if bb.size.x>=bb.size.y else 1
			items.sort_custom(func(a:int,b:int)->bool:return bounds[a].get_center()[axis]<bounds[b].get_center()[axis])
			var mid:int=items.size()/2
			var left:Array[int]=items.slice(0,mid)
			var right:Array[int]=items.slice(mid)
			var l:int=split(left)
			var r:int=split(right)
			nodes[id]={"bb":bb,"top":top,"start":0,"count":0,"l":l,"r":r}
		return id
	func accepts(t:int,u:float,v:float)->bool:
		var material:int=src.ids[t]
		if material<0:return true
		var m:Dictionary=src.mats[material]
		var i:int=t*3
		var w:float=1.0-u-v
		var tex:Vector2=(src.uv[i]*w+src.uv[i+1]*u+src.uv[i+2]*v)*m.scale+m.offset
		var x:int=posmod(floori(tex.x*float(m.w)),m.w)
		var y:int=posmod(floori(tex.y*float(m.h)),m.h)
		var alpha:float=float(m.data[(y*m.w+x)*4+3])/255.0
		var factor:float=src.va[i]*w+src.va[i+1]*u+src.va[i+2]*v
		return alpha*float(m.factor)*factor>=float(m.cutoff)
	func hit(t:int,q:Vector2,qx:float,qz:float,min_y:float)->bool:
		if tops[t]<=min_y or not bounds[t].has_point(q):return false
		var i:int=t*3
		var dx:float=qx-px[i]
		var dz:float=qz-pz[i]
		var u:float=(dx*(pz[i+2]-pz[i])-dz*(px[i+2]-px[i]))*inv_det[t]
		var v:float=((px[i+1]-px[i])*dz-(pz[i+1]-pz[i])*dx)*inv_det[t]
		if u< -0.000001 or u>1.000001 or v< -0.000001 or u+v>1.000001:return false
		var y:float=ys[i]+(ys[i+1]-ys[i])*u+(ys[i+2]-ys[i])*v
		return y>min_y and accepts(t,u,v)
	func visit(id:int,q:Vector2,qx:float,qz:float,min_y:float)->bool:
		var node:Dictionary=nodes[id]
		if float(node.top)<=min_y or not node.bb.has_point(q):return false
		if node.count>0:
			for j:int in range(node.start,node.start+node.count):
				if hit(leaves[j],q,qx,qz,min_y):return true
			return false
		return visit(node.l,q,qx,qz,min_y) or visit(node.r,q,qx,qz,min_y)
	func blocked(p:Vector3)->bool:
		var qx:float=float(p.x)-ratio_x*float(p.y)
		var qz:float=float(p.z)-ratio_z*float(p.y)
		if not use_bins:return root_id>=0 and visit(root_id,Vector2(qx,qz),qx,qz,float(p.y)+RAY_EPS*float(d.y))
		var bx:int=floori(qx/BIN_STEP)-bin_min.x
		var bz:int=floori(qz/BIN_STEP)-bin_min.y
		if bx<0 or bz<0 or bx>=bin_size.x or bz>=bin_size.y:return false
		var k:int=bz*bin_size.x+bx
		var q:Vector2=Vector2(qx,qz)
		var min_y:float=float(p.y)+RAY_EPS*float(d.y)
		for j:int in range(bin_offsets[k],bin_offsets[k+1]):
			if hit(bin_items[j],q,qx,qz,min_y):return true
		return false
	func brute(p:Vector3)->bool:
		# Independent 3D Moller-Trumbore in double scalar arithmetic; no
		# light-space projection, bounds or barycentric coefficients.
		var pts:PackedVector3Array=src.points
		var dx:float=d.x
		var dy:float=d.y
		var dz:float=d.z
		for t:int in range(src.ids.size()):
			var i:int=t*3
			var a:Vector3=pts[i]
			var b:Vector3=pts[i+1]
			var c:Vector3=pts[i+2]
			var ex:float=float(b.x)-float(a.x)
			var ey:float=float(b.y)-float(a.y)
			var ez:float=float(b.z)-float(a.z)
			var fx:float=float(c.x)-float(a.x)
			var fy:float=float(c.y)-float(a.y)
			var fz:float=float(c.z)-float(a.z)
			var hx:float=dy*fz-dz*fy
			var hy:float=dz*fx-dx*fz
			var hz:float=dx*fy-dy*fx
			var det:float=ex*hx+ey*hy+ez*hz
			if absf(det)<0.000000001:continue
			var sx:float=float(p.x)-float(a.x)
			var sy:float=float(p.y)-float(a.y)
			var sz:float=float(p.z)-float(a.z)
			var u:float=(sx*hx+sy*hy+sz*hz)/det
			if u< -0.000001 or u>1.000001:continue
			var qx:float=sy*ez-sz*ey
			var qy:float=sz*ex-sx*ez
			var qz:float=sx*ey-sy*ex
			var v:float=(dx*qx+dy*qy+dz*qz)/det
			if v< -0.000001 or u+v>1.000001:continue
			if (fx*qx+fy*qy+fz*qz)/det>RAY_EPS and accepts(t,u,v):return true
		return false

static func receiver(grid:PackedFloat32Array,x_mm:int,z_mm:int,layer:int,base_mm:Vector2i)->Vector3:
	# Local integer millimetres make overlapping gutter samples identical.
	var ix:int=floori(float(x_mm)/500.0)+1
	var iz:int=floori(float(z_mm)/500.0)+1
	var tx:float=float(posmod(x_mm,500))/500.0
	var tz:float=float(posmod(z_mm,500))/500.0
	var a:float=grid[iz*HEIGHT_N+ix]
	var b:float=grid[iz*HEIGHT_N+ix+1]
	var c:float=grid[(iz+1)*HEIGHT_N+ix]
	var d:float=grid[(iz+1)*HEIGHT_N+ix+1]
	var h:float
	var dx:float
	var dz:float
	if tx+tz<=1.0:
		h=a+(b-a)*tx+(c-a)*tz;dx=2.0*(b-a);dz=2.0*(c-a)
	else:
		h=d+(c-d)*(1.0-tx)+(b-d)*(1.0-tz);dx=2.0*(d-c);dz=2.0*(d-b)
	var n:Vector3=Vector3(-dx,1.0,-dz).normalized()
	return Vector3(float(base_mm.x+x_mm)*0.001,h+float(layer)*0.5,float(base_mm.y+z_mm)*0.001)+n*0.0005

func cancelled(ticket:int)->bool:
	guard.lock();var changed:bool=serial!=ticket;guard.unlock()
	return changed
func cancel_job()->void:
	guard.lock();serial+=1;guard.unlock()
func bake_data(data:Dictionary,grid:PackedFloat32Array,base:Vector2,ticket:int)->Dictionary:
	var start:int=Time.get_ticks_usec()
	var g:PackedByteArray=PackedByteArray()
	var v:PackedByteArray=PackedByteArray()
	g.resize(GROUND*GROUND*4);v.resize(VOL_W*VOL_H*4)
	var mm:Vector2i=Vector2i((base*1000.0).round())
	var nodes_max:int=0
	var parity_n:int=0
	var parity_bad:int=0
	var bin_n:int=0
	var bin_bad:int=0
	var bin_peak:int=0
	for hour:int in range(3):
		var tree:RayTree=RayTree.new()
		tree.build(data,sun_basis(float(hour)/4.0).z)
		nodes_max=maxi(nodes_max,tree.nodes.size())
		if tree.use_bins:
			bin_peak=maxi(bin_peak,tree.bin_items.size()*4+tree.bin_offsets.size()*4)
			var rng_bin:RandomNumberGenerator=RandomNumberGenerator.new()
			rng_bin.seed=3719+hour
			for j:int in range(4096):
				var p:Vector3=receiver(grid,rng_bin.randi_range(-300,64300),rng_bin.randi_range(-300,64300),j%16,mm)
				bin_n+=1
				if tree.blocked(p)!=tree.blocked_bvh(p):bin_bad+=1
		print("A3_CPU_TREE hour=",hour," nodes=",tree.nodes.size()," bins=",tree.bin_items.size()," parity=",bin_bad)
		# Bounded brute-force comparison on small calibration geometry only.
		if data.ids.size()<=128:
			var rng:RandomNumberGenerator=RandomNumberGenerator.new()
			rng.seed=2719+hour
			for j:int in range(2048):
				var x:int=rng.randi_range(0,64000)
				var z:int=rng.randi_range(0,64000)
				var p:Vector3=receiver(grid,x,z,j%5,mm)
				parity_n+=1
				if tree.blocked(p)!=tree.brute(p):
					parity_bad+=1
					if parity_bad<=4:print("A3_CPU_PARITY_MISMATCH hour=",hour," p=",p," bvh=",tree.blocked(p)," brute=",tree.brute(p))
			# Edge and near-grazing rays from canonical geometry; avoid exact
			# shared triangle boundary ambiguity by using small offsets.
			var pts:PackedVector3Array=data.points
			for i:int in range(pts.size()):
				for offset:Vector3 in [Vector3(0.0002,0,0),Vector3(-0.0002,0,0),Vector3(0,0,0.0002),Vector3(0,0,-0.0002)]:
					var p:Vector3=pts[i]-tree.d*0.75+offset
					parity_n+=1
					if tree.blocked(p)!=tree.brute(p):
						parity_bad+=1
						if parity_bad<=4:print("A3_CPU_PARITY_MISMATCH hour=",hour," p=",p," bvh=",tree.blocked(p)," brute=",tree.brute(p))
		# A row's four base receiver samples are identical for every
		# volume layer; reuse them instead of 16 repeated height/normal evaluations.
		for kind:int in range(2):
			var pitch:int=GROUND if kind==0 else VOL_W
			var layers:int=1 if kind==0 else 16
			var step:int=100 if kind==0 else 400
			var row:PackedVector3Array=PackedVector3Array()
			row.resize(pitch*4)
			for z:int in range(pitch):
				if cancelled(ticket):return {"error":"cancelled"}
				for x:int in range(pitch):
					for sy:int in range(2):
						for sx:int in range(2):
							var lx:int=x*step-step*3/4+sx*step/2
							var lz:int=z*step-step*3/4+sy*step/2
							row[x*4+sy*2+sx]=receiver(grid,lx,lz,0,mm)
				for layer:int in range(layers):
					var offset:Vector3=Vector3(0,float(layer)*0.5,0)
					for x:int in range(pitch):
						var lit:int=0
						for i:int in range(4):
							if not tree.blocked(row[x*4+i]+offset):lit+=1
						var idx:int=((layer*pitch+z)*pitch+x)*4
						var val:int=roundi(float(lit)*255.0/4.0)
						if kind==0:
							g[idx+hour]=val
							if hour==1:g[idx+3]=val
						else:
							v[idx+hour]=val
							if hour==1:v[idx+3]=val
	return {"g":g,"v":v,"h":grid.to_byte_array(),"worker_ms":float(Time.get_ticks_usec()-start)/1000.0,"nodes":nodes_max,"parity_n":parity_n,"parity_bad":parity_bad,"bin_n":bin_n,"bin_bad":bin_bad,"bin_peak":bin_peak}

func request(parent:Node,page:Vector2i,k:String,page_min:Vector2,grid:PackedFloat32Array,sources:Array[MeshInstance3D],ymin:float,ymax:float,halo:float,opaque_shaders:Array[Shader],alpha:Dictionary={}) -> Dictionary:
	if k.length()!=64 or not k.is_valid_hex_number() or grid.size()!=HEIGHT_N*HEIGHT_N or sources.is_empty() or sources.size()>MAX_MESHES or halo<halo_required(ymin,ymax) or halo>64.0 or ymax-ymin>40.0:return {"error":"snapshot bounds/halo"}
	if not expected.has(page) and expected.size()>=25:return {"error":"page budget"}
	expected[page]=k
	if not get_ready(page,k).is_empty():return {"hit":"ram"}
	if active:return {"error":"busy"}
	active=true
	var start:int=Time.get_ticks_usec()
	var cached:Dictionary=disk_read(k)
	if not cached.is_empty():
		var ok:bool=publish(page,k,cached)
		active=false
		if ok:disk_hits+=1
		return {"hit":"disk","ok":ok,"io_ms":float(Time.get_ticks_usec()-start)/1000.0}
	var data:Dictionary=snapshot(sources,opaque_shaders,alpha)
	if data.has("error"):active=false;return data
	var snapshot_ms:float=float(Time.get_ticks_usec()-start)/1000.0
	guard.lock();serial+=1;var ticket:int=serial;guard.unlock()
	worker=Thread.new()
	var err:Error=worker.start(bake_data.bind(data,grid.duplicate(),page_min,ticket),Thread.PRIORITY_LOW)
	if err!=OK:active=false;return {"error":"worker start"}
	while worker.is_alive():
		await parent.get_tree().process_frame
		if expected.get(page,"")!=k:cancel_job()
	var row:Dictionary=worker.wait_to_finish()
	worker=null
	active=false
	if expected.get(page,"")!=k:return {"error":"stale"}
	if row.has("error"):return row
	bakes+=1
	var ok:bool=publish(page,k,row)
	var stored:bool=ok and disk_write(k,row)
	last_stats={"parity_n":row.parity_n,"parity_bad":row.parity_bad}
	return {"ok":ok,"disk":stored,"bake_ms":float(Time.get_ticks_usec()-start)/1000.0,"snapshot_ms":snapshot_ms,"worker_ms":row.worker_ms,"triangles":data.ids.size(),"nodes":row.nodes,"parity_n":row.parity_n,"parity_bad":row.parity_bad,"bin_n":row.bin_n,"bin_bad":row.bin_bad,"bin_peak_bytes":row.bin_peak,"bytes":MAX_BYTES,"snapshot_array_bytes":data.points.size()*12+data.uv.size()*8+data.va.size()*4+data.ids.size()*4+data.alpha_bytes,"ground_bytes":GROUND*GROUND*4,"volume_bytes":VOL_W*VOL_H*4,"depth_color_target_bytes":0}

static func adapt_shader(source: Shader,terrain: bool) -> Shader:
	var code: String=source.code
	if code.contains("void light("):return null
	var inc: String=INCLUDE.code
	var idx: int=code.find("void vertex()")
	if idx<0:
		idx=code.find("void fragment()")
		code=code.insert(idx,"void vertex(){a3_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}\n")
	else:
		var brace: int=code.find("{",idx)
		code=code.insert(brace+1,"a3_world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;")
	idx=code.find("void vertex()")
	code=code.insert(idx,inc+"\n")
	idx=code.find("{",code.find("void fragment()"))
	code=code.insert(idx+1,"a3_visibility=a3_sample(a3_world+vec3(a3_rebase.x,0.0,a3_rebase.y));")
	var out: Shader=Shader.new();out.code=code
	return out

static func bind(mat: ShaderMaterial,row: Dictionary,page_min: Vector2,clock: float,terrain: bool,rebase: Vector2=Vector2.ZERO) -> void:
	mat.set_shader_parameter("a3_ready",not row.is_empty())
	mat.set_shader_parameter("a3_page_min",page_min)
	mat.set_shader_parameter("a3_clock",clock)
	mat.set_shader_parameter("a3_terrain_receiver",terrain)
	mat.set_shader_parameter("a3_rebase",rebase)
	if row.is_empty():return
	mat.set_shader_parameter("a3_ground",row.ground)
	mat.set_shader_parameter("a3_volume",row.volume)
	mat.set_shader_parameter("a3_heights",row.heights)
