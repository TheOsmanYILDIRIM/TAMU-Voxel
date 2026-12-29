extends RefCounted
## Optional precomputed ETC2 RGB8 and cache-order sidecar, bound to the exact source ZIP.
## Never compress at runtime. Desktop retains the exact lossless albedo.
static func sha(raw: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(raw)
	return h.finish().hex_encode()

static func mip_bytes(size: int) -> int:
	var total := 0
	var s := size
	while s > 0:
		@warning_ignore("integer_division")
		var blocks := maxi(1,(s+3)/4)
		total += blocks*blocks*8
		s >>= 1
	return total

static func read_variant(source: String, path: String, indices: PackedInt32Array, size: int) -> Dictionary:
	var z := ZIPReader.new()
	if z.open(path) != OK:
		push_warning("Mobile mob sidecar unavailable: "+path)
		return {}
	var value: Variant = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	var raw := z.read_file("indices.i32")
	var pixels := z.read_file("albedo.etc2")
	z.close()
	if not value is Dictionary:
		return {}
	var m: Dictionary = value
	if int(m.get("version",0)) != 1 or int(m.get("size",0)) != size or int(m.get("triangles",0))*3 != indices.size() or str(m.get("source_archive_sha256","")) != FileAccess.get_sha256(source):
		push_warning("Mobile mob sidecar source mismatch: "+path)
		return {}
	if raw.size() != indices.size()*4 or sha(indices.to_byte_array()) != str(m.get("original_indices_sha256","")) or sha(raw) != str(m.get("optimized_indices_sha256","")) or pixels.size() != mip_bytes(size) or sha(pixels) != str(m.get("etc2_sha256","")):
		push_warning("Mobile mob sidecar payload mismatch: "+path)
		return {}
	var ordered := raw.to_int32_array()
	# Exact oriented triangle multiset; no changed vertex attributes or winding.
	var seen := {}
	for i: int in range(0,indices.size(),3):
		var key := Vector3i(indices[i],indices[i+1],indices[i+2])
		seen[key] = int(seen.get(key,0))+1
	for i: int in range(0,ordered.size(),3):
		var key := Vector3i(ordered[i],ordered[i+1],ordered[i+2])
		if not seen.has(key): return {}
		var count := int(seen[key])-1
		if count == 0: seen.erase(key)
		else: seen[key]=count
	if not seen.is_empty(): return {}
	var image := Image.create_from_data(size,size,true,Image.FORMAT_ETC2_RGB8,pixels)
	if image == null or image.is_empty() or image.get_format() != Image.FORMAT_ETC2_RGB8 or not image.has_mipmaps() or image.get_data() != pixels:
		push_warning("Mobile mob ETC2 image rejected: "+path)
		return {}
	return {"indices":ordered,"image":image,"manifest":m}
