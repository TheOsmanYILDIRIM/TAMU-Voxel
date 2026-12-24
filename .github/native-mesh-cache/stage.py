from pathlib import Path
import runpy
runpy.run_path(".github/terrain-deep/stage.py")
p=Path("voxel3d/world.gd")
s=p.read_text()
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
s=once(s,"terrain.stream = VoxelStreamMemory.new()","terrain.stream = VoxelStreamMemory.new()\n\tterrain.stream.save_generator_output=OS.get_environment(\"HISTORY_MODE\")==\"cache_generated\"")
p.write_text(s)
p=Path("voxel3d/terrain.gd")
s=p.read_text()
s=once(s,"extends VoxelGeneratorScript\n","""extends VoxelGeneratorScript
var diag_lock := Mutex.new()
var diag_seen: Dictionary={}
var diag_calls:=0
var diag_usec:=0
var diag_repeats:=0
var diag_fast:=false
func diag_snapshot() -> Dictionary:
	diag_lock.lock()
	var result: Dictionary={"calls":diag_calls,"usec":diag_usec,"repeats":diag_repeats,"unique":diag_seen.size()}
	diag_lock.unlock()
	return result
""")
# Read environment only on creation, not in each column or generator callback.
for needle in [
    "func configure(seed_number: int, is_cave: bool, delta: Dictionary = {}, use_legacy: bool = false, sector: Vector2i=Vector2i.ZERO) -> void:",
    "func configure_uncached(seed_number: int,is_cave: bool,delta: Dictionary,sector: Vector2i) -> void:"
]:
    s=once(s,needle,needle+'\n\tdiag_fast=OS.get_environment("HISTORY_MODE")=="fast_columns"')
s=once(s,"func _generate_block(buffer: VoxelBuffer,origin: Vector3i,lod: int) -> void:","""func _generate_block(buffer: VoxelBuffer,origin: Vector3i,lod: int) -> void:
	var began:=Time.get_ticks_usec()
	if diag_fast and not legacy and edits.is_empty():
		diag_generate_fast(buffer,origin,lod)
	else:
		diag_generate_reference(buffer,origin,lod)
	var cost:=Time.get_ticks_usec()-began
	diag_lock.lock()
	diag_calls+=1; diag_usec+=cost
	if diag_seen.has(origin): diag_repeats+=1
	else: diag_seen[origin]=true
	diag_lock.unlock()

func diag_generate_fast(buffer: VoxelBuffer,origin: Vector3i,lod: int) -> void:
	var size:=buffer.get_size()
	if lod!=0 or origin.y>=height_limit() or origin.y+size.y<=0: return
	for z: int in range(size.z):
		for x: int in range(size.x):
			var p:=Vector2i(origin.x+x,origin.z+z)
			if not inside(p): continue
			var h:=clampi(int(base_levels[index_of(p)]),1,height_limit())
			fill_v4_column(buffer,origin,size,x,z,p,h)

func diag_generate_reference(buffer: VoxelBuffer,origin: Vector3i,lod: int) -> void:""")
p.write_text(s)
