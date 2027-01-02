extends SceneTree
const Bake=preload("res://voxel3d/a3_cpu_bvh.gd")
const Backend=preload("res://voxel3d/tamu3d_surface_backend.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const Models=preload("res://voxel3d/models.gd")
const Plant=preload("res://voxel3d/vegetation.gd")
const SEED:int=20261205
const WEST:Vector2i=Vector2i(-2,6)
const EAST:Vector2i=Vector2i(-1,6)
const PAGES:Array[Vector2i]=[WEST,EAST]
var stage:Node3D
var backend:Backend
var sun:DirectionalLight3D
var camera:Camera3D
var env:WorldEnvironment
var actor:MeshInstance3D
var bench:MeshInstance3D
var cache:Bake=Bake.new()
var facts:Dictionary={}
var grids:Dictionary={}
var keys:Dictionary={}
var objects:Array[MeshInstance3D]=[]
var sources:Array[MeshInstance3D]=[]
var rows:Dictionary={}
var originals:Dictionary={}
var candidates:Dictionary={}
var page_for:Dictionary={}
var opaque:Array[Shader]=[]
var alpha:Dictionary={}
var clock:float=0.0
var rebase:Vector2=Vector2.ZERO
var out:String
var failures:int=0
var center:Vector3
var y_min:float=INF
var y_max:float=-INF
func _initialize()->void:call_deferred("run")
func check(ok:bool,label:String)->void:
	if not ok:
		failures+=1
		push_error("A3_CPU_REAL_FAIL "+label)
func page_min(k:Vector2i)->Vector2:return Vector2(k)*64.0-Vector2.ONE*32.0
func page_of(p:Vector3)->Vector2i:return Vector2i(floori((p.x+32.0)/64.0),floori((p.z+32.0)/64.0))
func ground(p:Vector2)->float:return backend.visual_height(Vector3(p.x,0,p.y))
func grid_for(k:Vector2i)->PackedFloat32Array:
	var data:PackedFloat32Array=PackedFloat32Array()
	var corner:Vector2=page_min(k)
	for z:int in range(-1,130):
		for x:int in range(-1,130):
			data.append(ground(corner+Vector2(x,z)*0.5))
	return data
func append_object(n:Node)->void:
	if n is MeshInstance3D:
		var m:MeshInstance3D=n as MeshInstance3D
		if m.mesh!=null:
			objects.append(m);sources.append(m)
	for child:Node in n.get_children():append_object(child)
func bounds()->void:
	y_min=INF;y_max=-INF
	for m:MeshInstance3D in sources:
		var box:AABB=m.global_transform*m.mesh.get_aabb()
		y_min=minf(y_min,box.position.y)
		y_max=maxf(y_max,box.end.y)
func make_key(k:Vector2i,revision:int)->String:
	var revisions:Dictionary={}
	for page:Vector2i in backend.pages:revisions[str(page)]=revision
	return Bake.key(SEED,"fixed-5e9c6a7-northern-fixture",k,revisions,{"bench":revision})
func build_bake(k:Vector2i,revision:int)->bool:
	keys[k]=make_key(k,revision)
	grids[k]=grid_for(k)
	var result:Dictionary=await cache.request(stage,k,keys[k],page_min(k),grids[k],sources,y_min,y_max,64.0,opaque,alpha)
	print("A3_CPU_REAL_BAKE ",k," ",result)
	check(int(result.get("bin_n",0))>=12288 and int(result.get("bin_bad",-1))==0,"spatial bins vs BVH")
	rows[k]=cache.get_ready(k,keys[k])
	return not result.has("error") and not rows[k].is_empty()
func material_candidate(original:Material)->ShaderMaterial:
	var m:ShaderMaterial=ShaderMaterial.new()
	if original is ShaderMaterial:
		var src:ShaderMaterial=original as ShaderMaterial
		m.shader=Bake.adapt_shader(src.shader,false)
		if m.shader==null:return null
		for u:Dictionary in src.shader.get_shader_uniform_list():m.set_shader_parameter(u.name,src.get_shader_parameter(u.name))
	elif original is BaseMaterial3D:
		var src:BaseMaterial3D=original as BaseMaterial3D
		var code:String="""shader_type spatial;
render_mode diffuse_lambert,specular_disabled,CULL;
uniform sampler2D albedo_tex:source_color,filter_linear_mipmap,repeat_enable,hint_default_white;
uniform vec4 albedo_factor:source_color=vec4(1.0);
uniform vec2 uv_scale=vec2(1.0);
uniform vec2 uv_offset=vec2(0.0);
uniform bool color_vertex=false;
uniform bool cutout=false;
uniform float cutoff=0.5;
void fragment(){
 vec4 c=texture(albedo_tex,UV*uv_scale+uv_offset)*albedo_factor;
 if(color_vertex)c*=COLOR;
 if(cutout&&c.a<cutoff)discard;
 ALBEDO=c.rgb;
 ROUGHNESS=1.0;
}
"""
		code=code.replace("CULL",["cull_back","cull_front","cull_disabled"][src.cull_mode])
		var shader:Shader=Shader.new();shader.code=code
		m.shader=Bake.adapt_shader(shader,false)
		m.set_shader_parameter("albedo_tex",src.albedo_texture)
		m.set_shader_parameter("albedo_factor",src.albedo_color)
		m.set_shader_parameter("uv_scale",Vector2(src.uv1_scale.x,src.uv1_scale.y))
		m.set_shader_parameter("uv_offset",Vector2(src.uv1_offset.x,src.uv1_offset.y))
		m.set_shader_parameter("color_vertex",src.vertex_color_use_as_albedo)
		m.set_shader_parameter("cutout",src.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
		m.set_shader_parameter("cutoff",src.alpha_scissor_threshold)
		print("A3_CPU_REAL_STD ",src.resource_name," rough=",src.roughness," metallic=",src.metallic," normal=",src.normal_enabled," transparency=",src.transparency)
	else:return null
	return m
func prepare_receivers()->void:
	for k:Vector2i in PAGES:
		var row:Dictionary=backend.fixed_pages[k]
		var base:ShaderMaterial=row.mat
		var m:ShaderMaterial=base.duplicate() as ShaderMaterial
		m.shader=Bake.adapt_shader(base.shader,true)
		for u:Dictionary in base.shader.get_shader_uniform_list():m.set_shader_parameter(u.name,base.get_shader_parameter(u.name))
		Bake.bind(m,rows[k],page_min(k),clock,true)
		for tile:MeshInstance3D in row.tiles.values():
			originals[tile]=tile.material_override
			candidates[tile]=m
			page_for[tile]=k
	for mesh:MeshInstance3D in objects+[actor]:
		var k:Vector2i=page_of(mesh.global_position)
		if not rows.has(k):continue
		# All real surfaces keep their mesh and texture; standard material
		# Lambert adapter is explicitly a visual candidate, not exact PBR parity.
		var mats:Array[Material]=[]
		var orig:Array[Material]=[]
		for s:int in range(mesh.mesh.get_surface_count()):
			var source:Material=mesh.get_active_material(s)
			orig.append(mesh.get_surface_override_material(s))
			var m:ShaderMaterial=material_candidate(source)
			check(m!=null,"receiver material supported")
			if m!=null:Bake.bind(m,rows[k],page_min(k),clock,false)
			mats.append(m)
		originals[mesh]={"override":mesh.material_override,"surfaces":orig}
		candidates[mesh]=mats
		page_for[mesh]=k
func rebind()->void:
	for node:MeshInstance3D in candidates:
		var k:Vector2i=page_of(node.global_position+Vector3(rebase.x,0,rebase.y)) if node==actor else page_for[node]
		var row:Dictionary=rows.get(k,{})
		var m:Variant=candidates[node]
		if m is ShaderMaterial:Bake.bind(m,row,page_min(k),clock,true,rebase)
		else:
			for mat:ShaderMaterial in m:
				if mat!=null:Bake.bind(mat,row,page_min(k),clock,false,rebase)
func mode(baked:bool)->void:
	for m:MeshInstance3D in sources:
		m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if baked else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for node:MeshInstance3D in candidates:
		var mat:Variant=candidates[node]
		if mat is ShaderMaterial:node.material_override=mat if baked else originals[node]
		else:
			node.material_override=null if baked else originals[node].override
			for s:int in range(mat.size()):node.set_surface_override_material(s,mat[s] if baked else originals[node].surfaces[s])
	sun.shadow_enabled=true
	# Actor native caster is retained, independent of the static bake.
	rebind()
func light_at(t:float)->void:
	clock=t
	var d:float=Bake.daylight(t)
	sun.rotation_degrees=Vector3(-38.0-d*28.0,-40.0,0)
	sun.light_energy=d*0.82
	env.environment.ambient_light_energy=0.30+d*0.32
	rebind()
func pose(target:Vector3,span:float,dir:Vector3)->void:
	camera.size=span
	camera.position=target+dir
	camera.look_at(target,Vector3.FORWARD if absf(dir.normalized().dot(Vector3.UP))>0.99 else Vector3.UP)
func frames()->void:
	for i:int in range(5):await RenderingServer.frame_post_draw
func snap(label:String)->void:
	var im:Image=root.get_texture().get_image()
	check(im.save_png(out+"/"+label+".png")==OK,"capture")
func capture(label:String,baked:bool,measure:bool=false)->void:
	mode(baked)
	await frames()
	await snap(label+("_baked" if baked else "_native"))
	if not measure:return
	var ms:Array[float]=[]
	var draws:float=0;var tri:float=0
	for i:int in range(20):
		var t:int=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		ms.append(float(Time.get_ticks_usec()-t)/1000.0)
		draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		tri+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	ms.sort()
	print("A3_CPU_REAL_VIEW ",label," baked=",baked," p50=",ms[10]," p95=",ms[18]," draws=",draws/20.0," tri=",tri/20.0)
func pair(label:String,measure:bool=false)->void:
	await capture(label,false,measure)
	await capture(label,true,measure)
func shadow_roi()->void:
	mode(false);light_at(0.5)
	pose(center,24.0,Vector3(0,17,0.001))
	await frames()
	var on:Image=root.get_texture().get_image()
	await snap("roi_native_on")
	sun.shadow_enabled=false
	await frames()
	var off:Image=root.get_texture().get_image()
	await snap("roi_native_off")
	sun.shadow_enabled=true
	var im:Image=rows[WEST].ground.get_image()
	var dark:Array[float]=[];var lit:Array[float]=[]
	var corner:Vector2=page_min(WEST)
	# Use visible terrain sample points outside all projected object footprints,
	# split into local baked shadow and nearby control pixels.
	for z:int in range(-55,56):
		for x:int in range(-30,31):
			var p:Vector2=Vector2(center.x,center.z)+Vector2(x,z)*0.2
			var hidden:bool=false
			for obj:MeshInstance3D in objects+[actor]:
				var box:AABB=obj.global_transform*obj.mesh.get_aabb()
				if p.x>=box.position.x-0.1 and p.x<=box.end.x+0.1 and p.y>=box.position.z-0.1 and p.y<=box.end.z+0.1:hidden=true;break
			if hidden:continue
			var h:float=ground(p)
			var screen:Vector2=camera.unproject_position(Vector3(p.x,h,p.y))
			if screen.x<1 or screen.x>=539 or screen.y<1 or screen.y>=959:continue
			var xy:Vector2i=Vector2i((p-corner)*10.0)+Vector2i.ONE
			if xy.x<0 or xy.y<0 or xy.x>=642 or xy.y>=642:continue
			var vis:float=im.get_pixelv(xy).b
			var a:Color=on.get_pixelv(Vector2i(screen));var b:Color=off.get_pixelv(Vector2i(screen))
			var diff:float=(b.r+b.g+b.b-a.r-a.g-a.b)/3.0
			if vis<0.25:dark.append(diff)
			elif vis>0.99:lit.append(diff)
	if dark.size()<10 or lit.size()<10:print("A3_CPU_REAL_NATIVE_PARITY=false unsupported ROI");return
	dark.sort();lit.sort()
	var sd:float=dark[dark.size()/2];var ld:float=lit[lit.size()/2]
	print("A3_CPU_REAL_ROI dark=",dark.size()," lit=",lit.size()," shadow_median=",sd," lit_median=",ld)
	print("A3_CPU_REAL_NATIVE_PARITY=",sd>ld+0.025)
	# Native ROI remains a separately failed equivalence gate; never label this CPU candidate equivalent.
func ray_box(p:Vector3,d:Vector3,b:AABB)->bool:
	var near:float=0.0
	var far:float=128.0
	for axis:int in range(3):
		if absf(d[axis])<0.000000001:
			if p[axis]<b.position[axis] or p[axis]>b.end[axis]:return false
		else:
			var a:float=(b.position[axis]-p[axis])/d[axis]
			var c:float=(b.end[axis]-p[axis])/d[axis]
			near=maxf(near,minf(a,c));far=minf(far,maxf(a,c))
			if near>far:return false
	return true
func real_oracle()->Dictionary:
	var groups:Array[Dictionary]=[]
	for mesh:MeshInstance3D in sources:
		var data:Dictionary=Bake.snapshot([mesh],opaque,alpha)
		if data.has("error"):check(false,"oracle source");return {}
		var tree:Bake.RayTree=Bake.RayTree.new()
		tree.src=data
		groups.append({"tree":tree,"box":(mesh.global_transform*mesh.mesh.get_aabb()).grow(0.002)})
	var result:Dictionary={}
	for k:Vector2i in PAGES:
		var samples:Array[Dictionary]=[]
		var base:Vector2=page_min(k)
		var mm:Vector2i=Vector2i((base*1000).round())
		# Predetermined strata around trees, seam, and unobstructed slope.
		var focus:Vector2=Vector2(center.x,center.z) if k==WEST else Vector2(center.x+34,center.z)
		var rng:RandomNumberGenerator=RandomNumberGenerator.new();rng.seed=314159+k.x
		for hour:int in range(3):
			var d:Vector3=Bake.sun_basis(float(hour)/4.0).z
			for entry:Dictionary in groups:entry.tree.d=d
			for i:int in range(64):
				var px:int=clampi(roundi((focus.x-base.x)*10.0)+rng.randi_range(-100,100),1,640)
				var pz:int=clampi(roundi((focus.y-base.y)*10.0)+rng.randi_range(-100,100),1,640)
				var lit:int=0
				for sy:int in range(2):
					for sx:int in range(2):
						var p:Vector3=Bake.receiver(grids[k],px*100-75+sx*50,pz*100-75+sy*50,0,mm)
						var hit:bool=false
						for entry:Dictionary in groups:
							if ray_box(p,d,entry.box) and entry.tree.brute(p):hit=true;break
						if not hit:lit+=1
				samples.append({"x":px,"z":pz,"hour":hour,"lit":roundi(float(lit)*255.0/4.0)})
		result[k]=samples
		print("A3_CPU_REAL_ORACLE_EXPECTED ",k," n=",samples.size())
	return result
func compare_real(k:Vector2i,expected_samples:Array)->void:
	var im:Image=rows[k].ground.get_image()
	var bad:int=0
	var dark:int=0
	var lit:int=0
	var mae:float=0.0
	for q:Dictionary in expected_samples:
		var actual:int=roundi(im.get_pixel(q.x,q.z)[q.hour]*255.0)
		if actual!=q.lit:bad+=1
		if q.lit<255:dark+=1
		else:lit+=1
		mae+=absi(actual-q.lit)
	print("A3_CPU_REAL_ORACLE ",k," n=",expected_samples.size()," dark=",dark," lit=",lit," mismatch=",bad," mae=",mae/maxi(1,expected_samples.size()))
	check(dark>0 and lit>0 and bad==0,"actual geometry independent brute parity")
func invalidate_during_bake(k:Vector2i)->void:cache.invalidate(k)
func run()->void:
	out=OS.get_environment("A3_GPU_OUT")
	root.size=Vector2i(540,960)
	stage=Node3D.new();root.add_child(stage)
	env=WorldEnvironment.new();env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#797c80")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	stage.add_child(env)
	sun=DirectionalLight3D.new();sun.light_color=Color("#fff0d5")
	sun.shadow_enabled=true;sun.directional_shadow_max_distance=28.0
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	stage.add_child(sun)
	camera=Camera3D.new();camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera);camera.current=true
	backend=Backend.new();backend.fixed_trial=true
	stage.add_child(backend);backend.set_process(false)
	# Exact production A1 fixed mesh and prepared facts, with 64m actual
	# terrain halo around both adjacent receiver pages.
	for z:int in range(-2,3):
		for x:int in range(-2,4):
			var k:Vector2i=WEST+Vector2i(x,z)
			var src:Source=Source.new()
			src.configure_uncached(SEED,false,{},k)
			facts[k]=src
	for z:int in range(-1,2):
		for x:int in range(-1,3):
			var k:Vector2i=WEST+Vector2i(x,z)
			var page:Dictionary=Backend.prepare_page(facts,{},"surface",k,1,true)
			check(not page.is_empty(),"production page")
			if not page.is_empty():backend.pages[k]=page
	for k:Vector2i in backend.pages:backend._install_fixed(k)
	for k:Vector2i in backend.fixed_pages:
		for tile:MeshInstance3D in backend.fixed_pages[k].tiles.values():sources.append(tile)
	opaque.append(backend.fixed_shader)
	var mid:Vector2=Vector2(WEST)*64.0
	center=Vector3(mid.x,ground(mid),mid.y)
	var packed:PackedScene=load("res://voxel3d/data/northern_forest/northern_tree_preview.glb")
	var library:Node3D=packed.instantiate()
	for i:int in range(5):
		var nm:String=["oak","pine","birch","oak","pine"][i]+"_adult_preview"
		var src:Node3D=library.find_child(nm,true,false) as Node3D
		check(src!=null,"approved model "+nm)
		if src==null:continue
		var n:Node3D=src.duplicate() as Node3D;stage.add_child(n)
		var p:Vector2=mid+[Vector2(-4,-3),Vector2(3,0),Vector2(0,6),Vector2(31,0),Vector2(33,3)][i]
		n.position=Vector3(p.x,ground(p),p.y);append_object(n)
	library.free()
	for i:int in range(3):
		var n:MeshInstance3D=MeshInstance3D.new()
		n.mesh=Models.get_mesh(["rock_large","rock_moss","bench"][i])
		if i==2:n.material_override=Models.shared_material();bench=n
		stage.add_child(n)
		var p:Vector2=mid+Vector2(-2.0+float(i)*2.0,2.0)
		n.position=Vector3(p.x,ground(p),p.y);append_object(n)
		for s:int in range(n.mesh.get_surface_count()):
			var m:Material=n.get_active_material(s)
			if m is ShaderMaterial and not opaque.has(m.shader):opaque.append(m.shader)
	# Isolated exact approved grass-card geometry/atlas alpha calibration;
	# no replacement/return of old trees or whole meadow casting shadows.
	var card:MeshInstance3D=MeshInstance3D.new()
	var cm:ArrayMesh=Plant.card_mesh(1,false)
	var arrays:Array=cm.surface_get_arrays(0)
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	for i:int in range(uv.size()):uv[i]=(Vector2(8.5,8.5)+uv[i]*111.0)/Vector2(640.0,384.0)
	arrays[Mesh.ARRAY_TEX_UV]=uv
	var mesh:ArrayMesh=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	card.mesh=mesh
	var cutout:StandardMaterial3D=StandardMaterial3D.new()
	cutout.albedo_texture=load("res://voxel3d/vegetation_atlas.png")
	cutout.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	cutout.alpha_scissor_threshold=0.45
	cutout.cull_mode=BaseMaterial3D.CULL_DISABLED
	card.material_override=cutout;stage.add_child(card)
	var cp:Vector2=mid+Vector2(4,4);card.position=Vector3(cp.x,ground(cp),cp.y);append_object(card)
	bounds()
	Engine.max_fps=30
	check(Bake.halo_required(y_min,y_max)<=64.0,"complete geometric halo")
	for k:Vector2i in PAGES:grids[k]=grid_for(k)
	var truth:Dictionary=real_oracle()
	if truth.is_empty():quit(1);return
	for k:Vector2i in PAGES:
		if not await build_bake(k,1):check(false,"GPU bake "+str(k));quit(1);return
		compare_real(k,truth[k])
		var img:Image=rows[k].ground.get_image()
		check(img.save_png(out+"/mask_"+str(k.x)+".png")==OK,"mask")
		var data:PackedByteArray=img.get_data()
		var dark:int=0;var lit:int=0;var partial:int=0
		for i:int in range(0,data.size(),4):
			if data[i]<255:dark+=1
			if data[i]>0:lit+=1
			if data[i]>0 and data[i]<255:partial+=1
			check(data[i+1]==data[i+3],"06/18 channel")
		print("A3_CPU_REAL_COVERAGE ",k," blocked=",dark," lit=",lit," partial=",partial)
		check(dark>100 and lit>100 and partial>20,"nontrivial antialiased receiver")
	var left:Image=rows[WEST].ground.get_image()
	var right:Image=rows[EAST].ground.get_image()
	var seam_bad:int=0
	for z:int in range(Bake.GROUND):
		for x:int in range(2):
			if left.get_pixel(640+x,z)!=right.get_pixel(x,z):seam_bad+=1
	print("A3_CPU_REAL_SEAM_PIXELS_BAD=",seam_bad)
	check(seam_bad==0,"ground seam exact")
	# Disk reopen independently reconstructs GPU texture, no depth captures.
	var fresh:Bake=Bake.new();fresh.dir=cache.dir
	var warm:Dictionary=await fresh.request(stage,WEST,keys[WEST],page_min(WEST),grids[WEST],sources,y_min,y_max,64.0,opaque)
	print("A3_CPU_REAL_WARM ",warm)
	check(warm.get("hit")=="disk" and fresh.bakes==0 and fresh.get_ready(WEST,keys[WEST]).ground.get_image().get_data()==rows[WEST].ground.get_image().get_data(),"warm reopen exact")
	Engine.max_fps=0
	actor=MeshInstance3D.new();var cap:CapsuleMesh=CapsuleMesh.new();cap.radius=0.35;cap.height=1.5;actor.mesh=cap
	var am:StandardMaterial3D=StandardMaterial3D.new();am.albedo_color=Color("#a88562");am.roughness=1.0;actor.material_override=am
	stage.add_child(actor);actor.position=center+Vector3(-2,0.75,-2)
	prepare_receivers()
	await shadow_roi()
	for hour:int in range(4):
		light_at(float(hour)/4.0)
		for span:int in [14,24]:
			for yaw:int in range(4):
				pose(center,float(span),Vector3(10.5,10.44,10.5).rotated(Vector3.UP,yaw*PI/2.0))
				await pair("%02d_%d_y%d"%[hour*6,span,yaw],yaw==0)
		pose(center,24.0,Vector3(0,17,0.001));await pair("%02d_top"%(hour*6))
	light_at(0.5);pose(center+Vector3(-4,0,-3),6.0,Vector3(6,5,6));await pair("trunk_close")
	for t:float in [0.125,0.375,0.875,0.99,0.0,0.01]:
		light_at(t)
		var p:Vector2=mid+Vector2(-4+8*t,-2)
		actor.position=Vector3(p.x,ground(p)+0.75,p.y)
		pose(center,14,Vector3(10.5,10.44,10.5));await pair("blend_%04d"%roundi(t*1000))
	var seam:Vector2=mid+Vector2(32,0)
	pose(Vector3(seam.x,ground(seam),seam.y),14,Vector3(10,10,10));await pair("seam")
	mode(true)
	await frames()
	var seam_before:Image=root.get_texture().get_image()
	rebase=Vector2(64,0)
	stage.position=Vector3(-64,0,0)
	for k:Vector2i in backend.fixed_pages:
		var mat:ShaderMaterial=backend.fixed_pages[k].mat
		mat.set_shader_parameter("fixed_page_center",Vector2(k)*64.0-rebase)
		mat.set_shader_parameter("a1_origin_m",rebase)
		if rows.has(k):
			var tile:MeshInstance3D=backend.fixed_pages[k].tiles.values()[0]
			var candidate:ShaderMaterial=candidates[tile]
			candidate.set_shader_parameter("fixed_page_center",Vector2(k)*64.0-rebase)
			candidate.set_shader_parameter("a1_origin_m",rebase)
	rebind()
	await frames()
	await snap("seam_rebased_baked")
	var after:Image=root.get_texture().get_image()
	var a_bytes:PackedByteArray=seam_before.get_data()
	var b_bytes:PackedByteArray=after.get_data()
	var error_sum:float=0
	for i:int in range(a_bytes.size()):error_sum+=absi(int(a_bytes[i])-int(b_bytes[i]))
	var mae:float=error_sum/float(a_bytes.size())
	print("A3_CPU_REAL_REBASE_MAE ",mae)
	check(mae<1.0,"rebase receiver parity")
	rebase=Vector2.ZERO
	stage.position=Vector3.ZERO
	for k:Vector2i in backend.fixed_pages:
		var mat:ShaderMaterial=backend.fixed_pages[k].mat
		mat.set_shader_parameter("fixed_page_center",Vector2(k)*64.0)
		mat.set_shader_parameter("a1_origin_m",Vector2.ZERO)
		if rows.has(k):
			var tile:MeshInstance3D=backend.fixed_pages[k].tiles.values()[0]
			var candidate:ShaderMaterial=candidates[tile]
			candidate.set_shader_parameter("fixed_page_center",Vector2(k)*64.0)
			candidate.set_shader_parameter("a1_origin_m",Vector2.ZERO)
	rebind()
	check(cache.bakes==2,"no camera or clock bake")
	# Actual caster removal and stale rejection while the CPU snapshot is in flight.
	Engine.max_fps=30
	mode(false);bench.hide();sources.erase(bench);objects.erase(bench)
	var old:PackedByteArray=rows[WEST].ground.get_image().get_data()
	cache.invalidate(WEST);cache.invalidate(EAST);rows.clear()
	var edit_key:String=make_key(WEST,2)
	call_deferred("invalidate_during_bake",WEST)
	var stale:Dictionary=await cache.request(stage,WEST,edit_key,page_min(WEST),grids[WEST],sources,y_min,y_max,64.0,opaque)
	check(stale.get("error")=="stale" and cache.get_ready(WEST,edit_key).is_empty(),"stale bake rejected")
	var pending:Dictionary=await cache.request(stage,WEST,edit_key,page_min(WEST),grids[WEST],sources,y_min,y_max,64.0,opaque)
	check(not pending.has("error"),"edit rebuilt")
	rows[WEST]=cache.get_ready(WEST,edit_key)
	var newer:PackedByteArray=rows[WEST].ground.get_image().get_data()
	var changed:int=0
	for i:int in range(old.size()):
		if old[i]!=newer[i]:changed+=1
	print("A3_CPU_REAL_EDIT changed=",changed)
	check(changed>0,"removed caster changes visibility")
	Engine.max_fps=0
	# Rebind only the valid page; halo neighbour remains neutral/fallback.
	pose(center,14,Vector3(10,10,10));await pair("edited")
	cache.park(WEST)
	check(cache.get_ready(WEST,edit_key).is_empty(),"park no stale texture")
	print("A3_CPU_REAL_FAILURES=",failures)
	quit(0 if failures==0 else 1)
