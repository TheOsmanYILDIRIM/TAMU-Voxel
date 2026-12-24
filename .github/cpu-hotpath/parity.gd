extends SceneTree
const World=preload("res://voxel3d/world.gd")
const S=preload("res://voxel3d/scale.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var checked:=0
	var failures:=0
	for cave: bool in [false,true]:
		for edits: Dictionary in [{},{"0:0":1,"-2:3":-1}]:
			var w:=World.new()
			var prepared:=World.prepare_sector(20261205,cave,edits,Vector2i(-1,0))
			root.add_child(w); w.setup(20261205,cave,edits,false,Vector2i(-1,0),prepared,true)
			w.ci_fast_height=true
			for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
				for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
					var p:=Vector2i(x,z)
					var h:=World.sample_height(w.generator,w.heights,p)
					if w.voxel_height(p)!=h: failures+=1
					if w.fluid_level(p)!=w.generator.fluid_at(p,h): failures+=1
					checked+=2
			w.queue_free()
			await process_frame
	print("TAMU_HOTPATH_PARITY checked=",checked," failures=",failures)
	quit(0 if failures==0 and checked==819200 else 1)
