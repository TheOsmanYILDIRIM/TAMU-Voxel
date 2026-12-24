from pathlib import Path
import runpy
runpy.run_path(".github/terrain-deep/stage.py")
# Compile separate shaders rather than adding a diagnostic dynamic branch per pixel.
src=Path("voxel3d/terrain.gdshader").read_text()
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
variants={}
variants["no_broad"]=once(src,"float broad=soft_noise(world_pos.xz*0.64);","float broad=0.5;")
variants["no_grain"]=once(src,"float grain=soft_noise(world_pos.xz*5.2+world_pos.y*1.9);","float grain=0.5;")
variants["no_noise"]=once(variants["no_broad"],"float grain=soft_noise(world_pos.xz*5.2+world_pos.y*1.9);","float grain=0.5;")
# Keep the existing noise and palette; suppress the texture branches only.
variants["no_detail"]=once(once(src,"if (!diagnostic_simple && grass_detail_strength>0.0 && grass_top)","if (false)"),"else if (!diagnostic_simple && terrain_v4)","else if (false)")
assert src.count("filter_linear_mipmap_anisotropic")==10
variants["linear_filter"]=src.replace("filter_linear_mipmap_anisotropic","filter_linear_mipmap")
# Move the exact ID palette selection to vertex stage, keeping flat interpolation.
# The existing voxel ID itself is flat; ore coverage still mixes in fragment.
first=src.index("\tvec3 authored=vec3(105.0")
end=src.index("\n\t// Preserve the original V3",first)
palette=src[first:end]
v=once(src,palette,"\tvec3 authored=palette_color;")
v=once(v,"varying flat float terrain_id;","varying flat float terrain_id;\nvarying flat vec3 palette_color;")
v=once(v,"\tterrain_id=floor(COLOR.r*255.0+0.5);","\tterrain_id=floor(COLOR.r*255.0+0.5);\n"+palette+"\n\tpalette_color=authored;")
variants["vertex_palette"]=v
# Cubic faces have axis normals. For each face, its selected UV projection is
# affine, so computing it at vertices preserves the original interpolation.
uv="\tvec3 n=abs(world_normal);\n\tvec2 uv=world_pos.xz;\n\tif(n.x>0.9) uv=world_pos.zy;\n\telse if(n.z>0.9) uv=world_pos.xy;"
v=once(src,uv,"\tvec2 uv=detail_uv;")
v=once(v,"varying flat float terrain_id;","varying flat float terrain_id;\nvarying vec2 detail_uv;")
v=once(v,"\tterrain_id=floor(COLOR.r*255.0+0.5);","\tterrain_id=floor(COLOR.r*255.0+0.5);\n"+uv+"\n\tdetail_uv=uv;")
variants["vertex_detail_uv"]=v
dest=Path("voxel3d/ci_shader_variants")
dest.mkdir(exist_ok=True)
for name,shader in variants.items(): (dest/(name+".gdshader")).write_text(shader)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,'grass_material.shader = preload("res://voxel3d/terrain.gdshader")','''grass_material.shader = preload("res://voxel3d/terrain.gdshader")
	var ci_shader_mode := OS.get_environment("HISTORY_MODE")
	if ci_shader_mode in ["no_broad","no_grain","no_noise","no_detail","linear_filter","vertex_palette","vertex_detail_uv"]:
		grass_material.shader = load("res://voxel3d/ci_shader_variants/"+ci_shader_mode+".gdshader")''')
p.write_text(s)
