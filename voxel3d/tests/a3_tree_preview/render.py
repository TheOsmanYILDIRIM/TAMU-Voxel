"""Actual Blender source mesh inspection; offline display normalization only."""
import bpy, sys, pathlib, json, re, math, hashlib, random, traceback
from mathutils import Vector, Matrix
ROOT,OUT=map(pathlib.Path,sys.argv[sys.argv.index("--")+1:][:2])
OUT.mkdir(exist_ok=True,parents=True)
manifest=json.loads((OUT/"license_manifest.json").read_text())
def classify(s):
    s=s.lower()
    for family,pat in [("willow","willow"),("birch","birch"),("oak","oak"),("pine","pine|spruce|fir|conifer"),("poplar","poplar"),("generic","tree|sapling|conifer")]:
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
    formats=[".fbx",".obj",".glb",".gltf"] if folder.name=="riclmbr" else [".glb",".gltf",".fbx",".obj"]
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
    scene.render.engine="CYCLES"; scene.cycles.samples=8; scene.cycles.use_denoising=True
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
clear_scene()
rows=[]; selections=[]; errors=[]; selected={}
for p in manifest:
    if "sha256" not in p: continue
    pack=p["pack"]; folder=ROOT/pack
    pool=[]
    for f in candidates(folder):
        before=set(bpy.data.objects)
        try:
            import_model(f)
            imported=[o for o in bpy.data.objects if o not in before]
            objects=[o for o in imported if o.type=="MESH"]
            for name,objs in split_groups(objects,f):
                if not objs: continue
                r=record(objs,pack,f,name)
                if not r["family"]: continue
                rows.append(r)
                lo,hi=bounds(objs)
                copies=bake_copy(objs,lo,hi)
                for c in copies: c.hide_render=True
                pool.append({"row":r,"objects":copies,"dims":hi-lo})
            remove_objects(imported)
        except Exception as e:
            errors.append({"pack":pack,"file":str(f.relative_to(folder)),"error":str(e)[:350]})
            remove_objects([o for o in bpy.data.objects if o not in before])
    if not pool: continue
    choice=[]
    for family in ["oak","pine","birch","willow"]:
        matching=[s for s in pool if s["row"]["family"]==family and s["row"]["age_label"] not in ("sapling","young","dead")]
        if matching: choice.append(min(matching,key=lambda s:score(s["row"])))
    if len(choice)<2:
        for s in sorted(pool,key=lambda s:score(s["row"])):
            if s not in choice and s["row"]["age_label"] not in ("sapling","young","dead"): choice.append(s)
            if len(choice)>=4: break
    # One explicit sapling/young if present, plus dead/old for inspection.
    for a in ["sapling","young","old","dead"]:
        matching=[s for s in pool if s["row"]["age_label"]==a and s not in choice]
        if matching: choice.append(min(matching,key=lambda s:score(s["row"])))
    selected[pack]=choice[:7]
    for s in pool:
        if s not in selected[pack]: remove_objects(s["objects"])
    print("A3_PACK",pack,"inspected",len(pool),"selected",len(selected[pack]),flush=True)
    for s in selected[pack]: selections.append(s["row"])
(OUT/"mesh_metrics.json").write_text(json.dumps({"models":rows,"selected":selections,"errors":errors},indent=2))
scene,cam=setup()
for pack,choice in selected.items():
    if not choice: continue
    directory=OUT/pack; directory.mkdir(exist_ok=True)
    adult=[s for s in choice if s["row"]["age_label"] not in ("sapling","young","dead")]
    if not adult: adult=choice
    for i,s in enumerate(choice):
        a=s["row"]["age_label"]; height=1.25 if a=="sapling" else (2.5 if a=="young" else 5.0)
        parts=instance(s,(0,0,0),height)
        r=s["row"]; r["preview_height_m"]=height; r["preview_dims_m"]=[float(x*height/s["dims"][2]) for x in s["dims"]]
        if r["base_section_10pct"]: r["preview_base_section_m"]=[x*height/s["dims"][2] for x in r["base_section_10pct"]]
        # Identical physical framing for all specimens, including saplings.
        for name,off in [("front",(0,-11,1.2)),("right",(11,0,1.2)),("back",(0,11,1.2)),("left",(-11,0,1.2)),("top",(0,0,12))]:
            render(scene,cam,directory/f"{i:02d}_{name}.png",(0,0,2.5),off,7.0,(320,320))
        remove_objects(parts)
    # Controlled forest composition. Exact production offset (Godot x,y,z
    # -> Blender x,-z,y), 14/24m vertical orthographic span. Flat review
    # ground, not a live gameplay scene; same deterministic placement.
    parts=[]; rng=random.Random(90210)
    for z in [-5.5,-1.8,2.0,5.6]:
        for x in [-4.8,0,4.8]:
            s=adult[(int((z+6)*10)+int(x+5))%len(adult)]
            parts.extend(instance(s,(x+rng.uniform(-.35,.35),z+rng.uniform(-.35,.35),0),5.0))
    for span in [14,24]:
        render(scene,cam,directory/f"forest_{span}.png",(0,0,.5),(17,-17,16.9),float(span),(540,960))
    remove_objects(parts)
(OUT/"mesh_metrics.json").write_text(json.dumps({"models":rows,"selected":selections,"errors":errors},indent=2))
print("A3_TREE_PREVIEW",len(selected),"packs",len(rows),"models",len(selections),"selected",flush=True)
if len(selected)<3: sys.exit(2)
