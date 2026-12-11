"""Build the StuntCity terrain + road meshes from layout.py into StuntCity2.blend and StuntCity2.glb.

    blender -b --factory-startup --python blender_build.py

Objects use Godot's import suffixes: `-col` gets a trimesh StaticBody. The terrain is a STEP grid like the
old StuntCity's (vertices only move up/down, heights snapped by layout.py), split into triangles along the
anti-diagonal so 45° shores stay clean. Ground roads replace the terrain around them with a finer mesh (see
build_ground). The spillway and track barriers are their own meshes at exact heights, with
skirts down past the terrain. The level keeps grass/sand on the unstable collision layer, built surfaces
on the default one. Water has no collision, so deep water sinks you to the killbox (shallow-water
lowsides: MAP_REWORK Phase 1).
"""
import math
import os
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layout as L  # noqa: E402
from geom import densify, dist_line, offset, plen  # noqa: E402

OUT_DIR = os.path.join(L.REPO, "levels", "assets", "map_terrain_mine")
BLEND_PATH = os.path.join(OUT_DIR, "StuntCity2.blend")
GLB_PATH = os.path.join(OUT_DIR, "StuntCity2.glb")
STEP = 8             # terrain grid (m), a quarter of the 32 m prop tile
FINE = 2             # m; road surface grid around roads, divides STEP
CORNER_R = 6         # m; curb radius where roads meet
SKIRT = 1.5          # built surfaces' side faces reach this far down, past the terrain under them
DECK_SKIRT = 1.2     # bridge decks get side faces this deep
WALL_H, WALL_T = 1.0, 0.4          # walls along long bridge decks
WALL_MIN_SPAN = 60                 # m; shorter decks (canal humps) stay open for jumps
BARRIER_OFF, BARRIER_H, BARRIER_T = 6, 1.2, 0.4  # island track barriers: metres past the track edge
BARRIER_STRIPE = 4
GAS_GAP = 28         # m around a gas station's centre with no track barrier: its forecourt opens onto the track
GUARD_H, GUARD_T = 0.9, 0.25      # hill-road guard rails at the sidewalk's outer edge
GUARD_DROP, GUARD_LOOK = 3.0, 8   # a rail goes where the ground falls this far within this many m past the sidewalk
GUARD_MIN = 12                    # m; shorter stretches get no rail
LINE_W = 0.2         # m; glowing road lines: curb edges, centre dividers, lane dashes
LINE_LIFT = 0.03     # m above the surface they mark
LANE_DASH = (3, 6)   # m on, m off
LINE_GLOW = 0.8      # emission strength: a light glow under the level's bloom, not a light source
FLOW_W = 3           # m; half width of the spillway's low-flow channel
FALLS_W = 10         # m; half width of the waterfall sheet: the spillway's flat bed (layout.spill_cross)
FALLS_FAN = 60       # m before the lip over which the low flow spreads to the falls width

COLORS = {
    "grass": (0.29, 0.54, 0.23), "sand": (0.79, 0.64, 0.42), "concrete": (0.62, 0.62, 0.60),
    "seabed": (0.16, 0.29, 0.42), "road": (0.17, 0.17, 0.17), "bridge": (0.36, 0.36, 0.37),
    "water": (0.18, 0.37, 0.56), "barrier_red": (0.75, 0.12, 0.12), "barrier_white": (0.9, 0.9, 0.9),
    "road_line": (0.85, 0.85, 0.85),
}
EMISSION = {"road_line": LINE_GLOW}


def to_blender(px, py, h):
    """Map metres -> Blender (Z up). glTF export turns this into Godot (x, h, z) with the layout offset."""
    gx, _, gz = L.to_godot(px, py, h)
    return (gx, -gz, h)


def material(name):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.diffuse_color = (*COLORS[name], 1.0)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*COLORS[name], 1.0)
    if name in EMISSION:  # exported as glTF emissive + strength, which Godot imports as emission energy
        bsdf.inputs["Emission Color"].default_value = (1.0, 1.0, 1.0, 1.0)
        bsdf.inputs["Emission Strength"].default_value = EMISSION[name]
    return mat


def face_up(face, verts):
    """Order a polygon so its normal points up (+Z), by its signed area (a clipped polygon's first three
    corners can be nearly collinear)."""
    pts = [verts[i] for i in face]
    nz = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(pts, pts[1:] + pts[:1]))
    return face if nz >= 0 else face[::-1]


class MeshBuffer:
    """Collects faces with optional shared-vertex reuse and a material slot per face."""

    def __init__(self):
        self.verts, self.faces, self.mats, self.index = [], [], [], {}

    def vert(self, key, co):
        if key not in self.index:
            self.index[key] = len(self.verts)
            self.verts.append(co)
        return self.index[key]

    def face(self, ids, mat=0):
        self.faces.append(ids)
        self.mats.append(mat)

    def quad(self, cos, mat=0, up=True):
        """A free-standing polygon; `up` orients it to face +Z, else the corner order sets the facing."""
        base = len(self.verts)
        self.verts += cos
        ids = tuple(range(base, base + len(cos)))
        self.face(face_up(ids, self.verts) if up else ids, mat)

    def wall(self, bottom, top, mat=0):
        """Vertical face between two edges, visible from both sides."""
        for k in range(len(bottom) - 1):
            self.quad([bottom[k], bottom[k + 1], top[k + 1], top[k]], mat, up=False)
            self.quad([top[k], top[k + 1], bottom[k + 1], bottom[k]], mat, up=False)


def add_mesh(name, buf, mat_names):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(buf.verts, [], buf.faces)
    for m in mat_names:
        mesh.materials.append(material(m))
    mesh.polygons.foreach_set("material_index", buf.mats)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def lowered(cos, depth):
    return [(x, y, z - depth) for x, y, z in cos]


# ---------------- terrain + ground roads ----------------
# Ground roads aren't strips: they're cut out of one distance field (metres past the nearest asphalt edge,
# with curb returns rounded where roads meet), sampled on a FINE grid. Terrain triangles near a road are
# replaced by fine ones split into asphalt (< 0), sidewalk (< SIDEWALK, CURB_H up) and a grass bank that
# blends to the coarse terrain by SIDEWALK + BANK. Coarse triangles kept around them only touch the bank
# where it already equals the terrain, so the seam is exact.
BANDS = (("asphalt", -math.inf, 0.0), ("sidewalk", 0.0, L.SIDEWALK), ("bank", L.SIDEWALK, math.inf))


def road_field(nfx, nfy):
    """(distance past the asphalt edge, surface height, elevated) arrays on the FINE grid. The distance is
    closed by CORNER_R: dilate, then erode, which fills the inside corners of junctions with a curve."""
    a = np.full((nfy + 1, nfx + 1), 1e3)
    s = np.zeros_like(a)
    elev = np.zeros(a.shape, bool)
    for j in range(nfy + 1):
        for i in range(nfx + 1):
            sample = L.road_sample((i * FINE, j * FINE))
            if sample:
                a[j, i], s[j, i], elev[j, i] = sample
    r = CORNER_R
    # Distance to the eroded-away region {a >= r}: exact on its rim, carried inward by grid steps.
    seed = np.where(a >= r, 0.0, np.where(r - a < 1.5 * FINE, r - a, np.inf))
    reach = math.ceil((r + 3) * math.sqrt(2) / FINE)
    far = np.full_like(seed, np.inf)
    out = seed.copy()
    for dj in range(-reach, reach + 1):
        for di in range(-reach, reach + 1):
            step = math.hypot(di, dj) * FINE
            if step > reach * FINE:
                continue
            shifted = far.copy()
            shifted[max(0, dj):a.shape[0] + min(0, dj), max(0, di):a.shape[1] + min(0, di)] = \
                seed[max(0, -dj):a.shape[0] - max(0, dj), max(0, -di):a.shape[1] - max(0, di)]
            np.minimum(out, shifted + step, out=out)
    closed = np.where((a > -3) & (a < r), np.minimum(a, r - out), a)
    return closed, s, elev


def coarse_at_fine(heights, nfx, nfy):
    """The coarse terrain surface (same anti-diagonal split) at every fine grid vertex."""
    k = STEP // FINE
    ci = np.minimum(np.arange(nfx + 1) // k, heights.shape[1] - 2)
    cj = np.minimum(np.arange(nfy + 1) // k, heights.shape[0] - 2)
    fx = (np.arange(nfx + 1) - ci * k) / k
    fy = (np.arange(nfy + 1) - cj * k) / k
    CI, CJ = np.meshgrid(ci, cj)
    FX, FY = np.meshgrid(fx, fy)
    h00, h10, h01, h11 = heights[CJ, CI], heights[CJ, CI + 1], heights[CJ + 1, CI], heights[CJ + 1, CI + 1]
    return np.where(FX + FY <= 1, h00 + (h10 - h00) * FX + (h01 - h00) * FY,
                    h11 + (h01 - h11) * (1 - FX) + (h10 - h11) * (1 - FY))


class FinePoint:
    """A fine grid vertex or a band crossing on a fine triangle edge, with what the bands need."""
    __slots__ = ("key", "xy", "a", "s", "c", "deck")

    def __init__(self, key, xy, a, s, c, deck):
        self.key, self.xy, self.a, self.s, self.c, self.deck = key, xy, a, s, c, deck

    def height(self, band):
        if band == "asphalt":
            return self.s
        if band == "sidewalk" or self.a <= L.SIDEWALK and not self.deck:
            return self.s + L.CURB_H
        if self.deck:  # bridge over water: open underneath, the bed keeps its height
            return self.c
        t = L.smoothstep((self.a - L.SIDEWALK) / L.BANK)
        return self.s + L.CURB_H + (self.c - self.s - L.CURB_H) * t


def crossing(p, q, level):
    t = (level - p.a) / (q.a - p.a)
    lerp = lambda u, v: u + (v - u) * t
    key = ("x",) + tuple(sorted((p.key, q.key))) + (level,)
    return FinePoint(key, (lerp(p.xy[0], q.xy[0]), lerp(p.xy[1], q.xy[1])), level, lerp(p.s, q.s), lerp(p.c, q.c),
                     p.deck and q.deck)


def band_poly(tri, lo, hi):
    """The part of a triangle where lo <= a < hi: in-band corners and edge crossings, in boundary order."""
    out = []
    for k in range(3):
        p, q = tri[k], tri[(k + 1) % 3]
        if lo <= p.a < hi:
            out.append(p)
        cuts = [level for level in (lo, hi) if math.isfinite(level) and (p.a - level) * (q.a - level) < 0]
        out += sorted((crossing(p, q, level) for level in cuts), key=lambda x: abs(x.a - p.a))
    return out if len(out) >= 3 else None


def level_segment(tri, level):
    """The two points where `level` crosses the triangle, or None."""
    pts = [crossing(p, q, level) for p, q in zip(tri, tri[1:] + tri[:1]) if (p.a - level) * (q.a - level) < 0]
    return pts if len(pts) == 2 else None


def build_ground(sidewalks, lines):
    """Terrain meshes by surface class, ground roads (road-col), their sidewalks + curbs (into `sidewalks`)
    and a glow line along each curb's top edge (into `lines`)."""
    nx, ny = L.W // STEP, L.H // STEP
    nfx, nfy = L.W // FINE, L.H // FINE
    heights = np.array([[L.ground_height((i * STEP, j * STEP)) for i in range(nx + 1)] for j in range(ny + 1)])
    a, s, elev = road_field(nfx, nfy)
    a[np.isin(a, [0.0, L.SIDEWALK])] += 1e-4  # grid-aligned edges sit exactly on a level, which band_poly can't split
    c = coarse_at_fine(heights, nfx, nfy)
    s = np.where(a < 1e3, s, c)
    terrain, road, decks = {}, MeshBuffer(), MeshBuffer()
    k = STEP // FINE
    corner = np.add.outer(np.arange(k + 1), np.arange(k + 1))  # u + v inside one coarse cell
    halves = (corner <= k, corner >= k)  # fine vertices of the coarse triangles (a, b, d) and (b, c, d)
    deck_water = {}

    def fine_point(i, j):
        key = (i, j)
        if key not in deck_water:
            deck_water[key] = bool(elev[j, i]) and L.is_water((i * FINE, j * FINE))
        return FinePoint(key, (i * FINE, j * FINE), a[j, i], s[j, i], c[j, i], deck_water[key])

    def emit(buf, pts, band, height=None):
        ids = tuple(buf.vert(p.key + (band,), to_blender(*p.xy, p.height(band) if height is None else height(p))) for p in pts)
        buf.face(face_up(ids, buf.verts))

    def emit_fine(tri):
        centre = (sum(p.xy[0] for p in tri) / 3, sum(p.xy[1] for p in tri) / 3)
        ground = terrain.setdefault(L.surface_class(centre), MeshBuffer())
        over_water = all(p.deck for p in tri)
        if over_water:  # the bed under a bridge, the deck's underside, and its edges for the abutments
            emit(ground, tri, "bed", lambda p: p.c)
            under = band_poly(tri, -math.inf, L.SIDEWALK)
            if under:  # faces down
                cos = [to_blender(*p.xy, p.s - DECK_SKIRT) for p in under]
                decks.quad([cos[n] for n in face_up(tuple(range(len(cos))), cos)][::-1], up=False)
            for p, q in zip(tri, tri[1:] + tri[:1]):
                deck_edges.setdefault(tuple(sorted((p.key, q.key))), []).append((p, q))
        for band, lo, hi in BANDS:
            if band == "bank" and over_water:
                continue
            poly = band_poly(tri, lo, hi)
            if poly:
                emit({"asphalt": road, "sidewalk": sidewalks, "bank": ground}[band], poly, band)
        curb = level_segment(tri, 0.0)
        if curb:  # one-sided, facing the asphalt (the lowest corner)
            low = min(tri, key=lambda p: p.a).xy
            (x0, y0), (x1, y1) = curb[0].xy, curb[1].xy
            if (x1 - x0) * (low[1] - y0) - (y1 - y0) * (low[0] - x0) < 0:
                curb.reverse()
            sidewalks.quad([to_blender(*curb[0].xy, curb[0].s), to_blender(*curb[1].xy, curb[1].s),
                            to_blender(*curb[1].xy, curb[1].s + L.CURB_H), to_blender(*curb[0].xy, curb[0].s + L.CURB_H)], up=False)
            # The asphalt is left of curb[0] -> curb[1] now, so the glow line steps right, onto the sidewalk
            (x0, y0), (x1, y1) = curb[0].xy, curb[1].xy
            ln = math.dist(curb[0].xy, curb[1].xy) or 1.0
            inward = ((y1 - y0) / ln * LINE_W, -(x1 - x0) / ln * LINE_W)
            top = [(p.xy, p.s + L.CURB_H + LINE_LIFT) for p in curb]
            lines.quad([to_blender(*xy, h) for xy, h in top] +
                       [to_blender(xy[0] + inward[0], xy[1] + inward[1], h) for xy, h in reversed(top)])
        edge = level_segment(tri, L.SIDEWALK) if over_water else None
        if edge:
            top = [to_blender(*p.xy, p.s + L.CURB_H) for p in edge]
            decks.wall(lowered(top, DECK_SKIRT), top)

    deck_edges = {}
    for j in range(ny):
        for i in range(nx):
            block = a[j * k:(j + 1) * k + 1, i * k:(i + 1) * k + 1]
            corners = ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))
            for half, tri in zip(halves, ((0, 1, 3), (1, 2, 3))):
                if block[half].min() >= L.SIDEWALK + L.BANK:  # nothing built within reach: plain terrain
                    pts = [corners[n] for n in tri]
                    centre = (sum(p[0] for p in pts) * STEP / 3, sum(p[1] for p in pts) * STEP / 3)
                    buf = terrain.setdefault(L.surface_class(centre), MeshBuffer())
                    ids = tuple(buf.vert(p, to_blender(p[0] * STEP, p[1] * STEP, heights[p[1], p[0]])) for p in pts)
                    buf.face(face_up(ids, buf.verts))
                    continue
                for v in range(k):
                    for u in range(k):
                        fi, fj = i * k + u, j * k + v
                        for t in _fine_tris(u, v, k, half is halves[0]):
                            emit_fine([fine_point(fi + du, fj + dv) for du, dv in t])
    # Abutments: where a deck over water meets land, a wall from its underside down past the bed hides the
    # hollow under the road on land. Deck edges seen once are the region's rim; those under the road are its ends.
    for (p, q), *more in deck_edges.values():
        if not more and p.a < L.SIDEWALK and q.a < L.SIDEWALK:
            decks.wall([to_blender(*v.xy, v.c - 1) for v in (p, q)], [to_blender(*v.xy, v.s - DECK_SKIRT) for v in (p, q)])
    names = {"grass": "terrain-col", "sand": "sand-col", "seabed": "seabed"}
    for cls, buf in terrain.items():
        add_mesh(names[cls], buf, [cls])
    add_mesh("road-col", road, ["road"])
    return decks


def _fine_tris(u, v, k, upper):
    """Fine triangles of fine cell (u, v) inside the coarse triangle (upper = (a, b, d), else (b, c, d)),
    as vertex offsets. Both grids split along the anti-diagonal, so the fine ones tile the coarse exactly."""
    out = []
    if (u + v <= k - 1) == upper:
        out.append(((0, 0), (1, 0), (0, 1)))
    if (u + v <= k - 2) == upper:
        out.append(((1, 0), (1, 1), (0, 1)))
    return out


def build_lines(lines):
    """Glow lines on two-way roads: a solid centre divider and dashed lane lines halfway to each curb,
    broken wherever another road comes within its curb (junctions)."""
    for rd in L.ROADS:
        if rd["kind"] not in ("ring", "street", "hill"):
            continue
        hw = L.HALF_WIDTH[rd["kind"]]
        centre = densify(rd["pts"], 2)
        for off, dashed in ((0.0, False), (hw / 2, True), (-hw / 2, True)):
            line = offset(centre, off) if off else centre
            left, right = offset(line, LINE_W / 2), offset(line, -LINE_W / 2)
            acc = 0.0
            for k in range(len(line) - 1):
                step = math.dist(line[k], line[k + 1])
                on = not dashed or acc % sum(LANE_DASH) < LANE_DASH[0]
                acc += step
                if not on or any(L.roads_within(p, 1.0) > 1 for p in (line[k], line[k + 1])):
                    continue
                h0, h1 = (L.road_sample(p)[1] + LINE_LIFT for p in (line[k], line[k + 1]))
                lines.quad([to_blender(*left[k], h0), to_blender(*right[k], h0), to_blender(*right[k + 1], h1), to_blender(*left[k + 1], h1)])
    add_mesh("road-lines", lines, ["road_line"])


# ---------------- elevated roads ----------------
def skirted_strip(buf, rows, skirt_edges=True):
    """Surface from cross-section rows (each a list of 3D points, same length), skirts on its two edges."""
    for r0, r1 in zip(rows, rows[1:]):
        for c in range(len(r0) - 1):
            buf.quad([r0[c], r0[c + 1], r1[c + 1], r1[c]])
    if skirt_edges:
        for side in (0, -1):
            edge = [row[side] for row in rows]
            buf.wall(lowered(edge, SKIRT), edge)


def halfway(prof):
    """Profile samples with a midpoint between each pair (2 m spacing); elevated if either end is."""
    out = []
    for a, b in zip(prof, prof[1:]):
        out.append(a)
        out.append(tuple((a[i] + b[i]) / 2 for i in range(3)) + (a[3] or b[3], (a[4] + b[4]) / 2))
    return out + [prof[-1]]


def runs(segments):
    """Group sorted segment indices into consecutive runs: [(first, last), ...]."""
    out = []
    for m in segments:
        if out and out[-1][1] == m - 1:
            out[-1][1] = m
        else:
            out.append([m, m])
    return out


def deck_walls(buf, left, right, prof, a, b, lift):
    """Thin walls on both deck edges between samples a..b, standing `lift` above the profile."""
    for side, inward in ((left, -1), (right, 1)):
        outer = side[a:b + 1]
        inner = offset(outer, inward * WALL_T)
        hs = [prof[k][2] + lift for k in range(a, b + 1)]
        bottom_o = [to_blender(*p, h) for p, h in zip(outer, hs)]
        top_o = [to_blender(*p, h + WALL_H) for p, h in zip(outer, hs)]
        top_i = [to_blender(*p, h + WALL_H) for p, h in zip(inner, hs)]
        bottom_i = [to_blender(*p, h) for p, h in zip(inner, hs)]
        buf.wall(bottom_o, top_o)
        buf.wall(bottom_i, top_i)
        for k in range(len(outer) - 1):
            buf.quad([top_o[k], top_o[k + 1], top_i[k + 1], top_i[k]])


def build_roads(decks):
    """Walls along long bridges (their surface is in build_ground), at the sidewalk's outer edge."""
    for rd in L.ROADS:
        if rd["kind"] not in L.HALF_WIDTH:
            continue
        hw = L.HALF_WIDTH[rd["kind"]]
        prof = halfway(L.PROFILES[rd["name"]])
        xy = [(x, y) for x, y, *_rest in prof]
        segs = range(len(prof) - 1)
        on_deck = lambda m: prof[m][3] or prof[m + 1][3]
        left, right = offset(xy, hw + L.SIDEWALK), offset(xy, -hw - L.SIDEWALK)
        for a, b in runs([m for m in segs if on_deck(m)]):
            span = [m for m in range(a, b + 1) if L.is_water(xy[m])]  # a bridge's ramps don't count
            if sum(math.dist(xy[m], xy[m + 1]) for m in span) > WALL_MIN_SPAN:
                deck_walls(decks, left, right, prof, a, b + 1, L.CURB_H)
    add_mesh("bridge-col", decks, ["bridge"])


# ---------------- spillway, track barriers ----------------
SPILL_OFFSETS = [-L.SPILL_LIP] + list(range(-L.SPILL_RIM, -9)) + list(range(10, L.SPILL_RIM + 1)) + [L.SPILL_LIP]


def build_concrete(buf):
    """Spillway, into `buf` (which already holds the sidewalks)."""
    s_acc, samples = 0.0, []  # (point, arc length) from the drop-in to the falls
    for k, p in enumerate(L.SPILL_DENSE):
        if k:
            s_acc += math.dist(L.SPILL_DENSE[k - 1], p)
        if s_acc >= L.SPILL_START:
            samples.append((p, s_acc))
    xy = [p for p, _s in samples]
    sides = {o: offset(xy, -o) for o in SPILL_OFFSETS}  # left to right
    rows = [[to_blender(*sides[o][m], L.spill_cross(abs(o), s)) for o in SPILL_OFFSETS]
            for m, (_p, s) in enumerate(samples)]
    skirted_strip(buf, rows)
    buf.wall(lowered(rows[0], SKIRT), rows[0])  # top of the drop-in
    lip = rows[-1]
    buf.wall([(x, y, L.SEA) for x, y, _z in lip], lip)  # the waterfall face
    add_mesh("concrete-col", buf, ["concrete"])


def build_guardrails():
    """Rails along hill roads where the ground beside the sidewalk falls away steeply, broken at junctions,
    bridges and the spillway."""
    buf = MeshBuffer()
    for rd in L.ROADS:
        if rd["kind"] != "hill":
            continue
        centre = densify(rd["pts"], 2)
        edge_off = L.HALF_WIDTH["hill"] + L.SIDEWALK
        for side in (1, -1):
            edge, look = offset(centre, side * edge_off), offset(centre, side * (edge_off + GUARD_LOOK))
            tops = []  # sidewalk top height per edge point, None where there's no rail
            for p, q in zip(edge, look):
                sample = L.road_sample(p)
                spill = L.spill_at(p)
                h = sample[1] + L.CURB_H
                on = (sample[0] >= L.SIDEWALK - 0.5 and L.roads_within(p, L.SIDEWALK + L.BANK) == 1
                      and not L.is_water(p) and not (spill and spill[0] < L.SPILL_LIP + 4)
                      and h - L.ground_height(q) > GUARD_DROP)
                tops.append(h if on else None)
            for a, b in runs([k for k in range(len(edge) - 1) if tops[k] is not None and tops[k + 1] is not None]):
                if plen(edge[a:b + 2]) < GUARD_MIN:
                    continue
                outer = edge[a:b + 2]
                inner = offset(outer, -side * GUARD_T)
                hs = tops[a:b + 2]
                for line in (outer, inner):
                    buf.wall([to_blender(*xy, h - SKIRT) for xy, h in zip(line, hs)],
                             [to_blender(*xy, h + GUARD_H) for xy, h in zip(line, hs)])
                for k in range(len(outer) - 1):
                    buf.quad([to_blender(*outer[k], hs[k] + GUARD_H), to_blender(*outer[k + 1], hs[k + 1] + GUARD_H),
                              to_blender(*inner[k + 1], hs[k + 1] + GUARD_H), to_blender(*inner[k], hs[k] + GUARD_H)])
    add_mesh("guardrail-col", buf, ["bridge"])


def build_barriers():
    """Red/white walls either side of the island track, broken where another road joins it and in front
    of gas stations."""
    buf = MeshBuffer()
    track = L.road_named("island-track")
    hw = L.HALF_WIDTH["track"]
    others = [rd for rd in L.ROADS if rd is not track and rd["kind"] in L.HALF_WIDTH
              and any(L.pip(p, L.ISLAND) for p in rd["pts"])]
    line = densify(track["pts"], BARRIER_STRIPE)

    def clear(p):
        return (dist_line(p, track["pts"]) > hw + BARRIER_OFF - 0.5  # another leg of the track isn't closer
                and all(dist_line(p, rd["pts"]) > L.HALF_WIDTH[rd["kind"]] + BARRIER_OFF for rd in others)
                and all(math.dist(p, gas) > GAS_GAP for gas, _c, _s in L.GAS_STATIONS.values())
                and not L.is_water(p))

    for d in (hw + BARRIER_OFF, -(hw + BARRIER_OFF)):
        outer, inner = offset(line, d), offset(line, d - math.copysign(BARRIER_T, d))
        for k in range(len(line) - 1):
            if not (clear(outer[k]) and clear(outer[k + 1])):
                continue
            hs = [L.ground_height(outer[k]), L.ground_height(outer[k + 1])]
            mat = k % 2
            for side in (outer, inner):
                bottom = [to_blender(*side[k], hs[0] - SKIRT), to_blender(*side[k + 1], hs[1] - SKIRT)]
                top = [to_blender(*side[k], hs[0] + BARRIER_H), to_blender(*side[k + 1], hs[1] + BARRIER_H)]
                buf.wall(bottom, top, mat)
            buf.quad([to_blender(*outer[k], hs[0] + BARRIER_H), to_blender(*outer[k + 1], hs[1] + BARRIER_H),
                      to_blender(*inner[k + 1], hs[1] + BARRIER_H), to_blender(*inner[k], hs[0] + BARRIER_H)], mat)
    add_mesh("barrier-col", buf, ["barrier_red", "barrier_white"])


# ---------------- water ----------------
def build_water():
    m = 400  # sea plane margin past the map edge
    sea = MeshBuffer()
    sea.quad([to_blender(-m, -m, L.SEA), to_blender(L.W + m, -m, L.SEA),
              to_blender(L.W + m, L.H + m, L.SEA), to_blender(-m, L.H + m, L.SEA)])
    cx, cy, rx, ry = L.POND
    ring = [to_blender(cx + rx * math.cos(a / 32 * math.tau), cy + ry * math.sin(a / 32 * math.tau), L.POND_SURF) for a in range(32)]
    centre = len(sea.verts)
    sea.verts += [to_blender(cx, cy, L.POND_SURF)] + ring
    for a in range(32):
        sea.face(face_up((centre, centre + 1 + a, centre + 1 + (a + 1) % 32), sea.verts))
    add_mesh("water-deep", sea, ["water"])

    # spillway low-flow channel, fanning out over the flat bed before the lip, + the waterfall sheet
    flow = MeshBuffer()
    s_acc, pts, widths = 0.0, [], []
    for a, b in zip(L.SPILL_DENSE, L.SPILL_DENSE[1:]):
        s_acc += math.dist(a, b)
        if s_acc >= L.SPILL_START and L.spill_bed(s_acc) <= L.POND_SURF:  # leaves the dam face at pond level
            pts.append((b, L.spill_bed(s_acc) + 0.35))
            widths.append(FLOW_W + (FALLS_W - FLOW_W) * L.smoothstep((s_acc - (L.SPILL_LEN - FALLS_FAN)) / FALLS_FAN))
    xy = [p for p, _h in pts]
    unit = offset(xy, 1)
    left, right = ([(x + (ux - x) * w * side, y + (uy - y) * w * side) for (x, y), (ux, uy), w in zip(xy, unit, widths)]
                   for side in (1, -1))
    for k in range(len(pts) - 1):
        flow.quad([to_blender(*left[k], pts[k][1]), to_blender(*right[k], pts[k][1]),
                   to_blender(*right[k + 1], pts[k + 1][1]), to_blender(*left[k + 1], pts[k + 1][1])])
    (lx, ly), (rx2, ry2), top = left[-1], right[-1], pts[-1][1]
    flow.wall([to_blender(lx, ly, L.SEA), to_blender(rx2, ry2, L.SEA)], [to_blender(lx, ly, top), to_blender(rx2, ry2, top)])
    add_mesh("water-shallow", flow, ["water"])


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sidewalks, lines = MeshBuffer(), MeshBuffer()
    build_roads(build_ground(sidewalks, lines))
    build_lines(lines)
    build_concrete(sidewalks)
    build_barriers()
    build_guardrails()
    build_water()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    bpy.ops.export_scene.gltf(filepath=GLB_PATH, export_format="GLB")
    print("wrote", os.path.relpath(BLEND_PATH, L.REPO), "and", os.path.relpath(GLB_PATH, L.REPO))


main()
