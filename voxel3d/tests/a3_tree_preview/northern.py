"""Actual Blender source mesh inspection; offline display normalization only."""
import bpy, sys, pathlib, json, re, math, hashlib, random, traceback
from mathutils import Vector, Matrix
ROOT,OUT=map(pathlib.Path,sys.argv[sys.argv.index("--")+1:][:2])
OUT.mkdir(exist_ok=True,parents=True)
manifest=json.loads((OUT/"license_manifest.json").read_text())
def classify(s):
    s=s.lower()
    for family,pat in [("willow","willow"),("birch","birch"),("oak","oak"),("pine","pine"),("spruce","spruce"),("poplar","poplar"),("generic","tree|sapling|conifer")]:
        if re.search(pat,s): return family
    return ""
def age(s):
    s=s.lower()
    for k,p in [("dead","dead|snag|bare|stump|fallen|log"),("sapling","sapling|seedling"),("young","young|small"),("old","old|mature|large")]:
        if re.search(p,s): return k
    return "unspecified"
def mesh_objects(): return [o for o in bpy.context.scene.objects if o.type=="MESH"]
def clear_scene():
    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
def import_model(f):
    e=f.suffix.lower()
    if e in (".glb",".gltf"): bpy.ops.import_scene.gltf(filepath=str(f))
    elif e==".fbx": bpy.ops.import_scene.fbx(filepath=str(f))
    elif e==".obj": bpy.ops.wm.obj_import(filepath=str(f))
    else: raise ValueError(e)
def file_sha(f): return hashlib.sha256(f.read_bytes()).hexdigest()
def points(o): return [o.matrix_world@Vector(p) for p in o.bound_box]
def bounds(objects):
    pp=[p for o in objects for p in points(o)]
    return Vector(tuple(min(p[i] for p in pp) for i in range(3))),Vector(tuple(max(p[i] for p in pp) for i in range(3)))
def record(objects,pack,source,name):
    lo,hi=bounds(objects); d=hi-lo
    if d.z<=0.05 or d.z>10000: raise ValueError("invalid source height")
    tri=0; vertices=0; mats={}; tex={}
    for o in objects:
        o.data.calc_loop_triangles()
        tri+=len(o.data.loop_triangles); vertices+=len(o.data.vertices)
        for m in o.data.materials:
            if m is None: continue
            alpha=False; modes=[]
            if m.use_nodes:
                for n in m.node_tree.nodes:
                    if n.type=="BSDF_PRINCIPLED":
                        a=n.inputs.get("Alpha"); alpha|=bool(a and (a.is_linked or a.default_value<0.999))
                    if n.type=="TEX_IMAGE" and n.image:
                        im=n.image
                        tex[im.name]={"size":list(im.size),"channels":im.channels,"alpha_link":n.outputs["Alpha"].is_linked}
                alpha|=any(n.type=="BSDF_TRANSPARENT" for n in m.node_tree.nodes)
            mats[m.name]={"alpha":alpha}
    # Width of geometry intersecting a horizontal plane 10% above base.
    # Includes roots/branches if present; explicitly a proxy, not physics.
    z=lo.z+d.z*.10; xy=[]
    for o in objects:
        vs=o.data.vertices
        for e in o.data.edges:
            a,b=(o.matrix_world@vs[i].co for i in e.vertices)
            if (a.z<=z<=b.z or b.z<=z<=a.z) and abs(a.z-b.z)>1e-8:
                p=a+(b-a)*((z-a.z)/(b.z-a.z)); xy.append(p)
    foot=[max(p[i] for p in xy)-min(p[i] for p in xy) for i in (0,1)] if xy else None
    return {"pack":pack,"file":str(source.relative_to(ROOT/pack)),"file_sha256":file_sha(source),"name":name,"family":classify(name),"age_label":age(name),"source_dims_m_assuming_import_units":list(d),"base_z":lo.z,"triangles":tri,"vertices":vertices,"mesh_objects":len(objects),"materials":mats,"textures":tex,"alpha_material_count":sum(m["alpha"] for m in mats.values()),"base_section_10pct":foot}
def candidates(folder):
    files=[f for f in folder.rglob("*") if f.is_file() and f.suffix.lower() in (".glb",".gltf",".fbx",".obj") and "__MACOSX" not in str(f)]
    # Prefer GLB, then glTF, FBX and OBJ; deduplicate exact stems within a format.
    formats=[".glb",".gltf",".obj",".fbx"]
    for ext in formats:
        subset=[f for f in files if f.suffix.lower()==ext]
        if not subset: continue
        tree=[f for f in subset if classify(f.stem) and not re.search(r"stump|fallen|log|root|christmas|palm|banana|topiary",f.stem,re.I)]
        if len(subset)<=3: return subset
        if tree:
            # Sample each family/age; include enough variants but cap scan.
            result=[]
            for family in ["oak","pine","birch","willow","poplar","generic"]:
                group=sorted((f for f in tree if classify(f.stem)==family),key=lambda f:f.name.lower())
                for a in ["sapling","young","old","dead","unspecified"]:
                    result.extend([f for f in group if age(f.stem)==a][:5])
            return list(dict.fromkeys(result))[:48]
        return subset[:4]
    return []
def split_groups(objects,f):
    # A combined pack may contain multiple named root objects. Standalone
    # files retain all imported meshes as one model (incl. trunk/crown).
    if classify(f.stem) and not re.search(r"pack|all|forest|nature|trees$",f.stem,re.I): return [(f.stem,objects)]
    groups={}
    for o in objects:
        top=o
        while top.parent and top.parent.type in ("EMPTY","MESH"): top=top.parent
        groups.setdefault(top.name,[]).append(o)
    named=[(n,v) for n,v in groups.items() if classify(n) and not re.search(r"stump|fallen|log|root|christmas|palm|banana|topiary",n,re.I)]
    if named: return named
    if classify(f.stem): return [(f.stem,objects)]
    # Some combined GLB has one scene root, with named mesh children.
    return [(o.name,[o]) for o in objects if classify(o.name)]
def score(r):
    d=r["source_dims_m_assuming_import_units"]; ratio=max(d[0],d[1])/d[2]
    return (r["age_label"] not in ("unspecified","old"), abs(ratio-.65),r["triangles"])
def bake_copy(objects,lo,hi):
    # Preserve imported world transforms and material assignments. Separate
    # preview objects; no runtime scaling or source overwrite.
    center=Vector(((lo.x+hi.x)/2,(lo.y+hi.y)/2,lo.z))
    copies=[]
    for o in objects:
        c=o.copy(); c.data=o.data.copy(); bpy.context.collection.objects.link(c)
        c.parent=None; c.matrix_world=Matrix.Translation(-center)@o.matrix_world
        copies.append(c)
    return copies
def remove_objects(objects):
    for o in objects:
        if o.name in bpy.data.objects: bpy.data.objects.remove(o,do_unlink=True)
def material(name,color):
    m=bpy.data.materials.new(name); m.diffuse_color=(*color,1); m.use_nodes=True
    m.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value=(*color,1)
    m.node_tree.nodes.get("Principled BSDF").inputs["Roughness"].default_value=.85
    return m
def setup():
    scene=bpy.context.scene
    scene.render.engine="CYCLES"; scene.cycles.samples=24; scene.cycles.use_denoising=False
    scene.render.resolution_percentage=100; scene.render.image_settings.file_format="PNG"
    scene.view_settings.view_transform="Standard"
    scene.world=bpy.data.worlds.new("ReviewWorld"); scene.world.use_nodes=True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value=(.46,.49,.50,1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value=.65
    bpy.ops.object.light_add(type="SUN",location=(0,0,10)); sun=bpy.context.object
    sun.rotation_euler=(math.radians(28),math.radians(-35),math.radians(-30)); sun.data.energy=2.0; sun.data.angle=.12
    bpy.ops.object.camera_add(); cam=bpy.context.object; cam.data.type="ORTHO"; scene.camera=cam
    bpy.ops.mesh.primitive_plane_add(size=100); floor=bpy.context.object; floor.name="Preview_floor"
    floor.data.materials.append(material("Neutral ground",(.23,.29,.17))); floor.location.z=-.015
    return scene,cam
def look(cam,target,offset):
    target=Vector(target); cam.location=target+Vector(offset); cam.rotation_euler=(target-cam.location).to_track_quat("-Z","Y").to_euler()
def render(scene,cam,path,target,offset,span,res):
    scene.render.resolution_x,scene.render.resolution_y=res
    cam.data.ortho_scale=span
    look(cam,target,offset); scene.render.filepath=str(path); bpy.ops.render.render(write_still=True)
def instance(src,loc,height):
    scale=height/src["dims"][2]
    objects=[]
    for o in src["objects"]:
        c=o.copy(); c.data=o.data; bpy.context.collection.objects.link(c)
        c.hide_render=False; c.hide_viewport=False; c.matrix_world=Matrix.Translation(Vector(loc))@Matrix.Scale(scale,4)@o.matrix_world; objects.append(c)
    return objects
# This one-shot pilot imports only the three represented TAMU species.
# No substitute willow and no fabricated growth/variant mapping.
DATA=pathlib.Path(sys.argv[sys.argv.index("--")+3])
clear_scene()
folder=ROOT/"northern"; pool=[]; rows=[]; errors=[]
files=sorted(f for f in folder.rglob("*") if f.is_file() and f.suffix.lower()==".glb" and "__MACOSX" not in str(f))
if not files: files=sorted(f for f in folder.rglob("*") if f.is_file() and f.suffix.lower()==".gltf")
if not files: raise RuntimeError("no GLB/glTF source")
def name_ok(n):
    return classify(n) in ("oak","pine","birch") and not re.search(r"stump|fallen|log|root|winter|autumn|dead|snag|bare",n,re.I)
def named_groups(f,objs):
    if name_ok(f.stem) and not re.search(r"pack|all|forest|nature|trees$",f.stem,re.I):
        return [(f.stem,objs)]
    groups={}
    for o in objs:
        node=o
        while node and not name_ok(node.name): node=node.parent
        if node: groups.setdefault(node.name,[]).append(o)
    return list(groups.items())
for f in files:
    if not name_ok(f.stem) and len(files)>10 and not re.search(r"pack|all|forest|nature|trees$",f.stem,re.I): continue
    before=set(bpy.data.objects)
    try:
        import_model(f)
        imported=[o for o in bpy.data.objects if o not in before]
        for name,objs in named_groups(f,[o for o in imported if o.type=="MESH"]):
            if not objs: continue
            r=record(objs,"northern",f,name)
            lo,hi=bounds(objs); rows.append(r)
            copies=bake_copy(objs,lo,hi)
            for c in copies: c.hide_render=True
            pool.append({"row":r,"objects":copies,"dims":hi-lo})
        remove_objects(imported)
    except Exception as e:
        errors.append({"file":str(f.relative_to(folder)),"error":str(e)})
        remove_objects([o for o in bpy.data.objects if o not in before])
(OUT/"mesh_metrics.json").write_text(json.dumps({"models":rows,"errors":errors},indent=2))
choice=[]
for family in ("oak","pine","birch"):
    subset=[s for s in pool if s["row"]["family"]==family and s["row"]["age_label"] not in ("sapling","young","dead") and s["dims"][2]>=2.5]
    if not subset: raise RuntimeError("no adult candidate "+family)
    s=min(subset,key=lambda s:(abs(s["dims"][2]-5),score(s["row"])))
    s["key"]=family+"_adult_preview"
    s["target"]=5.0
    choice.append(s)
    # Do not make a sapling by shrinking an adult. An existing sapling
    # must satisfy the existing authored height and crown bounds. The base
    # section is conservative (may include roots); uncertain models stay out.
    sap=[v for v in pool if v["row"]["family"]==family and v["row"]["age_label"]=="sapling" and 1.10<=v["dims"][2]<=1.40 and .40<=max(v["dims"][0],v["dims"][1])<=.70 and v["row"]["base_section_10pct"] and all(.05<=x<=.10 for x in v["row"]["base_section_10pct"])]
    if sap:
        s=min(sap,key=lambda s:s["row"]["triangles"]); s["key"]=family+"_sapling_preview"; s["target"]=s["dims"][2]; choice.append(s)
for s in pool:
    if s not in choice: remove_objects(s["objects"])
# Export only pilot trees used by the TAMU test fixture, in one GLB scene.
# Original texture pixels/materials retained, no retopology/recolor.
DATA.mkdir(parents=True,exist_ok=True)
bpy.ops.object.select_all(action="DESELECT")
exported=[]; mapping={}
for s in choice:
    parts=instance(s,(0,0,0),s["target"])
    root=bpy.data.objects.new(s["key"],None); bpy.context.collection.objects.link(root); root.select_set(True)
    for i,c in enumerate(parts):
        world=c.matrix_world.copy(); c.parent=root; c.matrix_world=world
        c.name=s["key"]+"_part_"+str(i); c.select_set(True)
    exported.extend([root,*parts])
    row=s["row"]; row["preview_height_m"]=s["target"]; row["preview_dims_m"]=[float(x*s["target"]/s["dims"][2]) for x in s["dims"]]
    row["preview_key"]=s["key"]
    mapping[s["key"]]=row
# Consolidate duplicate identical images; do not alter their pixels.
image_cache={}
for obj in exported:
    if obj.type!="MESH": continue
    for mat in obj.data.materials:
        if mat is None or not mat.use_nodes: continue
        for n in mat.node_tree.nodes:
            if n.type!="TEX_IMAGE" or n.image is None: continue
            im=n.image
            if tuple(im.size)!=(512,512): raise RuntimeError("unexpected atlas resolution "+str(tuple(im.size)))
            import array
            pix=array.array("f",[0])*len(im.pixels); im.pixels.foreach_get(pix)
            digest=hashlib.sha256(pix.tobytes()).hexdigest()
            n.image=image_cache.setdefault(digest,im)
if len(image_cache)!=1: raise RuntimeError("expected exactly one original 512 atlas; got "+str(len(image_cache)))
glb=DATA/"northern_tree_preview.glb"
bpy.ops.export_scene.gltf(filepath=str(glb),export_format="GLB",use_selection=True,export_materials="EXPORT",export_image_format="AUTO",export_animations=False)
if not glb.is_file(): raise RuntimeError("GLB export failed")
remove_objects(exported)
scene,cam=setup()
directory=OUT/"northern"; directory.mkdir(exist_ok=True)
for s in choice:
    parts=instance(s,(0,0,0),s["target"])
    for name,off in [("front",(0,-11,0)),("right",(11,0,0)),("back",(0,11,0)),("left",(-11,0,0)),("top",(0,0,12))]:
        render(scene,cam,directory/(s["key"]+"_"+name+".png"),(0,0,2.5),off,7.0,(360,360))
    remove_objects(parts)
adult=[s for s in choice if s["key"].endswith("_adult_preview")]
parts=[]; rng=random.Random(90210)
for i,z in enumerate([-5.5,-1.8,2.0,5.6]):
    for j,x in enumerate([-4.8,0,4.8]):
        s=adult[(i+j)%len(adult)]
        parts.extend(instance(s,(x+rng.uniform(-.35,.35),z+rng.uniform(-.35,.35),0),s["target"]))
for span in [14,24]:
    render(scene,cam,directory/f"forest_{span}.png",(0,0,.5),(17,-17,16.9),float(span),(540,960))
remove_objects(parts)
# Only the project component is published, never raw sources or whole pack.
provenance=manifest[0]
result={"source":provenance,"asset_sha256":file_sha(glb),"atlas_count":1,"atlas_pixels":512,"atlas_pixel_sha256":list(image_cache),"mapping":mapping,"unmapped":"All stable gameplay IDs remain unchanged. Only explicit pilot models; no production mapping, no willow substitute, no runtime scaling. Other age and fallen variants remain existing assets.","source_mesh_count":len(rows),"errors":errors}
(DATA/"manifest.json").write_text(json.dumps(result,indent=2,ensure_ascii=False))
(OUT/"mesh_metrics.json").write_text(json.dumps({"models":rows,"selected":list(mapping.values()),"errors":errors},indent=2))
(OUT/"project_component_manifest.json").write_text(json.dumps(result,indent=2,ensure_ascii=False))
print("A3_NORTHERN_RENDER",len(choice),"models",len(rows),"measured",flush=True)
