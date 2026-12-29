"""Keep native-specific oracle scripts outside the no-Voxel candidate import.
No original test is edited; the baseline job runs the unchanged smoke/oracle.
This manifest is diagnostic and is not a substitute for candidate regression parity.
"""
import pathlib,re,shutil,sys
root=pathlib.Path(".").resolve()
out=pathlib.Path(sys.argv[1]).resolve()
out.mkdir(parents=True,exist_ok=True)
native=re.compile(r"\b(?:VoxelBuffer|VoxelTerrain|VoxelTool|VoxelViewer|VoxelGeneratorScript|VoxelMesherCubes|VoxelColorPalette|VoxelStreamMemory|VoxelEngine)\b")
# ClassDB.class_exists("VoxelTerrain") is a valid dynamic presence check.
# Strip literal strings and comments, never actual native class identifiers.
non_code=re.compile(r"""(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|#[^\n]*)""")
def uses_native(text):
    return bool(native.search(non_code.sub(" ",text)))
assert not uses_native('ClassDB.class_exists("VoxelTerrain") # VoxelBuffer')
assert uses_native('var terrain: VoxelTerrain')
assert uses_native('var x = VoxelBuffer.new()')
moved=[]
for p in root.rglob("*.gd"):
    if any(x in p.parts for x in (".git",".godot","addons")): continue
    s=p.read_text(encoding="utf8")
    if not uses_native(s): continue
    rel=p.relative_to(root)
    if not (rel.parts[0] in ("tests","tools",".github") or rel.parts[:2]==("voxel3d","tests")):
        raise SystemExit("runtime native class remains: "+str(rel))
    dest=out/rel
    dest.parent.mkdir(parents=True,exist_ok=True)
    shutil.move(p,dest)
    uid=p.with_suffix(".gd.uid")
    if uid.exists(): shutil.move(uid,dest.with_suffix(".gd.uid"))
    moved.append(str(rel))
(out/"native-oracle-manifest.txt").write_text("\n".join(sorted(moved))+"\n")
print("TAMU3D_NATIVE_ORACLE_ONLY",len(moved),sorted(moved))
