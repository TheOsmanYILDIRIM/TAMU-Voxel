"""Build C01 from the exact accepted original authoring archive."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

root = Path(__file__).resolve().parents[1]
source = root / "voxel3d/data/fisilti_tavsani_source.zip"
assert hashlib.sha256(source.read_bytes()).hexdigest() == "1d6a126ecfcbac35593517d28d5d0d44edae613bd2edacffdcb2e7f82913b537"
with tempfile.TemporaryDirectory(prefix="c01-bake-") as folder:
    temp = Path(folder)
    with zipfile.ZipFile(source) as z:
        assert z.testzip() is None
        assert all(Path(n).name == n and n not in ("", ".", "..") for n in z.namelist())
        z.extractall(temp)
    env = os.environ.copy()
    env["OPENBLAS_NUM_THREADS"] = "1"
    subprocess.run([sys.executable, str(temp / "bake_runtime.py")], cwd=temp, env=env, check=True)
    subprocess.run([sys.executable, str(temp / "verify_interpolation.py")], cwd=temp, env=env, check=True)
    shutil.copyfile(temp / "fisilti_tavsani_animation.zip", root / "voxel3d/data/fisilti_tavsani_animation.zip")
