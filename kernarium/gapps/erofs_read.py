# SPDX-License-Identifier: GPL-2.0-or-later
"""List or extract an EROFS image (plain, LZ4 or Zstandard with compact indexes).

usage: erofs_read.py IMAGE [OUTPUT-DIRECTORY]
"""
import pathlib
import struct
import sys


def unpack(algorithm, raw, size):
    raw = raw.lstrip(b"\0")
    if algorithm == 0:
        import lz4.block
        return lz4.block.decompress(raw, uncompressed_size=size)
    if algorithm == 3:
        import zstandard
        return zstandard.ZstdDecompressor().decompressobj().decompress(raw)[:size]
    sys.exit(f"compression {algorithm} is not supported")


class Erofs:
    def __init__(self, path):
        self.f = open(path, "rb")
        sb = self.at(1024, 128)
        if struct.unpack_from("<I", sb)[0] != 0xE0F5E1E2:
            sys.exit("not EROFS")
        self.block = 1 << sb[12]
        self.root = struct.unpack_from("<H", sb, 14)[0]
        self.meta = struct.unpack_from("<I", sb, 40)[0] * self.block

    def at(self, offset, size):
        self.f.seek(offset)
        return self.f.read(size)

    def inode(self, nid):
        base = self.meta + nid * 32
        raw = self.at(base, 64)
        form, xattrs, mode = struct.unpack_from("<HHH", raw)
        layout = (form >> 1) & 7
        if form & 1:
            size = struct.unpack_from("<Q", raw, 8)[0]
            head = 64
        else:
            size = struct.unpack_from("<I", raw, 8)[0]
            head = 32
        start = struct.unpack_from("<I", raw, 16)[0]
        extra = 12 + (xattrs - 1) * 4 if xattrs else 0
        return mode, size, layout, start, base + head + extra

    def data(self, nid):
        mode, size, layout, start, inline = self.inode(nid)
        if layout == 0:
            return self.at(start * self.block, size)
        if layout == 2:
            tail = size % self.block or (self.block if size else 0)
            # The last block is beside the inode.
            return self.at(start * self.block, size - tail) + self.at(inline, tail)
        if layout == 3:
            return self.compressed(size, inline)
        sys.exit(f"inode {nid}: data layout {layout} is not supported")

    def compressed(self, size, inline):
        head = (inline + 7) & ~7
        tail_size, advise, algorithms, clusters = struct.unpack("<2xHHBB", self.at(head, 8))
        if self.block != 4096 or clusters or advise & ~0x17:
            sys.exit(f"compressed file: advise {advise:#x}, clusters {clusters:#x} not supported")
        big = advise & 6
        base = head + 8
        total = -(-size // 4096)
        first = (32 - base % 32) // 4 % 8
        double = (total - first) // 16 * 16 if advise & 1 and first < total else 0
        index = self.at(base & ~31, total * 4 + 128)
        origin = base & ~31
        heads = []
        for lcn in range(total):
            n, pos, shift = lcn, base, 2
            if n >= first:
                pos, n = pos + first * 4, n - first
                if n < double:
                    shift = 1
                else:
                    pos, n = pos + double * 2, n - double
            pos += n << shift
            count = 2 if shift == 2 else 16
            width = ((count << shift) - 4) * 8 // count
            inside = pos & ((count << shift) - 1)
            pack = pos - inside - origin
            i = inside >> shift

            def bits(k):
                v = struct.unpack_from("<I", index, pack + width * k // 8)[0] >> (width * k & 7)
                return v & 0xFFF, v >> 12 & 3

            offset, kind = bits(i)
            if kind == 2:
                continue
            blocks = 0 if big else 1
            while i > 0:
                i -= 1
                low, other = bits(i)
                if not big:
                    if other == 2:
                        i -= low
                    if i >= 0:
                        blocks += 1
                elif other == 2:
                    if low & 0x800:
                        i -= 1
                        blocks += low & ~0x800
                    else:
                        i -= low - 2
                else:
                    blocks += 1
            where = struct.unpack_from("<I", index, pack + (count << shift) - 4)[0] + blocks
            heads.append((lcn * 4096 + offset, where, kind))
        out = bytearray(size)
        steps = [b[1] - a[1] for a, b in zip(heads, heads[1:])]
        for n, (start, where, kind) in enumerate(heads):
            end = heads[n + 1][0] if n + 1 < len(heads) else size
            # The last cluster says nothing of its length here: room for the largest.
            blocks = steps[n] if n < len(steps) else max([1, *steps])
            raw = self.at(where * 4096, blocks * 4096)
            if kind == 0:
                if advise & 0x10:
                    turn = start % 4096
                    raw = raw[turn:] + raw[:turn]
                out[start:end] = raw[:end - start]
            else:
                out[start:end] = unpack(algorithms & 15 if kind == 1 else algorithms >> 4, raw, end - start)
        return bytes(out)

    def entries(self, nid):
        data = self.data(nid)
        for base in range(0, len(data), self.block):
            block = data[base:base + self.block]
            count = struct.unpack_from("<H", block, 8)[0] // 12
            rows = [struct.unpack_from("<QHB", block, i * 12) for i in range(count)]
            for i, (child, offset, _) in enumerate(rows):
                end = rows[i + 1][1] if i + 1 < count else len(block)
                yield block[offset:end].split(b"\0")[0].decode(), child

    def walk(self, nid=None, path=""):
        for name, child in self.entries(self.root if nid is None else nid):
            if name in (".", ".."):
                continue
            mode, size, layout, _, _ = self.inode(child)
            here = f"{path}/{name}"
            yield here, child, mode, size, layout
            if mode & 0xF000 == 0x4000:
                yield from self.walk(child, here)


if __name__ == "__main__":
    image = Erofs(sys.argv[1])
    out = pathlib.Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
    for path, nid, mode, size, layout in image.walk():
        print(f"{mode:06o} {size:>10} layout={layout} {path}")
        if out and mode & 0xF000 == 0x8000:
            target = (out / path.lstrip("/")).resolve()
            if out not in target.parents:
                sys.exit(f"path leaves the output: {path}")
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(image.data(nid))
