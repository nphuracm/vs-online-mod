#!/usr/bin/env python3
"""Add the Play Once API to the exact CSM-patched 6.2.2.2 optimization DLL."""
import argparse
from hashlib import sha256
from pathlib import Path
import struct
import subprocess
import tempfile

BASE_SHA = "e3bdac20cda4f30047aaca733df4d8107698d31a6ec0022f5719a4621a2df1c8"
PAYLOAD = 0x47000  # matches base() in bridge.c
TRAMPOLINE = 0x9EC7  # NOP tail in the CSM-patched precise_audio_load_sound
SELECT = 0x9E33
DECODED = 0x9F12
MAGIC = 0x56534C31   # VSL1; private native call convention, not a GML sound ID
EXPORTS = ("vs_live_audio_available", "vs_live_audio_probe", "vs_live_audio_play",
           "vs_live_audio_release", "vs_live_pcm_layout", "vs_live_pcm_decode",
           "vs_live_image_layout", "vs_live_image_decode")


def align(n, by):
    return (n + by - 1) // by * by


class PE:
    def __init__(self, data):
        self.data = data
        self.pe, = struct.unpack_from("<I", data, 0x3C)
        assert data[self.pe:self.pe + 4] == b"PE\0\0"
        self.count, = struct.unpack_from("<H", data, self.pe + 6)
        self.opt = self.pe + 24
        self.table = self.opt + struct.unpack_from("<H", data, self.pe + 20)[0]
        self.sections = {}
        for i in range(self.count):
            name, *coords = struct.unpack_from("<8sIIII", data, self.table + i * 40)
            self.sections[name.rstrip(b"\0")] = coords

    def at(self, rva, size):
        for vsize, start, rawsize, raw in self.sections.values():
            if start <= rva and rva + size <= start + min(vsize, rawsize):
                return raw + rva - start
        raise ValueError(f"RVA 0x{rva:x} is not file-backed")

    def directory(self, i):
        return struct.unpack_from("<II", self.data, self.opt + 112 + 8 * i)

    def string(self, rva):
        start = self.at(rva, 1)
        return self.data[start:self.data.index(0, start)]

    def array(self, rva, fmt, n):
        return list(struct.unpack_from(f"<{n}{fmt}", self.data, self.at(rva, n * struct.calcsize(fmt))))

    def exports(self):
        rva, sz = self.directory(0)
        flags, stamp, major, minor, name, base, nf, nn, funcs, names, ords = struct.unpack_from(
            "<IIHHIIIIIII", self.data, self.at(rva, 40))
        addresses = self.array(funcs, "I", nf)
        assert not any(rva <= addr < rva + sz for addr in addresses), "forwarded export"
        named = {self.string(n): o for n, o in zip(self.array(names, "I", nn), self.array(ords, "H", nn))}
        return (flags, stamp, major, minor, self.string(name), base), addresses, named

    def unwind(self):
        rva, sz = self.directory(3)
        off = self.at(rva, sz)
        return list(struct.iter_unpack("<III", self.data[off:off + sz]))


def export_directory(pe, extra, rva):
    (flags, stamp, major, minor, name, base), funcs, names = pe.exports()
    for key, addr in extra.items():
        assert key not in names
        names[key] = len(funcs)
        funcs.append(addr)
    keys = sorted(names)
    func_off = 40
    name_off = func_off + len(funcs) * 4
    ord_off = name_off + len(keys) * 4
    dll_off = ord_off + len(keys) * 2
    strings = bytearray(name + b"\0")
    locs = []
    for key in keys:
        locs.append(rva + dll_off + len(strings))
        strings.extend(key + b"\0")
    return (struct.pack("<IIHHIIIIIII", flags, stamp, major, minor, rva + dll_off, base,
                        len(funcs), len(keys), rva + func_off, rva + name_off, rva + ord_off)
            + struct.pack(f"<{len(funcs)}I", *funcs) + struct.pack(f"<{len(keys)}I", *locs)
            + struct.pack(f"<{len(keys)}H", *(names[k] for k in keys)) + strings)


def jump(origin, target):
    return b"\xe9" + struct.pack("<i", target - origin - 5)


def patch(baseline, payload):
    if sha256(baseline).hexdigest() != BASE_SHA:
        raise ValueError("expected the original CSM-patched 6.2.2.2 DLL")
    pe = PE(baseline)
    result = bytearray(baseline)
    stock = bytes.fromhex("488b4d6031d241b8020000014531c9")
    # Check the private argc before the original loader clobbers it. The
    # private caller passes {decoder, duration}, then uses the stock worker.
    live = bytes.fromhex("488b4560488b30f20f1040084489cf")
    stub = b"\x41\x81\xf9" + struct.pack("<I", MAGIC) + bytes((0x75, len(live) + 5)) + live
    stub += jump(TRAMPOLINE + len(stub), DECODED)
    stub += stock
    stub += jump(TRAMPOLINE + len(stub), SELECT + len(stock))
    assert TRAMPOLINE + len(stub) <= DECODED
    before = pe.at(SELECT, len(stock))
    cave = pe.at(TRAMPOLINE, len(stub))
    assert result[before:before + len(stock)] == stock
    assert result[cave:cave + len(stub)] == b"\x90" * len(stub)
    result[before:before + len(stock)] = jump(SELECT, TRAMPOLINE) + b"\x90" * (len(stock) - 5)
    result[cave:cave + len(stub)] = stub

    assert payload.directory(1) == payload.directory(5) == (0, 0)
    sz, rva, _, raw = payload.sections[b".text"]
    assert rva == 0x1000
    section = bytearray(payload.data[raw:raw + sz])
    delta = PAYLOAD - rva
    funcs = pe.unwind()
    for start, end, info in payload.unwind():
        assert rva <= start < end <= rva + sz and rva <= info < rva + sz
        funcs.append((start + delta, end + delta, info + delta))
    unwind_off = align(len(section), 4)
    section.extend(bytes(unwind_off - len(section)))
    for f in funcs:
        section.extend(struct.pack("<III", *f))
    _, addrs, keys = payload.exports()
    assert set(keys) == {name.encode() for name in EXPORTS}
    extra = {k: addrs[o] + delta for k, o in keys.items()}
    assert all(PAYLOAD <= addr < PAYLOAD + sz for addr in extra.values())
    exp_off = len(section)
    exp = export_directory(pe, extra, PAYLOAD + exp_off)
    section.extend(exp)

    opt = pe.opt
    sa, fa = struct.unpack_from("<II", baseline, opt + 32)
    image, headers = struct.unpack_from("<II", baseline, opt + 56)
    assert image == PAYLOAD
    header = pe.table + pe.count * 40
    assert header + 40 <= headers and not any(result[header:header + 40])
    start, rawsize = align(len(result), fa), align(len(section), fa)
    result.extend(bytes(start - len(result)) + section + bytes(rawsize - len(section)))
    struct.pack_into("<8sIIIIIIHHI", result, header, b".vslive", len(section), PAYLOAD,
                     rawsize, start, 0, 0, 0, 0, 0x60000020)
    struct.pack_into("<H", result, pe.pe + 6, pe.count + 1)
    struct.pack_into("<I", result, opt + 4, struct.unpack_from("<I", baseline, opt + 4)[0] + rawsize)
    struct.pack_into("<I", result, opt + 56, align(PAYLOAD + len(section), sa))
    struct.pack_into("<II", result, opt + 112, PAYLOAD + exp_off, len(exp))
    struct.pack_into("<II", result, opt + 112 + 3 * 8, PAYLOAD + unwind_off, len(funcs) * 12)
    assert PE(result).unwind() == sorted(funcs)
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("baseline", type=Path, help="CSM-patched optimization DLL (e3bdac20…)")
    p.add_argument("output", type=Path, help="output DLL")
    a = p.parse_args()
    with tempfile.TemporaryDirectory(prefix="vsol-live-") as tmp:
        obj = Path(tmp) / "bridge.obj"
        dll = Path(tmp) / "payload.dll"
        subprocess.run(["clang", "--target=x86_64-pc-windows-msvc", "-O2", "-ffreestanding",
                        "-fno-stack-protector", "-funwind-tables", "-Wall", "-Wextra", "-Werror", "-c",
                        str(Path(__file__).with_name("bridge.c")), "-o", str(obj)], check=True)
        subprocess.run(["lld-link", "/dll", "/noentry", "/nodefaultlib", "/Brepro", "/merge:.rdata=.text",
                        f"/out:{dll}", str(obj)], check=True)
        result = patch(a.baseline.read_bytes(), PE(dll.read_bytes()))
    with a.output.open("xb") as f:
        f.write(result)
    print(sha256(result).hexdigest(), a.output)


if __name__ == "__main__":
    main()
