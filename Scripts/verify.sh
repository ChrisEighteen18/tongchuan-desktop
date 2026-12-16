#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t innaio-verify)"
trap 'rm -rf "$work"' EXIT
app="音诺同传.app"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
(cd 发布包 && shasum -a 256 -c *.sha256)
codesign --verify --deep --strict --verbose=2 "发布包/$app"
ditto -x -k "发布包/音诺同传-$version-macOS-arm64.zip" "$work/unpacked"
codesign --verify --deep --strict --verbose=2 "$work/unpacked/$app"
diff -r "发布包/$app" "$work/unpacked/$app"
"$work/unpacked/$app/Contents/MacOS/InnAIOLive" --verify-resources
cmp Resources/Info.plist "发布包/$app/Contents/Info.plist"
cmp Resources/AppIcon.icns "发布包/$app/Contents/Resources/AppIcon.icns"
cmp Resources/Locales.json "发布包/$app/Contents/Resources/Locales.json"
hdiutil verify "发布包/音诺同传-$version-macOS-arm64.dmg"
hdiutil convert "发布包/音诺同传-$version-macOS-arm64.dmg" -format UDTO -o "$work/image.cdr"
python3 - "$work/image.cdr" "$version" <<'PY'
from pathlib import Path
from zipfile import ZipFile
from sys import argv

out = Path('发布包')
# Our small hybrid HFS+ image stores each regular file as one contiguous extent.
image = Path(argv[1]).read_bytes()
files = [p for p in (out / '音诺同传.app').rglob('*') if p.is_file()]
assert len(files) >= 5
for path in files + [out/'使用说明.txt']:
    assert path.read_bytes() in image, path
assert b'/Applications' in image
print('DMG payload matches signed local app and instructions')
with ZipFile(out / ('音诺同传-' + argv[2] + '-Windows-x64.zip')) as z:
    assert z.testzip() is None and len(z.namelist()) == 8
    base = 'InnAIO Live/'
    assert z.read(base + 'InnAIOLive.exe') == Path('Windows/launcher/InnAIOLive.exe').read_bytes()
    assert z.read(base + '使用说明.txt').decode('utf-8-sig').replace('\r\n','\n') == Path('Windows/使用说明.txt').read_text()
    for f in ['index.html','style.css','app.js','engine.js','store.js','AppIcon.png']:
        root = Path('Resources' if f=='AppIcon.png' else 'Windows/src')
        assert z.read(base+'app/'+f)==(root/f).read_bytes(), f
print('Windows launcher, UI, engine, storage, icon and instructions match sources')
PY
