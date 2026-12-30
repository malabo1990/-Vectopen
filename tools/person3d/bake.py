#!/usr/bin/env python3
"""Hace `person.bin`: la persona 3D de Vectopen, ligera, a partir de GNM Body 4.0.

El modelo de Google (Apache-2.0) pesa 79 MB: 37.105 puntos y 735 componentes.
Aquí, UNA vez y fuera de la aplicación:
  1. se suman los componentes de cada deslizador (sliders.json);
  2. se quitan puntos fundiendo aristas (error cuádrico) y se mide el error EN
     VARIAS POSTURAS a la vez (boca abierta, ojos cerrados, codos y rodillas
     doblados, puño, más y menos volumen): así las articulaciones y los
     párpados conservan los puntos que necesitan;
  3. se sigue quitando para dos versiones más ligeras (de lejos u ordenador
     antiguo). Cada una usa los primeros puntos de la anterior.

    python3 bake.py gnm_body.npz sliders.json person.bin
    godot --headless --path . -s tools/person3d/to_res.gd -- person.bin
"""
import heapq
import json
import sys
from compression import zstd

import numpy as np

LEVELS = (14000, 4500, 1200)         # puntos de cada versión
STEP = 2.0 ** -15                    # 0,03 mm: redondeo de posiciones (comprime mejor)
PARTS = [["pupils"], ["irises"], ["scleras"], ["teeth"], ["tongue", "gums", "mouth_sock"], ["skin"]]

d = np.load(sys.argv[1], allow_pickle=False)
spec = json.load(open(sys.argv[2]))["sliders"]
V = d["template_vertex_positions"].astype(np.float64)
J = d["template_joint_positions"].astype(np.float64)
names = d["joint_names"].tolist()
parents = d["joint_parent_indices"].astype(int)
W = d["skinning_weights"].astype(np.float64)
group = {n: d["vertex_groups"][i] > 0.5 for i, n in enumerate(d["vertex_group_names"].tolist())}
nv = len(V)
main = np.array(names)[W.argmax(0)]

# ── 1. deslizadores ─────────────────────────────────────────────────────────
slide, slide_j = {}, {}
for k, s in spec.items():
    c = np.array(s["coef"])
    a = s["first"]
    base = d["vertex_identity_basis" if s["basis"] == "identity" else "expression_basis"][a:a + len(c)]
    slide[k] = np.tensordot(c, base, 1).astype(np.float64)
    slide_j[k] = np.tensordot(c, d["joint_identity_basis"][a:a + len(c)], 1) if s["basis"] == "identity" else np.zeros_like(J)

# ── piezas (la córnea, transparente, fuera) ─────────────────────────────────
of = np.full(nv, -1)
for p in range(len(PARTS) - 1, -1, -1):
    for n in PARTS[p]:
        of[group[n]] = p
tri = d["triangles"].astype(int)
tri = tri[(of[tri] >= 0).all(1)]
face_part = of[tri].max(1)


# ── 2. posturas en las que se mide ──────────────────────────────────────────
def rot(axis, ang):
    x, y, z = axis / np.linalg.norm(axis)
    c, s = np.cos(ang), np.sin(ang)
    return np.array([[c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s],
                     [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s],
                     [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c)]])


def pose(turns):
    """Piel lineal: `turns` = {articulación: rotación alrededor de ella}."""
    G = []
    for i in range(len(names)):
        R = turns.get(names[i], np.eye(3))
        L = np.eye(4)
        L[:3, :3] = R
        L[:3, 3] = J[i] - R @ J[i]
        G.append(L if parents[i] < 0 else G[parents[i]] @ L)
    G = np.array(G)
    h = np.c_[V, np.ones(nv)]
    return np.einsum("ji,jkl,il->ik", W, G[:, :3], h, optimize=True)


def j(n):
    return J[names.index(n)]


Z = np.array([0, 0, 1.0])
bend, curl, spread = {}, {}, {}
for s in ("left", "right"):
    arm, fore = j(s + "_elbow") - j(s + "_arm"), j(s + "_hand") - j(s + "_elbow")
    leg, shin = j(s + "_knee") - j(s + "_leg"), j(s + "_foot") - j(s + "_knee")
    bend[s + "_elbow"] = rot(np.cross(fore, Z), 1.9)
    bend[s + "_leg"] = rot(np.cross(leg, Z), 1.5)
    bend[s + "_knee"] = rot(np.cross(shin, -Z), 1.8)
    bend[s + "_arm"] = rot(np.cross(arm, Z), 0.9)
    spread[s + "_arm"] = rot(np.cross(arm, np.array([0, 1.0, 0])), 1.0)
    along = j(s + "_hand_middle_1") - j(s + "_hand")
    across = j(s + "_hand_index_1") - j(s + "_hand_pinky_1")
    palm = np.cross(along, across)
    if palm @ np.array([-np.sign(j(s + "_hand")[0]), -0.5, 0]) < 0:
        palm = -palm
    for f in ("index", "middle", "ring", "pinky"):
        for n in (1, 2, 3):
            curl[f"{s}_hand_{f}_{n}"] = rot(np.cross(along, palm), 1.3)
    for n in (2, 3):
        curl[f"{s}_hand_thumb_{n}"] = rot(np.cross(along, palm), 0.6)

poses = [V, V + slide["open"] + 0.6 * slide["teeth"], V + slide["smile"] + slide["blink"], V + slide["angry"] + slide["kiss"],
         V + slide["weight"], V - 0.8 * slide["weight"] + slide["bust"], pose(bend), pose({**curl, **spread})]
P = np.stack(poses)                  # posturas × puntos × 3
K = len(P)

# Cuánto importa cada zona: el error admitido es inverso a la raíz.
imp = np.ones(nv)
imp[np.char.find(main, "_hand") >= 0] = 5.0
imp[group["feet_bases"]] = 1.5
head = np.isin(main, ["head"]) | group["head"]
imp[head] = 2.0
for n in ("nose_region", "left_orbital_region", "right_orbital_region", "chin_region", "left_brow_region", "right_brow_region",
          "left_cheek_region", "right_cheek_region", "left_infraorbital_region", "right_infraorbital_region"):
    imp[group[n]] = 40.0
imp[group["ears"]] = 10.0
for n in ("upper_lip_region", "lower_lip_region", "upper_lip", "lower_lip"):
    imp[group[n] & group["skin"]] = 60.0
for s in ("left", "right"):          # párpados
    eye = V[group[s + "_eye"]]
    c = eye.mean(0)
    r = np.linalg.norm(eye - c, axis=1).mean()
    imp[group["skin"] & (np.linalg.norm(V - c, axis=1) < r * 1.35) & (V[:, 2] > c[2])] = 90.0
inside = group["skin"] & ~group["skin_exterior"]
imp[inside & (imp < 60)] = 0.4         # la piel que no se ve
for p, w in ((0, 90.0), (1, 90.0), (2, 4.0), (3, 6.0), (4, 0.5)):
    imp[of == p] = w

# ── 3. fundir aristas ───────────────────────────────────────────────────────
Q = np.zeros((nv, K, 10))


def planes(n, o, w):
    """Cuádricas (10 números) de planos: normal n, punto o, peso w."""
    dd = -(n * o).sum(-1)
    a, b, c = n[..., 0], n[..., 1], n[..., 2]
    return np.stack([a * a, 2 * a * b, 2 * a * c, 2 * a * dd, b * b, 2 * b * c, 2 * b * dd, c * c, 2 * c * dd, dd * dd], -1) * w[..., None]


A, B, C = (P[:, tri[:, i]] for i in range(3))
N = np.cross(B - A, C - A)
area = np.linalg.norm(N, axis=2)
N /= np.maximum(area, 1e-14)[..., None]
q = planes(N, A, area * 0.5)
for i in range(3):
    np.add.at(Q, tri[:, i], np.swapaxes(q, 0, 1))

# aristas de borde (abiertas o entre dos colores): un plano que las sujeta
edge = {}
for f, t in enumerate(tri):
    for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
        edge.setdefault((min(a, b), max(a, b)), []).append(f)
border = {e for e, fs in edge.items() if len(fs) != 2 or face_part[fs[0]] != face_part[fs[1]]}
is_border = np.zeros(nv, bool)
for a, b in border:
    is_border[[a, b]] = True
    f = edge[(a, b)][0]
    e = P[:, b] - P[:, a]
    m = np.cross(e, N[:, f])
    ln = np.linalg.norm(m, axis=1, keepdims=True)
    m /= np.maximum(ln, 1e-14)
    qq = planes(m, P[:, a], (ln[:, 0] ** 2) * 4.0)
    Q[a] += qq
    Q[b] += qq
Q *= imp[:, None, None]
x, y, z = P[..., 0], P[..., 1], P[..., 2]
one = np.ones_like(x)
M = np.swapaxes(np.stack([x * x, x * y, x * z, x, y * y, y * z, y, z * z, z, one], -1), 0, 1).copy()

faces = [list(map(int, t)) for t in tri]
alive = [True] * len(faces)
vf = [set() for _ in range(nv)]
for f, t in enumerate(faces):
    for v in t:
        vf[v].add(f)
used = [bool(s) for s in vf]
stamp = [0] * nv
left = sum(used)


def near(u):
    s = set()
    for f in vf[u]:
        s.update(faces[f])
    s.discard(u)
    return s


def cost(u, v):
    """Error de llevar u sobre v (más un poco por arista larga: triángulos regulares)."""
    e = V[u] - V[v]
    return float(np.vdot(Q[u] + Q[v], M[v])) + 1e-9 * float(e @ e) * imp[u]


def is_edge_border(u, v):
    fs = [f for f in vf[u] if v in faces[f]]
    return len(fs) != 2 or face_part[fs[0]] != face_part[fs[1]]


heap = []


def push(u, v):
    if is_border[u] and not (is_border[v] and is_edge_border(u, v)):
        return
    heapq.heappush(heap, (cost(u, v), u, v, stamp[u], stamp[v]))


for a, b in edge:
    push(a, b)
    push(b, a)


def ok(u, v):
    common = near(u) & near(v)
    if len(common) != sum(1 for f in vf[u] if v in faces[f]):
        return False
    if len(near(u) | near(v)) > 13:
        return False
    keep = [f for f in vf[u] if v not in faces[f]]
    if not keep:
        return False
    t = np.array([faces[f] for f in keep])
    t2 = np.where(t == u, v, t)
    for p in (P[0], P[6]):           # ni de pie ni sentado se da la vuelta un triángulo
        a = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
        b = np.cross(p[t2[:, 1]] - p[t2[:, 0]], p[t2[:, 2]] - p[t2[:, 0]])
        na, nb = np.linalg.norm(a, axis=1), np.linalg.norm(b, axis=1)
        if ((a * b).sum(1) < 0.25 * na * nb).any() or (nb < 1e-10).any():
            return False
    return True


snaps, err = [], []
worst = 0.0
for want in LEVELS:
    while left > want and heap:
        c, u, v, su, sv = heapq.heappop(heap)
        if stamp[u] != su or stamp[v] != sv or not used[u] or not used[v]:
            continue
        if not ok(u, v):
            continue
        worst = max(worst, float(np.linalg.norm(V[u] - V[v])))
        for f in list(vf[u]):
            if v in faces[f]:
                alive[f] = False
                for w in faces[f]:
                    vf[w].discard(f)
            else:
                faces[f][faces[f].index(u)] = v
                vf[v].add(f)
        vf[u].clear()
        used[u] = False
        left -= 1
        Q[v] += Q[u]
        stamp[v] += 1
        for w in near(v):
            push(v, w)
            push(w, v)
        for w in list(near(v)):
            if not vf[w]:
                used[w] = False
    snaps.append([(face_part[f], tuple(t)) for f, t in enumerate(faces) if alive[f]])
    err.append(worst)
    print(f"  {sum(used)} puntos, {len(snaps[-1])} triángulos", flush=True)

# ── orden: primero los puntos de la versión más ligera; dentro, por zona ─────
rank = np.full(nv, 9)
for lv in range(len(LEVELS)):
    for _, t in snaps[lv]:
        rank[list(t)] = 9 - 1 - lv
keep = np.array([v for v in np.lexsort((np.arange(nv), rank)) if rank[v] < 9])
new = np.full(nv, -1)
new[keep] = np.arange(len(keep))

# ── archivo: índice JSON + números seguidos ─────────────────────────────────
blob, index = [], []


def put(name, arr):
    b = arr.tobytes()
    index.append([name, len(b)])
    blob.append(b)


def rnd(a, step=STEP):
    return (np.round(np.asarray(a) / step) * step).astype("<f4")


order = np.argsort(-W[:, keep], axis=0)[:4].T
w4 = np.take_along_axis(W[:, keep].T, order, 1)
w4 = np.round(w4 / w4.sum(1, keepdims=True) * 255)
w4[:, 0] += 255 - w4.sum(1)
order[w4 == 0] = 0
put("verts", rnd(V[keep]))
put("joints", rnd(J))


def normals(v, t):
    f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    n = np.zeros_like(v)
    for i in range(3):
        np.add.at(n, t[:, i], f)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-14)


# La luz de la malla completa: lo que le falta a la normal de la ligera. Las
# manos no: sus dedos giran al cerrarse.
light = np.array([t for _, t in snaps[0]])
fix = normals(V, tri)[keep] - normals(V[keep], new[light])
fix[np.char.find(main[keep], "_hand") >= 0] = 0
put("nfix", rnd(fix, 2.0 ** -7))
put("parents", parents.astype("<i4"))
put("bones", order.astype("<i4"))
put("weights", (w4 / 256.0 * (256 / 255)).astype("<f4"))
for lv, sn in enumerate(snaps):
    for p in range(len(PARTS)):
        t = np.array([f for q_, f in sn if q_ == p], int).reshape(-1, 3)
        t = new[t][:, [0, 2, 1]]       # Godot gira al revés que GNM
        t = t[np.lexsort((t[:, 2], t[:, 1], t[:, 0]))]
        put(f"tris_{lv}_{p}", t.astype("<i4"))
meta = {}
for k, off in slide.items():
    o = rnd(off[keep], 2.0 ** -14)
    i = np.flatnonzero(np.abs(o).sum(1) > 0)
    put("idx_" + k, i.astype("<i4"))
    put("off_" + k, o[i])
    put("jnt_" + k, rnd(slide_j[k]))
    meta[k] = [spec[k]["group"], spec[k]["min"]]
raw = b"".join(blob)
head_ = json.dumps({"names": names, "sliders": meta, "index": index, "size": len(raw), "levels": [len(s) for s in snaps],
                    "points": [int((rank[keep] <= 8 - lv).sum()) for lv in range(len(LEVELS))], "edge": [round(e, 4) for e in err]},
                   separators=(",", ":")).encode()
z_ = zstd.compress(raw, 19)
open(sys.argv[3], "wb").write(len(head_).to_bytes(4, "little") + head_ + z_)
print(f"{len(keep)} puntos; {len(raw) / 1e6:.1f} MB en memoria; {(len(z_) + len(head_)) / 1024:.0f} KB en disco; arista mayor {err}")
