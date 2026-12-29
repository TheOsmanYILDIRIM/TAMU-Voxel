import numpy as np,json,zipfile,pathlib,io,struct,hashlib,collections
from scipy.spatial.transform import Rotation as R,Slerp
from PIL import Image
import argparse
parser=argparse.ArgumentParser();parser.add_argument('source',type=pathlib.Path);parser.add_argument('old_animation',type=pathlib.Path);parser.add_argument('output',type=pathlib.Path);args=parser.parse_args();P=args.output;P.mkdir(parents=True,exist_ok=True);src=args.source; b=src.read_bytes();n=struct.unpack_from('<I',b,12)[0];doc=json.loads(b[20:20+n]);buf=b[28+n:]
def acc(i):
 a=doc['accessors'][i];v=doc['bufferViews'][a['bufferView']];d={5126:'<f4',5123:'<u2',5125:'<u4',5121:'u1'}[a['componentType']];k={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']];assert 'byteStride' not in v
 return np.frombuffer(buf,d,count=a['count']*k,offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,k).copy()
p=doc['meshes'][0]['primitives'][0];at=p['attributes'];pos=acc(at['POSITION']);normal=acc(at['NORMAL']);uv=acc(at['TEXCOORD_0']);joints=acc(at['JOINTS_0']).astype('<i4');weights=acc(at['WEIGHTS_0']).astype('<f4');faces=acc(p['indices']).reshape(-1,3).astype('<i4');assert len(faces)==556
skin=doc['skins'][0];nodes=skin['joints'];lookup={n:i for i,n in enumerate(nodes)};parents=[-1]*len(nodes)
for i,node in enumerate(nodes):
 for c in doc['nodes'][node].get('children',[]):
  if c in lookup:parents[lookup[c]]=i
assert all(p<i for i,p in enumerate(parents));names=[doc['nodes'][i]['name'] for i in nodes]
inv=acc(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1).astype(float);glob=np.linalg.inv(inv);rest=[]
for i,p in enumerate(parents):rest.append(glob[i] if p<0 else np.linalg.inv(glob[p])@glob[i])
rest=np.array(rest);assert np.max(np.abs(np.linalg.det(rest[:,:3,:3])-1))<1e-4
# Convert +Z source to +X legacy source, keep physical length equal to existing actor, preserve proportions.
scale=2*1.0855116/(pos[:,2].max()-pos[:,2].min());Q=R.from_euler('y',90,degrees=True).as_matrix();C=np.eye(4);C[:3,:3]=Q*scale
pos=(pos@Q.T*scale).astype('<f4');normal=(normal@Q.T).astype('<f4');normal/=np.linalg.norm(normal,axis=1)[:,None];faces=faces[:,[0,2,1]]
# local child translations scaled, root rotation and translation converted; bind transforms retain orthonormal bases.
def converted(m,i):
 m=m.copy();m[:3,3]*=scale
 if parents[i]<0:m[:3,:3]=Q@m[:3,:3];m[:3,3]=Q@m[:3,3]
 return m
def pose7(m):return np.r_[m[:3,3],R.from_matrix(m[:3,:3]).as_quat()]
rest_new=np.array([converted(m,i) for i,m in enumerate(rest)]);rest7=np.array([pose7(m) for m in rest_new]);grest=[]
for i,m in enumerate(rest_new):grest.append(m if parents[i]<0 else grest[parents[i]]@m)
newinv=np.linalg.inv(grest)
# sample exact original clip schedule (candidate GLB starts at 1/30 second).
old=zipfile.ZipFile(args.old_animation);oldm=json.loads(old.read('manifest.json'));clips=oldm['clips'];bank=[];deformed=[];mins={};maxscale=0
for name,c in clips.items():
 a=next(x for x in doc['animations'] if x['name']==name);times=np.linspace(0,c['duration'],c['count'])+1/30;vals={}
 for ch in a['channels']:
  s=a['samplers'][ch['sampler']];t=acc(s['input']).ravel();v=acc(s['output']);k=ch['target']['path'];i=lookup[ch['target']['node']];tt=np.clip(times,t[0],t[-1]);interp=s.get('interpolation','LINEAR');assert interp in ('LINEAR','STEP')
  if interp=='STEP':v=v[np.clip(np.searchsorted(t,tt+1e-7,side='right')-1,0,len(t)-1)]
  elif k=='rotation':v=Slerp(t,R.from_quat(v))(tt).as_quat() if len(t)>1 else np.repeat(v,len(tt),axis=0)
  else:v=np.stack([np.interp(tt,t,v[:,q]) for q in range(v.shape[1])],axis=1)
  if k=='scale':maxscale=max(maxscale,float(np.max(abs(v-1))))
  vals[i,k]=v
 for t in range(c['count']):
  local=[];global_pose=[]
  for i in range(len(nodes)):
   m=np.eye(4);m[:3,:3]=R.from_quat(vals[i,'rotation'][t]).as_matrix();m[:3,3]=vals[i,'translation'][t];m=converted(m,i);local.append(pose7(m));global_pose.append(m if parents[i]<0 else global_pose[parents[i]]@m)
  bank.append(local);skinmat=np.array(global_pose)@newinv;hp=np.c_[pos,np.ones(len(pos))];out=np.einsum('nkij,nj,nk->ni',skinmat[joints],hp,weights)[:,:3];deformed.append(out)
 mins[name]=[float(np.min(np.array(deformed[-c['count']:])[:,:,1]))*0.5,float(np.max(np.array(deformed[-c['count']:])[:,:,1]))*0.5]
assert maxscale<1e-4,maxscale
bank=np.array(bank,'<f4');deformed=np.array(deformed);assert bank.shape==(568,24,7);assert np.isfinite(deformed).all()
# Exact attribute dedup including weights/skin joints, no changes to corner data.
attr=np.concatenate([pos,normal,uv,joints.astype(np.float32),weights],axis=1);_,first,remap=np.unique(attr,axis=0,return_index=True,return_inverse=True);f2=remap[faces].astype('<i4');assert np.array_equal(attr[faces],attr[first][f2]);pos=pos[first];normal=normal[first];uv=uv[first];joints=joints[first];weights=weights[first];deformed=deformed[:,first]
# Preserve actual source texture, matte policy, no normal map.
iv=doc['bufferViews'][doc['images'][0]['bufferView']];im=Image.open(io.BytesIO(buf[iv['byteOffset']:iv['byteOffset']+iv['byteLength']])).convert('RGB');bio=io.BytesIO();im.save(bio,format='WEBP',lossless=True);tex=bio.getvalue();owners=joints[np.arange(len(joints)),weights.argmax(1)].astype('<i4');
manifest={'version':3,'revision':'hy3d_556_candidate','vertex_count':len(pos),'triangles':556,'part_keys':names,'texture_size':im.width,'normal_map':False,'bounds_min':pos.min(0).tolist(),'bounds_max':pos.max(0).tolist(),'axis':'+X forward, +Y up, clockwise','source_sha256':hashlib.sha256(b).hexdigest()}
with zipfile.ZipFile(P/'yosun_gezgincigi_v3.zip','w',zipfile.ZIP_DEFLATED) as z:
 for k,v in [('manifest.json',json.dumps(manifest)),('positions.f32',pos.tobytes()),('normals.f32',normal.tobytes()),('uv.f32',uv.tobytes()),('indices.i32',f2.tobytes()),('part_indices.i32',owners.tobytes()),('skin.webp',tex)]:z.writestr(zipfile.ZipInfo(k,(2026,12,29,0,0,0)),v,compress_type=zipfile.ZIP_DEFLATED)
meta={'version':2,'rest_sha256':hashlib.sha256((P/'yosun_gezgincigi_v3.zip').read_bytes()).hexdigest(),'vertex_count':len(pos),'triangles':556,'bone_count':24,'frame_count':568,'fps':30,'names':names,'parents':parents,'part_to_bone':list(range(24)),'rest_local':rest7.tolist(),'clips':clips,'bounds_min':deformed.min((0,1)).tolist(),'bounds_max':deformed.max((0,1)).tolist(),'axis':'+X forward; +Y up','source_sha256':hashlib.sha256(b).hexdigest()}
with zipfile.ZipFile(P/'yosun_gezgincigi_v3_animation.zip','w',zipfile.ZIP_DEFLATED) as z:
 for k,v in [('manifest.json',json.dumps(meta)),('poses.f32',bank.tobytes()),('joints.i32',joints.tobytes()),('weights.f32',weights.tobytes()),('LICENSE_Naturalist',old.read('LICENSE_Naturalist'))]:z.writestr(zipfile.ZipInfo(k,(2026,12,29,0,0,0)),v,compress_type=zipfile.ZIP_DEFLATED)
ix=np.linspace(0,len(pos)-1,64).round().astype(int);samples=[]
for name,c in clips.items():
 for k in [0,c['count']//2,c['count']-(2 if c['loop'] else 1)]:samples.append({'clip':name,'t':k/30,'points':deformed[c['start']+k,ix].tolist()})
np.savez_compressed(P/'yosun_poses.npz',deformed=deformed,faces=f2,uv=uv)
(P/'c04_v3_pose_fixture.json').write_text(json.dumps({'indices':ix.tolist(),'samples':samples}));report={'verts':len(pos),'triangles':len(f2),'bones':24,'frames':568,'size':im.size,'source_scale':float(scale),'physical_rest_extent':((pos.max(0)-pos.min(0))*0.5).tolist(),'physical_clip_y_range':mins,'max_scale_difference':maxscale,'rest_sha':meta['rest_sha256'],'anim_sha':hashlib.sha256((P/'yosun_gezgincigi_v3_animation.zip').read_bytes()).hexdigest()};(P/'yosun_candidate_report.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
