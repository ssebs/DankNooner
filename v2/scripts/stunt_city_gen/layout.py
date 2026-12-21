"""StuntCity layout: the single source of truth for the map (see docs/planning/stunt_city_planning/MAP_REWORK.md).

Downtown / Canals / Docks sit on the 32 m tile grid the existing props use, so they drop in at 0/90°.
Only the ring, hill roads, spillway and island track are curves. Every road end lands on a junction
or is a marked cul-de-sac. Races are authored lines (main + branches), not shortest paths.

    python3 layout.py            write layout.json for Godot (StuntCityLayout node)
    python3 layout.py --check    print validator problems + hill grades
    python3 preview.py out.html  map + race mockup
    blender -b --factory-startup --python blender_build.py   terrain/roads -> StuntCity2.blend/.glb

Map coordinates: x right, y down, metres, origin top-left. Godot: x = px - 1088, z = py - 256, y = height.
"""
import heapq, itertools, json, math, os, random, sys

from geom import (pip, dist_poly_edge, dist_line, nearest_on_line, plen, resample, densify, offset,
                  catmull, fillet, crossings)
from overrides import OVERRIDES

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
LAYOUT_JSON = os.path.join(REPO, "levels", "racetracks", "stunt_city_2", "layout.json")

T = 32                       # tile size (m); prop footprints are whole tiles
W, H = 1600, 1376
GODOT_OFFSET = (-1088, -256)  # same offset as the old StuntCity
MAX_GRADE = 0.18             # bikes; hairpins sampled across the bend read steeper than they drive
CANAL_HUMP = (6.0, 16)       # canal bridges: peak height over the banks, ramp onto land (m); peaked, so they launch
ROAD_HUMP = (1.2, 12)        # race kickers built into the road: peak height over the road, ramp length each side (m)
SEA_DECK = (5.0, 40)         # sea bridges: flat deck height over the higher ramp end, ramp length (m)
SEA = -1.0                   # water surface (sea, canal, waterfall pool)
SEABED = -2.5                # height at the shoreline
BEACH = 24                   # beach width (m)

ISLAND = [(32, 128), (864, 128), (864, 608), (32, 608)]  # south shore puts the cable bridge's straight over water
MAIN = [(960, 128), (1600, 128), (1600, 1376), (0, 1376), (0, 864), (704, 864), (960, 608)]


def tc(i):
    return i * T + 16  # tile centre


def coast_dist(p):
    """Signed distance to the shoreline: + on land, - at sea."""
    for poly in (ISLAND, MAIN):
        if pip(p, poly):
            return dist_poly_edge(p, poly)
    return -min(dist_poly_edge(p, ISLAND), dist_poly_edge(p, MAIN))


def on_land(p, inset=34):
    return coast_dist(p) > inset


def smoothstep(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# ---------------- water + landmarks ----------------
PEAK = (1380, 516)
SUMMIT = PEAK
HEAD = (1330, 612)                 # spillway head: the Crescent crosses the dam here, running east-west
SPILL = catmull([HEAD, (1330, 680), (1306, 770), (1268, 900), (1276, 1040), (1300, 1110)])  # leaves the dam square
SPILL_RIM = 18      # m off the centreline: 10 m flat bed, then an 8 m quarter-pipe wall 4 m high
SPILL_LIP = 20      # the concrete runs flat past the rim to here
DROP_LEN = 80       # m over which the drop-in eases from the dam road down to the bed, its walls and valley growing in
POND = (1300, 556, 46, 36)         # reservoir behind the dam: cx, cy, rx, ry
BASIN = (1300, 1132, 26)           # waterfall pool at the foot of the spillway; its waterline reaches under the lip
ARENA = (1420, 1170)               # stunt_battle_arena (trick battle) beside the pool, turned so its long side runs north-south
ARENA_HALF = (64, 96)              # half extents along map x, y
ARENA_YAW = 90                     # Godot rot.y putting the arena's local X (its 192 m side) along map y
ARENA_BLEND = 24                   # m the ground blends from the arena floor back to natural
CANAL = catmull([(1274, 1140), (1220, 1170), (1150, 1190), (1040, 1150), (940, 1170), (820, 1120), (720, 1104), (0, 1104)])
CANAL_HW = 22
BROKEN = ((888, 368), (936, 368))  # broken-bridge stub ends over the channel


def hill(p):
    """Natural terrain before roads and water: summit, ridge to the cliff, spur toward the dam."""
    x, y = p
    g = lambda cx, cy, sx, sy, a: a * math.exp(-(((x - cx) / sx) ** 2 + ((y - cy) / sy) ** 2) / 2)
    h = (g(*PEAK, 130, 145, 48)
         + g(1420, 225, 110, 70, 26)
         + g(1260, 680, 70, 90, 16))
    d, s = nearest_on_line(p, SPILL)
    h -= 10 * math.exp(-(d / 38) ** 2) * min(1, h / 20) * smoothstep(s / DROP_LEN)  # the spillway's valley, deepening below the level dam
    return max(0.0, h)


def natural(p):
    """Land height before coast, roads and water: Downtown on a plateau above Canals, gentle rolls
    everywhere (crests on the long straights), plus the hill."""
    x, y = p
    if pip(p, ISLAND):
        base = 5.0
    else:
        base = 3 + 5 * smoothstep((784 - x) / 96)
    h = hill(p)
    rolls = 2.5 * math.sin(x / 64) * math.sin(y / 80) * (1 - smoothstep(h / 16))  # the hill has its own
    return base + rolls + h


# ---------------- roads ----------------
# kind: ring | street | alley | hill | track | spill | gap
# ends: "j" must meet a road, "cul" cul-de-sac, "open" intentionally loose (gap edge, arena edge)
ROADS = []
HALF_WIDTH = {"ring": 9, "street": 8, "hill": 7, "track": 7, "alley": 4}
SIDEWALK = 3.0       # m of sidewalk past the asphalt edge, CURB_H above it
CURB_H = 0.15
BANK = 4.0           # m of grass slope from the sidewalk's outer edge to the terrain
CUL_EXTRA = 4        # cul-de-sac turning circle radius past the road's half width


def road(name, kind, pts, ends=("j", "j")):
    ROADS.append(dict(name=name, kind=kind, pts=pts, ends=ends))


def hrow(r, c0, c1, kind="street", name="", ends=("j", "j")):
    road(name or f"row{r}", kind, [(tc(c), tc(r)) for c in range(c0, c1 + 1)], ends)


def vcol(c, r0, r1, kind="street", name="", ends=("j", "j")):
    road(name or f"col{c}", kind, [(tc(c), tc(r)) for r in range(r0, r1 + 1)], ends)


def road_named(name):
    return next(r for r in ROADS if r["name"] == name)


# Ring: grid-aligned straights (streets meet it square), rounded corners, diagonal along the bay.
road("ring-downtown", "ring", fillet([(tc(22), tc(28)), (tc(2), tc(28)), (tc(2), tc(40)), (tc(22), tc(40))], 64))
road("ring-east", "ring", fillet([(tc(40), tc(40)), (tc(47), tc(40)), (tc(47), tc(6)), (tc(36), tc(6)), (tc(36), 464)], 80))
road("ring-bay", "ring", [(tc(36), 464), (tc(22), tc(28))])

# Downtown: 4-tile pitch (3x3 lots), straight canal on row 34 with a bridge at every column.
for c in (6, 10, 14, 18):
    vcol(c, 28, 40)
vcol(22, 28, 40, name="col22")
for r in (32, 36):
    hrow(r, 2, 22)
for x in (tc(8) + 16, tc(16) + 16):  # alleys on tile edges, street to street
    road(f"alley{x}", "alley", [(x, tc(28)), (x, tc(32))])
road("alley-e", "alley", [(tc(10), tc(38) + 16), (tc(18), tc(38) + 16)])

# Canals: 5-tile pitch; the canal meanders between rows 32 and 40, crossing only columns.
for c in (27, 32):
    vcol(c, 28, 40)
road("col37", "street", [(tc(37), tc(28)), (tc(37), tc(40))])
hrow(32, 22, 37)
hrow(28, 22, 37, name="row28-canals")
road("frontage", "street", [(tc(22), tc(40)), (tc(40), tc(40))])  # the ring's ground street along the south coast
road("col27-n", "street", [(tc(27), 1632 - tc(27)), (tc(27), tc(28))])
road("col32-n", "street", [(tc(32), 1632 - tc(32)), (tc(32), tc(28))])

# Docks: quay road along the channel, two cross streets to the ring. The quay jogs onto col 32 so it
# crosses the ring at col32-n's junction (one crossroads, not two Ts).
road("quay", "street", fillet([(tc(31), tc(7)), (tc(31), 496), (tc(32), 544), (tc(32), 1632 - tc(32))], 24))
hrow(7, 31, 36, name="docks-n")
hrow(11, 31, 36, name="docks-mid")
road("broken-w", "street", [BROKEN[1], (tc(31), tc(11))], ends=("open", "j"))

# Heights (hand-authored, grade-checked). Summit Drive continues docks-mid over the ring; Ridge Road
# runs cliff -> summit -> dam (summit is a through-road, not a hub); the spillway drops in at the dam.
road("summit-drive", "hill", catmull([(tc(36), tc(11)), (1260, 350), (1320, 380), (1395, 400)]))
road("ridge-road", "hill", catmull([(1440, tc(6)), (1420, 290), (1395, 400), SUMMIT, (1410, 555), (1395, 590), (1372, 612)]))  # T onto the dam east of the drop-in
road("crescent", "hill", catmull([(tc(37), tc(28)), (1212, 830), (1240, 750), (1262, 680), (1296, 614), HEAD,
                                  (1370, 612), (1405, 634), (1455, 655), (1490, 700), (tc(47), 740)]))
road("cul-1", "hill", catmull([(1455, 655), (1430, 720), (1420, 790)]), ends=("j", "cul"))
road("cul-2", "hill", catmull([(1260, 350), (1250, 420), (1240, 480)]), ends=("j", "cul"))
road("cul-3", "hill", catmull([(1420, 290), (1470, 316), (1484, 366)]), ends=("j", "cul"))  # turning circle clear of the ring below it
road("spillway", "spill", SPILL, ends=("j", "open"))
# Safe way out before the falls: up the quarter-pipe wall onto a street whose end sidewalk meets the concrete's edge.
SPILL_EXIT_END = next((x, tc(32)) for x in range(tc(37), 1276) if dist_line((x, tc(32)), SPILL) < SPILL_LIP + SIDEWALK)
road("spill-exit", "street", [(tc(37), tc(32)), SPILL_EXIT_END], ends=("j", "open"))
road("spill-out", "gap", [(1276, 1040), SPILL_EXIT_END], ends=("open", "open"))
FALLS_LAND = (BASIN[0], BASIN[1] + BASIN[2] + 12)
road("falls", "gap", [SPILL[-1], FALLS_LAND], ends=("open", "open"))
road("falls-landing", "street", [FALLS_LAND, (tc(40), tc(40))], ends=("open", "j"))
road("arena-e", "street", [(ARENA[0] + ARENA_HALF[0], ARENA[1]), (tc(47), ARENA[1])], ends=("open", "j"))
road("arena-s", "street", [(ARENA[0], ARENA[1] + ARENA_HALF[1]), (ARENA[0], tc(40))], ends=("open", "j"))

# Island: original road-generator track + bay bridge (lands on downtown col 6) + broken-bridge stub.
_ch = json.load(open(os.path.join(HERE, "island_chains.json")))
ISLAND_SHIFT = (40, 60)  # old map -> this map, for everything kept from the old island side
_mv = lambda pts: [(x + ISLAND_SHIFT[0], y + ISLAND_SHIFT[1]) for x, y in pts]
_trk = _mv(_ch["IslandTrack"])
road("island-track", "track", catmull(_trk + _trk[:1], 12), ends=("open", "open"))
# The cable bridge: track -> curve -> straight across the bay. Its straight continues north as a runway,
# so the curve leaves it at BRIDGE_FORK, clear of the deck ramp.
_br = _mv(_ch["Bridgeroad2"])
BRIDGE_FORK = (_br[3][0], _br[3][1] - 50)
road("bay-bridge", "street", fillet([BRIDGE_FORK, (_br[4][0], 780), (tc(6), 820), (tc(6), tc(28))], 24))
road("bay-link", "street", catmull([_br[0], (_br[1][0], _br[1][1] - 20), (_br[2][0], _br[2][1] - 30), BRIDGE_FORK], 12),
     ends=("open", "j"))
# Island streets on the tile grid, so the island's houses front a street: north row, a west street
# bending onto the runway, an east street over broken-e turning west to a cul-de-sac.
hrow(6, 3, 24, name="isl-n")
road("isl-w", "street", fillet([(tc(3), tc(6)), (tc(3), tc(16)), (BRIDGE_FORK[0], tc(16))], 16))
road("isl-e", "street", fillet([(tc(24), tc(6)), (tc(24), tc(17)), (tc(15), tc(17))], 16), ends=("j", "cul"))
_isl_join = min(densify(road_named("island-track")["pts"], 4), key=lambda p: math.dist(p, (tc(14), tc(6))))
road("isl-link", "street", [(tc(14), tc(6)), (tc(14), (tc(6) + _isl_join[1]) / 2), _isl_join])  # island streets onto the track
_near = min(road_named("island-track")["pts"], key=lambda p: math.dist(p, BROKEN[0]))
road("gap", "gap", [BROKEN[1], BROKEN[0]], ends=("open", "open"))
road("broken-e", "street", catmull([_near, (780, 362), BROKEN[0]]), ends=("open", "open"))

# Corkscrew runways (from the old map): a long straight runs on past a junction into a dead end, where a
# corkscrew sits. (name, junction end, dead end)
RUNWAYS = [("runway-island", BRIDGE_FORK, (183, 420)),      # straight on off the cable bridge
           ("runway-quay", (tc(31), tc(7)), (tc(31), 176)),   # quay straight past docks-n
           ("runway-canal", (tc(22), tc(36)), (816, tc(36)))]  # downtown row 36 on past col 22, a lot short of the col-27 bridge
for _name, _a, _b in RUNWAYS:
    road(_name, "street", [_a, _b], ends=("j", "cul"))


def snap_ends():
    """T-junctions: move a road end that sits on another road onto that road's nearest vertex."""
    for rd in ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            if end != "j":
                continue
            p = rd["pts"][idx]
            cands = [(math.dist(p, q), q) for o in ROADS if o is not rd for q in densify(o["pts"], 8)]
            d, q = min(cands)
            if d < 14:
                rd["pts"][idx] = q


snap_ends()


# ---------------- road graph ----------------
class Graph:
    """Roads densified to nodes every 8 m; nodes within 6 m merge, so crossings become junctions."""

    def __init__(self):
        self.pts, self.adj, self.kind, self.grid = [], {}, {}, {}

    def node(self, p, r=6):
        gx, gy = int(p[0] // r), int(p[1] // r)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for n in self.grid.get((gx + i, gy + j), []):
                    if math.dist(self.pts[n], p) < r:
                        return n
        n = len(self.pts)
        self.pts.append(p); self.adj[n] = []
        self.grid.setdefault((gx, gy), []).append(n)
        return n

    def add(self, rd):
        pts = densify(rd["pts"], 8)
        prev = None
        for p in pts:
            n = self.node(p)
            if prev is not None and prev != n:
                w = math.dist(self.pts[prev], self.pts[n])
                self.adj[prev].append((n, w)); self.adj[n].append((prev, w))
                self.kind[(prev, n)] = self.kind[(n, prev)] = rd["kind"]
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


G = Graph()
for _rd in ROADS:
    G.add(_rd)


def junctions():
    out = []
    for n, nb in G.adj.items():
        if len(nb) >= 3 and all(math.dist(G.pts[n], q) > 20 for q in out):
            out.append(G.pts[n])
    return out


def validate():
    """Loose ends, crossings without a junction, and hill grades over MAX_GRADE."""
    probs = []
    for rd in ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            n = G.nearest(rd["pts"][idx])
            if end == "j" and len(G.adj[n]) < 2:
                probs.append(("loose end", rd["name"], G.pts[n]))
    ground = [rd for rd in ROADS if rd["kind"] != "spill"]
    for i, a in enumerate(ground):
        for b in ground[i + 1:]:
            for p, _ in crossings([a["pts"]], [b["pts"]]):
                if math.dist(G.pts[G.nearest(p)], p) > 8:
                    probs.append(("crossing w/o junction", f'{a["name"]} x {b["name"]}', p))
    grades = {}
    for rd in ROADS:
        if rd["kind"] in ("hill", "ring", "street"):
            pts = resample(densify(rd["pts"], 4), 32)
            gs = [(abs(natural(b) - natural(a)) / max(1, math.dist(a, b)), a) for a, b in zip(pts, pts[1:])
                  if on_land(a, 0) and on_land(b, 0)]
            if gs:
                grades[rd["name"]] = (max(gs), natural(pts[0]), natural(pts[-1]), plen(pts))
    for k, ((g, at), *_r) in grades.items():
        if g > MAX_GRADE:
            probs.append((f"grade {g:.0%}", k, at))
    return probs, grades


PROBS, GRADES = validate()


# ---------------- terrain shaping ----------------
SPILL_DENSE = densify(SPILL, 4)
SPILL_LEN = plen(SPILL_DENSE)
SPILL_START = HALF_WIDTH["hill"] + SIDEWALK  # the drop-in starts at the dam road's downstream sidewalk edge
DAM_H = natural(HEAD)  # the Crescent's height over the dam (its profile follows the terrain there)
FALLS_LIP = 5.0      # spillway bed height at the waterfall lip
_spill_bbox = (min(p[0] for p in SPILL) - 80, min(p[1] for p in SPILL) - 80, max(p[0] for p in SPILL) + 80, max(p[1] for p in SPILL) + 80)


def spill_bed(s):
    """Bed height s metres down the spillway: 3 m under the valley floor, never below 0.5, rising to the lip."""
    f = min(len(SPILL_DENSE) - 1.0, s / SPILL_LEN * (len(SPILL_DENSE) - 1))
    k = min(len(SPILL_DENSE) - 2, int(f))  # interpolated, so the terrain held under it matches the mesh between rows
    nat = natural(SPILL_DENSE[k]) + (natural(SPILL_DENSE[k + 1]) - natural(SPILL_DENSE[k])) * (f - k)
    lip = FALLS_LIP * smoothstep((s - (SPILL_LEN - 220)) / 220)
    bed = max(nat - 3, 0.5, lip)
    return bed + (DAM_H + CURB_H - bed) * (1 - smoothstep((s - SPILL_START) / DROP_LEN))



def spill_cross(d, s):
    """Spillway surface height d metres off the centreline, s metres down it."""
    wall = 4 * smoothstep((s - SPILL_START) / DROP_LEN)
    return spill_bed(s) + wall * (max(0.0, min(d, SPILL_RIM) - 10) / 8) ** 2


def spill_at(p):
    """(distance off the centreline, arc length) where p is beside the concrete channel, else None."""
    if not (_spill_bbox[0] < p[0] < _spill_bbox[2] and _spill_bbox[1] < p[1] < _spill_bbox[3]):
        return None
    d, s = nearest_on_line(p, SPILL_DENSE)
    return (d, s) if s >= SPILL_START else None


def shape_spill(p, h):
    """Ground around the channel: cut into the hill or raised on a levee up to the rim."""
    at = spill_at(p)
    if at is None or at[0] > 70:
        return h
    d, s = at
    rim = spill_cross(SPILL_RIM, s)
    if d < SPILL_RIM:
        return spill_cross(d, s)
    return min(h, rim + (d - SPILL_RIM)) if h >= rim else max(h, rim - (d - SPILL_RIM) / 3)


def arena_dist(p):
    """Metres outside the arena's footprint, 0 on it."""
    return math.hypot(max(0.0, abs(p[0] - ARENA[0]) - ARENA_HALF[0]), max(0.0, abs(p[1] - ARENA[1]) - ARENA_HALF[1]))


ARENA_H = max(1.0, round(natural(ARENA)))  # floor height: the arena scene's ground plane sits at its origin


def shape_arena(p, h):
    """Flat at the floor height on the footprint, blending back out, so the roads to it arrive level."""
    return h + (ARENA_H - h) * (1 - smoothstep(arena_dist(p) / ARENA_BLEND))


def shaped(p):
    """Terrain before road flattening and water carving."""
    d = coast_dist(p)
    if d < 0:
        return max(-8.0, SEABED + d * 0.25)
    h = natural(p)
    if d < BEACH:
        h = SEABED + (h - SEABED) * smoothstep(d / BEACH)
    return shape_arena(p, shape_spill(p, h))


def is_water(p):
    return coast_dist(p) < 0 or dist_line(p, CANAL) < CANAL_HW or math.dist(p, BASIN[:2]) < BASIN[2]


def road_profile(rd):
    """Centreline samples every 4 m: (x, y, height, elevated, ground). Roads follow smoothed terrain and
    hump over water (CANAL_HUMP, SEA_DECK) and at race kickers (ROAD_HUMP). `ground` is the unraised height,
    which the terrain is flattened to under elevated spans."""
    pts = densify(rd["pts"], 4)
    raw = [shaped(p) for p in pts]
    base = [sum(raw[max(0, i - 3):i + 4]) / len(raw[max(0, i - 3):i + 4]) for i in range(len(raw))]
    for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
        at = spill_at(pts[idx]) if end == "open" else None
        if at and at[0] <= SPILL_LIP + SIDEWALK + 1:  # an open end at the spillway's lip (spill-exit): its sidewalk meets it level
            dh = spill_cross(SPILL_RIM, at[1]) - CURB_H - base[idx]
            for k in range(len(pts)):
                base[k if idx == 0 else -1 - k] += dh * (1 - smoothstep(k * 4 / JOIN_BLEND))
    water = [is_water(p) for p in pts]
    h = list(base)
    i = 0
    while i < len(pts):
        if not water[i]:
            i += 1
            continue
        j = i
        while j + 1 < len(pts) and water[j + 1]:
            j += 1
        sea = any(coast_dist(pts[k]) < 0 for k in range(i, j + 1))
        rise, run = SEA_DECK if sea else CANAL_HUMP
        ramp = round(run / 4)  # samples
        reach = ramp if sea else 1  # a sea bridge clears the land where its ramps start, not the beach
        ends = [base[k] for k in (i - reach, j + reach) if 0 <= k < len(pts)]
        deck = max(max(ends) if ends else 0.0, 0.0) + rise
        lo, hi, mid = i - ramp, j + ramp, (i + j) / 2
        for k in range(max(0, lo), min(len(pts), hi + 1)):
            if sea:  # flat deck
                t = smoothstep(1.0 if i <= k <= j else 1 - (i - k if k < i else k - j) / ramp)
            else:  # kicker: eased in at the foot, full slope up to a sharp peak over the middle
                u = 1 - abs(k - mid) / (mid - lo)
                t = u * u * (2 - u)
            h[k] = max(h[k], base[k] + (deck - base[k]) * t)
        i = j + 1
    rise, ramp = ROAD_HUMP[0], round(ROAD_HUMP[1] / 4)
    for kp in KICKERS:
        k = min(range(len(pts)), key=lambda n: math.dist(pts[n], kp))
        if math.dist(pts[k], kp) > 2:  # another road's kicker
            continue
        for n in range(max(0, k - ramp), min(len(pts), k + ramp + 1)):
            u = 1 - abs(n - k) / ramp
            h[n] += rise * u * u * (2 - u)  # the canal humps' kicker shape, small
    return [(p[0], p[1], h[k], water[k] or h[k] > base[k] + 0.3, base[k]) for k, p in enumerate(pts)]


ROAD_BLEND = 24      # terrain blends back to natural over this many metres past the road edge
_CELL = 24
PRIORITY = {"ring": 0, "street": 1, "hill": 1, "track": 2, "alley": 2}


def _hash_add(table, prof, hw, order, ends, deck):
    """File a road's segments by cell. The ground table holds elevated spans at the ground under them, the
    deck table at deck height. Open ends are cut square by a plane across the end, which every segment
    near it takes so the next segment's round end can't poke past; cul-de-sacs get a turning circle (a
    zero-length segment)."""
    xy = [(x, y) for x, y, *_rest in prof]
    planes = []  # (end point, outward unit vector, indices of the segments it cuts)
    if math.dist(xy[0], xy[-1]) > 1:  # a loop's ends meet
        for idx, inner, end in ((0, 1, ends[0]), (-1, -2, ends[1])):
            if end == "open":
                d = math.dist(xy[idx], xy[inner])
                near = range(0, 4) if idx == 0 else range(len(prof) - 5, len(prof) - 1)
                planes.append((xy[idx], ((xy[idx][0] - xy[inner][0]) / d, (xy[idx][1] - xy[inner][1]) / d), near))
    segs = []
    for k, ((x0, y0, r0, e0, g0_), (x1, y1, r1, e1, g1_)) in enumerate(zip(prof, prof[1:])):
        h0, h1 = (r0, r1) if deck else ((g0_ if e0 else r0), (g1_ if e1 else r1))
        cuts = tuple((p[0], p[1], o[0], o[1]) for p, o, near in planes if k in near)
        segs.append((x0, y0, h0, x1, y1, h1, hw, order, e0 or e1, cuts))
    for (x, y, r, _e, _g), end in ((prof[0], ends[0]), (prof[-1], ends[1])):
        if end == "cul":
            segs.append((x, y, r, x, y, r, hw + CUL_EXTRA, order, False, ()))
    for seg in segs:
        for c in {(int(x // _CELL), int(y // _CELL)) for x, y in ((seg[0], seg[1]), (seg[3], seg[4]))}:
            table.setdefault(c, []).append(seg)


SEGMENT_BLEND = 2.0  # m; segments nearly as close as the nearest one share in the height (no jumps in bends)


def _hash_query(table, p):
    """Per road near p: {order: (distance past the road edge, road height there, nearest segment elevated)}.
    The height is a weighted mean over that road's segments, weight 1 for the nearest falling to 0 at
    SEGMENT_BLEND further, so it varies continuously even where the nearest segment switches inside a bend."""
    gx, gy = int(p[0] // _CELL), int(p[1] // _CELL)
    cands, seen = {}, set()
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for seg in table.get((gx + i, gy + j), ()):
                if seg in seen:  # a segment is filed in every cell it touches
                    continue
                seen.add(seg)
                x0, y0, h0, x1, y1, h1, hw, order, elev, cuts = seg
                dx, dy = x1 - x0, y1 - y0
                u = ((p[0] - x0) * dx + (p[1] - y0) * dy) / (dx * dx + dy * dy + 1e-9)
                t = max(0.0, min(1.0, u))
                d = math.hypot(p[0] - x0 - t * dx, p[1] - y0 - t * dy) - hw
                for ex, ey, ox, oy in cuts:
                    d = max(d, (p[0] - ex) * ox + (p[1] - ey) * oy)
                # Height keeps the segment's slope past its ends: clamped, the outside of a bend gets flat wedges (a sawtooth on a grade)
                cands.setdefault(order, []).append((d, h0 + (h1 - h0) * max(-1.0, min(2.0, u)), elev))
    best = {}
    for order, segs in cands.items():
        d1, _h, elev = min(segs)
        ws = [(max(0.0, 1 - (d - d1) / SEGMENT_BLEND), h) for d, h, _e in segs]
        best[order] = (d1, sum(w * h for w, h in ws) / sum(w for w, _h in ws), elev)
    return best


JOIN_BLEND = 32  # m; a road eases from the height of a road it joins back to its own over this


def pin_to_roads(prof, table):
    """Hold a profile to the roads already laid wherever its centreline is on their asphalt, easing back
    over JOIN_BLEND (or straight across between two close junctions). Without it a joining road keeps
    its own height and the junction gets a crease where the two surfaces meet."""
    delta = {}
    for k, (x, y, h, elev, _g) in enumerate(prof):
        on = [(d, rh) for d, rh, e in _hash_query(table, (x, y)).values() if d <= 0 and not e]
        if on and not elev:
            delta[k] = min(on)[1] - h
    if not delta:
        return prof
    pinned = sorted(delta)
    out = []
    for k, (x, y, h, elev, g) in enumerate(prof):
        if k not in delta:
            a = max((j for j in pinned if j < k), default=None)
            b = min((j for j in pinned if j > k), default=None)
            fade = lambda j: delta[j] * (1 - smoothstep(abs(k - j) * 4 / JOIN_BLEND)) if j is not None else 0.0
            if a is not None and b is not None and (b - a) * 4 <= 2 * JOIN_BLEND:
                dh = delta[a] + (delta[b] - delta[a]) * smoothstep((k - a) / (b - a))
            else:
                dh = fade(a) + fade(b)
        else:
            dh = delta[k]
        out.append((x, y, h + dh, elev, g + dh))
    return out


def build_profiles():
    """Profiles by road name + ground and deck segment hashes of ground roads, ordered by PRIORITY (ring
    first); each road is pinned to the ones laid before it."""
    table, decks, profiles = {}, {}, {}
    ground = sorted((rd for rd in ROADS if rd["kind"] in HALF_WIDTH), key=lambda r: PRIORITY[r["kind"]])
    for order, rd in enumerate(ground):
        profiles[rd["name"]] = pin_to_roads(road_profile(rd), table)
        for tbl, deck in ((table, False), (decks, True)):
            _hash_add(tbl, profiles[rd["name"]], HALF_WIDTH[rd["kind"]], order, rd["ends"], deck)
    return profiles, table, decks, road_meets(ground)


def road_meets(ground):
    """Order pairs of ground roads that join (one's centreline runs onto the other's asphalt), so each
    may blend onto the other. Roads merely passing close (a cul-de-sac by the ring) don't."""
    pts = [densify(rd["pts"], 4) for rd in ground]
    box = [(min(x for x, _ in p), min(y for _, y in p), max(x for x, _ in p), max(y for _, y in p)) for p in pts]
    out = set()
    for a in range(len(ground)):
        for b in range(a + 1, len(ground)):
            reach = max(HALF_WIDTH[ground[a]["kind"]], HALF_WIDTH[ground[b]["kind"]])
            (ax0, ay0, ax1, ay1), (bx0, by0, bx1, by1) = box[a], box[b]
            if ax0 - reach > bx1 or bx0 - reach > ax1 or ay0 - reach > by1 or by0 - reach > ay1:
                continue
            if any(dist_line(p, pts[b]) < reach for p in pts[a]):
                out.update({(a, b), (b, a)})
    return out




def _lay(near, h):
    for order in sorted(near, reverse=True):
        d, road_h, _e = near[order]
        d -= SIDEWALK
        if d < ROAD_BLEND:
            w = 1.0 if d <= 0 else 1 - smoothstep(d / ROAD_BLEND)
            for other, (d2, _h, _e2) in near.items():  # never onto a road it doesn't join: fade in past its sidewalk
                if other != order and (order, other) not in _MEETS:
                    w *= smoothstep((d2 - SIDEWALK) / BANK)
            h += (road_h - 0.02 - h) * w
    return h


def apply_roads(p, h):
    """Lay each nearby road's surface over height h, lowest priority first. Each road is flat across its
    width and sidewalks and blends back out over ROAD_BLEND past them, so a joining road bends onto the
    sloped edge of the road it meets, and the result has no steps anywhere. A road's blend stays off the
    roads it doesn't join (_MEETS), or a road passing nearby would tilt them."""
    return _lay(_hash_query(_road_hash, p), h)


def road_sample(p):
    """For the road surface mesh: (distance past the nearest asphalt edge, surface height with decks at
    deck height, nearest road elevated there), or None away from roads."""
    near = _hash_query(_deck_hash, p)
    if not near:
        return None
    d, _h, elev = min(near.values())
    return d, _lay(near, shaped(p)), elev


def roads_within(p, reach):
    """How many ground roads come within `reach` of p, measured past their asphalt edge."""
    return sum(d < reach for d, _h, _e in _hash_query(_deck_hash, p).values())


POND_SURF = min(shaped((POND[0] + POND[2] * math.cos(a / 16 * math.tau), POND[1] + POND[3] * math.sin(a / 16 * math.tau)))
                for a in range(16)) - 0.6


def carve_water(p, h):
    """Canal, pool and pond. Each is a bowl whose bank keeps rising outward (1:2), so min() never leaves a step."""
    dc = dist_line(p, CANAL) if abs(p[1] - 1140) < 160 else 1e9
    h = min(h, -3.0 + max(0.0, dc - 14) * 0.5)
    db = math.dist(p, BASIN[:2])
    h = min(h, -4.0 + max(0.0, db - (BASIN[2] - 8)) * 0.5)
    r = math.sqrt(((p[0] - POND[0]) / POND[2]) ** 2 + ((p[1] - POND[1]) / POND[3]) ** 2)  # 1 = rim
    return min(h, POND_SURF - 3.0 + max(0.0, r - 0.8) * POND[3] * 0.42)  # waterline at the rim


# Roads and the spillway are their own meshes at exact heights (blender_build.py). The terrain
# is a coarse grid snapped to TERRAIN_STEP and held BUILT_GAP under them, so it never pokes through.
TERRAIN_STEP = 1.0
BUILT_GAP = 0.3
PROP_LIFT = 0.08     # m buildings sit above their levelled pad, so their ground planes don't z-fight it
BUILT_MARGIN = 12    # m past a built surface's edge; an 8 m grid triangle spans 11.3 m


def built_surface(p):
    """Height of the road, spillway or arena floor at p, or None off them. Ground roads share one
    height function, so overlapping road meshes at a junction agree."""
    near = _hash_query(_road_hash, p)
    if near and min(d for d, _h, _e in near.values()) <= 0:
        return _lay(near, shaped(p))
    at = spill_at(p)
    if at and at[0] <= SPILL_LIP:
        return spill_cross(at[0], at[1])
    if arena_dist(p) == 0:
        return ARENA_H
    return None


def built_cap(p, margin=BUILT_MARGIN, roads=True):
    """Highest the terrain may be at p without poking through a built surface within `margin` of it.
    A straight triangle edge under a quarter-pipe bulges above its curve, so the ground under the
    spillway sits at its floor, around it at its rim; under the arena's floor plane it sits just below."""
    cap = math.inf
    for d, road_h, _e in (_hash_query(_road_hash, p).values() if roads else ()):
        if d < margin:
            cap = min(cap, road_h - BUILT_GAP)
    at = spill_at(p)
    if at and at[0] < SPILL_LIP + margin:
        cap = min(cap, (spill_bed(at[1]) if at[0] <= SPILL_LIP else spill_cross(SPILL_RIM, at[1])) - BUILT_GAP)
    if arena_dist(p) == 0:
        cap = min(cap, ARENA_H - BUILT_GAP)
    return cap


# Levelled ground under buildings: (centre, depth axis u, half width, half depth, height), filled in once
# lots are placed. Inside a pad the ground is exactly flat; it blends back out over PAD_BLEND.
PAD_BLEND = 8
_PAD_CELL = 64
_pad_hash = {}


def add_pad(x0, y0, x1, y1):
    """Level the ground under an axis-aligned footprint, at its snapped height but never above a nearby road."""
    c = ((x0 + x1) / 2, (y0 + y1) / 2)
    h = min(round(carve_water(c, apply_roads(c, shaped(c))) / TERRAIN_STEP) * TERRAIN_STEP, built_cap(c, 24))
    add_turned_pad(c, (0.0, 1.0), (x1 - x0) / 2, (y1 - y0) / 2, h)
    return h


def add_turned_pad(c, u, half_w, half_d, h):
    """Level a footprint turned so its depth runs along unit vector u."""
    pad = (c[0], c[1], u[0], u[1], half_w, half_d, h)
    r = math.hypot(half_w, half_d) + PAD_BLEND
    for gx in range(int((c[0] - r) // _PAD_CELL), int((c[0] + r) // _PAD_CELL) + 1):
        for gy in range(int((c[1] - r) // _PAD_CELL), int((c[1] + r) // _PAD_CELL) + 1):
            _pad_hash.setdefault((gx, gy), []).append(pad)


def apply_pads(p, h):
    near = []
    for cx, cy, ux, uy, half_w, half_d, ph in _pad_hash.get((int(p[0] // _PAD_CELL), int(p[1] // _PAD_CELL)), ()):
        dx, dy = p[0] - cx, p[1] - cy
        d = max(abs(dx * uy - dy * ux) - half_w, abs(dx * ux + dy * uy) - half_d)  # <= 0 inside the footprint
        if d <= 0:
            return ph
        near.append((d, ph))
    if not near:
        return h
    d, ph = min(near)
    return h + (ph - h) * (1 - smoothstep(d / PAD_BLEND)) if d < PAD_BLEND else h


def ground_height(p):
    """Final terrain height: shaped terrain blended onto roads, water carved, snapped to TERRAIN_STEP,
    building pads levelled, then held under the spillway and arena. Roads need no hold: blender_build
    replaces the terrain around them with the road surface mesh."""
    h = round(carve_water(p, apply_roads(p, shaped(p))) / TERRAIN_STEP) * TERRAIN_STEP
    return min(apply_pads(p, h), built_cap(p, roads=False))


def surface_class(p):
    """Which terrain mesh a face belongs to: seabed, sand (beach) or grass."""
    d = coast_dist(p)
    if d < 0:
        return "seabed"
    return "sand" if d < BEACH else "grass"


# ---------------- races: SSX-style courses ----------------
# Each race = a main line (routed on the road graph) + branches that split off and rejoin before the
# next checkpoint gate (RaceTask gates are sequential; wrong-way fires 40 m past the next gate, so a
# branch must keep heading toward it). Branch kinds:
#   shortcut = shorter but risky (gap, drop, miss = crash or water)
#   boost    = about the same length, trick terrain (rails, kickers): faster via boost, not distance
def route(wps):
    nodes = [G.nearest(p) for p in wps]
    seq = [nodes[0]]
    for a, b in zip(nodes, nodes[1:]):
        seq += G.path(a, b)[1:]
    return seq


def rail_along(name, p0, p1, off):
    pts = densify(road_named(name)["pts"], 4)
    i = min(range(len(pts)), key=lambda k: math.dist(pts[k], p0))
    j = min(range(len(pts)), key=lambda k: math.dist(pts[k], p1))
    return offset(pts[min(i, j):max(i, j) + 1], off)


TRACK_JOIN = road_named("broken-e")["pts"][0]
_tk = road_named("island-track")["pts"]
_ti = min(range(len(_tk)), key=lambda i: math.dist(_tk[i], TRACK_JOIN))


def along_track(m, sgn, i=_ti):
    acc = 0
    while acc < m:
        j = (i + sgn) % len(_tk)
        acc += math.dist(_tk[i], _tk[j]); i = j
    return _tk[i]


BRIDGE_START = road_named("bay-link")["pts"][0]  # on the track
TRACK_START = min(range(len(_tk)), key=lambda i: math.dist(_tk[i], (520, 285)))  # the top straight
FALLS_TOP = SPILL[-1]
RACES = [
    dict(n=1, name="Heights Descent", typ="Stunt race",
         desc="Summit to the island: down Summit Drive, over the ring crossroads, through the Docks, across the broken bridge, finish on your track.",
         wps=[SUMMIT, (1395, 400), (1260, 350), (tc(36), tc(11)), (tc(31), tc(11)), BROKEN[1], BROKEN[0],
              TRACK_JOIN, along_track(250, -1), along_track(500, -1), along_track(760, -1)],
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
         desc="Start on the dam, drop into the spillway, then pick: safe ramp out to the street, or send it over the waterfall.",
         wps=[(1440, 650), HEAD, (1308, 762), (1268, 900), (1276, 1040), (tc(37), tc(32)), (tc(37), tc(40)),
              (tc(27), tc(40)), (tc(22), tc(40)), (tc(14), tc(40))],
         gates=[(1268, 900), (tc(22), tc(40))],
         branches=[("boost", "Falls gap: stay in the spillway, launch off the lip over the waterfall pool (miss = splash), land on falls-landing, rejoin on the frontage",
                    [(1276, 1040), FALLS_TOP, (BASIN[0], BASIN[1]), FALLS_LAND, (tc(40), tc(40)), (tc(37), tc(40))])],
         feats=[("rail", rail_along("crescent", (1415, 645), (1352, 612), 13), "Dam railing grind on the start straight"),
                ("drop", HEAD, "Dam drop-in into the spillway"),
                ("kicker", (1326, 700), "Spillway walls are quarter-pipes: wall launches"),
                ("rail", offset(resample(densify(SPILL, 4), 8)[30:62], 12), "Centre divider rail down the middle section"),
                ("gap", (BASIN[0], BASIN[1]), "Waterfall gap")]),
    dict(n=3, name="Bay Bridge", typ="Stunt race",
         desc="Island to Downtown over the bay bridge; the bridge deck lines up with the rooftops.",
         wps=[BRIDGE_START, (tc(6), tc(28)), (tc(6), tc(32)), (tc(14), tc(32)), (tc(14), tc(36)), (tc(22), tc(36)),
              (tc(22), tc(40)), (tc(32), tc(40))],
         gates=[(tc(10), tc(32)), (tc(27), tc(40))],
         branches=[("shortcut", "Rooftop run: off the bridge onto the roofs, cut diagonally across the block, hop the alley gap, drop to row 32",
                    [(tc(6), 860), (tc(7), tc(29)), (tc(8) + 16, tc(30) + 16), (tc(9), tc(31)), (tc(10), tc(32))]),
                   ("boost", "Canal rail: drop to the canal bank, grind the railing to the col-14 bridge",
                    [(tc(10), tc(32)), (tc(10), 1076), (tc(14) - 12, 1076), (tc(14), 1092)]),
                   ("boost", "Back alley: dumpster kickers, no traffic, out onto the frontage",
                    [(tc(14), tc(36)), (tc(14), tc(38) + 16), (tc(18), tc(38) + 16), (tc(18), tc(40)), (tc(22), tc(40))])],
         feats=[("rail", rail_along("bay-bridge", (183, 640), (195, 840), 7), "Bridge railing: long grind across the bay"),
                ("kicker", (196, 768), "Bridge crown: air off the mid-span hump"),
                ("boost", (tc(8) + 16, tc(30) - 20), "Boost over the alley gap"),
                ("kicker", (tc(14), 1104), "Canal hump bridge"),
                ("ramp", ((tc(15), tc(38) + 16), (tc(17), tc(38) + 16)), "Dumpster kicker in the back alley")]),
    dict(n=4, name="Cliff Road", typ="Stunt race",
         desc="Along the cliff above the sea, down the coast road, back across the dam and down into Canals.",
         wps=[(tc(36), tc(8)), (tc(42), tc(6)), (tc(47), tc(14)), (tc(47), 740), (1455, 655), HEAD, (tc(37), tc(28)),
              (tc(27), tc(32))],
         gates=[(tc(47), 400), (1252, 712)],
         branches=[("shortcut", "Cliff jump: off a coast-road crest straight down onto the Crescent, skips the bend",
                    [(tc(47), 560), (1494, 610), (1455, 655)]),
                   ("boost", "Dam railing: grind the dam rail instead of riding the road",
                    rail_along("crescent", (1352, 612), (1415, 645), 13)[::-1])],
         feats=[("rail", rail_along("ring-east", (1200, 208), (1480, 208), 14), "Cliff guardrail: ~280 m grind above the sea"),
                ("kicker", (1440, tc(6)), "Ridge Road junction crest"),
                ("kicker", (tc(47), 330), "Coast-road rollers on the descent"),
                ("kicker", (1240, 750), "Crescent crest above Canals"),
                ("ramp", ((tc(47) - 6, 556), (1494, 610)), "Cliff jump takeoff")]),
    dict(n=5, name="Canal Loop", typ="Time attack",
         desc="Zig-zag lap of Canals: six humped bridges, canal-bank rails between them.",
         wps=[(tc(22), tc(32)), (tc(27), tc(32)), (tc(27), tc(40)), (tc(32), tc(40)), (tc(32), tc(32)),
              (tc(37), tc(32)), (tc(37), tc(40)), (tc(22), tc(40)), (tc(22), tc(32))],
         gates=[(tc(32), tc(33)), (tc(37), tc(36))],
         branches=[("shortcut", "Bank rail: grind the canal railing from col 27 to col 32 instead of looping down to the frontage (fall off = canal)",
                    [(tc(27), 1150), (900, 1150), (980, 1140), (tc(32), 1130)])],
         feats=[("kicker", p, "Humped bridge") for (p, _a) in crossings([[(tc(c), tc(32)), (tc(c), tc(40))] for c in (22, 27, 32, 37)], [CANAL])]),
]
RACES.append(dict(n=6, name="Island Track", typ="Race", desc="Two laps of your original track; the bridges and the runway branch off it.",
                  wps=[along_track(m, -1, TRACK_START) for m in range(0, 1400, 100)] + [_tk[TRACK_START]],
                  gates=[], branches=[], feats=[]))
EXTRA = [(7, "Spillway Bowl", "Trick battle", "Stunt arena beside the waterfall pool: open to ride in, its walls close in for the battle."),
         (8, "Summit Launch", "Crash launch", "Full send off the cliff road toward the sea.")]


# ---------------- race layout (Godot side: StuntCityLayout builds an EventStartCircle per race) ----------------
GATE_WIDTH = 36            # wider than any road, so branches rejoining at an angle still cross it
AUTO_GATE_EVERY = 250      # m between checkpoints on long legs (RaceTask's wrong-way check needs them)
PICKUP_EVERY = 500         # m between pickup rows on the main line
NO_RAMP = ("Humped bridge", "Canal hump", "Spillway walls")  # kickers the geometry already provides
RACE_IDS = {1: "HEIGHTS_DESCENT", 2: "SPILLWAY", 3: "BAY_BRIDGE", 4: "CLIFF_ROAD", 5: "CANAL_LOOP", 6: "ISLAND_TRACK"}
EVENTS = {"Stunt race": ["stunt_race", "time_attack"], "Time attack": ["time_attack"], "Race": ["race", "time_attack"]}
RACE_LAPS = 2              # "race" events; stunt races and time attacks are one run
KICKER_EVERY = 220         # m of main line without a set piece before a kicker goes in
KICKER_CLEAR = 40          # m a kicker keeps from junctions, gates, branches and other set pieces


def near_i(line, p):
    return min(range(len(line)), key=lambda k: math.dist(line[k], p))


def surface_h(p):
    """Height a rider is at: a bridge deck where one is, a road / spillway / arena floor, else the terrain."""
    deck = min(_ELEVATED, key=lambda s: math.dist(s[:2], p))
    if math.dist(deck[:2], p) < 9:
        return deck[2]
    built = built_surface(p)
    return ground_height(p) if built is None else built


def unit(dx, dy):
    L = math.hypot(dx, dy) or 1.0
    return dx / L, dy / L


def dir_at(line, k):
    a, b = line[max(0, k - 2)], line[min(len(line) - 1, k + 2)]
    return unit(b[0] - a[0], b[1] - a[1])


def yaw_z(d):
    """Godot yaw (deg) turning local +Z along map direction d."""
    return round(math.degrees(math.atan2(d[0], d[1])), 1)


def yaw_x(d):
    """Godot yaw (deg) turning local +X along map direction d."""
    return round(math.degrees(math.atan2(-d[1], d[0])), 1)


def xform(p, h, yaw):
    x, y, z = to_godot(p[0], p[1], h)
    return dict(x=x, y=y, z=z, rot=yaw)


def race_line(rc):
    return [G.pts[n] for n in route(rc["wps"])]


def gas_station_spot(line):
    """A free spot 28 m off the road at (or just behind / ahead of) the start, right side first:
    (gas station centre, circle position, side)."""
    for back in (0, -32, 32, -64, 64):
        k = max(0, min(len(line) - 1, int(back / 8)))  # main-line nodes are ~8 m apart
        s, (dx, dy) = (line[0][0] + dir_at(line, 0)[0] * back, line[0][1] + dir_at(line, 0)[1] * back), dir_at(line, k)
        for side in ((-dy, dx), (dy, -dx)):
            gas = (s[0] + side[0] * 28, s[1] + side[1] * 28)
            clear = all(dist_line(gas, o["pts"]) > 22 for o in ROADS if o["kind"] != "gap")
            if clear and on_land(gas, 20) and not is_water(gas) and dist_line(gas, SPILL) > 34:
                return gas, (s[0] + side[0] * 13, s[1] + side[1] * 13), side
    raise ValueError(f"no gas station spot next to {line[0]}")  # move the race start


RACE_LINES = {rc["n"]: race_line(rc) for rc in RACES}
GAS_STATIONS = {n: gas_station_spot(line) for n, line in RACE_LINES.items()}


def race_gates(rc, line):
    """Indices on the main line: start gate, authored gates, auto gates outside branch spans, finish."""
    circuit = math.dist(line[0], line[-1]) < 20
    spans = [sorted((near_i(line, pts[0]), near_i(line, pts[-1]))) for _k, _l, pts in rc["branches"]]
    start = 3
    gates = sorted({near_i(line, g) for g in rc["gates"]})
    picked, acc = [start] + gates, 0.0
    for k in range(start + 1, len(line)):
        acc += math.dist(line[k - 1], line[k])
        if (acc >= AUTO_GATE_EVERY and not any(a <= k <= b for a, b in spans)
                and all(plen(line[min(k, g):max(k, g) + 1]) > 80 for g in picked)):
            picked.append(k)
            acc = 0.0
        elif k in gates:
            acc = 0.0
    end = len(line) - 1
    picked = sorted(k for k in set(picked) if plen(line[k:]) > 60 or k == start)
    return picked if circuit else picked + [end], circuit


def auto_kickers(rc, line, gates):
    """Set pieces for long featureless straights: a kicker every KICKER_EVERY m, clear of junctions,
    gates, branches, bridges and the authored features. Points on the main line; road_profile humps them."""
    joins = junctions()
    busy = [near_i(line, where if kind != "ramp" else where[0]) for kind, where, _l in rc["feats"] if kind != "rail"]
    busy += [k for _k, _l, pts in rc["branches"] for k in (near_i(line, pts[0]), near_i(line, pts[-1]))] + list(gates)
    spans = [sorted((near_i(line, pts[0]), near_i(line, pts[-1]))) for _k, _l, pts in rc["branches"]]
    out, acc = [], 0.0
    for k in range(1, len(line) - 1):
        acc += math.dist(line[k - 1], line[k])
        if acc < KICKER_EVERY or plen(line[k:]) < 100:
            continue
        a, b = dir_at(line, max(0, k - 5)), dir_at(line, min(len(line) - 1, k + 5))
        clear = (a[0] * b[0] + a[1] * b[1] > math.cos(math.radians(10))
                 and all(plen(line[min(k, j):max(k, j) + 1]) > KICKER_CLEAR for j in busy)
                 and not any(lo <= k <= hi for lo, hi in spans)
                 and all(math.dist(line[k], j) > KICKER_CLEAR for j in joins)
                 and not any(is_water(q) and math.dist(line[k], q) < KICKER_CLEAR for q in line)
                 and any(rd["kind"] in HALF_WIDTH and dist_line(line[k], rd["pts"]) < 1 for rd in ROADS))  # humps need a road profile
        if clear:
            out.append(line[k])
            busy.append(k)
            acc = 0.0
    return out


# Road heights need the kickers (humps), so the profiles are built once the race lines are routed.
KICKERS = []
for _rc in RACES:
    for _p in auto_kickers(_rc, RACE_LINES[_rc["n"]], race_gates(_rc, RACE_LINES[_rc["n"]])[0]):
        if all(math.dist(_p, q) > KICKER_CLEAR for q in KICKERS):  # races sharing a road share its humps
            KICKERS.append(_p)
PROFILES, _road_hash, _deck_hash, _MEETS = build_profiles()
_ELEVATED = [(x, y, h) for rd in ROADS if rd["kind"] in HALF_WIDTH
             for x, y, h, e, _g in PROFILES[rd["name"]] if e]


def export_race(rc):
    line = RACE_LINES[rc["n"]]
    gates, circuit = race_gates(rc, line)
    gas, circle, _side = GAS_STATIONS[rc["n"]]
    at = lambda k: (line[k], surface_h(line[k]))
    d0 = dir_at(line, 0)
    out = dict(id=RACE_IDS[rc["n"]], circuit=circuit, events=EVENTS[rc["typ"]], laps=RACE_LAPS,
               circle=to_godot(circle[0], circle[1], ground_height(circle)),
               gas=xform(gas, ground_height(gas) + PROP_LIFT, yaw_z(unit(line[0][0] - gas[0], line[0][1] - gas[1]))),
               grid=xform(line[0], at(0)[1], yaw_z((-d0[0], -d0[1]))),
               start_zone=xform(line[2], at(2)[1], 0),
               checkpoints=[], ramps=[], rails=[], pickups=[])
    if out["events"] == ["time_attack"]:
        del out["start_zone"]  # time attacks start on the grid, so nothing drives to it
    for k in gates:
        d = dir_at(line, k)
        out["checkpoints"].append(dict(xform(line[k], at(k)[1], yaw_z((-d[0], -d[1]))), width=GATE_WIDTH))
    for kind, where, label in rc["feats"]:
        if kind == "kicker" and not label.startswith(NO_RAMP):
            k = near_i(line, where)
            d = dir_at(line, k)
            p = (line[k][0] - d[0] * 4, line[k][1] - d[1] * 4)  # ramp origin is its foot; lip ~7 m on
            out["ramps"].append(xform(p, surface_h(p), yaw_z(d)))
        elif kind == "ramp":
            p, toward = where
            out["ramps"].append(xform(p, surface_h(p), yaw_z(unit(toward[0] - p[0], toward[1] - p[1]))))
        elif kind == "boost":
            k = near_i(line, where)
            out["pickups"].append(xform(where, surface_h(where), yaw_x(dir_at(line, k))))
    rails = [where for kind, where, _l in rc["feats"] if kind == "rail"]
    rails += [pts for _k, label, pts in rc["branches"] if "rail" in label.lower()]
    for pts in rails:
        seg = resample(densify(pts, 2), 20)
        for a, b in zip(seg, seg[1:]):
            out["rails"].append(dict(a=to_godot(a[0], a[1], surface_h(a)), b=to_godot(b[0], b[1], surface_h(b))))
    acc = 0.0
    for k in range(1, len(line)):
        acc += math.dist(line[k - 1], line[k])
        if acc >= PICKUP_EVERY and plen(line[k:]) > 150:
            out["pickups"].append(xform(line[k], at(k)[1], yaw_x(dir_at(line, k))))
            acc = 0.0
    return out


LAUNCH_WALL = dict(collision_layer=3, width=36.0, height=0.75, depth=0.1, color_preset=4, neon_edges=True)  # as the old map's


def export_arenas():
    """Events without a route: the Spillway Bowl trick battle in the arena (grid on its floor, pickups around
    it) and the Summit Launch crash launch (grid at the summit, a low wall down Ridge Road where it
    levels out above the cliff, so launches land on the clifftop)."""
    circle = (ARENA[0] + ARENA_HALF[0] + 18, ARENA[1] + 18)  # beside arena-e, between the arena and the ring
    bowl = dict(id="SPILLWAY_BOWL", circuit=False, events=["trick_battle"], laps=1,
                circle=to_godot(circle[0], circle[1], ground_height(circle)),
                arena=xform(ARENA, ARENA_H, ARENA_YAW),
                grid=xform((ARENA[0], ARENA[1] + 16), ARENA_H, yaw_z((0, 1))),  # faces north across the floor
                checkpoints=[], ramps=[], rails=[], props=[],
                pickups=[xform((ARENA[0] + 20 * math.cos(a * math.tau / 4), ARENA[1] + 20 * math.sin(a * math.tau / 4)), ARENA_H, 0)
                         for a in range(4)])
    ridge = densify(road_named("ridge-road")["pts"], 4)  # runs cliff -> summit, so riders head toward index 0
    g, w = near_i(ridge, (1382, 478)), near_i(ridge, (1415, 312))
    travel = lambda k: unit(ridge[k - 1][0] - ridge[k + 1][0], ridge[k - 1][1] - ridge[k + 1][1])
    d = travel(g)
    circle = (ridge[g][0] - d[1] * 18, ridge[g][1] + d[0] * 18)
    launch = dict(id="SUMMIT_LAUNCH", circuit=False, events=["crash_launch"], laps=1,
                  circle=to_godot(circle[0], circle[1], ground_height(circle)),
                  grid=xform(ridge[g], surface_h(ridge[g]), yaw_z((-d[0], -d[1]))),
                  checkpoints=[], ramps=[], rails=[], pickups=[],
                  props=[dict(xform(ridge[w], surface_h(ridge[w]) + LAUNCH_WALL["height"] / 2, yaw_z(travel(w))),
                              scene="graybox", name="LaunchFenceWall", set=LAUNCH_WALL)])
    return [bowl, launch]


BANK_RAIL_SEG = 24   # m; canal bank railings are chains of straight grind rails this long, following the bends
BANK_RAIL_CLEAR = 6  # m a bank railing keeps past a road's sidewalk (bridges)


def export_spots():
    """Free-roam stunt spots, always there: grind rails along both canal banks (the canal's guard rail) and
    the docks quay, and launch ramps off the hill cul-de-sacs. The arena brings its own ramps."""
    rails, ramps = [], []

    def rail(a, b, h=None):
        ha, hb = (h, h) if h is not None else (ground_height(a), ground_height(b))
        rails.append(dict(a=to_godot(a[0], a[1], ha), b=to_godot(b[0], b[1], hb)))

    for side in (-1, 1):
        bank = offset(densify(CANAL, 2), side * (CANAL_HW + 2))
        clear = [coast_dist(p) > 0 and not is_water(p) and (road_sample(p) or (math.inf,))[0] > SIDEWALK + BANK_RAIL_CLEAR
                 for p in bank]
        run = []
        for p, ok in zip(bank + [None], clear + [False]):
            if ok:
                run.append(p)
                continue
            if plen(run) > BANK_RAIL_SEG / 2:
                pts = resample(run, BANK_RAIL_SEG)
                if len(pts) > 1 and plen(run) - (len(pts) - 1) * BANK_RAIL_SEG < BANK_RAIL_SEG / 2:
                    pts.pop()  # fold a short remainder into the last rail
                for a, b in zip(pts, pts[1:] + [run[-1]]):
                    rail(a, b)
            run = []
    quay_x = tc(31) - HALF_WIDTH["street"] - SIDEWALK - 3
    for y0, y1 in ((190, 340), (396, 480)):  # either side of the broken-bridge stub, up to where the quay jogs east
        rail((quay_x, y0), (quay_x, y1))
    for rd in ROADS:
        if rd["ends"][1] == "cul" and rd["kind"] == "hill":
            end, before = rd["pts"][-1], rd["pts"][-2]
            ramps.append(xform(end, surface_h(end), yaw_z(unit(end[0] - before[0], end[1] - before[1]))))
    return dict(ramps=ramps, rails=rails)


# ---------------- lots: existing prop footprints on the tile grid ----------------
PROPS = {  # scene name: ((w, h) tiles, preview colour); width runs along the prop's local X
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


def clear_of_roads(c, r):
    """No part of the tile on a road or its sidewalk (curved roads cross tiles at any angle)."""
    x0, y0 = c * T, r * T
    edge = [(x0 + k, y0) for k in range(0, T, 4)] + [(x0 + T, y0 + k) for k in range(0, T, 4)] +            [(x0 + T - k, y0 + T) for k in range(0, T, 4)] + [(x0, y0 + T - k) for k in range(0, T, 4)]
    return all(s is None or s[0] >= SIDEWALK + 1 for s in map(road_sample, edge))


TRACK_PTS = road_named("island-track")["pts"]
TRACK_CLEAR = 40  # m from the track centreline to a lot's centre: clears its barriers (no lots inside the loop)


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
            if (c, r) in road_t or not on_land(p, 28) or not clear_of_roads(c, r):
                continue
            if (dist_line(p, CANAL) < 34 or dist_line(p, SPILL) < 30 or arena_dist(p) < 20
                    or pip(p, TRACK_PTS) or dist_line(p, TRACK_PTS) < TRACK_CLEAR
                    or math.dist(p, BASIN[:2]) < BASIN[2] + 24
                    or any(math.dist(p, gas) < 34 for gas, _c, _s in GAS_STATIONS.values())):
                continue
            free[(c, r)] = district(p)
    return free


FRONT_REACH = SIDEWALK + BANK + 6  # m from a lot's side to the asphalt for the lot to front that road


def lot_facing(c, r, w, h, nat_w):
    """(yaw, gap): the yaw (deg) turning the prop's front (+Z) toward the side of its footprint nearest a
    road, and that side's distance to the asphalt. A prop placed rotated (w != natural width) can only
    face east/west, otherwise north/south."""
    x0, y0, x1, y1 = c * T, r * T, (c + w) * T, (r + h) * T
    mids = {0: ((x0 + x1) / 2, y1 + 2), 180: ((x0 + x1) / 2, y0 - 2), 90: (x1 + 2, (y0 + y1) / 2), -90: (x0 - 2, (y0 + y1) / 2)}
    if w != h:
        allowed = (0, 180) if w == nat_w else (90, -90)
        mids = {k: v for k, v in mids.items() if k in allowed}
    gaps = {k: (road_sample(m) or (math.inf,))[0] for k, m in mids.items()}
    yaw = min(gaps, key=gaps.get)
    return yaw, gaps[yaw]


GAS_SPACING = 300  # m; a district's own gas station is skipped this close to a race's


def place_lots():
    """Props on free tiles that front a road, facing it; the tiles left over (block interiors) are yards."""
    free = tile_map()
    rng = random.Random(8)
    prefs = {"downtown": [("gas_station", .05), ("skyscraper_01", .85), ("business_2", .7), ("business_1", 1)],
             "canals": [("gas_station", .05), ("school", .02), ("park", .07), ("house_1", 1)],
             "docks": [("gas_station", .05), ("business_2", .8), ("garage", .3), ("business_1", 1)],
             "island": [("gas_station", .05), ("park", .08), ("business_2", .12), ("house_1", 1)]}
    used, lots, once = set(), [], set()
    for (c, r), d in sorted(free.items(), key=lambda kv: (kv[0][1], kv[0][0])):
        if d not in prefs or (c, r) in used:
            continue
        for name, pr in prefs[d]:
            if name in ("school", "gas_station") and (name, d) in once:  # one per district
                continue
            if name == "gas_station" and any(math.dist((tc(c), tc(r)), gas) < GAS_SPACING for gas, _c, _s in GAS_STATIONS.values()):
                continue
            if rng.random() > pr:
                continue
            (w, h), _ = PROPS[name]
            for ww, hh in ((w, h), (h, w)):
                fp = [(c + i, r + j) for i in range(ww) for j in range(hh)]
                if not all(free.get(t) == d and t not in used for t in fp):
                    continue
                yaw, gap = lot_facing(c, r, ww, hh, w)
                if gap <= FRONT_REACH:
                    used.update(fp)
                    lots.append((name, c, r, ww, hh, yaw))
                    once.add((name, d))
                    break
            else:
                continue
            break
    yards = [(c, r) for (c, r), d in free.items() if d in prefs and (c, r) not in used]
    return lots, yards


HOUSE_LOT = 32       # house_1 is a whole tile: yard, fences and its own front sidewalk
HOUSE_EVERY = 36     # m between hill houses along a road
HOUSE_MAX_CUT = 5    # m a hill lot may sit above / below the ground at its corners


def hill_houses():
    """House lots along hill roads, squared to the road with their front on the sidewalk's outer edge and
    levelled at sidewalk height; skipped where they'd hit another road or the water, or need more than
    HOUSE_MAX_CUT of cut / fill. Returns (centre, unit vector toward the road, height)."""
    out = []
    back = HALF_WIDTH["hill"] + SIDEWALK + HOUSE_LOT / 2
    for rd in ROADS:
        if rd["kind"] != "hill":
            continue
        pts = resample(densify(rd["pts"], 2), HOUSE_EVERY)
        for a, b in zip(pts, pts[1:]):
            mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
            t = unit(b[0] - a[0], b[1] - a[1])
            for sgn in (1, -1):
                n = (-t[1] * sgn, t[0] * sgn)
                p = (mid[0] + n[0] * back, mid[1] + n[1] * back)
                lot = [(p[0] + n[0] * i + t[0] * j, p[1] + n[1] * i + t[1] * j)  # front edge held 1 m back
                       for i in range(-15, 17, 4) for j in range(-16, 17, 4) if abs(i) >= 15 or abs(j) == 16]
                h = road_sample(mid)[1] + CURB_H
                ground = [carve_water(q, apply_roads(q, shaped(q))) for q in lot]
                if (district(p) != "heights" or not all(on_land(q, 4) and not is_water(q) for q in lot)
                        or dist_line(p, SPILL) < 40
                        or ((p[0] - POND[0]) / (POND[2] + 30)) ** 2 + ((p[1] - POND[1]) / (POND[3] + 30)) ** 2 < 1
                        or any((road_sample(q) or (math.inf,))[0] < SIDEWALK for q in lot)
                        or max(abs(g - h) for g in ground) > HOUSE_MAX_CUT
                        or any(math.dist(p, gas) < 40 for gas, _c, _s in GAS_STATIONS.values())
                        or any(math.dist(p, q) < HOUSE_LOT + 2 for q, _f, _h in out)):
                    continue
                out.append((p, (-n[0], -n[1]), h))
    return out


LOTS, YARDS = place_lots()
HOUSES = hill_houses()
for _name, _c, _r, _w, _h, _rot in LOTS:
    add_pad(_c * T, _r * T, (_c + _w) * T, (_r + _h) * T)
for _p, _f, _h in HOUSES:
    add_turned_pad(_p, _f, HOUSE_LOT / 2, HOUSE_LOT / 2, _h)
for (_x, _y), _c, _s in GAS_STATIONS.values():
    add_pad(_x - 16, _y - 16, _x + 16, _y + 16)


# ---------------- street dressing ----------------
LIGHT_EVERY = 56   # m between lightposts along a road, alternating sides (both sides on the ring)
TREE_GRID = 64     # m; tree bundles on open hill / island ground
STREET_TREE_EVERY = 20  # m between street trees on the verge past the sidewalk, city streets
STREET_TREE_CLEAR = 6   # m a street tree keeps from lightposts, lots and other roads' sidewalks


def export_dressing():
    joins = junctions()
    lights, signs, trees, light_xy = [], [], [], []
    for rd in ROADS:
        if rd["kind"] not in ("ring", "street", "hill"):
            continue
        prof, hw = PROFILES[rd["name"]], HALF_WIDTH[rd["kind"]]
        xy = [(x, y) for x, y, *_rest in prof]
        acc, side = LIGHT_EVERY / 2, 1
        for k in range(1, len(prof)):
            acc += math.dist(xy[k - 1], xy[k])
            if acc < LIGHT_EVERY or prof[k][3] or any(math.dist(xy[k], j) < 18 for j in joins):
                continue
            d = dir_at(xy, k)
            n = (-d[1] * side, d[0] * side)
            p = (xy[k][0] + n[0] * (hw + 2.5), xy[k][1] + n[1] * (hw + 2.5))
            if is_water(p) or not on_land(p, 2):
                continue
            for m in ((n, (-n[0], -n[1])) if rd["kind"] == "ring" else (n,)):
                q = (xy[k][0] + m[0] * (hw + 2.5), xy[k][1] + m[1] * (hw + 2.5))
                lights.append(xform(q, ground_height(q), yaw_z((-m[0], -m[1]))))  # +Z faces the road
                light_xy.append(q)
            acc, side = 0.0, -side
    for rd in ROADS:  # stop signs where a street ends on another road (T-junctions)
        if rd["kind"] not in ("street", "hill"):
            continue
        pts = densify(rd["pts"], 4)
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            if end != "j" or len(pts) < 5 or len(G.adj[G.nearest(pts[idx])]) != 3:
                continue
            inner = pts[3] if idx == 0 else pts[-4]
            d_in = unit(inner[0] - pts[idx][0], inner[1] - pts[idx][1])  # from the junction into this road
            right = (d_in[1], -d_in[0])  # right-hand side for traffic heading into the junction
            hw = HALF_WIDTH[rd["kind"]]
            p = (pts[idx][0] + d_in[0] * 14 + right[0] * (hw + 1.5), pts[idx][1] + d_in[1] * 14 + right[1] * (hw + 1.5))
            signs.append(xform(p, ground_height(p), yaw_z(d_in)))  # faces drivers approaching the junction
    for c, r in YARDS:
        trees.append(dict(xform((tc(c), tc(r)), 80, 0), size=32))
    lot_boxes = [(c * T, r * T, (c + w) * T, (r + h) * T) for _n, c, r, w, h, _rot in LOTS]
    for rd in ROADS:  # street trees: one pine each, on the grass verge (bundles only grow on grass)
        if rd["kind"] not in ("ring", "street"):
            continue
        prof, hw = PROFILES[rd["name"]], HALF_WIDTH[rd["kind"]]
        xy = [(x, y) for x, y, *_rest in prof]
        acc = STREET_TREE_EVERY / 2
        for k in range(1, len(prof)):
            acc += math.dist(xy[k - 1], xy[k])
            if acc < STREET_TREE_EVERY:
                continue
            acc = 0.0
            if prof[k][3] or any(math.dist(xy[k], j) < 24 for j in joins):
                continue
            d = dir_at(xy, k)
            for side in (1, -1):
                p = (xy[k][0] - d[1] * side * (hw + SIDEWALK + 2), xy[k][1] + d[0] * side * (hw + SIDEWALK + 2))
                c = STREET_TREE_CLEAR
                if (district(p) in ("downtown", "canals", "docks") and on_land(p, 2) and not is_water(p)
                        and road_sample(p)[0] > SIDEWALK + 1
                        and all(math.dist(p, q) > c for q in light_xy)
                        and not any(x0 - c < p[0] < x1 + c and y0 - c < p[1] < y1 + c for x0, y0, x1, y1 in lot_boxes)
                        and all(math.dist(p, gas) > 30 for gas, _c, _s in GAS_STATIONS.values())):
                    trees.append(dict(xform(p, 80, 0), size=16))
    for x in range(TREE_GRID // 2, W, TREE_GRID):
        for y in range(TREE_GRID // 2, H, TREE_GRID):
            p = (x, y)
            if (district(p) in ("heights", "island") and on_land(p, 40) and not is_water(p)
                    and surface_class(p) == "grass"
                    and all(dist_line(p, o["pts"]) > 34 for o in ROADS if o["kind"] != "gap")
                    and all(math.dist(p, q) > 30 for q, _f, _h in HOUSES)
                    and all(math.dist(p, gas) > 40 for gas, _c, _s in GAS_STATIONS.values())
                    and ((p[0] - POND[0]) / (POND[2] + 30)) ** 2 + ((p[1] - POND[1]) / (POND[3] + 30)) ** 2 > 1):
                trees.append(dict(xform(p, 80, 0), size=TREE_GRID))
    return dict(lightposts=lights, stop_signs=signs, trees=trees)


# ---------------- traffic network (Godot: TrafficNetwork, baked in the editor) ----------------
TRAFFIC_KINDS = ("ring", "street", "hill")  # alleys, the island track and the spillway carry no traffic
TRAFFIC_MERGE = 20        # m; junction nodes this close are one intersection (a road ending just off a crossing)
TRAFFIC_POINT_EVERY = 24  # m between a TrafficRoad's points
TRAFFIC_END_GAP = 4       # m from an intersection's box to the road end it links
SLOT_NAMES = ("north", "east", "south", "west")  # TrafficIntersection.Slot order


def _trim(line, d0, d1):
    """The part of a polyline from d0 metres after its start to d1 before its end, or None if too short."""
    dense = densify(line, 1)
    acc = [0.0]
    for a, b in zip(dense, dense[1:]):
        acc.append(acc[-1] + math.dist(a, b))
    if acc[-1] - d0 - d1 < TRAFFIC_POINT_EVERY / 2:
        return None
    return [p for p, a in zip(dense, acc) if d0 <= a <= acc[-1] - d1]


def _fit_slots(dirs):
    """Godot yaw (deg) and a slot per direction (map angles, rad) putting each road nearest its slot. Slot k
    points at map angle -yaw + 90 (k - 1) in degrees (north = -Z)."""
    best = None
    for yaw in range(90):
        for slots in itertools.permutations(range(4), len(dirs)):
            dev = max(abs((math.degrees(t) - (-yaw + 90 * (k - 1)) + 180) % 360 - 180) for t, k in zip(dirs, slots))
            if best is None or dev < best[0]:
                best = (dev, yaw, slots)
    return best[1], best[2]


def export_traffic():
    """A TrafficRoad per stretch of road between junctions or dead ends, a TrafficIntersection per junction
    with its roads in N/E/S/W slots (turned to fit them), and a one-slot one at each dead end (U-turns).
    4-ways get lights, 3-ways stop control. Each lit slot gets a TrafficLight pole across the junction on
    the right of the traffic coming from it, its arm over their lanes (as the old map). TrafficRoadPoint's default lane_count (4) splits each road's asphalt."""
    adj = {}
    for (a, b), kind in G.kind.items():
        if kind in TRAFFIC_KINDS:
            adj.setdefault(a, set()).add(b)
    hub = {}  # node -> its intersection's first node
    for n in sorted(n for n, nb in adj.items() if len(nb) != 2):
        hub[n] = next((h for h in set(hub.values()) if len(adj[n]) >= 3 and len(adj[h]) >= 3
                       and math.dist(G.pts[h], G.pts[n]) < TRAFFIC_MERGE), n)
    members = {}
    for n, h in hub.items():
        members.setdefault(h, []).append(n)
    centre = {h: (sum(G.pts[n][0] for n in ns) / len(ns), sum(G.pts[n][1] for n in ns) / len(ns)) for h, ns in members.items()}
    reach = {}  # intersection -> half width of its widest road
    chains, walked = [], set()
    for start in hub:
        for nxt in adj[start]:
            if (start, nxt) in walked or hub.get(nxt) == hub[start]:
                continue
            chain = [start, nxt]
            while chain[-1] not in hub:
                chain.append(next(m for m in adj[chain[-1]] if m != chain[-2]))
            walked.update(zip(chain, chain[1:]))
            walked.update(zip(chain[1:], chain))
            hw = HALF_WIDTH[G.kind[(chain[0], chain[1])]]
            for end in (chain[0], chain[-1]):
                reach[hub[end]] = max(reach.get(hub[end], 0), hw)
            chains.append((chain, hw))
    radius = {h: r + 2 for h, r in reach.items()}
    roads, ends = [], {}  # ends: intersection -> [(road index, end point)]
    for chain, hw in chains:
        a, b = hub[chain[0]], hub[chain[-1]]
        line = _trim([centre[a]] + [G.pts[n] for n in chain[1:-1]] + [centre[b]],
                     radius[a] + TRAFFIC_END_GAP, radius[b] + TRAFFIC_END_GAP)
        if line is None:  # two junctions too close for a road between them
            continue
        pts = resample(line, TRAFFIC_POINT_EVERY)
        if math.dist(pts[-1], line[-1]) > 1:
            pts.append(line[-1])
        ends.setdefault(a, []).append((len(roads), pts[0]))
        ends.setdefault(b, []).append((len(roads), pts[-1]))
        roads.append(dict(lane_width=round(2 * hw / 4, 2), points=[to_godot(x, y, surface_h((x, y))) for x, y in pts]))
    intersections, lights = [], []
    for h, linked in ends.items():
        if len(linked) > 4:
            raise ValueError(f"junction at {centre[h]} has {len(linked)} roads; TrafficIntersection takes 4")
        c = centre[h]
        dirs = [math.atan2(e[1] - c[1], e[0] - c[0]) for _r, e in linked]
        yaw, slots = _fit_slots(dirs)
        control = {4: "LIGHT", 3: "STOP"}.get(len(linked), "NONE")
        entry = dict(xform(c, surface_h(c), yaw), radius=radius[h], control=control)
        entry.update({SLOT_NAMES[k]: r for (r, _e), k in zip(linked, slots)})
        intersections.append(entry)
        if control != "LIGHT":
            continue
        for k in slots:
            t = math.radians(-yaw + 90 * (k - 1))
            d = (math.cos(t), math.sin(t))  # toward the incoming road
            right = (d[1], -d[0])  # right of traffic coming in along -d
            p = (c[0] - d[0] * (radius[h] + 1) + right[0] * (reach[h] + 1.5), c[1] - d[1] * (radius[h] + 1) + right[1] * (reach[h] + 1.5))
            lights.append(dict(xform(p, ground_height(p), yaw_z((-d[0], -d[1]))), intersection=len(intersections) - 1,
                               slot=SLOT_NAMES[k].upper()))
    return dict(roads=roads, intersections=intersections, lights=lights)


# ---------------- export ----------------
def to_godot(px, py, h):
    return round(px + GODOT_OFFSET[0], 2), round(h, 2), round(py + GODOT_OFFSET[1], 2)


def export_props():
    out = []
    for name, c, r, w, h, rot in LOTS:
        px, py = (c + w / 2) * T, (r + h / 2) * T
        x, y, z = to_godot(px, py, ground_height((px, py)) + PROP_LIFT)
        out.append(dict(scene=name, x=x, y=y, z=z, rot=rot))
    for (px, py), (fx, fy), h in HOUSES:
        x, y, z = to_godot(px, py, h + PROP_LIFT)
        out.append(dict(scene="house_1", x=x, y=y, z=z, rot=round(math.degrees(math.atan2(fx, fy)), 1)))
    return out


def export_structures():
    """Kept from the old map: the cable bridge's towers and pillars (graybox parts, moved with the bridge
    onto its new deck) and a corkscrew at the end of each runway."""
    out = []
    parts = json.load(open(os.path.join(HERE, "bridge_supports.json")))["parts"]
    mid_x = sum(pt["origin"][0] for pt in parts) / len(parts)
    mid_z = sum(pt["origin"][2] for pt in parts) / len(parts)
    mid = (mid_x - GODOT_OFFSET[0] + ISLAND_SHIFT[0], mid_z - GODOT_OFFSET[1] + ISLAND_SHIFT[1])
    dy = surface_h(mid) - 0.2  # the old deck sat at y 0.2
    for pt in parts:
        r = pt["basis_rows"]
        x, y, z = pt["origin"]
        out.append(dict(scene="graybox", x=round(x + ISLAND_SHIFT[0], 2), y=round(y + dy, 2), z=round(z + ISLAND_SHIFT[1], 2),
                        basis=[r[0], r[3], r[6], r[1], r[4], r[7], r[2], r[5], r[8]], set=pt["set"]))
    for _name, a, b in RUNWAYS:
        d = unit(b[0] - a[0], b[1] - a[1])
        out.append(dict(xform(b, surface_h(b), yaw_z((-d[0], -d[1]))), scene="corkscrew"))  # rides in along local -Z
    return out


def _entry_lists(data):
    """(id prefix, entry list) for every list of placed entries in the export."""
    yield "", data["props"]
    yield "", data["structures"]
    for key, entries in data["dressing"].items():
        yield key, entries
    for key, entries in data["spots"].items():
        yield "spot_" + key, entries
    yield "traffic_light", data["traffic"]["lights"]
    for race in data["races"]:
        for key in ("ramps", "rails", "pickups", "props"):
            yield f"{race['id']}_{key}", race.get(key, [])


def tag_and_override(data):
    """Give every placed entry a stable id from its kind and position (StuntCityLayout names its node by
    it), then apply OVERRIDES by id. An override naming no entry fails loudly: its target moved."""
    seen = set()
    for prefix, entries in _entry_lists(data):
        for e in entries:
            x, _y, z = e["a"] if "a" in e else (e["x"], e["y"], e["z"])
            base = f"{prefix or e['scene']}_{round(x)}_{round(z)}"
            e["id"], n = base, 2
            while e["id"] in seen:
                e["id"], n = f"{base}_{n}", n + 1
            seen.add(e["id"])
    unused = set(OVERRIDES) - seen
    if unused:
        raise ValueError(f"overrides name no generated entry (it moved?): {sorted(unused)}")
    for _prefix, entries in _entry_lists(data):
        for e in list(entries):
            if e["id"] in OVERRIDES:
                if OVERRIDES[e["id"]] is None:
                    entries.remove(e)
                else:
                    e.update(OVERRIDES[e["id"]])


def main():
    if "--check" in sys.argv:
        for k, ((g, at), h0, h1, L) in GRADES.items():
            if g > 0.04:
                print(f"{k:14s} max {g:5.1%} at {at[0]:.0f},{at[1]:.0f}  {h0:4.0f}->{h1:4.0f} m  {L:5.0f} m")
        for p in PROBS:
            print("PROBLEM", p)
        return
    os.makedirs(os.path.dirname(LAYOUT_JSON), exist_ok=True)
    data = dict(tile=T, size=[W, H], godot_offset=GODOT_OFFSET, props=export_props(), structures=export_structures(),
                races=[export_race(rc) for rc in RACES] + export_arenas(), spots=export_spots(), dressing=export_dressing(),
                traffic=export_traffic())
    tag_and_override(data)
    with open(LAYOUT_JSON, "w") as f:
        json.dump(data, f, indent=1)
    print("wrote", os.path.relpath(LAYOUT_JSON, REPO), "-", len(PROBS), "validator problems")


if __name__ == "__main__":
    main()
