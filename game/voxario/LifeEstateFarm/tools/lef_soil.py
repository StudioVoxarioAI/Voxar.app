#!/usr/bin/env python3
"""Půda a hnojení (etapa 14) – rozmetadlo hnoje, hnojiště a hnůj, generované kódem (bez Meshy).

  python3 tools/lef_soil.py   -> Assets/Models/machines/spreader.glb, manure_load.glb
                                 Assets/Models/farm/manure_pad.glb, manure_pile.glb
                                 Assets/Models/crops/stubble_manure.glb, soil_manure.glb (+ textury)

Rozměry (metry):
  rozmetadlo   tandemový přívěs 6 t: korba 4,4 x 2,0 m, bočnice do 1,85 m, dva svislé rozmetací válce vzadu,
               náprava s koly 1,1 m, oj s okem 3,5 m před středem. Přední část míří na −X (jako vlek na seno).
  náklad       hrbolatá vrstva hnoje 4,2 x 1,9 m (výšku podle náplně nastavuje hra)
  hnojiště     betonová plocha 14 x 9 m, zídky 1,4 m na třech stranách, otevřené k +Z (příjezd)
  hromada      hrouda hnoje 12 x 7,5 m o výšce 1 m (hra ji zvětšuje podle množství)
  buňky pole   strniště a zoraná půda s rozhozeným hnojem (5 x 5 m, jako lef_crops.py)
Počátek modelu = střed půdorysu na zemi.
"""
from __future__ import annotations

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
import lef_crops as C  # noqa: E402
from lef_farm import CONCRETE, DARK_METAL, STEEL, Builder  # noqa: E402
from meshkit import Mesh, box, cylinder, fbm, merge, write_glb  # noqa: E402

MACH = F.HERE.parent / "Assets" / "Models" / "machines"
FARM = F.HERE.parent / "Assets" / "Models" / "farm"
PAINT = dict(name="spreader red paint", color=(0.55, 0.09, 0.06), roughness=0.5, metallic=0.35)
PAINT_WORN = dict(name="spreader worn", color=(0.33, 0.18, 0.12), roughness=0.8, metallic=0.2)
RUBBER = dict(name="tyre rubber", color=(0.04, 0.04, 0.04), roughness=0.92)
RIM = dict(name="rim", color=(0.42, 0.34, 0.08), roughness=0.6, metallic=0.5)
MANURE = dict(name="manure", color=(0.13, 0.09, 0.055), roughness=0.97)


def save(b: Builder, out, name):
    out.mkdir(parents=True, exist_ok=True)
    parts = [(merge(*meshes), mat) for meshes, mat in b.parts.values()]
    write_glb(str(out / f"{name}.glb"), parts, name=name)
    tris = sum(len(m.I) for m, _ in parts)
    print(f"{name}.glb: {len(parts)} materiálů, {tris} trojúhelníků")


def wheel(b: Builder, x, z, r=0.55, w=0.38):
    """Kolo s osou podél Z, střed (x, r, z)."""
    t = cylinder(r, r, w, seg=24)
    t.rotate(90, 0, 0)            # osa Y -> Z (0..w)
    t.translate(x, r, z - w / 2)
    b.add(t, RUBBER)
    for i in range(18):           # běhoun: příčné výstupky
        a = 2 * math.pi * i / 18
        lug = box(0.07, 0.05, w * 0.9)
        lug.rotate(0, 0, math.degrees(a))
        lug.translate(x + math.cos(a) * (r + 0.01), r + math.sin(a) * (r + 0.01), z)
        b.add(lug, RUBBER)
    rim = cylinder(r * 0.6, r * 0.6, w + 0.02, seg=18)
    rim.rotate(90, 0, 0)
    rim.translate(x, r, z - (w + 0.02) / 2)
    b.add(rim, RIM)


def spreader():
    b = Builder()
    x0, x1 = -2.1, 2.3          # korba
    floor_y, top_y = 1.05, 1.85
    hw = 1.0
    # podvozek a oj
    b.box(DARK_METAL, -2.0, 0.82, -0.62, 2.35, 1.0, -0.48)
    b.box(DARK_METAL, -2.0, 0.82, 0.48, 2.35, 1.0, 0.62)
    for s in (-1, 1):
        bar = box(1.75, 0.14, 0.12)
        bar.rotate(0, math.degrees(math.atan2(0.5 * s, 1.4)), 0)
        bar.translate(-2.75, 0.78, 0.27 * s)
        b.add(bar, DARK_METAL)
    b.box(DARK_METAL, -3.55, 0.6, -0.1, -3.3, 0.78, 0.1)          # oko oje
    b.box(DARK_METAL, -2.6, 0.1, -0.05, -2.5, 0.8, 0.05)           # opěrná noha
    b.box(DARK_METAL, -2.7, 0.0, -0.15, -2.4, 0.06, 0.15)
    # tandemová náprava
    for ax in (-0.45, 0.75):
        b.box(STEEL, ax - 0.06, 0.5, -1.3, ax + 0.06, 0.62, 1.3)
        for s in (-1, 1):
            wheel(b, ax, s * 1.3)
    b.box(DARK_METAL, -0.7, 0.62, -1.35, 1.0, 0.82, -1.05)
    b.box(DARK_METAL, -0.7, 0.62, 1.05, 1.0, 0.82, 1.35)
    # blatníky
    for s in (-1, 1):
        b.box(PAINT, -1.2, 1.22, s * 1.05 - (0.4 if s > 0 else -0.0), 1.5, 1.26, s * 1.05 + (0.0 if s > 0 else -0.4))
    # korba: podlaha, bočnice s výztuhami, přední čelo s mříží
    b.box(PAINT_WORN, x0, floor_y - 0.06, -hw, x1, floor_y, hw)
    for s in (-1, 1):
        z0, z1 = (hw - 0.05, hw) if s > 0 else (-hw, -hw + 0.05)
        b.box(PAINT, x0, floor_y, z0, x1, top_y, z1)
        b.box(PAINT, x0, top_y - 0.08, z0 - 0.03 * s, x1, top_y, z1 + 0.06 * s)
        for x in np.linspace(x0 + 0.3, x1 - 0.3, 6):
            b.box(PAINT, x - 0.05, floor_y - 0.12, z1 if s > 0 else z0 - 0.06, x + 0.05, top_y, z1 + 0.06 if s > 0 else z0)
    b.box(PAINT, x0, floor_y, -hw, x0 + 0.05, top_y + 0.25, hw)
    for z in np.linspace(-hw + 0.15, hw - 0.15, 9):
        b.box(STEEL, x0 - 0.02, top_y + 0.25, z - 0.02, x0 + 0.02, top_y + 0.6, z + 0.02)
    b.box(STEEL, x0 - 0.03, top_y + 0.56, -hw, x0 + 0.03, top_y + 0.62, hw)
    # podlahový dopravník (příčné lišty řetězu)
    for x in np.linspace(x0 + 0.2, x1 - 0.1, 14):
        b.box(STEEL, x - 0.03, floor_y, -hw + 0.08, x + 0.03, floor_y + 0.03, hw - 0.08)
    # rozmetací ústrojí: rám a dva svislé válce se spirálovými noži
    b.box(PAINT, x1, floor_y - 0.1, -hw - 0.05, x1 + 0.55, floor_y, hw + 0.05)
    b.box(PAINT, x1, top_y + 0.1, -hw - 0.05, x1 + 0.55, top_y + 0.22, hw + 0.05)
    for s in (-1, 1):
        b.box(PAINT, x1, floor_y - 0.1, s * hw - 0.06, x1 + 0.55, top_y + 0.22, s * hw + 0.06)
    for s in (-1, 1):
        cz = s * 0.48
        rot = cylinder(0.12, 0.12, top_y + 0.1 - floor_y, seg=12)
        rot.translate(x1 + 0.28, floor_y, cz)
        b.add(rot, DARK_METAL)
        n = 26
        for i in range(n):
            t = i / (n - 1)
            a = t * 4 * math.pi * s
            y = floor_y + 0.05 + t * (top_y - floor_y)
            knife = box(0.36, 0.04, 0.05)
            knife.rotate(0, math.degrees(a), 0)
            knife.translate(x1 + 0.28 + math.cos(a) * 0.2, y, cz + math.sin(a) * 0.2)
            b.add(knife, STEEL)
    # hydraulika a světla
    b.box(DARK_METAL, -3.3, 0.85, 0.18, -2.1, 0.88, 0.21)
    for s in (-1, 1):
        b.box(dict(name="tail light", color=(0.6, 0.05, 0.03), roughness=0.3, emissive=(0.4, 0.02, 0.01), emissive_strength=1.0),
              x1 + 0.55, 0.95, s * 0.9 - 0.1, x1 + 0.58, 1.05, s * 0.9 + 0.1)
    save(b, MACH, "spreader")


def lumpy(sx, sz, height, nx, nz, seed, edge=0.12, dome=True):
    """Hrbolatá vrstva (hnůj): mřížka s fbm výškou, okraje spadají k nule."""
    P, I, Ccol = [], [], []
    for j in range(nz + 1):
        for i in range(nx + 1):
            u, v = i / nx, j / nz
            x, z = (u - 0.5) * sx, (v - 0.5) * sz
            P.append((x, 0, z))
    P = np.array(P, np.float32)
    n = fbm(P * np.array([1, 0, 1]) + np.array([0, seed * 3.1, 0]), scale=1.6, octaves=4, seed=seed)
    u = P[:, 0] / (sx / 2)
    v = P[:, 2] / (sz / 2)
    if dome:
        prof = np.clip(1 - np.maximum(np.abs(u), np.abs(v)) ** 4, 0, 1) * np.clip(1 - (u * u + v * v) * 0.35, 0, 1)
    else:
        prof = np.clip(1 - np.maximum(np.abs(u), np.abs(v)) ** 10, 0, 1)
    P[:, 1] = height * prof * (0.75 + 0.5 * n) + edge * (n - 0.5) * 0.3 * prof
    for j in range(nz):
        for i in range(nx):
            a = j * (nx + 1) + i
            I += [[a, a + nx + 1, a + 1], [a + 1, a + nx + 1, a + nx + 2]]
    m = Mesh(P, np.array(I))
    rng = np.random.default_rng(seed)
    shade = 0.45 + 0.35 * n + rng.normal(0, 0.05, len(P))
    straw = rng.random(len(P)) < 0.08
    col = np.stack([shade, shade, shade], 1)
    col[straw] = np.array([1.5, 1.35, 0.95]) * rng.uniform(0.8, 1.0, (straw.sum(), 1))
    m.C[:, :3] = col
    return m


def manure_load():
    b = Builder()
    b.add(lumpy(4.3, 1.9, 0.55, 36, 16, 3, dome=False), MANURE)
    save(b, MACH, "manure_load")


def manure_pad():
    b = Builder()
    b.box(CONCRETE, -7.0, -0.3, -4.5, 7.0, 0.12, 4.5)
    b.box(CONCRETE, -7.0, 0.12, -4.5, 7.0, 1.5, -4.2)
    for s in (-1, 1):
        x0, x1 = (6.75, 7.0) if s > 0 else (-7.0, -6.75)
        b.box(CONCRETE, x0, 0.12, -4.5, x1, 1.5, 3.6)
    # odtokový žlab vpředu a jímka
    b.box(dict(name="gutter grate", color=(0.08, 0.08, 0.08), roughness=0.6, metallic=0.6), -6.7, 0.121, 4.0, 6.7, 0.13, 4.25)
    b.box(CONCRETE, 7.2, -0.2, -1.2, 9.0, 0.3, 1.2)
    b.box(dict(name="lid", color=(0.2, 0.2, 0.2), roughness=0.5, metallic=0.7), 7.7, 0.3, -0.4, 8.5, 0.33, 0.4)
    save(b, FARM, "manure_pad")


def manure_pile():
    b = Builder()
    b.add(lumpy(12.4, 7.6, 1.0, 64, 40, 11), MANURE)
    save(b, FARM, "manure_pile")


# ------------------------------------------------------------------ buňky pole s rozhozeným hnojem
def manure_specks(img, seed, n, light=False):
    rng = np.random.default_rng(seed)
    d = ImageDraw.Draw(img)
    W = img.size[0]
    a = np.asarray(img, np.float32)
    a = a * 0.72 + np.array([70, 52, 36]) * 0.28          # celkově tmavší a hnědší (rozhozený hnůj)
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    for _ in range(n):
        x, y = rng.uniform(0, W), rng.uniform(0, W)
        r = rng.uniform(1.0, 3.2)
        k = rng.uniform(0.75, 1.15)
        c = (int(84 * k), int(62 * k), int(42 * k))
        d.ellipse([x - r, y - r * rng.uniform(0.5, 1), x + r, y + r], fill=c)
        if rng.random() < 0.35:   # stébla slámy z podestýlky
            L = rng.uniform(5, 14)
            a = rng.uniform(0, math.pi)
            s = rng.uniform(0.8, 1.05)
            d.line([(x, y), (x + math.cos(a) * L, y + math.sin(a) * L)], fill=(int(176 * s), int(150 * s), int(92 * s)), width=2)
    return img.filter(ImageFilter.GaussianBlur(0.9))


def manure_cells():
    stub = Image.open(C.TEX / "stubble_top.png").convert("RGB")
    t1 = C.TEX / "stubble_manure_top.png"
    manure_specks(stub, 21, 2600).save(t1)
    C.crop_patch("stubble_manure", C.TEX / "stubble.png", 0.14, cards=0, top=t1)
    soil = Image.open(C.ROOT / "Assets" / "Textures" / "terrain" / "pole_albedo.jpg").convert("RGB").resize((512, 512))
    a = np.asarray(soil, np.float32) * np.array([0.62, 0.55, 0.5])
    t2 = C.TEX / "soil_manure.png"
    manure_specks(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), 22, 2200).save(t2)
    nx, nz, ridges, amp = 4, 56, 14, 0.2
    rng = np.random.default_rng(3)
    P, UV, I = [], [], []
    for j in range(nz + 1):
        z = -C.CELL / 2 + C.CELL * j / nz
        y = 0.04 + amp * (0.5 + 0.5 * math.cos(2 * math.pi * j / 4)) + rng.uniform(0, amp * 0.15)
        for i in range(nx + 1):
            x = -C.CELL / 2 - 0.02 + (C.CELL + 0.04) * i / nx
            P.append((x, y + rng.uniform(-0.01, 0.01), z))
            UV.append(((x + C.CELL / 2) / C.CELL, (z + C.CELL / 2) / C.CELL))
    for j in range(nz):
        for i in range(nx):
            a0 = j * (nx + 1) + i
            I += [[a0, a0 + nx + 1, a0 + 1], [a0 + 1, a0 + nx + 1, a0 + nx + 2]]
    m = Mesh(np.array(P, np.float32), np.array(I))
    m.UV = np.array(UV, np.float32)
    write_glb(str(C.OUT / "soil_manure.glb"), [(m, dict(name="soil manure", texture=str(t2), roughness=0.95))], name="soil_manure")
    print("stubble_manure.glb, soil_manure.glb")


if __name__ == "__main__":
    spreader()
    manure_load()
    manure_pad()
    manure_pile()
    manure_cells()
