#!/usr/bin/env python3
"""Reassemble immutable approved C03 mesh bytes before Godot import/export."""
import hashlib, zipfile, json
from pathlib import Path
root = Path(__file__).resolve().parents[1]
data = root / "voxel3d/data"
out = data / "taskabuk_mesh.zip"
blob = b"".join((data / ("taskabuk_mesh.part%02d" % i)).read_bytes() for i in range(9))
assert len(blob) == 3813891
assert hashlib.sha256(blob).hexdigest() == "2ea7dc2c056ce6899ed96bf5799461f31fa1a4e7bc98f317cb23d91dd6ab483f"
out.write_bytes(blob)
with zipfile.ZipFile(out) as z:
    assert z.testzip() is None
    m = json.loads(z.read("manifest.json"))
    assert m["vertices"] == 16860 and m["triangles"] == 8430 and m["cells"] == 4048
    assert not m["normal_map"]
    assert set(z.namelist()) == {"manifest.json","positions.f32","normals.f32","uv.f32","indices.u16","owners.u8","skin.webp"}
print("C03_MESH_ASSEMBLED", len(blob))
