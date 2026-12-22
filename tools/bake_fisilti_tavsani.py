"""Build C01 from the exact accepted original authoring archive."""
from pathlib import Path
import copy
import hashlib
import io
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image

RUNTIME_SIZE = (256, 256)


def pack_mobile_skin(original, output):
    """Change only the main albedo; preserve poses, UVs and blink atlas."""
    with zipfile.ZipFile(original) as src:
        assert src.testzip() is None
        with Image.open(io.BytesIO(src.read("skin.webp"))) as image:
            assert image.size == (1024, 1024) and image.mode == "RGB"
            skin = image.resize(RUNTIME_SIZE, Image.Resampling.LANCZOS)
        buffer = io.BytesIO()
        skin.save(buffer, format="WEBP", lossless=True, method=6)
        payload = buffer.getvalue()
        with Image.open(io.BytesIO(payload)) as decoded:
            assert decoded.size == RUNTIME_SIZE and decoded.tobytes() == skin.tobytes()
        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as dst:
            for entry in src.infolist():
                dst.writestr(copy.copy(entry), payload if entry.filename == "skin.webp" else src.read(entry))
        with zipfile.ZipFile(output) as dst:
            assert dst.testzip() is None and dst.namelist() == src.namelist()
            assert dst.read("skin.webp") == payload
            assert all(dst.read(n) == src.read(n) for n in src.namelist() if n != "skin.webp")
    print("C01_MOBILE_ALBEDO_OK 256x256; non-albedo entries unchanged")


def main():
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
        original = temp / "fisilti_tavsani_animation.zip"
        with zipfile.ZipFile(original) as z:
            assert z.read("skin.webp") == (temp / "albedo-V12.webp").read_bytes()
        mobile = temp / "mobile.zip"
        pack_mobile_skin(original, mobile)
        shutil.copyfile(mobile, root / "voxel3d/data/fisilti_tavsani_animation.zip")


if __name__ == "__main__":
    main()
