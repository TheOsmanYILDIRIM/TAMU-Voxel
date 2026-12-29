extends Node3D
## Page-level compatibility/readiness handle, not a fake VoxelTerrain.
var runtime: Node3D
var page:=Vector2i.ZERO

func is_area_meshed(voxel_bounds: AABB) -> bool:
	return runtime.page_ready(page,AABB(voxel_bounds.position*0.2,voxel_bounds.size*0.2),false)

func get_statistics() -> Dictionary:
	return runtime.statistics()
