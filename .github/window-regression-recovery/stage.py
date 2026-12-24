from pathlib import Path
import runpy
runpy.run_path(".github/performance/stage_history.py")
p=Path("voxel3d/game.gd")
s=p.read_text()
needle="\tvar radius := visual_stream_radius()"
assert s.count(needle)==1
s=s.replace(needle,needle+'''
	# CI only: separate static preload radius from draw and simulation ranges.
	var ci_radius:=OS.get_environment("HISTORY_MODE")
	if ci_radius in ["preload_44","preload_48"]:
		var size:=get_viewport().get_visible_rect().size
		var native_radius:=clampf(camera.size*maxf(1.0,size.x/maxf(1.0,size.y))*0.75+20.0,float(S.VIEW_M),radius)
		radius=minf(radius,maxf(maxf(native_radius,MobConfig.SIM_FAR)+4.0,float(ci_radius.trim_prefix("preload_"))))
''')
p.write_text(s)
