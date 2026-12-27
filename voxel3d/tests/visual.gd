extends SceneTree
const Trees = preload("res://voxel3d/voxel_trees.gd")
const TreeWorld = preload("res://voxel3d/world.gd")
const VoxelRocks = preload("res://voxel3d/voxel_rocks.gd")

func _initialize() -> void:
	call_deferred("capture")

# The capture must wait for the actual visible terrain, not merely the center chunk.
func viewport_ground_ready(game: Node3D) -> bool:
	var size := root.get_visible_rect().size
	for fy: float in [0.04,0.23,0.5,0.77,0.96]:
		for fx: float in [0.04,0.25,0.5,0.75,0.96]:
			var screen := Vector2(size.x*fx,size.y*fy)
			var origin: Vector3 = game.camera.project_ray_origin(screen)
			var direction: Vector3 = game.camera.project_ray_normal(screen)
			var ray := PhysicsRayQueryParameters3D.create(origin,origin+direction*150.0,1)
			if game.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				return false
	return true

func capture() -> void:
	var game = load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.paused_game=true
	game.clock.time_of_day=0.42
	game.apply_lighting()
	DirAccess.make_dir_recursive_absolute("res://voxel-captures")
	for area: String in ["surface","cave"]:
		if area=="cave": game.switch_region(area,Vector2i.ZERO)
		game.refresh()
		var ready := false
		var ready_deadline := Time.get_ticks_msec() + 220000
		while Time.get_ticks_msec() < ready_deadline:
			await physics_frame
			if game.tree_bake_finished and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))) and viewport_ground_ready(game):
				ready=true
				break
		if not ready:
			push_error("CAPTURE_TERRAIN_NOT_READY "+area+" bake_finished="+str(game.tree_bake_finished)+" baked="+str(Trees.baked.size()))
			quit(1)
			return
		if area == "surface":
			if not game.tree_bake_ok or Trees.baked.size() != Trees.BAKE_FAMILIES.size() or (OS.get_environment("TAMU_REQUIRE_PACKAGED")=="1" and Trees.bake_origin!="packaged"):
				push_error("CAPTURE_FAILED approved tree bake")
				quit(1)
				return
			var families: Dictionary = {}
			var hybrid_count := 0
			var pine_count := 0
			var oak_variants: Dictionary = {}
			var pine_variants: Dictionary = {}
			var age_variants: Dictionary = {}
			var expected_batches: Dictionary = {}
			var installed := 0
			var active := 0
			for value: Variant in game.world.objects.values():
				var body := value as Node3D
				if not body.has_meta("voxel_tree_v2"): continue
				var card := body.get_node_or_null("VoxelImpostor") as MeshInstance3D
				var shadow := body.get_node_or_null("VoxelShadow") as MeshInstance3D
				if card == null or shadow == null or not card.mesh is QuadMesh or not shadow.mesh is QuadMesh:
					push_error("CAPTURE_FAILED missing world impostor")
					quit(1)
					return
				var species := str(body.get_meta("tree_family",""))
				var visual_id := str(body.get_meta("voxel_tree_v2"))
				families[species] = true
				if species not in Trees.ACTIVE_FAMILIES or visual_id not in Trees.BAKE_FAMILIES or visual_id != Trees.Hybrid.variant(body.get_meta("cell"),species):
					push_error("CAPTURE_FAILED obsolete or incorrect tree visual variant")
					quit(1)
					return
				if species=="oak":
					hybrid_count += 1
					oak_variants[visual_id]=true
				elif species=="pine":
					pine_count += 1
					pine_variants[visual_id]=true
				else:
					age_variants[visual_id]=true
				var sector := Vector2i(floori(body.position.x/TreeWorld.TREE_BATCH_METRES),floori(body.position.z/TreeWorld.TREE_BATCH_METRES))
				expected_batches[Trees.batch_key(visual_id,sector)]=true
				installed += 1
				if not bool(body.get_meta("voxel_canopy_hidden",false)):
					active += 1
				if card.visible or shadow.visible or not body.has_meta("voxel_batched"):
					push_error("CAPTURE_FAILED duplicate individual impostor")
					quit(1)
					return
			var actual := 0
			for group: Dictionary in game.world.tree_batches.values():
				var color_node := group["color"] as MultiMeshInstance3D
				var shadow_node := group["shadow"] as MultiMeshInstance3D
				if color_node.multimesh.visible_instance_count!=shadow_node.multimesh.visible_instance_count:
					push_error("CAPTURE_FAILED shadow batch mismatch")
					quit(1)
					return
				if group["array"]:
					var cursor_i:=0
					for body: Node3D in group["members"]:
						if not is_instance_valid(body) or bool(body.get_meta("voxel_canopy_hidden",false)): continue
						var family:=str(body.get_meta("voxel_tree_v2"))
						for kind: String in ["color","shadow"]:
							var mm: MultiMesh=group[kind].multimesh
							var layer:=roundi(mm.get_instance_custom_data(cursor_i).r*255.0)
							var data: Dictionary=Trees.baked[family][kind]
							var expected_tex: Texture2DArray=Trees.array_batch_meshes[data["array_key"]].material.get_shader_parameter("tree_images")
							if layer!=int(data["array_layer"]) or mm.mesh.material.get_shader_parameter("tree_images")!=expected_tex:
								push_error("CAPTURE_FAILED array layer mapping"); quit(1); return
						cursor_i+=1
				actual += color_node.multimesh.visible_instance_count
			if families.size() != Trees.ACTIVE_FAMILIES.size() or installed!=game.world.tree_impostor_total or active!=actual or active!=game.world.tree_impostor_count or game.world.tree_batches.size()!=expected_batches.size():

				push_error("CAPTURE_FAILED missing species")
				quit(1)
				return
			# Exact buffer parity and no writes for an unchanged topology or light.
			var writes: int=game.world.tree_batch_transform_writes
			var custom_writes: int=game.world.tree_batch_custom_writes
			var creates: int=game.world.tree_batch_group_creates
			game.world.sync_tree_batches()
			game.world.rebuild_tree_batches()
			if writes!=game.world.tree_batch_transform_writes or custom_writes!=game.world.tree_batch_custom_writes or creates!=game.world.tree_batch_group_creates:
				push_error("CAPTURE_FAILED unchanged tree batches rewrote buffers"); quit(1); return
			var original_sun: Basis=game.sun.basis
			game.world.update_tree_light(game.clock.light_level(),Basis.from_euler(Vector3(-0.82,-0.4,0)))
			if custom_writes!=game.world.tree_batch_custom_writes:
				push_error("CAPTURE_FAILED lighting rewrote texture layers"); quit(1); return
			var inv: Transform3D=game.world.tree_batch_root.global_transform.affine_inverse()
			for group: Dictionary in game.world.tree_batches.values():
				var slot:=0
				for body: Node3D in group["members"]:
					if not is_instance_valid(body) or bool(body.get_meta("voxel_canopy_hidden",false)): continue
					var shadow: MeshInstance3D=body.get_node("VoxelShadow")
					var expected: Transform3D=shadow.global_transform
					expected.basis=game.world.tree_light_basis
					expected=inv*expected
					if group["array"]:
						var quad: QuadMesh=shadow.mesh
						expected.basis=Basis(expected.basis.x*quad.size.x,expected.basis.y*quad.size.y,expected.basis.z)
					var shadow_mm: MultiMesh=group["shadow"].multimesh
					if not shadow_mm.get_instance_transform(slot).is_equal_approx(expected):
						push_error("CAPTURE_FAILED incremental shadow transform parity"); quit(1); return
					slot+=1
			game.world.update_tree_light(game.clock.light_level(),original_sun)
			print("TAMU_TREE_INCREMENTAL_OK")
			if not await capture_gpu_shadow_pairs(game): quit(1); return
			if OS.get_environment("TAMU_GRASS_OVERDRAW_AB")=="1":
				if not await capture_grass_overdraw_pairs(game): quit(1); return
			if OS.get_environment("TAMU_TERRAIN_HASH_AB")=="1":
				if not await capture_terrain_hash_pairs(game): quit(1); return
			if OS.get_environment("TAMU_WOOD_IMPOSTOR_BAKE")=="1":
				if not await capture_wood_occlusion_pairs(game): quit(1); return
			for family: String in Trees.BAKE_FAMILIES:
				var baked_image: Image = Trees.baked[family]["color"]["image"]
				for kind: String in ["color","shadow"]:
					var pixels: Image = Trees.baked[family][kind]["image"]
					var expected := Trees.bake_size(family,kind)
					var data: Dictionary=Trees.baked[family][kind]
					if data.has("array_key"):
						var tex: Texture2DArray=Trees.array_batch_meshes[data["array_key"]].material.get_shader_parameter("tree_images")
						var uploaded:=tex.get_layer_data(int(data["array_layer"]))
						if uploaded==null or uploaded.get_data()!=pixels.get_data():
							push_error("CAPTURE_FAILED array source texel/mip parity "+family+" "+kind); quit(1); return
					if pixels.get_size()!=Vector2i(expected,expected) or not pixels.has_mipmaps():
						push_error("CAPTURE_FAILED impostor size/mips "+family+" "+kind)
						quit(1)
						return
				if baked_image.save_png("res://voxel-captures/"+family+"-approved.png") != OK:
					push_error("CAPTURE_FAILED tree image")
					quit(1)
					return
			if OS.get_environment("TAMU_TREE_LEGACY_BATCH")!="1" and Trees.array_batch_meshes.is_empty():
				push_error("CAPTURE_FAILED no tree texture arrays"); quit(1); return
			print("TAMU_TREE_TEXTURE_QUALITY_OK 80 color/shadow pairs")
			# Shared physical camera/scale: no per-sapling zoom or recentering.
			if OS.get_environment("TAMU_REQUIRE_PACKAGED")!="1":
				var sheet := Image.create(1280,1024,false,Image.FORMAT_RGBA8)
				sheet.fill(Color("#d8dcd3"))
				var species_order: Array[String] = ["oak","pine","willow","birch"]
				for row: int in range(species_order.size()):
					for column: int in range(5):
						var family := "%s_%02d_age0" % [species_order[row],column+1]
						var mesh: Mesh = Trees.source(family)["full"]
						var fixed := {"center":Vector3(0,0.65,0),"span":2.0}
						var view := await Trees.capture(game,mesh,Trees.VIEW_DIR,Basis.from_euler(Trees.BAKE_LIGHT*PI/180.0),false,256,Transform3D.IDENTITY,fixed)
						if view.is_empty():
							push_error("CAPTURE_FAILED fixed-scale sapling "+family)
							quit(1)
							return
						var image: Image = view["image"]
						sheet.blend_rect(image,Rect2i(0,0,256,256),Vector2i(column*256,row*256))
						if image.save_png("res://voxel-captures/"+family+"-fixed.png")!=OK:
							push_error("CAPTURE_FAILED fixed-scale image "+family)
							quit(1)
							return
						Trees.sources.erase(family)
						Trees.Hybrid.cache.erase(family)
				if sheet.save_png("res://voxel-captures/saplings-fixed-scale.png")!=OK:
					push_error("CAPTURE_FAILED common sapling sheet")
					quit(1)
					return
				print("TAMU_SAPLINGS_FIXED_SCALE_OK 20 span=2.0")
			DirAccess.make_dir_recursive_absolute("res://voxel-captures/baked")
			for family: String in Trees.BAKE_FAMILIES:
				for kind: String in ["color","shadow"]:
					var pixels: Image = Trees.baked[family][kind]["image"]
					if ResourceSaver.save(pixels,"res://voxel-captures/baked/"+family+"-"+kind+".res")!=OK:
						push_error("CAPTURE_FAILED packaged texture")
						quit(1)
						return
			if OS.get_environment("TAMU_WOOD_IMPOSTOR_BAKE")=="1":
				if Trees.wood_baked.size()!=Trees.BAKE_FAMILIES.size():
					push_error("CAPTURE_FAILED wood bake population"); quit(1); return
				for family: String in Trees.BAKE_FAMILIES:
					for kind: String in ["wood_color","wood_shadow"]:
						var pixels: Image=Trees.wood_baked[family][kind]["image"]
						var size:=Trees.wood_bake_size(family,kind)
						if pixels.get_size()!=Vector2i(size,size) or not pixels.has_mipmaps() or ResourceSaver.save(pixels,"res://voxel-captures/baked/"+family+"-"+kind+".res")!=OK:
							push_error("CAPTURE_FAILED wood packed texture "+family+" "+kind); quit(1); return
				print("TAMU_WOOD_PACKED_OK 80 color/shadow pairs")
			print("TAMU_WORLD_IMPOSTORS ",active,"/",installed," batches=",game.world.tree_batches.size()," origin=",Trees.bake_origin)
			if hybrid_count==0 or pine_count==0:
				push_error("CAPTURE_FAILED missing hybrid family")
				quit(1)
				return
			print("TAMU_HYBRID_OAK_WORLD_OK ",hybrid_count)
			print("TAMU_HYBRID_PINE_WORLD_OK ",pine_count)
			print("TAMU_WORLD_VARIANTS oak=",oak_variants.size()," pine=",pine_variants.size()," birch/willow=",age_variants.size())
			print("TAMU_AGE_WORLD_OK ",age_variants.size())
			if oak_variants.size()<2 or pine_variants.size()<2 or age_variants.size()<2:
				push_error("CAPTURE_FAILED tree variant diversity")
				quit(1)
				return
			if OS.get_environment("TAMU_REQUIRE_TREE_SOURCE")=="1":
				if Trees.Hybrid.packed_source_hits<=0 or Trees.Hybrid.generated_source_hits!=0:
					push_error("CAPTURE_FAILED packed source runtime fallback")
					quit(1)
					return
				print("TAMU_TREE_SOURCE_RUNTIME_OK hits=",Trees.Hybrid.packed_source_hits)
			print("TAMU_APPROVED_WORLD_TREES_OK")
			var fallen_count := 0
			for body: Node3D in game.world.objects.values():
				if not body.has_meta("fallen_source"): continue
				var fallen := body.get_node("FallenWood") as MeshInstance3D
				var id := str(body.get_meta("fallen_source"))
				var pose := fallen.transform
				var image_data := await Trees.capture(game,fallen.mesh,Trees.VIEW_DIR,Basis.from_euler(Trees.BAKE_LIGHT*PI/180.0),false,512,pose)
				if image_data.is_empty() or image_data["image"].save_png("res://voxel-captures/fallen-"+id+".png")!=OK:
					push_error("CAPTURE_FAILED fallen tree")
					quit(1)
					return
				fallen_count+=1
			if fallen_count<1 or fallen_count>4:
				push_error("CAPTURE_FAILED fallen tree population")
				quit(1)
				return
			print("TAMU_FALLEN_WORLD_OK ",fallen_count)
			var branch_species: Dictionary = {}
			var loose_count := 0
			for body: Node3D in game.world.objects.values():
				if not body.has_meta("branch_source"): continue
				loose_count+=1
				var family := str(body.get_meta("branch_source"))
				var species := family.split("_")[0]
				if branch_species.has(species): continue
				var twig := body.get_node("LooseBranch") as MeshInstance3D
				var twig_image := await Trees.capture(game,twig.mesh,Trees.VIEW_DIR,Basis.from_euler(Trees.BAKE_LIGHT*PI/180.0),false,256,twig.transform)
				if twig_image.is_empty() or twig_image["image"].save_png("res://voxel-captures/branch-"+species+".png")!=OK:
					push_error("CAPTURE_FAILED loose branch")
					quit(1)
					return
				branch_species[species]=true
			if loose_count<4 or branch_species.size()<2:
				push_error("CAPTURE_FAILED loose branch population")
				quit(1)
				return
			if OS.get_environment("TAMU_REQUIRE_TREE_SOURCE")=="1":
				if Trees.packed_branch_hits<=0 or Trees.generated_branch_hits!=0:
					push_error("CAPTURE_FAILED packed branch runtime fallback")
					quit(1)
					return
				print("TAMU_BRANCH_SOURCE_RUNTIME_OK hits=",Trees.packed_branch_hits)
			print("TAMU_BRANCH_WORLD_OK ",loose_count," species=",branch_species.size())
			var rock_families: Dictionary = {}
			for value: Variant in game.world.objects.values():
				var body := value as Node3D
				var family := str(body.get_meta("rock_family",""))
				if family in VoxelRocks.FAMILIES and body.has_node("VoxelRock"):
					rock_families[family]=true
			if (game.legacy_generation and rock_families.size()!=VoxelRocks.FAMILIES.size()) or (not game.legacy_generation and (rock_families.size()!=1 or not rock_families.has("rock_v2_small"))):
				push_error("CAPTURE_FAILED missing new rocks")
				quit(1)
				return
			for family: String in VoxelRocks.FAMILIES:
				var image_data := await Trees.capture(game,VoxelRocks.get_mesh(family),Trees.VIEW_DIR,Basis.from_euler(Trees.BAKE_LIGHT*PI/180.0),false)
				if image_data.is_empty() or image_data["image"].save_png("res://voxel-captures/"+family+"-approved.png")!=OK:
					push_error("CAPTURE_FAILED rock image")
					quit(1)
					return
			print("TAMU_APPROVED_WORLD_ROCKS_OK")
		for i: int in range(12):
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image==null or image.is_empty() or image.get_width()>=image.get_height() or image.save_png("res://voxel-captures/"+area+".png")!=OK:
			push_error("CAPTURE_FAILED "+area)
			quit(1)
			return
		print("CAPTURE_OK ",area," ",image.get_size())
		if area=="surface":
			# Art-review capture only. The ordinary gameplay screenshot above retains real occlusion.
			game.set_process(false)
			var plants: Variant=game.world.vegetation
			if is_instance_valid(plants):
				var contacted: int=0
				for family: int in range(3):
					var found := false
					var best := Vector3.ZERO
					var best_distance := INF
					for item: Dictionary in plants.records.values():
						if int(item.family)!=family or not plants.visible_plant(item,game.camera): continue
						var tr: Transform3D=item.transform
						var distance := tr.origin.distance_squared_to(game.player.position)
						if distance<best_distance:
							best_distance=distance
							best=tr.origin
							found=true
					if found:
						plants.contact_segment(best-Vector3(0.65,0,0),best+Vector3(0.65,0,0),game.camera)
						contacted+=1
				plants.tick(0.1,{},game.camera)
				if contacted!=3 or plants.active_keys.is_empty():
					push_error("CAPTURE_FAILED vegetation contact")
					quit(1)
					return
				for frame: int in range(4): await RenderingServer.frame_post_draw
				var bent_image := root.get_texture().get_image()
				if bent_image==null or bent_image.is_empty() or bent_image.save_png("res://voxel-captures/surface-plant-contact.png")!=OK:
					push_error("CAPTURE_FAILED vegetation contact image")
					quit(1)
					return
				print("TAMU_VEGETATION_CONTACT_CAPTURE_OK ",plants.active_keys.size()," families=",contacted)
				for key: Vector2i in plants.active_keys.duplicate(): plants.release(key)
			for body: Node3D in game.world.objects.values():
				if body.has_meta("voxel_tree_v2"): Trees.set_occluded(body,false)
			game.world.sync_tree_batches()
			for frame: int in range(4):
				await RenderingServer.frame_post_draw
			var full_image := root.get_texture().get_image()
			if full_image==null or full_image.is_empty() or full_image.save_png("res://voxel-captures/surface-all-canopies.png")!=OK:
				push_error("CAPTURE_FAILED all canopies")
				quit(1)
				return
			game.world.update_tree_visibility(game.camera.position,game.player.position)
			game.set_process(true)
			print("CAPTURE_OK all canopies")
	game.free()
	quit(0)

# Keep actual camera/terrain/shadow atlas and alpha textures identical. Exercise
# two lighting angles and two zooms, and capture original and candidate pixels.
func capture_gpu_shadow_pairs(game: Node3D) -> bool:
	if Trees.array_batch_meshes.is_empty(): return true
	var old_size: float=game.camera.size
	var old_time: float=game.clock.time_of_day
	var pages: Array=[game.world]
	for target: Variant in game.stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	game.set_process(false)
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		for hour: float in [0.30,0.48]:
			game.clock.time_of_day=hour
			for target: Variant in pages: target.set_tree_gpu_shadow(false)
			game.apply_lighting()
			for frame: int in range(4): await RenderingServer.frame_post_draw
			var cpu:=root.get_texture().get_image()
			for target: Variant in pages: target.set_tree_gpu_shadow(true)
			game.apply_lighting()
			for frame: int in range(4): await RenderingServer.frame_post_draw
			var gpu:=root.get_texture().get_image()
			var label:=str(int(zoom))+"-"+str(int(hour*100))
			if cpu==null or gpu==null or cpu.get_size()!=gpu.get_size():
				push_error("CAPTURE_FAILED GPU shadow image"); return false
			if cpu.save_png("res://voxel-captures/shadow-cpu-"+label+".png")!=OK or gpu.save_png("res://voxel-captures/shadow-gpu-"+label+".png")!=OK:
				push_error("CAPTURE_FAILED GPU shadow files"); return false
			cpu.convert(Image.FORMAT_RGB8); gpu.convert(Image.FORMAT_RGB8)
			var original:=cpu.get_data(); var candidate:=gpu.get_data()
			var total:=0; var changed:=0
			for j: int in range(original.size()):
				var diff:=absi(int(original[j])-int(candidate[j]))
				total+=diff
				if diff>8: changed+=1
			var mean:=float(total)/float(original.size())
			var fraction:=float(changed)/float(original.size())
			print("TAMU_GPU_SHADOW_PAIR ",label," mean_abs=",mean," channels_gt8=",fraction)
			# An explicit candidate gate, not a default production path.
			if mean>0.5 or fraction>0.01:
				push_warning("TAMU_GPU_SHADOW_CANDIDATE_REJECTED "+label)
			var writes: int=game.world.tree_batch_transform_writes
			var layers: int=game.world.tree_batch_custom_writes
			game.world.update_tree_light(game.clock.light_level(),Basis.from_euler(Vector3(-0.71,-0.4,0)))
			if layers!=game.world.tree_batch_custom_writes:
				push_error("CAPTURE_FAILED GPU shadow layer rewrite"); return false
			var cpu_groups:=0
			for group: Dictionary in game.world.tree_batches.values():
				if not group["array"]: cpu_groups+=1
			if cpu_groups==0 and writes!=game.world.tree_batch_transform_writes:
				push_error("CAPTURE_FAILED GPU shadow transform rewrite"); return false
			for target: Variant in pages: target.set_tree_gpu_shadow(false)
	game.camera.size=old_size
	game.clock.time_of_day=old_time
	game.apply_lighting()
	game.set_process(true)
	print("TAMU_GPU_SHADOW_AB_CAPTURED")
	return true

# Compare exactly the same real game camera, actual authored geometry and
# current world lighting, with only the hidden trunk representation changed.
func capture_wood_occlusion_pairs(game: Node3D) -> bool:
	if Trees.wood_baked.size()!=Trees.BAKE_FAMILIES.size():
		push_error("CAPTURE_FAILED missing wood-only resources"); return false
	var old_size: float=game.camera.size
	var old_time: float=game.clock.time_of_day
	var old_trial: bool=Trees.wood_impostor_enabled
	var selected: Array[Node3D]=[]
	var old_hidden: Dictionary={}
	var center: Vector2=root.get_visible_rect().size*0.5
	for body: Node3D in game.world.objects.values():
		if not body.has_meta("voxel_tree_v2"): continue
		var wood: MeshInstance3D=body.get_node("VoxelWood")
		var at:=wood.to_global(wood.get_aabb().get_center())
		if game.camera.is_position_behind(at): continue
		var screen: Vector2=game.camera.unproject_position(at)
		if absf(screen.x-center.x)>center.x*0.62 or absf(screen.y-center.y)>center.y*0.65: continue
		selected.append(body)
	selected.sort_custom(func(a: Node3D,b: Node3D)->bool: return a.global_position.distance_squared_to(game.player.global_position)<b.global_position.distance_squared_to(game.player.global_position))
	if selected.size()<2:
		push_error("CAPTURE_FAILED insufficient visible wood occlusion candidates"); return false
	selected.resize(mini(4,selected.size()))
	for body: Node3D in selected: old_hidden[body]=bool(body.get_meta("voxel_canopy_hidden",false))
	game.set_process(false)
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		for hour: float in [0.30,0.48]:
			game.clock.time_of_day=hour
			game.apply_lighting()
			var tag:=str(int(zoom))+"-"+str(int(hour*100))
			for trial: bool in [false,true]:
				Trees.wood_impostor_enabled=trial
				var triangles:=0
				for body: Node3D in selected:
					Trees.set_occluded(body,true)
					var wood: MeshInstance3D=body.get_node("VoxelWood")
					var card:=body.get_node_or_null("VoxelWoodImpostor") as MeshInstance3D
					var shadow:=body.get_node_or_null("VoxelWoodShadow") as MeshInstance3D
					if trial:
						if wood.visible or card==null or shadow==null or not card.visible or not shadow.visible or not card.mesh is QuadMesh or not shadow.mesh is QuadMesh:
							push_error("CAPTURE_FAILED wood geometry was not replaced"); return false
						triangles+=4
					else:
						if not wood.visible:
							push_error("CAPTURE_FAILED old trunk baseline"); return false
						for surface: int in range(wood.mesh.get_surface_count()):
							var arrays:=wood.mesh.surface_get_arrays(surface)
							var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
							var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
							triangles+=(indices.size() if not indices.is_empty() else vertices.size())/3
				game.world.sync_tree_batches()
				for frame: int in range(5): await RenderingServer.frame_post_draw
				var image:=root.get_texture().get_image()
				var mode:="card" if trial else "mesh"
				if image==null or image.is_empty() or image.save_png("res://voxel-captures/wood-occlusion-"+mode+"-"+tag+".png")!=OK:
					push_error("CAPTURE_FAILED wood occlusion pair"); return false
				print("TAMU_WOOD_OCCLUSION ",tag," ",mode," count=",selected.size()," triangles=",triangles)
	Trees.wood_impostor_enabled=old_trial
	for body: Node3D in selected:
		Trees.set_occluded(body,old_hidden[body])
		if not old_hidden[body] and (body.get_node("VoxelWoodImpostor").visible or body.get_node("VoxelWoodShadow").visible):
			push_error("CAPTURE_FAILED duplicate wood on canopy restore"); return false
	game.world.sync_tree_batches()
	game.camera.size=old_size
	game.clock.time_of_day=old_time
	game.apply_lighting()
	game.set_process(true)
	print("TAMU_WOOD_OCCLUSION_AB_OK")
	return true

# Keep the exact alpha threshold, texture sampling, vertex and light math.
# Test whether omitting redundant ALPHA outputs lets Compatibility use a
# cheaper opaque/cutout pipeline. This is a test-only shader.
func grass_discard_material(original: ShaderMaterial) -> ShaderMaterial:
	var code:=original.shader.code
	if not code.contains("ALPHA = data.a;") or not code.contains("ALPHA_SCISSOR_THRESHOLD = 0.45;") or not code.contains("if (data.a < 0.45) discard;"): return null
	code=code.replace("    ALPHA = data.a;\n","").replace("    ALPHA_SCISSOR_THRESHOLD = 0.45;\n","")
	var shader:=Shader.new()
	shader.code=code
	var result:=ShaderMaterial.new()
	result.shader=shader
	result.set_shader_parameter("atlas",original.get_shader_parameter("atlas"))
	return result

func capture_grass_overdraw_pairs(game: Node3D) -> bool:
	var pages: Array=[game.world]
	for target: Variant in game.stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	var entries: Array[Dictionary]=[]
	var instances:=0
	for target: Variant in pages:
		var plants: Variant=target.vegetation
		if not is_instance_valid(plants) or plants.records.is_empty(): continue
		var original: ShaderMaterial=plants.static_mesh.surface_get_material(0)
		var candidate:=grass_discard_material(original)
		if candidate==null:
			push_error("CAPTURE_FAILED grass discard shader"); return false
		entries.append({"mesh":plants.static_mesh,"original":original,"candidate":candidate})
		instances+=plants.records.size()
	if entries.is_empty() or instances==0:
		push_error("CAPTURE_FAILED grass discard missing scene"); return false
	print("TAMU_GRASS_DISCARD_ONLY instances=",instances)
	var old_zoom: float=game.camera.size
	var old_max:=Engine.max_fps
	var old_vsync:=DisplayServer.window_get_vsync_mode()
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game.set_process(false)
	var records: Array=[]
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		var images: Dictionary={}
		for phase: String in ["baseline","discard","discard-repeat","baseline-end"]:
			var candidate_active:=phase.begins_with("discard")
			for entry: Dictionary in entries:
				entry["mesh"].surface_set_material(0,entry["candidate"] if candidate_active else entry["original"])
			for frame: int in range(12): await RenderingServer.frame_post_draw
			var img:=root.get_texture().get_image()
			var label:=str(int(zoom))+"-"+phase
			if img==null or img.is_empty() or img.save_png("res://voxel-captures/grass-overdraw-"+label+".png")!=OK:
				push_error("CAPTURE_FAILED grass overdraw image"); return false
			img.convert(Image.FORMAT_RGB8)
			images[phase]=img.get_data()
			var times: Array[float]=[]
			var draws:=0.0
			var prims:=0.0
			var start:=Time.get_ticks_usec()
			var last:=start
			while Time.get_ticks_usec()-start<3500000:
				await process_frame
				var now:=Time.get_ticks_usec()
				times.append(float(now-last)/1000.0)
				last=now
				draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				prims+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			times.sort()
			var n:=times.size()
			var row:={"zoom":zoom,"phase":phase,"frames":n,"fps":float(n)*1000000.0/float(last-start),"p95_ms":times[clampi(ceili(float(n)*0.95)-1,0,n-1)],"draws":draws/float(n),"primitives":prims/float(n)}
			records.append(row)
			print("TAMU_GRASS_OVERDRAW_STAGE ",JSON.stringify(row))
		var original: PackedByteArray=images["baseline"]
		for phase: String in ["discard","discard-repeat","baseline-end"]:
			var pixels: PackedByteArray=images[phase]
			var total:=0
			var changed:=0
			for i: int in range(original.size()):
				var diff:=absi(int(original[i])-int(pixels[i]))
				total+=diff
				if diff>8: changed+=1
			print("TAMU_GRASS_OVERDRAW_PAIR ",JSON.stringify({"zoom":zoom,"phase":phase,"mean_abs":float(total)/float(original.size()),"channels_gt8":float(changed)/float(original.size())}))
	for entry: Dictionary in entries:
		entry["mesh"].surface_set_material(0,entry["original"])
	game.camera.size=old_zoom
	Engine.max_fps=old_max
	DisplayServer.window_set_vsync_mode(old_vsync)
	game.set_process(true)
	var file:=FileAccess.open("res://voxel-captures/grass-overdraw-report.json",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"instances":instances,"candidate":"discard-only","stages":records,"default_changed":false},"  "))
	file.close()
	print("TAMU_GRASS_OVERDRAW_AB_OK")
	return true

func capture_terrain_hash_pairs(game: Node3D) -> bool:
	var pages: Array=[game.world]
	for target: Variant in game.stream_pages.values():
		if is_instance_valid(target) and not pages.has(target): pages.append(target)
	var entries: Array[Dictionary]=[]
	var candidate: Shader=load("res://voxel3d/tests/terrain_hash_vector.gdshader") as Shader
	var baseline: Shader=preload("res://voxel3d/terrain.gdshader")
	if candidate==null:
		push_error("CAPTURE_FAILED terrain hash shader"); return false
	for target: Variant in pages:
		var mat: ShaderMaterial=target.grass_material
		if mat==null or mat.shader!=baseline: continue
		var values: Dictionary={}
		for parameter: String in ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail","terrain_v4","diagnostic_simple","grass_detail_strength","grass_tile_metres"]:
			values[parameter]=mat.get_shader_parameter(parameter)
		entries.append({"material":mat,"values":values})
	if entries.is_empty():
		push_error("CAPTURE_FAILED terrain hash missing scene"); return false
	print("TAMU_TERRAIN_HASH pages=",entries.size())
	var old_zoom: float=game.camera.size
	var old_max:=Engine.max_fps
	var old_vsync:=DisplayServer.window_get_vsync_mode()
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game.set_process(false)
	var records: Array=[]
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		var images: Dictionary={}
		for phase: String in ["baseline","vector","vector-repeat","baseline-end"]:
			var candidate_active:=phase.begins_with("vector")
			for entry: Dictionary in entries:
				var mat: ShaderMaterial=entry["material"]
				mat.shader=candidate if candidate_active else baseline
				for parameter: String in entry["values"]:
					var value: Variant=entry["values"][parameter]
					if value!=null:
						mat.set_shader_parameter(parameter,value)
						if mat.get_shader_parameter(parameter)!=value:
							push_error("CAPTURE_FAILED terrain hash uniform parity"); return false
				if mat.shader!=(candidate if candidate_active else baseline):
					push_error("CAPTURE_FAILED terrain hash shader switch"); return false
			for frame: int in range(12): await RenderingServer.frame_post_draw
			var img:=root.get_texture().get_image()
			var label:=str(int(zoom))+"-"+phase
			if img==null or img.is_empty() or img.save_png("res://voxel-captures/terrain-hash-"+label+".png")!=OK:
				push_error("CAPTURE_FAILED terrain hash image"); return false
			img.convert(Image.FORMAT_RGB8)
			images[phase]=img.get_data()
			var times: Array[float]=[]
			var draws:=0.0
			var prims:=0.0
			var start:=Time.get_ticks_usec()
			var last:=start
			while Time.get_ticks_usec()-start<3500000:
				await process_frame
				var now:=Time.get_ticks_usec()
				times.append(float(now-last)/1000.0)
				last=now
				draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				prims+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			times.sort()
			var n:=times.size()
			var row:={"zoom":zoom,"phase":phase,"frames":n,"fps":float(n)*1000000.0/float(last-start),"p95_ms":times[clampi(ceili(float(n)*0.95)-1,0,n-1)],"draws":draws/float(n),"primitives":prims/float(n)}
			records.append(row)
			print("TAMU_TERRAIN_HASH_STAGE ",JSON.stringify(row))
		var original: PackedByteArray=images["baseline"]
		for phase: String in ["vector","vector-repeat","baseline-end"]:
			var pixels: PackedByteArray=images[phase]
			var total:=0
			var changed:=0
			for i: int in range(original.size()):
				var diff:=absi(int(original[i])-int(pixels[i]))
				total+=diff
				if diff>8: changed+=1
			print("TAMU_TERRAIN_HASH_PAIR ",JSON.stringify({"zoom":zoom,"phase":phase,"mean_abs":float(total)/float(original.size()),"channels_gt8":float(changed)/float(original.size())}))
	for entry: Dictionary in entries:
		var mat: ShaderMaterial=entry["material"]
		mat.shader=baseline
		for parameter: String in entry["values"]:
			var value: Variant=entry["values"][parameter]
			if value!=null: mat.set_shader_parameter(parameter,value)
	game.camera.size=old_zoom
	Engine.max_fps=old_max
	DisplayServer.window_set_vsync_mode(old_vsync)
	game.set_process(true)
	var file:=FileAccess.open("res://voxel-captures/terrain-hash-report.json",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"pages":entries.size(),"candidate":"four-corner-vector-hash","stages":records,"default_changed":false},"  "))
	file.close()
	print("TAMU_TERRAIN_HASH_AB_OK")
	return true
