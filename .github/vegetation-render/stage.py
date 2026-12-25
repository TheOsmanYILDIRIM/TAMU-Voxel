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

# Conservative per-variant rectangular clipping of transparent margins.
# Keep both approved crossed cards, original atlas and alpha test.
bounds=[]
for i in range(15):
    x,y=(i%5)*128,(i//5)*128
    a=base[y+8:y+120,x+8:x+120,3]
    yy,xx=np.where(a>0.04)
    if len(xx)==0:
        bounds.append((0,0,1,1)); continue
    bounds.append((max(0,int(xx.min())-6)/111,max(0,int(yy.min())-6)/111,min(111,int(xx.max())+6)/111,min(111,int(yy.max())+6)/111))
print("TAMU_GRASS_CROP_BOUNDS",bounds)
table="const vec4 crop_bounds[15] = vec4[15]("+",".join("vec4("+",".join(f"{n:.8f}" for n in v)+")" for v in bounds)+");"
crop=opaque.replace("void vertex() {",table+"\nvoid vertex() {")
crop=crop.replace("    atlas_uv = (cell", "    vec2 card_uv = UV;\n    if (INSTANCE_CUSTOM.a <= 0.0) {\n        vec4 b = crop_bounds[int(clamp(id,0.0,14.0))];\n        card_uv = mix(b.xy,b.zw,UV);\n        VERTEX.xz += vec2(abs(NORMAL.z),abs(NORMAL.x)) * (card_uv.x-UV.x);\n        VERTEX.y = 1.0-card_uv.y;\n    }\n    atlas_uv = (cell").replace(" + UV * 111.0"," + card_uv * 111.0")
save("crop",crop)
# Fixed upright billboard, not used by the bent pool. Original palette formula.
bill2=opaque.replace("    float bend = INSTANCE_CUSTOM.a;","    vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x,0.0,INV_VIEW_MATRIX[0].z));\n    vec3 front = cross(right,vec3(0.0,1.0,0.0));\n    MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right*length(MODEL_MATRIX[0].xyz),0.0),vec4(0.0,length(MODEL_MATRIX[1].xyz),0.0,0.0),vec4(front*length(MODEL_MATRIX[2].xyz),0.0),MODEL_MATRIX[3]);\n    MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);\n    float bend = INSTANCE_CUSTOM.a;")
save("bill2",bill2)

# Move invariant per-instance palette selection out of fragment shading.
# Preserve original colors, texture samples, normal and lighting exactly.
if "varying flat vec3 leaf;" in src:
    vertexpal=src
else:
    a=src.index("    vec3 short_base")
    b=src.index("    // Preserve full independent",a)
    pal=src[a:b].replace("vec3 leaf =", "leaf =").replace("vec3 stem =", "stem =")
    vertexpal=src[:a]+src[b:]
    vertexpal=vertexpal.replace("varying vec2 atlas_uv;","varying vec2 atlas_uv;\nvarying flat vec3 leaf;\nvarying flat vec3 stem;")
    vertexpal=vertexpal.replace("    float bend = INSTANCE_CUSTOM.a;",pal+"    float bend = INSTANCE_CUSTOM.a;")
save("vertex_palette",vertexpal)
# Conservative horizontal silhouette strips per atlas tile. Preserve alpha test,
# UV coordinates and both crossed planes. Expand coverage by 8 source pixels.
import json
rects=[]
for i in range(15):
    x,y=(i%5)*128,(i//5)*128
    alpha=base[y+8:y+120,x+8:x+120,3]
    result=[]
    for row in range(7):
        used=[]
        for col in range(7):
            window=alpha[max(0,row*16-8):min(112,(row+1)*16+8),max(0,col*16-8):min(112,(col+1)*16+8)]
            used.append(bool((window>0.04).any()))
        col=0
        while col<7:
            if not used[col]:
                col+=1
                continue
            start=col
            while col<7 and used[col]: col+=1
            result.append([start/7,row/7,col/7,(row+1)/7])
    rects.append(result)
assert all(rects)
Path("voxel3d/ci_grass_rects.json").write_text(json.dumps(rects))
print("TAMU_SILHOUETTE_COVERAGE", [round(sum((r[2]-r[0])*(r[3]-r[1]) for r in a),3) for a in rects])
# Combined batches use mesh UV2 rather than instance custom data, and retain
# the exact world-space normals and UV of each original plane.
merged=vertexpal.replace("INSTANCE_CUSTOM.r * 255.0","UV2.x").replace("INSTANCE_CUSTOM.g * 255.0","UV2.y")
a=merged.index("    float bend = INSTANCE_CUSTOM.a;")
b=merged.index("\nvoid fragment()",a)
merged=merged[:a]+"}\n"+merged[b:]
save("merged",merged)

# Mip-aware convex hull instead of expensive horizontal strips. All samples
# whose bilinear support could reach the 0.45 cutout are included. Use the
# entire card whenever coarse mip support or the hull makes clipping pointless.
# The Godot screenshot parity test remains authoritative for actual filtering.
import cv2
from math import ceil
alpha_full=Image.open("voxel3d/vegetation_atlas.png").convert("RGBA").getchannel("A")
levels=[]
im=alpha_full
while True:
    levels.append(np.asarray(im,dtype=np.uint8))
    if im.size==(1,1): break
    im=im.resize((max(1,im.width//2),max(1,im.height//2)),Image.Resampling.BOX)
full=[[0.0,1.0],[1.0,1.0],[1.0,0.0],[0.0,0.0]]
hulls=[]
areas=[]
for i in range(15):
    x,y=(i%5)*128+8.5,(i//5)*128+8.5
    support=[]
    for lvl in levels:
        sy=384/lvl.shape[0]; sx=640/lvl.shape[1]
        # Each contributing source texel is extended to its entire bilinear
        # support. Threshold is rounded down for safety, including quantization.
        c0=max(0,int(x/sx)-2); c1=min(lvl.shape[1],ceil((x+111)/sx)+2)
        r0=max(0,int(y/sy)-2); r1=min(lvl.shape[0],ceil((y+111)/sy)+2)
        yy,xx=np.nonzero(lvl[r0:r1,c0:c1]>=110)
        for yy0,xx0 in zip(yy+r0,xx+c0):
            lo_x=max(0.0,((xx0-0.5)*sx-x)/111)
            hi_x=min(1.0,((xx0+1.5)*sx-x)/111)
            lo_y=max(0.0,((yy0-0.5)*sy-y)/111)
            hi_y=min(1.0,((yy0+1.5)*sy-y)/111)
            if lo_x>=hi_x or lo_y>=hi_y: continue
            support.extend([(lo_x,lo_y),(hi_x,lo_y),(hi_x,hi_y),(lo_x,hi_y)])
    if not support:
        hulls.append(full); areas.append(1.0); continue
    contour=cv2.convexHull(np.asarray(support,dtype=np.float32),clockwise=True)
    area=float(cv2.contourArea(contour))
    points=contour[:,0,:].tolist()
    # Only accept substantial area savings with a low triangle overhead.
    if area>0.85 or len(points)>8 or len(points)<3:
        points=full; area=1.0
    hulls.append(points); areas.append(area)
Path("voxel3d/ci_grass_hulls.json").write_text(json.dumps(hulls))
print("TAMU_HULL_COVERAGE",areas,"vertices",[len(p) for p in hulls])

# Terrain palette/axis projection candidate. Preserve all noise, detail
# textures, strengths, material IDs and ore coverage. A face's ID and normal
# are constant in the native cubes mesher, so palette work is invariant.
t=Path("voxel3d/terrain.gdshader").read_text()
if "varying flat vec3 vertex_authored;" not in t:
    a=t.index("\tvec3 authored=")
    b=t.index("\t// Preserve the original V3",a)
    palette=t[a:b].replace("vec3 authored=","vec3 authored=").replace("terrain_id","id")
    t=t[:a]+"\tvec3 authored=vertex_authored;\n"+t[b:]
    t=t.replace("varying flat float terrain_id;","varying flat float terrain_id;\nvarying flat vec3 vertex_authored;\nvarying flat vec3 vertex_matte;")
    t=t.replace("void vertex() {","vec3 palette_color(float id) {\n"+palette+"\treturn authored;\n}\nvoid vertex() {")
    t=t.replace("terrain_id=floor(COLOR.r*255.0+0.5);","terrain_id=floor(COLOR.r*255.0+0.5);\n\tvertex_authored=palette_color(terrain_id);\n\tvertex_matte=OUTPUT_IS_SRGB ? vertex_authored : pow(vertex_authored,vec3(2.2));")
    t=t.replace("vec3 matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));","vec3 matte=vertex_matte;\n\tif (terrain_id>=17.0 && terrain_id<=21.0) matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));")
Path("voxel3d/ci_terrain_vertex.gdshader").write_text(t)

# Original tree RGBA, alpha scissor, mip filtering and baked tint, with a
# flat per-instance array layer instead of a separate material per family.
Path("voxel3d/ci_tree_array.gdshader").write_text("""shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;
uniform sampler2DArray tree_images : source_color, filter_linear_mipmap, repeat_disable;
uniform float light_factor : hint_range(0.2, 1.2) = 1.0;
varying flat float tree_layer;
void vertex() { tree_layer=floor(INSTANCE_CUSTOM.r*255.0+0.5); }
void fragment() {
    vec4 tex=texture(tree_images,vec3(UV,tree_layer));
    ALBEDO=tex.rgb*light_factor;
    ALPHA=tex.a;
    ALPHA_SCISSOR_THRESHOLD=0.45;
}
""")

# Precompute scalar hash lattice, retaining original cubic interpolation.
# Two filtered samples replace eight hash evaluations per terrain fragment.
side=2048
coords=np.arange(-1024,1024,dtype=np.float32)
x,z=np.meshgrid(coords,coords)
scale=np.float32(0.1031)
qx=x*scale; qx-=np.floor(qx)
qy=z*scale; qy-=np.floor(qy)
qz=qx.copy()
c=np.float32(33.33)
d=qx*(qy+c)+qy*(qz+c)+qz*(qx+c)
qx+=d; qy+=d; qz+=d
value=(qx+qy)*qz
value-=np.floor(value)
quantized=np.rint(value*255).astype(np.uint8)
assert quantized.shape==(side,side)
assert float(np.max(np.abs(quantized.astype(np.float32)/255-value)))<=0.002
Path("voxel3d/ci_noise_lattice.bin").write_bytes(quantized.tobytes())
t=Path("voxel3d/terrain.gdshader").read_text()
t=t.replace("uniform bool terrain_v4=false;","uniform sampler2D noise_lattice : filter_linear, repeat_disable;\nuniform bool terrain_v4=false;")
t=t.replace("float soft_noise(vec2 p) {","float original_soft_noise(vec2 p) {")
i=t.index("vec3 palette_color(")
t=t[:i]+"""float soft_noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    if (any(lessThan(i,vec2(-1024.0))) || any(greaterThan(i,vec2(1022.0)))) return original_soft_noise(p);
    f=f*f*(3.0-2.0*f);
    return texture(noise_lattice,(i+vec2(1024.5)+f)/2048.0).r;
}
"""+t[i:]
Path("voxel3d/ci_terrain_noise.gdshader").write_text(t)
print("TAMU_NOISE_LATTICE",side,side,quantized.nbytes,"R8 bytes; max lattice error",float(np.max(np.abs(quantized.astype(np.float32)/255-value))))
