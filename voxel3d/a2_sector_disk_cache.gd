extends RefCounted
## Disposable procedural cache, never save state. Version changes invalidate
## old facts. Bump on ANY generator, scale, format or noise engine change.
const VERSION: String = "facts-v1-rules81670ea-scale-f1a0675-sampler-f2007c5"
const MAX_FILES: int = 64
const MAX_BYTES: int = 64*1024*1024
const MAX_RECORD: int = 4*1024*1024
const MAX_DECODED: int = 2*1024*1024
static var io_lock := Mutex.new()
var root: String
var version_key: String
var scanned: bool=false
var hits: int = 0
var misses: int = 0
var corrupt: int = 0
var writes: int = 0
var failures: int = 0
var bytes: int = 0
var files: int = 0

func _init(directory: String) -> void:
	# Include engine version: FastNoiseLite/serialization changes invalidate data.
	root=directory
	version_key=VERSION+"-"+str(Engine.get_version_info()["hex"])

func path_for(key: String) -> String:
	return root.path_join((version_key+":"+key).sha256_text()+".facts")

func _digest(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

func read(key: String) -> Array:
	io_lock.lock()
	if not scanned:
		_prune("")
		scanned=true
	var path := path_for(key)
	if not FileAccess.file_exists(path):
		misses+=1
		io_lock.unlock()
		return []
	var file := FileAccess.open(path,FileAccess.READ)
	var value: Array = []
	if file!=null and file.get_length()>32 and file.get_length()<=MAX_RECORD:
		var expected := file.get_buffer(32)
		var body := file.get_buffer(file.get_length()-32)
		if _digest(body)==expected:
			var row: Variant = bytes_to_var(body)
			if row is Array and row.size()==4 and row[0]==version_key+":"+key and row[1] is PackedByteArray and row[2] is int and row[3] is Array:
				var valid: bool = row[2]>0 and row[2]<=MAX_DECODED and not row[1].is_empty() and row[3].size() in [0,4]
				for strip: Variant in row[3]:
					if not strip is PackedVector4Array or strip.size()!=489: valid=false
				if valid: value=[row[1],row[2],row[3]]
	if file!=null: file.close()
	if value.is_empty():
		corrupt+=1
		misses+=1
		DirAccess.remove_absolute(path)
		_prune("")
	else: hits+=1
	io_lock.unlock()
	return value

func write(key: String, encoded: PackedByteArray, decoded_size: int, borders: Array) -> void:
	if decoded_size<=0 or decoded_size>MAX_DECODED: return
	var body := var_to_bytes([version_key+":"+key,encoded,decoded_size,borders])
	if body.size()+32>MAX_RECORD: return
	var digest := _digest(body)
	io_lock.lock()
	if DirAccess.make_dir_recursive_absolute(root)!=OK and not DirAccess.dir_exists_absolute(root):
		failures+=1
		io_lock.unlock()
		return
	var path := path_for(key)
	var tmp := path+".tmp"
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if file!=null:
		file.store_buffer(digest)
		file.store_buffer(body)
		file.flush()
		var ok := file.get_error()==OK
		file.close()
		if ok and DirAccess.rename_absolute(tmp,path)==OK:
			writes+=1
			_prune(path)
		else:
			failures+=1
			DirAccess.remove_absolute(tmp)
	else: failures+=1
	io_lock.unlock()

# Persistent FIFO by write time; RAM cache remains true LRU. Evict only our
# disposable SHA-named files inside the dedicated cache directory, across versions.
# Unknown files are not touched.
func _prune(protected_path: String) -> void:
	var dir := DirAccess.open(root)
	if dir==null:
		bytes=0
		files=0
		return
	var entries: Array[Dictionary] = []
	bytes=0
	for name: String in dir.get_files():
		if name.ends_with(".facts.tmp") and name.length()==74 and name.left(64).is_valid_hex_number():
			DirAccess.remove_absolute(root.path_join(name))
			continue
		if not name.ends_with(".facts") or name.length()!=70 or not name.left(64).is_valid_hex_number(): continue
		var path := root.path_join(name)
		var size := FileAccess.get_size(path)
		if size<0: continue
		bytes+=size
		entries.append({"path":path,"size":size,"stamp":FileAccess.get_modified_time(path)})
	entries.sort_custom(func(a: Dictionary,b: Dictionary)->bool: return a.stamp<b.stamp or (a.stamp==b.stamp and str(a.path)<str(b.path)))
	files=entries.size()
	for row: Dictionary in entries:
		if files<=MAX_FILES and bytes<=MAX_BYTES: break
		if row.path==protected_path: continue
		if DirAccess.remove_absolute(row.path)==OK:
			files-=1
			bytes-=int(row.size)

func statistics() -> Dictionary:
	io_lock.lock()
	var result := {"hits":hits,"misses":misses,"corrupt":corrupt,"writes":writes,"failures":failures,"bytes":bytes,"files":files}
	io_lock.unlock()
	return result
