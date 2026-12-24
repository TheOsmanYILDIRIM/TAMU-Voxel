from pathlib import Path
import os
p=Path("voxel3d/game.gd")
s=p.read_text()
def replace(a,b):
    global s
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    s=s.replace(a,b,1)
replace("extends Node3D\n", """extends Node3D
var history_enabled := false
var history_input := Vector2i.ZERO
var history_costs: Dictionary={}
func history_add(key: String, start: int) -> void:
	if history_enabled: history_costs[key]=int(history_costs.get(key,0))+Time.get_ticks_usec()-start
""")
replace("\tif input!=Vector2i.ZERO and player_path_token>=0:", "\tif history_enabled: input=history_input\n\tif input!=Vector2i.ZERO and player_path_token>=0:")
def wrap(name, signature, call):
    global s
    needle=f"func {name}({signature}) -> void:"
    if needle not in s: return
    replace(needle, f"""func {name}({signature}) -> void:
	var history_start := Time.get_ticks_usec()
	_history_{name}({call})
	history_add("{name}",history_start)
func _history_{name}({signature}) -> void:""")
wrap("_physics_process","delta: float","delta")
wrap("render_motion","delta: float, fraction: float","delta,fraction")
wrap("apply_lighting","","")
wrap("pump_sector_stream","","")
wrap("simulate_window","delta: float","delta")
wrap("update_window_membership","","")
mode=os.environ.get("HISTORY_MODE","baseline")
if mode=="single_page":
    # Keep native terrain streaming inside the active page; no adjacent World nodes.
    replace("func _history_pump_sector_stream() -> void:\n","func _history_pump_sector_stream() -> void:\n\tif history_enabled: return\n")
elif mode=="no_neighbor_ecology":
    replace("func _history_update_window_membership() -> void:\n","func _history_update_window_membership() -> void:\n\tif history_enabled: return\n")
# Normalize historical walking and wading speed ONLY in disposable benchmark checkout.
s=s.replace("var speed := 4.5 if world.dry(next) else 2.475","var speed := 1.4 if world.dry(next) else 0.77")
s=s.replace("var speed := 4.5 if sector_preview.dry(destination) else 2.475","var speed := 1.4 if sector_preview.dry(destination) else 0.77")
p.write_text(s)
