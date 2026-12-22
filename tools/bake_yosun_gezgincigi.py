"""Convert approved C04 source to native Godot skin transforms; no authored motion changes."""
import argparse,hashlib,io,json,zipfile
from pathlib import Path
import numpy as np
from scipy.spatial.transform import Rotation as R
REST_SHA='d5180a875a890896081a678eed398d5f9ffaea25a194aae001d1d080b50fd259'
SOURCE_SHA='8109ffd27913797d09b961ba56e6067bebde40fdc1398ab9695a56060aadc0c0'
def sha(b):return hashlib.sha256(b).hexdigest()
def mat(q):return R.from_quat(q.reshape(-1,4)).as_matrix().reshape(q.shape[:-1]+(3,3))
def quat(m):return R.from_matrix(m.reshape(-1,3,3)).as_quat().reshape(m.shape[:-2]+(4,))
def nlerp(a,b,t):
 b=np.where(np.sum(a*b,axis=-1,keepdims=True)<0,-b,b);q=(1-t)*a+t*b;return q/np.linalg.norm(q,axis=-1,keepdims=True)
def slerp(a,b,t):
 dot=np.sum(a*b,axis=-1,keepdims=True);b=np.where(dot<0,-b,b);theta=np.arccos(np.abs(dot).clip(0,1));s=np.sin(theta);return np.where(s<1e-7,nlerp(a,b,t),(np.sin((1-t)*theta)*a+np.sin(t*theta)*b)/np.maximum(s,1e-9))
def main():
 p=argparse.ArgumentParser();p.add_argument('rest',type=Path);p.add_argument('source',type=Path);p.add_argument('output',type=Path);a=p.parse_args();assert sha(a.rest.read_bytes())==REST_SHA and sha(a.source.read_bytes())==SOURCE_SHA
 with zipfile.ZipFile(a.rest) as z,zipfile.ZipFile(a.source) as s:
  assert z.testzip() is None and s.testzip() is None
  meta=json.loads(z.read('manifest.json'));parts=json.loads(z.read('parts.json'));V=np.frombuffer(z.read('positions.f32'),'<f4').reshape(-1,3);O=np.frombuffer(z.read('part_indices.i32'),'<i4');assert len(parts)==103 and V.shape==(7004,3) and meta['triangles']==3276
  m=np.load(io.BytesIO(s.read('c04_attack/motion.npz')),allow_pickle=False);W=m['world'].astype(float);L=m['local'].astype(float);base=np.load(io.BytesIO(s.read('c04_attack/base_motion.npz')),allow_pickle=False);clips=json.loads(s.read('c04_attack/clips.json'));c=clips['defend'];keep=np.r_[0:c['start'],c['start']+c['count']:len(W)];assert np.array_equal(W[keep],base['world'][keep]) and np.array_equal(L[keep],base['local'][keep]) and W.shape==L.shape==(568,103,4,4);lic=s.read('c04_attack/LICENSE_Naturalist')
 P=[i['parent'] for i in parts];rl=np.repeat(np.eye(4)[None],103,0);rl[:,:3,:3]=mat(np.array([i['local_rotation_xyzw'] for i in parts]));rl[:,:3,3]=[i['local_translation'] for i in parts];order=[]
 def visit(i,stack=()):
  assert i not in stack
  if i in order:return
  if P[i]>=0:visit(P[i],stack+(i,))
  order.append(i)
 for i in range(103):visit(i)
 def fk(local):
  w=np.empty_like(local)
  for i in order:w[...,i,:,:]=w[...,P[i],:,:]@local[...,i,:,:] if P[i]>=0 else local[...,i,:,:]
  return w
 inv=np.linalg.inv(fk(rl));assert np.max(np.abs(fk(L)@inv-W))<3e-6
 delta=np.linalg.inv(rl)@L;dq=quat(delta[:,:,:3,:3]);dt=delta[:,:,:3,3]
 def exact(i,j,t):
  d=np.repeat(np.eye(4)[None],103,0);d[:,:3,:3]=mat(nlerp(dq[i],dq[j],t));d[:,:3,3]=(1-t)*dt[i]+t*dt[j];return fk(rl@d)@inv
 def vertices(w):return np.einsum('vij,vj->vi',w[O,:3,:3],V)+w[O,:3,3]
 # Preserve all 103 local transforms; independent global interpolation was rejected.
 rest=fk(rl);remap={old:new for new,old in enumerate(order)};mapping=[remap[i] for i in range(103)]
 # Bake the original local transform, with parent order for Godot. The rest matrices
 # are also stored as local position/quaternion; inverse world rests are bind poses.
 values=np.concatenate([L[:,:, :3,3],quat(L[:,:,:3,:3])],axis=-1)[:,order].astype('<f4')
 q=values[:,:,3:].astype(float);q/=np.linalg.norm(q,axis=-1,keepdims=True);t=values[:,:,:3].astype(float)
 mn=np.full(3,np.inf);mx=-mn;err=0.;floor=1.;gap=10.;checks={};jl=np.isin(O,[i for i,p in enumerate(parts) if p['name'].startswith('C04_mandible_L_claw')]);jr=np.isin(O,[i for i,p in enumerate(parts) if p['name'].startswith('C04_mandible_R_claw')]);keyerr=0.;samples=0
 for name,c in clips.items():
  lo=c['start'];n=c['count'];ce=0.;cf=1.
  if c['loop']:assert np.max(np.abs(L[lo]-L[lo+n-1]))<3e-6
  for k in range(n):
   i=lo+k;j=min(i+1,lo+n-1)
   for f in ([0,.25,.5,.75] if i!=j else [0]):
    local=np.repeat(np.eye(4)[None],103,0);local[:,:3,:3]=mat(nlerp(q[i],q[j],f))[mapping];local[:,:3,3]=((1-f)*t[i]+f*t[j])[mapping];w=fk(local)@inv;vp=vertices(w);expected=vertices(exact(i,j,f));ce=max(ce,float(np.max(np.linalg.norm(vp-expected,axis=1))));cf=min(cf,float(vp[:,1].min()));mn=np.minimum(mn,vp.min(0));mx=np.maximum(mx,vp.max(0));samples+=1
    if f==0:keyerr=max(keyerr,float(np.max(np.abs(w-W[i]))))
    if name=='defend':gap=min(gap,float(vp[jr,2].min()-vp[jl,2].max()))
  err=max(err,ce);floor=min(floor,cf);checks[name]={'max_vertex_error_m':ce,'min_y_m':cf}
 print('AUDIT',err,floor,gap,flush=True);assert err<3e-6 and keyerr<3e-6 and floor>-.004 and gap>0
 manifest=dict(version=1,id='C04',rest_sha256=REST_SHA,source_sha256=SOURCE_SHA,vertex_count=7004,triangles=3276,part_count=103,bone_count=103,names=[parts[i]['name'] for i in order],parents=[remap[P[i]] if P[i]>=0 else -1 for i in order],part_to_bone=mapping,rest_local=np.concatenate([rl[:,:3,3],quat(rl[:,:3,:3])],axis=-1)[order].tolist(),frame_count=len(values),fps=30,clips=clips,bounds_min=(mn-.01).tolist(),bounds_max=(mx+.01).tolist(),axis='+X forward; +Y up',normal_map=False,texture_size=256,pose_layout='tx ty tz qx qy qz qw; parent-local; shortest-path normalized linear quaternion')
 report=dict(source_key_matrix_max_error=keyerr,vertex_max_error_m=err,min_ground_m=floor,min_opposing_claw_gap_m=gap,clip_checks=checks,original_part_count=103,runtime_bones=103,frames=len(values),samples_checked=samples)
 with zipfile.ZipFile(a.output,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
  for name,data in [('manifest.json',json.dumps(manifest,separators=(',',':')).encode()),('poses.f32',values.tobytes()),('LICENSE_Naturalist',lic),('validation.json',json.dumps(report,indent=2).encode())]:
   zi=zipfile.ZipInfo(name,(2026,12,22,0,0,0));zi.compress_type=zipfile.ZIP_DEFLATED;z.writestr(zi,data,compresslevel=9)
 with zipfile.ZipFile(a.output) as z:assert z.testzip() is None and z.read('poses.f32')==values.tobytes()
 print(json.dumps(report,indent=2));print('ZIP',a.output.stat().st_size,sha(a.output.read_bytes()))
if __name__=='__main__':main()
