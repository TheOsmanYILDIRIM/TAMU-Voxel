from pathlib import Path
from PIL import Image
import numpy as np
p=Path("voxel3d/vegetation.gdshader")
src=p.read_text()
def save(name,s):
    Path("voxel3d/ci_grass_"+name+".gdshader").write_text(s)
opaque=src.replace("    ALPHA = data.a;\n    ALPHA_SCISSOR_THRESHOLD = 0.45;\n","")
assert opaque!=src
save("opaque",opaque)
save("no_receive_shadow",opaque.replace("specular_disabled;","specular_disabled, shadows_disabled;"))
# Precompute the exact palette formula at texel centers. Filtering order is
# different from baseline, so real screenshots are mandatory before promotion.
base=np.asarray(Image.open("voxel3d/vegetation_atlas.png").convert("RGBA"),dtype=np.float32)/255
assert base.shape==(384,640,4)
palettes=[((122,135,64),(105,125,56),(169,153,81)),((127,141,70),(101,125,61),(177,157,79)),((126,139,68),(126,145,69),(185,165,86)),((125,139,67),(111,130,58),(196,166,77)),((118,132,63),(120,142,64),(179,157,79))]
out=np.zeros((384,3200,4),np.float32)
for j,(short,tall,dry) in enumerate(palettes):
    for family in range(3):
        row=base[128*family:128*(family+1)]
        leaf=np.array(short if family==0 else tall)/255
        stem=np.array(dry if family<2 else (113,89,51))/255
        ratio=row[:,:,1]/np.maximum(0.001,row[:,:,1]+row[:,:,2])
        rgb=(stem+(leaf-stem)*ratio[:,:,None])*(0.60+0.82*row[:,:,0,None])*0.96
        out[128*family:128*(family+1),j*640:(j+1)*640,:3]=rgb
        out[128*family:128*(family+1),j*640:(j+1)*640,3]=row[:,:,3]
Image.fromarray(np.rint(np.clip(out,0,1)*255).astype(np.uint8)).save("voxel3d/ci_grass_color.png")
# Preserve mipmap and alpha-border policy, but let Godot allocate new import path.
imp=Path("voxel3d/vegetation_atlas.png.import").read_text()
Path("voxel3d/ci_grass_color.png.import").write_text(imp.replace("vegetation_atlas.png","ci_grass_color.png"))
a=opaque.index("    float d = data.r;")
b=opaque.index("    // Broad foliage lighting",a)
color=opaque[:a]+"    vec3 c = data.rgb;\n    ALBEDO = OUTPUT_IS_SRGB ? c : pow(c, vec3(2.2));\n"+opaque[b:]
color=color.replace("cell * 128.0 + vec2(8.5)","cell * 128.0 + vec2(8.5 + palette*640.0,8.5)").replace("vec2(640.0, 384.0)","vec2(3200.0, 384.0)")
save("color",color)
# Experimental geometry-only alternative: one camera-facing card. Not production.
bill=color.replace("    float bend = INSTANCE_CUSTOM.a;","    float bend = INSTANCE_CUSTOM.a;\n    vec3 facing = normalize(vec3(INV_VIEW_MATRIX[2].x,0.0,INV_VIEW_MATRIX[2].z));\n    vec3 across = cross(vec3(0.0,1.0,0.0),facing);\n    vec3 local_across = normalize(transpose(mat3(MODEL_MATRIX))*across);\n    if (bend <= 0.0) { VERTEX.xz = local_across.xz * VERTEX.x; }")
save("billboard",bill)
save("vertex_light",opaque.replace("specular_disabled;","specular_disabled, vertex_lighting;"))
save("vertex_light_no_receive",opaque.replace("specular_disabled;","specular_disabled, vertex_lighting, shadows_disabled;"))
