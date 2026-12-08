#!/usr/bin/env python3
"""Ovocný sad a moštárna (etapa 17) – vlastní tvorba, generováno kódem (bez AI modelů).

  python3 tools/lef_orchard.py   -> Assets/Models/build/orchard*.glb, Assets/Models/nature/fruit_*.glb,
                                    Assets/Models/farm/stall_{apples,plums,juice,jam}.glb

  orchard_s1 / orchard_s2 / orchard   sad 30 x 22 m: kůly a natažené pletivo (s1), hotový plot, mladé stromky a hrubá
                                      stavba moštárny (s2), hotový plot s brankou a moštárna 4 x 3 m s lisem na ovoce,
                                      kotlem na povidla a bednami (plný model). Stromy se spawnují zvlášť (lef/orchard.lua).
  fruit_apple / fruit_apple_ripe      jabloň (kmen 1,3 m, koruna ~4 m) bez plodů / s červenými jablky
  fruit_plum / fruit_plum_ripe        švestka (štíhlejší koruna) bez plodů / s modrými švestkami
  stall_apples, stall_plums, stall_juice, stall_jam   zboží na pult stánku (počátek = místo na pultu)
Koruny jsou z karet s listy (atlas Textures/nature/foliage/leaf_twigs.png z tools/lef_foliage.py), kůra bark_oak.
Počátek = střed půdorysu na terénu, vchod na +Z.
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
from lef_build import GALV, pallet  # noqa: E402
from lef_dairy import BOTTLE, cyl, save  # noqa: E402
from lef_farm import PLANKS, TILES, TIMBER, Builder, gable_roof, prism_x, wall  # noqa: E402
from lef_foliage import FOL, PBR, bend_out, branch, card, foliage_material  # noqa: E402
from meshkit import displace, lathe, merge, sphere, write_glb  # noqa: E402

OUT_BUILD = F.HERE.parent / "Assets" / "Models" / "build"
OUT_FARM = F.HERE.parent / "Assets" / "Models" / "farm"
OUT_NAT = F.HERE.parent / "Assets" / "Models" / "nature"

LEAF_CELLS = [((v % 2) * 0.5, (v // 2) * 0.5, (v % 2) * 0.5 + 0.5, (v // 2) * 0.5 + 0.5) for v in range(4)]
BARK = dict(name="bark", texture=str(PBR / "bark_oak_basecolor.jpg"), normal=str(PBR / "bark_oak_normal.jpg"),
            orm=str(PBR / "bark_oak_orm.jpg"), uv_scale=1.6, roughness=1.0)
APPLE = dict(name="apple red", color=(0.72, 0.1, 0.06), roughness=0.35)
APPLE_Y = dict(name="apple yellow", color=(0.82, 0.62, 0.12), roughness=0.4)
PLUM = dict(name="plum blue", color=(0.17, 0.1, 0.3), roughness=0.3)
WIRE = dict(name="fence wire", color=(0.42, 0.45, 0.4), roughness=0.5, metallic=0.7)
POST = dict(name="acacia post", color=(0.46, 0.36, 0.25), roughness=0.85)
JUICE = dict(name="apple juice", color=(0.78, 0.5, 0.12), roughness=0.08)
JAM = dict(name="plum jam", color=(0.2, 0.06, 0.1), roughness=0.25)
LID = dict(name="jar lid", color=(0.85, 0.75, 0.2), roughness=0.35, metallic=0.7)
CRATE = dict(name="crate wood", color=(0.66, 0.52, 0.34), roughness=0.85)
COPPER = dict(name="copper kettle", color=(0.72, 0.4, 0.22), roughness=0.3, metallic=0.95)
SAPLING = dict(name="sapling", color=(0.3, 0.42, 0.16), roughness=0.8)
SOIL = dict(name="tilled soil", color=(0.24, 0.17, 0.11), roughness=1.0)

W, D = 30.0, 22.0
# místa stromů (místní souřadnice sadu) – Lua je čte ze stejné tabulky (lef/orchard.lua TREES)
TREES = [(x, z, "apple") for z in (-8.0, -3.0) for x in (-11.0, -5.5, 0.0, 5.5, 11.0)] + \
        [(x, 2.0, "plum") for x in (-11.0, -5.5, 0.0, 5.5)]
SHED = (10.5, 7.5)        # střed moštárny


# ------------------------------------------------------------------ ovocný strom
def fruit_tree(kind, ripe, seed):
    rng = np.random.default_rng(seed)
    h = 1.3 if kind == "apple" else 1.5
    trunk = lathe([(0.13, 0.0), (0.11, 0.4), (0.09, h)], 9, True, True)
    displace(trunk, 0.015, 3.0, seed)
    wood = [trunk]
    tips = []
    crown_c = np.array([0.0, h + 1.5, 0.0])
    n_br = 5 if kind == "apple" else 4
    for i in range(n_br):
        a = i / n_br * 2 * math.pi + rng.uniform(-0.3, 0.3)
        d = np.array([math.cos(a), rng.uniform(0.7, 1.2) if kind == "apple" else rng.uniform(1.3, 1.9), math.sin(a)])
        L = rng.uniform(1.5, 2.1)
        start = np.array([0.0, h * rng.uniform(0.85, 1.0), 0.0])
        wood.append(branch(start, d, L, 0.07, 0.025, 6))
        end = start + d / np.linalg.norm(d) * L
        for _ in range(2):
            d2 = d / np.linalg.norm(d) + rng.normal(0, 0.5, 3) + np.array([0, 0.2, 0])
            s2 = start + (end - start) * rng.uniform(0.45, 0.9)
            L2 = rng.uniform(0.7, 1.2)
            wood.append(branch(s2, d2, L2, 0.03, 0.012, 5))
            tips.append((s2, d2 / np.linalg.norm(d2), L2))
        tips.append((start, d / np.linalg.norm(d), L))
    cards, fruit = [], []
    bend = bend_out(crown_c, 0.6)
    for s, d, L in tips:
        for _ in range(26):
            p = s + d * L * rng.uniform(0.35, 1.0) + rng.normal(0, 0.32, 3)
            out_dir = p - crown_c
            out_dir[1] *= 0.5
            out_dir = out_dir / max(np.linalg.norm(out_dir), 1e-3) + rng.normal(0, 0.5, 3)
            out_dir[1] -= 0.2
            out_dir /= np.linalg.norm(out_dir)
            up = np.cross(out_dir, rng.normal(0, 1, 3))
            up /= np.linalg.norm(up)
            size = rng.uniform(0.32, 0.5)
            cards.append(card(p, out_dir, up, size, size, LEAF_CELLS[int(rng.integers(4))], bend, pivot="left"))
        if ripe:
            for _ in range(8 if kind == "apple" else 13):
                p = s + d * L * rng.uniform(0.4, 1.05) + rng.normal(0, 0.3, 3)
                r = 0.065 if kind == "apple" else 0.032
                f = sphere(r, seg=6, rings=4)
                if kind == "plum":
                    f.scale(1.0, 1.25, 1.0)
                f.translate(*(p - np.array([0, 0.08, 0])))
                fruit.append((f, APPLE if (kind == "plum" or rng.uniform() < 0.8) else APPLE_Y))
    leaves = merge(*cards)
    dist = np.linalg.norm((leaves.P - crown_c) * np.array([1, 1.3, 1]), axis=1)
    k = np.clip(dist / 1.9, 0.35, 1.0)
    leaves.C[:, :3] = (0.55 + 0.45 * k)[:, None]
    parts = [(merge(*wood), BARK), (leaves, foliage_material(FOL / "leaf_twigs.png", 0.7, 0.45))]
    if ripe:
        mat = PLUM if kind == "plum" else None
        if mat:
            parts.append((merge(*[f for f, _ in fruit]), mat))
        else:
            for m in (APPLE, APPLE_Y):
                sel = [f for f, mm in fruit if mm is m]
                if sel:
                    parts.append((merge(*sel), m))
    name = f"fruit_{kind}" + ("_ripe" if ripe else "")
    OUT_NAT.mkdir(parents=True, exist_ok=True)
    write_glb(str(OUT_NAT / f"{name}.glb"), parts, name=name)
    print(f"{name}.glb: {sum(len(m.I) for m, _ in parts)} trojúhelníků")


# ------------------------------------------------------------------ sad
def fence(b, full):
    gate = (-6.0, 3.2)     # branka na +Z (střed x, šířka)
    step = 3.0
    sides = [((-W / 2, D / 2), (W / 2, D / 2)), ((W / 2, D / 2), (W / 2, -D / 2)),
             ((W / 2, -D / 2), (-W / 2, -D / 2)), ((-W / 2, -D / 2), (-W / 2, D / 2))]
    for si, ((x0, z0), (x1, z1)) in enumerate(sides):
        L = math.hypot(x1 - x0, z1 - z0)
        n = int(round(L / step))
        for i in range(n + 1):
            t = i / n
            x, z = x0 + (x1 - x0) * t, z0 + (z1 - z0) * t
            if si == 0 and abs(x - gate[0]) < gate[1] / 2 - 0.1:
                continue
            b.box(POST, x - 0.06, 0.0, z - 0.06, x + 0.06, 1.55, z + 0.06)
        if not full:
            continue
        for y in (0.25, 0.75, 1.25, 1.45):
            if si == 0:
                for a0, a1 in ((x0, gate[0] - gate[1] / 2), (gate[0] + gate[1] / 2, x1)):
                    b.box(WIRE, a0, y, z0 - 0.01, a1, y + 0.012, z0 + 0.01)
            elif x0 == x1:
                b.box(WIRE, x0 - 0.01, y, min(z0, z1), x0 + 0.01, y + 0.012, max(z0, z1))
            else:
                b.box(WIRE, min(x0, x1), y, z0 - 0.01, max(x0, x1), y + 0.012, z0 + 0.01)
        if si == 0:   # svislé dráty pletiva (řídce)
            for k in range(int(W / 0.5)):
                x = -W / 2 + k * 0.5
                if abs(x - gate[0]) < gate[1] / 2:
                    continue
                b.box(WIRE, x - 0.005, 0.2, z0 - 0.008, x + 0.005, 1.45, z0 + 0.008)
    if full:   # dřevěná branka (otevřená)
        gx = gate[0] - gate[1] / 2
        for y in (0.3, 1.2):
            b.box(TIMBER, gx - 0.04, y, D / 2, gx + 0.04, y + 0.1, D / 2 + 1.5)
        for k in range(6):
            b.box(PLANKS, gx - 0.03, 0.2, D / 2 + 0.1 + k * 0.26, gx + 0.03, 1.4, D / 2 + 0.22 + k * 0.26)


def shed(b, stage):
    sx, sz = SHED
    w, d, he = 4.0, 3.0, 2.4
    b.box(F.CONCRETE, sx - w / 2 - 0.1, -0.4, sz - d / 2 - 0.1, sx + w / 2 + 0.1, 0.12, sz + d / 2 + 0.1)
    t = 0.12
    if stage == 1:
        pallet(b, sx - 3.5, sz + 1.0, "wood")
        return
    # dřevěná bouda otevřená do sadu (-Z) širokými vraty
    wall(b, PLANKS, "x", sz + d / 2 - t, sz + d / 2, sx - w / 2, sx + w / 2, 0.12, he)
    wall(b, PLANKS, "z", sx - w / 2, sx - w / 2 + t, sz - d / 2, sz + d / 2 - t, 0.12, he, [(sz, 0.9, 1.0, 1.7)])
    wall(b, PLANKS, "z", sx + w / 2 - t, sx + w / 2, sz - d / 2, sz + d / 2 - t, 0.12, he)
    for x in (sx - w / 2 + 0.3, sx + w / 2 - 0.3):
        b.box(PLANKS, x - 0.3, 0.12, sz - d / 2, x + 0.3, he, sz - d / 2 + t)
    b.box(TIMBER, sx - w / 2, he - 0.25, sz - d / 2, sx + w / 2, he, sz - d / 2 + t)
    if stage == 2:
        return
    gable_roof(b, TILES, sx - w / 2, sx + w / 2, sz - d / 2, sz + d / 2, he, 32.0, overhang=0.35, thick=0.12)
    rise = d / 2 * math.tan(math.radians(32))
    tri = [(he, sz - d / 2), (he, sz + d / 2), (he + rise, sz)]
    b.add(prism_x(tri, sx - w / 2, sx - w / 2 + t), PLANKS)
    b.add(prism_x(tri, sx + w / 2 - t, sx + w / 2), PLANKS)
    # lis na ovoce (dřevěný koš s obručemi, vřeteno, příčník)
    px, pz = sx - 0.9, sz + 0.3
    b.box(TIMBER, px - 0.5, 0.12, pz - 0.5, px + 0.5, 0.5, pz + 0.5)
    for k in range(10):
        a = k / 10 * 2 * math.pi
        b.box(CRATE, px + math.cos(a) * 0.3 - 0.03, 0.5, pz + math.sin(a) * 0.3 - 0.03,
              px + math.cos(a) * 0.3 + 0.03, 1.0, pz + math.sin(a) * 0.3 + 0.03)
    for y in (0.6, 0.9):
        cyl(b, GALV, 0.34, 0.03, px, y, pz, seg=18)
    cyl(b, GALV, 0.03, 0.8, px, 1.0, pz)
    b.box(TIMBER, px - 0.55, 1.65, pz - 0.06, px + 0.55, 1.75, pz + 0.06)
    for s in (-1, 1):
        b.box(TIMBER, px + s * 0.5 - 0.05, 0.5, pz - 0.06, px + s * 0.5 + 0.05, 1.75, pz + 0.06)
    # měděný kotel na povidla na trojnožce
    kx, kz = sx + 0.9, sz + 0.4
    for k in range(3):
        a = k / 3 * 2 * math.pi
        b.box(F.DARK_METAL, kx + math.cos(a) * 0.35 - 0.02, 0.12, kz + math.sin(a) * 0.35 - 0.02,
              kx + math.cos(a) * 0.35 + 0.02, 0.55, kz + math.sin(a) * 0.35 + 0.02)
    b.add(lathe([(0.12, 0.0), (0.33, 0.12), (0.38, 0.35), (0.36, 0.45)], 18, True, False).translate(kx, 0.45, kz), COPPER)
    cyl(b, JAM, 0.34, 0.012, kx, 0.83, kz, seg=18)
    # bedny s ovocem
    for i, (cx, cz, m) in enumerate(((sx - 1.6, sz - 0.9, APPLE), (sx - 1.0, sz - 0.9, APPLE), (sx + 1.5, sz - 0.9, PLUM))):
        crate(b, cx, 0.12, cz, m, seed=i)


def crate(b, x, y, z, fruit_mat, seed=0, w=0.5, d=0.35, h=0.28, n=14):
    b.box(CRATE, x - w / 2, y, z - d / 2, x + w / 2, y + 0.02, z + d / 2)
    for s in (-1, 1):
        for yy in (0.03, 0.15):
            b.box(CRATE, x - w / 2, y + yy, z + s * d / 2 - 0.01, x + w / 2, y + yy + 0.08, z + s * d / 2 + 0.01)
        b.box(CRATE, x + s * w / 2 - 0.015, y, z - d / 2, x + s * w / 2 + 0.015, y + h, z + d / 2)
    rng = np.random.default_rng(seed)
    r = 0.04 if fruit_mat is not PLUM else 0.022
    for _ in range(n if fruit_mat is not PLUM else n * 2):
        f = sphere(r, seg=9, rings=6)
        if fruit_mat is PLUM:
            f.scale(1.0, 1.25, 1.0)
        f.translate(x + rng.uniform(-w / 2 + r, w / 2 - r), y + h - r * 0.8 + rng.uniform(0, 0.02), z + rng.uniform(-d / 2 + r, d / 2 - r))
        b.add(f, fruit_mat)


def orchard(stage):
    b = Builder()
    if stage == 1:
        fence(b, False)
        for x, z, _ in TREES:
            b.box(SOIL, x - 0.5, -0.05, z - 0.5, x + 0.5, 0.04, z + 0.5)
        shed(b, 1)
        return b
    fence(b, True)
    shed(b, 2 if stage == 2 else 3)
    if stage == 2:
        for x, z, _ in TREES:   # mladé stromky s kůlem
            b.box(SOIL, x - 0.45, -0.05, z - 0.45, x + 0.45, 0.04, z + 0.45)
            b.box(POST, x + 0.15, 0.0, z - 0.03, x + 0.21, 1.6, z + 0.03)
            cyl(b, F.TIMBER, 0.025, 1.3, x, 0.0, z, seg=6)
            m = sphere(0.35, seg=8, rings=6)
            m.scale(1.0, 1.2, 1.0)
            b.add(m.translate(x, 1.45, z), SAPLING)
    else:
        for x, z, _ in TREES:
            b.box(SOIL, x - 0.6, -0.05, z - 0.6, x + 0.6, 0.03, z + 0.6)
    return b


# ------------------------------------------------------------------ zboží na pult
def goods(kind):
    b = Builder()
    if kind in ("apples", "plums"):
        crate(b, 0.0, 0.0, 0.0, APPLE if kind == "apples" else PLUM, seed=7, w=0.4, d=0.28, h=0.18, n=10)
    elif kind == "juice":
        for dx, dz in ((-0.1, -0.05), (0.02, 0.06), (0.13, -0.04)):
            cyl(b, JUICE, 0.045, 0.2, dx, 0.0, dz, seg=12)
            cyl(b, BOTTLE, 0.047, 0.05, dx, 0.2, dz, seg=12, r1=0.02)
            cyl(b, LID, 0.022, 0.025, dx, 0.25, dz, seg=10)
    elif kind == "jam":
        for dx, dz in ((-0.12, -0.04), (0.0, 0.05), (0.12, -0.05), (0.0, -0.08)):
            cyl(b, JAM, 0.045, 0.09, dx, 0.0, dz, seg=14)
            cyl(b, LID, 0.048, 0.02, dx, 0.09, dz, seg=14)
    return b


def generate():
    for i, kind in enumerate(("apple", "plum")):
        fruit_tree(kind, False, 300 + i)
        fruit_tree(kind, True, 300 + i)
    save(orchard(1), OUT_BUILD, "orchard_s1")
    save(orchard(2), OUT_BUILD, "orchard_s2")
    save(orchard(3), OUT_BUILD, "orchard")
    for g in ("apples", "plums", "juice", "jam"):
        save(goods(g), OUT_FARM, f"stall_{g}")


if __name__ == "__main__":
    generate()
