from pathlib import Path
import runpy,re
from PIL import Image
runpy.run_path(".github/performance/stage_history.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
# Keep source textures and mip chains. Only group equal-sized textures.
names=["soil_detail","mud_detail","sand_detail","gravel_detail","moss_detail","snow_detail","ice_detail","rock_detail"]
groups={}
for name in names:
    with Image.open("voxel3d/"+name+".png") as img:
        groups.setdefault(img.size,[]).append(name)
print("TAMU_ARRAY_TEXTURE_GROUPS",groups)
# Select the largest equal-size group; if there is no useful group, fail
# rather than resize any texture or silently report an unchanged candidate.
names=max(groups.values(),key=len)
assert len(names)>=2, groups
p=Path("voxel3d/terrain.gdshader")
src=p.read_text()
for layer,name in enumerate(names):
    src=once(src,f"uniform sampler2D {name} : filter_linear_mipmap_anisotropic, repeat_enable;\n","")
    src,n=re.subn(r"texture\("+name+r",([^\n]+?)\)\.r",rf"texture(ci_details,vec3(\1,{float(layer)})).r",src)
    assert n==1,(name,n)
src=once(src,"uniform bool terrain_v4=false;","uniform sampler2DArray ci_details : filter_linear_mipmap_anisotropic, repeat_enable;\nuniform bool terrain_v4=false;")
# Merge the mutually exclusive detail branches into a single array lookup.
first=src.index("\t\tif (terrain_id==1.0")
end=src.index("\n\t}\n\tdetail_factor",first)
body=src[first:end]
body,n=re.subn(r"detail=texture\(ci_details,vec3\((.+?),([0-9.]+)\)\)\.r;",r"array_uv=\1; array_layer=\2;",body)
assert n==len(names),(n,names)
src=src[:first]+"\t\tvec2 array_uv=vec2(0.0); float array_layer=-1.0;\n"+body+"\n\t\tif(array_layer>=0.0) detail=texture(ci_details,vec3(array_uv,array_layer)).r;"+src[end:]
Path("voxel3d/ci_array_terrain.gdshader").write_text(src)
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,"var grass_material: ShaderMaterial","var grass_material: ShaderMaterial\nstatic var ci_detail_array: Texture2DArray")
s=once(s,'grass_material.set_shader_parameter("terrain_v4",not legacy)', '''if OS.get_environment("HISTORY_MODE")=="texture_array":
		grass_material.shader=preload("res://voxel3d/ci_array_terrain.gdshader")
		# Rebind ungrouped samplers after changing shader.
		for name: String in '''+str([n for n in ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"] if n not in names]).replace("'",'"')+''':
			grass_material.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
		grass_material.set_shader_parameter("grass_detail_strength",1.0)
		grass_material.set_shader_parameter("grass_tile_metres",2.0)
		if ci_detail_array==null:
			var images: Array[Image]=[]
			for name: String in '''+str(names).replace("'",'"')+''':
				var tex: Texture2D=load("res://voxel3d/"+name+".png")
				var image:=tex.get_image()
				if image.is_compressed(): image.decompress()
				image.convert(Image.FORMAT_RGBA8)
				if not image.has_mipmaps(): image.generate_mipmaps()
				images.append(image)
			ci_detail_array=Texture2DArray.new()
			var result:=ci_detail_array.create_from_images(images)
			assert(result==OK)
		grass_material.set_shader_parameter("ci_details",ci_detail_array)
	grass_material.set_shader_parameter("terrain_v4",not legacy)''')
p.write_text(s)
p=Path("voxel3d/vegetation.gdshader")
v=once(p.read_text(),"    vec4 data = texture(atlas, atlas_uv);","    vec4 data = texture(atlas, atlas_uv);\n    if (data.a < 0.45) discard;")
Path("voxel3d/ci_vegetation_discard.gdshader").write_text(v)
p=Path("voxel3d/vegetation.gd")
s=once(p.read_text(),'material.shader = preload("res://voxel3d/vegetation.gdshader")','''material.shader = preload("res://voxel3d/vegetation.gdshader")
	if OS.get_environment("HISTORY_MODE")=="early_discard": material.shader=preload("res://voxel3d/ci_vegetation_discard.gdshader")''')
p.write_text(s)
