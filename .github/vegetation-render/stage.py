from pathlib import Path
import runpy
runpy.run_path(".github/performance/stage_history.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
p=Path("voxel3d/vegetation.gdshader")
src=p.read_text()
a=src.index("    vec3 short_base")
b=src.index("    // Preserve full independent",a)
palette=src[a:b]
v=once(src,palette,"")
v=once(v,"varying vec2 atlas_uv;","varying vec2 atlas_uv;\nvarying flat vec3 leaf;\nvarying flat vec3 stem;")
palette=palette.replace("vec3 leaf =","leaf =").replace("vec3 stem =","stem =")
v=once(v,"    float bend = INSTANCE_CUSTOM.a;",palette+"    float bend = INSTANCE_CUSTOM.a;")
Path("voxel3d/ci_vegetation_vertex.gdshader").write_text(v)
p=Path("voxel3d/vegetation.gd")
s=p.read_text()
s=once(s,'material.shader = preload("res://voxel3d/vegetation.gdshader")','''material.shader = preload("res://voxel3d/vegetation.gdshader")
	if OS.get_environment("HISTORY_MODE")=="vertex_palette":
		material.shader=preload("res://voxel3d/ci_vegetation_vertex.gdshader")''')
s=once(s,'shadows.name="PlantShadows_%d_%d" % [region.x,region.y]','''shadows.name="PlantShadows_%d_%d" % [region.x,region.y]
	if OS.get_environment("HISTORY_MODE")=="no_contact_shadows": shadows.visible=false''')
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,"var sector := Vector2i(floori(body.position.x/TREE_BATCH_METRES),floori(body.position.z/TREE_BATCH_METRES))","""var batch_metres:=TREE_BATCH_METRES
		if OS.get_environment("HISTORY_MODE")=="tree_batch_32": batch_metres=32.0
		if OS.get_environment("HISTORY_MODE")=="tree_batch_64": batch_metres=64.0
		var sector := Vector2i(floori(body.position.x/batch_metres),floori(body.position.z/batch_metres))""")
p.write_text(s)
