extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
const S=preload("res://voxel3d/scale.gd")
const DIRS: Array[Vector2i]=[Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
var game: Node3D
var mode: String
var path: Array[Vector2i]=[]
var cursor:=0
var walk_direction:=1
var motion_m:=0.0
var last_position:=Vector3.ZERO
var attempts:=0
var attacks:=0
var combat_frames:=0
var path_requests:=0
var next_control:=0
var hits_received:=0
var last_hp:=0.0
var sampled_modes: Dictionary={}
func _initialize() -> void: call_deferred("run")
func world_position() -> Vector3:
	return game.player.position
func legal_path(start: Vector2i) -> Array[Vector2i]:
	# Precompute a reversible real walk through valid terrain before timing.
	var queue: Array[Vector2i]=[start]
	var parent: Dictionary={start:start}
	var far:=start
	var at:=0
	while at<queue.size() and queue.size()<1400:
		var p:=queue[at]; at+=1
		if (p-start).length_squared()>(far-start).length_squared(): far=p
		for d: Vector2i in DIRS:
			var q:=p+d
			if parent.has(q) or not game.world.inside(q) or (q-start).length_squared()>484 or not game.world.can_travel(p,q): continue
			parent[q]=p; queue.append(q)
	var out: Array[Vector2i]=[far]
	while out[-1]!=start: out.append(parent[out[-1]])
	out.reverse()
	return out
func approach_start() -> void:
	# Start within striking reach of a real native mob, before any samples.
	var best: Vector2i=game.world.player_cell
	var best_distance:=INF
	for provider: Node in game.prey_groups:
		if provider.mob_species()!="core:kabuk_sirti": continue
		for a: Dictionary in provider.animals.values():
			var cell: Vector2i=a["cell"]
			for z: int in range(-5,6):
				for x: int in range(-5,6):
					var p:=cell+Vector2i(x,z)
					if not game.world.passable(p) or not game.world.dry(p) or not game.world.flat_patch(p): continue
					var pos: Vector3=game.world.center(p)
					var d: float=pos.distance_to(game.world.interaction_position(a["body"],pos))
					if d<best_distance and d<=2.6 and pos.distance_to(a["body"].position)>1.3:
						best_distance=d; best=p
	game.world.player_cell=best
	game.player.position=game.world.center(best)
	game.motion_previous=game.player.position
	game.world.viewer.position=game.player.position
	game.camera_follow()
func closest_actor() -> String:
	var best:=""
	var dist:=INF
	if game.mob_runtime==null: return best
	for key: Variant in game.mob_runtime.records:
		var a: Dictionary=game.mob_runtime.records[key]
		if float(a.get("health",0.0))<=0.0: continue
		var body: Variant=a.get("body")
		if not is_instance_valid(body) or not game.world.objects.has(key): continue
		var d: float=game.player.position.distance_to(game.world.interaction_position(body,game.player.position))
		if d<dist: dist=d; best=str(key)
	return best
func follow_route() -> void:
	if path.size()<2:
		game.history_input=Vector2i.ZERO
		return
	var p: Vector2i=game.world.player_cell
	if cursor>=path.size()-1: walk_direction=-1
	if cursor<=0: walk_direction=1
	if p==path[cursor]:
		var next:=cursor+walk_direction
		if next>=0 and next<path.size(): cursor=next
	var delta: Vector2i=path[cursor]-p
	if delta==Vector2i.ZERO:
		game.history_input=Vector2i.ZERO
	elif absi(delta.x)+absi(delta.y)==1 and game.world.can_travel(p,path[cursor]):
		game.history_input=delta
	else:
		# Rejoin the existing route with the production path API after combat.
		game.history_input=Vector2i.ZERO
		if game.route.is_empty() and game.player_path_token<0 and mode!="no_mob_sim":
			var targets: Array[Vector2i]=[path[cursor]]
			game.request_player_path(targets); path_requests+=1
		elif mode=="no_mob_sim":
			path=legal_path(p); cursor=0; walk_direction=1
func control(elapsed: float) -> void:
	var phase:=int(elapsed/20.0)%3
	var combat: bool=phase==0 or phase==2
	if combat: combat_frames+=1
	var id:=closest_actor()
	if not id.is_empty():
		game.selected=id
		if game.in_range() and game.attack_cooldown<=0.0:
			attempts+=1
			game.interact()
			if game.attack_cooldown>0.0: attacks+=1
		elif combat and mode!="no_mob_sim" and game.route.is_empty() and game.player_path_token<0:
			var target: Node3D=game.world.objects[id]
			var targets: Array[Vector2i]=game.world.interaction_targets(target)
			if not targets.is_empty():
				game.history_input=Vector2i.ZERO
				game.request_player_path(targets); path_requests+=1
				return
	if combat and (not game.route.is_empty() or game.player_path_token>=0) and mode!="no_mob_sim":
		game.history_input=Vector2i.ZERO
		return
	follow_route()
func quantile(values: Array[float],p: float) -> float:
	return values[clampi(ceili(values.size()*p)-1,0,values.size()-1)] if not values.is_empty() else 0.0
func sample_scene() -> Dictionary:
	var pages: Array=[game.world]
	var previews: Variant=game.get("stream_pages")
	if previews is Dictionary:
		for target: Variant in previews.values():
			if is_instance_valid(target): pages.append(target)
	var trees:=0; var batches:=0; var plants:=0; var mobs:=0; var static_objects:=0; var native: Array=[]
	for page: Variant in pages:
		trees+=int(page.tree_impostor_total)
		batches+=page.tree_batches.size()
		static_objects+=page.objects.size()
		if is_instance_valid(page.vegetation): plants+=int(page.vegetation.plant_count)
		if page.terrain.has_method("get_statistics"): native.append(page.terrain.call("get_statistics"))
		var runtime: Variant=game.mob_runtime
		if page!=game.world: runtime=page.ecology.get("runtime")
		if runtime!=null: mobs+=runtime.records.size()
	return {"pages":pages.size(),"trees":trees,"tree_batches":batches,"plants":plants,"actors":mobs,"objects_in_pages":static_objects,"native_terrain":native,"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":1000.0*Performance.get_monitor(Performance.TIME_PROCESS),"physics_ms":1000.0*Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)}
const LAYERS: Array[String]=["camera_light","terrain_plain","terrain_textured","terrain_shadows","water","ground_plants","static_props","trees","player","mobs","ui","neighbor_pages"]
var layer_nodes: Dictionary={}
var original_visibility: Dictionary={}
var original_shadow:=true
var fixed_route: Array[Vector3]=[]
var route_length:=0.0
var page_count:=1

func add_layer(name: String,node: Variant) -> void:
	if not is_instance_valid(node): return
	if not layer_nodes.has(name): layer_nodes[name]=[]
	if not original_visibility.has(node): original_visibility[node]=node.visible
	if not layer_nodes[name].has(node): layer_nodes[name].append(node)

func classify_page(page: Node3D) -> void:
	add_layer("terrain_plain",page.terrain)
	add_layer("water",page.water)
	add_layer("ground_plants",page.vegetation)
	add_layer("static_props",page.decor_root)
	add_layer("trees",page.tree_batch_root)
	var runtime: Variant=game.mob_runtime if page==game.world else page.ecology.get("runtime")
	var bodies: Dictionary={}
	if runtime!=null:
		for actor: Dictionary in runtime.records.values():
			var body: Variant=actor.get("body")
			if is_instance_valid(body): bodies[body]=true
	for body: Variant in page.objects_root.get_children():
		if not body is Node3D: continue
		var category: String="static_props"
		if bodies.has(body) or body.has_meta("species_id") or str(body.get_meta("kind",""))=="enemy": category="mobs"
		elif body.has_meta("voxel_tree_v2") or str(body.get_meta("kind",""))=="tree": category="trees"
		add_layer(category,body)
	for body: Variant in bodies: add_layer("mobs",body)
	# Any direct rendering node not assigned above is counted as a static prop.
	for node: Node in page.get_children():
		if node is GeometryInstance3D and not original_visibility.has(node): add_layer("static_props",node)

func configure_layer(index: int) -> void:
	for name: String in layer_nodes:
		var enabled: bool=index>=LAYERS.find(name)
		for node: Variant in layer_nodes[name]:
			if is_instance_valid(node): node.visible=enabled and bool(original_visibility[node])
	game.sun.shadow_enabled=index>=LAYERS.find("terrain_shadows") and original_shadow
	game.world.grass_material.set_shader_parameter("diagnostic_simple",index<LAYERS.find("terrain_textured"))
	game.camera.current=true

func camera_at(elapsed: float) -> void:
	# Same repeatable, terrain-valid camera trajectory for every partial stage.
	var d:=fposmod(elapsed*1.4,route_length*2.0)
	if d>route_length: d=route_length*2.0-d
	var at:=fixed_route[0]
	for i: int in range(1,fixed_route.size()):
		var a:=fixed_route[i-1]; var b:=fixed_route[i]
		var segment:=a.distance_to(b)
		if d<=segment:
			at=a.lerp(b,d/maxf(segment,0.000001)); break
		d-=segment; at=b
	game.player.position=at
	game.camera.position=at+game.region_camera_offset()
	game.camera.look_at(at+Vector3(0,0.5,0),Vector3.UP)
	for target: Variant in [game.world]+game.stream_pages.values():
		if is_instance_valid(target.tree_batch_root) and target.tree_batch_root.visible:
			target.update_tree_visibility(game.camera.global_position,game.player.global_position)
			if tree_array_active and tree_array_groups.has(target): sync_tree_array(target)

func counters_now() -> Dictionary:
	return {"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0}

func measure(name: String,moving: bool) -> bool:
	var capture_path:=OS.get_environment("HISTORY_OUTPUT")+"."+name
	var warm:=Time.get_ticks_usec()+3000000
	if moving: camera_at(0.0)
	while Time.get_ticks_usec()<warm: await process_frame
	var capture_ok:=root.get_texture().get_image().save_png(capture_path+".png")==OK
	if moving:
		camera_at(route_length/2.8)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		capture_ok=capture_ok and root.get_texture().get_image().save_png(capture_path+"_mid.png")==OK
		camera_at(0.0)
		await RenderingServer.frame_post_draw
	var times: Array[float]=[]
	var snapshots: Array=[]
	var start:=Time.get_ticks_usec(); var last:=start; var next_snapshot:=start
	while last-start<20000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		times.append(float(now-last)/1000.0); last=now
		if moving: camera_at(float(now-start)/1000000.0)
		if now>=next_snapshot:
			snapshots.append(counters_now()); next_snapshot=now+1000000
	times.sort()
	var total:=float(last-start)/1000.0
	var counters: Dictionary={}
	for key: String in ["draw_calls","primitives","render_objects","memory_bytes","process_ms","physics_ms"]:
		var sum:=0.0; var peak:=0.0
		for snap: Dictionary in snapshots:
			var v:=float(snap[key]); sum+=v; peak=maxf(peak,v)
		counters[key]={"mean":sum/maxi(1,snapshots.size()),"peak":peak}
	var layer_counts: Dictionary={}
	for key: String in layer_nodes: layer_counts[key]=layer_nodes[key].size()
	var summary: Dictionary={"mode":name,"seconds":total/1000.0,"fps":1000.0*times.size()/total,"p95_ms":quantile(times,0.95),"p99_ms":quantile(times,0.99),"max_ms":quantile(times,1.0),"gpu":RenderingServer.get_video_adapter_name(),"cpu":OS.get_processor_name(),"counters":counters,"layer_counts":layer_counts,"pages":page_count if moving else 0,"camera_route_m":route_length if moving else 0.0,"shadow_enabled":game.sun.shadow_enabled if moving else false,"zoom":game.camera.size if moving else 0.0,"scale_3d":root.scaling_3d_scale}
	var valid:=capture_ok and last-start>=20000000
	if name=="empty_engine": valid=valid and float(counters["primitives"]["peak"])==0.0 and float(counters["draw_calls"]["peak"])==0.0
	var out:=FileAccess.open(capture_path+".json",FileAccess.WRITE)
	if out!=null:
		out.store_string(JSON.stringify({"summary":summary,"snapshots":snapshots,"valid":valid})); out.close()
	print("TAMU_LAYER ",JSON.stringify(summary))
	return valid and out!=null


var grass_originals: Dictionary={}
var grass_meshes: Dictionary={}
var vegetation_visibility: Dictionary={}
var terrain_visibility: Dictionary={}
var tree_visibility: Dictionary={}
var shadow_nodes: Dictionary={}
var grass_shaders: Dictionary={}
var color_atlas: Texture2D
var single_meshes: Dictionary={}
var billboard_nodes: Dictionary={}
var original_card_nodes: Dictionary={}
var alternate_materials: Dictionary={}
var original_scale:=1.0
var terrain_cast: Dictionary={}
var shadow_proxies: Array[MeshInstance3D]=[]
var shadow_proxy_triangles:=0
var merged_nodes: Array[MeshInstance3D]=[]
var silhouette_nodes: Array[MeshInstance3D]=[]
var silhouettes: Array=[]
var hulls: Array=[]
var hull_nodes: Array[MeshInstance3D]=[]
var grouped_batches: Dictionary={}
var grouped_originals: Dictionary={}
var terrain_materials: Dictionary={}
var terrain_vertex_shader: Shader
var terrain_noise_shader: Shader
var noise_lattice: Texture2D
var tree_array_active:=false
var tree_array_shadow:=false
var tree_array_groups: Dictionary={}
var tree_array_materials: Dictionary={}
var tree_array_layers: Dictionary={}
var tree_array_originals: Dictionary={}
func combined_cards(veg: Node3D, original: MultiMeshInstance3D, mat: ShaderMaterial, trimmed: bool, use_hull: bool=false) -> MeshInstance3D:
	var mm:=original.multimesh
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(mm.instance_count):
		var tr:=mm.get_instance_transform(i)
		var custom:=mm.get_instance_custom_data(i)
		var id:=clampi(roundi(custom.r*255.0),0,14)
		var rects: Array=silhouettes[id] if trimmed else [[0.0,0.0,1.0,1.0]]
		var normal_basis:=tr.basis.inverse().transposed()
		for plane: int in range(2):
			var across:=Vector3.RIGHT if plane==0 else Vector3.BACK
			var normal:=Vector3.BACK if plane==0 else Vector3.LEFT
			var triangles: Array[Vector2]=[]
			if use_hull:
				var polygon: Array=hulls[id]
				var anchor:=Vector2(polygon[0][0],polygon[0][1])
				for j: int in range(1,polygon.size()-1):
					triangles.append_array([anchor,Vector2(polygon[j][0],polygon[j][1]),Vector2(polygon[j+1][0],polygon[j+1][1])])
			else:
				for rect: Array in rects:
					var a:=Vector2(rect[0],rect[3]); var b:=Vector2(rect[2],rect[3])
					var c:=Vector2(rect[2],rect[1]); var d:=Vector2(rect[0],rect[1])
					triangles.append_array([a,b,c,a,c,d])
			for uv: Vector2 in triangles:
				st.set_uv(uv)
				st.set_uv2(Vector2(id,roundi(custom.g*255.0)))
				st.set_normal((normal_basis*normal).normalized())
				st.add_vertex(tr*(across*(uv.x-0.5)+Vector3.UP*(1.0-uv.y)))
	st.index()
	var node:=MeshInstance3D.new()
	node.mesh=st.commit()
	node.material_override=mat
	node.cast_shadow=original.cast_shadow
	veg.add_child(node)
	node.transform=original.transform
	node.visible=false
	return node

func single_card(original: ArrayMesh) -> ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for uv: Vector2 in [Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,1),Vector2(1,0),Vector2(0,0)]:
		st.set_uv(uv); st.set_normal(Vector3.BACK)
		st.add_vertex(Vector3(uv.x-0.5,1.0-uv.y,0.0))
	var mesh:=st.commit()
	var material: ShaderMaterial=original.surface_get_material(0).duplicate()
	mesh.surface_set_material(0,material)
	alternate_materials[material]=[material.shader,material.get_shader_parameter("atlas")]
	return mesh

# Geometry-only surface proxy: same 20 cm step heights; merge across
# material boundaries. Only experimental, no collider or gameplay authority.
func add_quad(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for point: Vector3 in [a,b,c,a,c,d]: st.add_vertex(point)
	shadow_proxy_triangles+=2

func make_shadow_proxy(target: Node3D) -> void:
	if target.cave or target.generator.legacy: return
	var side:=S.SECTOR_VOXELS
	var height:=PackedInt32Array()
	height.resize(side*side)
	for z: int in range(side):
		for x: int in range(side):
			height[z*side+x]=target.voxel_height(Vector2i(x-S.VOXEL_HALF,z-S.VOXEL_HALF))
	var mat:=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	# Use 32-column chunks to preserve spatial shadow culling.
	for rz: int in range(0,side,32):
		for rx: int in range(0,side,32):
			var xmax:=mini(rx+32,side); var zmax:=mini(rz+32,side)
			var st:=SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var before:=shadow_proxy_triangles
			var used:=PackedByteArray()
			used.resize(32*32)
			for z: int in range(rz,zmax):
				for x: int in range(rx,xmax):
					if used[(z-rz)*32+x-rx]!=0: continue
					var h:=height[z*side+x]
					var x1:=x+1
					while x1<xmax and height[z*side+x1]==h and used[(z-rz)*32+x1-rx]==0: x1+=1
					var z1:=z+1
					while z1<zmax:
						var equal:=true
						for xx: int in range(x,x1):
							if height[z1*side+xx]!=h or used[(z1-rz)*32+xx-rx]!=0: equal=false; break
						if not equal: break
						z1+=1
					for zz: int in range(z,z1):
						for xx: int in range(x,x1): used[(zz-rz)*32+xx-rx]=1
					var a:=Vector3(x-S.VOXEL_HALF,h,z-S.VOXEL_HALF)*S.VOXEL_M
					var c:=Vector3(x1-S.VOXEL_HALF,h,z1-S.VOXEL_HALF)*S.VOXEL_M
					add_quad(st,a,Vector3(c.x,a.y,a.z),c,Vector3(a.x,a.y,c.z))
			# Merge equal vertical step spans along the tangent of each face.
			for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var outer0:=rx if d.x!=0 else rz
				var outer1:=xmax if d.x!=0 else zmax
				var inner0:=rz if d.x!=0 else rx
				var inner1:=zmax if d.x!=0 else xmax
				for outer: int in range(outer0,outer1):
					var inner:=inner0
					while inner<inner1:
						var p:=Vector2i(outer,inner) if d.x!=0 else Vector2i(inner,outer)
						var h:=height[p.y*side+p.x]
						var q:=p+d
						var low: int=height[q.y*side+q.x] if q.x>=0 and q.x<side and q.y>=0 and q.y<side else target.voxel_height(q-Vector2i.ONE*S.VOXEL_HALF)
						if low>=h: inner+=1; continue
						var tail:=inner+1
						while tail<inner1:
							var p2:=Vector2i(outer,tail) if d.x!=0 else Vector2i(tail,outer)
							var q2:=p2+d
							var low2: int=height[q2.y*side+q2.x] if q2.x>=0 and q2.x<side and q2.y>=0 and q2.y<side else target.voxel_height(q2-Vector2i.ONE*S.VOXEL_HALF)
							if height[p2.y*side+p2.x]!=h or low2!=low: break
							tail+=1
						var edge:=float(outer-S.VOXEL_HALF+(1 if d.x>0 or d.y>0 else 0))*S.VOXEL_M
						var lo:=float(low)*S.VOXEL_M; var hi:=float(h)*S.VOXEL_M
						var a:=float(inner-S.VOXEL_HALF)*S.VOXEL_M; var b:=float(tail-S.VOXEL_HALF)*S.VOXEL_M
						if d.x!=0: add_quad(st,Vector3(edge,lo,a),Vector3(edge,lo,b),Vector3(edge,hi,b),Vector3(edge,hi,a))
						else: add_quad(st,Vector3(a,lo,edge),Vector3(b,lo,edge),Vector3(b,hi,edge),Vector3(a,hi,edge))
						inner=tail
			if shadow_proxy_triangles==before: continue
			var node:=MeshInstance3D.new()
			node.mesh=st.commit()
			node.material_override=mat
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			target.add_child(node); node.visible=false; shadow_proxies.append(node)

# Keep logical plant regions, transforms, atlas, and contact shadows unchanged.
# Merge only the draw buffers, with configurable regional culling granularity.
func group_plants(veg: Node3D,span: int) -> Array[MultiMeshInstance3D]:
	var result: Array[MultiMeshInstance3D]=[]
	var groups: Dictionary={}
	for region: Vector2i in veg.batches:
		var batch: Dictionary=veg.batches[region]
		var key:=Vector2i(floori(float(region.x+5)/span),floori(float(region.y+5)/span))
		if not groups.has(key): groups[key]=[]
		groups[key].append(batch)
		for kind: String in ["cards","shadows"]:
			var node: MultiMeshInstance3D=batch[kind]
			grouped_originals[node]=node.visible
	for group: Array in groups.values():
		for kind: String in ["cards","shadows"]:
			var prototype: MultiMeshInstance3D=group[0][kind]
			var total:=0
			for batch: Dictionary in group:
				var original: MultiMeshInstance3D=batch[kind]
				total+=original.multimesh.instance_count
			var mm:=MultiMesh.new()
			mm.transform_format=MultiMesh.TRANSFORM_3D
			mm.use_custom_data=prototype.multimesh.use_custom_data
			mm.mesh=prototype.multimesh.mesh
			mm.instance_count=total
			var cursor_i:=0
			var bounds:=AABB()
			for batch: Dictionary in group:
				var original: MultiMeshInstance3D=batch[kind]
				var src:=original.multimesh
				var box:=original.transform*src.get_aabb()
				bounds=box if cursor_i==0 else bounds.merge(box)
				for i: int in range(src.instance_count):
					mm.set_instance_transform(cursor_i,original.transform*src.get_instance_transform(i))
					if mm.use_custom_data: mm.set_instance_custom_data(cursor_i,src.get_instance_custom_data(i))
					cursor_i+=1
			mm.custom_aabb=bounds
			var node:=MultiMeshInstance3D.new()
			node.multimesh=mm
			node.cast_shadow=prototype.cast_shadow
			veg.add_child(node); node.visible=false
			result.append(node)
	return result

# Preserve every source texel, mip level, quad size, transform and cutout.
# Only families of equal texture resolution share an array. Keep the existing
# spatial sectors; compare color-only and color+shadow grouping independently.
func prepare_tree_arrays(targets: Array) -> bool:
	var images_by_size: Dictionary={}
	for target: Variant in targets:
		for group: Dictionary in target.tree_batches.values():
			var family:=str(group["members"][0].get_meta("voxel_tree_v2"))
			for kind: String in ["color","shadow"]:
				var token:=family+":"+kind
				if tree_array_layers.has(token): continue
				var img: Image=Trees.baked[family][kind].get("image")
				if img==null or img.is_empty() or not img.has_mipmaps(): return false
				var size_key:=kind+":"+str(img.get_width())
				if not images_by_size.has(size_key): images_by_size[size_key]=[]
				tree_array_layers[token]=[size_key,images_by_size[size_key].size()]
				images_by_size[size_key].append(img)
	var shader: Shader=load("res://voxel3d/ci_tree_array.gdshader")
	for key: String in images_by_size:
		var images: Array[Image]=[]
		images.assign(images_by_size[key])
		if images.size()>255: return false
		var tex:=Texture2DArray.new()
		if tex.create_from_images(images)!=OK: return false
		var mat:=ShaderMaterial.new()
		mat.shader=shader
		mat.set_shader_parameter("tree_images",tex)
		tree_array_materials[key]=mat
		print("TAMU_TREE_ARRAY ",JSON.stringify({"group":key,"layers":images.size(),"width":tex.get_width(),"height":tex.get_height()}))
	for target: Variant in targets:
		var groups: Dictionary={}
		for key: String in target.tree_batches:
			var original: Dictionary=target.tree_batches[key]
			var family:=str(original["members"][0].get_meta("voxel_tree_v2"))
			var sector:=key.trim_prefix(family+":")
			for kind: String in ["color","shadow"]:
				var node: MultiMeshInstance3D=original[kind]
				var mesh: QuadMesh=node.multimesh.mesh
				var layer: Array=tree_array_layers[family+":"+kind]
				var array_key: String=layer[0]
				var batch_key:=sector+":"+array_key
				tree_array_originals[node]={"visible":node.visible,"kind":kind}
				var mat: ShaderMaterial=tree_array_materials[array_key]
				mat.set_shader_parameter("light_factor",mesh.material.get_shader_parameter("light_factor"))
				if not groups.has(batch_key): groups[batch_key]={"kind":kind,"mat":mat,"entries":[],"capacity":0,"signature":[]}
				var dst: Dictionary=groups[batch_key]
				dst["entries"].append({"node":node,"members":original["members"],"size":mesh.size,"layer":int(layer[1])})
				dst["capacity"]+=node.multimesh.instance_count
		for group: Dictionary in groups.values():
			var quad:=QuadMesh.new()
			quad.size=Vector2.ONE
			quad.material=group["mat"]
			var mm:=MultiMesh.new()
			mm.transform_format=MultiMesh.TRANSFORM_3D
			mm.use_custom_data=true
			mm.mesh=quad
			mm.instance_count=int(group["capacity"])
			mm.visible_instance_count=0
			var node:=MultiMeshInstance3D.new()
			node.multimesh=mm
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if group["kind"]=="color" else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			target.tree_batch_root.add_child(node)
			node.visible=false
			group["node"]=node
		tree_array_groups[target]=groups
		sync_tree_array(target)
	return not tree_array_groups.is_empty()

func sync_tree_array(target: Node3D) -> void:
	for group: Dictionary in tree_array_groups[target].values():
		if tree_array_active and group["kind"]=="shadow" and not tree_array_shadow: continue
		var signature: Array[bool]=[]
		for entry: Dictionary in group["entries"]:
			for body: Node3D in entry["members"]:
				signature.append(is_instance_valid(body) and not bool(body.get_meta("voxel_canopy_hidden",false)))
		if signature==group["signature"]: continue
		group["signature"]=signature
		var node: MultiMeshInstance3D=group["node"]
		var mm:=node.multimesh
		var cursor_i:=0
		var bounds:=AABB()
		var has_bounds:=false
		for entry: Dictionary in group["entries"]:
			var src_node: MultiMeshInstance3D=entry["node"]
			var src:=src_node.multimesh
			var count:=src.visible_instance_count if src.visible_instance_count>=0 else src.instance_count
			var size: Vector2=entry["size"]
			var box:=src_node.transform*src.get_aabb()
			bounds=bounds.merge(box) if has_bounds else box
			has_bounds=true
			for i: int in range(count):
				var tr:=src_node.transform*src.get_instance_transform(i)
				tr.basis=Basis(tr.basis.x*size.x,tr.basis.y*size.y,tr.basis.z)
				mm.set_instance_transform(cursor_i,tr)
				mm.set_instance_custom_data(cursor_i,Color(float(entry["layer"])/255.0,0.0,0.0,1.0))
				cursor_i+=1
		mm.visible_instance_count=cursor_i
		if has_bounds: mm.custom_aabb=bounds
		var expected:=0
		for visible: bool in signature:
			if visible: expected+=1
		assert(cursor_i==expected,"tree array must preserve visible member count")

func configure_variant(name: String,zoom: float) -> void:
	game.camera.size=zoom
	tree_array_active=name in ["tree_array_color","tree_array_all"]
	tree_array_shadow=name=="tree_array_all"
	for node: MultiMeshInstance3D in tree_array_originals:
		var data: Dictionary=tree_array_originals[node]
		node.visible=bool(data["visible"]) and not (tree_array_active and (data["kind"]=="color" or tree_array_shadow))
	for groups: Dictionary in tree_array_groups.values():
		for group: Dictionary in groups.values(): group["node"].visible=tree_array_active and (group["kind"]=="color" or tree_array_shadow)
	RenderingServer.directional_shadow_atlas_set_size(2048 if name=="shadow2048" else (512 if name=="shadow512" else 1024),true)
	root.scaling_3d_scale=0.75 if name=="scale75" or name=="scale75_crop" else (0.625 if name=="scale625" else original_scale)
	game.sun.shadow_enabled=name!="no_sun_shadow" and original_shadow
	game.sun.directional_shadow_max_distance=18.0 if name=="shadow18" else (22.0 if name=="shadow22" else 28.0)
	for target: Variant in terrain_cast:
		target.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if name in ["no_terrain_cast","proxy"] else terrain_cast[target]
	for proxy: MeshInstance3D in shadow_proxies: proxy.visible=name=="proxy"
	for node: Variant in vegetation_visibility: node.visible=bool(vegetation_visibility[node]) and name!="no_grass"
	for node: Variant in shadow_nodes: node.visible=bool(shadow_nodes[node]) and name!="no_contact"
	for node: Variant in terrain_visibility: node.visible=bool(terrain_visibility[node]) and name!="no_terrain"
	for node: Variant in tree_visibility: node.visible=bool(tree_visibility[node]) and name!="no_trees"
	for material: ShaderMaterial in grass_originals:
		material.shader=grass_originals[material][0]
		material.set_shader_parameter("atlas",grass_originals[material][1])
		var shader_name: String="crop" if name=="scale75_crop" else name
		if grass_shaders.has(shader_name) and name not in ["bill2","single","merged"]:
			material.shader=grass_shaders[shader_name]
			material.set_shader_parameter("atlas",color_atlas if name in ["color","billboard"] else grass_originals[material][1])
	for material: ShaderMaterial in alternate_materials:
		material.shader=grass_shaders["bill2"] if name=="bill2" else alternate_materials[material][0]
		material.set_shader_parameter("atlas",alternate_materials[material][1])
	for node: MultiMeshInstance3D in original_card_nodes:
		node.visible=bool(original_card_nodes[node]) and name not in ["bill2","single","merged","silhouette","hull"]
	for node: MeshInstance3D in merged_nodes: node.visible=name=="merged"
	for node: MeshInstance3D in silhouette_nodes: node.visible=name=="silhouette"
	for node: MeshInstance3D in hull_nodes: node.visible=name=="hull"
	for node: MultiMeshInstance3D in grouped_originals:
		node.visible=bool(grouped_originals[node]) and not name.begins_with("batch")
	for variant: String in grouped_batches:
		for node: MultiMeshInstance3D in grouped_batches[variant]: node.visible=name==variant
	for node: MultiMeshInstance3D in billboard_nodes:
		node.visible=name in ["bill2","single"] and bool(billboard_nodes[node])
	for target: Variant in [game.world]+game.stream_pages.values():
		target.grass_material.set_shader_parameter("diagnostic_simple",name=="simple_terrain")
	for material: ShaderMaterial in terrain_materials:
		var original: Dictionary=terrain_materials[material]
		material.shader=terrain_noise_shader if name=="terrain_noise" else (terrain_vertex_shader if name=="terrain_vertex" else original["shader"])
		for parameter: String in original["parameters"]: material.set_shader_parameter(parameter,original["parameters"][parameter])
		if name=="terrain_noise": material.set_shader_parameter("noise_lattice",noise_lattice)
	camera_at(0.0)

func run() -> void:
	# Diagnostic compares legacy groups with the isolated independently grouped candidate.
	OS.set_environment("TAMU_TREE_LEGACY_BATCH","1")
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.hp=1000.0
	game.clock.time_of_day=0.35
	game.apply_lighting()
	game.paused_game=true
	var deadline:=Time.get_ticks_msec()+210000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if game.tree_bake_finished and game.tree_bake_ok and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))): break
	if not game.tree_bake_finished or not game.tree_bake_ok:
		push_error("FAIL: world not ready"); quit(1); return
	approach_start()
	path=legal_path(game.world.player_cell)
	if path.size()<4: push_error("FAIL: route too short"); quit(1); return
	for cell: Vector2i in path: fixed_route.append(game.world.center(cell))
	for i: int in range(1,fixed_route.size()): route_length+=fixed_route[i-1].distance_to(fixed_route[i])
	game.set_process(false); game.set_physics_process(false)
	game.camera.size=24.0
	camera_at(0.0)
	game.world.viewer.position=game.player.position
	var until:=Time.get_ticks_msec()+180000
	while Time.get_ticks_msec()<until:
		game.pump_sector_stream()
		await process_frame
		var complete:=0
		for target: Variant in game.stream_pages.values():
			if target.static_ready and not target.ecology.is_empty(): complete+=1
		if complete>=3: break
	original_shadow=game.sun.shadow_enabled
	original_scale=root.scaling_3d_scale
	page_count=0
	terrain_vertex_shader=load("res://voxel3d/ci_terrain_vertex.gdshader")
	terrain_noise_shader=load("res://voxel3d/ci_terrain_noise.gdshader")
	var noise_bytes:=FileAccess.get_file_as_bytes("res://voxel3d/ci_noise_lattice.bin")
	if noise_bytes.size()!=2048*2048: push_error("FAIL: terrain noise lattice bytes"); quit(1); return
	noise_lattice=ImageTexture.create_from_image(Image.create_from_data(2048,2048,false,Image.FORMAT_R8,noise_bytes))
	for span: int in [2,3,5]: grouped_batches["batch"+str(span)]=[]
	color_atlas=load("res://voxel3d/ci_grass_color.png")
	for name: String in ["opaque","color","billboard","no_receive_shadow","vertex_light","vertex_light_no_receive","crop","bill2","vertex_palette","merged"]:
		grass_shaders[name]=load("res://voxel3d/ci_grass_"+name+".gdshader")
	silhouettes=JSON.parse_string(FileAccess.get_file_as_string("res://voxel3d/ci_grass_rects.json"))
	hulls=JSON.parse_string(FileAccess.get_file_as_string("res://voxel3d/ci_grass_hulls.json"))
	var array_targets: Array=[]
	for target: Variant in [game.world]+game.stream_pages.values():
		if not target.static_ready and target!=game.world: continue
		page_count+=1
		if is_instance_valid(target.tree_batch_root) and not target.tree_batches.is_empty(): array_targets.append(target)
		classify_page(target)
		terrain_visibility[target.terrain]=target.terrain.visible
		terrain_cast[target.terrain]=target.terrain.cast_shadow
		var terrain_mat: ShaderMaterial=target.grass_material
		var parameters: Dictionary={}
		for uniform: Dictionary in terrain_mat.shader.get_shader_uniform_list():
			var parameter: String=uniform["name"]
			parameters[parameter]=terrain_mat.get_shader_parameter(parameter)
		terrain_materials[terrain_mat]={"shader":terrain_mat.shader,"parameters":parameters}
		# No rejected shadow proxy allocation in this focused test.
		if is_instance_valid(target.tree_batch_root): tree_visibility[target.tree_batch_root]=target.tree_batch_root.visible
		var veg: Variant=target.vegetation
		if not is_instance_valid(veg): continue
		vegetation_visibility[veg]=veg.visible
		var material: ShaderMaterial=veg.static_mesh.surface_get_material(0)
		grass_originals[material]=[material.shader,material.get_shader_parameter("atlas")]
		for span: int in [2,3,5]: grouped_batches["batch"+str(span)].append_array(group_plants(veg,span))
		var single:=single_card(veg.static_mesh)
		var combined_material:=ShaderMaterial.new()
		combined_material.shader=grass_shaders["merged"]
		combined_material.set_shader_parameter("atlas",material.get_shader_parameter("atlas"))
		for batch: Dictionary in veg.batches.values():
			var cards: MultiMesh=batch["cards"].multimesh
			grass_meshes[cards]=cards.mesh
			single_meshes[cards]=single
			# New instance explicitly copies the original buffer after assigning
			# its mesh. Never rely on swapping a live MultiMesh mesh RID.
			var original: MultiMeshInstance3D=batch["cards"]
			var alternate:=MultiMeshInstance3D.new()
			var mm:=MultiMesh.new()
			mm.transform_format=MultiMesh.TRANSFORM_3D
			mm.use_custom_data=true
			mm.mesh=single
			mm.instance_count=cards.instance_count
			for i: int in range(cards.instance_count):
				mm.set_instance_transform(i,cards.get_instance_transform(i))
				mm.set_instance_custom_data(i,cards.get_instance_custom_data(i))
			mm.visible_instance_count=cards.visible_instance_count
			mm.custom_aabb=cards.get_aabb().grow(1.0)
			alternate.multimesh=mm
			alternate.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			veg.add_child(alternate)
			original_card_nodes[original]=original.visible
			merged_nodes.append(combined_cards(veg,original,combined_material,false))
			hull_nodes.append(combined_cards(veg,original,combined_material,false,true))
			billboard_nodes[alternate]=original.visible
			alternate.visible=false
			shadow_nodes[batch["shadows"]]=batch["shadows"].visible
	if not prepare_tree_arrays(array_targets):
		push_error("FAIL: tree texture array setup"); quit(1); return
	if page_count<3 or grass_meshes.is_empty():
		push_error("FAIL: insufficient real loaded sectors"); quit(1); return
	print("TAMU_GRAPHICS_SETUP ",JSON.stringify({"pages":page_count,"grass_batches":grass_meshes.size(),"plants":sample_scene()["plants"],"route_m":route_length,"proxy_triangles":shadow_proxy_triangles,"proxy_chunks":shadow_proxies.size()}))
	for name: String in ["baseline","terrain_noise","tree_array_all","baseline_end"]:
		configure_variant(name,24.0)
		if not await measure("wide_"+name,true): quit(1); return
	for name: String in ["baseline","terrain_noise","tree_array_all","baseline_end"]:
		configure_variant(name,14.0)
		if not await measure("near_"+name,true): quit(1); return
	print("TAMU_GRAPHICS_OK=1")
	game.queue_free()
	await process_frame
	quit(0)
