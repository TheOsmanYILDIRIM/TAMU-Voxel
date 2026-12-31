extends SceneTree
const Plants=preload("res://voxel3d/vegetation.gd")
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
var evidence: Dictionary={}
var camera: Camera3D
var stage: Node3D
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("A1_PLANT_FAIL "+label)
func shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(out+"/"+tag+".png")==OK,"render "+tag)
func view(tag: String,span: float,yaw: int,target: Vector3=Vector3(0,1.5,0),bench: bool=true) -> void:
	camera.size=span
	camera.position=target+(Vector3.UP*30 if yaw==4 else Vector3(17,16.9,17).rotated(Vector3.UP,float(yaw)*PI/2.0))
	camera.look_at(target,Vector3.FORWARD if yaw==4 else Vector3.UP)
	for i: int in range(4): await RenderingServer.frame_post_draw
	await shot(tag)
	if not bench: return
	var frames: Array[float]=[]
	var draws: Array[float]=[]
	var tris: Array[float]=[]
	for i: int in range(16):
		var t:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		frames.append(float(Time.get_ticks_usec()-t)/1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	frames.sort()
	draws.sort()
	tris.sort()
	evidence[tag]={"p50":frames[8],"p95":frames[15],"draws":draws[8],"triangles":tris[8]}
func build(world: World,trimmed: bool,cells: int) -> Plants:
	Plants.silhouette_default=trimmed
	Plants.render_batch_cells_default=cells
	var v:=Plants.new()
	stage.add_child(v)
	v.build(world)
	check(v.silhouette_cards==trimmed and v.render_batch_cells==cells,"actual candidate settings")
	return v
func parity(a: Plants,b: Plants) -> void:
	check(a.plant_count==b.plant_count and a.family_counts==b.family_counts and a.records.size()==b.records.size(),"exact distribution/counts")
	for key: Vector2i in a.records:
		if not b.records.has(key):
			check(false,"missing key "+str(key))
			continue
		var x: Dictionary=a.records[key]
		var y: Dictionary=b.records[key]
		for field: String in ["transform","id","family","palette","yaw","width","height","shadow_transform"]:
			check(x[field]==y[field],"unchanged record "+field)
		var card: MultiMesh=b.batches[y.region].cards.multimesh
		var shadow: MultiMesh=b.batches[y.region].shadows.multimesh
		check(card.get_instance_transform(y.slot).is_equal_approx(y.transform),"card transform")
		check(card.get_instance_custom_data(y.slot).is_equal_approx(Plants.custom_data(y.id,y.palette)),"atlas identity")
		check(shadow.get_instance_transform(y.slot).is_equal_approx(y.shadow_transform),"shadow transform")
		check(card.custom_aabb.encloses(y.transform*b.static_mesh.get_aabb()),"conservative bounds")
func run() -> void:
	out=OS.get_environment("A1_PLANT_OUT")
	stage=Node3D.new()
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
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	sun.shadow_enabled=true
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
	camera=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.current=true
	var world:=World.new()
	var started:=Time.get_ticks_usec()
	var base:=build(world,false,16)
	evidence["base_build"]={"ms":float(Time.get_ticks_usec()-started)/1000.0,"plants":base.plant_count,"batches":base.batches.size()}
	var profiles:=Plants.atlas_profiles()
	check(profiles.size()==60,"actual imported mip coverage profiles")
	evidence["profiles"]=[]
	for p: Vector2 in profiles: evidence.profiles.append([p.x,p.y])
	for row: Array in [["base",false,16],["trim",true,16],["chunk8",false,8],["trim8",true,8],["trim4",true,4]]:
		var label: String=row[0]
		var v: Plants=base
		if label!="base":
			base.hide()
			started=Time.get_ticks_usec()
			v=build(world,row[1],row[2])
			evidence[label+"_build"]={"ms":float(Time.get_ticks_usec()-started)/1000.0,"plants":v.plant_count,"batches":v.batches.size(),"area_ratio":v.silhouette_area_ratio,"publish_us":v.publish_usec,"peak_us":v.publish_peak_usec}
			parity(base,v)
		for span: float in [14.0,24.0]:
			for yaw: int in range(5):
				await view(label+"-"+str(int(span))+"-"+str(yaw),span,yaw)
		await view(label+"-close",4.0,0,Vector3(0,1.5,0),false)
		var key: Vector2i=Vector2i.ZERO
		if not v.records.has(key): key=v.records.keys()[0]
		var item: Dictionary=v.records[key]
		var point: Vector3=item.transform.origin
		v.tick(0.1,{"actor":point-Vector3(0.6,0,0)},null)
		v.tick(0.1,{"actor":point+Vector3(0.6,0,0)},null)
		check(v.active.has(key) and v.pool.visible_instance_count>0,"bend "+label)
		await view(label+"-bend",4.0,0,point+Vector3.UP*0.3,false)
		for i: int in range(50): v.tick(0.1,{},null)
		check(v.active_keys.is_empty(),"recover "+label)
		var food: Variant=v.forage_key(point,1.0)
		if food!=null:
			var at: Vector3=v.records[food].transform.origin
			check(v.pluck_grass(food,at),"forage "+label)
			v.tick(61.0,{},null)
			check(v.grazed.is_empty(),"regrow "+label)
		var n:=v.plant_count
		v.rebuild_near(Vector2i.ZERO,1)
		check(v.plant_count==n and v.records.size()==n,"local rebuild "+label)
		if label!="base":
			parity(base,v)
			v.free()
			await process_frame
	Plants.silhouette_default=false
	Plants.render_batch_cells_default=16
	evidence["failures"]=failures
	var f:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(evidence))
	print("A1_PLANT_FAILURES=",failures)
	stage.free()
	quit(0 if failures==0 else 1)
