#!/usr/bin/env python3
"""Odstranění znaku výrobce z textury vygenerovaného auta (licence: auta ve hře nesmí nést značku).

  python3 tools/lef_debadge.py model.glb  front|rear|left|right z_stred (na bocích x_stred) y_stred polomer_z polomer_y posun_z  [... další oblasti po šesti]

Znak se hledá v souřadnicích modelu (glb z Meshy: délka po ose X, předek na −X, výška Y, šířka Z).
Texely, jejichž 3D poloha leží v elipse (Z, Y) na přední / zadní stěně, se přebarví klonem stejné
výšky posunutým do strany o `posun_z` (mřížka a karoserie jsou vodorovně stejnorodé), okraj se prolne.
U oblasti uprostřed (z_stred = 0) se klonuje symetricky od středu, jinak z + posun_z; posun „y0.05“ klonuje svisle,
„#141414“ oblast vyplní barvou; „front:box“ = obdélníková oblast (SPZ).
Místo znaku najdeš ortografickým pohledem (souřadnice v obrázku: 800 px = 1 jednotka modelu).
"""
import io
import json
import struct
import sys

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree


def load(p):
    b = bytearray(open(p, "rb").read())
    L = struct.unpack("<I", b[12:16])[0]
    j = json.loads(bytes(b[20:20 + L]))
    return b, j, 20 + L + 8


def main():
    p = sys.argv[1]
    specs = sys.argv[2:]
    b, j, bin0 = load(p)

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        dt = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]
        o = bin0 + v.get("byteOffset", 0) + a.get("byteOffset", 0)
        arr = np.frombuffer(bytes(b), dt, a["count"] * n, o)
        return arr.reshape(-1, n) if n > 1 else arr
    prim = j["meshes"][0]["primitives"][0]
    P = acc(prim["attributes"]["POSITION"])
    UV = acc(prim["attributes"]["TEXCOORD_0"])
    I = acc(prim["indices"]).reshape(-1, 3)
    mat = j["materials"][prim["material"]]
    img_i = j["textures"][mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]
    bv_i = j["images"][img_i]["bufferView"]
    v = j["bufferViews"][bv_i]
    raw = bytes(b[bin0 + v["byteOffset"]:bin0 + v["byteOffset"] + v["byteLength"]])
    tex = np.array(Image.open(io.BytesIO(raw)).convert("RGB")).astype(np.float32)
    H, W = tex.shape[:2]
    # mapa poloh texelů: rasterizace všech trojúhelníků v prostoru UV, 3D poloha barycentricky
    pos = np.full((H, W, 3), np.nan, np.float32)
    for f in I:
        u = UV[f, 0] * W
        vv = UV[f, 1] * H
        x0, x1 = int(max(0, u.min())), int(min(W - 1, u.max() + 1))
        y0, y1 = int(max(0, vv.min())), int(min(H - 1, vv.max() + 1))
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
        d = (vv[1] - vv[2]) * (u[0] - u[2]) + (u[2] - u[1]) * (vv[0] - vv[2])
        if abs(d) < 1e-12:
            continue
        w0 = ((vv[1] - vv[2]) * (gx - u[2]) + (u[2] - u[1]) * (gy - vv[2])) / d
        w1 = ((vv[2] - vv[0]) * (gx - u[2]) + (u[0] - u[2]) * (gy - vv[2])) / d
        w2 = 1 - w0 - w1
        m = (w0 >= -.02) & (w1 >= -.02) & (w2 >= -.02)
        if not m.any():
            continue
        q = w0[m, None] * P[f[0]] + w1[m, None] * P[f[1]] + w2[m, None] * P[f[2]]
        pos[(gy[m] - .5).astype(int), (gx[m] - .5).astype(int)] = q
    valid = ~np.isnan(pos[..., 0])
    vy, vx = np.nonzero(valid)
    tree = cKDTree(pos[vy, vx])
    xmin, xmax = P[:, 0].min(), P[:, 0].max()
    zmin, zmax = P[:, 2].min(), P[:, 2].max()
    k = 0
    total = 0
    while k + 5 < len(specs):
        side, _, shape = specs[k].partition(":")   # "front:box" = obdélník (SPZ), jinak elipsa
        vert = specs[k + 5].startswith("y")   # "y0.05" = klon posunutý svisle (nápis mezi světly)
        solid = specs[k + 5].startswith("#")  # "#141414" = vyplnit barvou (střed mřížky)
        zc, yc, rz, ry = (float(x) for x in specs[k + 1:k + 5])
        dz = 0.0 if solid else float(specs[k + 5].lstrip("y"))
        k += 6
        q = pos[vy, vx]
        hz = 2   # vodorovná souřadnice oblasti: Z na předku / zádi, X na bocích (left = −Z, right = +Z)
        if side == "front":
            face = q[:, 0] < xmin + .25
        elif side == "rear":
            face = q[:, 0] > xmax - .25
        else:
            hz = 0
            face = (q[:, 2] < zmin + .12) if side == "left" else (q[:, 2] > zmax - .12)
        if shape == "box":
            rr = np.maximum(np.abs(q[:, hz] - zc) / rz, np.abs(q[:, 1] - yc) / ry) * 1.2
        else:
            rr = np.sqrt(((q[:, hz] - zc) / rz) ** 2 + ((q[:, 1] - yc) / ry) ** 2)
        sel = face & (rr < 1.25)
        src = q[sel].copy()
        if vert:
            src[:, 1] = src[:, 1] + dz
        elif zc == 0 and hz == 2:
            src[:, 2] = np.where(src[:, 2] >= 0, src[:, 2] + dz, src[:, 2] - dz)
        else:
            src[:, hz] = src[:, hz] + dz
        _, idx = tree.query(src)
        blend = np.clip((1.25 - rr[sel]) / (.05 if shape == "box" else .25), 0, 1)[:, None]
        ty, tx = vy[sel], vx[sel]
        fill = np.array([int(specs[k - 1][i:i + 2], 16) for i in (1, 3, 5)], np.float32) if solid else tex[vy[idx], vx[idx]]
        if solid:   # jemná zrnitost, ať plocha nepůsobí jako nalepená
            fill = fill[None, :] * (0.98 + 0.04 * np.random.default_rng(1).random((len(ty), 1)))
        tex[ty, tx] = tex[ty, tx] * (1 - blend) + fill * blend
        print(f"{side}: přebarveno {int(sel.sum())} texelů (z={zc}, y={yc}, r={rz}x{ry}, posun {dz})")
    out = io.BytesIO()
    Image.fromarray(np.clip(tex, 0, 255).astype(np.uint8)).save(out, "JPEG", quality=92)
    new = out.getvalue()
    # nahradit obrázek v binárním bloku (posunout následující bufferViews)
    off = v["byteOffset"]
    old_len = v["byteLength"]
    pad = (-len(new)) % 4
    new_p = new + b"\0" * pad
    old_p_len = old_len + ((-old_len) % 4)
    delta = len(new_p) - old_p_len
    binblob = bytes(b[bin0:])
    binblob = binblob[:off] + new_p + binblob[off + old_p_len:]
    v["byteLength"] = len(new)
    for o in j["bufferViews"]:
        if o is not v and o.get("byteOffset", 0) > off:
            o["byteOffset"] += delta
    j["buffers"][0]["byteLength"] = len(binblob)
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * ((-len(js)) % 4)
    binblob += b"\0" * ((-len(binblob)) % 4)
    total_len = 12 + 8 + len(js) + 8 + len(binblob)
    with open(p, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, total_len))
        fh.write(struct.pack("<I4s", len(js), b"JSON") + js)
        fh.write(struct.pack("<I4s", len(binblob), b"BIN\0") + binblob)
    print(p, "uloženo")


if __name__ == "__main__":
    main()
