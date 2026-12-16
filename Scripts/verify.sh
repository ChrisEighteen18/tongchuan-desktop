#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t lingowave-verify)"
trap 'rm -rf "$work"' EXIT
app="译澜.app"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
(cd 发布包 && shasum -a 256 -c LingoWave-"$version"-{macOS-arm64.dmg,macOS-arm64.zip,Windows-x64.zip}.sha256)
codesign --verify --deep --strict --verbose=2 "发布包/$app"
ditto -x -k "发布包/LingoWave-$version-macOS-arm64.zip" "$work/unpacked"
codesign --verify --deep --strict --verbose=2 "$work/unpacked/$app"
diff -r "发布包/$app" "$work/unpacked/$app"
"$work/unpacked/$app/Contents/MacOS/LingoWave" --verify-resources
cmp Resources/Info.plist "发布包/$app/Contents/Info.plist"
cmp Resources/AppIcon.icns "发布包/$app/Contents/Resources/AppIcon.icns"
cmp Resources/Locales.json "发布包/$app/Contents/Resources/Locales.json"
hdiutil verify "发布包/LingoWave-$version-macOS-arm64.dmg"
hdiutil convert "发布包/LingoWave-$version-macOS-arm64.dmg" -format UDTO -o "$work/image.cdr"
python3 - "$work/image.cdr" "$version" <<'PY'
from pathlib import Path
from zipfile import ZipFile
from sys import argv

out = Path('发布包')
# Our small hybrid HFS+ image stores each regular file as one contiguous extent.
image = Path(argv[1]).read_bytes()
files = [p for p in (out / '译澜.app').rglob('*') if p.is_file()]
assert len(files) >= 5
for path in files + [out/'LingoWave-使用说明.txt']:
    assert path.read_bytes() in image, path
assert b'/Applications' in image
print('DMG payload matches signed local app and instructions')
with ZipFile(out / ('LingoWave-' + argv[2] + '-Windows-x64.zip')) as z:
    assert z.testzip() is None and len(z.namelist()) == 9
    base = 'LingoWave/'
    assert z.read(base + 'LingoWave.exe') == Path('Windows/launcher/LingoWave.exe').read_bytes()
    assert z.read(base + '使用说明.txt').decode('utf-8-sig').replace('\r\n','\n') == Path('Windows/使用说明.txt').read_text()
    for f in ['index.html','style.css','app.js','engine.js','store.js','locale.js','AppIcon.png']:
        root = Path('Resources' if f=='AppIcon.png' else 'Windows/src')
        assert z.read(base+'app/'+f)==(root/f).read_bytes().replace(b"../../Resources/AppIcon.png",b"AppIcon.png"), f
print('Windows launcher, UI, engine, storage, icon and instructions match sources')
PY
