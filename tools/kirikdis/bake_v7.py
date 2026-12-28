"""Offline V7 mesh bake; use Blender 4.5.13 in background, original V6 motion unchanged.
Usage: blender -b -t 2 --python bake_v7.py -- original.glb approved_v7.glb out.zip
"""
import bpy, numpy as np, sys, json, struct, pathlib, hashlib, zipfile, zlib, math
from mathutils import Vector
args=sys.argv[sys.argv.index('--')+1:]; oldpath,newpath,out=map(pathlib.Path,args)
OLD='39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3'
NEW='e4ec07737b1bddfd2df0cc03b76d81ccf69065da04063fba75d841fb9755ee64'
class GLB:
 def __init__(self,path,sha):
  raw=path.read_bytes();assert hashlib.sha256(raw).hexdigest()==sha
  magic,ver,total,l=struct.unpack_from('<4I',raw);assert (magic,ver,total)==(0x46546c67,2,len(raw));self.j=json.loads(raw[20:20+l]);self.bin=raw[28+l:]
 def view(self,i):
  v=self.j['bufferViews'][i];off=v.get('byteOffset',0);return self.bin[off:off+v['byteLength']]
 def acc(self,i):
  a=self.j['accessors'][i];v=self.j['bufferViews'][a['bufferView']];n={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']];dt=np.dtype({5126:'<f4',5121:'u1',5123:'<u2',5125:'<u4'}[a['componentType']]);assert 'sparse' not in a and v.get('byteStride',dt.itemsize*n)==dt.itemsize*n
  return np.frombuffer(self.view(a['bufferView']),dtype=dt,count=a['count']*n,offset=a.get('byteOffset',0)).reshape(-1,n).copy()
 def image(self,texture):
  b=self.view(self.j['images'][self.j['textures'][texture]['source']]['bufferView']);assert b[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack_from('>2I',b,16)==(512,512);return b
 def rig(self):
  sk=self.j['skins'][0];ids=sk['joints'];mp={v:k for k,v in enumerate(ids)};nodes=self.j['nodes'];names=[nodes[i]['name'] for i in ids];parents=[-1]*len(ids)
  for k,i in enumerate(ids):
   for ch in nodes[i].get('children',[]):
    if ch in mp:parents[mp[ch]]=k
  rest=np.array([nodes[i].get('translation',[0,0,0]) for i in ids],dtype=np.float64)
  assert all(np.max(abs(np.array(nodes[i].get('rotation',[0,0,0,1]))-[0,0,0,1]))<1e-6 and np.max(abs(np.array(nodes[i].get('scale',[1,1,1]))-1))<1e-6 for i in ids)
  return ids,mp,names,parents,rest
old=GLB(oldpath,OLD);new=GLB(newpath,NEW)
ids,mp,names,parents,rest=old.rig();ni,nm,nn,np_,nr=new.rig();K=len(names);assert K==38 and set(nn)==set(names); reorder=np.array([nn.index(n) for n in names]); remap=np.array([names.index(n) for n in nn],dtype=np.int32); assert all(parents[i]==(-1 if np_[k]<0 else remap[np_[k]]) for i,k in enumerate(reorder)) and np.max(abs(rest-nr[reorder]))<1e-6
assert np.max(abs(old.acc(old.j['skins'][0]['inverseBindMatrices'])-new.acc(new.j['skins'][0]['inverseBindMatrices'])[reorder]))<1e-6
prim=new.j['meshes'][0]['primitives'][0];a=prim['attributes'];p=new.acc(a['POSITION']);n=new.acc(a['NORMAL']);uv=new.acc(a['TEXCOORD_0']);joints=remap[new.acc(a['JOINTS_0']).astype('<i4')].astype('<i4');w=new.acc(a['WEIGHTS_0']);idx=new.acc(prim['indices']).astype('<i4').reshape(-1,3);V=len(p);assert (V,len(idx))==(1573,915);assert np.isfinite(p).all() and np.isfinite(n).all() and np.isfinite(uv).all() and ((uv>=0)&(uv<=1)).all();assert np.max(abs(w.sum(1)-1))<1e-4 and (w>=0).all() and joints.min()>=0 and joints.max()<K and idx.min()>=0 and idx.max()<V
# MikkTSpace tangents generated from the exact indexed GLB geometry, using Blender UV convention.
mesh=bpy.data.meshes.new('KirikdisV7Exact');mesh.from_pydata(p.tolist(),[],idx.tolist());mesh.update();
for poly in mesh.polygons:poly.use_smooth=True
mesh.normals_split_custom_set_from_vertices(n.tolist());layer=mesh.uv_layers.new(name='UVMap');
for l in mesh.loops: layer.data[l.index].uv=(float(uv[l.vertex_index,0]),1-float(uv[l.vertex_index,1]))
mesh.calc_tangents(uvmap='UVMap');groups=[[] for _ in range(V)];original_indices=list(range(V));t=[None]*V;new_idx=idx.copy().reshape(-1);fallback=[];valid={}
for l in mesh.loops:
 val=np.array([*l.tangent,-l.bitangent_sign],dtype='<f4');assert np.isfinite(val).all()
 if np.linalg.norm(val[:3])>.99:valid.setdefault(l.vertex_index,val)
for l in mesh.loops:
 i=l.vertex_index;val=np.array([*l.tangent,-l.bitangent_sign],dtype='<f4')
 length=np.linalg.norm(val[:3]);
 if length<.99:
  tri=idx[l.index//3];q=uv[tri];uvarea=abs(np.linalg.det(np.stack([q[1]-q[0],q[2]-q[0]])));assert uvarea<1e-7,(i,uvarea)
  if i in valid:val=valid[i].copy()
  else:
   normal=n[i]/np.linalg.norm(n[i]);axis=np.eye(3)[np.argmin(abs(normal))];vec=np.cross(axis,normal);val=np.array([*(vec/np.linalg.norm(vec)),1],dtype='<f4')
  fallback.append((l.index,float(uvarea)))
 else:val[:3]/=length
 candidate=next((g for g in groups[i] if np.linalg.norm(t[g]-val)<1e-3),None)
 if candidate is None:
  candidate=i if not groups[i] else len(t)
  if candidate==i:t[i]=val
  else:t.append(val);original_indices.append(i)
  groups[i].append(candidate)
 new_idx[l.index]=candidate
assert all(x is not None for x in t)
p,n,uv,joints,w=[x[original_indices] for x in (p,n,uv,joints,w)];t=np.asarray(t,dtype='<f4');idx=new_idx.reshape(-1,3);V=len(p);print('MikkTSpace split vertex count',V,'fallback zero-UV-area corners',fallback,flush=True)
# Exact V6 source frame grid and bone order. Quaternion normalization matches original baker.
poses=[];clips={};start=0
for anim in old.j['animations']:
 ts=old.acc(anim['samplers'][0]['input']).reshape(-1);N=len(ts);tracks=[{} for _ in ids]
 for c in anim['channels']:
  s=anim['samplers'][c['sampler']];assert s['input']==anim['samplers'][0]['input'];tracks[mp[c['target']['node']]][c['target']['path']]=old.acc(s['output'])
 block=np.empty((N,K,7),dtype='<f4')
 for k in range(K):
  block[:,k,:3]=tracks[k]['translation'];q=tracks[k]['rotation'].astype(np.float64);block[:,k,3:]=q/np.linalg.norm(q,axis=1,keepdims=True)
 poses.append(block);clips[anim['name'].lower()]={'start':start,'count':N,'duration':float(ts[-1]),'loop':anim['name'] in ('Idle','Walk','Run')};start+=N
bank=np.concatenate(poses);assert start==1195 and zlib.crc32(bank.tobytes())==3012800483
# Keep old motion unchanged, calculate conservative bounds and fresh skinning fixtures using new geometry.
gr=rest.copy();
for k,pa in enumerate(parents):
 if pa>=0:gr[k]+=gr[pa]
def qrot(q,v):
 q=np.broadcast_to(q,v.shape[:-1]+(4,));t=2*np.cross(q[...,:3],v);return v+q[...,3:]*t+np.cross(q[...,:3],t)
def qmul(a,b):
 return np.r_[a[3]*b[:3]+b[3]*a[:3]+np.cross(a[:3],b[:3]),a[3]*b[3]-np.dot(a[:3],b[:3])]
lo=np.full(3,np.inf);hi=np.full(3,-np.inf);fi=[];sample=np.floor(np.linspace(0,V-1,17)+0.5).astype(int)
for name,c in clips.items():
 for f in range(c['count']):
  frame=bank[c['start']+f].astype(np.float64);gp=frame[:,:3].copy();gq=frame[:,3:].copy()
  for k,pa in enumerate(parents):
   if pa>=0:gp[k]=gp[pa]+qrot(gq[pa],gp[k]);gq[k]=qmul(gq[pa],gq[k])
  v=(qrot(gq[joints],p[:,None,:]-gr[joints])+gp[joints])*w[:,:,None];v=v.sum(1);lo=np.minimum(lo,v.min(0));hi=np.maximum(hi,v.max(0))
  if f in (0,c['count']//2,c['count']-1):fi.append({'clip':name,'t':f*c['duration']/(c['count']-1),'points':v[sample].tolist()})
mat=new.j['materials'][0];albedo=new.image(mat['pbrMetallicRoughness']['baseColorTexture']['index']);normal=new.image(mat['normalTexture']['index'])
manifest={'version':2,'source_sha256':NEW,'motion_source_sha256':OLD,'vertices':V,'triangles':len(idx),'bones':K,'names':names,'parents':parents,'rest':rest.tolist(),'frames':start,'clips':clips,'bounds_min':(lo-.12).tolist(),'bounds_max':(hi+.12).tolist(),'fixture':{'indices':sample.tolist(),'samples':fi}}
entries={'manifest.json':json.dumps(manifest,separators=(',',':')).encode(),'positions.f32':p.astype('<f4').tobytes(),'normals.f32':n.astype('<f4').tobytes(),'uv.f32':uv.astype('<f4').tobytes(),'tangents.f32':t.tobytes(),'joints.i32':joints.tobytes(),'weights.f32':w.astype('<f4').tobytes(),'indices.i32':idx[:,[0,2,1]].astype('<i4').tobytes(),'poses.f32':bank.tobytes(),'skin.png':albedo,'normal.png':normal}
with zipfile.ZipFile(out,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
 for name,data in entries.items():z.writestr(zipfile.ZipInfo(name,date_time=(1980,1,1,0,0,0)),data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=6)
with zipfile.ZipFile(out) as z:assert z.testzip() is None and all(z.read(k)==v for k,v in entries.items())
print('BAKE_OK',V,len(idx),start,'pose_crc',zlib.crc32(bank.tobytes()),'zip_sha',hashlib.sha256(out.read_bytes()).hexdigest(),out.stat().st_size)
