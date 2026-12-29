extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
func _initialize() -> void:
	call_deferred("verify")

func verify() -> void:
	var old := Node.new()
	root.add_child(old)
	var mesh := BoxMesh.new()
	# Free the host while its actual capture coroutine is suspended.
	old.queue_free()
	var cancelled := await Trees.capture(old,mesh,Vector3(1,1,1),Basis.IDENTITY,false,128)
	if not cancelled.is_empty():
		push_error("Cancelled capture unexpectedly produced output")
		quit(1)
		return
	var host := Node.new()
	root.add_child(host)
	host.free.call_deferred()
	cancelled=await Trees.capture(host,mesh,Vector3(1,1,1),Basis.IDENTITY,false,128)
	if not cancelled.is_empty():
		push_error("Destroyed capture unexpectedly produced output")
		quit(1)
		return
	var replacement := Node.new()
	root.add_child(replacement)
	var result := await Trees.capture(replacement,mesh,Vector3(1,1,1),Basis.IDENTITY,false,128)
	if result.is_empty():
		push_error("Replacement capture failed")
		quit(1)
		return
	replacement.queue_free()
	print("TAMU3D_CAPTURE_LIFECYCLE_OK")
	quit(0)
