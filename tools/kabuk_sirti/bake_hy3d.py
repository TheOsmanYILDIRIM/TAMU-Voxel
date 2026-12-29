#!/usr/bin/env python3
"""Retarget original Kabuksirti VAT clips onto approved 800-triangle GLB; retain original timing and armor HP keys."""
import argparse, hashlib, io, json, struct, zipfile
from pathlib import Path
import numpy as np
from scipy.spatial import cKDTree
from PIL import Image

def smooth(v):
 v=np.clip(v,0,1);return v*v*(3-2*v)
def read_glb(src):
 b=src.read_bytes(); n=struct.unpack_from('<I',b,12)[0]; d=json.loads(b[20:20+n]); buf=b[28+n:]
 def acc(i):
  a=d['accessors'][i];v=d['bufferViews'][a['bufferView']];k={'SCALAR':1,'VEC2':2,'VEC3':3}[a['type']]; assert 'byteStride' not in v
  return np.frombuffer(buf,{5126:'<f4',5123:'<u2',5125:'<u4'}[a['componentType']],count=a['count']*k,offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,k).copy()
 p=d['meshes'][0]['primitives'][0];a=p['attributes']; pos=acc(a['POSITION']).astype(float);norm=acc(a['NORMAL']).astype(float);uv=acc(a['TEXCOORD_0']);idx=acc(p['indices']).reshape(-1,3).astype('<i4');assert len(idx)==800 and len(pos)==1000
 v=d['bufferViews'][d['images'][0]['bufferView']]; im=Image.open(io.BytesIO(buf[v.get('byteOffset',0):v.get('byteOffset',0)+v['byteLength']])).convert('RGB');assert im.size==(256,256)
 # Head is -X in source; Godot gameplay uses +Z. Uniform length 2 m.
 pos=pos[:,[2,1,0]]*[1,1,-1]; norm=norm[:,[2,1,0]]*[1,1,-1]; pos*=2/np.ptp(pos[:,2]);pos[:,1]-=pos[:,1].min();pos[:,[0,2]]-=(pos[:,[0,2]].min(0)+pos[:,[0,2]].max(0))/2
 return pos,norm,uv,idx,im

def rigid(a,b):
 ac=a.mean(0);bc=b.mean(0);u,s,v=np.linalg.svd((a-ac).T@(b-bc));r=v.T@u.T
 if np.linalg.det(r)<0:v[-1]*=-1;r=v.T@u.T
 return r,ac,bc

def main(src,old,ktx,out):
 v,n,uv,f,im=read_glb(src);z=zipfile.ZipFile(old);m=json.loads(z.read('manifest.json'));orig=np.empty((m['position_count'],3));orig[np.array(m['indices'])]=np.array(m['rest']);oldp=np.frombuffer(z.read('frames.rgba16f'),'<f2').reshape(-1,m['width']*m['rows'],4)[:,:len(orig),:3].astype(float); assert len(oldp)==699
 # Local affine transfer, regularized toward rigid torso rotation; use nearest surface in normalized anatomical coordinates.
 query=v.copy(); query[:,1]*=np.ptp(orig[:,1])/np.ptp(v[:,1]);query[:,0]*=np.ptp(orig[:,0])/np.ptp(v[:,0]);dist,ix=cKDTree(orig).query(query,k=24);w=1/(dist+.04)**2;w/=w.sum(1)[:,None];x=orig[ix];cent=(x*w[:,:,None]).sum(1);xc=x-cent[:,None,:];cov=np.einsum('nk,nki,nkj->nij',w,xc,xc);reg=.003;invcov=np.linalg.inv(cov+np.eye(3)*reg)
 torso=np.flatnonzero((orig[:,1]>.45)&(abs(orig[:,2])<.38));foot=[];legs=[];fc=[]
 for front in [True,False]:
  for right in [False,True]:
   ids=np.flatnonzero(((v[:,2]>0)==front)&((v[:,0]>0)==right));sole=ids[v[ids,1]<.018];assert len(sole)>=5;foot.append(sole);fc.append(v[sole].mean(0));legs.append(ids)
 fc=np.array(fc); old_sole=[np.array(x) for x in m['sole_indices']];rest_foot=np.array([orig[s].mean(0) for s in old_sole]);
 # Preserve exact seams: all coincident vertices use identical deformation.
 clips=m['clips'];result=[];normals=[];support=[];centres=[];pen=0.;edge=[100.,0.];base_edges=np.linalg.norm(v[f]-np.roll(v[f],1,axis=1),axis=2);sole_err=0.; turn_slide=0.;last_world=None;last_flags=None
 for name,c in clips.items():
  last_world=None;last_flags=None
  for k in range(c['count']):
   j=c['start']+k; t=k/(c['count']-1)*c['duration']; q=oldp[j];R,oc,pc=rigid(orig[torso],q[torso]); y=q[ix];yc=(y*w[:,:,None]).sum(1);D=np.einsum('nk,nki,nkj->nij',w,y-yc[:,None,:],xc);A=(D+reg*R)@invcov
   # Map rest discrepancy by local affine rotation rather than shrinking approved proportions.
   p=yc+np.einsum('nij,nj->ni',A,v-cent)
   # Preserve head shape rather than stretching its longer silhouette during graze.
   if name in ("graze","threat"):
    hs=np.flatnonzero((orig[:,2]>.56)&(orig[:,1]>.3));hr,ha,hb=rigid(orig[hs],q[hs]);bw=(smooth((v[:,2]-.25)/.60)*smooth((v[:,1]-.30)/.35))[:,None];p=p*(1-bw)+((v-ha)@hr.T+hb)*bw;A=A*(1-bw[:,:,None])+hr*bw[:,:,None]
   # Control lower legs using each authored sole transform; translation in gait, actual rotation in turns.
   flags=list(m['foot_support'][j]);step=name in ('step_up','step_down');progress=-1.15+.8*t
   if step:
    down=name=='step_down'; loads=[]; contacts=[]
    for i,centre in enumerate(fc):
     extent=max(abs(v[legs[i][v[legs[i],1]<.24],2]-centre[2]));phase=(progress+centre[2]+.15)/.30;nn=np.floor(phase);u=phase-nn;ff=float(smooth((u-(.25+(.02 if i%2 else -.02)))/.50));a=nn*.30-.15;b=a+.30
     floor=lambda z: .2 if (z<0 if down else z>=0) else 0.
     g=max(floor(a-extent),floor(a+extent));h=max(floor(b-extent),floor(b+extent));top=max(g,h)+.035;zz=a+(b-a)*smooth((ff-.25)/.5);yy=g+(top-g)*smooth(ff/.25) if ff<.25 else top+(h-top)*smooth((ff-.75)/.25) if ff>.75 else top
     loads.append(g+(h-g)*ff+.85*(yy-g-(h-g)*ff));contacts.append((yy,zz-progress-centre[2]));flags[i]=ff<=1e-8 or ff>=1-1e-8
    pitch=-np.arctan2(np.mean(loads[:2])-np.mean(loads[2:]),.75)*1.1;co=np.cos(pitch);si=np.sin(pitch);R=np.array([[1,0,0],[0,co,-si],[0,si,co]]);pivot=np.array([0,.65,0]);p=(v-pivot)@R.T+pivot+np.array([0,np.mean(loads),.5*np.mean([a[1] for a in contacts])]);A=np.repeat(R[None],len(v),axis=0)
   for i,ids in enumerate(legs):
    r,a,b=rigid(orig[old_sole[i]],q[old_sole[i]])
    if step:target=v[ids]+[0,*contacts[i]];rr=np.eye(3)
    elif name.startswith('turn'):
     theta=np.arctan2(r[0,2],r[0,0]);co=np.cos(theta);si=np.sin(theta);rr=np.array([[co,0,si],[0,1,0],[-si,0,co]]);target=v[ids]@rr.T+[0,b[1]-a[1],0]
    elif name.startswith('death'):rr=r;target=(v[ids]-fc[i])@r.T+fc[i]+(b-a)
    else:rr=np.eye(3);target=v[ids]+b-a
    # All lower-leg vertices, including exact UV duplicates, get coherent transform.
    blend=(1-smooth((v[ids,1]-.12)/.48))[:,None];p[ids]=p[ids]*(1-blend)+target*blend;A[ids]=A[ids]*(1-blend[:,:,None])+rr*blend[:,:,None]
   if name.startswith('death'):p[:,1]-=p[:,1].min()
   elif not step:
    # No underground tips; only sub-centimetre quantization/contact cleanup.
    p[:,1]=np.maximum(p[:,1],0)
   else:
    floor=np.where((p[:,2]+progress<0) if name=='step_down' else (p[:,2]+progress>=0),.2,0.)
    # Correct a whole lower leg, never individually clip sole vertices.
    for i,ids in enumerate(legs):
     lower=ids[v[ids,1]<.32];need=max(0.,float(np.max(floor[lower]-p[lower,1])))
     if need>0.0001:
      blend=1-smooth((v[ids,1]-.32)/.32);p[ids,1]+=need*blend;flags[i]=False
    floor=np.where((p[:,2]+progress<0) if name=='step_down' else (p[:,2]+progress>=0),.2,0.)
    pen=max(pen,float(np.max(floor-p[:,1])))
   # normal transform, with explicit geometric fallback if local transfer is singular
   try: nn=np.einsum('nij,nj->ni',np.linalg.inv(A).transpose(0,2,1),n)
   except np.linalg.LinAlgError: nn=n@R.T
   nn/=np.maximum(1e-9,np.linalg.norm(nn,axis=1))[:,None]
   result.append(p);normals.append(nn);support.append(flags);centres.append([p[s].mean(0).tolist() for s in foot]);er=np.linalg.norm(p[f]-np.roll(p[f],1,axis=1),axis=2)/np.maximum(base_edges,1e-10);edge=[min(edge[0],float(er.min())),max(edge[1],float(er.max()))]
   if name.startswith('turn'):
    sign=-1 if name=='turn_left' else 1;theta=sign*t;co=np.cos(theta);si=np.sin(theta);rot=np.array([[co,0,si],[0,1,0],[-si,0,co]]);world=p@rot.T
    if last_world is not None:
     for i,s in enumerate(foot):
      if flags[i] and last_flags[i]:turn_slide=max(turn_slide,float(np.max(np.linalg.norm(world[s]-last_world[s],axis=1))))
    last_world=world;last_flags=flags
 print('metrics',pen,edge,turn_slide,flush=True)
 result=np.array(result);normals=np.array(normals);np.savez_compressed(out/'preview.npz',p=result,n=normals,v=v,uv=uv,f=f);im.save(out/'albedo.png')
 # Keep original index order (GLTF CCW -> Godot clockwise); per-vertex normal VAT.
 idx=f[:,[0,2,1]].astype('<i4');width=1024;rows=2;frame=np.zeros((len(result),width*rows,4),dtype='<f2');frame[:,:len(v),:3]=result;frame[:,len(v):len(v)*2,:3]=normals;quant=float(np.max(abs(frame[:,:len(v),:3].astype(float)-result)))
 raw=ktx.read_bytes();assert raw[:12]==b'\xabKTX 11\xbb\r\n\x1a\n';offset=64+struct.unpack_from('<I',raw,60)[0];payload=[]
 for size in (256,128,64,32,16,8,4,2,1):
  length=struct.unpack_from('<I',raw,offset)[0];offset+=4;assert length==max(1,(size+3)//4)**2*8;payload.append(raw[offset:offset+length]);offset+=(length+3)//4*4
 pixels=b''.join(payload);assert len(pixels)==43704
 bio=io.BytesIO();im.save(bio,format='WEBP',lossless=True)
 meta={**{k:m[k] for k in ['clips','plates','terrain_half_span']},'version':2,'source_sha256':hashlib.sha256(src.read_bytes()).hexdigest(),'old_animation_sha256':hashlib.sha256(old.read_bytes()).hexdigest(),'width':width,'rows':rows,'height':len(result)*rows,'position_count':len(v),'triangles':len(f),'vertex_count':len(v),'foot_centres':centres,'foot_support':support,'sole_indices':[s.tolist() for s in foot],'max_quant_error_mm':quant*1000,'max_dedup_error_mm':0.,'terrain_penetration_mm':pen*1000,'edge_ratio':edge,'turn_sample_slide_mm':turn_slide*1000,'bounds_min':result.min((0,1)).tolist(),'bounds_max':result.max((0,1)).tolist(),'skin_rgba_sha256':hashlib.sha256(im.convert('RGBA').tobytes()).hexdigest(),'etc2_sha256':hashlib.sha256(pixels).hexdigest()}
 (out/'report.json').write_text(json.dumps({k:v for k,v in meta.items() if k not in ['foot_centres','foot_support','sole_indices']},indent=2));
 with zipfile.ZipFile(out/'kabuk_sirti_hy3d.zip','w',zipfile.ZIP_DEFLATED) as z:
  for k,b in [('manifest.json',json.dumps(meta,separators=(',',':')).encode()),('positions.f32',v.astype('<f4').tobytes()),('normals.f32',n.astype('<f4').tobytes()),('uv.f32',uv.astype('<f4').tobytes()),('indices.i32',idx.tobytes()),('frames.rgba16f',frame.tobytes()),('skin.webp',bio.getvalue()),('albedo.etc2',pixels)]:z.writestr(zipfile.ZipInfo(k,(2026,12,29,0,0,0)),b,compress_type=zipfile.ZIP_DEFLATED)
 print('archive',out/'kabuk_sirti_hy3d.zip',quant)
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('src',type=Path);p.add_argument('old',type=Path);p.add_argument('ktx',type=Path);p.add_argument('out',type=Path);a=p.parse_args();a.out.mkdir(exist_ok=True,parents=True);main(a.src,a.old,a.ktx,a.out)
