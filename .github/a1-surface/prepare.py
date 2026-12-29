import pathlib, shutil, sys
out=pathlib.Path(sys.argv[1])
out.mkdir(parents=True,exist_ok=True)
(out/"voxel3d").mkdir(exist_ok=True)
root=pathlib.Path(".")
src=root/"voxel3d"
for name in ["scale.gd","character.gd","character_data.gd","o01_action_player.gd","world_rules.gd","world_rules.LICENSE","tamu3d_surface_backend.gd","tamu3d_surface.gdshader","tamu3d_surface_water.gdshader"]+[x+".png" for x in ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]]:
    shutil.copyfile(src/name,out/"voxel3d"/name)
for name in ["project.godot","main.tscn","probe.gd"]:
    shutil.copyfile(root/".github/a1-surface"/name,out/name)
shutil.copyfile(root/".github/a1-surface/a2_terrain_sampler.gd",out/"voxel3d/a2_terrain_sampler.gd")

(out/"voxel3d/data").mkdir(exist_ok=True)
for name in ["o01_actions.zip","o01_defense.zip","o01_ambient.zip"]:
    shutil.copyfile(src/"data"/name,out/"voxel3d/data"/name)
