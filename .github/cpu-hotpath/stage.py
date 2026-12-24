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
