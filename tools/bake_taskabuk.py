#!/usr/bin/env python3
"""Convert the exact approved V14 authoring ZIP to native Godot rest mesh data."""
import argparse, hashlib, io, json, zipfile
from pathlib import Path
import numpy as np
from PIL import Image

SOURCE_SHA = 'ece63904fe2ed81fd2f2084ccdf55aeb91097fa44c77011828238942d0de5be1'

def bake(source, output):
    assert hashlib.sha256(source.read_bytes()).hexdigest() == SOURCE_SHA
    with zipfile.ZipFile(source) as z:
        assert z.testzip() is None
        def read(n):
            return z.read('C03-V14/' + n)
        mesh = np.load(io.BytesIO(read('mesh.npz')), allow_pickle=False)
        cells, vox, original = read('cells.json'), read('taskabuk.vox'), read('albedo.png')
    p, n, uv, f, owners = (mesh[k] for k in ('vertices','normals','uv','triangles','part_indices'))
    keys = mesh['keys'].tolist()
    assert len(p) == 47516 and len(f) == 23758 and len(keys) == 121
    assert np.all(owners[f] == owners[f[:,0,None]])
    assert np.isfinite(p).all() and np.isfinite(n).all() and np.isfinite(uv).all() and uv.min() >= 0 and uv.max() <= 1
    # Proper rotation: author X forward, Z up -> Godot +Z forward, Y up.
    v, normals = p[:,[1,2,0]].astype('<f4'), n[:,[1,2,0]].astype('<f4')
    uv = uv.copy()
    uv[:,1] = 1-uv[:,1]
    uv = uv.astype('<f4')
    indices = f[:,[0,2,1]].astype('<i4')
    assert np.all((np.cross(v[indices[:,1]]-v[indices[:,0]], v[indices[:,2]]-v[indices[:,0]]) * normals[indices[:,0]]).sum(1) < 0)
    data = json.loads(cells)
    assert sum(len(x['cells']) for x in data['parts'].values()) == 19985 and set(keys) == set(data['parts'])
    img = Image.open(io.BytesIO(original)).convert('RGB')
    assert img.size == (2048,2048)
    buf = io.BytesIO()
    img.save(buf, 'WEBP', lossless=True, method=6)
    skin = buf.getvalue()
    assert Image.open(io.BytesIO(skin)).convert('RGB').tobytes() == img.tobytes()
    manifest = {'version':14,'id':'C03','unit_m':0.05,'vertex_count':len(v),'triangles':len(f),'cells':19985,'part_keys':keys,'axes':'Godot Y up, +Z forward','source_axes':'Z up, +X forward','atlas_size':[2048,2048],'normal_map':False,'source_sha256':SOURCE_SHA,'albedo_rgb_sha256':hashlib.sha256(img.tobytes()).hexdigest(),'bounds_min':v.min(0).tolist(),'bounds_max':v.max(0).tolist()}
    entries = {'manifest.json':json.dumps(manifest,separators=(',',':')).encode(),'positions.f32':v.tobytes(),'normals.f32':normals.tobytes(),'uv.f32':uv.tobytes(),'indices.i32':indices.tobytes(),'part_indices.i32':owners.astype('<i4').tobytes(),'cells.json':cells,'taskabuk.vox':vox,'skin.webp':skin}
    output.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(output,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for name,b in entries.items():
            info=zipfile.ZipInfo(name,(2026,12,22,0,0,0))
            info.compress_type=zipfile.ZIP_DEFLATED
            z.writestr(info,b,compresslevel=9)
    with zipfile.ZipFile(output) as z:
        assert z.testzip() is None and all(z.read(k)==b for k,b in entries.items())
    print('C03_NATIVE_PACK_OK',output.stat().st_size,hashlib.sha256(output.read_bytes()).hexdigest())

if __name__ == '__main__':
    a=argparse.ArgumentParser()
    a.add_argument('source',type=Path)
    a.add_argument('output',type=Path)
    x=a.parse_args()
    bake(x.source,x.output)
