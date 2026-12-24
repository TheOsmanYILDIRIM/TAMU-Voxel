extends SceneTree
const World=preload("res://voxel3d/world.gd")
const S=preload("res://voxel3d/scale.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var checked:=0
	var failures:=0
	for sector: Vector2i in [Vector2i.ZERO,Vector2i(-1,0),Vector2i(0,-1)]:
		var w:=World.new()
		var prepared:=World.prepare_sector(20261205,false,{},sector)
		root.add_child(w); w.setup(20261205,false,{},false,sector,prepared,true)
		w.ci_runtime_facts=true
		w.ci_fast_height=true
		for edits: Dictionary in [{},{"0:0":1,"-2:3":-1}]:
			w.heights=edits.duplicate()
			w.height_cache.clear()
			for z: int in range(-S.NAV_HALF,S.NAV_HALF):
				for x: int in range(-S.NAV_HALF,S.NAV_HALF):
					var p:=Vector2i(x,z)
					if w.flat_patch(p)!=w.uncached_flat_patch(p): failures+=1
					if w.dry(p)!=w.uncached_dry(p): failures+=1
					checked+=2
		w.queue_free()
		await process_frame
	print("TAMU_RUNTIME_FACTS_PARITY checked=",checked," failures=",failures)
	quit(0 if failures==0 and checked==76800 else 1)
