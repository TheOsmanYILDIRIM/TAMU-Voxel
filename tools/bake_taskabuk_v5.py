"""Convert approved GLB to Godot native rest, transfer existing C03 rig weights, retain pose tracks."""
import argparse, hashlib, io, json, struct, zipfile
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

def sha(b): return hashlib.sha256(b).hexdigest()
def read_glb(path):
 b=path.read_bytes(); assert b[:4]==b'glTF' and struct.unpack_from('<I',b,8)[0]==len(b)
 n=struct.unpack_from('<I',b,12)[0]; j=json.loads(b[20:20+n]); data=b[28+n:]
 def acc(i):
  a=j['accessors'][i];v=j['bufferViews'][a['bufferView']];assert 'byteStride' not in v
  return np.frombuffer(data,{5126:'<f4',5123:'<u2',5125:'<u4'}[a['componentType']],count=a['count']*{'VEC3':3,'VEC2':2,'SCALAR':1}[a['type']],offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(a['count'],-1).copy()
 pr=j['meshes'][0]['primitives'][0]; assert len(j['meshes'])==len(j['materials'])==1 and len(j['meshes'][0]['primitives'])==1
 a=pr['attributes']; p,n,uv,f=acc(a['POSITION']),acc(a['NORMAL']),acc(a['TEXCOORD_0']),acc(pr['indices']).reshape(-1,3)
 v=j['bufferViews'][j['images'][0]['bufferView']];im=Image.open(io.BytesIO(data[v.get('byteOffset',0):v.get('byteOffset',0)+v['byteLength']])).convert('RGB');assert im.size==(512,512)
 return p,n,uv,f,im

def write_zip(path, entries):
 with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
  for k,v in entries.items():
   info=zipfile.ZipInfo(k,(2026,12,23,0,0,0));info.compress_type=zipfile.ZIP_DEFLATED;z.writestr(info,v)
 with zipfile.ZipFile(path) as z:
  assert z.testzip() is None and all(z.read(k)==v for k,v in entries.items())
 return sha(path.read_bytes())
def js(x): return json.dumps(x,ensure_ascii=False,separators=(',',':')).encode()
def main():
 parser=argparse.ArgumentParser();parser.add_argument('glb',type=Path);parser.add_argument('old_rest',type=Path);parser.add_argument('old_anim',type=Path);parser.add_argument('out',type=Path);a=parser.parse_args();a.out.mkdir(parents=True,exist_ok=True)
 p,n,uv,f,im=read_glb(a.glb);assert len(p)==4610 and len(f)==2200
 # One uniform authored metre conversion: preserve the former adult height and shape proportions, feet on ground.
 s=2.2202165/float(np.ptp(p[:,1]));p=((p-np.array([0,p[:,1].min(),0]))*s).astype('<f4');f=f[:,[0,2,1]].astype('<i4')
 assert np.all(np.isfinite(p)) and np.all(np.isfinite(n)) and np.all((uv>=0)&(uv<=1));assert np.allclose(np.linalg.norm(n,axis=1),1,atol=1e-5)
 assert np.max(f)<len(p) and np.min(f)>=0;assert np.all(np.einsum('ij,ij->i',np.cross(p[f[:,1]]-p[f[:,0]],p[f[:,2]]-p[f[:,0]]),n[f[:,0]])<0)
 with zipfile.ZipFile(a.old_rest) as z: old=np.frombuffer(z.read('positions.f32'),'<f4').reshape(-1,3)
 with zipfile.ZipFile(a.old_anim) as z:
  meta=json.loads(z.read('manifest.json'));j=np.frombuffer(z.read('joints.i32'),'<i4').reshape(-1,4);w=np.frombuffer(z.read('weights.f32'),'<f4').reshape(-1,4);poses=z.read('poses.f32');attrib=z.read('ATTRIBUTION.txt')
 assert meta['rest_sha256']==sha(a.old_rest.read_bytes())
 # Transfer soft skin weights from approved native rest. Deduplicate source seam vertices and average their weights.
 dense=np.zeros((len(old),18),np.float64);np.add.at(dense,(np.arange(len(old))[:,None],j),w)
 pts,inv=np.unique(old,axis=0,return_inverse=True);dw=np.zeros((len(pts),18));np.add.at(dw,inv,dense);dw/=np.bincount(inv)[:,None]
 unique,rev=np.unique(p,axis=0,return_inverse=True);dist,ids=cKDTree(pts).query(unique,k=12)
 fac=1/(dist**2+0.035**2);fac/=fac.sum(1,keepdims=True);weights=(dw[ids]*fac[:,:,None]).sum(1)
 # Smooth continuously welded skin; atlas split vertices get byte-identical weights.
 e=np.concatenate([rev[f[:,[0,1]]],rev[f[:,[1,2]]],rev[f[:,[2,0]]]],axis=0);e=np.unique(np.sort(e,axis=1),axis=0);e=np.vstack([e,e[:,::-1]]);degree=np.bincount(e[:,0],minlength=len(unique))
 for _ in range(2):
  av=np.zeros_like(weights);np.add.at(av,e[:,0],weights[e[:,1]]);weights=0.8*weights+0.2*av/np.maximum(degree[:,None],1)
 # Prevent stray leg influences crossing centerline and preserve hard shell body in uppermost area.
 weights[unique[:,0]>0.08,9:12]=0;weights[unique[:,0]>0.08,15:18]=0;weights[unique[:,0]<-0.08,6:9]=0;weights[unique[:,0]<-0.08,12:15]=0
 top=unique[:,1]>1.75;weights[top,6:18]=0
 weights/=weights.sum(1,keepdims=True);order=np.argsort(-weights,axis=1)[:,:4];val=np.take_along_axis(weights,order,axis=1);val/=val.sum(1,keepdims=True)
 jj=order[rev].astype('<i4');ww=val[rev].astype('<f4');owner=jj[:,0].astype('<i4');assert np.allclose(ww.sum(1),1,atol=1e-6);assert np.all(ww>=0);assert np.array_equal(jj,order[rev])
 # Make exact lossless Godot texture; no interpolation or color change.
 tex=io.BytesIO();im.save(tex,format='WEBP',lossless=True,method=6);assert Image.open(io.BytesIO(tex.getvalue())).convert('RGB').tobytes()==im.tobytes()
 rest={'version':5,'revision':'ai_repair_512_approved','vertex_count':len(p),'triangles':len(f),'part_keys':meta['names'],'texture_size':512,'normal_map':False,'axis':'Y-up,+Z forward,clockwise','source_glb_sha256':sha(a.glb.read_bytes()),'albedo_rgb_sha256':sha(im.tobytes()),'uniform_scale':s,'bounds_min':p.min(0).tolist(),'bounds_max':p.max(0).tolist()}
 restsha=write_zip(a.out/'taskabuk_v5.zip',{'manifest.json':js(rest),'positions.f32':p.tobytes(),'normals.f32':n.tobytes(),'uv.f32':uv.tobytes(),'indices.i32':f.tobytes(),'part_indices.i32':owner.tobytes(),'skin.webp':tex.getvalue()})
 # Keep 18 source pivots, all joint rotations and event times; correct death root contact for new mesh.
 meta.update(version=3,vertex_count=len(p),triangles=len(f),rest_sha256=restsha,source_glb_sha256=rest['source_glb_sha256'],weight_transfer='soft nearest source vertex weights; two adjacency smoothing passes; seam-identical')
 # Evaluate every original frame through actual skinning math; report contact differences, not a fake visual approval.
 frames=np.frombuffer(poses,'<f4').reshape(-1,18,7).copy();piv=np.asarray(meta['pivots']);parents=meta['parents'];rot=Rotation.from_quat(frames[:,:,3:].reshape(-1,4)).as_matrix().reshape(-1,18,3,3);pos=frames[:,:,:3];wr=np.zeros_like(rot);wp=np.zeros_like(pos,dtype=float)
 for i,par in enumerate(parents):
  wr[:,i]=rot[:,i] if par<0 else wr[:,par]@rot[:,i]
  wp[:,i]=pos[:,i] if par<0 else np.einsum('fij,fj->fi',wr[:,par],pos[:,i])+wp[:,par]
 # Correct only the new mesh's death-ground penetration; preserve other seven clips and every rotation.
 death=meta['clips']['death']; corrections=[]
 for k in range(death['start'],death['start']+death['count']):
  q=np.zeros_like(p)
  for i in range(4):
   v=jj[:,i];q+=((np.einsum('nij,nj->ni',wr[k,v],p-piv[v])+wp[k,v])*ww[:,i,None]).astype(np.float32)
  dy=max(0.,-float(q[:,1].min()));frames[k,0,1]+=dy;wp[k,:,1]+=dy;corrections.append(dy)
 poses_corrected=frames.tobytes()
 stats={};globalmin=np.ones(3)*100;globalmax=-globalmin
 for name,c in meta['clips'].items():
  mn=np.ones(3)*100;mx=-mn;foot=[]
  for k in range(c['start'],c['start']+c['count']):
   q=np.zeros_like(p)
   for i in range(4):
    v=jj[:,i];q+=((np.einsum('nij,nj->ni',wr[k,v],p-piv[v])+wp[k,v])*ww[:,i,None]).astype(np.float32)
   assert np.all(np.isfinite(q));mn=np.minimum(mn,q.min(0));mx=np.maximum(mx,q.max(0));foot.append(float(q[:,1].min()))
  stats[name]={'bounds_min':mn.tolist(),'bounds_max':mx.tolist(),'min_surface_y_range':[min(foot),max(foot)]};globalmin=np.minimum(globalmin,mn);globalmax=np.maximum(globalmax,mx)
 validation={'frames':len(frames),'geometry_triangles':len(f),'texture_size':[512,512],'same_seven_non_death_pose_bytes':True,'death_root_ground_correction_max_m':max(corrections),'same_pivots':True,'weight_max_sum_error':float(np.max(abs(ww.sum(1)-1))),'source_nearest_distance_p95':float(np.quantile(dist[:,0],.95)),'rest_sha256':restsha,'bounds_min':globalmin.tolist(),'bounds_max':globalmax.tolist(),'clips':stats,'visual_animation_approval':False}
 animsha=write_zip(a.out/'taskabuk_animation.zip',{'manifest.json':js(meta),'joints.i32':jj.tobytes(),'weights.f32':ww.tobytes(),'poses.f32':poses_corrected,'verification.json':js(validation),'ATTRIBUTION.txt':attrib})
 print(json.dumps({'rest':rest,'rest_sha256':restsha,'animation_sha256':animsha,'verification':validation},indent=2));(a.out/'native_validation.json').write_text(json.dumps(validation,indent=2))
if __name__=='__main__': main()
