extends SceneTree
const Generator=preload("res://voxel3d/terrain.gd")
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var checked:=0
	var failures:=0
	for cave: bool in [false,true]:
		var gen:=Generator.new()
		gen.configure_uncached(20261205,cave,{},Vector2i.ZERO)
		for x: int in [-160,-128,-64,-16,0,16,64,144]:
			for z: int in [-160,-64,-16,0,16,64,144]:
				for y: int in [0,16,32,48]:
					var origin:=Vector3i(x,y,z)
					var a:=VoxelBuffer.new()
					var b:=VoxelBuffer.new()
					a.create(16,16,16); b.create(16,16,16)
					gen.diag_generate_reference(a,origin,0)
					gen.diag_generate_fast(b,origin,0)
					for dz: int in range(16):
						for dx: int in range(16):
							for dy: int in range(16):
								if a.get_voxel(dx,dy,dz,VoxelBuffer.CHANNEL_COLOR)!=b.get_voxel(dx,dy,dz,VoxelBuffer.CHANNEL_COLOR): failures+=1
					checked+=4096
	print("TAMU_NATIVE_PARITY checked=",checked," failures=",failures)
	quit(0 if failures==0 and checked>1000000 else 1)
