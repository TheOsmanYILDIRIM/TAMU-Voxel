from pathlib import Path
import runpy
runpy.run_path(".github/performance/stage_history.py")
p=Path("voxel3d/mob_runtime.gd")
s=p.read_text()
needle='coarse=nearby_ids(body.position,C.INTERACTION_RADIUS,"hunter").is_empty() and nearby_ids(body.position,C.INTERACTION_RADIUS,"enemy").is_empty()'
assert s.count(needle)==1
s=s.replace(needle,'''if OS.get_environment("HISTORY_MODE")=="one_threat_scan":
			coarse=not nearby_hostile(body.position,C.INTERACTION_RADIUS)
		else:
			'''+needle)
needle="func nearby_ids(at: Vector3,radius: float,category: String) -> Array[String]:"
assert s.count(needle)==1
s=s.replace(needle,'''func nearby_hostile(at: Vector3,radius: float) -> bool:
	var lo := spatial_key(at-Vector3.ONE*(radius+0.8))
	var hi := spatial_key(at+Vector3.ONE*(radius+0.8))
	var r2 := radius*radius
	for z: int in range(lo.y,hi.y+1):
		for x: int in range(lo.x,hi.x+1):
			for id: String in buckets.get(Vector2i(x,z),[]):
				var category: String=profiles[id]["category"]
				if category!="hunter" and category!="enemy": continue
				var a: Dictionary=records[id]
				if float(a.get("health",0.0))<=0.0: continue
				var body: Node3D=a["body"]
				if is_instance_valid(body) and distance_sq(at,body.position)<=r2: return true
	return false

'''+needle)
# Select once per runtime rather than looking up an environment variable each actor tick.
s=s.replace('if OS.get_environment("HISTORY_MODE")=="one_threat_scan":','if ci_one_threat_scan:')
needle="func nearby_hostile(at: Vector3,radius: float) -> bool:"
s=s.replace(needle,'var ci_one_threat_scan: bool=OS.get_environment("HISTORY_MODE")=="one_threat_scan"\n'+needle)
p.write_text(s)
