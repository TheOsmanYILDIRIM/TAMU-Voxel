import json,sys
from pathlib import Path
p=Path(sys.argv[1])
a=json.loads((p/"fixed-cached_setup.json").read_text())
b=json.loads((p/"fixed-worker_facts.json").read_text())
assert len(a)==len(b)==2
for x,y in zip(a,b):
    assert x["sector"]==y["sector"] and x["positions"]==y["positions"], (x,y)
    assert x["actors"]==y["actors"] and y["checked"]==12800 and y["mismatches"]==0
    print("TAMU_ECOLOGY_FACTS_COMPARE "+json.dumps({"sector":x["sector"],"actors":x["actors"],"reference_setup_us":x["setup_us"],"candidate_setup_us":y["setup_us"],"worker_us":y["worker_us"],"checked":y["checked"]}))
print("TAMU_ECOLOGY_FACTS_PARITY_OK=1")
