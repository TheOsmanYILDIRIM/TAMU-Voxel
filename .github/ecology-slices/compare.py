import json,sys
from pathlib import Path
p=Path(sys.argv[1])
a=json.loads((p/"fixed-cached_setup.json").read_text())
b=json.loads((p/"fixed-sliced_setup.json").read_text())
assert len(a)==len(b)==2
for x,y in zip(a,b):
    assert x["sector"]==y["sector"] and x["positions"]==y["positions"], (x,y)
    assert x["actors"]==y["actors"] and x["actors"]>0
    print("TAMU_ECOLOGY_SLICE_COMPARE "+json.dumps({"sector":x["sector"],"actors":x["actors"],"reference_peak_us":x["peak_slice_us"],"candidate_peak_us":y["peak_slice_us"],"candidate_slices":y["slice_count"],"candidate_active_us":y["active_us"],"candidate_wall_us":y["wall_us"],"over_4ms":y["over_4ms"]}))
print("TAMU_ECOLOGY_SLICE_PARITY_OK=1")
