"""Offline macOS cross-build for this one launcher, using Apple Clang and Python 3.

For a Windows SDK build use the MSVC commands in README.md instead.
This file intentionally only accepts the sections, relocations and fixed Win32
imports needed for launcher.c. All executable instructions come from Clang.
"""
from collections import defaultdict
from pathlib import Path
from struct import pack, pack_into, unpack_from
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
BASE = 0x140000000
DLLS = {
    "KERNEL32.dll": ["ExitProcess", "GetEnvironmentVariableW", "GetFileAttributesW", "GetModuleFileNameW"],
    "ADVAPI32.dll": ["RegGetValueW"],
    "SHELL32.dll": ["ShellExecuteW"],
    "USER32.dll": ["MessageBoxW"],
}


def align(n, boundary=4096):
    return (n + boundary - 1) // boundary * boundary


def imports(rva):
    descriptor_size = 20 * (1 + len(DLLS))
    lookup = align(descriptor_size, 8)
    table_size = 8 * sum(len(names) + 1 for names in DLLS.values())
    data = bytearray(lookup + 2 * table_size)
    symbols = {}
    for index, (dll, names) in enumerate(DLLS.items()):
        pack_into("<5I", data, 20 * index, rva + lookup, 0, 0, rva + len(data), rva + lookup + table_size)
        data.extend(dll.encode("ascii") + b"\0")
        for name in names:
            if len(data) % 2:
                data.append(0)
            for pos in [lookup, lookup + table_size]:
                pack_into("<Q", data, pos, rva + len(data))
            symbols["__imp_" + name] = rva + lookup + table_size
            data.extend(b"\0\0" + name.encode("ascii") + b"\0")
            lookup += 8
        lookup += 8
    return data, symbols, (rva, descriptor_size), (rva + lookup, table_size)


def resources(rva):
    # Reuse native PNG representations from the product icon, including alpha.
    icns = (ROOT / "../../Resources/AppIcon.icns").read_bytes()
    icons = {}
    i = 8
    while i < len(icns):
        tag, size = unpack_from(">4sI", icns, i)
        assert size >= 8 and i + size <= len(icns)
        if tag in [b"icp4", b"icp5", b"ic12", b"ic07", b"ic08"]:
            png = icns[i + 8:i + size]
            w, h = unpack_from(">II", png, 16)
            assert w == h and png.startswith(b"\x89PNG")
            icons[w] = png
        i += size
    assert sorted(icons) == [16, 32, 64, 128, 256]
    ico = bytearray(pack("<HHH", 0, 1, len(icons)))
    group = ico.copy()
    offset = 6 + 16 * len(icons)
    entries = {}
    for index, (width, png) in enumerate(sorted(icons.items()), start=1):
        info = pack("<BBBBHHI", width % 256, width % 256, 0, 0, 1, 32, len(png))
        ico.extend(info + pack("<I", offset))
        group.extend(info + pack("<H", index))
        entries[index] = {0: png}
        offset += len(png)
    (ROOT / "app.ico").write_bytes(ico + b"".join(item[0] for item in entries.values()))
    tree = {3: entries, 14: {1: {0: group}}, 24: {1: {0: (ROOT / "app.manifest").read_bytes()}}}
    data = bytearray()
    leaves = []

    def directory(node):
        offset = len(data)
        data.extend(pack("<IIHHHH", 0, 0, 0, 0, 0, len(node)) + bytes(8 * len(node)))
        for index, (key, value) in enumerate(sorted(node.items())):
            target = len(data)
            if isinstance(value, dict):
                target |= 0x80000000
                directory(value)
            else:
                leaves.append((target, value))
                data.extend(bytes(16))
            pack_into("<II", data, offset + 16 + 8 * index, key, target)

    directory(tree)
    for offset, value in leaves:
        data.extend(bytes(-len(data) % 4))
        pack_into("<IIII", data, offset, rva + len(data), len(value), 0, 0)
        data.extend(value)
    return data


def link(obj):
    machine, count, _, sym_ptr, sym_count, optional, _ = unpack_from("<HHIIIHH", obj)
    assert machine == 0x8664 and optional == 0
    strings = sym_ptr + 18 * sym_count
    chunks = {name: bytearray() for name in (".text", ".rdata", ".pdata")}
    mapping, relocs = {}, []
    bss = 0
    for i in range(count):
        name, _, _, size, pos, reloc, _, num, _, flags = unpack_from("<8s6IHHI", obj, 20 + 40 * i)
        name = name.rstrip(b"\0").decode("ascii")
        if not size or name in (".debug$S", ".llvm_ad"):
            continue
        if name.startswith("/") and name[1:].isdigit():
            index = strings + int(name[1:])
            name = obj[index:obj.index(b"\0", index)].decode("ascii")
        if name == ".llvm_addrsig":
            continue
        if name == ".bss":
            assert not bss and not num
            bss = size
            mapping[i + 1] = (name, 0)
            continue
        if name == ".xdata":
            name = ".rdata"
        assert name in chunks and pos, name
        block = chunks[name]
        boundary = 1 << max(0, ((flags >> 20) & 15) - 1)
        block.extend(bytes(-len(block) % boundary))
        offset = len(block)
        mapping[i + 1] = (name, offset)
        block.extend(obj[pos:pos + size])
        for j in range(num):
            displacement, symbol, kind = unpack_from("<IIH", obj, reloc + j * 10)
            relocs.append((name, offset + displacement, symbol, kind))

    rvas = {}
    cursor = 4096
    for name, block in chunks.items():
        assert block
        rvas[name] = cursor
        cursor += align(len(block))
    rvas[".idata"] = cursor
    chunks[".idata"], external, imp, iat = imports(cursor)
    cursor += align(len(chunks[".idata"]))
    rvas[".bss"] = cursor
    chunks[".bss"] = bytearray()
    cursor += align(bss)
    rvas[".rsrc"] = cursor
    chunks[".rsrc"] = resources(cursor)
    cursor += align(len(chunks[".rsrc"]))

    symbols = {}
    entry = None
    i = 0
    while i < sym_count:
        name, value, section, _, _, aux = unpack_from("<8sIhHBB", obj, sym_ptr + 18 * i)
        if name.startswith(bytes(4)):
            offset = strings + unpack_from("<I", name, 4)[0]
            name = obj[offset:obj.index(b"\0", offset)]
        name = name.rstrip(b"\0").decode("ascii")
        if section in mapping:
            group, pos = mapping[section]
            symbols[i] = rvas[group] + pos + value
            if name == "startup":
                entry = symbols[i]
        elif section == 0:
            symbols[i] = external[name]
        i += 1 + aux
    assert entry and set(external.values()).issubset(symbols.values())

    fixups = defaultdict(list)
    for name, pos, symbol, kind in relocs:
        target, location = symbols[symbol], rvas[name] + pos
        block = chunks[name]
        if kind == 1:  # IMAGE_REL_AMD64_ADDR64: static folder-name pointers
            assert name == ".rdata"
            pack_into("<Q", block, pos, BASE + target + unpack_from("<Q", block, pos)[0])
            fixups[location & ~4095].append(0xA000 | (location & 4095))
        elif kind == 3:  # IMAGE_REL_AMD64_ADDR32NB: exception table
            pack_into("<I", block, pos, target + unpack_from("<I", block, pos)[0])
        elif 4 <= kind <= 9:  # IMAGE_REL_AMD64_REL32 through REL32_5
            pack_into("<i", block, pos, target + unpack_from("<i", block, pos)[0] - location - kind)
        else:
            raise ValueError(f"Unexpected COFF relocation {kind}")
    assert fixups
    rvas[".reloc"] = cursor
    chunks[".reloc"] = bytearray()
    for page, items in sorted(fixups.items()):
        if len(items) % 2:
            items.append(0)
        chunks[".reloc"].extend(pack("<II", page, 8 + len(items) * 2))
        chunks[".reloc"].extend(pack("<" + "H" * len(items), *items))
    image_size = cursor + align(len(chunks[".reloc"]))

    # PE32+ GUI; executable code is read-only, and writable memory is NX.
    flags = {".text": 0x60000020, ".bss": 0xc0000080, ".reloc": 0x42000040}
    header_size = align(64 + 24 + 240 + 40 * len(chunks), 512)
    image = bytearray(header_size)
    image[:2] = b"MZ"
    pack_into("<I", image, 60, 64)
    pack_into("<4sHHIIIHH", image, 64, b"PE\0\0", machine, len(chunks), 0, 0, 0, 240, 0x22)
    opt = 88
    initialized = sum(align(len(c), 512) for k, c in chunks.items() if k != ".text")
    pack_into("<HBB5IQII", image, opt, 0x20b, 14, 0, align(len(chunks[".text"]), 512),
              initialized, bss, entry, rvas[".text"], BASE, 4096, 512)
    pack_into("<6H4IHH", image, opt + 40, 6, 0, 1, 0, 6, 0, 0, image_size, header_size, 0, 2, 0x8160)
    pack_into("<4QII", image, opt + 72, 1 << 20, 4096, 1 << 20, 4096, 0, 16)
    directories = {1: imp, 12: iat}
    for index, name in [(2, ".rsrc"), (3, ".pdata"), (5, ".reloc")]:
        directories[index] = (rvas[name], len(chunks[name]))
    for index, pair in directories.items():
        pack_into("<II", image, opt + 112 + 8 * index, *pair)
    for i, (name, data) in enumerate(chunks.items()):
        size = align(len(data), 512)
        pack_into("<8s6IHHI", image, opt + 240 + i * 40, name.encode(), len(data) or bss, rvas[name],
                  size, len(image) if size else 0, 0, 0, 0, 0, flags.get(name, 0x40000040))
        image.extend(data + bytes(size - len(data)))
    return image


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        obj = Path(directory) / "launcher.obj"
        subprocess.run(["clang", "-target", "x86_64-pc-windows-msvc", "-ffreestanding", "-Oz",
                        "-Wall", "-Wextra", "-Werror", "-funwind-tables", "-DLINGOWAVE_FREESTANDING",
                        "-c", "launcher.c", "-o", obj], cwd=ROOT, check=True)
        exe = link(obj.read_bytes())
        (ROOT / "LingoWave.exe").write_bytes(exe)
        print(f"LingoWave.exe (Windows x64 GUI, {len(exe)} bytes)")
