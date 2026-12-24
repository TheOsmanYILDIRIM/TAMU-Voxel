from pathlib import Path
import runpy
runpy.run_path(".github/terrain-deep/stage.py")
p=Path("voxel3d/game.gd")
s=p.read_text()
def replace(a,b):
    global s
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    s=s.replace(a,b,1)
replace("func visual_radius_for_aspect(aspect: float) -> float:","func visual_radius_for_aspect(aspect: float) -> float:\n\tif OS.get_environment(\"HISTORY_MODE\")==\"preload_36\": return 36.0")
replace("if world.viewer.view_distance!=native_radius: world.viewer.view_distance=native_radius","if OS.get_environment(\"HISTORY_MODE\")==\"view_26\": native_radius=26\n\tif world.viewer.view_distance!=native_radius: world.viewer.view_distance=native_radius")
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
replace("terrain.mesh_block_size = S.MESH_SIZE","terrain.mesh_block_size = 16 if OS.get_environment(\"HISTORY_MODE\")==\"mesh_16\" else S.MESH_SIZE")
replace("viewer.view_distance = S.VIEW_M","viewer.view_distance = 26 if OS.get_environment(\"HISTORY_MODE\")==\"view_26\" else S.VIEW_M")
p.write_text(s)
