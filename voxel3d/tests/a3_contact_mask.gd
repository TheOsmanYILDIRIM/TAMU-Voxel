extends SceneTree
const Candidate=preload("res://voxel3d/vegetation.gd")
const Mask=preload("res://voxel3d/vegetation_contact_mask.gd")
const S=preload("res://voxel3d/scale.gd")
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
var veg: Candidate
var floor_node: MeshInstance3D
var base_mat: ShaderMaterial
var mask_mat: ShaderMaterial
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("A3_MASK_FAIL "+label)
func _initialize() -> void:
	call_deferred("run")
func snapshot(camera: Camera3D, target: Vector3, yaw: float, span: float, label: String) -> void:
	camera.size=span
	camera.position=target+Vector3(17,16.9,17).rotated(Vector3.UP,yaw) if yaw>=0.0 else target+Vector3(0,30,0.001)
	camera.look_at(target)
	for mode: int in range(2):
		if mode==0:
			veg.disable_contact_mask()
			floor_node.material_override=base_mat
		else:
			floor_node.material_override=mask_mat
			check(veg.set_contact_shadow_material(mask_mat),"bind unique page mask")
			if veg.contact_mask==null: return
			for batch: Dictionary in veg.batches.values(): check(not batch.shadows.visible,"old draw disabled")
			check(veg.contact_mask.uploads==1,"single initial upload")
			print("A3_MASK_BUILD cells=",veg.contact_mask.cells.size()," entries=",veg.contact_mask.key_cells.size()," bytes=",veg.contact_mask.image.get_data_size())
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
		print("A3_MASK_VIEW ",label," mode=",mode," avg_ms=",float(Time.get_ticks_usec()-begin)/20000.0," draws=",draws/20.0," primitives=",tris/20.0)
func run() -> void:
	out=OS.get_environment("A3_MASK_OUT")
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
	floor_node=MeshInstance3D.new()
	# Real terrain shader and native palette channel on an isolated flat page.
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Vector3 in [Vector3(-32,0,-32),Vector3(32,0,-32),Vector3(32,0,32),Vector3(-32,0,-32),Vector3(32,0,32),Vector3(-32,0,32)]:
		st.set_normal(Vector3.UP)
		st.set_color(Color(1.0/255.0,0,0,1))
		st.add_vertex(p)
	floor_node.mesh=st.commit()
	base_mat=ShaderMaterial.new()
	base_mat.shader=load("res://voxel3d/terrain.gdshader")
	mask_mat=ShaderMaterial.new()
	mask_mat.shader=load("res://voxel3d/tests/a3_contact_terrain.gdshader")
	floor_node.material_override=base_mat
	floor_node.position.y=1.0
	stage.add_child(floor_node)
	veg=Candidate.new()
	stage.add_child(veg)
	var world:=World.new()
	veg.build(world)
	check(not veg.bulk_upload and veg.plant_count>100,"production publish and density")
	for batch: Dictionary in veg.batches.values(): check(batch.shadows.visible,"legacy default")
	# Verify all actual footprint records and overlap math independently.
	check(veg.set_contact_shadow_material(mask_mat),"initial mask")
	if veg.contact_mask==null: quit(1); return
	var cm: Mask=veg.contact_mask
	check(cm.key_cells.size()==veg.plant_count,"all entries")
	var max_overlap:=0
	for cell: Vector2i in cm.cells:
		var entries: Dictionary=cm.cells[cell]
		max_overlap=maxi(max_overlap,entries.size())
		var packed:=cm.image.get_pixelv(cell+Vector2i.ONE*S.VOXEL_HALF)
		for f: Vector2 in [Vector2(.5,.5),Vector2(.33,.65),Vector2(.01,.99)]:
			var remain:=1.0
			for key: Vector2i in entries:
				var tr: Transform3D=veg.records[key].shadow_transform
				var world_point: Vector2=(Vector2(cell)+f)*S.VOXEL_M
				var r:=world_point.distance_to(Vector2(tr.origin.x,tr.origin.z))*2.0/tr.basis.x.length()
				remain*=1.0-(1.0-smoothstep(.05,1.0,r))*.16
			check(absf(Mask.alpha_at(packed,f)-(1.0-remain))<0.00002,"analytic falloff/overlap")
	print("A3_MASK_PARITY entries=",cm.key_cells.size()," max_overlap=",max_overlap)
	veg.disable_contact_mask()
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
	for k: Vector2i in veg.records:
		var d:=Vector2(k).length_squared()
		if d<best: best=d; near_key=k
	var point: Vector3=veg.records[near_key].transform.origin
	veg.tick(0.1,{"actor":point-Vector3(0.6,0,0)},null)
	veg.tick(0.1,{"actor":point+Vector3(0.6,0,0)},null)
	check(veg.active_keys.size()>0,"bent contact")
	for span: int in [14,24]:
		for angle: int in range(4):
			await snapshot(camera,Vector3(0,1.5,0),angle*PI/2.0,float(span),"%d_yaw%d"%[span,angle])
	await snapshot(camera,Vector3(0,1.5,0),-1,14,"top")
	await snapshot(camera,Vector3(2.8,1.5,-1.5),0.3,14,"moved")
	if veg.contact_mask==null: quit(1); return
	var current: Mask=veg.contact_mask
	var uploads:=current.uploads
	veg.tick(0.01,{},null)
	check(current.uploads==uploads,"no unchanged upload")
	var food: Variant=veg.forage_key(point,1.0)
	check(food!=null,"forage candidate")
	if food!=null:
		var at: Vector3=veg.records[food].transform.origin
		check(veg.pluck_grass(food,at),"pluck")
		check(not current.key_cells.has(food) and current.uploaded_revision==current.revision,"pluck invalidated")
		veg.tick(61.0,{},null)
		check(current.key_cells.has(food) and current.uploaded_revision==current.revision,"regrow invalidated")
	var n:=veg.plant_count
	veg.rebuild_near(Vector2i.ZERO,1)
	check(veg.plant_count==n and current.key_cells.size()==n and current.uploaded_revision==current.revision,"edit rebuild")
	veg.position+=Vector3(64,0,0)
	await process_frame
	check(mask_mat.get_shader_parameter("contact_mask_origin")==veg.global_position,"rebase uniform")
	veg.position=Vector3.ZERO
	veg.disable_contact_mask()
	for batch: Dictionary in veg.batches.values(): check(batch.shadows.visible,"fallback restored")
	print("A3_MASK_EVENTS uploads=",current.uploads," revision=",current.revision)
	print("A3_MASK_FAILURES=",failures)
	quit(failures)
