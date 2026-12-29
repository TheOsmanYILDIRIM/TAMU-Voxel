# Construct an independent project from the exact current generator.
# Remove only Voxel Tools adapter methods; no noise/water/strata algorithms rewritten.
import pathlib, re, shutil, sys
src = pathlib.Path("voxel3d/terrain.gd").read_text()
assert src.startswith("extends VoxelGeneratorScript\n")
src = src.replace("extends VoxelGeneratorScript\n", "extends RefCounted\n", 1)
src, count = re.subn(r"^const CHANNEL:.*\n", "", src, flags=re.M)
assert count == 1
for name in ("_get_used_channels_mask", "_generate_block", "fill_v4_column"):
    src, count = re.subn(r"^func "+name+r"\([^\n]*\n(?:(?:\t[^\n]*|)[\n])*", "", src, flags=re.M)
    assert count == 1, name
assert not re.search(r"\b(?:VoxelBuffer|VoxelGeneratorScript|CHANNEL)\b", src)
out = pathlib.Path(sys.argv[1])
out.mkdir(parents=True,exist_ok=True)
for name in ("project.godot", "main.tscn", "probe.gd"):
    shutil.copyfile(pathlib.Path(".github/a1-terrain3d")/name,out/name)
(out/"voxel3d").mkdir(exist_ok=True)
(out/"voxel3d/height_source.gd").write_text(src)
for name in ("scale.gd", "world_rules.gd"):
    shutil.copyfile(pathlib.Path("voxel3d")/name,out/"voxel3d"/name)

# Exact A2 sampler, isolated vendored reference from 8643200c699753194a7ee0b1765b676eec25a840.
shutil.copyfile(pathlib.Path(".github/a1-terrain3d/a2_terrain_sampler.gd"),out/"voxel3d/a2_terrain_sampler.gd")
