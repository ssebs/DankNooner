"""2D polyline helpers for the StuntCity generator. Points are (x, y) tuples in map metres."""
import math


def pip(p, poly):
    """Point in polygon (even-odd)."""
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
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy + 1e-9)))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)


def dist_poly_edge(p, poly):
    return min(dist_seg(p, poly[i], poly[(i + 1) % len(poly)]) for i in range(len(poly)))


def dist_line(p, line):
    return min(dist_seg(p, line[i], line[i + 1]) for i in range(len(line) - 1))


def nearest_on_line(p, line):
    """(distance, arc length s) of the closest point on the polyline."""
    best, s_acc, best_s = 1e18, 0.0, 0.0
    for a, b in zip(line, line[1:]):
        dx, dy = b[0] - a[0], b[1] - a[1]
        L2 = dx * dx + dy * dy + 1e-9
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L2))
        d = math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy)
        if d < best:
            best, best_s = d, s_acc + t * math.sqrt(L2)
        s_acc += math.sqrt(L2)
    return best, best_s


def plen(line):
    return sum(math.dist(a, b) for a, b in zip(line, line[1:]))


def resample(line, step):
    """Keep roughly every `step` metres of an already dense polyline."""
    out = [line[0]]
    acc = 0
    for i in range(1, len(line)):
        acc += math.dist(line[i - 1], line[i])
        if acc >= step:
            out.append(line[i])
            acc = 0
    return out


def densify(line, step):
    """Insert points so no segment is longer than `step`."""
    out = [line[0]]
    for a, b in zip(line, line[1:]):
        n = max(1, int(math.dist(a, b) // step))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
    return out


def offset(line, d):
    """Parallel polyline, `d` metres to the left of travel (map y points down)."""
    res = []
    for i, p in enumerate(line):
        a, b = line[max(0, i - 1)], line[min(len(line) - 1, i + 1)]
        tx, ty = b[0] - a[0], b[1] - a[1]
        L = math.hypot(tx, ty) + 1e-9
        res.append((p[0] - ty / L * d, p[1] + tx / L * d))
    return res


def catmull(pts, n=12):
    """Catmull-Rom spline through every control point."""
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
        u, v = (a[0] - b[0], a[1] - b[1]), (c[0] - b[0], c[1] - b[1])
        lu, lv = math.hypot(*u), math.hypot(*v)
        u, v = (u[0] / lu, u[1] / lu), (v[0] / lv, v[1] / lv)
        ang = math.acos(max(-1, min(1, u[0] * v[0] + u[1] * v[1])))
        d = r / math.tan(ang / 2)
        p, q = (b[0] + u[0] * d, b[1] + u[1] * d), (b[0] + v[0] * d, b[1] + v[1] * d)
        for k in range(9):
            t = k / 8
            out.append(((1 - t) ** 2 * p[0] + 2 * (1 - t) * t * b[0] + t * t * q[0],
                        (1 - t) ** 2 * p[1] + 2 * (1 - t) * t * b[1] + t * t * q[1]))
    out.append(pts[-1])
    return out


def seg_x(p1, p2, p3, p4):
    """Segment intersection: (point, angle of p1->p2) or None."""
    d = (p2[0] - p1[0]) * (p4[1] - p3[1]) - (p2[1] - p1[1]) * (p4[0] - p3[0])
    if abs(d) < 1e-9:
        return None
    t = ((p3[0] - p1[0]) * (p4[1] - p3[1]) - (p3[1] - p1[1]) * (p4[0] - p3[0])) / d
    u = ((p3[0] - p1[0]) * (p2[1] - p1[1]) - (p3[1] - p1[1]) * (p2[0] - p1[0])) / d
    if 0 <= t <= 1 and 0 <= u <= 1:
        return (p1[0] + t * (p2[0] - p1[0]), p1[1] + t * (p2[1] - p1[1])), math.atan2(p2[1] - p1[1], p2[0] - p1[0])
    return None


def crossings(lines_a, lines_b, same=False):
    """Crossing points between two sets of polylines, merged within 22 m."""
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
    """SVG path data."""
    return "M" + " L".join(f"{x:.0f},{y:.0f}" for x, y in line)
