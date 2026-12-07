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


# ------------------------------------------------------------------ geometrie
def crop_patch(name, texture, height, rows=7, jitter=0.12, seed=1):
    rng = np.random.default_rng(seed)
    P, I, UV, N = [], [], [], []
    for axis in (0, 1):
        for r in range(rows):
            off = -CELL / 2 + (r + 0.5) * CELL / rows + rng.uniform(-jitter, jitter)
            h = height * rng.uniform(0.92, 1.06)
            u0 = rng.uniform(0, 1)
            if axis == 0:
                quad = [(-CELL / 2, 0, off), (CELL / 2, 0, off), (CELL / 2, h, off), (-CELL / 2, h, off)]
            else:
                quad = [(off, 0, -CELL / 2), (off, 0, CELL / 2), (off, h, CELL / 2), (off, h, -CELL / 2)]
            base = len(P)
            P += quad
            rep = CELL / max(height * 2.0, 0.6)
            UV += [(u0, 1), (u0 + rep, 1), (u0 + rep, 0), (u0, 0)]
            N += [(0, 1, 0)] * 4
            I += [[base, base + 1, base + 2], [base, base + 2, base + 3]]
    m = Mesh(np.array(P, np.float32), np.array(I))
    m.UV = np.array(UV, np.float32)
    m.N = np.array(N, np.float32)
    m.C[:, :3] = np.where(m.P[:, 1:2] < 0.02, 0.6, 1.0)
    mat = dict(name="foliage crop", texture=str(texture), double=True, alpha_cutoff=0.42, roughness=0.8)
    OUT.mkdir(parents=True, exist_ok=True)
    write_glb(str(OUT / f"{name}.glb"), [(m, mat)], name=name)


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
    crop_patch("sprout", sprout, 0.12, rows=9)
    crop_patch("young", young, 0.35, rows=8)
    crop_patch("wheat_tall", wheat_tall, 0.8)
    crop_patch("wheat_ripe", wheat_ripe, 0.9)
    crop_patch("barley_tall", barley_tall, 0.7)
    crop_patch("barley_ripe", barley_ripe, 0.75)
    crop_patch("rape_tall", rape_tall, 0.9)
    crop_patch("rape_flower", rape_flower, 1.4)
    crop_patch("rape_ripe", rape_ripe, 1.35)
    crop_patch("stubble", stubble, 0.14, rows=9)
    for f in sorted(OUT.glob("*.glb")):
        print(f.name, f.stat().st_size // 1024, "kB")


if __name__ == "__main__":
    generate()
