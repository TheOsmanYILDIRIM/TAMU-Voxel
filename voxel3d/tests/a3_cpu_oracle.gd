extends SceneTree
# Independent analytic ray oracle: no read of GPU depth, mask, camera or bias.
const Bake=preload("res://voxel3d/a3_cpu_bvh.gd")
const PAGES:Array[Vector2i]=[Vector2i(-1,0),Vector2i.ZERO]
const CARD_X:float=2.0
const CARD_Z:float=32.0
const CARD_W:float=3.0
const CARD_H:float=3.0
var card_y:float
var atlas:Image
var stage:Node3D
var camera:Camera3D
var sun:DirectionalLight3D
var ground_node:MeshInstance3D
var ground_mat:ShaderMaterial
var sources:Array[MeshInstance3D]=[]
var boxes:Array[AABB]=[]
var expected:Dictionary={}
var grids:Dictionary={}
var rows:Dictionary={}
var out:String
var failures:int=0
var cache:Bake=Bake.new()
func _initialize()->void:call_deferred("run")
func check(ok:bool,label:String)->void:
	if not ok:
		failures+=1
		push_error("A3_ORACLE_FAIL "+label)
func height(x:float,z:float)->float:
	return 10.0+0.1*x+0.08*z+maxf(0.0,2.0-absf(x+4.0)*0.5)
func corner(k:Vector2i)->Vector2:return Vector2(k)*64.0
func grid(k:Vector2i)->PackedFloat32Array:
	var data:PackedFloat32Array=PackedFloat32Array()
	var c:Vector2=corner(k)
	for z:int in range(-1,130):
		for x:int in range(-1,130):data.append(height(c.x+float(x)*0.5,c.y+float(z)*0.5))
	return data
func ground_mesh(x_min:float=-100.0,x_max:float=100.0)->MeshInstance3D:
	var st:SurfaceTool=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xs:Array[float]=[x_min]
	for edge:float in [-8.0,-4.0,0.0]:
		if edge>x_min and edge<x_max:xs.append(edge)
	xs.append(x_max)
	for i:int in range(xs.size()-1):
		var a:Vector3=Vector3(xs[i],height(xs[i],-40),-40)
		var b:Vector3=Vector3(xs[i+1],height(xs[i+1],-40),-40)
		var c:Vector3=Vector3(xs[i+1],height(xs[i+1],104),104)
		var d:Vector3=Vector3(xs[i],height(xs[i],104),104)
		var n:Vector3=(c-a).cross(b-a).normalized()
		for p:Vector3 in [a,b,c,a,c,d]:
			st.set_normal(n)
			st.add_vertex(p)
	var node:MeshInstance3D=MeshInstance3D.new()
	node.mesh=st.commit()
	stage.add_child(node)
	var mat:StandardMaterial3D=StandardMaterial3D.new()
	mat.albedo_color=Color("#87966a")
	mat.roughness=1.0
	node.material_override=mat
	return node
func make_box(x:float,z:float,w:float,h:float,d:float,color:Color)->void:
	var mesh:BoxMesh=BoxMesh.new()
	mesh.size=Vector3(w,h,d)
	var node:MeshInstance3D=MeshInstance3D.new()
	node.mesh=mesh
	stage.add_child(node)
	node.position=Vector3(x,height(x,z)-0.05+h*0.5,z)
	var mat:StandardMaterial3D=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.roughness=1.0
	node.material_override=mat
	sources.append(node)
	boxes.append(AABB(node.position-mesh.size*0.5,mesh.size))
func make_card()->void:
	card_y=height(CARD_X+CARD_W*0.5,CARD_Z)+0.08
	var st:SurfaceTool=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points:Array[Vector3]=[Vector3(CARD_X,card_y+CARD_H,CARD_Z),Vector3(CARD_X+CARD_W,card_y+CARD_H,CARD_Z),Vector3(CARD_X+CARD_W,card_y,CARD_Z),Vector3(CARD_X,card_y,CARD_Z)]
	var coords:Array[Vector2]=[Vector2.ZERO,Vector2(1,0),Vector2.ONE,Vector2(0,1)]
	for i:int in [0,1,2,0,2,3]:
		st.set_normal(Vector3(0,0,1))
		st.set_uv((Vector2(8.5,8.5)+coords[i]*111.0)/Vector2(640,384))
		st.add_vertex(points[i])
	var n:MeshInstance3D=MeshInstance3D.new()
	n.mesh=st.commit();stage.add_child(n)
	var mat:StandardMaterial3D=StandardMaterial3D.new()
	mat.albedo_texture=load("res://voxel3d/vegetation_atlas.png")
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold=0.45
	mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	n.material_override=mat
	atlas=mat.albedo_texture.get_image()
	if atlas.is_compressed():atlas.decompress()
	sources.append(n)
# Separate scalar slab intersection, not GPU light-space projection.
func hit_box(p:Vector3,d:Vector3,b:AABB)->bool:
	var near:float=0.004
	var far:float=100.0
	for i:int in range(3):
		if absf(d[i])<0.000001:
			if p[i]<b.position[i] or p[i]>b.end[i]:return false
		else:
			var t0:float=(b.position[i]-p[i])/d[i]
			var t1:float=(b.end[i]-p[i])/d[i]
			near=maxf(near,minf(t0,t1));far=minf(far,maxf(t0,t1))
			if near>far:return false
	return true
func card_hit(p:Vector3,d:Vector3)->bool:
	if absf(d.z)<0.000001:return false
	var t:float=(CARD_Z-p.z)/d.z
	if t<=0.004:return false
	var q:Vector3=p+d*t
	var uv:Vector2=Vector2((q.x-CARD_X)/CARD_W,1.0-(q.y-card_y)/CARD_H)
	if uv.x<0.0 or uv.x>=1.0 or uv.y<0.0 or uv.y>=1.0:return false
	var texel:Vector2i=Vector2i((Vector2(8.5,8.5)+uv*111.0).floor())
	return atlas.get_pixelv(texel).a>=0.45
func sun_direction(hour:int)->Vector3:
	# Independently evaluate the agreed clock formula and Euler rotations.
	var t:float=float(hour)/4.0
	var pitch:float=deg_to_rad(-38.0-(0.625-0.375*cos(t*TAU))*28.0)
	var yaw:float=deg_to_rad(-40.0)
	return Vector3(sin(yaw)*cos(pitch),-sin(pitch),cos(yaw)*cos(pitch))
func coverage(p:Vector2,d:Vector3,step:float,layer:float)->Vector4:
	var lit:float=0
	var thin:float=0
	var card:float=0
	var solid:float=0
	for z:int in range(2):
		for x:int in range(2):
			var q:Vector2=p+(Vector2(x,z)-Vector2.ONE*0.5)*step*0.5
			var origin:Vector3=Vector3(q.x,height(q.x,q.y)+layer,q.y)
			var a:bool=hit_box(origin,d,boxes[0])
			var b:bool=hit_box(origin,d,boxes[1])
			var c:bool=card_hit(origin,d)
			lit+=float(not (a or b or c))*0.25
			thin+=float(a)*0.25;solid+=float(b)*0.25;card+=float(c)*0.25
	return Vector4(lit,thin,card,solid)
func make_expectations(k:Vector2i)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	var base:Vector2=corner(k)
	# Systematic, deterministic sample lattice around all caster projections;
	# independent controls across steep ridge and empty sloped terrain.
	for hour:int in range(4):
		var d:Vector3=sun_direction(hour)
		check(d.is_equal_approx(Bake.sun_basis(float(hour)/4.0).z),"clock direction "+str(hour))
		for layer:int in [0,1,3]:
			var step:float=0.1 if layer==0 else 0.4
			var res:int=640 if layer==0 else 160
			var pitch:int=res+2
			var x0:int=maxi(1,ceili((-14.0-base.x)/step))
			var x1:int=mini(res+1,floori((14.0-base.x)/step))
			var z0:int=maxi(1,ceili((22.0-base.y)/step))
			var z1:int=mini(res+1,floori((44.0-base.y)/step))
			var stride:int=2 if layer==0 else 1
			for z:int in range(z0,z1,stride):
				for x:int in range(x0,x1,stride):
					var p:Vector2=base+(Vector2(x,z)-Vector2.ONE*0.5)*step
					var exp:Vector4=coverage(p,d,step,float(layer)*0.5)
					result.append({"hour":hour,"layer":layer,"x":x,"y":z+layer*pitch,"expected":exp,"world":p})
	return result
func channel(c:Color,i:int)->float:return c[i]
func compare(k:Vector2i)->void:
	var g:Image=rows[k].ground.get_image()
	var v:Image=rows[k].volume.get_image()
	var stats:Dictionary={}
	for sample:Dictionary in expected[k]:
		var layer:int=sample.layer
		var hour:int=sample.hour
		var image:Image=g if layer==0 else v
		var p:Vector2i=Vector2i(sample.x,sample.y)
		var actual:float=channel(image.get_pixelv(p),hour)
		var truth:Vector4=sample.expected
		var tag:String="ground" if layer==0 else "volume"
		var group:String="clear"
		if truth.y>0.0:group="thin"
		elif truth.z>0.0:group="alpha"
		elif truth.w>0.0:group="solid"
		for name:String in [tag+"/"+str(hour)+"/all",tag+"/"+str(hour)+"/"+group]:
			if not stats.has(name):stats[name]={"n":0,"mae":0.0,"false_lit":0,"false_shadow":0,"dark_n":0,"lit_n":0,"max":0.0}
			var row:Dictionary=stats[name]
			var err:float=absf(actual-truth.x)
			row.n+=1;row.mae+=err;row.max=maxf(row.max,err)
			if truth.x<=0.25:
				row.dark_n+=1
				if actual>0.75:row.false_lit+=1
			if truth.x>=0.99:
				row.lit_n+=1
				if actual<0.25:row.false_shadow+=1
	for name:String in stats:
		var s:Dictionary=stats[name]
		s.mae/=float(s.n)
		print("A3_ORACLE_METRIC ",k," ",name," ",JSON.stringify(s))
		if name.ends_with("/all"):
			check(s.mae<=0.065,"coverage error "+name)
			check(float(s.false_shadow)/maxf(1.0,float(s.lit_n))<=0.01,"false shadow "+name)
			check(float(s.false_lit)/maxf(1.0,float(s.dark_n))<=0.12,"false lit "+name)
		elif name.ends_with("/clear"):
			check(s.mae<=0.01,"unoccluded control striping "+name)
		elif name.ends_with("/thin") or name.ends_with("/alpha") or name.ends_with("/solid"):
			if s.n>=12:check(s.mae<=0.30,"caster coverage "+name)
	g.save_png(out+"/cal_mask_"+str(k.x)+".png")
	# Human-view oracle coverage image, sparse samples on the exact texel lattice.
	var ref:Image=Image.create(Bake.GROUND,Bake.GROUND,false,Image.FORMAT_RGBA8)
	ref.fill(Color(0.5,0.5,0.5,1))
	for sample:Dictionary in expected[k]:
		if sample.layer!=0:continue
		var p:Vector2i=Vector2i(sample.x,sample.y)
		var c:Color=ref.get_pixelv(p)
		c[sample.hour]=sample.expected.x
		ref.set_pixelv(p,c)
	ref.save_png(out+"/cal_oracle_"+str(k.x)+".png")
func seam()->void:
	var a:Image=rows[PAGES[0]].ground.get_image()
	var b:Image=rows[PAGES[1]].ground.get_image()
	var count:int=0;var severe:int=0;var sum:float=0;var mx:float=0
	for z:int in range(Bake.GROUND):
		for x:int in range(2):
			var left:Color=a.get_pixel(640+x,z)
			var right:Color=b.get_pixel(x,z)
			for h:int in range(4):
				var e:float=absf(left[h]-right[h])*255.0
				count+=1;sum+=e;mx=maxf(mx,e)
				if e>64.0:severe+=1
	print("A3_ORACLE_SEAM samples=",count," mean=",sum/count," max=",mx," severe=",severe)
	check(sum/count<=0.25 and severe==0,"aligned seam")
func frames()->void:
	for i:int in range(4):await RenderingServer.frame_post_draw
func run()->void:
	out=OS.get_environment("A3_GPU_OUT")
	# Calibration CPU timing should not compete with uncapped software GL.
	Engine.max_fps=30
	root.size=Vector2i(540,960)
	stage=Node3D.new();root.add_child(stage)
	var env:WorldEnvironment=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#727982")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.6
	stage.add_child(env)
	sun=DirectionalLight3D.new();sun.light_energy=0.82;sun.shadow_enabled=false;stage.add_child(sun)
	camera=Camera3D.new();camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera);camera.current=true
	ground_node=ground_mesh();sources.append(ground_node)
	make_box(-2.5,34.0,0.16,4.0,0.16,Color("#78583b"))
	make_box(-7.0,36.0,1.6,2.8,1.6,Color("#857b68"))
	make_card()
	# This plane has slope <=0.61, lower than all four sun elevation tangents,
	# hence no other terrain intersections for rays starting on its top.
	var ymin:float=INF;var ymax:float=-INF
	for n:MeshInstance3D in sources:
		var box:AABB=n.global_transform*n.mesh.get_aabb()
		ymin=minf(ymin,box.position.y);ymax=maxf(ymax,box.end.y)
	check(Bake.halo_required(ymin,ymax)<=36.0,"actual full halo")
	for k:Vector2i in PAGES:
		grids[k]=grid(k)
		expected[k]=make_expectations(k)
		print("A3_ORACLE_EXPECTED ",k," samples=",expected[k].size())
	# Expected samples are complete before first GPU capture.
	var opaque:Array[Shader]=[]
	for k:Vector2i in PAGES:
		var key:String=Bake.key(1,"analytic-cpu-bvh-v1",k,{"all":1},{})
		var result:Dictionary=await cache.request(stage,k,key,corner(k),grids[k],sources,ymin,ymax,36.0,opaque)
		print("A3_ORACLE_BAKE ",k," ",result)
		check(int(result.get("parity_n",0))>=6144 and int(result.get("parity_bad",-1))==0,"BVH vs brute parity")
		rows[k]=cache.get_ready(k,key)
		if rows[k].is_empty():check(false,"publish "+str(k));quit(1);return
		compare(k)
	seam()
	var warm:Bake=Bake.new()
	warm.dir=cache.dir
	var warm_key:String=Bake.key(1,"analytic-cpu-bvh-v1",PAGES[0],{"all":1},{})
	var hit:Dictionary=await warm.request(stage,PAGES[0],warm_key,corner(PAGES[0]),grids[PAGES[0]],sources,ymin,ymax,36.0,opaque)
	print("A3_CPU_WARM ",hit)
	check(hit.get("hit")=="disk" and warm.get_ready(PAGES[0],warm_key).ground.get_image().get_data()==rows[PAGES[0]].ground.get_image().get_data(),"disk warm parity")
	warm.park(PAGES[0]);check(warm.get_ready(PAGES[0],warm_key).is_empty(),"park no stale")
	var edit_key:String=Bake.key(1,"analytic-cpu-bvh-v1",PAGES[0],{"all":2},{})
	warm.call_deferred("invalidate",PAGES[0])
	var stale:Dictionary=await warm.request(stage,PAGES[0],edit_key,corner(PAGES[0]),grids[PAGES[0]],sources,ymin,ymax,36.0,opaque)
	print("A3_CPU_STALE ",stale)
	check(stale.get("error")=="stale" and warm.get_ready(PAGES[0],edit_key).is_empty(),"stale worker reject")
	Engine.max_fps=0
	var src:Shader=Shader.new()
	src.code="shader_type spatial; render_mode diffuse_lambert,specular_disabled; void fragment(){ALBEDO=vec3(0.53,0.59,0.42);ROUGHNESS=1.0;}"
	ground_node.hide()
	var mats:Dictionary={}
	for k:Vector2i in PAGES:
		var c:Vector2=corner(k)
		var n:MeshInstance3D=ground_mesh(c.x,c.x+64.0)
		var mat:ShaderMaterial=ShaderMaterial.new()
		mat.shader=Bake.adapt_shader(src,true)
		n.material_override=mat
		mats[k]=mat
	var target:Vector3=Vector3(-4.0,height(-4.0,33.0),33.0)
	for hour:int in range(4):
		var clock:float=float(hour)/4.0
		var d:float=Bake.daylight(clock)
		sun.rotation_degrees=Vector3(-38.0-d*28.0,-40,0)
		for k:Vector2i in PAGES:Bake.bind(mats[k],rows[k],corner(k),clock,true)
		for span:float in [14.0,24.0]:
			camera.size=span
			for yaw:int in range(5):
				var dir:Vector3=Vector3(10,10,10).rotated(Vector3.UP,float(yaw)*PI*0.5) if yaw<4 else Vector3(0,17,0.001)
				camera.position=target+dir;camera.look_at(target)
				await frames()
				root.get_texture().get_image().save_png(out+"/cal_%02d_%d_y%d.png"%[hour*6,int(span),yaw])
	camera.size=14.0
	camera.position=target+Vector3(10,10,10);camera.look_at(target)
	for clock:float in [0.124,0.126,0.874,0.876,0.99,0.0]:
		var d:float=Bake.daylight(clock)
		sun.rotation_degrees=Vector3(-38.0-d*28.0,-40,0)
		for nearest:bool in [false,true]:
			for k:Vector2i in PAGES:
				Bake.bind(mats[k],rows[k],corner(k),clock,true)
				mats[k].set_shader_parameter("a3_nearest_profile",nearest)
			await frames()
			root.get_texture().get_image().save_png(out+"/profile_%04d_%d.png"%[roundi(clock*1000),int(nearest)])
	for k:Vector2i in PAGES:mats[k].set_shader_parameter("a3_nearest_profile",false)
	await frames()
	var before:PackedByteArray=root.get_texture().get_image().get_data()
	stage.position=Vector3(64,0,0)
	for k:Vector2i in PAGES:Bake.bind(mats[k],rows[k],corner(k),0.0,true,Vector2(-64,0))
	await frames()
	var after:Image=root.get_texture().get_image()
	after.save_png(out+"/negative_rebase.png")
	var bytes:PackedByteArray=after.get_data()
	var error:float=0.0
	for i:int in range(bytes.size()):error+=absi(int(bytes[i])-int(before[i]))
	print("A3_ORACLE_NEG_REBASE_MAE ",error/float(bytes.size()))
	check(error/float(bytes.size())<1.0,"negative rebase")
	print("A3_ORACLE_FAILURES=",failures)
	quit(0 if failures==0 else 1)
