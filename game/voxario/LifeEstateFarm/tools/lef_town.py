#!/usr/bin/env python3
"""Okresní město Kamenice (etapa 8) – stavby ve skutečné velikosti, generované kódem (vlastní tvorba).

  python3 tools/lef_town.py          -> Assets/Models/town/*.glb

Rozměry (metry):
  měšťanský dům   9 x 12 m, přízemí 3,8 m s obchodem (výloha, pult, regály, sklad), dvě patra po 3,2 m,
                  sedlová střecha 45° s hřebenem souběžně s ulicí, okna 1,2 x 1,6 m
  kostel          loď 22 x 12 m (zdi 9 m), věž 6 x 6 m (30 m + jehlan 12 m), lavice, oltář, vysoká okna
  stánek na trhu  3 x 1,6 m, pruhovaná plachta, bedny se zeleninou
  čerpací stanice přístřešek 16 x 9 m (5,2 m), dva výdejní ostrůvky, prodejna 10 x 7 m s pultem, ceník na sloupu
  zastávka        přístřešek 4 x 1,6 m s lavičkou a označníkem
  lampa           veřejné osvětlení 5 m
  náměstí         dlážděná plocha 80 x 76 m, kašna o průměru 7 m
Počátek modelu = střed půdorysu na úrovni terénu, vchod míří na +Z. Kolize sítě (collider = "mesh").
"""
from __future__ import annotations

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
from lef_farm import (BRICK, CERAMIC, CONCRETE, COUNTER, DARK_METAL, FLOOR, FRAME, GLASS, LAMP, PLASTER,  # noqa: E402
                      STEEL, TILE_FLOOR, TILES, TIMBER, WALL_IN, Builder, ceiling_lamp, door, gable_roof, prism_x, table,
                      chair, wall, window)
from meshkit import box, cone, cylinder, merge, write_glb  # noqa: E402

OUT = F.HERE.parent / "Assets" / "Models" / "town"
STONE = dict(F.pbr("beton", 1.4), name="kamen", color=(0.78, 0.76, 0.72))
PAVING = dict(F.pbr("dlazba", 0.9), name="dlazba namesti", color=(0.82, 0.8, 0.76))
COPPER = dict(name="med patina", color=(0.32, 0.52, 0.44), roughness=0.55, metallic=0.4)
WATER = dict(name="water", color=(0.1, 0.18, 0.2), roughness=0.04, metallic=0.1)
WHITE = dict(name="white", color=(0.93, 0.93, 0.9), roughness=0.5)
RED = dict(name="red", color=(0.72, 0.12, 0.1), roughness=0.6)
YELLOW = dict(name="yellow", color=(0.95, 0.76, 0.12), roughness=0.5)
GREEN = dict(name="green veg", color=(0.25, 0.5, 0.14), roughness=0.7)
ORANGE = dict(name="orange veg", color=(0.9, 0.45, 0.1), roughness=0.6)
TOMATO = dict(name="tomato", color=(0.75, 0.1, 0.06), roughness=0.35)
POTATO = dict(name="potato", color=(0.62, 0.5, 0.32), roughness=0.9)


def save(b: Builder, name: str):
    OUT.mkdir(parents=True, exist_ok=True)
    parts = [(merge(*meshes), mat) for meshes, mat in b.parts.values()]
    write_glb(str(OUT / f"{name}.glb"), parts, name=name)
    tris = sum(len(m.I) for m, _ in parts)
    print(f"{name}.glb: {len(parts)} materiálů, {tris} trojúhelníků")


def rotate_all(b: Builder, yaw: float):
    for meshes, _ in b.parts.values():
        for m in meshes:
            m.rotate(0, yaw, 0)


# ------------------------------------------------------------------ měšťanský dům s obchodem
def townhouse(name, plaster, roof, sign_color, interior="shop"):
    b = Builder()
    W, D = 9.0, 12.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.45
    fy = 0.3
    H0 = fy + 3.8            # strop přízemí
    floors = [H0, H0 + 3.2]  # podlahy pater
    eave = H0 + 6.4 + 0.25
    b.box(STONE, x0 - 0.05, -0.8, z0 - 0.05, x1 + 0.05, fy, z1 + 0.05)
    b.box(FLOOR if interior == "cafe" else TILE_FLOOR, x0 + t, fy - 0.02, z0 + t, x1 - t, fy, z1 - t)
    b.box(STONE, -3.6, -0.3, z1, -2.4, fy, z1 + 0.5)     # schod ke dveřím
    door_o = (-3.0, 1.2, fy, fy + 2.4)
    shopwin = (1.3, 4.6, fy + 0.5, fy + 3.0)
    upper = lambda y: [(c, 1.2, y + 0.9, y + 2.5) for c in (-2.8, 0.0, 2.8)]  # noqa: E731
    front = [door_o, shopwin] + upper(floors[0] + 0.25) + upper(floors[1] + 0.25)
    back = [(0.0, 1.2, fy + 1.0, fy + 2.4)] + upper(floors[0] + 0.25) + upper(floors[1] + 0.25)
    for mat, a, bb in ((plaster, 0.0, 0.25), (WALL_IN, 0.25, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy, eave, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy, eave, back)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy, eave)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy, eave)
    for c, w, bot, tp in front[1:]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in back:
        window(b, "x", z0 + t / 2, c, w, bot, tp, t)
    # kamenný sokl, kordonová římsa nad přízemím a korunní římsa
    b.box(STONE, x0 - 0.06, fy, z1 - 0.02, -3.6, fy + 0.45, z1 + 0.06)      # sokl s přerušením u dveří
    b.box(STONE, -2.4, fy, z1 - 0.02, x1 + 0.06, fy + 0.45, z1 + 0.06)
    b.box(STONE, x0 - 0.06, H0 + 0.05, z1 - 0.02, x1 + 0.06, H0 + 0.3, z1 + 0.14)
    b.box(STONE, x0 - 0.1, eave - 0.3, z0 - 0.14, x1 + 0.1, eave, z1 + 0.14)
    # šambrány oken v patrech
    for y in (floors[0] + 0.25, floors[1] + 0.25):
        for c in (-2.8, 0.0, 2.8):
            b.box(STONE, c - 0.75, y + 2.5, z1 - 0.02, c + 0.75, y + 2.7, z1 + 0.1)
            b.box(STONE, c - 0.72, y + 0.75, z1 - 0.02, c + 0.72, y + 0.88, z1 + 0.16)
    # stropy pater (horní patra nejsou přístupná – okna jsou tmavá)
    for y in floors:
        b.box(FLOOR, x0 + 0.1, y, z0 + 0.1, x1 - 0.1, y + 0.25, z1 - 0.1)
    b.box(FLOOR, x0, eave, z0, x1, eave + 0.2, z1)
    pitch = 45.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(eave + 0.2, z0), (eave + 0.2, z1), (eave + 0.2 + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + 0.35), plaster)
    b.add(prism_x(gable, x1 - 0.35, x1), plaster)
    ridge = gable_roof(b, roof, x0, x1, z0, z1, eave + 0.2, pitch, overhang=0.35)
    b.box(BRICK, 2.2, eave, -2.0, 2.8, ridge + 0.7, -1.4)
    # vikýř do ulice: čelo stojí na střeše (střecha 45° je v z1-0,6 ve výšce římsy + 0,8 m), okno celé nad krytinou,
    # stříška zajíždí do střechy (dřív bylo okno vikýře napůl schované ve střeše)
    zf = z1 - 0.6
    ry = eave + 0.2 + (z1 - zf)               # výška střechy u čela vikýře
    b.box(plaster, -0.9, ry - 0.3, zf - 2.2, 0.9, ry + 1.45, zf)
    b.box(FRAME, -0.62, ry + 0.12, zf - 0.03, 0.62, ry + 1.25, zf + 0.03)
    b.box(GLASS, -0.55, ry + 0.19, zf + 0.0, 0.55, ry + 1.18, zf + 0.04)
    b.box(roof, -1.1, ry + 1.45, zf - 2.6, 1.1, ry + 1.62, zf + 0.25)
    # štít obchodu nad výlohou (název nese hra jako popisek)
    b.box(dict(name="sign " + name, color=sign_color, roughness=0.45), -1.2, fy + 3.12, z1, 3.9, fy + 3.62, z1 + 0.12)
    # vchodové dveře (zárubeň, křídlo otevřené dovnitř)
    door(b, "x", z1 - t, z1, 1, -3.0, 1.2, fy, fy + 2.4)
    # přízemí: prodejna vpředu, příčka se dveřmi do skladu
    wall(b, WALL_IN, "x", -1.6, -1.45, x0 + t, x1 - t, fy, H0, [(-2.6, 0.9, fy, fy + 2.1)])
    if interior == "cafe":
        b.box(TIMBER, 1.6, fy, -1.4, 3.9, fy + 1.05, -0.8)
        b.box(COUNTER, 1.55, fy + 1.05, -1.45, 3.95, fy + 1.1, -0.75)
        b.box(STEEL, 2.4, fy + 1.1, -1.35, 2.9, fy + 1.55, -1.0)                       # kávovar
        for tx, tz in ((-2.4, 3.6), (0.2, 3.6), (-2.4, 1.2), (0.2, 1.2), (2.8, 3.6)):
            table(b, tx, tz, fy, 0.8, 0.8)
            chair(b, tx - 0.55, tz, fy, 1)
            chair(b, tx + 0.55, tz, fy, -1)
    else:
        b.box(TIMBER, -0.6, fy, -0.9, 2.6, fy + 1.0, -0.3)
        b.box(COUNTER, -0.65, fy + 1.0, -0.95, 2.65, fy + 1.05, -0.25)
        for sx in (x0 + t, x1 - t - 0.45):
            b.box(TIMBER, sx, fy, -1.2, sx + 0.45, fy + 2.2, 5.2)
            for y in (0.5, 1.0, 1.5, 2.0):
                b.box(TIMBER, sx, fy + y, -1.2, sx + 0.45, fy + y + 0.03, 5.2)
        b.box(GLASS, -1.0, fy + 0.2, 4.2, 3.5, fy + 0.9, 5.2)                            # vitrína ve výloze
    # sklad: bedny
    for i in range(3):
        b.box(TIMBER, -3.6 + i * 1.3, fy, -5.2, -2.6 + i * 1.3, fy + 0.8, -4.2)
    for lx, lz in ((-2.0, 2.4), (2.0, 2.4), (0.0, -3.6)):
        ceiling_lamp(b, lx, lz, H0)
    save(b, name)


# ------------------------------------------------------------------ kostel
def church():
    """Stavěno s lodí podél X a věží na +X, nakonec otočeno o 90°, aby vchod mířil na +Z."""
    b = Builder()
    L0, L1, z0, z1 = -11.0, 10.0, -6.0, 6.0
    t = 0.8
    fy = 0.4
    H = 9.0
    b.box(STONE, L0 - 3.0, -0.8, z0 - 0.1, 16.1, fy, z1 + 0.1)
    b.box(STONE, L0 + t, fy - 0.02, z0 + t, L1, fy, z1 - t)
    tall = lambda c: (c, 1.5, fy + 2.6, fy + 7.0)  # noqa: E731
    side = [tall(-7.5), tall(-3.0), tall(1.5), tall(6.0)]
    for mat, a, bb in ((PLASTER, 0.0, 0.3), (WALL_IN, 0.3, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, L0 + a, L1, fy, H, side)
        wall(b, mat, "x", z0 + a, z0 + bb, L0 + a, L1, fy, H, side)
        wall(b, mat, "z", L0 + a, L0 + bb, z0 + bb, z1 - bb, fy, H)
    # presbytář (půlkruhový závěr naznačený kratší užší částí)
    b.box(PLASTER, L0 - 3.0, fy, -3.6, L0, H - 1.5, -3.0)
    b.box(PLASTER, L0 - 3.0, fy, 3.0, L0, H - 1.5, 3.6)
    b.box(PLASTER, L0 - 3.6, fy, -3.6, L0 - 3.0, H - 1.5, 3.6)
    b.box(TILES, L0 - 3.8, H - 1.5, -3.9, L0 + 0.1, H - 1.2, 3.9)
    for c, w, bot, tp in side:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
        window(b, "x", z0 + t / 2, c, w, bot, tp, t)
    b.box(STONE, L0 - 0.05, H - 0.4, z0 - 0.2, L1, H, z1 + 0.2)
    pitch = 52.0
    rise = (z1 - z0) / 2 * math.tan(math.radians(pitch))
    gable = [(H, z0), (H, z1), (H + rise, 0.0)]
    b.add(prism_x(gable, L0, L0 + 0.4), PLASTER)
    ridge = gable_roof(b, TILES, L0, L1, z0, z1, H, pitch, overhang=0.4)
    # věž
    T0, T1, tz0, tz1 = 10.0, 16.0, -3.0, 3.0
    TH = 28.0
    tt = 0.7
    tdoor = [(0.0, 1.8, fy, fy + 3.4)]
    bells = [(0.0, 1.4, TH - 5.0, TH - 1.6)]
    for mat, a, bb in ((PLASTER, 0.0, 0.3), (WALL_IN, 0.3, tt)):
        wall(b, mat, "z", T1 - bb, T1 - a, tz0 + a, tz1 - a, fy, TH, tdoor + bells)
        wall(b, mat, "z", T0 + a, T0 + bb, tz0 + a, tz1 - a, fy, TH, [(0.0, 2.0, fy, fy + 3.6)] + bells)
        wall(b, mat, "x", tz1 - bb, tz1 - a, T0, T1, fy, TH, bells)
        wall(b, mat, "x", tz0 + a, tz0 + bb, T0, T1, fy, TH, bells)
    door(b, "z", T1 - tt, T1, 1, 0.0, 1.8, fy, fy + 3.4, double=True)
    # vstup do lodi z věže: otvor ve štítové zdi lodi
    for mat, a, bb in ((PLASTER, 0.0, 0.3), (WALL_IN, 0.3, t)):
        wall(b, mat, "z", L1 - bb, L1 - a, z0 + bb, z1 - bb, fy, H, [(0.0, 2.0, fy, fy + 3.6)])
    b.add(prism_x(gable, L1 - 0.4, L1), PLASTER)
    for y in (fy + 3.8, 12.0, 20.0):
        b.box(FLOOR, T0 + tt, y, tz0 + tt, T1 - tt, y + 0.25, tz1 - tt)
    b.box(STONE, T0 - 0.15, TH - 0.5, tz0 - 0.15, T1 + 0.15, TH, tz1 + 0.15)
    b.box(STONE, T0 - 0.1, H, tz0 - 0.1, T1 + 0.1, H + 0.35, tz1 + 0.1)
    # hodiny na všech stranách
    cx, cz = (T0 + T1) / 2, 0.0
    for nx, nz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        px, pz = cx + nx * 3.02, cz + nz * 3.02
        disc = cylinder(1.1, 1.1, 0.08, seg=24)
        disc.rotate(90, 0, 0) if nz else disc.rotate(0, 0, 90)
        disc.translate(px, TH - 8.0, pz)
        b.add(disc, WHITE)
        hand = box(0.08 if nz else 0.04, 0.9, 0.04 if nz else 0.08, center=(px + nx * 0.06, TH - 7.65, pz + nz * 0.06))
        b.add(hand, DARK_METAL)
        hand2 = box(0.6 if nz else 0.04, 0.08, 0.04 if nz else 0.6, center=(px + nx * 0.06 + (0.3 if nz else 0), TH - 8.0,
                                                                          pz + nz * 0.06 + (0 if nz else 0.3)))
        b.add(hand2, DARK_METAL)
    # jehlan s křížem
    sp = cone(3.0 * math.sqrt(2) + 0.25, 12.0, seg=4)
    sp.rotate(0, 45, 0)
    sp.translate(cx, TH, cz)
    b.add(sp, COPPER)
    b.box(DARK_METAL, cx - 0.06, TH + 11.6, cz - 0.06, cx + 0.06, TH + 13.6, cz + 0.06)
    b.box(DARK_METAL, cx - 0.06, TH + 12.7, cz - 0.5, cx + 0.06, TH + 12.84, cz + 0.5)
    b.box(DARK_METAL, cx - 0.5, TH + 12.7, cz - 0.06, cx + 0.5, TH + 12.84, cz + 0.06)
    # schody před vchodem
    for i in range(3):
        b.box(STONE, T1, -0.3, -2.0, T1 + 1.4 - i * 0.45, fy - 0.27 * i + 0.0, 2.0)
    # interiér: lavice, oltář, kazatelna, lustry
    for i in range(7):
        x = 6.5 - i * 2.1
        for zc in (-3.0, 3.0):
            b.box(TIMBER, x - 0.25, fy, zc - 2.1, x + 0.25, fy + 0.45, zc + 2.1)
            b.box(TIMBER, x + 0.25, fy, zc - 2.1, x + 0.35, fy + 0.95, zc + 2.1)
    b.box(STONE, L0 - 2.4, fy, -1.2, L0 - 1.2, fy + 1.05, 1.2)
    b.box(WHITE, L0 - 2.45, fy + 1.05, -1.25, L0 - 1.15, fy + 1.1, 1.25)
    b.box(dict(name="gilt", color=(0.83, 0.66, 0.28), roughness=0.3, metallic=0.9), L0 - 3.5, fy + 1.5, -1.0, L0 - 3.4, fy + 5.0, 1.0)
    b.box(TIMBER, L0 + 1.5, fy, z0 + t, L0 + 2.6, fy + 2.6, z0 + t + 1.0)
    for lx in (-6.0, 0.0, 5.0):
        ceiling_lamp(b, lx, 0.0, H)
    rotate_all(b, -90.0)
    save(b, "church")
    print(f"  kostel: hřeben lodi {ridge:.1f} m, věž s křížem {TH + 13.6:.1f} m")


# ------------------------------------------------------------------ trh, kašna, lampa, náměstí
def market_stall():
    b = Builder()
    w, d = 3.0, 1.6
    b.box(TIMBER, -w / 2, 0.82, -d / 2, w / 2, 0.88, d / 2)
    for sx in (-1, 1):
        for sz in (-1, 1):
            h = 2.6 if sz > 0 else 2.2
            b.box(TIMBER, sx * (w / 2 - 0.05) - 0.04, 0.0, sz * (d / 2 - 0.05) - 0.04, sx * (w / 2 - 0.05) + 0.04, h,
                  sz * (d / 2 - 0.05) + 0.04)
    b.box(TIMBER, -w / 2, 0.15, -d / 2, w / 2, 0.2, d / 2)
    # pruhovaná plachta (sklon do ulice na +Z)
    n = 8
    for i in range(n):
        xa = -w / 2 - 0.1 + i * (w + 0.2) / n
        m = box((w + 0.2) / n, 0.03, d + 0.6, center=(xa + (w + 0.2) / n / 2, 0, 0))
        m.rotate(-12, 0, 0)
        m.translate(0, 2.42, 0.1)
        b.add(m, RED if i % 2 == 0 else WHITE)
    # bedny se zeleninou
    goods = [TOMATO, GREEN, ORANGE, POTATO, GREEN, TOMATO]
    for i, mat in enumerate(goods):
        x = -1.25 + (i % 3) * 0.85
        z = -0.35 if i < 3 else 0.35
        b.box(TIMBER, x - 0.38, 0.88, z - 0.3, x + 0.38, 1.02, z + 0.3)
        for k in range(3):
            for j in range(2):
                b.box(mat, x - 0.3 + k * 0.22, 1.0, z - 0.2 + j * 0.24, x - 0.14 + k * 0.22, 1.12, z - 0.04 + j * 0.24)
    for i in range(3):
        b.box(TIMBER, -1.3 + i * 0.95, 0.0, -d / 2 - 0.7, -0.6 + i * 0.95, 0.4, -d / 2 - 0.15)
    save(b, "market_stall")


def fountain():
    b = Builder()
    ring = cylinder(3.5, 3.5, 0.7, seg=32)
    ring.translate(0, 0.0, 0)
    b.add(ring, STONE)
    inner = cylinder(3.15, 3.15, 0.05, seg=32)
    inner.translate(0, 0.55, 0)
    b.add(inner, WATER)
    b.add(cylinder(0.45, 0.35, 2.4, seg=16).translate(0, 0.6, 0), STONE)
    b.add(cylinder(1.2, 1.0, 0.25, seg=24).translate(0, 2.2, 0), STONE)
    b.add(cylinder(0.25, 0.18, 1.0, seg=12).translate(0, 2.45, 0), STONE)
    save(b, "fountain")


def street_lamp():
    b = Builder()
    b.add(cylinder(0.13, 0.09, 0.6, seg=12), DARK_METAL)
    b.add(cylinder(0.07, 0.05, 4.6, seg=10).translate(0, 0.6, 0), DARK_METAL)
    b.box(DARK_METAL, -0.04, 4.9, -0.04, 0.04, 4.96, 0.75)
    b.add(cylinder(0.28, 0.12, 0.3, seg=12).translate(0, 4.65, 0.75), DARK_METAL)
    b.add(cylinder(0.2, 0.2, 0.06, seg=12).translate(0, 4.6, 0.75), LAMP)
    save(b, "street_lamp")


def square():
    b = Builder()
    b.box(PAVING, -40.0, -1.0, -38.0, 40.0, 0.06, 38.0)
    # obrubníky
    for x0, z0, x1, z1 in ((-40.2, -38.2, 40.2, -38.0), (-40.2, 38.0, 40.2, 38.2), (-40.2, -38.0, -40.0, 38.0), (40.0, -38.0, 40.2, 38.0)):
        b.box(STONE, x0, -1.0, z0, x1, 0.12, z1)
    # lavičky
    for x, z in ((-9.0, -6.0), (9.0, -6.0), (-9.0, 6.0), (9.0, 6.0)):
        b.box(TIMBER, x - 0.9, 0.42, z - 0.22, x + 0.9, 0.47, z + 0.22)
        for sx in (-0.75, 0.75):
            b.box(DARK_METAL, x + sx - 0.04, 0.06, z - 0.2, x + sx + 0.04, 0.42, z + 0.2)
    save(b, "square")


# ------------------------------------------------------------------ čerpací stanice a zastávka
def fuel_station():
    b = Builder()
    b.box(CONCRETE, -12.0, -0.5, -11.5, 12.0, 0.1, 13.0)
    # prodejna 10 x 7 m vzadu
    x0, x1, z0, z1 = -5.0, 5.0, -10.5, -3.5
    t = 0.3
    fy = 0.12
    H = 3.4
    front = [(-2.5, 1.6, fy, fy + 2.3), (1.6, 4.2, fy + 0.4, fy + 2.6)]
    for mat, a, bb in ((WHITE, 0.0, 0.15), (WALL_IN, 0.15, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy, H, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy, H)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy, H, [(-7.0, 1.4, fy + 0.9, fy + 2.2)])
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy, H)
    window(b, "x", z1 - t / 2, 1.6, 4.2, fy + 0.4, fy + 2.6, t)
    window(b, "z", x0 + t / 2, -7.0, 1.4, fy + 0.9, fy + 2.2, t)
    door(b, "x", z1 - t, z1, 1, -2.5, 1.6, fy, fy + 2.3, kind="glass", double=True)
    b.box(DARK_METAL, x0 - 0.2, H, z0 - 0.2, x1 + 0.2, H + 0.35, z1 + 0.2)
    b.box(dict(name="station green", color=(0.1, 0.45, 0.25), roughness=0.4), x0 - 0.22, H - 0.1, z1, x1 + 0.22, H + 0.4, z1 + 0.1)
    b.box(TIMBER, -1.0, fy, -7.4, 3.6, fy + 1.0, -6.8)
    b.box(COUNTER, -1.05, fy + 1.0, -7.45, 3.65, fy + 1.05, -6.75)
    for sx in (-4.5, -2.6):
        b.box(STEEL, sx, fy, -10.1, sx + 1.6, fy + 1.8, -9.6)
    b.box(CERAMIC, 2.6, fy, -10.15, 4.6, fy + 2.0, -9.4)
    b.box(GLASS, 2.7, fy + 0.3, -9.4, 4.5, fy + 1.9, -9.38)
    ceiling_lamp(b, 0.0, -7.0, H)
    # přístřešek nad stojany
    for cx in (-6.5, 6.5):
        for cz in (2.0, 8.0):
            b.box(WHITE, cx - 0.2, 0.1, cz - 0.2, cx + 0.2, 5.2, cz + 0.2)
    b.box(WHITE, -8.0, 5.2, -0.5, 8.0, 5.9, 10.5)
    b.box(dict(name="station green", color=(0.1, 0.45, 0.25), roughness=0.4), -8.05, 5.3, 10.5, 8.05, 5.8, 10.6)
    b.box(LAMP, -7.0, 5.15, 0.0, 7.0, 5.2, 10.0)
    # výdejní ostrůvky a stojany
    for px in (-3.5, 3.5):
        b.box(CONCRETE, px - 0.6, 0.1, 1.5, px + 0.6, 0.28, 8.5)
        b.box(WHITE, px - 0.35, 0.28, 4.4, px + 0.35, 2.1, 5.6)
        b.box(dict(name="pump panel", color=(0.08, 0.1, 0.1), roughness=0.2), px - 0.36, 1.3, 4.6, px + 0.36, 1.8, 5.4)
        for s in (-1, 1):
            b.box(DARK_METAL, px + s * 0.36, 0.9, 4.75, px + s * 0.44, 1.2, 4.95)
    # ceník na sloupu (čísla nese hra)
    b.box(DARK_METAL, 9.6, 0.1, 10.8, 10.0, 7.0, 11.2)
    b.box(dict(name="station green", color=(0.1, 0.45, 0.25), roughness=0.4), 8.4, 4.6, 10.7, 11.2, 7.4, 11.3)
    b.box(WHITE, 8.6, 4.8, 11.3, 11.0, 6.0, 11.32)
    save(b, "fuel_station")


def bus_stop():
    b = Builder()
    w, d = 4.0, 1.6
    b.box(CONCRETE, -w / 2 - 0.5, -0.3, -d / 2 - 0.2, w / 2 + 0.5, 0.15, d / 2 + 0.6)
    for sx in (-1, 1):
        b.box(DARK_METAL, sx * w / 2 - 0.05, 0.15, -d / 2, sx * w / 2 + 0.05, 2.5, -d / 2 + 0.1)
        b.box(DARK_METAL, sx * w / 2 - 0.05, 0.15, d / 2 - 0.1, sx * w / 2 + 0.05, 2.5, d / 2)
        b.box(GLASS, sx * w / 2 - 0.02, 0.4, -d / 2 + 0.1, sx * w / 2 + 0.02, 2.3, d / 2 - 0.3)
    b.box(GLASS, -w / 2, 0.4, -d / 2 + 0.02, w / 2, 2.3, -d / 2 + 0.06)
    b.box(DARK_METAL, -w / 2 - 0.1, 2.5, -d / 2 - 0.1, w / 2 + 0.1, 2.6, d / 2 + 0.2)
    b.box(TIMBER, -1.5, 0.45, -d / 2 + 0.15, 1.5, 0.5, -d / 2 + 0.55)
    for sx in (-1.3, 1.3):
        b.box(DARK_METAL, sx - 0.03, 0.15, -d / 2 + 0.2, sx + 0.03, 0.45, -d / 2 + 0.5)
    # označník zastávky
    b.box(DARK_METAL, w / 2 + 0.6, 0.15, d / 2 + 0.2, w / 2 + 0.68, 2.7, d / 2 + 0.28)
    b.box(YELLOW, w / 2 + 0.3, 2.2, d / 2 + 0.28, w / 2 + 0.98, 2.75, d / 2 + 0.31)
    b.box(WHITE, w / 2 + 0.3, 1.7, d / 2 + 0.28, w / 2 + 0.98, 2.15, d / 2 + 0.31)
    save(b, "bus_stop")


def bus():
    """Linkový autobus 10,5 m (vlastní tvar, bez značky) – jen kulisa, jezdí po silnici."""
    b = Builder()
    L, W, H = 10.5, 2.5, 3.0
    body = dict(name="bus body", color=(0.86, 0.82, 0.2), roughness=0.35, metallic=0.2)
    b.add(box(W, H - 0.55, L, center=(0, 0.55 + (H - 0.55) / 2, 0), bevel=0.12), body)
    b.box(GLASS, -W / 2 - 0.02, 1.45, -L / 2 + 0.6, W / 2 + 0.02, 2.55, L / 2 - 0.3)
    b.box(GLASS, -W / 2 + 0.15, 1.0, L / 2 + 0.0, W / 2 - 0.15, 2.7, L / 2 + 0.03)
    b.box(dict(name="bus stripe", color=(0.1, 0.2, 0.45), roughness=0.4), -W / 2 - 0.03, 1.1, -L / 2 + 0.2, W / 2 + 0.03,
          1.3, L / 2 - 0.2)
    for z in (-L / 2 + 2.0, L / 2 - 2.2):
        for sx in (-1, 1):
            wheel = cylinder(0.5, 0.5, 0.3, seg=16)
            wheel.rotate(0, 0, 90)
            wheel.translate(sx * (W / 2 - 0.12), 0.5, z)
            b.add(wheel, DARK_METAL)
    b.box(LAMP, -W / 2 + 0.2, 0.75, L / 2 + 0.01, -W / 2 + 0.5, 0.95, L / 2 + 0.04)
    b.box(LAMP, W / 2 - 0.5, 0.75, L / 2 + 0.01, W / 2 - 0.2, 0.95, L / 2 + 0.04)
    save(b, "bus")


def generate():
    plasters = [((1.0, 0.86, 0.62), "zluta"), ((0.95, 0.72, 0.6), "ruzova"), ((0.78, 0.86, 0.9), "modra"),
                ((0.94, 0.94, 0.9), "bila"), ((0.85, 0.9, 0.72), "zelena"), ((0.98, 0.8, 0.5), "okrova")]
    dark_tiles = dict(TILES, name="tasky tmave", color=(0.55, 0.5, 0.52))
    signs = [(0.45, 0.12, 0.1), (0.1, 0.25, 0.45), (0.12, 0.35, 0.18), (0.3, 0.2, 0.1), (0.35, 0.1, 0.35), (0.15, 0.15, 0.15)]
    for i, (col, nm) in enumerate(plasters):
        townhouse(f"townhouse_{chr(97 + i)}", dict(PLASTER, name="omitka " + nm, color=col), dark_tiles if i % 2 else TILES,
                  signs[i], interior="cafe" if i == 2 else "shop")
    church()
    market_stall()
    fountain()
    street_lamp()
    square()
    fuel_station()
    bus_stop()
    bus()


if __name__ == "__main__":
    generate()
