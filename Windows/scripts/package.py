"""Build a portable Windows x64 distribution on macOS. No development files in the zip."""
from pathlib import Path
from tempfile import TemporaryDirectory
from hashlib import sha256
from zipfile import ZipFile, ZIP_DEFLATED
import subprocess, sys, plistlib

base = Path(__file__).resolve().parents[1]
output = base.parent / "发布包"
output.mkdir(exist_ok=True)
for task in ("build", "test"):
    subprocess.run([sys.executable, base / "launcher" / (task + ".py")], check=True)
for name in ("app.js", "store.js", "engine.js", "locale.js"):
    subprocess.run(["node", "--check", base / "src" / name], check=True)
subprocess.run(["node", "--test", *sorted((base / "tests").glob("*.test.cjs"))], cwd=base, check=True)
files = {"LingoWave.exe": (base / "launcher" / "LingoWave.exe").read_bytes(),
         "使用说明.txt": b"\xef\xbb\xbf" + (base / "使用说明.txt").read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"),
         "app/AppIcon.png": (base.parent / "Resources" / "AppIcon.png").read_bytes()}
for name in ("index.html", "style.css", "app.js", "engine.js", "store.js", "locale.js"):
    files["app/" + name] = (base / "src" / name).read_bytes().replace(b"../../Resources/AppIcon.png", b"AppIcon.png")

with TemporaryDirectory(dir=output) as staging:
    version = plistlib.loads((base.parent / "Resources" / "Info.plist").read_bytes())["CFBundleShortVersionString"]
    path = Path(staging) / f"LingoWave-{version}-Windows-x64.zip"
    with ZipFile(path, "w", ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in files.items():
            z.writestr("LingoWave/" + name, data)
    with ZipFile(path) as z:
        assert z.testzip() is None and len(z.namelist()) == len(files)
        for name, data in files.items():
            assert z.read("LingoWave/" + name) == data
    checksum = sha256(path.read_bytes()).hexdigest() + "  " + path.name + "\n"
    path.replace(output / path.name)
    (output / (path.name + ".sha256")).write_text(checksum, encoding="utf-8")
    print("Archive verified:", checksum)
