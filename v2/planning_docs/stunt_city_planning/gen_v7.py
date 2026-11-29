"""v7: 1.2x map, original island track, heightfield hill with grade-limited (A*) roads,
no downtown diagonal, 8 events routed over the real road graph with set-piece callouts."""
import heapq, json, math, sys
import geo

OUT = sys.argv[1]
S = 1.2
W, H = int(1344 * S), int(1152 * S)


def sc(pts):
    return [(x * S, y * S) for x, y in pts]


geo.ISLAND = sc([(40, 110), (720, 110), (720, 560), (40, 560)])
geo.MAIN = sc([(830, 110), (1344, 110), (1344, 1152), (0, 1152), (0, 700), (600, 700), (830, 450)])
from geo import pip, on_land, clip, offset, extend, resample, crossings, dist_line, poly_d, cubic_chain

ISLAND, MAIN = geo.ISLAND, geo.MAIN
CANAL2 = sc(geo.CANAL2)
PEAK = (1150 * S, 430 * S)
SPILL = sc(cubic_chain((1110, 520), [((1070, 600), (1040, 650), (1015, 720)),
                                       ((990, 810), (1060, 900), (1090, 1010))]))
BOWL = (1090 * S, 1015 * S)
_c = sc(geo.CANAL1)
_j = min(SPILL, key=lambda p: math.dist(p, _c[0]))
CANAL1 = [_j] + _c
BROKEN = ((720 * S, 300 * S), (830 * S, 300 * S))


def catmull(pts, n=16, closed=False):
    P = list(pts)
    P = ([P[-1]] + P + [P[0], P[1]]) if closed else ([P[0]] + P + [P[-1]])
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * p1[j] + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(2)))
    out.append(P[-2])
    return out


def simplify(line, eps=7.0):
    if len(line) < 3:
        return line
    a, b = line[0], line[-1]
    def d(p):
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy) or 1e-9
        return abs(dy * p[0] - dx * p[1] + b[0] * a[1] - b[1] * a[0]) / L
    i, dm = max(((i, d(p)) for i, p in enumerate(line[1:-1], 1)), key=lambda t: t[1])
    if dm > eps:
        return simplify(line[:i + 1], eps)[:-1] + simplify(line[i:], eps)
    return [a, b]


def chaikin(line, it=3):
    for _ in range(it):
        out = [line[0]]
        for a, b in zip(line, line[1:]):
            out += [(0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]), (0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1])]
        out.append(line[-1])
        line = out
    return line


# ---------------- terrain ----------------
def height(p):
    x, y = p
    if not on_land(p, 0):
        return -1.0
    g = lambda cx, cy, sx, sy, a: a * math.exp(-(((x - cx) / sx) ** 2 + ((y - cy) / sy) ** 2) / 2)
    h = (g(PEAK[0], PEAK[1], 105, 125, 52)                      # summit
         + g(PEAK[0] + 30, PEAK[1] - 170, 90, 70, 26)            # north ridge toward the cliff
         + g(PEAK[0] - 120, PEAK[1] + 150, 70, 90, 18)           # south-west spur
         + g(PEAK[0] + 150, PEAK[1] + 120, 80, 80, 14))          # east shoulder
    h -= 12 * math.exp(-(dist_line(p, SPILL) / 38) ** 2) * min(1, h / 20)  # spillway valley
    return max(0.0, h)


HILL_BOX = (int(990 * S), int(115 * S), W, int(820 * S))
CELL = 9


def grid_astar(a, b, reuse, max_grade=0.11):
    x0, y0, x1, y1 = HILL_BOX
    nx, ny = (x1 - x0) // CELL, (y1 - y0) // CELL
    to_c = lambda p: (int((p[0] - x0) / CELL), int((p[1] - y0) / CELL))
    to_p = lambda c: (x0 + c[0] * CELL + CELL / 2, y0 + c[1] * CELL + CELL / 2)
    hc = {}

    def hh(c):
        if c not in hc:
            hc[c] = height(to_p(c))
        return hc[c]

    start, goal = to_c(a), to_c(b)
    nbrs = [(dx, dy) for dx in (-2, -1, 0, 1, 2) for dy in (-2, -1, 0, 1, 2) if (dx, dy) != (0, 0) and math.gcd(abs(dx), abs(dy)) == 1]
    best = {start: 0}
    prev = {}
    pq = [(0, start)]
    while pq:
        f, c = heapq.heappop(pq)
        if c == goal:
            break
        for dx, dy in nbrs:
            n = (c[0] + dx, c[1] + dy)
            if not (0 <= n[0] < nx and 0 <= n[1] < ny):
                continue
            hn, hcur = hh(n), hh(c)
            if hn < 0:
                continue
            d = math.hypot(dx, dy) * CELL
            grade = abs(hn - hcur) / d
            if grade > max_grade:
                continue
            cost = d * (1 + (grade / max_grade) ** 2 * 1.5)
            if dist_line(to_p(n), SPILL) < 22:
                cost += 400  # don't build roads down the spillway
            if n in reuse:
                cost *= 0.35  # merge into existing roads -> branching, tree-like network
            g2 = best[c] + cost
            if g2 < best.get(n, 1e18):
                best[n] = g2
                prev[n] = c
                heapq.heappush(pq, (g2 + math.dist(to_p(n), to_p(goal)) * 0.9, n))
    path = [goal]
    while path[-1] in prev:
        path.append(prev[path[-1]])
    cells = list(reversed(path))
    for c in cells:
        reuse.add(c)
    return chaikin(simplify([a] + [to_p(c) for c in cells] + [b], 10), 4)


RING = catmull(sc([(870, 300), (960, 175), (1100, 140), (1260, 150), (1320, 260), (1325, 520), (1310, 800),
                   (1290, 1100), (1000, 1110), (700, 1115), (380, 1110), (60, 1100), (45, 900), (60, 760),
                   (330, 745), (560, 745), (700, 640), (815, 470)]), closed=True)
ELEVATED = [p for p in RING if 560 * S < p[0] < 1010 * S and p[1] > 1050 * S]


def district(p):
    x, y = p
    if pip(p, ISLAND):
        return "island"
    if height(p) > 6:
        return "heights"
    if x < 1000 * S and y < 640 * S:
        return "docks"
    if x < 600 * S and y > 690 * S:
        return "downtown"
    return "canals"


# ---------------- roads ----------------
def build():
    R = {"arterial": [RING], "street": [], "alley": [], "hill": [], "track": [], "spill": [SPILL]}
    canal_ext = extend(CANAL1, 600)

    def warped(spacing_long, spacing_cross, keep, depth=700, bend_amt=0.2):
        out = []
        k = 1
        while k * spacing_long < depth:
            for sgn in (-1, 1):
                out += clip(offset(canal_ext, sgn * (k * spacing_long - spacing_long / 2 + 28)), keep)
            k += 1
        dense = resample(canal_ext, 6)
        acc = 0
        for m in range(1, len(dense) - 1):
            acc += math.dist(dense[m - 1], dense[m])
            if acc < spacing_cross:
                continue
            acc = 0
            p, a, b = dense[m], dense[m - 1], dense[m + 1]
            tx, ty = b[0] - a[0], b[1] - a[1]
            L = math.hypot(tx, ty) + 1e-9
            nx_, ny_ = -ty / L, tx / L
            bend = bend_amt * math.sin(m * 1.7)
            out += clip([(p[0] + nx_ * t + tx / L * bend * t * abs(t) / 400, p[1] + ny_ * t + ty / L * bend * t * abs(t) / 400)
                         for t in range(-700, 701, 8)], keep)
        return out

    dt = lambda p: on_land(p) and district(p) == "downtown"
    cd = lambda p: on_land(p) and district(p) == "canals"
    R["street"] += warped(105, 110, dt)
    R["street"] += warped(175, 175, cd, bend_amt=0.25)
    k = 1
    while k * 105 < 700:  # alleys every other block, downtown only
        for sgn in (-1, 1):
            R["alley"] += clip(offset(canal_ext, sgn * (k * 105 + 28)), dt, 60)
        k += 2
    # docks: quay roads parallel to the ring + container-yard spurs
    dk = lambda p: on_land(p, 30) and district(p) == "docks"
    for d in (-80, -160, 80):
        R["street"] += clip(offset(RING, d), dk, 90)
    rs = resample(RING, 6)
    acc = 0
    for m in range(1, len(rs) - 1):
        acc += math.dist(rs[m - 1], rs[m])
        if acc < 140 or district(rs[m]) != "docks":
            continue
        acc = 0
        a, b = rs[m - 1], rs[m + 1]
        tx, ty = b[0] - a[0], b[1] - a[1]
        L = math.hypot(tx, ty) + 1e-9
        R["street"] += clip([(rs[m][0] - ty / L * t, rs[m][1] + tx / L * t) for t in range(-260, 261, 8)], dk, 70)
    # heights: grade-limited roads from the ring up to the summit + branches with cul-de-sacs
    summit = (PEAK[0], PEAK[1] + 6)
    reuse = set()
    climbs = [((1000 * S, 585 * S), summit),            # Summit Drive, from the west (docks side)
              ((1180 * S, 162 * S), summit),            # Ridge Road, from the cliff road
              ((1318 * S, 610 * S), summit),            # east descent
              ((1110 * S, 760 * S), summit)]            # from the canals, past the spillway head
    for a, b in climbs:
        R["hill"].append(grid_astar(a, b, reuse))
    culdesacs = []
    for target in ((1060 * S, 420 * S), (1240 * S, 330 * S), (1250 * S, 560 * S), (1080 * S, 680 * S)):
        line = grid_astar(summit, target, reuse)
        R["hill"].append(line)
        culdesacs.append(target)
    # island: original road-generator track (RoadPoint chain, smoothed), moved onto the bigger island
    dx, dy = 40, 60
    for name, pts in json.load(open("chains_old.json")).items():
        if name not in ("IslandTrack", "Bridgeroad2"):
            continue
        pts = [(x + dx, y + dy) for x, y in pts]
        line = catmull(pts, 12, closed=(name == "IslandTrack"))
        if name == "Bridgeroad2":
            line = line + [(line[-1][0], 760 * S)]  # reach the mainland ring across the wider channel
            R["street"].append(line)
        else:
            R["track"].append(line)
    track_pts = [p for l in R["track"] for p in l]
    near = min(track_pts, key=lambda p: math.dist(p, BROKEN[0]))
    R["street"].append(catmull([near, ((near[0] + BROKEN[0][0]) / 2, (near[1] + BROKEN[0][1]) / 2 + 20), BROKEN[0]]))
    R["street"].append(catmull([(BROKEN[1][0], BROKEN[1][1]), (BROKEN[1][0] + 60, BROKEN[1][1] + 10), (900 * S, 330 * S)]))
    return R, culdesacs


# ---------------- road graph + routing ----------------
class Graph:
    def __init__(self):
        self.pts, self.adj, self.grid, self.kind = [], {}, {}, {}

    def node(self, p, r=11):
        gx, gy = int(p[0] // r), int(p[1] // r)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for n in self.grid.get((gx + i, gy + j), []):
                    if math.dist(self.pts[n], p) < r:
                        return n
        n = len(self.pts)
        self.pts.append(p)
        self.adj[n] = []
        self.grid.setdefault((gx, gy), []).append(n)
        return n

    def add(self, line, kind):
        prev = None
        for p in resample(line, 10) + [line[-1]]:
            n = self.node(p)
            if prev is not None and prev != n:
                w = math.dist(self.pts[prev], self.pts[n]) * {"alley": 0.8, "spill": 3.0}.get(kind, 1.0)
                self.adj[prev].append((n, w))
                self.adj[n].append((prev, w))
                self.kind[(prev, n)] = self.kind[(n, prev)] = kind
            prev = n

    def nearest(self, p):
        return min(range(len(self.pts)), key=lambda n: math.dist(self.pts[n], p))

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


def route(G, waypoints):
    nodes = [G.nearest(w) for w in waypoints]
    seq = [nodes[0]]
    for a, b in zip(nodes, nodes[1:]):
        seq += G.path(a, b)[1:]
    return seq


def set_pieces(G, seq):
    line = [G.pts[n] for n in seq]
    kinds = [G.kind.get((a, b), "") for a, b in zip(seq, seq[1:])]
    length = sum(math.dist(a, b) for a, b in zip(line, line[1:]))
    bridges = crossings([line], [CANAL1, CANAL2])
    drop = sum(1 for k in kinds if k == "spill") > 0
    gap = any(math.dist(p, ((BROKEN[0][0] + BROKEN[1][0]) / 2, BROKEN[0][1])) < 70 for p in line)
    fly = any(math.dist(p, q) < 15 for p in line[::3] for q in ELEVATED[::4])
    hill_m = sum(math.dist(G.pts[a], G.pts[b]) for (a, b), k in zip(zip(seq, seq[1:]), kinds) if k == "hill")
    alley_m = sum(math.dist(G.pts[a], G.pts[b]) for (a, b), k in zip(zip(seq, seq[1:]), kinds) if k == "alley")
    drop_h = max(height(p) for p in line) - min(height(p) for p in line)
    return dict(line=line, length=length, bridges=bridges, drop=drop, gap=gap, fly=fly, hill_m=hill_m, alley_m=alley_m, drop_h=drop_h)


# ---------------- render ----------------
def contour_segments(levels, step=10):
    x0, y0, x1, y1 = HILL_BOX
    xs = list(range(x0, x1, step)); ys = list(range(y0, y1, step))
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
                if len(pts) == 4:
                    segs[L].append((pts[2], pts[3]))
    return segs, xs, ys, Hm


def base_svg(R, culdesacs, faded=False):
    op = 0.45 if faded else 1
    s = [f'<rect width="{W}" height="{H}" fill="#2f5f8f"/>']
    for poly in (ISLAND, MAIN):
        s.append(f'<polygon points="{" ".join(f"{x:.0f},{y:.0f}" for x, y in poly)}" fill="#4a8a3a" stroke="#c9a26b" stroke-width="24"/>')
    s.append(f'<polygon points="{996:.0f},{132:.0f} {1200:.0f},{132:.0f} {1170:.0f},{768:.0f} {840:.0f},{768:.0f} {996:.0f},{540:.0f}" fill="#8d8d8d" opacity=".35"/>')
    s.append(f'<polygon points="14,846 {600*S:.0f},846 {600*S:.0f},{1140*S:.0f} 14,{1140*S:.0f}" fill="#c58bb0" opacity=".3"/>')
    for (x, y, h) in TERRAIN_CELLS:
        s.append(f'<rect x="{x}" y="{y}" width="12" height="12" fill="#7a5a2a" opacity="{min(0.55, h / 95):.2f}"/>')
    for L, segs in CONTOURS.items():
        d = "".join(f"M{a[0]:.0f},{a[1]:.0f}L{b[0]:.0f},{b[1]:.0f}" for a, b in segs)
        s.append(f'<path d="{d}" stroke="#3d2f17" stroke-width="{2.2 if L % 20 == 0 else 1}" opacity=".55" fill="none"/>')
    s.append(f'<path d="{poly_d(CANAL1)}" fill="none" stroke="#2f5f8f" stroke-width="44"/>')
    s.append(f'<path d="{poly_d(CANAL2)}" fill="none" stroke="#2f5f8f" stroke-width="40"/>')
    s.append(f'<path d="{poly_d(SPILL)}" fill="none" stroke="#d4b07a" stroke-width="38"/>')
    s.append(f'<circle cx="{BOWL[0]:.0f}" cy="{BOWL[1]:.0f}" r="62" fill="#c9a874" stroke="#8a7350" stroke-width="6"/>')
    (bx0, by), (bx1, _) = BROKEN
    s.append(f'<path d="M{bx0-10:.0f},{by:.0f} h48 M{bx1-38:.0f},{by:.0f} h48" stroke="#aaa" stroke-width="34"/>')
    g = f'<g opacity="{op}">'
    for l in R["alley"]:
        g += f'<path d="{poly_d(l)}" fill="none" stroke="#333" stroke-width="5" stroke-dasharray="10 8"/>'
    for l in R["street"] + R["hill"]:
        g += f'<path d="{poly_d(l)}" fill="none" stroke="#222" stroke-width="12" stroke-linejoin="round" stroke-linecap="round"/>'
    for l in R["track"]:
        g += f'<path d="{poly_d(l)}" fill="none" stroke="#222" stroke-width="16" stroke-linejoin="round"/>'
    for (x, y) in culdesacs:
        g += f'<circle cx="{x:.0f}" cy="{y:.0f}" r="13" fill="#222"/>'
    for l in R["arterial"]:
        g += f'<path d="{poly_d(l)}" fill="none" stroke="#111" stroke-width="24"/><path d="{poly_d(l)}" fill="none" stroke="#555" stroke-width="13"/>'
    g += f'<path d="{poly_d(ELEVATED)}" fill="none" stroke="#111" stroke-width="32"/><path d="{poly_d(ELEVATED)}" fill="none" stroke="#d0d0d0" stroke-width="21"/>'
    for (x, y), a in BRIDGES:
        g += f'<rect x="-30" y="-11" width="60" height="22" fill="#eee" stroke="#444" stroke-width="3" transform="translate({x:.0f},{y:.0f}) rotate({math.degrees(a):.0f})"/>'
    g += "</g>"
    s.append(g)
    s.append(f'<text x="{(bx0+bx1)/2:.0f}" y="{by+14:.0f}" fill="#ff7a1a" font-size="42" font-weight="900" text-anchor="middle">✕</text>')
    return "".join(s)


R, CULDESACS = build()
CONTOURS, _xs, _ys, _Hm = contour_segments([10, 20, 30, 40, 50])
TERRAIN_CELLS = [(x, y, _Hm[j][i]) for j, y in enumerate(_ys) for i, x in enumerate(_xs) if _Hm[j][i] > 2 and i % 1 == 0][::1]
TERRAIN_CELLS = [(x, y, h) for (x, y, h) in TERRAIN_CELLS if (x // 10) % 1 == 0]
ALL = R["arterial"] + R["street"] + R["hill"]
BRIDGES = crossings(ALL, [CANAL1, CANAL2])
INTER = crossings(ALL, ALL, same=True)

G = Graph()
R["gap"] = [[(BROKEN[0][0] - 10, BROKEN[0][1]), (BROKEN[1][0] + 10, BROKEN[1][1])]]
for k in ("arterial", "street", "hill", "alley", "spill", "track", "gap"):
    for l in R[k]:
        G.add(l, k)

SUMMIT = PEAK
EVENTS = [
    (1, "Heights Descent", "Stunt race", [SUMMIT, (1000 * S, 585 * S), (560 * S, 870 * S), (300 * S, 960 * S)],
     "Switchbacks down Summit Drive, then west over the canal bridges to Canal Plaza."),
    (2, "Spillway", "Stunt race", [(1110 * S, 520 * S), BOWL, (900 * S, 1110 * S), (420 * S, 1110 * S)],
     "Drop into the spillway at the top of the valley, through the bowl, out onto the flyover."),
    (3, "Broken Bridge", "Stunt race", [(250 * S, 1050 * S), (520 * S, 760 * S), (880 * S, 520 * S), (900 * S, 330 * S), (540 * S, 300 * S)],
     "Downtown alleys north, up the docks, then jump the broken bridge onto the island."),
    (4, "Cliff Road", "Stunt race", [(205, 700), (700 * S, 640 * S), (1100 * S, 140 * S), (1325 * S, 520 * S), BOWL],
     "Off the island, along the cliff road above the bay, then down the east side to the bowl."),
    (5, "Canal Loop", "Time attack", [(560 * S, 760 * S), (300 * S, 1050 * S), (900 * S, 1000 * S), (950 * S, 760 * S), (560 * S, 760 * S)],
     "A lap of the canals: every crossing is a humped bridge."),
    (6, "Island Track", "Race / time attack", None,
     "Your original road-generator track, unchanged."),
    (7, "Spillway Bowl", "Trick battle", None,
     "Concrete bowl where the spillway meets the canal."),
    (8, "Summit Launch", "Crash launch / mega ramp", None,
     "Full send off the cliff road toward the bay."),
]


def event_svg(n, wps, extra=""):
    s = f'<svg viewBox="0 0 {W} {H}">{BASE_FADED}'
    info = None
    if wps:
        seq = route(G, wps)
        info = set_pieces(G, seq)
        s += f'<path d="{poly_d(info["line"])}" fill="none" stroke="#ff4fa3" stroke-width="15" stroke-linejoin="round" stroke-linecap="round"/>'
        for (x, y), _ in info["bridges"]:
            s += f'<text x="{x:.0f}" y="{y+14:.0f}" fill="#fff" stroke="#222" stroke-width="4" paint-order="stroke" font-size="40" text-anchor="middle">▲</text>'
        st = info["line"][0]
        s += f'<circle cx="{st[0]:.0f}" cy="{st[1]:.0f}" r="30" fill="#ffd23f" stroke="#222" stroke-width="5"/><text x="{st[0]:.0f}" y="{st[1]+12:.0f}" font-size="34" font-weight="900" text-anchor="middle">{n}</text>'
        en = info["line"][-1]
        s += f'<rect x="{en[0]-18:.0f}" y="{en[1]-18:.0f}" width="36" height="36" fill="#fff" stroke="#222" stroke-width="5"/>'
    s += extra + "</svg>"
    return s, info


BASE = base_svg(R, CULDESACS)
BASE_FADED = base_svg(R, CULDESACS, faded=True)

cards = ""
for n, name, typ, wps, desc in EVENTS:
    extra = ""
    if n == 6:
        extra = "".join(f'<path d="{poly_d(l)}" fill="none" stroke="#ff4fa3" stroke-width="16"/>' for l in R["track"])
    if n == 7:
        extra = f'<circle cx="{BOWL[0]:.0f}" cy="{BOWL[1]:.0f}" r="78" fill="none" stroke="#ff4fa3" stroke-width="14"/>'
    if n == 8:
        a = (1250 * S, 150 * S)
        extra = f'<path d="M{a[0]:.0f},{a[1]:.0f} L{a[0]+90:.0f},{a[1]-110:.0f}" stroke="#ff4fa3" stroke-width="15" stroke-dasharray="20 12" fill="none"/><text x="{a[0]+100:.0f}" y="{a[1]-115:.0f}" fill="#ff7a1a" font-size="44" font-weight="900">✕</text>'
    svg, info = event_svg(n, wps, extra)
    tags = []
    if info:
        tags.append(f"~{info['length']:.0f} m (~{info['length']/26:.0f}s)")
        if info["drop_h"] > 8:
            tags.append(f"{info['drop_h']:.0f} m elevation")
        if info["bridges"]:
            tags.append(f"{len(info['bridges'])} bridge humps")
        if info["drop"]:
            tags.append("spillway drop-in")
        if info["gap"]:
            tags.append("broken-bridge gap")
        if info["fly"]:
            tags.append("flyover")
        if info["hill_m"] > 50:
            tags.append(f"{info['hill_m']:.0f} m of switchbacks (guardrail grinds)")
        if info["alley_m"] > 30:
            tags.append("alley shortcuts")
    cards += f"""
  <div class="card" data-choice="event{n}" onclick="toggleSelect(this)">
    <div class="card-image">{svg}</div>
    <div class="card-body"><h3>{n}. {name}</h3><p><b>{typ}.</b> {desc}</p><p class="tags">{' · '.join(tags)}</p></div>
  </div>"""

big = f'<svg viewBox="0 0 {W} {H}">{BASE}'
for t, x, y, r in (("DOCKS", 1070, 330, -55), ("DOWNTOWN", 330, 1365, 0), ("THE HEIGHTS", 1400, 200, 0),
                   ("CANALS", 990, 905, 0), ("ISLAND", 460, 660, 0), ("SPILLWAY", 1130, 820, 70)):
    big += f'<text x="{x}" y="{y}" font-size="38" font-weight="900" fill="#fff" stroke="#222" stroke-width="6" paint-order="stroke" text-anchor="middle" transform="rotate({r} {x} {y})">{t}</text>'
big += "</svg>"

html = f"""<style>
  .maps svg {{ width: 100%; height: auto; display: block; border-radius: 6px; }}
  .top {{ display: grid; grid-template-columns: 1.5fr 1fr; gap: 20px; align-items: start; margin-bottom: 18px; }}
  .top li {{ font-size: 13px; line-height: 1.45; margin-bottom: 4px; }}
  .grid8 {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 12px; }}
  .grid8 .card-body h3 {{ font-size: 15px; margin: 4px 0; }}
  .grid8 .card-body p {{ font-size: 12px; line-height: 1.35; margin: 2px 0; }}
  .tags {{ color: #ff4fa3; font-weight: 600; }}
</style>
<h2>Tidied up: real terrain, your track, 8 routed events</h2>
<p class="subtitle">Map is 1.2× bigger ({W} × {H} m). Street spacing kept the same, so it's less dense overall.</p>
<div class="top maps">
  <div>{big}</div>
  <div>
    <div class="label">Changes</div>
    <ul>
      <li><b>Island track</b> is your original road-generator layout, pulled from <code>stunt_city.tscn</code> (IslandTrack + bridge road).</li>
      <li><b>No downtown diagonal.</b> Every bridge now crosses the canal square-on.</li>
      <li><b>Heights from a real height map</b> (summit 52 m, a ridge running north to the cliff, a south-west spur, the spillway in a valley). Roads are pathfound at ≤11% grade, so they <b>switchback where the slope is steep</b> and branch off each other into cul-de-sacs, the way hill neighbourhoods are built. Contours every 10 m.</li>
      <li><b>Less dense:</b> downtown blocks ~105 m (was 90), canal blocks ~175 m, alleys only every other block.</li>
      <li><b>Events are routed on the real road graph</b>: the pink lines follow actual streets, and set pieces are counted from the geometry.</li>
    </ul>
    <div class="label">Numbers</div>
    <ul><li>~{len(INTER)} crossroads, {len(BRIDGES)} canal bridges.</li></ul>
  </div>
</div>
<div class="cards maps grid8">{cards}
</div>
"""
open(OUT, "w").write(html)
open("v7.svg", "w").write(big.replace("<svg ", f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" ', 1))
print("ok", W, H, "inter", len(INTER), "bridges", len(BRIDGES))
