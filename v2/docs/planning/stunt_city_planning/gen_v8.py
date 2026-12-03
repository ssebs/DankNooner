"""v8: grid-first road network.

Downtown / Canals / Docks sit on the 32 m tile grid the existing props use (house_1, business_1,
gas_station, garage = 1x1; business_2 = 2x1; park, skyscraper_01 = 2x2; school = 3x2), so they drop
in at 90-degree rotations. Roads are one tile wide. Only the ring, hill roads, spillway and island
track are curves. Every road end must land on a junction or be a marked cul-de-sac; the validator
lists anything that doesn't. Races are authored as waypoints, not shortest paths.

python3 gen_v8.py out.html [--check]   (run from this folder; reads chains_old.json, writes v8.svg)
"""
import heapq, json, math, random, sys
import geo

T = 32
W, H = 1600, 1376
geo.ISLAND = [(32, 128), (864, 128), (864, 672), (32, 672)]
geo.MAIN = [(960, 128), (1600, 128), (1600, 1376), (0, 1376), (0, 864), (704, 864), (960, 608)]
from geo import pip, on_land, dist_line, resample, crossings, poly_d

ISLAND, MAIN = geo.ISLAND, geo.MAIN
MAX_GRADE = 0.18  # bikes; hairpins sampled across the bend read steeper than they drive


def tc(i):
    return i * T + 16  # tile centre


def catmull(pts, n=12):
    P = [pts[0]] + list(pts) + [pts[-1]]
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * p1[j] + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(2)))
    out.append(P[-2])
    return out


def fillet(pts, r):
    """Polyline with rounded corners (radius r); straight parts stay exactly on the grid."""
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        u = ((a[0] - b[0]), (a[1] - b[1])); v = ((c[0] - b[0]), (c[1] - b[1]))
        lu, lv = math.hypot(*u), math.hypot(*v)
        u = (u[0] / lu, u[1] / lu); v = (v[0] / lv, v[1] / lv)
        ang = math.acos(max(-1, min(1, u[0] * v[0] + u[1] * v[1])))
        d = r / math.tan(ang / 2)
        p, q = (b[0] + u[0] * d, b[1] + u[1] * d), (b[0] + v[0] * d, b[1] + v[1] * d)
        for k in range(9):
            t = k / 8
            out.append(((1 - t) ** 2 * p[0] + 2 * (1 - t) * t * b[0] + t * t * q[0],
                        (1 - t) ** 2 * p[1] + 2 * (1 - t) * t * b[1] + t * t * q[1]))
    out.append(pts[-1])
    return out


# ---------------- terrain ----------------
PEAK = (1380, 516)
SPILL = catmull([(1330, 612), (1300, 700), (1290, 760), (1268, 900), (1276, 1040), (1300, 1110)])
POND = (1300, 556, 46, 36)       # reservoir on the hill: dam = the Crescent at the spillway head
BASIN = (1300, 1172, 56)          # waterfall pool at the foot of the spillway; canal flows out west
BOWL = (1420, 1170)               # trick-battle bowl, dry, beside the basin
CANAL = catmull([(1244, 1172), (1150, 1190), (1040, 1150), (940, 1170), (820, 1120), (720, 1104), (0, 1104)])
BROKEN = ((864, 368), (960, 368))


def height(p):
    x, y = p
    if not on_land(p, 0):
        return -1.0
    g = lambda cx, cy, sx, sy, a: a * math.exp(-(((x - cx) / sx) ** 2 + ((y - cy) / sy) ** 2) / 2)
    h = (g(*PEAK, 130, 145, 48)              # summit
         + g(1420, 225, 110, 70, 26)          # north ridge: cliff road runs along it
         + g(1260, 680, 70, 90, 16))          # south-west spur toward the spillway head
    h -= 10 * math.exp(-(dist_line(p, SPILL) / 38) ** 2) * min(1, h / 20)
    return max(0.0, h)


# ---------------- roads ----------------
# kind: ring | street | alley | hill | track | spill | gap ; layer 1 = elevated deck
# ends: "j" must meet a road, "cul" cul-de-sac, "open" intentionally loose (gap edge, bowl)
ROADS = []


def road(name, kind, pts, ends=("j", "j"), layer=0):
    ROADS.append(dict(name=name, kind=kind, pts=pts, ends=ends, layer=layer))


def hrow(r, c0, c1, kind="street", name="", ends=("j", "j")):
    road(name or f"row{r}", kind, [(tc(c), tc(r)) for c in range(c0, c1 + 1)], ends)


def vcol(c, r0, r1, kind="street", name="", ends=("j", "j")):
    road(name or f"col{c}", kind, [(tc(c), tc(r)) for r in range(r0, r1 + 1)], ends)


# Ring: grid-aligned straights (so streets meet it square), rounded corners, diagonal along the bay.
RING_PTS = [(tc(22), tc(28)), (tc(2), tc(28)), (tc(2), tc(40)), (tc(22), tc(40))]
road("ring-downtown", "ring", fillet(RING_PTS, 64))
road("ring-flyover", "ring", [(tc(22), tc(40)), (tc(40), tc(40))], layer=1)
road("ring-east", "ring", fillet([(tc(40), tc(40)), (tc(47), tc(40)), (tc(47), tc(6)), (tc(36), tc(6)), (tc(36), 464)], 80))
road("ring-bay", "ring", [(tc(36), 464), (tc(22), tc(28))])  # 45-degree, parallel to the bay shore

# Downtown: 4-tile pitch (3x3 lots), straight canal on row 34 with a bridge at every column.
for c in (6, 10, 14, 18):
    vcol(c, 28, 40)
vcol(22, 28, 40, name="col22")
for r in (32, 36):
    hrow(r, 2, 22)
# alleys on tile edges, street to street (Bay Bridge race shortcuts)
for x in (tc(8) + 16, tc(16) + 16):
    road(f"alley{x}", "alley", [(x, tc(28)), (x, tc(32))])
road("alley-e", "alley", [(tc(10), tc(38) + 16), (tc(18), tc(38) + 16)])

# Canals: 5-tile pitch; the canal meanders between rows 32 and 40, crossing only columns.
for c in (27, 32):
    vcol(c, 28, 40)
road("col37", "street", [(tc(37), tc(28)), (tc(37), tc(40))])
hrow(32, 22, 37)
hrow(28, 22, 37, name="row28-canals")
road("frontage", "street", [(tc(22), tc(40)), (tc(40), tc(40))])  # ground street under the flyover
# north triangle up to the bay ring
road("col27-n", "street", [(tc(27), 1632 - tc(27)), (tc(27), tc(28))])
road("col32-n", "street", [(tc(32), 1632 - tc(32)), (tc(32), tc(28))])

# Docks: quay road along the channel, two cross streets to the ring.
road("quay", "street", [(tc(31), tc(7)), (tc(31), 1632 - tc(31))])
hrow(7, 31, 36, name="docks-n")
hrow(11, 31, 36, name="docks-mid")
road("broken-w", "street", [BROKEN[1], (tc(31), tc(11))], ends=("open", "j"))

# Heights (hand-authored, grade-checked). Summit Drive continues docks-mid over the ring and sweeps
# up the north flank to Ridge Road; Ridge Road runs cliff -> summit -> spillway head (summit is a
# through-road, not a hub). Spillway drops in at the Crescent crossroads.
SUMMIT = (1380, 516)
HEAD = (1330, 612)
road("summit-drive", "hill", catmull([(tc(36), tc(11)), (1260, 350), (1320, 380), (1395, 400)]))
road("ridge-road", "hill", catmull([(1440, tc(6)), (1420, 290), (1395, 400), SUMMIT, (1410, 555), (1395, 590), (1365, 605), HEAD]))
road("crescent", "hill", catmull([(tc(37), tc(28)), (1212, 830), (1240, 750), (1262, 680), HEAD,
                                  (1400, 640), (1455, 655), (1490, 700), (tc(47), 740)]))
road("cul-1", "hill", catmull([(1455, 655), (1430, 720), (1420, 790)]), ends=("j", "cul"))
road("cul-2", "hill", catmull([(1260, 350), (1250, 420), (1240, 480)]), ends=("j", "cul"))
road("cul-3", "hill", catmull([(1420, 290), (1480, 320), (1500, 390)]), ends=("j", "cul"))
road("spillway", "spill", SPILL, ends=("j", "open"))
road("spill-exit", "street", [(tc(37), tc(32)), (1276, 1040)])  # safe ramp out before the falls
road("falls", "gap", [SPILL[-1], (BASIN[0], BASIN[1] + BASIN[2] + 14)], ends=("open", "open"))
road("falls-landing", "street", [(BASIN[0], BASIN[1] + BASIN[2] + 14), (tc(40), tc(40))], ends=("open", "j"))
road("bowl-n", "street", [(BOWL[0] + 64, BOWL[1]), (tc(47), BOWL[1])], ends=("open", "j"))
road("bowl-s", "street", [(BOWL[0], BOWL[1] + 64), (BOWL[0], tc(40))], ends=("open", "j"))

# Island: original road-generator track + bay bridge, bridge lands on downtown col 6.
_ch = json.load(open("chains_old.json"))
_mv = lambda pts: [(x + 40, y + 60) for x, y in pts]
_trk = _mv(_ch["IslandTrack"])
road("island-track", "track", catmull(_trk + _trk[:1], 12), ends=("open", "open"))
_br = catmull(_mv(_ch["Bridgeroad2"]), 12)
road("bay-bridge", "street", _br + [(tc(6), 800), (tc(6), tc(28))], ends=("open", "j"))
_near = min((p for p in ROADS[-2]["pts"]), key=lambda p: math.dist(p, BROKEN[0]))
road("gap", "gap", [BROKEN[1], BROKEN[0]], ends=("open", "open"))
road("broken-e", "street", catmull([_near, (760, 360), BROKEN[0]]), ends=("open", "open"))


# ---------------- graph ----------------
class Graph:
    def __init__(self):
        self.pts, self.layer, self.adj, self.kind, self.grid = [], [], {}, {}, {}

    def node(self, p, layer, r=6):
        gx, gy = int(p[0] // r), int(p[1] // r)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for n in self.grid.get((gx + i, gy + j, layer), []):
                    if math.dist(self.pts[n], p) < r:
                        return n
        n = len(self.pts)
        self.pts.append(p); self.layer.append(layer); self.adj[n] = []
        self.grid.setdefault((gx, gy, layer), []).append(n)
        return n

    def add(self, rd):
        pts = densify(rd["pts"], 8)
        prev = None
        for i, p in enumerate(pts):
            lay = rd["layer"] if 0 < i < len(pts) - 1 else 0  # deck ends ramp down to grade
            n = self.node(p, lay)
            if prev is not None and prev != n:
                w = math.dist(self.pts[prev], self.pts[n]) * 1
                self.adj[prev].append((n, w)); self.adj[n].append((prev, w))
                self.kind[(prev, n)] = self.kind[(n, prev)] = rd["kind"]
            prev = n

    def nearest(self, p, layer=0):
        return min((n for n in range(len(self.pts)) if self.layer[n] == layer), key=lambda n: math.dist(self.pts[n], p))

    def path(self, a, b):
        dist, prev, pq = {a: 0}, {}, [(0, a)]
        while pq:
            d, n = heapq.heappop(pq)
            if n == b:
                break
            if d > dist[n]:
                continue
            for m, w in self.adj[n]:
                if d + w < dist.get(m, 1e18):
                    dist[m], prev[m] = d + w, n
                    heapq.heappush(pq, (d + w, m))
        out = [b]
        while out[-1] in prev:
            out.append(prev[out[-1]])
        return list(reversed(out))


def densify(line, step):
    out = [line[0]]
    for a, b in zip(line, line[1:]):
        n = max(1, int(math.dist(a, b) // step))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
    return out


def snap_ends():
    """T-junctions: move a road end that sits on another road onto that road's nearest vertex."""
    for rd in ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            if end != "j":
                continue
            p = rd["pts"][idx]
            best = None
            for o in ROADS:
                if o is rd or o["layer"]:
                    continue
                for q in densify(o["pts"], 8):
                    d = math.dist(p, q)
                    if d < 14 and (best is None or d < best[0]):
                        best = (d, q)
            if best:
                rd["pts"][idx] = best[1]


snap_ends()
G = Graph()
for rd in ROADS:
    G.add(rd)


# ---------------- validation ----------------
def validate():
    probs = []
    for rd in ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            n = G.nearest(rd["pts"][idx])
            if end == "j" and len(G.adj[n]) < 2:
                probs.append(("loose end", rd["name"], G.pts[n]))
    ground = [rd for rd in ROADS if rd["layer"] == 0 and rd["kind"] != "spill"]
    for i, a in enumerate(ground):
        for b in ground[i + 1:]:
            for p, _ in crossings([a["pts"]], [b["pts"]]):
                n = G.nearest(p)
                if math.dist(G.pts[n], p) > 8:
                    probs.append(("crossing w/o junction", f'{a["name"]} x {b["name"]}', p))
    grades = {}
    for rd in ROADS:
        if rd["kind"] in ("hill", "ring", "street"):
            pts = resample(densify(rd["pts"], 4), 32)
            gs = [(abs(height(b) - height(a)) / max(1, math.dist(a, b)), a) for a, b in zip(pts, pts[1:])
                  if height(a) >= 0 and height(b) >= 0]
            if gs:
                grades[rd["name"]] = (max(gs), height(pts[0]), height(pts[-1]),
                                      sum(math.dist(a, b) for a, b in zip(pts, pts[1:])))
    for k, ((g, at), *_r) in grades.items():
        if g > MAX_GRADE:
            probs.append((f"grade {g:.0%}", k, at))
    return probs, grades


PROBS, GRADES = validate()
if "--check" in sys.argv:
    for k, ((g, at), h0, h1, L) in GRADES.items():
        if g > 0.04:
            print(f"{k:14s} max {g:5.1%} at {at[0]:.0f},{at[1]:.0f}  {h0:4.0f}->{h1:4.0f} m  {L:5.0f} m")
    for p in PROBS:
        print("PROBLEM", p)
    sys.exit()


# ---------------- lots: existing prop footprints on the tile grid ----------------
PROPS = {  # name: (w, h) tiles, colour
    "skyscraper_01": ((2, 2), "#5d6f88"), "business_2": ((2, 1), "#8a6d9e"), "business_1": ((1, 1), "#b07d4f"),
    "house_1": ((1, 1), "#e6c79c"), "park": ((2, 2), "#3f9a44"), "school": ((3, 2), "#c0504d"),
    "gas_station": ((1, 1), "#f2c94c"), "garage": ((1, 1), "#4fb3c9"),
}


def district(p):
    x, y = p
    if pip(p, ISLAND):
        return "island"
    if 960 <= x < 1184 and y < 880 and x + y < 1680:
        return "docks"
    if x < 736 and y > 896:
        return "downtown"
    if x < 1216 and y > 560:
        return "canals"
    return "heights"


def tile_map():
    road_t = set()
    for rd in ROADS:
        if rd["kind"] == "gap":
            continue
        for p in densify(rd["pts"], 4):
            road_t.add((int(p[0] // T), int(p[1] // T)))
    free = {}
    for c in range(W // T):
        for r in range(H // T):
            p = (tc(c), tc(r))
            if (c, r) in road_t or not on_land(p, 28):
                continue
            if (dist_line(p, CANAL) < 34 or dist_line(p, SPILL) < 30 or math.dist(p, BOWL) < 84
                    or math.dist(p, BASIN[:2]) < BASIN[2] + 24):
                continue
            free[(c, r)] = district(p)
    return road_t, free


def place_lots():
    road_t, free = tile_map()
    rng = random.Random(8)
    prefs = {"downtown": [("skyscraper_01", .3), ("business_2", .45), ("business_1", 1)],
             "canals": [("school", .02), ("park", .07), ("house_1", 1)],
             "docks": [("gas_station", .05), ("business_2", .8), ("garage", .3), ("business_1", 1)]}
    used, lots, once = set(), [], set()
    near_road = lambda c, r: any((c + dc, r + dr) in road_t for dc, dr in ((1, 0), (-1, 0), (0, 1), (0, -1)))
    for (c, r), d in sorted(free.items(), key=lambda kv: (kv[0][1], kv[0][0])):
        if d not in prefs or (c, r) in used:
            continue
        for name, pr in prefs[d]:
            if name in ("school", "gas_station") and name in once:
                continue
            if rng.random() > pr:
                continue
            (w, h), _ = PROPS[name]
            for ww, hh in ((w, h), (h, w)):
                fp = [(c + i, r + j) for i in range(ww) for j in range(hh)]
                if all(free.get(t) == d and t not in used for t in fp) and any(near_road(*t) for t in fp):
                    used.update(fp); lots.append((name, c, r, ww, hh)); once.add(name)
                    break
            else:
                continue
            break
    yards = [(c, r) for (c, r), d in free.items() if d in prefs and (c, r) not in used]
    return lots, yards


def hill_houses():
    out = []
    for rd in ROADS:
        if rd["kind"] != "hill":
            continue
        pts = resample(densify(rd["pts"], 4), 40)
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            tx, ty = b[0] - a[0], b[1] - a[1]
            L = math.hypot(tx, ty) or 1
            for sgn in (1, -1):
                p = (a[0] - ty / L * 30 * sgn, a[1] + tx / L * 30 * sgn)
                if (district(p) != "heights" or not on_land(p, 30) or dist_line(p, SPILL) < 34
                        or ((p[0] - POND[0]) / (POND[2] + 22)) ** 2 + ((p[1] - POND[1]) / (POND[3] + 22)) ** 2 < 1
                        or any(dist_line(p, o["pts"]) < 22 for o in ROADS if o["kind"] != "gap")
                        or any(math.dist(p, q) < 30 for q, _ in out)):
                    continue
                out.append((p, math.degrees(math.atan2(ty, tx))))
    return out


LOTS, YARDS = place_lots()
HOUSES = hill_houses()


# ---------------- render ----------------
def contours(levels, box=(1100, 130, 1600, 1100), step=8):
    x0, y0, x1, y1 = box
    xs, ys = list(range(x0, x1, step)), list(range(y0, y1, step))
    Hm = [[height((x, y)) for x in xs] for y in ys]
    segs = {L: [] for L in levels}
    for j in range(len(ys) - 1):
        for i in range(len(xs) - 1):
            c = [(xs[i], ys[j], Hm[j][i]), (xs[i + 1], ys[j], Hm[j][i + 1]), (xs[i + 1], ys[j + 1], Hm[j + 1][i + 1]), (xs[i], ys[j + 1], Hm[j + 1][i])]
            for L in levels:
                pts = []
                for k in range(4):
                    a, b = c[k], c[(k + 1) % 4]
                    if (a[2] - L) * (b[2] - L) < 0:
                        t = (L - a[2]) / (b[2] - a[2])
                        pts.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
                if len(pts) >= 2:
                    segs[L].append((pts[0], pts[1]))
    shade = [(x, y, Hm[j][i]) for j, y in enumerate(ys) for i, x in enumerate(xs) if Hm[j][i] > 2]
    return segs, shade, step


def base_svg(faded=False, show_lots=True):
    s = [f'<rect width="{W}" height="{H}" fill="#2f5f8f"/>']
    for poly in (ISLAND, MAIN):
        s.append(f'<polygon points="{" ".join(f"{x},{y}" for x, y in poly)}" fill="#4a8a3a" stroke="#c9a26b" stroke-width="24"/>')
    segs, shade, st = CONT
    for x, y, h in shade:
        s.append(f'<rect x="{x}" y="{y}" width="{st}" height="{st}" fill="#7a5a2a" opacity="{min(.5, h / 100):.2f}"/>')
    for L, sg in segs.items():
        s.append(f'<path d="{"".join(f"M{a[0]:.0f},{a[1]:.0f}L{b[0]:.0f},{b[1]:.0f}" for a, b in sg)}" stroke="#3d2f17" stroke-width="{2 if L % 20 == 0 else 1}" opacity=".5" fill="none"/>')
    s.append(f'<path d="M1168,140 L1600,140" stroke="#6b5233" stroke-width="10" stroke-dasharray="4 6"/>')  # cliff edge
    s.append(f'<g stroke="#000" stroke-opacity=".06" stroke-width="1">' + "".join(f'<path d="M{x},0V{H}"/>' for x in range(0, W, T))
             + "".join(f'<path d="M0,{y}H{W}"/>' for y in range(0, H, T)) + "</g>")
    if show_lots:
        op = .5 if faded else 1
        g = f'<g opacity="{op}">'
        for c, r in YARDS:
            g += f'<rect x="{c*T+3}" y="{r*T+3}" width="{T-6}" height="{T-6}" fill="#3c7a30"/>'
        for name, c, r, w, h in LOTS:
            g += f'<rect x="{c*T+2}" y="{r*T+2}" width="{w*T-4}" height="{h*T-4}" fill="{PROPS[name][1]}" stroke="#222" stroke-width="1.5"/>'
        for (x, y), a in HOUSES:
            g += f'<rect x="-11" y="-11" width="22" height="22" fill="{PROPS["house_1"][1]}" stroke="#222" stroke-width="1.5" transform="translate({x:.0f},{y:.0f}) rotate({a:.0f})"/>'
        s.append(g + "</g>")
    s.append(f'<path d="{poly_d(CANAL)}" fill="none" stroke="#2f5f8f" stroke-width="44"/>')
    s.append(f'<path d="{poly_d(SPILL)}" fill="none" stroke="#d4b07a" stroke-width="40"/>')
    s.append(f'<path d="{poly_d(SPILL)}" fill="none" stroke="#5aa0d8" stroke-width="7"/>')  # low-flow channel
    s.append(f'<ellipse cx="{POND[0]}" cy="{POND[1]}" rx="{POND[2]}" ry="{POND[3]}" fill="#3d76ad" stroke="#c9a26b" stroke-width="6"/>')
    s.append(f'<path d="M1296,598 Q1330,618 1350,606" fill="none" stroke="#9a9a9a" stroke-width="16"/>')  # dam
    s.append(f'<circle cx="{BASIN[0]}" cy="{BASIN[1]}" r="{BASIN[2]}" fill="#2f5f8f" stroke="#8a8a8a" stroke-width="5"/>')
    fx, fy = SPILL[-1]
    s.append(f'<path d="M{fx-18:.0f},{fy:.0f} h36" stroke="#fff" stroke-width="10" stroke-dasharray="4 3"/>')  # waterfall
    s.append(f'<circle cx="{BOWL[0]}" cy="{BOWL[1]}" r="64" fill="#c9a874" stroke="#8a7350" stroke-width="6"/>')
    (bx0, by), (bx1, _) = BROKEN
    s.append(f'<path d="M{bx0-24},{by} h40 M{bx1-16},{by} h40" stroke="#aaa" stroke-width="22"/>')
    g = f'<g opacity="{.5 if faded else 1}">'
    for rd in ROADS:
        d = poly_d(rd["pts"])
        k = rd["kind"]
        if k == "alley":
            g += f'<path d="{d}" fill="none" stroke="#2a2a2a" stroke-width="7" stroke-dasharray="12 7"/>'
        elif k in ("street", "hill", "track"):
            g += f'<path d="{d}" fill="none" stroke="#222" stroke-width="{16 if k == "track" else 13}" stroke-linejoin="round" stroke-linecap="round"/>'
    for rd in ROADS:
        if rd["kind"] == "ring":
            d = poly_d(rd["pts"])
            fill = "#d0d0d0" if rd["layer"] else "#5a5a5a"
            g += f'<path d="{d}" fill="none" stroke="#111" stroke-width="{30 if rd["layer"] else 24}" stroke-linejoin="round"/><path d="{d}" fill="none" stroke="{fill}" stroke-width="{19 if rd["layer"] else 13}" stroke-linejoin="round"/>'
    for (x, y), a in BRIDGES:
        g += f'<rect x="-24" y="-12" width="48" height="24" fill="#eee" stroke="#444" stroke-width="3" transform="translate({x:.0f},{y:.0f}) rotate({math.degrees(a):.0f})"/>'
    dots = []
    for n, nb in G.adj.items():
        if len(nb) >= 3 and G.layer[n] == 0 and all(math.dist(G.pts[n], q) > 20 for q in dots):
            dots.append(G.pts[n])
            x, y = G.pts[n]
            g += f'<circle cx="{x:.0f}" cy="{y:.0f}" r="5" fill="#fff" stroke="#222" stroke-width="1.5"/>'
    for rd in ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            if end == "cul":
                x, y = rd["pts"][idx]
                g += f'<circle cx="{x:.0f}" cy="{y:.0f}" r="17" fill="#222"/><circle cx="{x:.0f}" cy="{y:.0f}" r="7" fill="#4a8a3a"/>'
    for kind, name, p in PROBS:
        if p:
            g += f'<text x="{p[0]:.0f}" y="{p[1]+14:.0f}" fill="#ff2d2d" stroke="#fff" stroke-width="3" paint-order="stroke" font-size="40" font-weight="900" text-anchor="middle">✕</text>'
    s.append(g + "</g>")
    s.append(f'<text x="{(bx0+bx1)/2:.0f}" y="{by+13}" fill="#ff7a1a" font-size="38" font-weight="900" text-anchor="middle">✕</text>')
    return "".join(s)


CONT = contours([10, 20, 30, 40, 50])
BRIDGES = crossings([rd["pts"] for rd in ROADS if rd["kind"] != "gap" and rd["layer"] == 0], [CANAL])
BRIDGES += [b for b in crossings([rd["pts"] for rd in ROADS if rd["kind"] in ("hill", "street")], [SPILL])
            if math.dist(b[0], SPILL[0]) > 20 and math.dist(b[0], (1276, 1040)) > 20]


# ---------------- events: SSX-style courses ----------------
# Each race = a main line (routed on the road graph) + branches that split off and rejoin before the
# next checkpoint gate (RaceTask gates are sequential; wrong-way fires 40 m past the next gate, so a
# branch must keep heading toward it). Branch kinds:
#   shortcut = shorter but risky (gap, drop, miss = crash or water)
#   boost    = about the same length, trick terrain (rails, kickers): faster via boost, not distance
def route(wps):
    nodes = [G.nearest(p, lay) for p, lay in wps]
    seq = [nodes[0]]
    for a, b in zip(nodes, nodes[1:]):
        seq += G.path(a, b)[1:]
    return seq


def plen(line):
    return sum(math.dist(a, b) for a, b in zip(line, line[1:]))


def rail_along(name, p0, p1, off):
    pts = densify(ROADS[[r["name"] for r in ROADS].index(name)]["pts"], 4)
    i = min(range(len(pts)), key=lambda k: math.dist(pts[k], p0))
    j = min(range(len(pts)), key=lambda k: math.dist(pts[k], p1))
    seg = pts[min(i, j):max(i, j) + 1]
    return geo.offset(seg, off)


g0 = lambda x, y: ((x, y), 0)
TRACK_JOIN = ROADS[[r["name"] for r in ROADS].index("broken-e")]["pts"][0]
_tk = ROADS[[r["name"] for r in ROADS].index("island-track")]["pts"]
_ti = min(range(len(_tk)), key=lambda i: math.dist(_tk[i], TRACK_JOIN))


def along_track(m, sgn):
    i, acc = _ti, 0
    while acc < m:
        j = (i + sgn) % len(_tk)
        acc += math.dist(_tk[i], _tk[j]); i = j
    return _tk[i]


BRIDGE_START = ROADS[[r["name"] for r in ROADS].index("bay-bridge")]["pts"][0]
FALLS_TOP = SPILL[-1]
RACES = [
    dict(n=1, name="Heights Descent", typ="Stunt race",
         desc="Summit to the island: down Summit Drive, over the ring crossroads, through the Docks, across the broken bridge, finish on your track.",
         wps=[g0(*SUMMIT), g0(1395, 400), g0(1260, 350), g0(tc(36), tc(11)), g0(tc(31), tc(11)), g0(*BROKEN[1]), g0(*BROKEN[0]),
              g0(*TRACK_JOIN), g0(*along_track(250, -1)), g0(*along_track(500, -1)), g0(*along_track(760, -1))],
         gates=[(1290, 364), (tc(31), tc(11)), TRACK_JOIN],
         branches=[("shortcut", "Summit Park steps: stair set down the west face, handrail grind, rejoins Summit Drive",
                    catmull([SUMMIT, (1352, 462), (1330, 412), (1318, 382)])),
                   ("boost", "Warehouse roofs: kicker at the crossroads up onto the roofs, roof-to-roof gaps, drop to the quay",
                    [(tc(36) - 10, tc(11)), (1136, tc(10)), (1040, tc(10)), (tc(31) + 10, tc(11))])],
         feats=[("kicker", (1390, 462), "Summit crest: launch off the top"),
                ("rail", rail_along("summit-drive", (1345, 390), (1262, 350), -14), "Guardrail on the outside of the sweeper"),
                ("kicker", (tc(36), tc(11)), "Ring crossroads hump: downhill speed = big air"),
                ("gap", ((BROKEN[0][0] + BROKEN[1][0]) / 2, BROKEN[0][1]), "Broken-bridge gap over the channel"),
                ("boost", ((BROKEN[0][0] + BROKEN[1][0]) / 2, BROKEN[0][1] - 34), "Boost pickup at the gap apex")]),
    dict(n=2, name="Spillway", typ="Stunt race",
         desc="Start on the dam, drop into the spillway, then pick: safe ramp out to the street, or send it over the waterfall onto the flyover.",
         wps=[g0(1440, 650), g0(*HEAD), g0(1290, 760), g0(1268, 900), g0(1276, 1040), g0(tc(37), tc(32)), g0(tc(37), tc(40)),
              g0(tc(27), tc(40)), g0(tc(22), tc(40)), g0(tc(14), tc(40))],
         gates=[(1268, 900), (tc(22), tc(40))],
         branches=[("boost", "Falls gap: stay in the spillway, launch off the lip over the waterfall pool (miss = splash), land on the deck ramp, jump the unfinished deck section",
                    [(1276, 1040), FALLS_TOP, (BASIN[0], BASIN[1]), (BASIN[0], BASIN[1] + BASIN[2] + 14), (tc(40) - 4, tc(40) - 12),
                     (1000, tc(40) - 12), (tc(22) + 8, tc(40) - 12)])],
         feats=[("rail", rail_along("crescent", (1400, 640), (1300, 604), 13), "Dam railing grind on the start straight"),
                ("drop", HEAD, "Dam drop-in into the spillway"),
                ("kicker", (1298, 700), "Spillway walls are quarter-pipes: wall launches"),
                ("rail", geo.offset(resample(densify(SPILL, 4), 8)[30:62], 12), "Centre divider rail down the middle section"),
                ("gap", (BASIN[0], BASIN[1]), "Waterfall gap"),
                ("gap", (1000, tc(40) - 12), "Unfinished flyover section"),
                ("boost", (1000, tc(40) - 46), "Boost pickup at the deck-gap apex")]),
    dict(n=3, name="Bay Bridge", typ="Stunt race",
         desc="Island to Downtown over the bay bridge; the bridge deck lines up with the rooftops.",
         wps=[g0(*BRIDGE_START), g0(tc(6), tc(28)), g0(tc(6), tc(32)), g0(tc(14), tc(32)), g0(tc(14), tc(36)), g0(tc(22), tc(36)),
              g0(tc(22), tc(40)), g0(tc(32), tc(40))],
         gates=[(tc(10), tc(32)), (tc(27), tc(40))],
         branches=[("shortcut", "Rooftop run: off the bridge onto the roofs, cut diagonally across the block, hop the alley gap, drop to row 32",
                    [(tc(6), 860), (tc(7), tc(29)), (tc(8) + 16, tc(30) + 16), (tc(9), tc(31)), (tc(10), tc(32))]),
                   ("boost", "Canal rail: drop to the canal bank, grind the railing to the col-14 bridge",
                    [(tc(10), tc(32)), (tc(10), 1076), (tc(14) - 12, 1076), (tc(14), 1092)]),
                   ("boost", "Back alley: dumpster kickers, no traffic, out under the flyover",
                    [(tc(14), tc(36)), (tc(14), tc(38) + 16), (tc(18), tc(38) + 16), (tc(18), tc(40)), (tc(22), tc(40))])],
         feats=[("rail", rail_along("bay-bridge", (190, 690), (205, 850), 12), "Bridge railing: long grind across the bay"),
                ("kicker", (196, 768), "Bridge crown: air off the mid-span hump"),
                ("boost", (tc(8) + 16, tc(30) - 20), "Boost over the alley gap"),
                ("kicker", (tc(14), 1104), "Canal hump bridge")]),
    dict(n=4, name="Cliff Road", typ="Stunt race",
         desc="Along the cliff above the sea, down the coast road, back across the dam and down into Canals.",
         wps=[g0(tc(36), tc(8)), g0(tc(42), tc(6)), g0(tc(47), tc(14)), g0(tc(47), 740), g0(1455, 655), g0(*HEAD), g0(tc(37), tc(28)),
              g0(tc(27), tc(32))],
         gates=[(tc(47), 400), (1252, 712)],
         branches=[("shortcut", "Cliff jump: off a coast-road crest straight down onto the Crescent, skips the bend",
                    [(tc(47), 560), (1494, 610), (1455, 655)]),
                   ("boost", "Dam railing: grind the dam rail instead of riding the road",
                    rail_along("crescent", (1300, 604), (1400, 640), 13)[::-1])],
         feats=[("rail", rail_along("ring-east", (1200, 208), (1480, 208), 14), "Cliff guardrail: ~280 m grind above the sea"),
                ("kicker", (1440, tc(6)), "Ridge Road junction crest"),
                ("kicker", (tc(47), 330), "Coast-road rollers on the descent"),
                ("kicker", (1240, 750), "Crescent crest above Canals")]),
    dict(n=5, name="Canal Loop", typ="Time attack",
         desc="Zig-zag lap of Canals: six humped bridges, canal-bank rails between them.",
         wps=[g0(tc(22), tc(32)), g0(tc(27), tc(32)), g0(tc(27), tc(40)), g0(tc(32), tc(40)), g0(tc(32), tc(32)),
              g0(tc(37), tc(32)), g0(tc(37), tc(40)), g0(tc(22), tc(40)), g0(tc(22), tc(32))],
         gates=[(tc(32), tc(33)), (tc(37), tc(36))],
         branches=[("shortcut", "Bank rail: grind the canal railing from col 27 to col 32 instead of looping down to the frontage (fall off = canal)",
                    [(tc(27), 1150), (900, 1150), (980, 1140), (tc(32), 1130)])],
         feats=[("kicker", p, "Humped bridge") for (p, _a) in crossings([[(tc(c), tc(32)), (tc(c), tc(40))] for c in (22, 27, 32, 37)], [CANAL])]),
]
EXTRA = [(6, "Island Track", "Race / time attack", "Your original road-generator track, unchanged."),
         (7, "Spillway Bowl", "Trick battle", "Dry concrete bowl beside the waterfall pool (could be your stunt_battle_arena, 6x4 tiles)."),
         (8, "Summit Launch", "Crash launch", "Full send off the cliff road toward the sea.")]

ICON = {"kicker": ("▲", "#ffffff"), "drop": ("▼", "#ffffff"), "gap": ("✕", "#ff7a1a"), "boost": ("⚡", "#ffd23f"), "rail": ("═", "#ff9f1a")}
BR_COL = {"shortcut": "#2ee6ff", "boost": "#ffd23f"}


def near_i(line, p):
    return min(range(len(line)), key=lambda k: math.dist(line[k], p))


def compare(line, pts):
    i, j = sorted((near_i(line, pts[0]), near_i(line, pts[-1])))
    return plen(line[i:j + 1]), plen(pts), (i, j)


def gate_svg(line, p, label):
    k = min(range(len(line) - 1), key=lambda k: math.dist(line[k], p))
    a, b = line[k], line[k + 1]
    ang = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
    x, y = line[k]
    return (f'<g transform="translate({x:.0f},{y:.0f}) rotate({ang:.0f})"><rect x="-5" y="-26" width="10" height="52" fill="#fff" stroke="#111" stroke-width="3"/></g>'
            f'<text x="{x:.0f}" y="{y-32:.0f}" font-size="22" font-weight="900" fill="#fff" stroke="#111" stroke-width="4" paint-order="stroke" text-anchor="middle">{label}</text>')


def race_card(rc):
    seq = route(rc["wps"])
    line = [G.pts[n] for n in seq]
    L = plen(line)
    allp = line + [p for _k, _l, pts in rc["branches"] for p in pts]
    x0, y0 = min(p[0] for p in allp) - 110, min(p[1] for p in allp) - 110
    x1, y1 = max(p[0] for p in allp) + 110, max(p[1] for p in allp) + 110
    w, h = max(x1 - x0, 520), max(y1 - y0, 420)
    s = f'<svg viewBox="{x0:.0f} {y0:.0f} {w:.0f} {h:.0f}">{BASE_FADED}'
    s += f'<path d="{poly_d(line)}" fill="none" stroke="#ff4fa3" stroke-width="14" stroke-linejoin="round" stroke-linecap="round"/>'
    rows = []
    for kind, label, pts in rc["branches"]:
        s += f'<path d="{poly_d(pts)}" fill="none" stroke="{BR_COL[kind]}" stroke-width="9" stroke-dasharray="16 9" stroke-linejoin="round" marker-end="url(#ah-{kind})"/>'
        main_m, br_m, (i, j) = compare(line, pts)
        d = main_m - br_m
        note = f"saves ~{d:.0f} m" if d > 25 else ("same length" if abs(d) <= 25 else f"+{-d:.0f} m")
        skipped = [f"CP{k}" for k, g in enumerate(rc["gates"], 1) if i < near_i(line, g) < j]
        if skipped:
            note += f', <b style="color:#ff7b72">skips {"/".join(skipped)}</b>'
            BRANCH_PROBS.append((rc["name"], label.split(":")[0], skipped))
        rows.append(f'<li><b style="color:{BR_COL[kind]}">{kind}</b> ({note}): {label}</li>')
    feats = []
    for kind, where, label in rc["feats"]:
        sym, col = ICON[kind]
        if kind == "rail":
            s += f'<path d="{poly_d(where)}" fill="none" stroke="#ff9f1a" stroke-width="6"/>'
            where = where[len(where) // 2]
        else:
            s += (f'<circle cx="{where[0]:.0f}" cy="{where[1]:.0f}" r="15" fill="#222" stroke="{col}" stroke-width="3"/>'
                  f'<text x="{where[0]:.0f}" y="{where[1]+7:.0f}" font-size="19" font-weight="900" fill="{col}" text-anchor="middle">{sym}</text>')
        feats.append(f'<li><span style="color:{col}">{sym}</span> {label}</li>')
    for i, g in enumerate(rc["gates"], 1):
        s += gate_svg(line, g, f"CP{i}")
    st, en = line[0], line[-1]
    s += f'<circle cx="{st[0]:.0f}" cy="{st[1]:.0f}" r="26" fill="#ffd23f" stroke="#222" stroke-width="5"/><text x="{st[0]:.0f}" y="{st[1]+11:.0f}" font-size="30" font-weight="900" text-anchor="middle">{rc["n"]}</text>'
    s += f'<rect x="{en[0]-16:.0f}" y="{en[1]-16:.0f}" width="32" height="32" fill="#fff" stroke="#222" stroke-width="5"/>'
    s += "</svg>"
    ok = TARGET[0] <= L <= TARGET[1]
    body = (f'<h3>{rc["n"]}. {rc["name"]} <span class="typ">{rc["typ"]}</span></h3><p>{rc["desc"]}</p>'
            f'<p class="tags"><span style="color:{"#7ee787" if ok else "#ff7b72"}">main line ~{L:.0f} m (~{L/26:.0f}s)</span> · {len(rc["gates"])} checkpoints</p>'
            f'<div class="label">Branches</div><ul>{"".join(rows) or "<li>none</li>"}</ul>'
            f'<div class="label">On the line</div><ul>{"".join(feats)}</ul>')
    return f'<div class="card"><div class="card-image">{s}</div><div class="card-body">{body}</div></div>', L


ARROW = "<defs>" + "".join(
    f'<marker id="ah-{k}" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="3.5" markerHeight="3.5" orient="auto"><path d="M0,0L10,5L0,10z" fill="{c}"/></marker>'
    for k, c in BR_COL.items()) + "</defs>"
BASE = base_svg()
BASE_FADED = ARROW + base_svg(faded=True)
TARGET = (1600, 2300)  # 60-90 s at ~26 m/s

cards, lens, BRANCH_PROBS = "", [], []
for rc in RACES:
    c, L = race_card(rc)
    cards += c
    lens.append((rc["name"], L))
extra = "".join(f"<li><b>{n}. {nm}</b> ({t}): {d}</li>" for n, nm, t, d in EXTRA)

big = f'<svg viewBox="0 0 {W} {H}">{BASE}'
for t, x, y in (("DOCKS", 1070, 120), ("DOWNTOWN", 400, 1366), ("THE HEIGHTS", 1420, 330), ("CANALS", 960, 990),
                ("ISLAND", 450, 640), ("SPILLWAY", 1330, 900), ("CLIFF ROAD", 1340, 185)):
    big += f'<text x="{x}" y="{y}" font-size="36" font-weight="900" fill="#fff" stroke="#222" stroke-width="6" paint-order="stroke" text-anchor="middle">{t}</text>'
big += "</svg>"

legend = "".join(f'<span class="lg"><i style="background:{col}"></i>{nm} {w}×{h}</span>' for nm, ((w, h), col) in PROPS.items())
counts = {}
for nm, *_ in LOTS:
    counts[nm] = counts.get(nm, 0) + 1
n_j = BASE.count('r="5" fill="#fff"')
n_cul = sum(e == "cul" for r in ROADS for e in r["ends"])
probs = "".join(f"<li>{k}: {nm}</li>" for k, nm, _ in PROBS) or "<li>none</li>"

html = f"""<style>
  .maps svg {{ width: 100%; height: auto; display: block; border-radius: 6px; }}
  .top {{ display: grid; grid-template-columns: 1.6fr 1fr; gap: 20px; align-items: start; margin-bottom: 18px; }}
  .top li {{ font-size: 13px; line-height: 1.45; margin-bottom: 4px; }}
  .grid8 {{ display: grid; grid-template-columns: repeat(2, 1fr); gap: 14px; }}
  .grid8 .card-body .label {{ margin-top: 6px; }}
  .grid8 .card-body ul {{ padding-left: 18px; margin: 2px 0; }}
  .typ {{ font-size: 12px; color: #999; font-weight: 400; }}
  .grid8 .card-body h3 {{ font-size: 15px; margin: 4px 0; }}
  .grid8 .card-body p, .grid8 .card-body li {{ font-size: 12px; line-height: 1.35; margin: 2px 0; }}
  .tags {{ color: #ff4fa3; font-weight: 600; }}
  .sc {{ color: #bbb; }} ul.sc {{ padding-left: 16px; }}
  .lg {{ display: inline-block; font-size: 12px; margin: 0 10px 4px 0; }}
  .lg i {{ display: inline-block; width: 11px; height: 11px; margin-right: 4px; border: 1px solid #222; vertical-align: -1px; }}
</style>
<h2>v8.1: water on the hill, SSX-style race lines</h2>
<p class="subtitle">{W} × {H} m. Faint lines = 32 m tiles. Coloured squares = your existing prop scenes at their real footprints.</p>
<div class="top maps">
  <div>{big}<div style="margin-top:6px">{legend}</div></div>
  <div>
    <div class="label">What changed</div>
    <ul>
      <li><b>Grid where buildings are.</b> Downtown (4-tile pitch, 3×3 lots), Canals (5-tile pitch), Docks are axis-aligned on the 32 m tiles, roads one tile wide. Every prop drops in at 0/90°, no warping.</li>
      <li><b>Curves only where there are no lots:</b> ring corners, the bay diagonal, hill roads, spillway, island track.</li>
      <li><b>Every road end is a junction or a drawn cul-de-sac</b> (black ring). A validator lists loose ends and crossings without a junction; red ✕ on the map if any.</li>
      <li><b>Canal</b> runs straight along downtown row 34, then meanders gently through Canals between two streets, so it only crosses columns (bridges ~90°).</li>
      <li><b>Heights</b> hand-drawn: Summit Drive (continues the docks street), Ridge Road (cliff → summit → dam), Crescent (Canals → dam → coast road), 3 cul-de-sacs.</li>
      <li><b>Water:</b> reservoir pond on the hill; the Crescent runs across its dam. The spillway carries a thin low-flow channel down the middle and ends in a waterfall into a pool, which feeds the canal. The trick bowl moved beside the pool (dry).</li>
      <li><b>Flyover</b> deck with a ground street underneath (layering; races choose upper or lower).</li>
      <li><b>Races are courses, not routes:</b> main line + branches that split and rejoin between checkpoint gates (see below).</li>
    </ul>
    <div class="label">Numbers</div>
    <ul><li>{n_j} junctions, {n_cul} cul-de-sacs, {len(BRIDGES)} bridges (canal + spillway).</li>
      <li>Lots: {", ".join(f"{v} {k}" for k, v in sorted(counts.items(), key=lambda kv: -kv[1]))}, + {len(HOUSES)} hill houses (rotated).</li>
      <li>Max hill grade target {MAX_GRADE:.0%}.</li></ul>
    <div class="label">Validator problems</div>
    <ul>{probs}</ul>
  </div>
</div>
<h3>Races: SSX-style lines</h3>
<p class="subtitle">Pink = main line. <b style="color:#2ee6ff">Cyan dashed</b> = shortcut (shorter, risky). <b style="color:#ffd23f">Yellow dashed</b> = boost line (same length, trick terrain → boost). White bars = checkpoint gates; every branch rejoins before the next gate. Orange = rails.</p>
<div class="cards maps grid8">{cards}
</div>
<ul>{extra}</ul>
"""
open(sys.argv[1], "w").write(html)
open("v8.svg", "w").write(big.replace("<svg ", f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" ', 1))
print("branch problems", BRANCH_PROBS)
print("ok", "junctions", n_j, "bridges", len(BRIDGES), "lots", len(LOTS), "problems", len(PROBS))
for nm, L in lens:
    print(f"  {nm:16s} {L:5.0f} m  {L/26:4.0f}s")
