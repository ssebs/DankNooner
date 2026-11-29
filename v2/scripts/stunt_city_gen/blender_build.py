"""Build the StuntCity terrain + road meshes from layout.py into StuntCity2.blend and StuntCity2.glb.

    blender -b --factory-startup --python blender_build.py

Objects use Godot's import suffixes: `-col` gets a trimesh StaticBody. Terrain carries the driving
collision (flattened under roads); the terrain under roads is its own `roadbed-col` so the level can
keep grass/sand on the unstable layer and roads stable. Road ribbons are visual and drape just above
it, except elevated spans (bridges, flyover), which go in `bridge-col`. Water has no collision, so deep
water sinks you to the killbox (shallow-water lowsides: MAP_REWORK Phase 1).
"""
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layout as L  # noqa: E402
from geom import offset  # noqa: E402

OUT_DIR = os.path.join(L.REPO, "levels", "assets", "map_terrain_mine")
BLEND_PATH = os.path.join(OUT_DIR, "StuntCity2.blend")
GLB_PATH = os.path.join(OUT_DIR, "StuntCity2.glb")
STEP = 4             # terrain grid resolution (m)
ROAD_LIFT = 0.08     # visual road ribbons drape this far above the terrain
DECK_SKIRT = 1.2     # bridge decks get side faces this deep

COLORS = {
    "grass": (0.29, 0.54, 0.23), "sand": (0.79, 0.64, 0.42), "concrete": (0.62, 0.62, 0.60),
    "seabed": (0.16, 0.29, 0.42), "road": (0.17, 0.17, 0.17), "bridge": (0.36, 0.36, 0.37),
    "water": (0.18, 0.37, 0.56),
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


def add_mesh(name, verts, faces, mat_name):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    mesh.materials.append(material(mat_name))
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


class MeshBuffer:
    """Collects quads with shared-vertex reuse per mesh."""

    def __init__(self):
        self.verts, self.faces, self.index = [], [], {}

    def vert(self, key, co):
        if key not in self.index:
            self.index[key] = len(self.verts)
            self.verts.append(co)
        return self.index[key]

    def quad(self, cos):
        base = len(self.verts)
        self.verts += cos
        self.faces.append(face_up(tuple(range(base, base + len(cos))), self.verts))


def build_terrain():
    nx, ny = L.W // STEP, L.H // STEP
    heights = [[L.ground_height((i * STEP, j * STEP)) for i in range(nx + 1)] for j in range(ny + 1)]
    buffers = {}
    for j in range(ny):
        for i in range(nx):
            cls = L.surface_class(((i + 0.5) * STEP, (j + 0.5) * STEP))
            buf = buffers.setdefault(cls, MeshBuffer())
            ids = tuple(buf.vert((ii, jj), to_blender(ii * STEP, jj * STEP, heights[jj][ii]))
                        for ii, jj in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)))
            buf.faces.append(face_up(ids, buf.verts))
    names = {"grass": "terrain-col", "sand": "sand-col", "concrete": "concrete-col", "seabed": "seabed",
             "roadbed": "roadbed-col"}
    for cls, buf in buffers.items():
        add_mesh(names[cls], buf.verts, buf.faces, "grass" if cls == "roadbed" else cls)  # hidden under the ribbons


def build_roads():
    ribbons, decks = MeshBuffer(), MeshBuffer()
    for rd in L.ROADS:
        if rd["kind"] not in L.HALF_WIDTH:
            continue
        prof = L.PROFILES[rd["name"]]
        hw = L.HALF_WIDTH[rd["kind"]]
        xy = [(x, y) for x, y, *_rest in prof]
        left, right = offset(xy, hw), offset(xy, -hw)
        # On the ground the ribbon drapes over the terrain (which already carries the road surface,
        # including where it bends to meet another road), split every ~4 m across so it can follow.
        cols = max(1, math.ceil(2 * hw / STEP))
        strips = [offset(xy, hw - 2 * hw * c / cols) for c in range(cols + 1)]
        for k in range(len(prof) - 1):
            h0, h1 = prof[k][2], prof[k + 1][2]
            if not (prof[k][3] or prof[k + 1][3]):
                for c in range(cols):
                    quad = (strips[c][k], strips[c + 1][k], strips[c + 1][k + 1], strips[c][k + 1])
                    ribbons.quad([to_blender(*p, L.ground_height(p) + ROAD_LIFT) for p in quad])
                continue
            if rd["layer"] and L.FLYOVER_GAP[0] < (prof[k][0] + prof[k + 1][0]) / 2 < L.FLYOVER_GAP[1]:
                continue  # the unfinished section
            top = [to_blender(*left[k], h0), to_blender(*right[k], h0),
                   to_blender(*right[k + 1], h1), to_blender(*left[k + 1], h1)]
            decks.quad(top)
            for side in (left, right):
                decks.quad([to_blender(*side[k], h0), to_blender(*side[k + 1], h1),
                            to_blender(*side[k + 1], h1 - DECK_SKIRT), to_blender(*side[k], h0 - DECK_SKIRT)])
    add_mesh("road", ribbons.verts, ribbons.faces, "road")
    add_mesh("bridge-col", decks.verts, decks.faces, "bridge")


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
        sea.faces.append(face_up((centre, centre + 1 + a, centre + 1 + (a + 1) % 32), sea.verts))
    add_mesh("water-deep", sea.verts, sea.faces, "water")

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
    fall = [to_blender(lx, ly, top), to_blender(rx2, ry2, top), to_blender(rx2, ry2, L.SEA), to_blender(lx, ly, L.SEA)]
    base = len(flow.verts)
    flow.verts += fall
    flow.faces.append((base, base + 1, base + 2, base + 3))
    add_mesh("water-shallow", flow.verts, flow.faces, "water")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_terrain()
    build_roads()
    build_water()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    bpy.ops.export_scene.gltf(filepath=GLB_PATH, export_format="GLB")
    print("wrote", os.path.relpath(BLEND_PATH, L.REPO), "and", os.path.relpath(GLB_PATH, L.REPO))


main()
