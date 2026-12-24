from pathlib import Path
import runpy,re
runpy.run_path(".github/performance/stage_history.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
p=Path("voxel3d/game.gd")
s=p.read_text()
s=once(s,"extends Node3D\n","""extends Node3D
var ecology_diag_totals: Dictionary={}
var ecology_diag_records: Array=[]
""")
sig="func build_page_ecology(target: World,page_record: Dictionary,anchor: Vector2i,dormant: Dictionary,saved: Variant) -> void:"
s=once(s,sig,sig+"""
	var ecology_diag_start:=Time.get_ticks_usec()
	target.diag_ecology_begin()
	diag_build_page_ecology(target,page_record,anchor,dormant,saved)
	var metrics: Dictionary=target.diag_ecology_end()
	metrics["sector"]=str(target.sector)
	metrics["elapsed_us"]=Time.get_ticks_usec()-ecology_diag_start
	metrics["actors"]=target.ecology["runtime"].records.size()
	# Keep exact spawn IDs/cells for comparison in fixed-sector probe.
	var positions: Dictionary={}
	for id: Variant in target.ecology["runtime"].records:
		var a: Dictionary=target.ecology["runtime"].records[id]
		if is_instance_valid(a.get("body")): positions[str(id)]=str(a["body"].get_meta("cell",Vector2i.ZERO))
	metrics["positions"]=positions
	ecology_diag_records.append(metrics)
	for key: Variant in metrics:
		if metrics[key] is int or metrics[key] is float:
			ecology_diag_totals[key]=int(ecology_diag_totals.get(key,0))+int(metrics[key])
func diag_build_page_ecology(target: World,page_record: Dictionary,anchor: Vector2i,dormant: Dictionary,saved: Variant) -> void:""")
s=once(s,'provider.setup(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)','''target.diag_provider=str(species)
			provider.setup(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)
			target.diag_add("provider:"+str(species),Time.get_ticks_usec()-provider_start)
			target.diag_provider=""''')
s=once(s,'var hunter := Hunting.new()\n\thunter.name="Hunting"; target.add_child(hunter)','var diag_hunter_start:=Time.get_ticks_usec()\n\ttarget.diag_provider="hunter"\n\tvar hunter := Hunting.new()\n\thunter.name="Hunting"; target.add_child(hunter)')
s=once(s,'var runtime := MobRuntime.new()\n\truntime.windowed=true','target.diag_add("hunter_total",Time.get_ticks_usec()-diag_hunter_start)\n\ttarget.diag_provider=""\n\tvar diag_runtime_start:=Time.get_ticks_usec()\n\tvar runtime := MobRuntime.new()\n\truntime.windowed=true')
s=once(s,'runtime.begin_step(0.0,target.to_local(player.global_position))','runtime.begin_step(0.0,target.to_local(player.global_position))\n\ttarget.diag_add("runtime_register",Time.get_ticks_usec()-diag_runtime_start)')
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,"extends Node3D\n","""extends Node3D
var diag_ecology:=false
var diag_cache:=false
var diag_provider: String=""
var diag_metrics: Dictionary={}
var diag_flat: Dictionary={}
var diag_dry: Dictionary={}
var diag_site: Dictionary={}
func diag_ecology_begin() -> void:
	diag_ecology=true
	diag_cache=OS.get_environment("HISTORY_MODE")=="cached_setup"
	diag_metrics={}
	diag_flat.clear(); diag_dry.clear(); diag_site.clear()
func diag_ecology_end() -> Dictionary:
	diag_ecology=false
	diag_flat.clear(); diag_dry.clear(); diag_site.clear()
	return diag_metrics.duplicate()
func diag_add(key: String,cost: int) -> void:
	if not diag_ecology: return
	diag_metrics[key]=int(diag_metrics.get(key,0))+cost
	diag_metrics[key+":calls"]=int(diag_metrics.get(key+":calls",0))+1
""")
# Only terrain-only facts; world is synchronous here, so topology and edits
# cannot change mid-call except object creation. Do not cache occupied/site
# across spawn operations: terrain_site cache is reset on every provider spawn.
for name,cache in [("flat_patch","diag_flat"),("dry","diag_dry")]:
    signature=f"func {name}(p: Vector2i) -> bool:"
    s=once(s,signature,f"""func {name}(p: Vector2i) -> bool:
	if not diag_ecology: return diag_original_{name}(p)
	var began:=Time.get_ticks_usec()
	if diag_cache and {cache}.has(p):
		diag_add("{name}:hit",Time.get_ticks_usec()-began)
		return bool({cache}[p])
	var ok:=diag_original_{name}(p)
	if diag_cache: {cache}[p]=ok
	diag_add("{name}:miss",Time.get_ticks_usec()-began)
	return ok
func diag_original_{name}(p: Vector2i) -> bool:""")
p.write_text(s)
p=Path("voxel3d/mob_runtime.gd")
s=p.read_text()
sig="static func terrain_site(world: Node,p: Vector2i,species: String,runtime: RefCounted=null) -> bool:"
s=once(s,sig,sig+"""
	if not world.diag_ecology: return diag_original_terrain_site(world,p,species,runtime)
	var began:=Time.get_ticks_usec()
	var ok:=diag_original_terrain_site(world,p,species,runtime)
	world.diag_add("terrain_site:"+species,Time.get_ticks_usec()-began)
	return ok
static func diag_original_terrain_site(world: Node,p: Vector2i,species: String,runtime: RefCounted=null) -> bool:""")
p.write_text(s)
# Cache the exact full Kabuk site predicate only during its initial slot
# search, where objects, animals, player cell and reservations are unchanged.
p=Path("voxel3d/kabuk_sirti_population.gd")
s=p.read_text()
s=once(s,"var group_index := 0","var group_index := 0\nvar diag_site_cache: Dictionary={}\nvar diag_search_active:=false")
s=once(s,"var best := Vector2i(999,999); var best_score := -INF","diag_site_cache.clear()\n\tdiag_search_active=world.diag_ecology and world.diag_cache\n\tvar best := Vector2i(999,999); var best_score := -INF")
s=once(s,"if best==Vector2i(999,999): return","if best==Vector2i(999,999):\n\t\tdiag_search_active=false; diag_site_cache.clear()\n\t\treturn")
s=once(s,"for i: int in range(slots.size()):","diag_search_active=false; diag_site_cache.clear()\n\tfor i: int in range(slots.size()):")
s=once(s,"func site_ok(p: Vector2i,except: String) -> bool:","""func site_ok(p: Vector2i,except: String) -> bool:
	if not diag_search_active: return diag_original_site_ok(p,except)
	var began:=Time.get_ticks_usec()
	if diag_site_cache.has(p):
		world.diag_add("kabuk_site:hit",Time.get_ticks_usec()-began)
		return bool(diag_site_cache[p])
	var ok:=diag_original_site_ok(p,except)
	diag_site_cache[p]=ok
	world.diag_add("kabuk_site:miss",Time.get_ticks_usec()-began)
	return ok
func diag_original_site_ok(p: Vector2i,except: String) -> bool:""")
# Preserve traversal order while skipping interior iterations.
s=once(s,"for x: int in range(-radius,radius+1):\n\t\t\t\tif maxi(absi(x),absi(z))!=radius: continue","for x: int in (range(-radius,radius+1) if absi(z)==radius or not world.diag_cache else [-radius,radius]):\n\t\t\t\tif maxi(absi(x),absi(z))!=radius: continue")
p.write_text(s)
# Measure body creation independently, retaining real constructors.
for name in ["woodland_deer_population","kabuk_sirti_population"]:
    p=Path("voxel3d/"+name+".gd")
    s=p.read_text()
    s=once(s,"func spawn(id: String,p: Vector2i) -> void:","""func spawn(id: String,p: Vector2i) -> void:
	var began:=Time.get_ticks_usec()
	diag_original_spawn(id,p)
	if world!=null: world.diag_add("spawn:"+mob_species(),Time.get_ticks_usec()-began)
func diag_original_spawn(id: String,p: Vector2i) -> void:""")
    p.write_text(s)
