"""Generate the previously measured R8 hash-lattice diagnostic, not default art."""
from pathlib import Path
import numpy as np

root = Path("voxel3d")
coords = np.arange(-1024,1024,dtype=np.float32)
x,z = np.meshgrid(coords,coords)
scale=np.float32(0.1031)
qx=x*scale; qx-=np.floor(qx)
qy=z*scale; qy-=np.floor(qy)
qz=qx.copy()
c=np.float32(33.33)
d=qx*(qy+c)+qy*(qz+c)+qz*(qx+c)
qx+=d; qy+=d; qz+=d
value=(qx+qy)*qz
value-=np.floor(value)
quantized=np.rint(value*255).astype(np.uint8)
assert quantized.shape==(2048,2048)
assert float(np.max(np.abs(quantized.astype(np.float32)/255-value)))<=0.002
(root/"data/terrain_noise_lattice.bin").write_bytes(quantized.tobytes())
s=(root/"terrain.gdshader").read_text()
assert s.count("uniform bool terrain_v4=false;")==1
assert s.count("float soft_noise(vec2 p) {")==1
s=s.replace("uniform bool terrain_v4=false;","uniform sampler2D noise_lattice : filter_linear, repeat_disable;\nuniform bool terrain_v4=false;")
s=s.replace("float soft_noise(vec2 p) {","float original_soft_noise(vec2 p) {")
i=s.index("vec3 palette_color(")
s=s[:i]+"""float soft_noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    if (any(lessThan(i,vec2(-1024.0))) || any(greaterThan(i,vec2(1022.0)))) return original_soft_noise(p);
    f=f*f*(3.0-2.0*f);
    return texture(noise_lattice,(i+vec2(1024.5)+f)/2048.0).r;
}
"""+s[i:]
(root/"terrain_noise_candidate.gdshader").write_text(s)
print("TAMU_NOISE_LATTICE_READY",quantized.nbytes)
