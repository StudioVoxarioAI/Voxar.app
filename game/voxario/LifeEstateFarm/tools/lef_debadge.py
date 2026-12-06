#!/usr/bin/env python3
"""Odstranění znaku výrobce z textury vygenerovaného auta (licence: auta ve hře nesmí nést značku).

  python3 tools/lef_debadge.py model.glb  front|rear|left|right z_stred (na bocích x_stred) y_stred polomer_z polomer_y posun_z  [... další oblasti po šesti]

Znak se hledá v souřadnicích modelu (glb z Meshy: délka po ose X, předek na −X, výška Y, šířka Z).
Úprava platí pro barvu, kovovost/drsnost i normálovou mapu (vyražené písmo). Texely, jejichž 3D poloha leží v elipse (Z, Y) na přední / zadní stěně, se přebarví klonem stejné
výšky posunutým do strany o `posun_z` (mřížka a karoserie jsou vodorovně stejnorodé), okraj se prolne.
U oblasti uprostřed (z_stred = 0) se klonuje symetricky od středu, jinak z + posun_z; posun „y0.05“ klonuje svisle,
„#141414“ oblast vyplní barvou; „front:box“ = obdélníková oblast (SPZ); „front:flat … 0“ = vystouplý znak
v geometrii zarovná do hladké plochy okolí (textury nemění).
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


def flatten(j, blob, prim, P, acc, flats):
    """Vystouplé logo v síti: vrcholy čelní plochy v elipse přesune do kvadratické plochy proložené okolím
    (mezikruží 1,3–2,2 poloměru), normály podle té plochy; přechod 1,0–1,3 se prolne."""
    P = P.copy()
    N = acc(prim["attributes"]["NORMAL"]).copy() if "NORMAL" in prim["attributes"] else None
    xmin, xmax = P[:, 0].min(), P[:, 0].max()
    for side, zc, yc, rz, ry in flats:
        face = (P[:, 0] < xmin + .25) if side == "front" else (P[:, 0] > xmax - .25)
        rr = np.sqrt(((P[:, 2] - zc) / rz) ** 2 + ((P[:, 1] - yc) / ry) ** 2)
        ring = face & (rr > 1.3) & (rr < 2.2)
        # jen vnější vrstva okolí (u mřížky nebrat žebra hluboko za ní)
        ring &= (P[:, 0] < np.percentile(P[ring, 0], 60)) if side == "front" else (P[:, 0] > np.percentile(P[ring, 0], 40))
        dz, dy = P[ring, 2] - zc, P[ring, 1] - yc
        A = np.stack([np.ones_like(dz), dz, dy, dz * dz, dy * dy, dz * dy], 1)
        c, *_ = np.linalg.lstsq(A, P[ring, 0], rcond=None)
        inner = face & (rr < 1.3)
        dz, dy = P[inner, 2] - zc, P[inner, 1] - yc
        fx = c[0] + c[1] * dz + c[2] * dy + c[3] * dz * dz + c[4] * dy * dy + c[5] * dz * dy
        w = np.clip((1.3 - rr[inner]) / .3, 0, 1)
        P[inner, 0] = P[inner, 0] * (1 - w) + fx * w
        if N is not None:
            gz = c[1] + 2 * c[3] * dz + c[5] * dy
            gy = c[2] + 2 * c[4] * dy + c[5] * dz
            n = np.stack([np.ones_like(gz), -gy, -gz], 1) * (-1 if side == "front" else 1)
            n /= np.linalg.norm(n, axis=1, keepdims=True)
            m = N[inner] * (1 - w[:, None]) + n * w[:, None]
            N[inner] = m / np.linalg.norm(m, axis=1, keepdims=True)
        print(f"{side}: zarovnáno {int(inner.sum())} vrcholů (z={zc}, y={yc}, r={rz}x{ry})")

    def put(blob, ai, arr):
        a = j["accessors"][ai]
        o = j["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
        d = arr.astype(np.float32).tobytes()
        return blob[:o] + d + blob[o + len(d):]
    blob = put(blob, prim["attributes"]["POSITION"], P)
    if N is not None:
        blob = put(blob, prim["attributes"]["NORMAL"], N)
    return blob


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
    # barva, kovovost/drsnost a normálová mapa – nápis bývá vyražený i v normálách (ve hře je pak vidět stínováním)
    slots = [("base", mat["pbrMetallicRoughness"].get("baseColorTexture")),
             ("mr", mat["pbrMetallicRoughness"].get("metallicRoughnessTexture")),
             ("normal", mat.get("normalTexture"))]
    maps = []
    for kind, t in slots:
        if not t:
            continue
        im_i = j["textures"][t["index"]]["source"]
        bv = j["bufferViews"][j["images"][im_i]["bufferView"]]
        raw = bytes(b[bin0 + bv["byteOffset"]:bin0 + bv["byteOffset"] + bv["byteLength"]])
        pil = Image.open(io.BytesIO(raw))
        maps.append({"kind": kind, "bv": bv, "fmt": pil.format, "mime": j["images"][im_i].get("mimeType"),
                     "mode": pil.mode, "a": np.array(pil.convert("RGB")).astype(np.float32)})
    tex = maps[0]["a"]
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
    flats = []
    while k + 5 < len(specs):
        side, _, shape = specs[k].partition(":")   # "front:box" = obdélník (SPZ), jinak elipsa
        if shape == "flat":   # vystouplý znak v geometrii: vrcholy zarovnat do hladké plochy okolí
            flats.append((side, *(float(x) for x in specs[k + 1:k + 5])))
            k += 6
            continue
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
        sy, sx = vy[idx], vx[idx]
        if solid:
            from scipy.ndimage import binary_dilation
            m = np.zeros((H, W), bool)
            m[ty[blend[:, 0] > .5], tx[blend[:, 0] > .5]] = True
            grow = binary_dilation(m, iterations=4) & ~valid
        for mp in maps:
            a = mp["a"]
            mh, mw = a.shape[:2]
            fy, fx = (ty * mh // H), (tx * mw // W)   # mapy můžou mít jiné rozlišení než barva
            if not solid:
                fill = a[sy * mh // H, sx * mw // W]
            elif mp["kind"] == "base":
                fill = np.array([int(specs[k - 1][i:i + 2], 16) for i in (1, 3, 5)], np.float32)
                # jemná zrnitost, ať plocha nepůsobí jako nalepená
                fill = fill[None, :] * (0.98 + 0.04 * np.random.default_rng(1).random((len(ty), 1)))
            elif mp["kind"] == "normal":
                fill = np.array([128, 128, 255], np.float32)[None, :].repeat(len(ty), 0)   # rovná plocha
            else:
                fill = np.median(a[fy, fx], 0)[None, :].repeat(len(ty), 0)
            a[fy, fx] = a[fy, fx] * (1 - blend) + fill * blend
            if solid:   # okraje ostrůvků UV (mipmapy) – výplň rozšířit o 4 px i mimo rasterizované texely
                gy, gx = np.nonzero(grow)
                a[gy * mh // H, gx * mw // W] = fill.mean(0)
        print(f"{side}: přebarveno {int(sel.sum())} texelů (z={zc}, y={yc}, r={rz}x{ry}, posun {dz})")
    binblob = bytes(b[bin0:])
    if flats:
        binblob = flatten(j, binblob, prim, P, acc, flats)
    for mp in sorted(maps, key=lambda m: -m["bv"]["byteOffset"]):   # od konce, ať se offsety nepletou
        out = io.BytesIO()
        img = Image.fromarray(np.clip(mp["a"], 0, 255).astype(np.uint8))
        if mp["fmt"] == "PNG":
            img.save(out, "PNG", optimize=True)
        else:
            img.save(out, "JPEG", quality=92)
        new = out.getvalue()
        v = mp["bv"]
        off = v["byteOffset"]
        old_len = v["byteLength"]
        new_p = new + b"\0" * ((-len(new)) % 4)
        old_p_len = old_len + ((-old_len) % 4)
        delta = len(new_p) - old_p_len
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
