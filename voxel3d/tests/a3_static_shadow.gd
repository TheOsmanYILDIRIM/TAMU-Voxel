extends SceneTree
const Bake=preload("res://voxel3d/a3_static_shadow.gd")
const Models=preload("res://voxel3d/models.gd")
var failures: int=0
var out: String
var stage: Node3D
var terrain: MeshInstance3D
var sun: DirectionalLight3D
var env: WorldEnvironment
var camera: Camera3D
var actor: MeshInstance3D
var casters: Array[MeshInstance3D]=[]
var base_mat: ShaderMaterial
var baked_mat: ShaderMaterial
var cache: Bake=Bake.new()
var faces: PackedVector3Array=PackedVector3Array()
var heights: PackedFloat32Array=PackedFloat32Array()
var min_y: float=-1.0
var max_y: float=12.0
var halo: float=16.0
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("A3_STATIC_FAIL "+label)
func _initialize() -> void: call_deferred("run")
# Piecewise planar terrain relief, same function for mesh and receiver samples.
func ground(x: float,z: float) -> float:
	return maxf(0.0,2.0-absf(x-26.0)*0.5)+maxf(0.0,1.0-absf(z-38.0)*0.25)
func make_ground() -> MeshInstance3D:
	var st: SurfaceTool=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z: int in range(-16,80,2):
		for x: int in range(-16,80,2):
			var a: Vector3=Vector3(x,ground(x,z),z)
			var b: Vector3=Vector3(x+2,ground(x+2,z),z)
			var c: Vector3=Vector3(x+2,ground(x+2,z+2),z+2)
			var d: Vector3=Vector3(x,ground(x,z+2),z+2)
			for p: Vector3 in [a,b,c,a,c,d]:
				st.set_normal((c-a).cross(b-a).normalized())
				st.set_color(Color(1.0/255.0,0,0,1))
				st.add_vertex(p)
	st.index()
	var node: MeshInstance3D=MeshInstance3D.new()
	node.mesh=st.commit()
	stage.add_child(node)
	return node
func append_node(node: Node) -> void:
	if node is MeshInstance3D:
		var m: MeshInstance3D=node as MeshInstance3D
		if m.mesh!=null:
			casters.append(m)
			for p: Vector3 in m.mesh.get_faces(): faces.append(m.global_transform*p)
	for child: Node in node.get_children(): append_node(child)
func light_at(clock: float) -> void:
	var d: float=Bake.daylight(clock)
	sun.rotation_degrees=Vector3(-38.0-d*28.0,-40.0,0)
	sun.light_energy=d*0.82
	env.environment.ambient_light_energy=0.30+d*0.32
	baked_mat.set_shader_parameter("a3_static_clock",clock)
func mode(baked: bool) -> void:
	terrain.material_override=baked_mat if baked else base_mat
	for caster: MeshInstance3D in casters:
		caster.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if baked else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Native actor-only directional pass stays enabled. No static self/side/
	# actor receiving shadows in this top-only candidate. Not integration-ready.
	sun.shadow_enabled=true
func capture(label: String,baked: bool) -> void:
	mode(baked)
	for i: int in range(4): await RenderingServer.frame_post_draw
	var im: Image=root.get_texture().get_image()
	check(im.save_png(out+"/"+label+("_baked" if baked else "_native")+".png")==OK,"capture")
	var begin: int=Time.get_ticks_usec()
	var draws: float=0
	var tris: float=0
	for i: int in range(8):
		await RenderingServer.frame_post_draw
		draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		tris+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	print("A3_STATIC_VIEW ",label," baked=",baked," ms=",float(Time.get_ticks_usec()-begin)/8000.0," draws=",draws/8.0," tris=",tris/8.0)
# Reject a visually shadowless native baseline, not merely missing draw calls.
func verify_native_shadow() -> void:
	mode(false)
	for i: int in range(5): await RenderingServer.frame_post_draw
	var lit: Image=root.get_texture().get_image()
	sun.shadow_enabled=false
	for i: int in range(5): await RenderingServer.frame_post_draw
	var unshadowed: Image=root.get_texture().get_image()
	var a: PackedByteArray=lit.get_data()
	var b: PackedByteArray=unshadowed.get_data()
	var changed: int=0
	for i: int in range(a.size()):
		if absi(int(a[i])-int(b[i]))>8: changed+=1
	check(changed>2000,"native shadow actually visible")
	print("A3_STATIC_NATIVE_SHADOW_BYTES ",changed)
	sun.shadow_enabled=true
func pair(label: String) -> void:
	await capture(label,false)
	await capture(label,true)
func wait_result() -> Dictionary:
	var deadline: int=Time.get_ticks_msec()+60000
	while Time.get_ticks_msec()<deadline:
		var result: Dictionary=cache.poll()
		if not result.is_empty(): return result
		await process_frame
	return {"error":"timeout"}
func run() -> void:
	out=OS.get_environment("A3_STATIC_OUT")
	root.size=Vector2i(540,960)
	stage=Node3D.new()
	root.add_child(stage)
	env=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#414a40")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	stage.add_child(env)
	sun=DirectionalLight3D.new()
	sun.light_color=Color("#fff0d5")
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=28.0
	stage.add_child(sun)
	terrain=make_ground()
	base_mat=ShaderMaterial.new()
	base_mat.shader=load("res://voxel3d/terrain.gdshader")
	baked_mat=ShaderMaterial.new()
	baked_mat.shader=load("res://voxel3d/tests/a3_static_terrain.gdshader")
	append_node(terrain)
	var tree_scene: PackedScene=load("res://voxel3d/data/northern_forest/northern_tree_preview.glb")
	var library: Node3D=tree_scene.instantiate()
	for i: int in range(4):
		var name_key: String=["oak","pine","birch","oak"][i]+"_adult_preview"
		var source: Node3D=library.find_child(name_key,true,false) as Node3D
		check(source!=null,"approved Northern "+name_key)
		if source==null: continue
		var n: Node3D=source.duplicate() as Node3D
		stage.add_child(n)
		var x: float=[28.0,35.0,33.0,64.6][i]
		var z: float=[29.0,32.0,38.0,32.0][i]
		n.position=Vector3(x,ground(x,z),z)
		append_node(n)
	library.free()
	for i: int in range(3):
		var m: MeshInstance3D=MeshInstance3D.new()
		m.mesh=Models.get_mesh(["rock_large","rock_moss","bench"][i])
		m.material_override=Models.shared_material() if i==2 else null
		stage.add_child(m)
		var x: float=30.0+float(i)*2.0
		m.position=Vector3(x,ground(x,34.0),34.0)
		append_node(m)
	heights.resize(Bake.SIZE*Bake.SIZE)
	for z: int in range(Bake.SIZE):
		for x: int in range(Bake.SIZE):
			heights[z*Bake.SIZE+x]=ground((x+0.5)*Bake.CELL,(z+0.5)*Bake.CELL)
	# Compute exact scene bounds and certify halo coverage for this synthetic terrain.
	for p: Vector3 in faces: max_y=maxf(max_y,p.y)
	halo=Bake.required_halo(min_y,max_y)
	check(halo<=16.0,"fixture complete terrain halo")
	var key: String=Bake.revision_key(7,"fixture-v1",Vector2i.ZERO,{"0,0":1,"1,0":1},{"0,0":0})
	check(cache.request(Vector2i.ZERO,key,faces,heights,min_y,max_y,halo),"request")
	var result: Dictionary=await wait_result()
	print("A3_STATIC_BAKE ",result)
	check(not result.has("error"),"bake")
	var tex: Texture2D=cache.texture_for(Vector2i.ZERO,key)
	check(tex!=null,"main thread publish")
	if tex==null: cache.shutdown(); quit(1); return
	var image: Image=tex.get_image()
	var data: PackedByteArray=image.get_data()
	check(data.size()==409600,"RGBA8 bytes")
	for i: int in range(4):
		var shadowed: int=0
		for p: int in range(i,data.size(),4):
			if data[p]==0: shadowed+=1
		check(shadowed>0 and shadowed<102400,"nontrivial channel")
		print("A3_STATIC_CHANNEL ",i," blocked=",shadowed)
	check(cache.request(Vector2i.ZERO,key,faces,heights,min_y,max_y,halo) and cache.uploads==1 and cache.worker==null,"unchanged no rebuild")
	cache.park(Vector2i.ZERO)
	check(cache.texture_for(Vector2i.ZERO,key)==null,"park unavailable")
	check(cache.request(Vector2i.ZERO,key,faces,heights,min_y,max_y,halo) and cache.uploads==1,"resume cache")
	baked_mat.set_shader_parameter("a3_static_visibility",tex)
	baked_mat.set_shader_parameter("a3_static_ready",true)
	actor=MeshInstance3D.new()
	var capsule: CapsuleMesh=CapsuleMesh.new()
	capsule.radius=0.35
	capsule.height=1.5
	actor.mesh=capsule
	var actor_mat: StandardMaterial3D=StandardMaterial3D.new()
	actor_mat.albedo_color=Color("#a88562")
	actor.material_override=actor_mat
	stage.add_child(actor)
	actor.position=Vector3(32,ground(32,31)+0.75,31)
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.current=true
	for hour: int in range(4):
		light_at(float(hour)/4.0)
		for span: int in [14,24]:
			camera.size=float(span)
			for yaw: int in range(4):
				var target: Vector3=Vector3(32,1.5,32)
				camera.position=target+Vector3(10.5,10.44,10.5).rotated(Vector3.UP,yaw*PI/2.0)
				camera.look_at(target)
				if hour==2 and span==14 and yaw==0: await verify_native_shadow()
				await pair("%02d_%d_y%d"%[hour*6,span,yaw])
		camera.size=24
		camera.position=Vector3(32,20,32.001)
		camera.look_at(Vector3(32,1,32))
		await pair("%02d_top"%(hour*6))
	camera.size=14
	camera.position=Vector3(42.5,11.94,42.5)
	camera.look_at(Vector3(32,1.5,32))
	for clock: float in [0.875,0.99,0.0,0.01,0.125]:
		light_at(clock)
		actor.position.x=30.0+clock*4.0
		actor.position.y=ground(actor.position.x,31)+0.75
		await pair("blend_%04d"%roundi(clock*1000.0))
	check(cache.uploads==1,"clock and camera no bake")
	# Edit/key invalidation, stale completion rejection; neighbour revision changes key.
	var removed: MeshInstance3D=casters.pop_back()
	removed.hide()
	removed.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	faces.clear()
	for caster: MeshInstance3D in casters:
		for p: Vector3 in caster.mesh.get_faces(): faces.append(caster.global_transform*p)
	var edited: String=Bake.revision_key(7,"fixture-v1",Vector2i.ZERO,{"0,0":1,"1,0":2},{"0,0":1})
	check(edited!=key,"neighbour edit revision")
	cache.invalidate(Vector2i.ZERO)
	check(cache.texture_for(Vector2i.ZERO,key)==null,"retire old mask")
	check(cache.request(Vector2i.ZERO,edited,faces,heights,min_y,max_y,halo),"edit request")
	cache.invalidate(Vector2i.ZERO)
	var stale: Dictionary=await wait_result()
	check(stale.get("error")=="stale" and cache.uploads==1,"reject stale")
	check(cache.request(Vector2i.ZERO,edited,faces,heights,min_y,max_y,halo),"edited retry")
	var fresh: Dictionary=await wait_result()
	check(not fresh.has("error") and cache.uploads==2,"edited published")
	var new_tex: Texture2D=cache.texture_for(Vector2i.ZERO,edited)
	if new_tex!=null:
		var new_bytes: PackedByteArray=new_tex.get_image().get_data()
		var delta: int=0
		for i: int in range(data.size()):
			if data[i]!=new_bytes[i]: delta+=1
		check(delta>0,"actual removal changes mask")
		print("A3_STATIC_EDIT_BYTES ",delta)
		baked_mat.set_shader_parameter("a3_static_visibility",new_tex)
		await pair("edited")
	cache.shutdown()
	print("A3_STATIC_FAILURES=",failures)
	quit(failures)
