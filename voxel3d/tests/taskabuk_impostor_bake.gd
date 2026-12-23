extends SceneTree
const Visual = preload("res://voxel3d/taskabuk.gd")
const Imp = preload("res://voxel3d/taskabuk_impostor.gd")
func _initialize() -> void:
	call_deferred("run")

func fail(message: String) -> void:
	push_error("FAIL: C03 impostor bake "+message)
	quit(1)

func run() -> void:
	if DisplayServer.get_name()=="headless" or not Visual.load_source():
		fail("requires real renderer and approved native source")
		return
	Engine.max_fps=0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://voxel3d/baked"))
	var vp := SubViewport.new()
	vp.own_world_3d=true
	vp.transparent_bg=true
	vp.size=Vector2i(Imp.TILE,Imp.TILE)
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(0,0,0,0)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	stage.add_child(sun)
	var cam := Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=Imp.SPAN
	stage.add_child(cam)
	cam.position=Imp.CENTER+Imp.VIEW_OFFSET
	cam.look_at(Imp.CENTER)
	cam.current=true
	var actor: Visual=Visual.new()
	actor.impostor_mode=0
	stage.add_child(actor)
	var total := 0
	var bytes := 0
	for key: String in Imp.COUNTS:
		var count := int(Imp.COUNTS[key])
		var meta: Dictionary=Visual.data["clips"][key]
		var atlas := Image.create_empty(Imp.DIRECTIONS*Imp.TILE,count*Imp.TILE,false,Image.FORMAT_RGBA8)
		atlas.fill(Color(0,0,0,0))
		for frame: int in range(count):
			var t := float(meta["duration"])*float(frame)/float(count if bool(meta["loop"]) else count-1)
			for direction: int in range(Imp.DIRECTIONS):
				actor.rotation.y=TAU*float(direction)/float(Imp.DIRECTIONS)
				actor.seek(key,t)
				await process_frame
				await RenderingServer.frame_post_draw
				var img := vp.get_texture().get_image()
				if img==null or img.is_empty():
					fail("empty render")
					return
				img.convert(Image.FORMAT_RGBA8)
				var bounds := img.get_used_rect()
				if bounds.size.x<8 or bounds.size.y<8 or bounds.position.x<1 or bounds.position.y<1 or bounds.end.x>=Imp.TILE or bounds.end.y>=Imp.TILE:
					fail("clipped or empty %s %d %d %s" % [key,frame,direction,bounds])
					return
				atlas.blit_rect(img,Rect2i(0,0,Imp.TILE,Imp.TILE),Vector2i(direction*Imp.TILE,frame*Imp.TILE))
				total+=1
		# Portable Basis Universal transcodes for the actual GPU; raw ETC2 ImageTexture
		# roundtrip produced corrupted pixels on desktop Compatibility.
		var tex := PortableCompressedTexture2D.new()
		tex.set_keep_compressed_buffer(true)
		tex.create_from_image(atlas,PortableCompressedTexture2D.COMPRESSION_MODE_BASIS_UNIVERSAL)
		bytes+=atlas.get_width()*atlas.get_height() # RGBA block-compressed target budget
		if tex.get_width()!=atlas.get_width() or tex.get_height()!=atlas.get_height() or ResourceSaver.save(tex,Imp.PREFIX+key+".res",ResourceSaver.FLAG_COMPRESS)!=OK:
			fail("save "+key)
			return
		print("C03_ATLAS ",key," ",tex.get_width(),"x",tex.get_height())
	if total!=1856 or bytes>32*1024*1024:
		fail("frame or memory budget %d %d" % [total,bytes])
		return
	print("C03_IMPOSTOR_BAKE_OK frames=",total," block_target_bytes=",bytes)
	quit()
