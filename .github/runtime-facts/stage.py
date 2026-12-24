from pathlib import Path
import runpy
runpy.run_path(".github/performance/stage_history.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
p=Path("voxel3d/game.gd")
s=p.read_text()
# Reuse existing fine-grained probe boundaries without running the opt-in
# probe's quality-changing mode sequence or recording duplicate frames.
s=s.replace("perf_probe.begin()","Time.get_ticks_usec()")
s=s.replace("perf_probe.end(","history_add(")
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,"var ecology: Dictionary={}","var ecology: Dictionary={}\nvar ci_fast_height:=false")
s=once(s,"seed_value = seed_number","seed_value = seed_number\n\tci_fast_height=OS.get_environment(\"HISTORY_MODE\")==\"fast_height\"")
s=once(s,"return sample_height(generator,heights,p)","""if ci_fast_height and not generator.legacy and heights.is_empty() and S.valid_voxel(p):
		return clampi(int(generator.base_levels[generator.index_of(p)]),1,generator.height_limit())
	return sample_height(generator,heights,p)""")
p.write_text(s)

# Reuse exact immutable facts in live geometry queries, not just spawn setup.
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,"var ci_fast_height:=false","var ci_fast_height:=false\nvar ci_runtime_facts:=false")
s=once(s,'ci_fast_height=OS.get_environment("HISTORY_MODE") in ["runtime_facts","fast_height"]','ci_fast_height=OS.get_environment("HISTORY_MODE") in ["runtime_facts","fast_height"]\n\tci_runtime_facts=OS.get_environment("HISTORY_MODE")=="runtime_facts"')
s=once(s,"\t# All terrain blocks are opaque cubes.","""	if ci_runtime_facts and not cave and not generator.legacy and heights.is_empty() and ecology_flat_facts.is_empty():
		var facts:=prepare_ecology_facts(generator)
		ecology_flat_facts=facts["flat"]
		ecology_dry_facts=facts["dry"]
	# All terrain blocks are opaque cubes.""")
for name,arr in [("flat_patch","ecology_flat_facts"),("dry","ecology_dry_facts")]:
    needle=f"func {name}(p: Vector2i) -> bool:"
    s=once(s,needle,needle+f"""
	if ci_runtime_facts and ecology_facts_valid(p): return bool({arr}[ecology_fact_index(p)])""")
p.write_text(s)
p=Path("voxel3d/mob_runtime.gd")
s=p.read_text()
s=once(s,"func simulate(dt: float,at: Vector3,health: float) -> float:","var ci_species_usec: Dictionary={}\nvar ci_species_calls: Dictionary={}\nfunc simulate(dt: float,at: Vector3,health: float) -> float:")
s=once(s,'remaining=maxf(0.0,remaining-float(tick.call(dt,at,remaining,threats,defend)))','''var started_tick:=Time.get_ticks_usec()
		remaining=maxf(0.0,remaining-float(tick.call(dt,at,remaining,threats,defend)))
		var key_tick:=str(source["species"]) if not str(source["species"]).is_empty() else str(source["category"])
		ci_species_usec[key_tick]=int(ci_species_usec.get(key_tick,0))+Time.get_ticks_usec()-started_tick
		ci_species_calls[key_tick]=int(ci_species_calls.get(key_tick,0))+1''')
p.write_text(s)
