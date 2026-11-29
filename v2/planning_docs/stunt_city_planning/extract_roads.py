"""Extract road-generator RoadPoint curves from a .tscn into 2D map polylines (image coords:
px = x + 1088, py = z + 256, matching the top-down Blender render of StuntCity)."""
import re, sys, json, math

TSCN, OUT = sys.argv[1], sys.argv[2]
txt = open(TSCN).read()
blocks = re.split(r'\n(?=\[)', txt)


def mat(s):
    v = [float(x) for x in s.split(',')]
    # Godot Transform3D(xx, xy, xz, yx, yy, yz, zx, zy, zz, ox, oy, oz): basis columns x,y,z
    return [[v[0], v[3], v[6], v[9]], [v[1], v[4], v[7], v[10]], [v[2], v[5], v[8], v[11]]]


I = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]]


def mul(a, b):
    r = [[0] * 4 for _ in range(3)]
    for i in range(3):
        for j in range(4):
            r[i][j] = sum(a[i][k] * b[k][j] for k in range(3)) + (a[i][3] if j == 3 else 0)
    return r


nodes = {}
for b in blocks:
    m = re.match(r'\[node name="([^"]+)"(?: type="[^"]*")? parent="([^"]*)"', b)
    if not m:
        continue
    name, parent = m.groups()
    path = name if parent == "." else parent + "/" + name
    t = re.search(r'\ntransform = Transform3D\(([^)]*)\)', b)
    props = dict(re.findall(r'\n(prior_mag|next_mag|next_pt_init|prior_pt_init) = (.*)', b))
    nodes[path] = {"T": mat(t.group(1)) if t else I, "parent": parent, "props": props, "rp": 'ext_resource' not in b and '8_ercdn' in b}


def world(path):
    T = I
    chain = []
    p = path
    while p in nodes:
        chain.append(p)
        par = nodes[p]["parent"]
        if par == ".":
            break
        p = par
    for c in reversed(chain):
        T = mul(T, nodes[c]["T"])
    return T


def resolve(base, rel):
    rel = rel.strip().strip('NodePath("').rstrip('")')
    parts = base.split("/")[:-0 or None]
    cur = base.split("/")
    for seg in rel.split("/"):
        if seg == "..":
            cur = cur[:-1]
        elif seg:
            cur = cur + [seg]
    return "/".join(cur)


polys = []
for path, n in nodes.items():
    if not n["rp"] or "next_pt_init" not in n["props"]:
        continue
    nxt = resolve(path, n["props"]["next_pt_init"])
    if nxt not in nodes:
        continue
    A, B = world(path), world(nxt)
    pa = (A[0][3], A[2][3]); pb = (B[0][3], B[2][3])
    za = (A[0][2], A[2][2]); zb = (B[0][2], B[2][2])
    ma = float(n["props"].get("next_mag", 16)); mb = float(nodes[nxt]["props"].get("prior_mag", 16))
    d = (pb[0] - pa[0], pb[1] - pa[1])
    # road_segment._set_curve_point: handle_out = +z*mag (start), handle_in = -z*mag (end)
    sa = sb = 1
    # end point connected the other way round (its next points back at us): flip its handle
    back = nodes[nxt]["props"].get("next_pt_init")
    if back and resolve(nxt, back) == path:
        sb = -1
        mb = float(nodes[nxt]["props"].get("next_mag", 16))
    c1 = (pa[0] + sa * za[0] * ma, pa[1] + sa * za[1] * ma)
    c2 = (pb[0] - sb * zb[0] * mb, pb[1] - sb * zb[1] * mb)
    pts = []
    for i in range(21):
        t = i / 20; mt = 1 - t
        x = mt**3 * pa[0] + 3 * mt * mt * t * c1[0] + 3 * mt * t * t * c2[0] + t**3 * pb[0]
        z = mt**3 * pa[1] + 3 * mt * mt * t * c1[1] + 3 * mt * t * t * c2[1] + t**3 * pb[1]
        pts.append((round(x + 1088, 1), round(z + 256, 1)))
    polys.append({"container": path.rsplit("/", 1)[0], "pts": pts})

json.dump(polys, open(OUT, "w"))
from collections import Counter
print(len(polys), "segments", Counter(p["container"] for p in polys).most_common(40))
