"""Build the StuntCity terrain + road meshes from layout.py into StuntCity2.blend and StuntCity2.glb.

    blender -b --factory-startup --python blender_build.py

Objects use Godot's import suffixes: `-col` gets a trimesh StaticBody. The terrain is a STEP grid like the
old StuntCity's (vertices only move up/down, heights snapped by layout.py), split into triangles along the
anti-diagonal so 45° shores stay clean. Everything built (roads, bridge decks, spillway, bowl, track
barriers) is its own mesh at exact heights, with skirts down past the terrain that layout.py holds under
them. The level keeps grass/sand on the unstable collision layer, built surfaces on the default one. Water
has no collision, so deep water sinks you to the killbox (shallow-water lowsides: MAP_REWORK Phase 1).
"""
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layout as L  # noqa: E402
from geom import densify, dist_line, offset  # noqa: E402

OUT_DIR = os.path.join(L.REPO, "levels", "assets", "map_terrain_mine")
BLEND_PATH = os.path.join(OUT_DIR, "StuntCity2.blend")
GLB_PATH = os.path.join(OUT_DIR, "StuntCity2.glb")
STEP = 8             # terrain grid (m), a quarter of the 32 m prop tile
ROAD_STEP = 2        # along-road spacing of road meshes, so curves stay smooth
SKIRT = 1.5          # built surfaces' side faces reach this far down, past the terrain under them
DECK_SKIRT = 1.2     # bridge decks get side faces this deep
WALL_H, WALL_T = 1.0, 0.4          # walls along long bridge decks
WALL_MIN_SPAN = 60                 # m; shorter decks (canal humps) stay open for jumps
PILLAR_EVERY, PILLAR_W = 32, 1.2   # flyover pillars, either side of the street under it
BARRIER_OFF, BARRIER_H, BARRIER_T = 6, 1.2, 0.4  # island track barriers: metres past the track edge
BARRIER_STRIPE = 4

COLORS = {
    "grass": (0.29, 0.54, 0.23), "sand": (0.79, 0.64, 0.42), "concrete": (0.62, 0.62, 0.60),
    "seabed": (0.16, 0.29, 0.42), "road": (0.17, 0.17, 0.17), "bridge": (0.36, 0.36, 0.37),
    "water": (0.18, 0.37, 0.56), "barrier_red": (0.75, 0.12, 0.12), "barrier_white": (0.9, 0.9, 0.9),
}


def to_blender(px, py, h):
    """Map metres -> Blender (Z up). glTF export turns this into Godot (x, h, z) with the layout offset."""
    gx, _, gz = L.to_godot(px, py, h)
    return (gx, -gz, h)


def material(name):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.diffuse_color = (*COLORS[name], 1.0)
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*COLORS[name], 1.0)
    return mat


def face_up(face, verts):
    """Order a polygon so its normal points up (+Z)."""
    a, b, c = (verts[i] for i in face[:3])
    nz = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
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


# ---------------- terrain ----------------
def build_terrain():
    nx, ny = L.W // STEP, L.H // STEP
    heights = [[L.ground_height((i * STEP, j * STEP)) for i in range(nx + 1)] for j in range(ny + 1)]
    buffers = {}
    for j in range(ny):
        for i in range(nx):
            a, b, c, d = (i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)
            for tri in ((a, b, d), (b, c, d)):
                centre = (sum(k[0] for k in tri) * STEP / 3, sum(k[1] for k in tri) * STEP / 3)
                buf = buffers.setdefault(L.surface_class(centre), MeshBuffer())
                ids = tuple(buf.vert(k, to_blender(k[0] * STEP, k[1] * STEP, heights[k[1]][k[0]])) for k in tri)
                buf.face(face_up(ids, buf.verts))
    names = {"grass": "terrain-col", "sand": "sand-col", "seabed": "seabed"}
    for cls, buf in buffers.items():
        add_mesh(names[cls], buf, [cls])


# ---------------- roads ----------------
def road_h(p):
    """Road surface height: one function for every ground road, so meshes meeting at a junction agree."""
    return L.apply_roads(p, L.shaped(p))


def skirted_strip(buf, rows, skirt_edges=True):
    """Surface from cross-section rows (each a list of 3D points, same length), skirts on its two edges."""
    for r0, r1 in zip(rows, rows[1:]):
        for c in range(len(r0) - 1):
            buf.quad([r0[c], r0[c + 1], r1[c + 1], r1[c]])
    if skirt_edges:
        for side in (0, -1):
            edge = [row[side] for row in rows]
            buf.wall(lowered(edge, SKIRT), edge)


def disc(buf, centre, radius, height_fn, segments=24):
    """Flat-ish patch (junction, cul-de-sac bulb) following height_fn, skirted at the rim."""
    ring = [(centre[0] + radius * math.cos(a / segments * math.tau), centre[1] + radius * math.sin(a / segments * math.tau))
            for a in range(segments + 1)]
    rim = [to_blender(*p, height_fn(p)) for p in ring]
    mid = to_blender(*centre, height_fn(centre))
    for a in range(segments):
        buf.quad([mid, rim[a], rim[a + 1]])
    buf.wall(lowered(rim, SKIRT), rim)


def halfway(prof):
    """Profile samples with a midpoint between each pair (ROAD_STEP spacing); elevated if either end is."""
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


def deck_walls(buf, left, right, prof, a, b):
    """Thin walls on both deck edges between samples a..b."""
    for side, inward in ((left, -1), (right, 1)):
        outer = side[a:b + 1]
        inner = offset(outer, inward * WALL_T)
        hs = [prof[k][2] for k in range(a, b + 1)]
        bottom_o = [to_blender(*p, h) for p, h in zip(outer, hs)]
        top_o = [to_blender(*p, h + WALL_H) for p, h in zip(outer, hs)]
        top_i = [to_blender(*p, h + WALL_H) for p, h in zip(inner, hs)]
        bottom_i = [to_blender(*p, h) for p, h in zip(inner, hs)]
        buf.wall(bottom_o, top_o)
        buf.wall(bottom_i, top_i)
        for k in range(len(outer) - 1):
            buf.quad([top_o[k], top_o[k + 1], top_i[k + 1], top_i[k]])


def flyover_pillars(buf, prof, hw):
    """Square pillars under the flyover deck, just outside the street beneath it."""
    xy = [(x, y) for x, y, *_rest in prof]
    sides = (offset(xy, hw), offset(xy, -hw))
    acc = PILLAR_EVERY / 2
    for k in range(1, len(prof)):
        acc += math.dist(xy[k - 1], xy[k])
        if acc < PILLAR_EVERY:
            continue
        acc = 0.0
        top = prof[k][2] - DECK_SKIRT
        if top - L.ground_height(xy[k]) < 3 or L.FLYOVER_GAP[0] < xy[k][0] < L.FLYOVER_GAP[1]:
            continue  # ramps and the unfinished section
        for p in (sides[0][k], sides[1][k]):
            bottom = L.ground_height(p) - SKIRT
            s = PILLAR_W / 2
            corners = [(p[0] - s, p[1] - s), (p[0] + s, p[1] - s), (p[0] + s, p[1] + s), (p[0] - s, p[1] + s), (p[0] - s, p[1] - s)]
            buf.wall([to_blender(*c, bottom) for c in corners], [to_blender(*c, top) for c in corners])


def build_roads():
    ribbons, decks = MeshBuffer(), MeshBuffer()
    for rd in L.ROADS:
        if rd["kind"] not in L.HALF_WIDTH:
            continue
        hw = L.HALF_WIDTH[rd["kind"]]
        prof = halfway(L.PROFILES[rd["name"]])
        xy = [(x, y) for x, y, *_rest in prof]
        cols = max(1, math.ceil(2 * hw / 4))  # ~4 m across, so the surface can follow a crowned junction
        strips = [offset(xy, hw - 2 * hw * c / cols) for c in range(cols + 1)]
        left, right = strips[0], strips[-1]
        segs = range(len(prof) - 1)
        on_deck = lambda m: prof[m][3] or prof[m + 1][3]
        # Ground runs follow the shared road surface.
        for a, b in runs([m for m in segs if not on_deck(m)]):
            skirted_strip(ribbons, [[to_blender(*s[m], road_h(s[m])) for s in strips] for m in range(a, b + 2)])
        # Decks follow the profile, skirted underneath; long spans get walls.
        unfinished = lambda m: rd["layer"] and L.FLYOVER_GAP[0] < (xy[m][0] + xy[m + 1][0]) / 2 < L.FLYOVER_GAP[1]
        for a, b in runs([m for m in segs if on_deck(m) and not unfinished(m)]):
            for m in range(a, b + 1):
                h0, h1 = prof[m][2], prof[m + 1][2]
                decks.quad([to_blender(*left[m], h0), to_blender(*right[m], h0), to_blender(*right[m + 1], h1), to_blender(*left[m + 1], h1)])
                for side in (left, right):
                    decks.quad([to_blender(*side[m], h0), to_blender(*side[m + 1], h1),
                                to_blender(*side[m + 1], h1 - DECK_SKIRT), to_blender(*side[m], h0 - DECK_SKIRT)], up=False)
            if sum(math.dist(xy[m], xy[m + 1]) for m in range(a, b + 1)) > WALL_MIN_SPAN:
                deck_walls(decks, left, right, prof, a, b + 1)
        if rd["layer"]:
            flyover_pillars(decks, prof, hw + PILLAR_W / 2)
    for p in L.junctions():
        hw = max(L.HALF_WIDTH[rd["kind"]] for rd in L.ROADS if rd["kind"] in L.HALF_WIDTH and not rd["layer"]
                 and dist_line(p, rd["pts"]) < 2)
        disc(ribbons, p, hw + 2, road_h)
    for rd in L.ROADS:
        for idx, end in ((0, rd["ends"][0]), (-1, rd["ends"][1])):
            if end == "cul":
                disc(ribbons, rd["pts"][idx], L.HALF_WIDTH[rd["kind"]] + 4, road_h)
    add_mesh("road-col", ribbons, ["road"])
    add_mesh("bridge-col", decks, ["bridge"])


# ---------------- spillway, bowl, track barriers ----------------
SPILL_OFFSETS = [-L.SPILL_LIP] + list(range(-L.SPILL_RIM, -9)) + list(range(10, L.SPILL_RIM + 1)) + [L.SPILL_LIP]


def build_concrete():
    buf = MeshBuffer()
    s_acc, samples = 0.0, []  # (point, arc length) from the drop-in to the falls
    for k, p in enumerate(L.SPILL_DENSE):
        if k:
            s_acc += math.dist(L.SPILL_DENSE[k - 1], p)
        if s_acc >= L.SPILL_START:
            samples.append((p, s_acc))
    xy = [p for p, _s in samples]
    sides = {o: offset(xy, -o) for o in SPILL_OFFSETS}  # left to right
    rows = [[to_blender(*sides[o][m], L.spill_cross(abs(o), L.spill_bed(s))) for o in SPILL_OFFSETS]
            for m, (_p, s) in enumerate(samples)]
    skirted_strip(buf, rows)
    buf.wall(lowered(rows[0], SKIRT), rows[0])  # top of the drop-in
    lip = rows[-1]
    buf.wall([(x, y, L.SEA) for x, y, _z in lip], lip)  # the waterfall face

    radii = [0.0] + [L.BOWL_R - 26 + 22 * i / 11 for i in range(12)] + [L.BOWL_R]
    segs = 48
    rings = [[to_blender(L.BOWL[0] + r * math.cos(a / segs * math.tau), L.BOWL[1] + r * math.sin(a / segs * math.tau), L.bowl_cross(r))
              for a in range(segs + 1)] for r in radii]
    for r0, r1 in zip(rings, rings[1:]):
        for a in range(segs):
            buf.quad([r0[a], r1[a], r1[a + 1], r0[a + 1]])
    buf.wall(lowered(rings[-1], SKIRT), rings[-1])
    add_mesh("concrete-col", buf, ["concrete"])


def build_barriers():
    """Red/white walls either side of the island track, broken where another road joins it."""
    buf = MeshBuffer()
    track = L.road_named("island-track")
    hw = L.HALF_WIDTH["track"]
    others = [rd for rd in L.ROADS if rd is not track and rd["kind"] in L.HALF_WIDTH
              and any(L.pip(p, L.ISLAND) for p in rd["pts"])]
    line = densify(track["pts"], BARRIER_STRIPE)

    def clear(p):
        return (dist_line(p, track["pts"]) > hw + BARRIER_OFF - 0.5  # another leg of the track isn't closer
                and all(dist_line(p, rd["pts"]) > L.HALF_WIDTH[rd["kind"]] + BARRIER_OFF for rd in others)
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

    # spillway low-flow channel + the waterfall sheet at the lip
    flow = MeshBuffer()
    s_acc, pts = 0.0, []
    for a, b in zip(L.SPILL_DENSE, L.SPILL_DENSE[1:]):
        s_acc += math.dist(a, b)
        if s_acc >= L.SPILL_START + 8:
            pts.append((b, L.spill_bed(s_acc) + 0.35))
    xy = [p for p, _h in pts]
    left, right = offset(xy, 3), offset(xy, -3)
    for k in range(len(pts) - 1):
        flow.quad([to_blender(*left[k], pts[k][1]), to_blender(*right[k], pts[k][1]),
                   to_blender(*right[k + 1], pts[k + 1][1]), to_blender(*left[k + 1], pts[k + 1][1])])
    (lx, ly), (rx2, ry2), top = left[-1], right[-1], pts[-1][1]
    flow.wall([to_blender(lx, ly, L.SEA), to_blender(rx2, ry2, L.SEA)], [to_blender(lx, ly, top), to_blender(rx2, ry2, top)])
    add_mesh("water-shallow", flow, ["water"])


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_terrain()
    build_roads()
    build_concrete()
    build_barriers()
    build_water()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    bpy.ops.export_scene.gltf(filepath=GLB_PATH, export_format="GLB")
    print("wrote", os.path.relpath(BLEND_PATH, L.REPO), "and", os.path.relpath(GLB_PATH, L.REPO))


main()
