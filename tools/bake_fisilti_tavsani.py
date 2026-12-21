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
assert hashlib.sha256(source.read_bytes()).hexdigest() == "5ac576852b7834774bfa7e7ebf36c0adec1f0cf4923418bc2ceefc06c626fcd1"
with tempfile.TemporaryDirectory(prefix="c01-bake-") as folder:
    temp = Path(folder)
    with zipfile.ZipFile(source) as z:
        assert z.testzip() is None
        assert all(Path(n).name == n and n not in ("", ".", "..") for n in z.namelist())
        z.extractall(temp)
    env = os.environ.copy()
    env["OPENBLAS_NUM_THREADS"] = "1"
    subprocess.run([sys.executable, str(temp / "bake_runtime.py")], cwd=temp, env=env, check=True)
    shutil.copyfile(temp / "fisilti_tavsani_animation.zip", root / "voxel3d/data/fisilti_tavsani_animation.zip")
