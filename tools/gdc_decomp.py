"""Godot 4.7 .gdc (token buffer v101, zstd) -> readable GDScript. Reads HOOD.pck directly.

Usage: python gdc_decomp.py <path to HOOD.pck> <output folder>
For studying the game to write mods. Never share the output: it is the game's code (see README).
The loader has the same decompiler in GDScript (hood_modloader/gdc_source.gd, mods/HOOD_DUMP_SOURCES)."""
import struct, ctypes, sys, os, json
# zstd: set HOOD_LIBZSTD to a libzstd library (Git for Windows ships one in mingw64\bin).
_lib = os.environ.get("HOOD_LIBZSTD", r"C:\Program Files\Git\mingw64\bin\libzstd.dll")
z = ctypes.CDLL(_lib)
z.ZSTD_decompress.restype = ctypes.c_size_t
z.ZSTD_decompress.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t]
PCK, OUT = sys.argv[1], sys.argv[2]

TOK = ("EMPTY ANNOTATION IDENTIFIER LITERAL < <= > >= == != and or not && || ! & | ~ ^ << >> + - * ** / % = += -= *= **= /= %= <<= >>= &= |= ^= "
       "if elif else for while break continue pass return match when as assert await breakpoint class class_name const enum extends func in is "
       "namespace preload self signal static super trait var void yield [ ] { } ( ) , ; . .. ... : $ -> _ NEWLINE INDENT DEDENT PI TAU INF NAN "
       "VCS ` ? ERROR EOF").split()
assert TOK[59] == "extends" and TOK[84] == ":" and TOK[70] == "var"

def read_index(f):
    f.seek(20); flags, base, dirofs = struct.unpack('<IQQ', f.read(20))
    f.seek(dirofs); n = struct.unpack('<I', f.read(4))[0]; ents = {}
    for _ in range(n):
        l = struct.unpack('<I', f.read(4))[0]; path = f.read(l).rstrip(b'\0').decode()
        off, sz = struct.unpack('<QQ', f.read(16)); f.read(20); ents[path] = (off + base, sz)
    return ents

def decompress(b):
    magic, ver, dsz = struct.unpack_from('<4sII', b)
    assert magic == b'GDSC', magic
    if dsz == 0: return ver, b[12:]
    out = ctypes.create_string_buffer(dsz)
    r = z.ZSTD_decompress(out, dsz, b[12:], len(b) - 12)
    assert r == dsz, r
    return ver, out.raw

def q(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\t', '\\t').replace('\r', '\\r') + '"'

def fnum(x):
    if x != x: return "NAN"
    if x in (float('inf'), float('-inf')): return "INF" if x > 0 else "-INF"
    r = repr(x)
    return r if ('.' in r or 'e' in r) else r + ".0"

def decode(d):
    p = 0
    def u32():
        nonlocal p; v = struct.unpack_from('<I', d, p)[0]; p += 4; return v
    def var():
        nonlocal p
        t = u32(); typ = t & 0xFFFF; f64 = t & (1 << 16)
        def flt():
            nonlocal p
            if f64: v = struct.unpack_from('<d', d, p)[0]; p += 8
            else: v = struct.unpack_from('<f', d, p)[0]; p += 4
            return v
        if typ == 0: return "null"
        if typ == 1: return "true" if u32() else "false"
        if typ == 2:
            if f64: v = struct.unpack_from('<q', d, p)[0]; p += 8
            else: v = struct.unpack_from('<i', d, p)[0]; p += 4
            return str(v)
        if typ == 3: return fnum(flt())
        if typ in (4, 21):
            l = u32(); s = d[p:p + l].decode('utf8', 'replace'); p += (l + 3) & ~3
            return ("&" if typ == 21 else "") + q(s)
        if typ == 22:  # NodePath
            nn = u32()
            if nn & 0x80000000:
                nn &= 0x7FFFFFFF; ns = u32(); fl = u32()
                parts = []
                for _ in range(nn + ns):
                    l = u32(); parts.append(d[p:p + l].decode()); p += (l + 3) & ~3
                s = ("/" if fl & 1 else "") + "/".join(parts[:nn]) + "".join(":" + x for x in parts[nn:])
                return "^" + q(s)
            raise ValueError("old nodepath")
        if typ in (5, 6, 9, 10, 12, 13, 20):
            k = {5: 2, 6: 2, 9: 3, 10: 3, 12: 4, 13: 4, 20: 4}[typ]
            name = {5: "Vector2", 6: "Vector2i", 9: "Vector3", 10: "Vector3i", 12: "Vector4", 13: "Vector4i", 20: "Color"}[typ]
            if typ in (6, 10, 13): vals = [str(struct.unpack_from('<i', d, p + 4 * i)[0]) for i in range(k)]; p += 4 * k
            elif typ == 20: vals = [fnum(struct.unpack_from('<f', d, p + 4 * i)[0]) for i in range(k)]; p += 4 * k
            else: vals = [fnum(flt()) for _ in range(k)]
            return "%s(%s)" % (name, ", ".join(vals))
        raise ValueError("variant type %d" % typ)
    ic, cc, lc, tc = u32(), u32(), u32(), u32()
    ids = []
    for _ in range(ic):
        l = u32(); ids.append(''.join(chr(struct.unpack_from('<I', bytes(x ^ 0xb6 for x in d[p + 4 * j:p + 4 * j + 4]))[0]) for j in range(l))); p += 4 * l
    consts = [var() for _ in range(cc)]
    lines, cols = {}, {}
    for _ in range(lc): a = u32(); lines[a] = u32()
    for _ in range(lc): a = u32(); cols[a] = u32()
    toks = []
    while p < len(d):
        if d[p] & 0x80: t = struct.unpack_from('<I', d, p)[0]; p += 4
        else: t = d[p]; p += 1
        ln = u32(); toks.append((t & 0x7F, t >> 8, ln))
    return ids, consts, lines, cols, toks

NOSP_BEFORE = {")", "]", "}", ",", ".", ":", ";", "(", "["}
NOSP_AFTER = {"(", "[", "{", ".", "$", "@", "!", "~", "^", "&"}
OPS = set(TOK[4:40]) | {"->", "and", "or", "in", "is", "as", "not"}
UNARY_CTX = OPS | {"(", "[", "{", ",", ":", "return", "if", "elif", "while", "await", "", "=", "when", "assert"}

def render(ids, consts, lines, cols, toks):
    out = []; cur = ""; cur_line = None; prev = ""; base_col = None
    for i, (ty, arg, ln) in enumerate(toks):
        name = TOK[ty] if ty < len(TOK) else "<%d>" % ty
        if ty == 1: s = ids[arg] if ids[arg].startswith("@") else "@" + ids[arg]
        elif ty == 2: s = ids[arg]
        elif ty == 3: s = consts[arg]
        elif ty == 99: break
        else: s = name
        if i in lines:
            if cur.strip(): out.append(cur)
            col = cols.get(i, 1)
            ind = max(0, col - 1)
            while len(out) + 1 < lines[i]: out.append("")
            cur = "\t" * ind; prev = ""
        if prev == "":
            cur += s
        else:
            sp = True
            if s in NOSP_BEFORE and not (s == "(" and prev in OPS | {",", "return", "in", "not", "await", "if", "elif", "while", "and", "or", "="}) and not (s == "[" and prev in OPS | {",", "(", "return", "=", ":", "in", "["}) and not (s == "{" ): sp = False
            if s == ":" and prev == ")": sp = False
            if s == "=" and prev == ":": sp = True
            if prev in NOSP_AFTER: sp = False
            if prev == "-" and pprev in UNARY_CTX: sp = False
            if prev == ":" and s == "=": cur = cur[:-1] + " :"; sp = False
            if s == "(" and prev in ("func",): sp = True
            cur += (" " if sp else "") + s
        pprev = prev; prev = s
    if cur.strip(): out.append(cur)
    return "\n".join(out) + "\n"

f = open(PCK, 'rb'); ents = read_index(f)
ok = bad = 0; errs = []
for path, (o, s) in ents.items():
    if not path.endswith(".gdc"): continue
    f.seek(o); b = f.read(s)
    try:
        ver, d = decompress(b); src = render(*decode(d))
        dst = os.path.join(OUT, path[:-4] + ".gd"); os.makedirs(os.path.dirname(dst), exist_ok=True)
        open(dst, "w", encoding="utf8", newline="\n").write(src); ok += 1
    except Exception as e:
        bad += 1; errs.append((path, repr(e)))
print("decompiled", ok, "failed", bad); [print(" ", e) for e in errs[:20]]
