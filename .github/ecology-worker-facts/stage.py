from pathlib import Path
import runpy
runpy.run_path(".github/ecology-setup/stage.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,'diag_cache=OS.get_environment("HISTORY_MODE")=="cached_setup"','diag_cache=OS.get_environment("HISTORY_MODE") in ["cached_setup","worker_facts"]')
s=once(s,"var diag_ecology:=false","""var diag_facts_flat:=PackedByteArray()
var diag_facts_dry:=PackedByteArray()
var diag_facts_worker_us:=0
var diag_ecology:=false""")
s=once(s,'if prepared.has("generator"): generator=prepared["generator"]','''if prepared.has("diag_facts"):
		diag_facts_flat=prepared["diag_facts"]["flat"]
		diag_facts_dry=prepared["diag_facts"]["dry"]
		diag_facts_worker_us=prepared["diag_facts"]["worker_us"]
	if prepared.has("generator"): generator=prepared["generator"]''')
s=once(s,'return {"generator":gen,"water":water_data(gen,delta)}','''var result: Dictionary={"generator":gen,"water":water_data(gen,delta)}
	if OS.get_environment("HISTORY_MODE")=="worker_facts" and not is_cave and delta.is_empty():
		result["diag_facts"]=diag_prepare_facts(gen)
	return result

# Worker owns these arrays. No Nodes, occupancy, mutable scene state or RNG.
# Valid nav cells are exactly aligned 4x4 columns inside this sector.
static func diag_prepare_facts(gen: Generator) -> Dictionary:
	var began:=Time.get_ticks_usec()
	var flat:=PackedByteArray(); var dry:=PackedByteArray()
	flat.resize(S.SECTOR_WIDTH*S.SECTOR_WIDTH); dry.resize(flat.size())
	var limit:=gen.height_limit()
	var base:=gen.base_levels
	for z: int in range(S.SECTOR_WIDTH):
		for x: int in range(S.SECTOR_WIDTH):
			var i:=z*S.SECTOR_WIDTH+x
			var v:=Vector2i(x*S.NAV_VOXELS,z*S.NAV_VOXELS)
			var sample:=v+Vector2i(S.NAV_VOXELS/2,S.NAV_VOXELS/2)
			var h:=clampi(int(base[sample.y*S.SECTOR_VOXELS+sample.x]),1,limit)
			var ok:=true
			for dz: int in range(S.NAV_VOXELS):
				for dx: int in range(S.NAV_VOXELS):
					if clampi(int(base[(v.y+dz)*S.SECTOR_VOXELS+v.x+dx]),1,limit)!=h:
						ok=false; break
				if not ok: break
			flat[i]=int(ok)
			dry[i]=int(gen.fluid_at(sample-Vector2i(S.VOXEL_HALF,S.VOXEL_HALF),h)==Rules.NO_FLUID)
	return {"flat":flat,"dry":dry,"worker_us":Time.get_ticks_usec()-began}

func diag_fact_index(p: Vector2i) -> int:
	return (p.y+S.NAV_HALF)*S.SECTOR_WIDTH+p.x+S.NAV_HALF

func diag_facts_valid(p: Vector2i) -> bool:
	return not cave and not generator.legacy and heights.is_empty() and S.valid_nav(p) and diag_facts_flat.size()==S.SECTOR_WIDTH*S.SECTOR_WIDTH and diag_facts_dry.size()==diag_facts_flat.size()''')
# No change for invalid cells, cave, legacy, edited pages, or missing tables.
# Only use in the existing synchronous setup; no scene mutation across awaits.
for name,arr in [("flat_patch","diag_facts_flat"),("dry","diag_facts_dry")]:
    needle=f"\tif not diag_ecology: return diag_original_{name}(p)"
    s=once(s,needle,needle+f"""
	if diag_facts_valid(p):
		var began_fact:=Time.get_ticks_usec()
		var fact:=bool({arr}[diag_fact_index(p)])
		diag_add("{name}:worker_fact",Time.get_ticks_usec()-began_fact)
		return fact""")
p.write_text(s)
p=Path("voxel3d/game.gd")
s=p.read_text()
s=once(s,"func _history_update_window_membership() -> void:","func _history_update_window_membership() -> void:\n\tif OS.get_environment(\"ECOLOGY_FIXED_FACTS\")==\"1\": return")
s=once(s,'metrics["sector"]=str(target.sector)','metrics["sector"]=str(target.sector)\n\tmetrics["worker_facts_us"]=target.diag_facts_worker_us')
p.write_text(s)
