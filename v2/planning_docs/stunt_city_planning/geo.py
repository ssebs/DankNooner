"""Procedural road-network mockup for the map-1 layout. Writes an HTML fragment for the
brainstorm companion with two densities side by side."""
import math, sys


ISLAND = [(40, 110), (720, 110), (720, 560), (40, 560)]
MAIN = [(830, 110), (1344, 110), (1344, 1152), (0, 1152), (0, 700), (600, 700), (830, 450)]
HILL = (1150, 390, 230, 260)  # cx, cy, rx, ry


def cubic_chain(start, segs, n=24):
    pts = [start]
    p0 = start
    for c1, c2, p3 in segs:
        for i in range(1, n + 1):
            t = i / n
            mt = 1 - t
            x = mt**3 * p0[0] + 3 * mt * mt * t * c1[0] + 3 * mt * t * t * c2[0] + t**3 * p3[0]
            y = mt**3 * p0[1] + 3 * mt * mt * t * c1[1] + 3 * mt * t * t * c2[1] + t**3 * p3[1]
            pts.append((x, y))
        p0 = p3
    return pts


CANAL1 = cubic_chain((1030, 610), [((920, 670), (950, 780), (830, 830)),
                                   ((700, 885), (560, 860), (420, 910)),
                                   ((300, 955), (150, 915), (0, 960))])
CANAL2 = cubic_chain((1344, 965), [((1210, 955), (1160, 1065), (1010, 1080)),
                                   ((920, 1090), (880, 1125), (860, 1152))])
SPILL = cubic_chain((1120, 450), [((1080, 550), (1040, 620), (1015, 710)),
                                  ((990, 810), (1060, 900), (1090, 1010))])
CLIFF = cubic_chain((880, 300), [((900, 200), (1000, 140), (1150, 140)),
                                 ((1250, 140), (1300, 180), (1320, 260))])
TRACK = cubic_chain((120, 200), [((300, 150), (600, 170), (640, 260)),
                                 ((660, 330), (500, 330), (450, 420)),
                                 ((400, 500), (200, 500), (130, 430)),
                                 ((80, 360), (90, 250), (120, 200))])


def pip(p, poly):
    x, y = p
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-9) + xi:
            inside = not inside
        j = i
    return inside


def dist_seg(p, a, b):
    ax, ay = a; bx, by = b; px, py = p
    dx, dy = bx - ax, by - ay
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy + 1e-9)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)


def dist_poly_edge(p, poly):
    return min(dist_seg(p, poly[i], poly[(i + 1) % len(poly)]) for i in range(len(poly)))


def dist_line(p, line):
    return min(dist_seg(p, line[i], line[i + 1]) for i in range(len(line) - 1))


def in_hill(p, s=1.0):
    cx, cy, rx, ry = HILL
    return ((p[0] - cx) / (rx * s)) ** 2 + ((p[1] - cy) / (ry * s)) ** 2 < 1


def on_land(p, inset=34):
    for poly in (ISLAND, MAIN):
        if pip(p, poly) and dist_poly_edge(p, poly) > inset:
            return True
    return False


def clip(line, keep, min_len=70):
    out, cur = [], []
    for p in line:
        if keep(p):
            cur.append(p)
        else:
            if len(cur) > 1:
                out.append(cur)
            cur = []
    if len(cur) > 1:
        out.append(cur)
    return [l for l in out if sum(math.dist(l[i], l[i + 1]) for i in range(len(l) - 1)) >= min_len]


def offset(line, d):
    res = []
    for i, p in enumerate(line):
        a = line[max(0, i - 1)]; b = line[min(len(line) - 1, i + 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        L = math.hypot(tx, ty) + 1e-9
        res.append((p[0] - ty / L * d, p[1] + tx / L * d))
    return res


def extend(line, amount):
    # extend both ends straight, so offsets reach the coast
    (x0, y0), (x1, y1) = line[0], line[1]
    (xa, ya), (xb, yb) = line[-2], line[-1]
    L0 = math.hypot(x1 - x0, y1 - y0); L1 = math.hypot(xb - xa, yb - ya)
    pre = [(x0 - (x1 - x0) / L0 * amount * k / 8, y0 - (y1 - y0) / L0 * amount * k / 8) for k in range(8, 0, -1)]
    post = [(xb + (xb - xa) / L1 * amount * k / 8, yb + (yb - ya) / L1 * amount * k / 8) for k in range(1, 9)]
    return pre + line + post


def resample(line, step):
    out = [line[0]]
    acc = 0
    for i in range(1, len(line)):
        seg = math.dist(line[i - 1], line[i])
        acc += seg
        if acc >= step:
            out.append(line[i]); acc = 0
    return out




def seg_x(p1, p2, p3, p4):
    d = (p2[0] - p1[0]) * (p4[1] - p3[1]) - (p2[1] - p1[1]) * (p4[0] - p3[0])
    if abs(d) < 1e-9:
        return None
    t = ((p3[0] - p1[0]) * (p4[1] - p3[1]) - (p3[1] - p1[1]) * (p4[0] - p3[0])) / d
    u = ((p3[0] - p1[0]) * (p2[1] - p1[1]) - (p3[1] - p1[1]) * (p2[0] - p1[0])) / d
    if 0 <= t <= 1 and 0 <= u <= 1:
        return (p1[0] + t * (p2[0] - p1[0]), p1[1] + t * (p2[1] - p1[1])), math.atan2(p2[1] - p1[1], p2[0] - p1[0])
    return None


def crossings(lines_a, lines_b, same=False):
    pts = []
    for ia, a in enumerate(lines_a):
        a = resample(a, 12)
        for ib, b in enumerate(lines_b):
            if same and ib <= ia:
                continue
            b = resample(b, 12)
            for i in range(len(a) - 1):
                for j in range(len(b) - 1):
                    r = seg_x(a[i], a[i + 1], b[j], b[j + 1])
                    if r:
                        pts.append(r)
    merged = []
    for p, ang in pts:
        if all(math.dist(p, q) > 22 for q, _ in merged):
            merged.append((p, ang))
    return merged


def poly_d(line):
    return "M" + " L".join(f"{x:.0f},{y:.0f}" for x, y in line)


