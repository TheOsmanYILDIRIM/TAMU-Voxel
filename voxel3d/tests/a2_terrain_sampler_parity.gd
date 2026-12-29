extends SceneTree
# Isolated A2 fixture; requires native Voxel Tools only for the original oracle.
const S = preload("res://voxel3d/scale.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const Reference = preload("res://voxel3d/terrain.gd")
const Sampler = preload("res://voxel3d/a2_terrain_sampler.gd")
var failures: int = 0
var checked: int = 0
var raw_checked: int = 0
var max_raw_error_m: float = 0.0
var max_smooth_delta_m: float = 0.0
var smooth_sum_m: float = 0.0
var smooth_count: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checked+=1
	if not ok:
		failures+=1
		if failures<=20: push_error("A2 parity: "+label)

# Independent raw oracle: use the original globally aligned lattice, then
# the same shared Rules math. No reference sampler data is used for raw values.
func raw_oracle(rules: Rules, p: Vector2i, origin: Vector2i) -> Vector2:
	var g := p+origin
	var anchor := Vector2i(floori(float(g.x)/2.0)*2,floori(float(g.y)/2.0)*2)
	var tx := (float(posmod(g.x,2))+0.5)*0.5
	var tz := (float(posmod(g.y,2))+0.5)*0.5
	# Evaluate coordinate products identically to production (avoid Vector2 float rounding).
	var a: Vector4 = rules.raw(anchor.x*S.VOXEL_M,anchor.y*S.VOXEL_M)
	var b: Vector4 = rules.raw((anchor.x+2)*S.VOXEL_M,anchor.y*S.VOXEL_M)
	var c: Vector4 = rules.raw(anchor.x*S.VOXEL_M,(anchor.y+2)*S.VOXEL_M)
	var d: Vector4 = rules.raw((anchor.x+2)*S.VOXEL_M,(anchor.y+2)*S.VOXEL_M)
	var raw := a.lerp(b,tx).lerp(c.lerp(d,tx),tz)
	var mx := (float(g.x)+0.5)*S.VOXEL_M
	var mz := (float(g.y)+0.5)*S.VOXEL_M
	var f: Vector3 = rules.water_at(mx,mz,raw.x)
	var clearing := 1.0-smoothstep(5.0,9.0,Vector2(mx,mz).length())
	f.x=lerpf(f.x,1.2,clearing)
	if clearing>0.99: f.y=-1000000.0
	return Vector2(f.x+Rules.DATUM,Sampler.RAW_NO_FLUID if f.y< -1000.0 else f.y+Rules.DATUM)

func page(seed_number: int, cave: bool, legacy: bool, sector: Vector2i) -> void:
	var old := Reference.new()
	var candidate := Sampler.new()
	old.configure(seed_number,cave,{},legacy,sector)
	candidate.configure(seed_number,cave,{},legacy,sector)
	check(old.base_levels==candidate.base_levels,"base levels")
	check(old.land_types==candidate.land_types,"land types")
	check(old.roof_levels==candidate.roof_levels,"roof levels")
	check(old.rock_types==candidate.rock_types,"rock types")
	check(old.fluid_levels==candidate.fluid_levels,"fluid levels")
	check(old.river_centers==candidate.river_centers,"river centers")
	check(old.river_widths==candidate.river_widths,"river widths")
	check(old.voxel_origin==candidate.voxel_origin,"origin")
	check(old.height_limit()==candidate.height_limit(),"height limit")
	if not cave and not legacy:
		var rules := Rules.new(posmod(seed_number-20261205+1337,65521))
		rules.prepare_water(Rect2(Vector2(candidate.voxel_origin-Vector2i(S.VOXEL_HALF,S.VOXEL_HALF))*S.VOXEL_M,Vector2.ONE*S.SECTOR_VOXELS*S.VOXEL_M).grow(1.0))
		for z: int in [-160,-159,-121,-40,-1,0,1,39,159]:
			for x: int in [-160,-159,-121,-40,-1,0,1,39,159]:
				var p := Vector2i(x,z)
				var expected := raw_oracle(rules,p,candidate.voxel_origin)
				var error := absf(candidate.raw_height_m(p)-expected.x)
				max_raw_error_m=maxf(max_raw_error_m,error)
				check(error<=0.00002,"raw height "+str(p))
				check(absf(candidate.raw_water_m(p)-expected.y)<=0.00002,"raw water "+str(p))
				raw_checked+=2
	if legacy and not cave:
		for z: int in [-160,-1,0,159]:
			for x: int in [-160,-1,0,159]:
				var p := Vector2i(x,z)
				var mx := (float(x)+0.5)*S.VOXEL_M
				var mz := (float(z)+0.5)*S.VOXEL_M
				var h := old.hills.get_noise_2d(mx,mz)
				var ridge := old.ridges.get_noise_2d(mx,mz)
				var land := clampf(10.0+h*5.0+(ridge-0.4)*2.0,7.0,14.0)
				var clearing := maxf(absf(mx+0.45)*0.86,absf(mz-0.25))
				land=lerpf(10.0,land,smoothstep(3.5,7.5,clearing))
				var d := absf(mx-old.river_centers[z+S.VOXEL_HALF])-old.river_widths[z+S.VOXEL_HALF]
				var bed := 3.5+0.45*sin(mz*0.37+old.river_phase)
				var expected := lerpf(bed,land,smoothstep(-0.12,1.7,d))*S.VOXEL_M
				var error := absf(candidate.raw_height_m(p)-expected)
				max_raw_error_m=maxf(max_raw_error_m,error)
				check(error<=0.00002,"legacy raw height")
				check(candidate.raw_water_m(p)==Sampler.RAW_NO_FLUID,"legacy raw water undefined")
				raw_checked+=2
	if cave:
		check(is_nan(candidate.raw_height_m(Vector2i.ZERO)) and is_nan(candidate.raw_water_m(Vector2i.ZERO)),"cave is not a raw heightfield")
	if not legacy:
		check(candidate.global_cell(Vector2i(159,0))+Vector2i.RIGHT==(sector+Vector2i.RIGHT)*S.SECTOR_VOXELS+Vector2i(-160,0),"adjacent sector x address")
		check(candidate.global_cell(Vector2i(0,159))+Vector2i.DOWN==(sector+Vector2i.DOWN)*S.SECTOR_VOXELS+Vector2i(0,-160),"adjacent sector z address")
	for delta: Dictionary in [{},{"0:0":1,"-2:3":-1,"-40:-40":-500,"39:39":500}]:
		old.edits=delta.duplicate(true)
		candidate.edits=delta.duplicate(true)
		for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
			for x: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
				var p := Vector2i(x,z)
				var h := old.height_at(p)
				check(h==candidate.height_at(p),"edited height")
				check(old.surface_type(p,h)==candidate.surface_type(p,h),"surface")
				check(old.fluid_at(p,h)==candidate.fluid_at(p,h),"fluid")
				check(old.cave_clearance(p)==candidate.cave_clearance(p),"clearance")
				for y: int in [0,maxi(0,h-4),h-1,h]:
					check(old.type_at(p,y,h)==candidate.type_at(p,y,h),"strata")
				if cave:
					for y: int in [0,h,34,35,64]:
						check(old.full_cave_type(p,y)==candidate.full_cave_type(p,y),"full cave")
				else:
					var diff := absf(candidate.smooth_height_m(p)-h*S.VOXEL_M)
					max_smooth_delta_m=maxf(max_smooth_delta_m,diff)
					smooth_sum_m+=diff
					smooth_count+=1
	for p: Vector2i in [Vector2i(-160,-160),Vector2i(159,159),Vector2i(160,0),Vector2i(-161,0)]:
		check(candidate.local_cell(candidate.global_cell(p))==p,"global/local round trip")
		if not candidate.inside(p):
			check(candidate.height_at(p)==0 and candidate.fluid_at(p,0)==Rules.NO_FLUID and is_nan(candidate.raw_height_m(p)),"outside page")
	print("TAMU_A2_PAGE ",seed_number," cave=",cave," legacy=",legacy," sector=",sector," ms=",candidate.generation_ms)

func run() -> void:
	for sector: Vector2i in [Vector2i(-1,0),Vector2i.ZERO,Vector2i(1,0)]:
		page(20261205,false,false,sector)
	page(20261206,false,false,Vector2i(0,-1))
	page(20261205,true,false,Vector2i(-1,0))
	page(20261206,true,false,Vector2i.ZERO)
	page(20261205,false,true,Vector2i(1,0))
	page(20261205,true,true,Vector2i.ZERO)
	print("TAMU_A2_SAMPLER_PARITY ",JSON.stringify({"checked":checked,"raw_checked":raw_checked,"failures":failures,"max_raw_error_m":max_raw_error_m,"max_smooth_delta_m":max_smooth_delta_m,"mean_smooth_delta_m":smooth_sum_m/maxi(1,smooth_count),"smooth_count":smooth_count}))
	quit(0 if failures==0 and raw_checked==680 and smooth_count==1024000 else 1)
