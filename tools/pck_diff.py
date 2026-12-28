#!/usr/bin/env python3
"""Lists the entries that differ between two Godot 4 .pck files (format 2-4), for diagnosing a
non-reproducible export. With --dump, also prints each differing entry of at most 64 KiB as
base64, so it can be inspected from a CI log. Read-only. Created By Shane BlackbuRn"""
import base64, hashlib, struct, sys


def entries(path):
    d = open(path, 'rb').read()
    if d[:4] != b'GDPC':
        sys.exit(f"{path}: not a Godot pack")
    fmt, = struct.unpack_from('<I', d, 4)
    base, = struct.unpack_from('<Q', d, 24)
    if fmt >= 3:
        p, = struct.unpack_from('<Q', d, 32)
    else:
        p = 24 + 8 + 16 * 4
    n, = struct.unpack_from('<I', d, p); p += 4
    out = {}
    for _ in range(n):
        l, = struct.unpack_from('<I', d, p); p += 4
        name = d[p:p + l].rstrip(b'\0').decode(); p += l
        off, size = struct.unpack_from('<QQ', d, p); p += 32 + 4
        start = (base if fmt >= 2 else 0) + off
        out[name] = d[start:start + size]
    return out


def main():
    args = [a for a in sys.argv[1:] if a != '--dump']
    dump = '--dump' in sys.argv
    if len(args) != 2:
        sys.exit("usage: pck_diff.py [--dump] A.pck B.pck")
    a, b = entries(args[0]), entries(args[1])
    differ = 0
    for k in sorted(set(a) | set(b)):
        x, y = a.get(k), b.get(k)
        if x == y:
            continue
        differ += 1
        h = lambda v: '-' if v is None else f"{hashlib.sha256(v).hexdigest()[:12]} {len(v)}B"
        print(f"DIFFERS {k}: {h(x)} vs {h(y)}")
        if dump and x is not None and y is not None and max(len(x), len(y)) <= 65536:
            for tag, v in (('A', x), ('B', y)):
                print(f"BASE64 {tag} {k} {base64.b64encode(v).decode()}")
    print(f"{differ} entries differ of {len(set(a) | set(b))}")
    return 1 if differ else 0


if __name__ == '__main__':
    sys.exit(main())
