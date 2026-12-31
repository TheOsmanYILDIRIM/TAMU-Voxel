extends RefCounted
## Exact source-frame decode, shared by the instances of ONE immutable bank.
## No phase quantization or interpolation change. Small FIFO avoids unbounded
## animation-memory growth. Only called on the render/main thread.
const LIMIT:=64
var frames: Dictionary={}
var hits: int=0
var misses: int=0

func read_transforms(bank: PackedFloat32Array,bones: int,frame: int) -> Array[Transform3D]:
	if frames.has(frame):
		hits+=1
		return frames[frame]
	misses+=1
	var result: Array[Transform3D]=[]
	result.resize(bones)
	for b: int in range(bones):
		var i: int=(frame*bones+b)*7
		var q:=Quaternion(bank[i],bank[i+1],bank[i+2],bank[i+3]).normalized()
		result[b]=Transform3D(Basis(q),Vector3(bank[i+4],bank[i+5],bank[i+6]))
	remember(frame,result)
	return result

# Position-first banks (native C03/C04/C06). Exact original normalization.
func read_components(bank: PackedFloat32Array,bones: int,frame: int) -> Array:
	if frames.has(frame):
		hits+=1
		return frames[frame]
	misses+=1
	var positions:=PackedVector3Array()
	var rotations: Array[Quaternion]=[]
	positions.resize(bones)
	rotations.resize(bones)
	for b: int in range(bones):
		var i: int=(frame*bones+b)*7
		positions[b]=Vector3(bank[i],bank[i+1],bank[i+2])
		rotations[b]=Quaternion(bank[i+3],bank[i+4],bank[i+5],bank[i+6]).normalized()
	var result: Array=[positions,rotations]
	remember(frame,result)
	return result

func remember(frame: int,value: Array) -> void:
	if frames.size()>=LIMIT: frames.erase(frames.keys()[0])
	frames[frame]=value
