from pathlib import Path
import runpy
runpy.run_path(".github/terrain-isolation/stage.py")
p=Path("voxel3d/game.gd")
s=p.read_text()
def replace(a,b):
    global s
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    s=s.replace(a,b,1)
replace('return OS.get_environment("HISTORY_MODE") in ["terrain_plants","terrain_only"]','return true')
replace("func setup_mob_runtime() -> void:\n\tif terrain_isolated(): return","""func setup_mob_runtime() -> void:
	if terrain_isolated():
		if OS.get_environment("HISTORY_MODE")=="empty_runtime":
			mob_runtime=MobRuntime.new()
			mob_runtime.windowed=true
		return""")
# Keep the empty scheduler empty: no actual lifecycle births or migration.
replace('if mob_runtime!=null and not legacy_generation:\n\t\tif mob_runtime.life_day','if mob_runtime!=null and not legacy_generation and OS.get_environment("HISTORY_MODE")!="empty_runtime":\n\t\tif mob_runtime.life_day')
# Preserve real locomotion, streaming, clock and lighting; isolate periodic
# player/UI bookkeeping rather than falsely labelling that as mob AI.
replace("\tneeds.tick(delta)\n\tif needs.hunger<=0 or needs.thirst<=0:",'\tif OS.get_environment("HISTORY_MODE")!="no_housekeeping": needs.tick(delta)\n\tif needs.hunger<=0 or needs.thirst<=0:')
replace("\tcrafting.tick(delta)\n\tif hp<=0:",'\tif OS.get_environment("HISTORY_MODE")!="no_housekeeping": crafting.tick(delta)\n\tif hp<=0:')
replace("\t\trefresh()\n\n# Consume time",'\t\tif OS.get_environment("HISTORY_MODE")!="no_housekeeping": refresh()\n\n# Consume time')
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
replace('if OS.get_environment("HISTORY_MODE")=="terrain_only": return','if true: return')
replace("extends Node3D\n","extends Node3D\nvar diag_nav_pumps := 0\nvar diag_nav_builds := 0\n")
replace("func pump_navigation(dispatch: bool=true) -> void:","func pump_navigation(dispatch: bool=true) -> void:\n\tdiag_nav_pumps+=1")
replace("if index_available and nav_index_job==null and nav_index_attempted!=nav_revision:",'if OS.get_environment("HISTORY_MODE")!="no_nav_warm" and index_available and nav_index_job==null and nav_index_attempted!=nav_revision:')
replace("\t\t\tnav_index_job=job","\t\t\tnav_index_job=job\n\t\t\tdiag_nav_builds+=1")
replace('grass_material.set_shader_parameter("diagnostic_simple",false)','grass_material.set_shader_parameter("diagnostic_simple",OS.get_environment("HISTORY_MODE")=="simple_shader")')
replace("terrain.generate_collisions = true",'terrain.generate_collisions = OS.get_environment("HISTORY_MODE")!="no_collision"')
replace("collision_viewer.requires_collisions=true",'collision_viewer.requires_collisions=OS.get_environment("HISTORY_MODE")!="no_collision"')
replace("add_child(terrain)\n\ttool =",'add_child(terrain)\n\tterrain.visible=OS.get_environment("HISTORY_MODE")!="no_terrain_draw"\n\ttool =')
replace("add_child(water)\n\t\tif prepared.has",'add_child(water)\n\t\twater.visible=OS.get_environment("HISTORY_MODE")!="no_water"\n\t\tif prepared.has')
p.write_text(s)
