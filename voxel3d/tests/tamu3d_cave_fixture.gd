extends SceneTree
const S=preload("res://voxel3d/scale.gd")
const Rules=preload("res://voxel3d/world_rules.gd")
const Sampler=preload("res://voxel3d/a2_terrain_sampler.gd")
const Backend=preload("res://voxel3d/tamu3d_cave_backend.gd")
var failures: int=0
var checked: int=0
var out: String
var oracle_mode: bool=false
var frozen_water: Shader

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool,label: String) -> void:
	checked+=1
	if not ok:
		failures+=1
		if failures<=20: push_error("A3 cave: "+label)

func h(source: RefCounted,p: Vector2i) -> int:
	return int(source.height_at(p)) if S.valid_voxel(p) else 0

# Independently expand every merged candidate quad to its unit face cells.
# The old generator is the oracle in the second pass. Equality of total area
# plus unique face keys rejects omissions, hidden/internal faces and duplicates.
func verify_faces(data: Dictionary,source: RefCounted) -> void:
	var seen: Dictionary={}
	var expected: int=0
	for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			var p:=Vector2i(x,z)
			var height:=h(source,p)
			if height<=0: continue
			expected+=2
			for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				expected+=maxi(0,height-h(source,p+d))
	for entry: Dictionary in data.chunks:
		var a: Array=entry.arrays
		var vs: PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array=a[Mesh.ARRAY_NORMAL]
		var cs: PackedColorArray=a[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array=a[Mesh.ARRAY_INDEX]
		for i: int in range(0,vs.size(),4):
			var lo:=vs[i]/S.VOXEL_M
			var hi:=lo
			for j: int in range(i+1,i+4):
				lo=lo.min(vs[j]/S.VOXEL_M); hi=hi.max(vs[j]/S.VOXEL_M)
			var low:=Vector3i(roundi(lo.x),roundi(lo.y),roundi(lo.z))
			var high:=Vector3i(roundi(hi.x),roundi(hi.y),roundi(hi.z))
			var n:=Vector3i(ns[i])
			var id:=roundi(cs[i].r*255.0)
			var axis:=0 if n.x!=0 else (1 if n.y!=0 else 2)
			var face:=axis*2+(1 if n[axis]>0 else 0)
			# Face coordinate -> solid cell on the inward side.
			for z: int in range(low.z,maxi(high.z,low.z+1)):
				for y: int in range(low.y,maxi(high.y,low.y+1)):
					for x: int in range(low.x,maxi(high.x,low.x+1)):
						var plane:=Vector3i(x,y,z)
						var cell:=plane
						if n[axis]>0: cell[axis]-=1
						var p:=Vector2i(cell.x,cell.z)
						var height:=h(source,p)
						var outside:=cell+n
						var oh:=h(source,Vector2i(outside.x,outside.z))
						var key:=Vector4i(plane.x,plane.y,plane.z,face)
						check(not seen.has(key),"duplicate face")
						seen[key]=true
						check(cell.y>=0 and cell.y<height and (outside.y<0 or outside.y>=oh),"exposure")
						check(int(source.type_at(p,cell.y,height))==id,"material ID")
			var k:=i/4*6
			var cross: Vector3=(vs[indices[k+1]]-vs[indices[k]]).cross(vs[indices[k+2]]-vs[indices[k]])
			check(cross.dot(ns[i])<0.0,"clockwise front face")
	check(seen.size()==expected and int(data.metrics.unit_face_area)==expected,"all exposed unit faces exactly once")

func verify_facts(a: RefCounted,b: RefCounted) -> void:
	check(a.base_levels==b.base_levels and a.land_types==b.land_types and a.rock_types==b.rock_types and a.roof_levels==b.roof_levels and a.fluid_levels==b.fluid_levels,"exact packed cave facts")
	for z: int in range(-160,160,3):
		for x: int in range(-160,160,3):
			var p:=Vector2i(x,z)
			check(a.height_at(p)==b.height_at(p) and a.cave_clearance(p)==b.cave_clearance(p) and a.fluid_at(p,a.height_at(p))==b.fluid_at(p,b.height_at(p)),"height clearance and signed fluid")
			for y: int in [0,3,7,11,17,24,32,48,63]:
				check(a.full_cave_type(p,y)==b.full_cave_type(p,y),"full cave volume/ore")

func ray(scene: Node3D,a: Vector3,b: Vector3) -> Dictionary:
	return scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,1))

func ray_facts(scene: Node3D,source: RefCounted) -> void:
	for z: int in range(-150,150,17):
		for x: int in range(-150,150,17):
			var p:=Vector2i(x,z)
			var a:=Vector3((x+0.37)*S.VOXEL_M,30,(z+0.61)*S.VOXEL_M)
			var hit:=ray(scene,a,Vector3(a.x,-1,a.z))
			check(not hit.is_empty() and absf(float(hit.get("position",Vector3.ZERO).y)-h(source,p)*S.VOXEL_M)<0.08,"vertical collision")
			var other:=p+Vector2i.RIGHT
			var h0:=h(source,p); var h1:=h(source,other)
			if h0==h1: continue
			var y: float=(mini(h0,h1)+0.5)*S.VOXEL_M
			var from:=Vector3((x+0.5)*S.VOXEL_M,y,a.z)
			var to:=from+Vector3.RIGHT*S.VOXEL_M
			if h0>h1:
				var temp:=from; from=to; to=temp
			hit=ray(scene,from,to)
			check(not hit.is_empty() and absf(float(hit.get("position",Vector3.ZERO).x)-(x+1)*S.VOXEL_M)<0.02,"vertical wall collision")

func capture(_scene: Node3D,cam: Camera3D,source: RefCounted,label: String) -> void:
	for zoom: int in [14,24]:
		for angle: int in [45,135,225,315]:
			var r:=deg_to_rad(float(angle))
			var focus:=Vector3(0,h(source,Vector2i.ZERO)*S.VOXEL_M,0)
			cam.size=zoom
			cam.position=focus+Vector3(cos(r)*48.0,48.0,sin(r)*48.0)
			cam.look_at(focus)
			await create_timer(0.35).timeout
			await RenderingServer.frame_post_draw
			var img:=root.get_texture().get_image()
			check(img.save_png(out+"/"+label+"-"+str(zoom)+"-"+str(angle)+".png")==OK,"capture")
			var start:=Time.get_ticks_usec()
			for i: int in range(20): await RenderingServer.frame_post_draw
			print("TAMU_A3_VIEW ",JSON.stringify({"label":label,"zoom":zoom,"angle":angle,"wall_ms_per_frame":float(Time.get_ticks_usec()-start)/20000.0,"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC)}))

# Freeze only the fixture water animation for pixel-equivalent comparison.
# Production shaders remain unchanged; prior dynamic renders were also captured.
func freeze_water(node: Node3D) -> void:
	for child: Node in node.get_children():
		if child is MeshInstance3D:
			var mat := child.material_override as ShaderMaterial
			if mat!=null and mat.shader.resource_path=="res://voxel3d/water.gdshader":
				mat.shader=frozen_water

func run() -> void:
	oracle_mode=OS.get_environment("A3_NATIVE_ORACLE")=="1"
	out=OS.get_environment("A3_OUT")
	if out.is_empty(): out="user://a3"
	DirAccess.make_dir_recursive_absolute(out)
	frozen_water=Shader.new()
	frozen_water.code=FileAccess.get_file_as_string("res://voxel3d/water.gdshader").replace("TIME","2.0")
	var scene:=Node3D.new(); root.add_child(scene)
	var env:=WorldEnvironment.new(); env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#08090b")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#b4b9c7")
	env.environment.ambient_light_energy=0.32
	scene.add_child(env)
	var sun:=DirectionalLight3D.new(); sun.rotation_degrees=Vector3(-48,-35,0); sun.light_energy=0.13; sun.shadow_enabled=true; scene.add_child(sun)
	var cam:=Camera3D.new(); cam.projection=Camera3D.PROJECTION_ORTHOGONAL; cam.far=160; scene.add_child(cam); cam.current=true
	var oracle: RefCounted
	if oracle_mode:
		var script: GDScript=load("res://voxel3d/tests/tamu3d_cave_oracle.gd")
		oracle=script.new()
	for legacy: bool in [false,true]:
		var sample:=Sampler.new()
		sample.configure(20261205,true,{},legacy)
		var source: RefCounted=sample
		if oracle_mode:
			source=oracle.make_facts(20261205,legacy,Vector2i.ZERO)
			verify_facts(sample,source)
		var data:=Backend.prepare_page(sample,{},"cave",Vector2i.ZERO,1)
		check(not data.is_empty(),"worker result")
		verify_faces(data,source)
		if oracle_mode and not legacy:
			var old_water: Dictionary=oracle.water_data_reference(source,{})
			check(data.water.wet==old_water.wet and data.water.quads==old_water.quads,"water coverage")
			check(data.water.arrays[Mesh.ARRAY_VERTEX]==old_water.vertices and data.water.arrays[Mesh.ARRAY_COLOR]==old_water.colors and data.water.arrays[Mesh.ARRAY_NORMAL]==old_water.normals,"exact water arrays")
		var candidate:=Backend.new()
		scene.add_child(candidate)
		candidate.set_view(Vector3.ZERO,100.0,100.0)
		check(not candidate.publish_page(data,0),"stale epoch rejected")
		check(candidate.publish_page(data,1),"publish")
		data.clear() # release worker transfer arrays before steady state measurement
		freeze_water(candidate)
		check(not candidate.apply_patch(Vector2i.ZERO,1,2),"cave edit rejected")
		await physics_frame
		await physics_frame
		ray_facts(scene,source)
		candidate.park()
		await physics_frame; await physics_frame
		check(ray(scene,Vector3(0.1,30,0.1),Vector3(0.1,-1,0.1)).is_empty(),"park collision disabled")
		candidate.resume()
		await physics_frame; await physics_frame
		check(not ray(scene,Vector3(0.1,30,0.1),Vector3(0.1,-1,0.1)).is_empty(),"resume collision")
		print("TAMU_A3_GEOMETRY ",JSON.stringify(candidate.statistics()))
		var tag: String="v3" if legacy else "v4"
		if DisplayServer.get_name()!="headless": await capture(scene,cam,source,tag+"-candidate")
		candidate.free()
		await physics_frame; await physics_frame
		if oracle_mode:
			var reference: Node3D=oracle.make_reference(source)
			scene.add_child(reference)
			freeze_water(reference)
			var deadline:=Time.get_ticks_msec()+90000
			while Time.get_ticks_msec()<deadline and not oracle.ready(reference,source):
				await create_timer(0.25).timeout
			check(oracle.ready(reference,source),"native reference loaded")
			ray_facts(scene,source)
			if DisplayServer.get_name()!="headless": await capture(scene,cam,source,tag+"-native")
			reference.free()
			await physics_frame; await physics_frame
	if oracle_mode:
		var sample:=Sampler.new(); sample.configure(20261205,true,{},false,Vector2i(-1,1))
		verify_facts(sample,oracle.make_facts(20261205,false,Vector2i(-1,1)))
	print("TAMU_A3_CAVE checked=",checked," failures=",failures," oracle=",oracle_mode)
	quit(0 if failures==0 else 1)
