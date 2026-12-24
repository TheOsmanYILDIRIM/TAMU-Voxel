from pathlib import Path
import runpy
runpy.run_path(".github/ecology-setup/stage.py")
def once(s,a,b):
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    return s.replace(a,b,1)
def get_func(s,name):
    start=s.index("func "+name+"(")
    end=s.find("\nfunc ",start+1)
    if end<0: end=len(s)
    return s[start:end].rstrip()
# Frozen-world diagnostic only. Keep the normal synchronous setup available.
p=Path("voxel3d/world.gd")
s=p.read_text()
s=once(s,'diag_cache=OS.get_environment("HISTORY_MODE")=="cached_setup"','diag_cache=OS.get_environment("HISTORY_MODE") in ["cached_setup","sliced_setup"]')
s=once(s,"var diag_ecology:=false","""var diag_slice_deadline: int=0
var diag_slice_started: int=0
var diag_slice_us: Array[int]=[]
func diag_slice_begin() -> void:
	diag_slice_us.clear()
	diag_slice_started=Time.get_ticks_usec()
	diag_slice_deadline=diag_slice_started+3000
func diag_slice_pause() -> void:
	diag_slice_us.append(Time.get_ticks_usec()-diag_slice_started)
	await get_tree().process_frame
	diag_slice_started=Time.get_ticks_usec()
	diag_slice_deadline=diag_slice_started+3000
func diag_slice_end() -> void:
	diag_slice_us.append(Time.get_ticks_usec()-diag_slice_started)
var diag_ecology:=false""")
p.write_text(s)
# Duplicate each provider's actual initial search. Check the budget before
# each candidate, and before individual body creation, preserving traversal.
for name in ["woodland_deer_population","kabuk_sirti_population","taskabuk_population","yosun_gezgincigi_population"]:
    p=Path("voxel3d/"+name+".gd")
    s=p.read_text()
    setup=get_func(s,"setup")
    v=setup.replace("func setup(","func diag_sliced_setup(",1)
    v=v.replace("super.setup(","await super.diag_sliced_setup(")
    lines=v.splitlines()
    new=[]
    for line in lines:
        new.append(line)
        stripped=line.strip()
        if stripped.startswith("for x: int in ") or stripped.startswith("for i: int in range(") or stripped=="for id: String in saved.keys():":
            indent=line[:len(line)-len(line.lstrip())]+"\t"
            new.append(indent+"if Time.get_ticks_usec()>=world.diag_slice_deadline: await world.diag_slice_pause()")
    p.write_text(s+"\n"+"\n".join(new)+"\n")
p=Path("voxel3d/game.gd")
s=p.read_text()
# Prevent automatically building neighbors while the fixed harness prepares
# static worlds. No production mode is changed outside the staged checkout.
s=once(s,"func _history_update_window_membership() -> void:","func _history_update_window_membership() -> void:\n\tif OS.get_environment(\"ECOLOGY_FIXED_SLICE\")==\"1\": return")
groups=get_func(s,"create_page_prey_groups").replace("func create_page_prey_groups(","func diag_sliced_groups(",1)
groups=once(groups,'provider.setup(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)','await provider.diag_sliced_setup(target,page_record["removed"],anchor,target.sector_seed+int(entry["seed_offset"])+index*1009,index,saved_actors)')
groups=once(groups,"var entry: Dictionary=MobConfig.SPECIES[species]","if Time.get_ticks_usec()>=target.diag_slice_deadline: await target.diag_slice_pause()\n\t\t\tvar entry: Dictionary=MobConfig.SPECIES[species]")
build=get_func(s,"diag_build_page_ecology").replace("func diag_build_page_ecology(","func diag_sliced_build(",1)
build=once(build,"var groups := create_page_prey_groups(target,page_record,anchor,saved)","var groups: Array[Node] = await diag_sliced_groups(target,page_record,anchor,saved)\n\tif Time.get_ticks_usec()>=target.diag_slice_deadline: await target.diag_slice_pause()")
# Hunter constructor and search remain atomic per slot; report overruns.
build=once(build,'var id := MobConfig.instance_id(species,slot,region)','if Time.get_ticks_usec()>=target.diag_slice_deadline: await target.diag_slice_pause()\n\t\t\tvar id := MobConfig.instance_id(species,slot,region)')
build=once(build,'var diag_runtime_start:=Time.get_ticks_usec()','if Time.get_ticks_usec()>=target.diag_slice_deadline: await target.diag_slice_pause()\n\tvar diag_runtime_start:=Time.get_ticks_usec()')
s+="\n"+groups+"\n\n"+build+"\n"
p.write_text(s)
