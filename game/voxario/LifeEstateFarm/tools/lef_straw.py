#!/usr/bin/env python3
"""Sláma a balíky (etapa 15) – svinovací lis, kulatý balík slámy a řádek slámy na strništi, generované kódem.

  python3 tools/lef_straw.py  -> Assets/Models/machines/baler.glb, Assets/Models/farm/bale_round.glb,
                                 Assets/Models/crops/stubble_straw.glb (+ Assets/Textures/crops/straw_bale.png)

Rozměry (metry):
  lis        svinovací lis s pevnou komorou: komora průměr 1,6 m, šíře 1,3 m, sběrač 2,2 m vpředu, jedna náprava,
             oj 3,0 m před středem. Přední část míří na −X (jako vlek na seno).
  balík      kulatý balík průměr 1,25 m, šíře 1,2 m (~280 kg suché slámy), osa podél X
  řádek      buňka pole 5 x 5 m: strniště a uprostřed řádek slámy po kombajnu (šíře ~1,3 m, výška ~0,3 m)
Počátek modelu = střed půdorysu na zemi.
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_crops as C  # noqa: E402
import lef_farm as F  # noqa: E402
from lef_farm import DARK_METAL, STEEL, Builder  # noqa: E402
from lef_soil import RUBBER, RIM, save, wheel  # noqa: E402
from meshkit import Mesh, box, cylinder, write_glb  # noqa: E402

MACH = F.HERE.parent / "Assets" / "Models" / "machines"
FARM = F.HERE.parent / "Assets" / "Models" / "farm"
GREEN = dict(name="baler green", color=(0.13, 0.32, 0.12), roughness=0.45, metallic=0.35)
WHITE = dict(name="baler white", color=(0.85, 0.85, 0.82), roughness=0.5, metallic=0.2)


def straw_texture():
    """Vlákna slámy navinutá kolem balíku (podélné tahy) – 512 x 512."""
    rng = np.random.default_rng(31)
    W = 512
    a = np.zeros((W, W, 3), np.float32)
    a[:] = (176, 146, 82)
    a += rng.normal(0, 10, (W, W, 1))
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    for _ in range(5200):
        x, y = rng.uniform(0, W), rng.uniform(0, W)
        L = rng.uniform(18, 60)
        ang = rng.normal(0, 0.12)
        s = rng.uniform(0.7, 1.18)
        c = (int(min(255, 214 * s)), int(min(255, 182 * s)), int(min(255, 104 * s)))
        d.line([(x, y), (x + math.cos(ang) * L, y + math.sin(ang) * L)], fill=c, width=int(rng.integers(1, 3)))
    for _ in range(14):   # síťka (provázky) kolem obvodu
        y = rng.uniform(0, W)
        d.line([(0, y), (W, y + rng.uniform(-6, 6))], fill=(232, 226, 210), width=1)
    out = C.TEX / "straw_bale.png"
    img.filter(ImageFilter.GaussianBlur(0.5)).save(out)
    return out


def bale(tex):
    b = Builder()
    mat = dict(name="straw bale", texture=str(tex), uv_scale=1.2, roughness=0.95)
    body = cylinder(0.625, 0.625, 1.2, seg=28)
    body.rotate(0, 0, 90)                     # osa Y -> −X
    body.translate(0.6, 0.625, 0)
    b.add(body, mat)
    # okraje lehce rozcuchané (o něco užší prstence na čelech)
    for sx in (-0.6, 0.6):
        rim = cylinder(0.58, 0.6, 0.03, seg=28)
        rim.rotate(0, 0, 90 if sx > 0 else -90)
        rim.translate(sx, 0.625, 0)
        b.add(rim, mat)
    save(b, FARM, "bale_round")


def baler():
    b = Builder()
    # komora: válec podél Z s krytem
    ch = cylinder(0.82, 0.82, 1.5, seg=28)
    ch.rotate(90, 0, 0)
    ch.translate(0.25, 1.25, -0.75)
    b.add(ch, GREEN)
    b.box(GREEN, -0.75, 0.55, -0.75, 0.25, 2.05, 0.75)
    b.box(WHITE, -0.76, 1.55, -0.76, 0.26, 1.85, 0.76)
    # zadní výklopné čelo (spára) a boční kryty řetězů
    for s in (-1, 1):
        b.box(DARK_METAL, 0.2, 0.45, s * 0.76 - 0.01, 0.24, 2.05, s * 0.76 + 0.01)
        b.box(GREEN, -0.7, 0.55, s * 0.8 - 0.03, 0.9, 1.1, s * 0.8 + 0.03)
    # sběrač vpředu s prsty
    b.box(DARK_METAL, -1.55, 0.18, -1.1, -0.75, 0.55, 1.1)
    for z in np.linspace(-1.0, 1.0, 22):
        t = box(0.03, 0.28, 0.03)
        t.rotate(0, 0, -30)
        t.translate(-1.62, 0.18, z)
        b.add(t, STEEL)
    b.box(GREEN, -1.6, 0.55, -1.15, -0.75, 0.62, 1.15)
    # náprava a kola
    b.box(STEEL, 0.15, 0.38, -1.1, 0.3, 0.48, 1.1)
    for s in (-1, 1):
        wheel(b, 0.25, s * 1.05, r=0.42, w=0.3)
    # oj s kloubovým hřídelem
    for s in (-1, 1):
        bar = box(2.0, 0.12, 0.1)
        bar.rotate(0, math.degrees(math.atan2(0.45 * s, 2.0)), 0)
        bar.translate(-1.95, 0.62, 0.22 * s)
        b.add(bar, GREEN)
    b.box(DARK_METAL, -3.1, 0.5, -0.1, -2.9, 0.66, 0.1)
    shaft = cylinder(0.04, 0.04, 2.2, seg=8)
    shaft.rotate(0, 0, 90)
    shaft.translate(-0.8, 0.72, 0.0)
    b.add(shaft, DARK_METAL)
    b.box(DARK_METAL, -2.5, 0.05, -0.05, -2.4, 0.62, 0.05)          # opěrná noha
    for s in (-1, 1):
        b.box(dict(name="tail light", color=(0.6, 0.05, 0.03), roughness=0.3, emissive=(0.4, 0.02, 0.01), emissive_strength=1.0),
              1.05, 1.0, s * 0.6 - 0.08, 1.08, 1.1, s * 0.6 + 0.08)
    save(b, MACH, "baler")


def stubble_straw():
    """Strniště (stejná vrchní textura jako stubble) + řádek slámy z karet uprostřed buňky (podél X)."""
    rng = np.random.default_rng(41)
    parts = [(C.ground_quad(), dict(name="soil crop top", texture=str(C.TEX / "stubble_top.png"), roughness=0.92))]
    P, I, UV, N = [], [], [], []
    for _ in range(70):
        cx = rng.uniform(-C.CELL / 2, C.CELL / 2)
        cz = rng.normal(0, 0.28)
        w = rng.uniform(0.6, 1.1)
        ang = rng.normal(0, 0.5)
        dx, dz = math.cos(ang) * w / 2, math.sin(ang) * w / 2
        h = 0.28 * max(0.2, 1 - (cz / 0.75) ** 2) * rng.uniform(0.7, 1.1)
        tilt = rng.uniform(-0.2, 0.2)
        base = len(P)
        P += [(cx - dx, 0.02, cz - dz), (cx + dx, 0.02, cz + dz), (cx + dx + tilt, h, cz + dz), (cx - dx + tilt, h, cz - dz)]
        u0 = rng.uniform(0, 1)
        UV += [(u0, 1), (u0 + 0.5, 1), (u0 + 0.5, 0.4), (u0, 0.4)]
        N += [(0, 1, 0)] * 4
        I += [[base, base + 1, base + 2], [base, base + 2, base + 3]]
    m = Mesh(np.array(P, np.float32), np.array(I))
    m.UV = np.array(UV, np.float32)
    m.N = np.array(N, np.float32)
    parts.append((m, dict(name="foliage straw", texture=str(C.TEX / "stubble.png"), double=True, alpha_cutoff=0.42,
                          roughness=0.85, color=(1.05, 0.95, 0.75))))
    write_glb(str(C.OUT / "stubble_straw.glb"), parts, name="stubble_straw")
    print("stubble_straw.glb")


if __name__ == "__main__":
    t = straw_texture()
    bale(t)
    baler()
    stubble_straw()
