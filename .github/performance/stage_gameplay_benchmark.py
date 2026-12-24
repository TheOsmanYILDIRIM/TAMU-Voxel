from pathlib import Path
def replace(path,a,b):
    p=Path(path); s=p.read_text()
    if s.count(a)!=1: raise RuntimeError(f"{path}: expected one match for {a!r}, got {s.count(a)}")
    p.write_text(s.replace(a,b,1))
g="voxel3d/game.gd"
replace(g,'var perf_probe := PerfProbe.new()','var perf_probe := PerfProbe.new()\nvar ci_benchmark_active := false\nvar ci_benchmark_input := Vector2i.ZERO')
replace(g,'\tif input!=Vector2i.ZERO and player_path_token>=0:', '\tif ci_benchmark_active: input=ci_benchmark_input\n\tif input!=Vector2i.ZERO and player_path_token>=0:')
replace(g,'\tsun.rotation_degrees.x = -38.0-daylight*28.0','\tif not (ci_benchmark_active and perf_probe.is_mode("fixed_sun")): sun.rotation_degrees.x = -38.0-daylight*28.0')
replace(g,'\tif is_instance_valid(world):\n\t\tworld.update_tree_light(daylight,sun.basis)\n\tfor target: World in stream_pages.values():\n\t\tif is_instance_valid(target): target.update_tree_light(daylight,sun.basis)', '''\tif ci_benchmark_active and perf_probe.is_mode("fixed_tree_shadow_basis"):
\t\tVoxelTrees.set_lighting(daylight)
\t\tif is_instance_valid(world) and not world.tree_light_initialized: world.update_tree_light(daylight,sun.basis)
\t\tfor target: World in stream_pages.values():
\t\t\tif is_instance_valid(target) and not target.tree_light_initialized: target.update_tree_light(daylight,sun.basis)
\telse:
\t\tif is_instance_valid(world): world.update_tree_light(daylight,sun.basis)
\t\tfor target: World in stream_pages.values():
\t\t\tif is_instance_valid(target): target.update_tree_light(daylight,sun.basis)''')
# Keep real player path requests functioning in the no-mob-nav isolation.
replace(g,'target.pump_navigation(not perf_probe.is_mode("no_nav_dispatch"))','target.pump_navigation()')
p="voxel3d/world.gd"
replace(p,'\t\tif channel!="player" and running_mobs>=MobConfig.MAX_MOB_NAV_WORKERS: continue','\t\tif channel!="player" and (running_mobs>=MobConfig.MAX_MOB_NAV_WORKERS or OS.get_environment("TAMU_BENCH_MODE")=="no_nav_dispatch"): continue')
replace(p,'\tif index_available and nav_index_job==null and nav_index_attempted!=nav_revision:', '\tif index_available and nav_index_job==null and nav_index_attempted!=nav_revision and OS.get_environment("TAMU_BENCH_MODE")!="no_nav_dispatch":')
# Single-mode capture: no automatic transition to a second mode.
p="voxel3d/performance_probe.gd"
replace(p,'if index>=MODES.size(): stop(game,true)','if index>=1: stop(game,true)')
# Prevent export dialog during CI (the report remains in user://).
replace(g,'if was_running and not perf_probe.running: finish_performance_probe()','if was_running and not perf_probe.running and not ci_benchmark_active: finish_performance_probe()')
