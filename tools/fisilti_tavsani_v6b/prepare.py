"""C01 V6B authoring candidate. Does NOT replace the production pose bank."""
import sys, json, zipfile, hashlib, struct
from pathlib import Path
import numpy as np
from scipy.spatial.transform import Rotation

ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/"voxel3d/data/fisilti_tavsani_source.zip"
GLB=Path(__file__).with_name("approved_256.glb")
def prepare(dest):
    dest=Path(dest);dest.mkdir(parents=True,exist_ok=True)
    assert hashlib.sha256(SOURCE.read_bytes()).hexdigest()=="1d6a126ecfcbac35593517d28d5d0d44edae613bd2edacffdcb2e7f82913b537"
    with zipfile.ZipFile(SOURCE) as z:
        assert z.testzip() is None
        assert all(Path(n).name==n for n in z.namelist())
        z.extractall(dest)
    raw=GLB.read_bytes()
    assert hashlib.sha256(raw).hexdigest()=="7694be6bb2e0a0aafbe9574e89ea9b88cea22a70caa2786bd1bc608c3db1ec4d"
    n=struct.unpack_from("<I",raw,12)[0];j=json.loads(raw[20:20+n]);buf=raw[28+n:]
    pr=j["meshes"][0]["primitives"][0]
    def a(i):
        ac=j["accessors"][i];bv=j["bufferViews"][ac["bufferView"]]
        return np.frombuffer(buf,dtype={5123:"<u2",5125:"<u4",5126:"<f4"}[ac["componentType"]],count=ac["count"]*{"SCALAR":1,"VEC2":2,"VEC3":3}[ac["type"]],offset=bv.get("byteOffset",0)+ac.get("byteOffset",0)).reshape(ac["count"],-1).copy()
    V=a(pr["attributes"]["POSITION"])[:,[0,2,1]].astype(float)
    F=a(pr["indices"]).reshape(-1,3)[:,[0,2,1]]
    uv=a(pr["attributes"]["TEXCOORD_0"]);part=a(pr["attributes"]["_PART_ID"]).ravel()
    table=j["nodes"][0]["extras"]["part_table"];piv={p["name"]:np.array(p["translation"])[[0,2,1]] for p in table}
    assert len(V)==6003 and len(F)==3065 and len(table)==88
    old=np.load(dest/"mesh-1024-12.npz");names=list(map(str,old["part_names"]));P=old["parents"].copy();G=np.repeat(np.eye(4)[None],31,axis=0)
    mapping={"torso":"torso","chest":"torso","head":"head","muzzle":"muzzle","nose":"muzzle","jaw":"muzzle","tail":"tail"};pivotkeys={k:k for k in ("torso","head","muzzle","tail")}
    for side in ("l","r"):
        S=side.upper()
        for group,bone in [("brow","head"),("cheek","head"),("eye","head"),("organ_root","head"),("ear","ear_"+S),("shoulder","fore_upper_"+S),("fore_upper","fore_upper_"+S),("fore_shin","fore_lower_"+S),("fore_paw","fore_paw_"+S),("haunch","hind_thigh_"+S),("hind_thigh","hind_thigh_"+S),("hind_shin","hind_shin_"+S),("hind_paw","hind_paw_"+S)]:
            mapping[group+"_"+side]=bone
        for p,b in [("ear","ear_"+S),("fore_upper","fore_upper_"+S),("fore_shin","fore_lower_"+S),("fore_paw","fore_paw_"+S),("hind_thigh","hind_thigh_"+S),("hind_shin","hind_shin_"+S),("hind_paw","hind_paw_"+S)]:
            pivotkeys[b]=p+"_"+side
        for k,num in [("upper",1),("middle",2),("lower",3)]:
            bone=f"cheek_{S}_{num}";group=f"organ_{k}_{side}";mapping[group]=bone;pivotkeys[bone]=group
    B=np.array([names.index(mapping[p["semantic"]["rig_group"]]) for p in table])[part]
    for i,name in enumerate(names):
        G[i,:3,3]=piv[pivotkeys[name]] if name in pivotkeys else G[int(P[i]),:3,3]
    L=np.array([G[i] if p<0 else np.linalg.inv(G[p])@G[i] for i,p in enumerate(P)])
    H=V-G[B,:3,3]
    np.savez(dest/"mesh-1024-12.npz",vertices=V,triangles=F,uv=np.c_[uv[:,0],1-uv[:,1]],part_names=names,parents=P,rest_global=G,rest_local=L,vertex_bones=B,local_vertices=H)
    p=dest/"motion_v16.py";s=p.read_text();s=s[:s.index("for a,b,p in legs:")]+s[s.index("def smooth(t):"):]
    s=s.replace("root[2]-=.18*a","root[2]-=.09*a").replace("z=float(CURVES[mode][1](u))","z=float(CURVES[mode][1](u))*0.48 if float(CURVES[mode][1](u))<0 else float(CURVES[mode][1](u))")
    p.write_text(s)
    # These are temporary authoring sources. The legacy UV bake assumes old quads.
    # Do not invoke it with this replacement mesh.
    return dest
if __name__=="__main__":
    prepare(sys.argv[1])
