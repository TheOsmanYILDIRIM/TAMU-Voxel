"""Check the active V7 runtime archive against its approved GLB and V6 motion bank."""
import hashlib, json, math, pathlib, struct, sys, zipfile
ROOT=pathlib.Path(__file__).resolve().parents[2]
OLD_SHA='39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3'
NEW_SHA='e4ec07737b1bddfd2df0cc03b76d81ccf69065da04063fba75d841fb9755ee64'
ZIP_SHA='5e9a968b61298e1c4aa42fd06d2cc2902307b39ce6e56d8f27e9936b0c249d23'
if len(sys.argv)==4: source,previous,active=map(pathlib.Path,sys.argv[1:])
else: source=ROOT/'tools/kirikdis/approved_v7_915.glb';previous=ROOT/'voxel3d/data/kirikdis_v6.zip';active=ROOT/'voxel3d/data/kirikdis_v7.zip'
raw=source.read_bytes();assert hashlib.sha256(raw).hexdigest()==NEW_SHA and hashlib.sha256(active.read_bytes()).hexdigest()==ZIP_SHA
magic,version,size,jlen=struct.unpack_from('<4I',raw);assert (magic,version,size)==(0x46546c67,2,len(raw));g=json.loads(raw[20:20+jlen]);buf=raw[28+jlen:]
def view(i):
 v=g['bufferViews'][i];o=v.get('byteOffset',0);return buf[o:o+v['byteLength']]
def acc(i):
 a=g['accessors'][i];k={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}[a['type']];f={5126:'f',5121:'B',5123:'H',5125:'I'}[a['componentType']];return tuple(struct.iter_unpack('<'+f*k,view(a['bufferView'])[a.get('byteOffset',0):][:a['count']*k*struct.calcsize(f)]))
def tex(i):return view(g['images'][g['textures'][i]['source']]['bufferView'])
prim=g['meshes'][0]['primitives'][0];a=prim['attributes'];p,n,uv,j,w=[acc(a[k]) for k in ('POSITION','NORMAL','TEXCOORD_0','JOINTS_0','WEIGHTS_0')];ix=acc(prim['indices']);skin=g['skins'][0];jn=[g['nodes'][i]['name'] for i in skin['joints']];mat=g['materials'][0]
with zipfile.ZipFile(previous) as old,zipfile.ZipFile(active) as z:
 assert old.testzip() is None and z.testzip() is None
 m=json.loads(z.read('manifest.json'));o=json.loads(old.read('manifest.json'));V=m['vertices'];assert (m['version'],m['source_sha256'],m['motion_source_sha256'],V,m['triangles'],m['bones'],m['frames'])==(2,NEW_SHA,OLD_SHA,1577,915,38,1195)
 assert all(m[k]==o[k] for k in ('names','parents','rest','frames','clips')) and z.read('poses.f32')==old.read('poses.f32')
 def read(k,fmt,count):
  result=tuple(struct.iter_unpack('<'+fmt,z.read(k)));assert len(result)==count;return result
 P,N,U,J,W,T=[read(k,f,V) for k,f in [('positions.f32','3f'),('normals.f32','3f'),('uv.f32','2f'),('joints.i32','4i'),('weights.f32','4f'),('tangents.f32','4f')]]
 I=read('indices.i32','i',2745);mapj=[m['names'].index(x) for x in jn]
 # Exact expanded triangle-corner equality, aside from Godot's clockwise winding and bone-index remapping.
 for k in range(0,len(I),3):
  for off,src_off in ((0,0),(1,2),(2,1)):
   dst=I[k+off][0];src=ix[k+src_off][0];assert 0<=dst<V and P[dst]==p[src] and N[dst]==n[src] and U[dst]==uv[src] and J[dst]==tuple(mapj[x] for x in j[src]) and W[dst]==w[src]
 for v in range(V):
  assert all(math.isfinite(x) for x in T[v]) and abs(sum(x*x for x in T[v][:3])-1)<1e-4 and abs(sum(a*b for a,b in zip(T[v][:3],N[v])))<.03 and abs(T[v][3])==1
  assert abs(sum(W[v])-1)<1e-4 and all(0<=j<38 for j in J[v])
 for k,ti in [('skin.png',mat['pbrMetallicRoughness']['baseColorTexture']['index']),('normal.png',mat['normalTexture']['index'])]:
  image=z.read(k);assert image==tex(ti) and struct.unpack_from('>2I',image,16)==(512,512)
 assert all(math.isfinite(x) for x in m['bounds_min']+m['bounds_max']) and all(a<b for a,b in zip(m['bounds_min'],m['bounds_max']))
 print('KIRIKDIS_V7_VALIDATED: 915 triangles, 1577 vertices, exact V6 pose bank, exact GLB corner/UV/weight/texture parity')
