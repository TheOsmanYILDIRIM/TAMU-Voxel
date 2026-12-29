import numpy as np, json, zipfile, pathlib, io, hashlib, collections, struct, sys
from PIL import Image
mods=np.array([[2,8,-2,-8],[5,17,-5,-17],[9,29,-9,-29],[13,42,-13,-42],[18,60,-18,-60],[24,80,-24,-80],[33,106,-33,-106],[47,183,-47,-183]],np.int16)
offsets=np.array([(r,g,b) for r in [-1,0,1] for g in [-1,0,1] for b in [-1,0,1]],np.int16)
# ETC2 RGB8 individual mode, valid ETC1 subset. Search two partitions, 27 nearby base colors, all eight tables and per-pixel selectors.
def encode(img):
 h,w,_=img.shape; hh=(h+3)//4*4;ww=(w+3)//4*4
 src=np.pad(img,((0,hh-h),(0,ww-w),(0,0)),mode='edge').reshape(hh//4,4,ww//4,4,3).transpose(0,2,1,3,4).reshape(-1,4,4,3)
 pos=np.array([(y,x) for x in range(4) for y in range(4)])
 data=bytearray(); decoded=np.empty_like(src)
 for off in range(0,len(src),32):
  blocks=src[off:off+32]; pixels=blocks[:,pos[:,0],pos[:,1],:].astype(np.int16); best=None
  for flip in [0,1]:
   halves=[np.where(pos[:,1 if flip==0 else 0]<2)[0],np.where(pos[:,1 if flip==0 else 0]>=2)[0]]
   res=[]; total=np.zeros(len(blocks),np.int64); rec=np.empty_like(pixels); selectors=np.zeros((len(blocks),16),np.uint32)
   for inds in halves:
    p=pixels[:,inds,:]; base=np.clip(np.rint(p.mean(1)/17).astype(np.int16)[:,None,:]+offsets,0,15)
    # B x base x table x selector x RGB
    pal=np.clip(base[:,:,None,None,:]*17+mods[None,None,:,:,None],0,255)
    d=pal[:,:,:,:,None,:].astype(np.int32)-p[:,None,None,None,:,:]; err=np.sum(d*d,axis=-1); sels=err.argmin(3); scores=err.min(3).sum(3).reshape(len(blocks),-1); ix=scores.argmin(1); bi=ix//8; ti=ix%8; row=np.arange(len(blocks)); sel=sels[row,bi,ti];total+=scores[row,ix]; selectors[:,inds]=sel; rec[:,inds,:]=pal[row[:,None],bi[:,None],ti[:,None],sel]; res.append((base[row,bi],ti))
   a,ta=res[0];b,tb=res[1];a=a.astype(np.uint32);b=b.astype(np.uint32); upper=(a[:,0]<<28)|(b[:,0]<<24)|(a[:,1]<<20)|(b[:,1]<<16)|(a[:,2]<<12)|(b[:,2]<<8)|(ta.astype(np.uint32)<<5)|(tb.astype(np.uint32)<<2)|flip
   lower=(((selectors&1)<<np.arange(16,dtype=np.uint32)).sum(1)|(((selectors>>1)&1)<<(16+np.arange(16,dtype=np.uint32))).sum(1)).astype(np.uint32)
   if best is None:best=(total,upper,lower,rec)
   else:
    mask=total<best[0]
    for aa,bb in zip(best,(total,upper,lower,rec)):aa[mask]=bb[mask]
  for up,lo in zip(best[1],best[2]):data.extend(struct.pack('>II',int(up),int(lo)))
  decoded[off:off+len(blocks),pos[:,0],pos[:,1],:]=best[3].astype(np.uint8)
 d=decoded.reshape(hh//4,ww//4,4,4,3).transpose(0,2,1,3,4).reshape(hh,ww,3)[:h,:w];return bytes(data),d

import argparse
parser=argparse.ArgumentParser();parser.add_argument("source",type=pathlib.Path);parser.add_argument("texture");parser.add_argument("name");parser.add_argument("output",type=pathlib.Path);args=parser.parse_args();P=args.output;P.mkdir(parents=True,exist_ok=True)
def miss(f,s):
 c=[]; n=0
 for v in f.ravel():
  if v in c:c.remove(v)
  else:n+=1
  c.append(v);c=c[-s:]
 return n
def reorder(f,n):
 adj=[set() for _ in range(n)]
 for i,t in enumerate(f):
  for v in t:adj[v].add(i)
 pending=set(range(len(f)));cache=[];out=[]
 while pending:
  candidates=set().union(*(adj[v] for v in cache)) if cache else set()
  if not candidates:candidates=pending
  def score(i):return sum((2.5+(16-cache.index(v))/16 if v in cache else 0)+2/(len(adj[v])**.5) for v in f[i])
  i=max(candidates,key=lambda i:(score(i),-i));out.append(i);pending.remove(i)
  for v in f[i]:
   adj[v].remove(i)
   if v in cache:cache.remove(v)
   cache.insert(0,v)
  cache=cache[:16]
 g=f[out];assert collections.Counter(map(tuple,f.tolist()))==collections.Counter(map(tuple,g.tolist()))
 return g if sum(miss(g,s) for s in (8,16,24,32))<sum(miss(f,s) for s in (8,16,24,32)) else f
for name,fn,tex in [(args.name,str(args.source),args.texture)]:
 z=zipfile.ZipFile(fn); raw=z.read('indices.i32'); f=np.frombuffer(raw,'<i4').reshape(-1,3); n=len(z.read('positions.f32'))//12; g=reorder(f,n);im=Image.open(io.BytesIO(z.read(tex))).convert('RGB');w=im.width; assert im.size==(w,w)
 levels=[]; dec=None
 for s in [w>>i for i in range(w.bit_length())]:
  rgb=np.asarray(im.resize((s,s),Image.Resampling.LANCZOS));payload,d=encode(rgb);levels.append(payload)
  if s==w:dec=d;Image.fromarray(d).save(P/f'{name}_decoded.png');im.save(P/f'{name}_original.png')
  print(name,s,len(payload),flush=True)
 payload=b''.join(levels);meta={'version':1,'source_archive_sha256':hashlib.sha256(pathlib.Path(fn).read_bytes()).hexdigest(),'original_indices_sha256':hashlib.sha256(raw).hexdigest(),'optimized_indices_sha256':hashlib.sha256(g.astype('<i4').tobytes()).hexdigest(),'albedo_sha256':hashlib.sha256(z.read(tex)).hexdigest(),'etc2_sha256':hashlib.sha256(payload).hexdigest(),'size':w,'triangles':len(f),'vertices':n,'cache16':[miss(f,16),miss(g,16)],'etc2_bytes':len(payload),'psnr':float(10*np.log10(255**2/np.mean((np.asarray(im,dtype=float)-dec)**2)))}
 with zipfile.ZipFile(P/f'{name}_mobile.zip','w',zipfile.ZIP_DEFLATED) as o:o.writestr(zipfile.ZipInfo('manifest.json',(2026,12,29,0,0,0)),json.dumps(meta),compress_type=zipfile.ZIP_DEFLATED);o.writestr(zipfile.ZipInfo('indices.i32',(2026,12,29,0,0,0)),g.astype('<i4').tobytes(),compress_type=zipfile.ZIP_DEFLATED);o.writestr(zipfile.ZipInfo('albedo.etc2',(2026,12,29,0,0,0)),payload,compress_type=zipfile.ZIP_DEFLATED)
 (P/f'{name}_report.json').write_text(json.dumps(meta,indent=2)); print(meta,flush=True)
