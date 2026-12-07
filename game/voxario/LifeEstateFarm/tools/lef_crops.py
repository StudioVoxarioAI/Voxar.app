#!/usr/bin/env python3
"""Porosty na polích Life Estate Farm (etapa 9) – deterministický kód, bez stažených dat.

  python3 tools/lef_crops.py   -> Assets/Textures/crops/*.png, Assets/Models/crops/*.glb

Jedna buňka pole = 5 x 5 m (instance ve hře). Porost je z karet s průhlednou texturou stébel
(14 karet = 28 trojúhelníků na buňku), takže i tisíce buněk na mapě stojí málo:
  soil_ploughed   zoraná půda (hřebeny brázd 0,25 m)
  soil_sown       uválená osetá půda s řádky
  stubble         strniště po sklizni
  <plodina>_<fáze> pšenice / ječmen / řepka: sprout (vzcházení), young, tall, flower (jen řepka), ripe
Materiály karet se jmenují „foliage …“ (engine ohne normály k obloze a nechá světlo prosvítat).
"""
from __future__ import annotations

import math
import os
import pathlib
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshkit import Mesh, merge, write_glb  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEX = ROOT / "Assets" / "Textures" / "crops"
OUT = ROOT / "Assets" / "Models" / "crops"
CELL = 5.0


# ------------------------------------------------------------------ textury stébel
def stalk_texture(name, seed, n, stem, head=None, head_len=(0.1, 0.16), awns=False, flowers=None, pods=None,
                  hmin=0.7, blades=False, W=1024, H=512):
    rng = np.random.default_rng(seed)
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for i in range(n):
        x = rng.uniform(0, W)
        h = H * rng.uniform(hmin, 0.98)
        lean = rng.normal(0, 0.05) * h
        steps = 8
        pts = []
        for s in range(steps + 1):
            t = s / steps
            pts.append((x + lean * t * t, H - h * t))
        shade = rng.uniform(0.78, 1.08)
        col = tuple(int(min(255, c * shade)) for c in stem) + (255,)
        width = 3 if not blades else 5
        d.line(pts, fill=col, width=width)
        tx, ty = pts[-1]
        if blades:
            continue
        if head:
            hl = H * rng.uniform(*head_len)
            hc = tuple(int(min(255, c * shade)) for c in head) + (255,)
            d.ellipse([tx - 6, ty - hl * 0.15, tx + 6, ty + hl * 0.85], fill=hc)
            for k in range(6):
                yy = ty + hl * (0.05 + 0.13 * k)
                d.line([(tx - 7, yy), (tx + 7, yy - 3)], fill=tuple(int(c * 0.85) for c in hc[:3]) + (255,), width=2)
            if awns:
                for k in range(9):
                    yy = ty + hl * (0.1 * k)
                    d.line([(tx, yy), (tx + rng.normal(0, 6), yy - H * 0.1)], fill=hc, width=1)
        if flowers:
            for k in range(rng.integers(3, 6)):
                fx, fy = tx + rng.normal(0, 14), ty + rng.uniform(0, 40)
                d.line([(fx, fy + 30), (fx, fy)], fill=col, width=2)
                r = rng.uniform(7, 12)
                d.ellipse([fx - r, fy - r, fx + r, fy + r], fill=flowers + (255,))
        if pods:
            for k in range(14):
                yy = ty + rng.uniform(0, 90)
                sx = rng.choice([-1, 1])
                d.line([(tx, yy), (tx + sx * 18, yy - 14)], fill=pods + (255,), width=3)
    # sestupné listy u země (hustý porost)
    for i in range(n // 2):
        x = rng.uniform(0, W)
        L = H * rng.uniform(0.12, 0.3) * (1.0 if not blades else 2.2)
        a = rng.uniform(-1.1, 1.1)
        col = tuple(int(c * rng.uniform(0.7, 1.0)) for c in stem) + (255,)
        d.line([(x, H), (x + math.sin(a) * L, H - math.cos(a) * L)], fill=col, width=4)
    img = img.filter(ImageFilter.SMOOTH)
    a = np.array(img)
    # barva pod průhledné okraje (bez tmavých lemů při mipmapách)
    rgb = a[..., :3].astype(np.float32)
    mask = a[..., 3] > 20
    mean = rgb[mask].mean(axis=0) if mask.any() else np.array([128, 128, 128])
    rgb[~mask] = mean
    a[..., :3] = rgb.astype(np.uint8)
    TEX.mkdir(parents=True, exist_ok=True)
    Image.fromarray(a).save(TEX / f"{name}.png")
    return TEX / f"{name}.png"


# ------------------------------------------------------------------ pohled shora (země pod porostem)
def top_texture(name, base, stroke, seed, rows=40, density=1.0, length=(4, 10), width=2, cover=0.0, W=512):
    """Buňka shora: řádky po setí (40 řádků na 5 m = 12,5 cm), krátké tahy stébel / listů."""
    rng = np.random.default_rng(seed)
    a = np.zeros((W, W, 3), np.float32)
    a[:] = base
    a += rng.normal(0, 9, (W, W, 1))
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
    d = ImageDraw.Draw(img)
    if cover > 0:
        for _ in range(int(cover * 9000)):
            x, y = rng.uniform(0, W), rng.uniform(0, W)
            r = rng.uniform(2, 6)
            c = tuple(int(min(255, v * rng.uniform(0.75, 1.15))) for v in stroke)
            d.ellipse([x - r, y - r, x + r, y + r], fill=c)
    step = W / rows
    for r in range(rows):
        y0 = (r + 0.5) * step
        n = int(W / 3 * density)
        for _ in range(n):
            x = rng.uniform(0, W)
            y = y0 + rng.normal(0, step * 0.12)
            L = rng.uniform(*length)
            ang = rng.uniform(0, math.pi)
            c = tuple(int(min(255, v * rng.uniform(0.7, 1.15))) for v in stroke)
            d.line([(x, y), (x + math.cos(ang) * L, y + math.sin(ang) * L)], fill=c, width=width)
    TEX.mkdir(parents=True, exist_ok=True)
    out = TEX / f"{name}_top.png"
    img.save(out)
    return out


# ------------------------------------------------------------------ geometrie
def ground_quad():
    h = CELL / 2 + 0.03
    P = [(-h, 0.035, -h), (h, 0.035, -h), (h, 0.035, h), (-h, 0.035, h)]
    m = Mesh(np.array(P, np.float32), np.array([[0, 2, 1], [0, 3, 2]]))
    m.UV = np.array([(0, 0), (1, 0), (1, 1), (0, 1)], np.float32)
    m.N = np.array([(0, 1, 0)] * 4, np.float32)
    return m


def crop_patch(name, texture, height, cards=40, top=None, seed=1):
    """Země z pohledu shora + náhodně natočené krátké karty stébel (žádná pravidelná mřížka)."""
    rng = np.random.default_rng(seed)
    parts = []
    if top is not None:
        parts.append((ground_quad(), dict(name="soil crop top", texture=str(top), roughness=0.92)))
    if cards > 0:
        P, I, UV, N = [], [], [], []
        for _ in range(cards):
            cx, cz = rng.uniform(-CELL / 2, CELL / 2, 2)
            w = rng.uniform(0.9, 1.5)
            ang = rng.uniform(0, math.pi)
            dx, dz = math.cos(ang) * w / 2, math.sin(ang) * w / 2
            h = height * rng.uniform(0.88, 1.08)
            base = len(P)
            P += [(cx - dx, 0, cz - dz), (cx + dx, 0, cz + dz), (cx + dx, h, cz + dz), (cx - dx, h, cz - dz)]
            u0 = rng.uniform(0, 1)
            rep = w / max(height * 2.0, 0.6)
            UV += [(u0, 1), (u0 + rep, 1), (u0 + rep, 0), (u0, 0)]
            N += [(0, 1, 0)] * 4
            I += [[base, base + 1, base + 2], [base, base + 2, base + 3]]
        m = Mesh(np.array(P, np.float32), np.array(I))
        m.UV = np.array(UV, np.float32)
        m.N = np.array(N, np.float32)
        m.C[:, :3] = np.where(m.P[:, 1:2] < 0.02, 0.6, 1.0)
        parts.append((m, dict(name="foliage crop", texture=str(texture), double=True, alpha_cutoff=0.42, roughness=0.8)))
    OUT.mkdir(parents=True, exist_ok=True)
    write_glb(str(OUT / f"{name}.glb"), parts, name=name)


def soil(name, amp, ridges, color, seed=3):
    nx, nz = 4, ridges * 4
    P, UV, I = [], [], []
    rng = np.random.default_rng(seed)
    for j in range(nz + 1):
        z = -CELL / 2 + CELL * j / nz
        y = 0.04 + amp * (0.5 + 0.5 * math.cos(2 * math.pi * j / 4)) + rng.uniform(0, amp * 0.15)
        for i in range(nx + 1):
            x = -CELL / 2 - 0.02 + (CELL + 0.04) * i / nx
            P.append((x, y + rng.uniform(-0.01, 0.01), z))
            UV.append((x / 2.0, z / 2.0))
    for j in range(nz):
        for i in range(nx):
            a = j * (nx + 1) + i
            b, c, dd = a + 1, a + nx + 1, a + nx + 2
            I += [[a, c, b], [b, c, dd]]
    m = Mesh(np.array(P, np.float32), np.array(I))
    m.UV = np.array(UV, np.float32)
    m.compute_normals() if hasattr(m, "compute_normals") else None
    mat = dict(name="soil " + name, texture=str(ROOT / "Assets" / "Textures" / "terrain" / "pole_albedo.jpg"), color=color,
               roughness=0.95)
    write_glb(str(OUT / f"{name}.glb"), [(m, mat)], name=name)


def generate():
    OUT.mkdir(parents=True, exist_ok=True)
    soil("soil_ploughed", 0.2, 14, (0.62, 0.55, 0.5))
    soil("soil_sown", 0.05, 20, (0.8, 0.74, 0.66))
    green = (78, 120, 42)
    pale = (110, 150, 60)
    sprout = stalk_texture("sprout", 1, 260, (96, 150, 52), blades=True, hmin=0.4)
    young = stalk_texture("young", 2, 200, green, blades=True, hmin=0.6)
    wheat_tall = stalk_texture("wheat_tall", 3, 170, green, head=(96, 140, 60))
    wheat_ripe = stalk_texture("wheat_ripe", 4, 170, (196, 160, 82), head=(214, 172, 86))
    barley_tall = stalk_texture("barley_tall", 5, 170, pale, head=(120, 160, 74), awns=True)
    barley_ripe = stalk_texture("barley_ripe", 6, 170, (205, 182, 118), head=(222, 196, 128), awns=True)
    rape_tall = stalk_texture("rape_tall", 7, 110, (70, 116, 60), blades=True, hmin=0.8)
    rape_flower = stalk_texture("rape_flower", 8, 120, (80, 124, 56), flowers=(240, 206, 30))
    rape_ripe = stalk_texture("rape_ripe", 9, 120, (120, 104, 62), pods=(98, 84, 52))
    stubble = stalk_texture("stubble", 10, 320, (190, 162, 96), hmin=0.85)
    soilc = (92, 70, 50)
    t_stub = top_texture("stubble", (150, 122, 78), (206, 178, 108), 11, density=1.6, length=(3, 8), cover=0.5)
    t_sprout = top_texture("sprout", soilc, (104, 160, 58), 12, density=0.9, length=(3, 7))
    t_young = top_texture("young", (72, 80, 44), (92, 146, 52), 13, density=1.6, length=(5, 12), width=3, cover=0.6)
    t_green = top_texture("green", (56, 84, 36), (84, 128, 50), 14, density=1.4, length=(6, 12), width=3, cover=1.2)
    t_wheat = top_texture("wheat_ripe", (150, 120, 66), (212, 172, 90), 15, density=1.6, length=(5, 11), width=3, cover=1.2)
    t_barley = top_texture("barley_ripe", (160, 138, 88), (222, 198, 132), 16, density=1.6, length=(5, 11), width=3, cover=1.2)
    t_rape = top_texture("rape_flower", (62, 96, 40), (236, 204, 40), 17, density=1.0, length=(4, 9), width=4, cover=1.4)
    t_raper = top_texture("rape_ripe", (86, 76, 46), (120, 104, 62), 18, density=1.2, length=(5, 10), width=3, cover=1.0)
    crop_patch("sprout", sprout, 0.12, cards=0, top=t_sprout)
    crop_patch("young", young, 0.3, cards=18, top=t_young)
    crop_patch("wheat_tall", wheat_tall, 0.8, cards=44, top=t_green)
    crop_patch("wheat_ripe", wheat_ripe, 0.9, cards=44, top=t_wheat)
    crop_patch("barley_tall", barley_tall, 0.7, cards=44, top=t_green)
    crop_patch("barley_ripe", barley_ripe, 0.75, cards=44, top=t_barley)
    crop_patch("rape_tall", rape_tall, 0.9, cards=36, top=t_green)
    crop_patch("rape_flower", rape_flower, 1.4, cards=36, top=t_rape)
    crop_patch("rape_ripe", rape_ripe, 1.35, cards=36, top=t_raper)
    crop_patch("stubble", stubble, 0.14, cards=0, top=t_stub)
    for f in sorted(OUT.glob("*.glb")):
        print(f.name, f.stat().st_size // 1024, "kB")


if __name__ == "__main__":
    generate()
