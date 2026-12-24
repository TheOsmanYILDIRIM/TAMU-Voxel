extends SceneTree
const Generator=preload("res://voxel3d/terrain.gd")
const World=preload("res://voxel3d/world.gd")
const S=preload("res://voxel3d/scale.gd")
func _initialize() -> void: call_deferred("run")
func reference(gen: Generator,buffer: VoxelBuffer,origin: Vector3i) -> void:
	var size:=buffer.get_size()
	if origin.y>=gen.height_limit() or origin.y+size.y<=0: return
	for z: int in range(size.z):
		for x: int in range(size.x):
			var p:=Vector2i(origin.x+x,origin.z+z)
			if not gen.inside(p): continue
			var h:=gen.height_at(p)
			gen.fill_v4_column(buffer,origin,size,x,z,p,h)
func run() -> void:
	var checked:=0
	var failures:=0
	for cave: bool in [false,true]:
		for edits: Dictionary in [{},{"0:0":1,"-2:3":-1}]:
			var gen:=Generator.new()
			gen.configure_uncached(20261205,cave,edits,Vector2i.ZERO)
			for x: int in [-160,-64,-16,0,16,144]:
				for z: int in [-160,-16,0,16,144]:
					for y: int in [0,16,32,48]:
						var origin:=Vector3i(x,y,z)
						var a:=VoxelBuffer.new(); var b:=VoxelBuffer.new()
						a.create(16,16,16); b.create(16,16,16)
						reference(gen,a,origin)
						gen._generate_block(b,origin,0)
						for dz: int in range(16):
							for dx: int in range(16):
								for dy: int in range(16):
									if a.get_voxel(dx,dy,dz,VoxelBuffer.CHANNEL_COLOR)!=b.get_voxel(dx,dy,dz,VoxelBuffer.CHANNEL_COLOR): failures+=1
						checked+=4096
	var facts_checked:=0
	for sector: Vector2i in [Vector2i(-1,0),Vector2i(0,-1)]:
		var w:=World.new()
		var prepared:=World.prepare_sector(20261205,false,{},sector)
		root.add_child(w); w.setup(20261205,false,{},false,sector,prepared,true)
		w.begin_ecology_setup()
		for z: int in range(-S.NAV_HALF,S.NAV_HALF):
			for x: int in range(-S.NAV_HALF,S.NAV_HALF):
				var p:=Vector2i(x,z)
				if not w.ecology_facts_valid(p): failures+=1
				if w.flat_patch(p)!=w.uncached_flat_patch(p): failures+=1
				if w.dry(p)!=w.uncached_dry(p): failures+=1
				facts_checked+=2
		w.end_ecology_setup()
		if w.ecology_setup_active or not w.ecology_flat_cache.is_empty() or not w.ecology_dry_cache.is_empty(): failures+=1
		w.heights["0:0"]=1
		if w.ecology_facts_valid(Vector2i.ZERO): failures+=1
		w.queue_free()
		await process_frame
	print("TAMU_PRODUCTION_PERF_PARITY checked=",checked," facts=",facts_checked," failures=",failures)
	quit(0 if failures==0 and checked>1000000 and facts_checked==25600 else 1)
