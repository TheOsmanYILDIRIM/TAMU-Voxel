extends SceneTree
const Mobile = preload("res://voxel3d/mob_mobile_assets.gd")
func _initialize() -> void:
	for row: Array in [["taskabuk_v6","taskabuk"],["kirikdis_v7","kirikdis"],["yosun_gezgincigi_v3","yosun"]]:
		var path := "res://voxel3d/data/"+str(row[0])+".zip"
		var z := ZIPReader.new()
		if z.open(path)!=OK: push_error("Mobile source missing"); quit(1); return
		var idx := z.read_file("indices.i32").to_int32_array()
		z.close()
		var result := Mobile.read_variant(path,"res://voxel3d/data/"+str(row[1])+"_mobile.zip",idx,512)
		if result.is_empty(): push_error("Mobile sidecar invalid: "+path); quit(1); return
		var image: Image = result["image"]
		var texture := ImageTexture.create_from_image(image)
		if texture.get_format()!=Image.FORMAT_ETC2_RGB8 or image.get_data().size()!=174776:
			push_error("Mobile image mismatch: "+path); quit(1); return
	print("MOB_MOBILE_ASSETS_OK")
	quit(0)
