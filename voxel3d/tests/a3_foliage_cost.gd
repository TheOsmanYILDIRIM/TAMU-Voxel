extends SceneTree
const Candidate=preload("res://voxel3d/vegetation.gd")
const Trees=preload("res://voxel3d/voxel_trees.gd")
const Baseline=preload("res://voxel3d/tests/a3_foliage_baseline.gd")
class Ground:
	extends RefCounted
	func surface_type(_v: Vector2i,_h: int) -> int: return 1
class World:
	extends RefCounted
	var seed_value:=20261205
	var sector_seed:=20261205
	var sector:=Vector2i.ZERO
	var reserved: Dictionary={}
	var generator:=Ground.new()
	func passable(_v: Vector2i) -> bool: return true
	func wet_voxel(_v: Vector2i) -> bool: return false
	func voxel_height(_v: Vector2i) -> int: return 5
var failures:=0
var out: String
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("A3_FOLIAGE_FAIL "+label)
func _initialize() -> void:
	call_deferred("run")
func snapshot(camera: Camera3D, target: Vector3, yaw: float, span: float, label: String, a: Node3D,b: Node3D) -> void:
	camera.size=span
	camera.position=target+Vector3(17,16.9,17).rotated(Vector3.UP,yaw) if yaw>=0.0 else target+Vector3(0,30,0.001)
	camera.look_at(target)
	for mode: int in range(2):
		a.visible=mode==0
		b.visible=mode==1
		for i: int in range(4): await RenderingServer.frame_post_draw
		var im:=root.get_texture().get_image()
		check(im.save_png(out+"/"+label+("_base" if mode==0 else "_candidate")+".png")==OK,"capture "+label)
		var begin:=Time.get_ticks_usec()
		var draws:=0.0
		var tris:=0.0
		for i: int in range(20):
			await RenderingServer.frame_post_draw
			draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			tris+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		print("A3_VIEW ",label," mode=",mode," avg_ms=",float(Time.get_ticks_usec()-begin)/20000.0," draws=",draws/20.0," primitives=",tris/20.0)
func run() -> void:
	out=OS.get_environment("A3_FOLIAGE_OUT")
	root.size=Vector2i(540,960)
	var stage:=Node3D.new()
	root.add_child(stage)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#414a40")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_energy=0.82
	sun.shadow_enabled=true
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=28.0
	stage.add_child(sun)
	var floor_node:=MeshInstance3D.new()
	var plane:=PlaneMesh.new()
	plane.size=Vector2(66,66)
	floor_node.mesh=plane
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color("#646d4e")
	floor_node.material_override=mat
	floor_node.position.y=1.0
	stage.add_child(floor_node)
	var a:=Baseline.new()
	var b:=Candidate.new()
	stage.add_child(a)
	stage.add_child(b)
	var world:=World.new()
	var t:=Time.get_ticks_usec()
	a.build(world)
	var old_us:=Time.get_ticks_usec()-t
	t=Time.get_ticks_usec()
	Candidate.bulk_default=true
	b.build(world)
	Candidate.bulk_default=false
	var new_us:=Time.get_ticks_usec()-t
	check(a.plant_count==b.plant_count and a.family_counts==b.family_counts,"counts")
	var slots:=0
	for k: Vector2i in a.records:
		var x: Dictionary=a.records[k]
		var y: Dictionary=b.records[k]
		for field: String in x:
			check(x[field]==y[field],"record "+field)
		var aa: Dictionary=a.batches[x.region]
		var bb: Dictionary=b.batches[y.region]
		var old_card: MultiMesh=aa.cards.multimesh
		var new_card: MultiMesh=bb.cards.multimesh
		var old_shadow: MultiMesh=aa.shadows.multimesh
		var new_shadow: MultiMesh=bb.shadows.multimesh
		check(old_card.get_instance_transform(x.slot).is_equal_approx(new_card.get_instance_transform(y.slot)),"card buffer layout")
		check(old_card.get_instance_custom_data(x.slot).is_equal_approx(new_card.get_instance_custom_data(y.slot)),"custom buffer")
		check(old_shadow.get_instance_transform(x.slot).is_equal_approx(new_shadow.get_instance_transform(y.slot)),"shadow buffer")
		check(new_shadow.get_instance_transform(y.slot).is_equal_approx(y.shadow_transform),"shadow CPU cache")
		var box: AABB=new_card.get_instance_transform(y.slot)*b.static_mesh.get_aabb()
		check(new_card.custom_aabb.encloses(box),"static culling bounds")
		slots+=1
	print("A3_BUILD plants=",slots," regions=",b.batches.size()," baseline_us=",old_us," candidate_us=",new_us," old_setters=",slots*3," new_buffer_uploads=",b.batches.size()*2)
	for pair: Array in [[a.static_mesh,b.static_mesh],[a.curved_mesh,b.curved_mesh]]:
		var orig: Array=pair[0].surface_get_arrays(0)
		var cand: Array=pair[1].surface_get_arrays(0)
		var idx: PackedInt32Array=cand[Mesh.ARRAY_INDEX]
		check(idx.size()==orig[Mesh.ARRAY_VERTEX].size(),"triangle count")
		for i: int in range(idx.size()):
			for channel: int in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV]:
				check(cand[channel][idx[i]].is_equal_approx(orig[channel][i]),"exact card stream")
		print("A3_INDEX vertices=",orig[Mesh.ARRAY_VERTEX].size()," -> ",cand[Mesh.ARRAY_VERTEX].size()," triangles=",idx.size()/3)
	# Original authored Northern Forest GLB, used only for the scene context.
	var trees:=load("res://voxel3d/data/northern_forest/northern_tree_preview.glb") as PackedScene
	var library:=trees.instantiate()
	for i: int in range(6):
		var key: String=["oak","pine","birch"][i%3]+"_adult_preview"
		var source:=library.find_child(key,true,false) as Node3D
		check(source!=null,"Northern original model")
		if source!=null:
			var tree:=source.duplicate() as Node3D
			stage.add_child(tree)
			tree.position=Vector3(float(i%3-1)*5.0,1.0,float(i/3-0.5)*5.0)
	library.free()
	var camera:=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.current=true
	var near_key:=Vector2i.ZERO
	var best:=INF
	for k: Vector2i in a.records:
		var d:=Vector2(k).length_squared()
		if d<best: best=d; near_key=k
	var point: Vector3=a.records[near_key].transform.origin
	for veg in [a,b]:
		veg.tick(0.1,{"actor":point-Vector3(0.6,0,0)},null)
		veg.tick(0.1,{"actor":point+Vector3(0.6,0,0)},null)
	check(a.active_keys==b.active_keys and a.active_keys.size()>0,"bent contact membership")
	for v in [a,b]:
		check(v.pool.visible_instance_count==v.active_keys.size(),"pool visible count")
	for span: int in [14,24]:
		for angle: int in range(4):
			await snapshot(camera,Vector3(0,1.5,0),angle*PI/2.0,float(span),"%d_yaw%d"%[span,angle],a,b)
	await snapshot(camera,Vector3(0,1.5,0),-1,14,"top",a,b)
	await snapshot(camera,Vector3(2.8,1.5,-1.5),0.3,14,"moved",a,b)
	for i: int in range(50):
		a.tick(0.1,{},null); b.tick(0.1,{},null)
	check(a.active_keys.is_empty() and b.active_keys.is_empty() and not b.pool_node.visible,"expire and hide pool")
	var food: Variant=a.forage_key(point,1.0)
	if food!=null:
		var at: Vector3=a.records[food].transform.origin
		check(a.pluck_grass(food,at) and b.pluck_grass(food,at),"same forage")
		a.tick(61.0,{},null); b.tick(61.0,{},null)
		check(a.grazed.is_empty() and b.grazed.is_empty(),"regrowth")
		var r: Dictionary=b.records[food]
		check(b.batches[r.region].shadows.multimesh.get_instance_transform(r.slot).is_equal_approx(r.shadow_transform),"shadow restored")
	var n:=b.plant_count
	b.rebuild_near(Vector2i.ZERO,1)
	check(b.plant_count==n,"deterministic region rebuild")
	print("A3_FOLIAGE_FAILURES=",failures)
	quit(failures)
