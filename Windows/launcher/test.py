"""macOS offline checks for the launcher logic and cross-built PE file."""
from pathlib import Path
from struct import unpack_from
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
import hashlib
import subprocess

root = Path(__file__).resolve().parent
exe = root / "InnAIOLive.exe"
with TemporaryDirectory() as tmp:
    test = Path(tmp) / "paths"
    subprocess.run(["clang", "-fshort-wchar", "-O2", "-Wall", "-Wextra", "-Werror",
                    "test_paths.c", "-o", test], cwd=root, check=True)
    subprocess.run([test], check=True)

raw = exe.read_bytes()
pe = unpack_from("<I", raw, 60)[0]
signature, arch, count = unpack_from("<4sHH", raw, pe)
assert signature == b"PE\0\0" and arch == 0x8664
opt = pe + 24
assert unpack_from("<H", raw, opt)[0] == 0x20B
subsystem, dll = unpack_from("<HH", raw, opt + 68)
assert subsystem == 2 and dll & 0x160 == 0x160
entry = unpack_from("<I", raw, opt + 16)[0]
base = unpack_from("<Q", raw, opt + 24)[0]
image = bytearray(unpack_from("<I", raw, opt + 56)[0])
sections = {}
end = 0
for i in range(count):
    at = opt + 240 + 40 * i
    name, size, addr, file_size, file_pos = unpack_from("<8sIIII", raw, at)
    name = name.rstrip(b"\0")
    flags = unpack_from("<I", raw, at + 36)[0]
    assert bool(flags & 0x20000000) == (name == b".text")
    assert bool(flags & 0x80000000) == (name == b".bss")
    assert addr >= end and addr % 4096 == 0 and file_pos % 512 == 0
    assert addr + size <= len(image) and file_pos + file_size <= len(raw)
    image[addr:addr + file_size] = raw[file_pos:file_pos + file_size]
    sections[name] = (addr, size)
    end = addr + size
code, code_size = sections[b".text"]
assert code <= entry < code + code_size
for index, name in [(2, b".rsrc"), (3, b".pdata"), (5, b".reloc")]:
    assert unpack_from("<II", raw, opt + 112 + 8 * index) == sections[name]
ro, ro_size = sections[b".rdata"]
pdata, size = sections[b".pdata"]
for pos in range(pdata, pdata + size, 12):
    start, stop, unwind = unpack_from("<III", image, pos)
    assert code <= start < stop <= code + code_size
    assert ro <= unwind < ro + ro_size and image[unwind] & 7 == 1

reloc, size = sections[b".reloc"]
page, block = unpack_from("<II", image, reloc)
assert block == size
names = []
for pos in range(reloc + 8, reloc + size, 2):
    value = unpack_from("<H", image, pos)[0]
    if value:
        assert value >> 12 == 10
        target = unpack_from("<Q", image, page + (value & 4095))[0] - base
        assert ro <= target < ro + ro_size
        names.append(image[target:ro + ro_size].decode("utf-16le", errors="ignore").split("\0")[0])
assert names == ["ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA"]

rsrc, size = sections[b".rsrc"]
def resources(offset=0):
    count = unpack_from("<H", image, rsrc + offset + 14)[0]
    values = {}
    for i in range(count):
        key, loc = unpack_from("<II", image, rsrc + offset + 16 + i * 8)
        if loc >> 31:
            values[key] = resources(loc & 0x7fffffff)
        else:
            start, n = unpack_from("<II", image, rsrc + loc)
            assert rsrc <= start < start + n <= rsrc + size
            values[key] = bytes(image[start:start + n])
    return values

tree = resources()
assert sorted(tree) == [3, 14, 24]
manifest = ElementTree.fromstring(tree[24][1][0])
assert manifest.find(".//{*}requestedExecutionLevel").get("level") == "asInvoker"
icons = [tree[3][i][0] for i in range(1, 6)]
assert all(png.startswith(b"\x89PNG\r\n\x1a\n") for png in icons)
assert [unpack_from(">I", png, 16)[0] for png in icons] == [16, 32, 64, 128, 256]
assert unpack_from("<HHH", tree[14][1][0]) == (0, 1, 5)
report = subprocess.check_output(["xcrun", "llvm-objdump", "-p", exe], text=True)
for name in ["ExitProcess", "GetEnvironmentVariableW", "GetFileAttributesW", "GetModuleFileNameW",
             "RegGetValueW", "ShellExecuteW", "MessageBoxW"]:
    assert name in report
assert report.count("DLL Name:") == 4
print("PASS Windows x64 structure: GUI, imports, unwind records, ASLR, NX, permissions, icons, manifest")
print("SHA-256", hashlib.sha256(raw).hexdigest())
