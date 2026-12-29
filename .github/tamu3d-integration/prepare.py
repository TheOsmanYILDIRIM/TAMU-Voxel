"""Keep native-specific oracle scripts outside the no-Voxel candidate import.
No original test is edited; the baseline job runs the unchanged smoke/oracle.
This manifest is diagnostic and is not a substitute for candidate regression parity.
"""
import pathlib,re,shutil,sys
root=pathlib.Path(".").resolve()
out=pathlib.Path(sys.argv[1]).resolve()
out.mkdir(parents=True,exist_ok=True)
native=re.compile(r"\b(?:VoxelBuffer|VoxelTerrain|VoxelTool|VoxelViewer|VoxelGeneratorScript|VoxelMesherCubes|VoxelColorPalette|VoxelStreamMemory|VoxelEngine)\b")
moved=[]
for p in root.rglob("*.gd"):
    if any(x in p.parts for x in (".git",".godot","addons")): continue
    s=p.read_text(encoding="utf8")
    if not native.search(s): continue
    rel=p.relative_to(root)
    if not (rel.parts[0] in ("tests","tools",".github") or rel.parts[:2]==("voxel3d","tests")):
        # Ignore comments, not production native class usage.
        if native.search("\n".join(line.split("#",1)[0] for line in s.splitlines())):
            raise SystemExit("runtime native class remains: "+str(rel))
        continue
    dest=out/rel
    dest.parent.mkdir(parents=True,exist_ok=True)
    shutil.move(p,dest)
    uid=p.with_suffix(".gd.uid")
    if uid.exists(): shutil.move(uid,dest.with_suffix(".gd.uid"))
    moved.append(str(rel))
(out/"native-oracle-manifest.txt").write_text("\n".join(sorted(moved))+"\n")
print("TAMU3D_NATIVE_ORACLE_ONLY",len(moved),sorted(moved))
