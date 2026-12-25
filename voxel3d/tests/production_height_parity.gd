extends SceneTree
const World=preload("res://voxel3d/world.gd")
const S=preload("res://voxel3d/scale.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var checked:=0
	var failures:=0
	var water_old_us:=0
	var water_new_us:=0
	for cave: bool in [false,true]:
		for edits: Dictionary in [{},{"0:0":1,"-2:3":-1}]:
			var w:=World.new()
			var prepared:=World.prepare_sector(20261205,cave,edits,Vector2i(-1,0))
			var began:=Time.get_ticks_usec()
			var reference:=World.water_data_reference(prepared["generator"],edits)
			water_old_us+=Time.get_ticks_usec()-began
			began=Time.get_ticks_usec()
			var fast:=World.water_data(prepared["generator"],edits)
			water_new_us+=Time.get_ticks_usec()-began
			if fast!=reference or prepared["water"]!=reference:
				failures+=1; push_error("FAIL: water exact vertices/colors/normals/quad parity")
			root.add_child(w); w.setup(20261205,cave,edits,false,Vector2i(-1,0),prepared,true)
			for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
				for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
					var p:=Vector2i(x,z)
					var h:=World.sample_height(w.generator,w.heights,p)
					if w.voxel_height(p)!=h: failures+=1
					if w.fluid_level(p)!=w.generator.fluid_at(p,h): failures+=1
					checked+=2
			w.queue_free()
			await process_frame
	var gen:=World.Generator.new()
	var side:=S.SECTOR_VOXELS
	gen.base_levels.resize(side*side); gen.base_levels.fill(58)
	gen.land_types.resize(side*side); gen.land_types.fill(1)
	gen.fluid_levels.resize(side*side); gen.fluid_levels.fill(World.Rules.NO_FLUID)
	for i: int in range(32):
		gen.base_levels[i]=55+i%8
		gen.land_types[side+i]=23
		gen.fluid_levels[2*side+i]=-64
		gen.fluid_levels[3*side+i]=61
	for cave: bool in [false,true]:
		gen.cave=cave
		var began:=Time.get_ticks_usec()
		var reference:=World.water_data_reference(gen,{})
		water_old_us+=Time.get_ticks_usec()-began
		began=Time.get_ticks_usec()
		var fast:=World.water_data(gen,{})
		water_new_us+=Time.get_ticks_usec()-began
		if fast!=reference or int(fast["wet"])<=0:
			failures+=1; push_error("FAIL: synthetic water shoreline parity")
	print("TAMU_WATER_MESH_PARITY ",JSON.stringify({"failures":failures,"reference_us":water_old_us,"optimized_us":water_new_us}))
	print("TAMU_PRODUCTION_HEIGHT_PARITY checked=",checked," failures=",failures)
	quit(0 if failures==0 and checked==819200 else 1)
