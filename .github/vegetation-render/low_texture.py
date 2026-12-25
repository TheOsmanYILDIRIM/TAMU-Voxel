"""Isolated preview workspace only; original textures stay in Git."""
from pathlib import Path
from PIL import Image
import numpy as np
ROOT=Path("voxel3d")
targets={
    **{name+".png":(size,size) for name,size in {
      "grass_detail":16,"soil_detail":16,"rock_detail":32,"sand_detail":16,
      "mud_detail":16,"gravel_detail":32,"moss_detail":16,"ore_mask":16,
      "snow_detail":8,"ice_detail":16,"bark_detail":16,"pine_detail":16,
      "broadleaf_card":64,"pine_card":64}.items()},
    "data/hybrid_oak_bark.png":(32,32),"data/hybrid_oak_leaf.png":(128,128),
    "data/hybrid_pine_leaf.png":(96,128),"data/birch_bark.png":(32,32),
    "data/birch_leaf.png":(128,128),"data/willow_bark.png":(32,32),
    "data/willow_leaf.png":(96,128),"assets/woodland_deer_skin.webp":(128,128),
}
for path,size in targets.items():
    dest=ROOT/path
    with Image.open(dest) as src:
        old=src.size
        im=(src.convert("RGBA") if src.mode=="P" else src.copy()).resize(size,Image.Resampling.LANCZOS)
        if im.mode=="L":
            ar=np.array(im)
            ar[-1,:]=ar[0,:]; ar[:,-1]=ar[:,0]
            im=Image.fromarray(ar)
    im.save(dest,**({"lossless":True} if dest.suffix==".webp" else {}))
    with Image.open(dest) as check:
        assert check.size==size
    print("TAMU_PREVIEW_TEXTURE",path,old,"->",size)
