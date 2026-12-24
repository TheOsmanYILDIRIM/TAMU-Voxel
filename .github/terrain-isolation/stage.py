from pathlib import Path
import runpy
runpy.run_path(str(Path(".github/performance/stage_history.py")))
p=Path("voxel3d/game.gd")
s=p.read_text()
def replace(a,b):
    global s
    if s.count(a)!=1: raise RuntimeError(f"expected one {a!r}, got {s.count(a)}")
    s=s.replace(a,b,1)
replace("var history_enabled := false", """var history_enabled := false
func terrain_isolated() -> bool:
	return OS.get_environment("HISTORY_MODE") in ["terrain_plants","terrain_only"]
""")
# Fresh scene, omit construction rather than merely hiding render nodes.
for signature in [
    "func populate_start_resources(target: World,page_record: Dictionary,layer: String) -> void:",
    "func populate_random_resource(target: World,page_record: Dictionary,layer: String,rng: RandomNumberGenerator,i: int) -> void:",
    "func populate_enemy() -> void:",
    "func populate_fallen(protected: Vector2i,target: World=null,page_record: Dictionary={},first: int=0,last: int=4) -> void:",
    "func populate_branches(target: World=null,page_record: Dictionary={}) -> void:",
    "func setup_mob_runtime() -> void:",
]:
    replace(signature,signature+"\n\tif terrain_isolated(): return")
replace('if next=="surface" and not legacy_generation:\n\t\tif world.ecology.is_empty():','if next=="surface" and not legacy_generation and not terrain_isolated():\n\t\tif world.ecology.is_empty():')
replace("func _history_update_window_membership() -> void:","func _history_update_window_membership() -> void:\n\tif terrain_isolated(): return")
for name in ["advance_preview_fallen","advance_preview_branches"]:
    sig=f"func {name}(target: World,began: int) -> bool:"
    replace(sig,sig+"\n\tif terrain_isolated(): return true")
replace("func _prepare_tree_impostors() -> void:","func _prepare_tree_impostors() -> void:\n\tif terrain_isolated():\n\t\ttree_bake_finished=true\n\t\treturn")
# Invisible camera driver in all configurations; preserve native player movement/camera.
replace("if is_instance_valid(player_character) and not paused_game and not death:\n\t\tvar look_yaw", "if is_instance_valid(player_character) and not paused_game and not death and not history_enabled:\n\t\tvar look_yaw")
p.write_text(s)
p=Path("voxel3d/world.gd")
s=p.read_text()
replace("func rebuild_decor(changed: Vector2i = Vector2i(999,999), extent: int = 0, incremental: bool=false) -> void:","func rebuild_decor(changed: Vector2i = Vector2i(999,999), extent: int = 0, incremental: bool=false) -> void:\n\tif OS.get_environment(\"HISTORY_MODE\")==\"terrain_only\": return")
p.write_text(s)
