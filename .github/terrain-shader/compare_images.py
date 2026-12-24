from pathlib import Path
import json,sys
import numpy as np
from PIL import Image
folder=Path(sys.argv[1])
files=sorted(folder.glob("*.log.start.png"))
refs=[p for p in files if "terrain_reference" in p.name]
if not refs: raise SystemExit("no reference image")
ref=np.asarray(Image.open(refs[0]).convert("RGB"),dtype=np.int16)
for p in files:
    arr=np.asarray(Image.open(p).convert("RGB"),dtype=np.int16)
    if arr.shape!=ref.shape: raise SystemExit("image size mismatch")
    # A pixel metric is not visual approval: terrain mesh readiness may differ.
    diff=np.abs(arr-ref)
    result={"mode":p.name,"mean_absolute_rgb_255":float(diff.mean()),"pixels_any_channel_gt8_pct":float((diff.max(axis=2)>8).mean()*100),"pixels_exact_pct":float((diff.max(axis=2)==0).mean()*100),"size":list(arr.shape[:2])}
    print("TAMU_SHADER_IMAGE_DIFF "+json.dumps(result))
