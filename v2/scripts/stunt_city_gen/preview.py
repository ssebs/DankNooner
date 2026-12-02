"""Map + race mockup from layout.py, for the brainstorm visual companion.

    python3 preview.py out.html [map.svg]
"""
import math, sys

from geom import poly_d, crossings, plen
from layout import (W, H, T, ISLAND, MAIN, CANAL, SPILL, POND, BASIN, BOWL, BOWL_R, BROKEN, ROADS, G, PROBS, PROPS,
                    LOTS, YARDS, HOUSES, RACES, EXTRA, MAX_GRADE, hill, route)


def contours(levels, box=(1100, 130, 1600, 1100), step=8):
    x0, y0, x1, y1 = box
    xs, ys = list(range(x0, x1, step)), list(range(y0, y1, step))
    Hm = [[hill((x, y)) for x in xs] for y in ys]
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
        for name, c, r, w, h, _rot in LOTS:
            g += f'<rect x="{c*T+2}" y="{r*T+2}" width="{w*T-4}" height="{h*T-4}" fill="{PROPS[name][1]}" stroke="#222" stroke-width="1.5"/>'
        for (x, y), (fx, fy), _h in HOUSES:
            g += f'<rect x="-15" y="-15" width="30" height="30" fill="{PROPS["house_1"][1]}" stroke="#222" stroke-width="1.5" transform="translate({x:.0f},{y:.0f}) rotate({math.degrees(math.atan2(fy, fx)):.0f})"/>'
        s.append(g + "</g>")
    s.append(f'<path d="{poly_d(CANAL)}" fill="none" stroke="#2f5f8f" stroke-width="44"/>')
    s.append(f'<path d="{poly_d(SPILL)}" fill="none" stroke="#d4b07a" stroke-width="40"/>')
    s.append(f'<path d="{poly_d(SPILL)}" fill="none" stroke="#5aa0d8" stroke-width="7"/>')  # low-flow channel
    s.append(f'<ellipse cx="{POND[0]}" cy="{POND[1]}" rx="{POND[2]}" ry="{POND[3]}" fill="#3d76ad" stroke="#c9a26b" stroke-width="6"/>')
    s.append(f'<path d="M1296,598 Q1330,618 1350,606" fill="none" stroke="#9a9a9a" stroke-width="16"/>')  # dam
    s.append(f'<circle cx="{BASIN[0]}" cy="{BASIN[1]}" r="{BASIN[2]}" fill="#2f5f8f" stroke="#8a8a8a" stroke-width="5"/>')
    fx, fy = SPILL[-1]
    s.append(f'<path d="M{fx-18:.0f},{fy:.0f} h36" stroke="#fff" stroke-width="10" stroke-dasharray="4 3"/>')  # waterfall
    s.append(f'<circle cx="{BOWL[0]}" cy="{BOWL[1]}" r="{BOWL_R}" fill="#c9a874" stroke="#8a7350" stroke-width="6"/>')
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



ICON = {"kicker": ("▲", "#ffffff"), "drop": ("▼", "#ffffff"), "gap": ("✕", "#ff7a1a"), "boost": ("⚡", "#ffd23f"), "rail": ("═", "#ff9f1a"), "ramp": ("▲", "#ffffff")}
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
        elif kind == "ramp":
            where = where[0]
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
with open(sys.argv[1], "w") as f:
    f.write(html)
if len(sys.argv) > 2:
    with open(sys.argv[2], "w") as f:
        f.write(big.replace("<svg ", f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" ', 1))
print("junctions", n_j, "bridges", len(BRIDGES), "lots", len(LOTS), "problems", len(PROBS), "branch problems", BRANCH_PROBS)
for nm, L in lens:
    print(f"  {nm:16s} {L:5.0f} m  {L/26:4.0f}s")
