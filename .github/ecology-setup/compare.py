import json,sys
from pathlib import Path
p=Path(sys.argv[1])
a=json.loads((p/"fixed-baseline.json").read_text())
b=json.loads((p/"fixed-cached_setup.json").read_text())
assert len(a)==len(b)>0
for x,y in zip(a,b):
    assert x["sector"]==y["sector"]
    assert x["positions"]==y["positions"], (x["positions"],y["positions"])
    assert x["actors"]==y["actors"] and x["actors"]>0
print("TAMU_ECOLOGY_SPAWN_PARITY_OK=1")
