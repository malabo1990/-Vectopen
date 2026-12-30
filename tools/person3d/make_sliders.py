#!/usr/bin/env python3
"""Calcula `sliders.json` del complemento GNM (solo NumPy; no se usa en la app).

GNM describe a una persona con cientos de componentes estadísticos sin nombre.
Aquí se buscan combinaciones que un dibujante entiende («hombros», «sonrisa»):
cada medida (ancho, contorno, altura…) es una función lineal de los vértices, así
que la combinación más natural que la cambia sale por mínimos cuadrados.

    python3 make_sliders.py gnm_body.npz sliders.json
"""
import json
import sys

import numpy as np

d = np.load(sys.argv[1], allow_pickle=False)
V = d["template_vertex_positions"].astype(np.float64)
J = d["template_joint_positions"]
B, E = d["vertex_identity_basis"], d["expression_basis"]
ids, exs, joints = (d[k].tolist() for k in ("identity_names", "expression_names", "joint_names"))
groups = {n: d["vertex_groups"][i] > 0.5 for i, n in enumerate(d["vertex_group_names"].tolist())}
main = np.array(joints)[d["skinning_weights"].argmax(0)]
x, y, z = V.T
skin = groups["skin"]


def part(*names):
    return skin & np.isin(main, names)


def mean(mask, axis, sign=1.0):
    """Medida: desplazamiento medio de `mask` en un eje."""
    f = np.zeros_like(V)
    f[mask, axis] = sign / mask.sum()
    return f


def apart(name):
    """Medida: separación entre el lado izquierdo y el derecho de una región."""
    return mean(skin & groups[f"left_{name}"], 0) - mean(skin & groups[f"right_{name}"], 0)


def around(mask, a=None, b=None):
    """Medida: grosor medio alrededor del eje vertical o del hueso a → b."""
    p = V[mask]
    if a is None:
        q = p - p.mean(0)
        q[:, 1] = 0
    else:
        o = J[joints.index(a)]
        u = J[joints.index(b)] - o
        u = u / np.linalg.norm(u)
        q = p - o
        q = q - (q @ u)[:, None] * u
    f = np.zeros_like(V)
    f[mask] = q / (np.linalg.norm(q, axis=1, keepdims=True) + 1e-9) / mask.sum()
    return f


def solve(measures, basis, comps, lam):
    """Una columna por medida: la combinación (norma 1) que la cambia."""
    a = np.array([[np.sum(m * basis[c]) for c in comps] for m in measures.values()])
    a /= np.linalg.norm(a, axis=1, keepdims=True)
    s = a.T @ np.linalg.inv(a @ a.T + lam * np.eye(len(a)))
    return s / np.linalg.norm(s, axis=0)


def comps(names, prefix):
    return [i for i, n in enumerate(names) if n.startswith(prefix)]


out = {"source": "GNM Body 4.0 (Google, Apache-2.0)", "sliders": {}}


def add(key, group, basis, idx, coef, lo=-1.0):
    out["sliders"][key] = {"group": group, "basis": basis, "first": int(idx[0]), "min": lo,
                           "coef": [round(float(c), 4) for c in coef]}


# ── Esqueleto: altura y proporciones ────────────────────────────────────────
sk = comps(ids, "skel")
M = d["skeletal_pca_mapping"]
add("height", "body", "identity", sk, 2.6 * M[0] * np.sign(M[0].sum()))
sd = np.linalg.norm(M, axis=0)
for key, bones in (("leg_len", ("knee", "foot")), ("arm_len", ("elbow", "hand")), ("torso_len", ("spine_1", "spine_2", "spine_3"))):
    c = np.zeros(len(sk))
    for i, n in enumerate(ids[:len(sk)]):
        if n.split("skel_")[1].replace("left_", "").replace("right_", "") in bones:
            c[i] = 1.6 * sd[i]
    add(key, "body", "identity", sk, c)

# ── Cuerpo ──────────────────────────────────────────────────────────────────
torso = part("hips", "spine_1", "spine_2", "spine_3")
front = torso & (z > 0.05) & (np.abs(x) > 0.05) & (y > 1.20) & (y < 1.30)
body = {
    "belly": around(torso & (y > 1.02) & (y < 1.12)),
    "hips": around(part("hips", "right_leg", "left_leg") & (y > 0.84) & (y < 0.93)),
    "chest": around(torso & (y > 1.20) & (y < 1.30)),
    "shoulders": mean(part("left_arm") & (y > 1.36), 0) - mean(part("right_arm") & (y > 1.36), 0),
    "arms": around(part("left_arm", "left_elbow"), "left_arm", "left_hand") + around(part("right_arm", "right_elbow"), "right_arm", "right_hand"),
    "legs": around(part("left_leg", "left_knee") & (y < 0.75), "left_leg", "left_foot") + around(part("right_leg", "right_knee") & (y < 0.75), "right_leg", "right_foot"),
    "neck": around(part("neck") & (y > 1.42) & (y < 1.47)),
    "bust": mean(front, 2) - mean(torso & (y > 1.32) & (y < 1.38) & (z > 0.02), 2),
}
bc = comps(ids, "body")
w = np.zeros(len(bc))
w[0] = 2.6 * np.sign(np.sum(body["belly"] * B[bc[0]]))
add("weight", "body", "identity", bc, w)
for key, col in zip(body, solve(body, B, bc, 0.12).T):
    add(key, "body", "identity", bc, 3.0 * col)

# ── Cara ────────────────────────────────────────────────────────────────────
nose = skin & groups["nose_region"]
tip = nose & (z > np.quantile(z[nose], 0.93))
ears = groups["ears"]
lips = skin & (groups["upper_lip_region"] | groups["lower_lip_region"])
corner_l = lips & (x > np.quantile(x[lips], 0.95))
corner_r = lips & (x < np.quantile(x[lips], 0.05))
cheek = skin & (groups["left_cheek_region"] | groups["right_cheek_region"])
zygo = skin & (groups["left_zygomatic_region"] | groups["right_zygomatic_region"])
chin = skin & groups["chin_region"]
brows = skin & (groups["left_brow_region"] | groups["right_brow_region"])
face = {
    "face_w": apart("temple_region") + apart("zygomatic_region"),
    "jaw": apart("parotid_region"),
    "chin": mean(nose, 1) - mean(chin, 1),
    "cheeks": apart("cheek_region") + mean(cheek, 2),
    "eye_dist": mean(groups["left_eye"], 0) - mean(groups["right_eye"], 0),
    "brow": mean(brows, 2) - mean(skin & groups["forehead_region"], 2),
    "nose_w": mean(nose & (x > 0.008), 0) - mean(nose & (x < -0.008), 0),
    "nose_len": mean(tip, 2) - mean(zygo, 2),
    "nose_up": mean(tip, 1) - mean(nose, 1),
    "mouth_w": mean(corner_l, 0) - mean(corner_r, 0),
    "lips": mean(lips, 2) - mean(chin, 2),
    "ears": mean(ears & (x > 0), 0) - mean(ears & (x < 0), 0),
}
fc = comps(ids, "face")
for key, col in zip(face, solve(face, B, fc, 0.08).T):
    add(key, "face", "identity", fc, 3.4 * col)

# ── Expresiones: milímetros que se mueve cada punto de la cara ──────────────


def lid(side, upper):
    eye = V[groups[side + "_eye"]]
    c = eye.mean(0)
    r = np.linalg.norm(eye - c, axis=1).mean()
    q = V - c
    m = skin & (np.linalg.norm(q, axis=1) < r * 1.25) & (q[:, 2] > r * 0.55) & (np.abs(q[:, 0]) < r * 0.55) & (np.abs(q[:, 1]) < r * 0.75)
    return m & ((q[:, 1] > 0) if upper else (q[:, 1] < 0))


up = groups["upper_lip"] & skin & (np.abs(x) < 0.012)
low = groups["lower_lip"] & skin & (np.abs(x) < 0.012)
inner = {"l": skin & groups["left_brow_region"] & (x < 0.03), "r": skin & groups["right_brow_region"] & (x > -0.03)}
brow_up = mean(skin & groups["left_brow_region"], 1) + mean(skin & groups["right_brow_region"], 1)
points = {
    "lid_up": mean(lid("left", True), 1) + mean(lid("right", True), 1),
    "lid_low": mean(lid("left", False), 1) + mean(lid("right", False), 1),
    "brow_up": brow_up,
    "frown": mean(skin & groups["middle_brow_region"] | inner["l"] | inner["r"], 1) - 0.5 * brow_up,
    "brow_in": mean(inner["r"], 0) - mean(inner["l"], 0),
    "open": mean(up, 1) - mean(low, 1),
    "jaw": mean(chin, 1, -1.0),
    "corner_up": mean(corner_l, 1) + mean(corner_r, 1),
    "corner_out": mean(corner_l, 0) - mean(corner_r, 0),
    "lips_fwd": mean(up | low, 2),
    "lip_up": mean(up, 1),
}
moods = {
    "smile": dict(corner_up=14, corner_out=12, lid_low=3),
    "teeth": dict(lip_up=7, open=14, corner_out=10, corner_up=6),
    "open": dict(open=34, jaw=19),
    "kiss": dict(corner_out=-20, lips_fwd=7),
    "sad": dict(corner_up=-10, frown=5, lid_up=-2),
    "angry": dict(brow_up=-8, brow_in=8, frown=-5, lid_low=3),
    "brows": dict(brow_up=14, lid_up=3),
    "blink": dict(lid_up=-16, lid_low=3),
    "wide": dict(lid_up=8, lid_low=-3, brow_up=6),
}
ec = [i for i, n in enumerate(exs) if "region" in n]
A = np.array([[np.sum(m * E[c]) for c in ec] for m in points.values()])
size = np.linalg.norm(A, axis=1)
An = A / size[:, None]
for key, want in moods.items():
    t = np.array([want.get(k, 0.0) / 1000.0 for k in points]) / size
    add(key, "mood", "expression", ec, An.T @ np.linalg.solve(An @ An.T + 0.05 * np.eye(len(points)), t), 0.0)

json.dump(out, open(sys.argv[2], "w"), separators=(",", ":"))
print(len(out["sliders"]), "deslizadores")
