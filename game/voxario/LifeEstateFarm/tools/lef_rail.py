#!/usr/bin/env python3
"""Železnice u Kamenice (etapa 10) – trať, nádraží, silo a vlaky ve skutečné velikosti, generované kódem.

  python3 tools/lef_rail.py          -> Assets/Models/rail/*.glb

Rozměry (metry):
  kolej           úsek 20 m: štěrkové lože 3,4 m, betonové pražce po 0,6 m, kolejnice rozchod 1,435 m (temeno 0,35 m)
  most            ocelový příhradový most 40 m přes řeku (pilíře do koryta)
  nádraží         výpravní budova 20 x 9 m (přízemí s čekárnou a pokladnou, patro byt), nástupiště 80 m
                  (výška 0,55 m) se zastřešením 30 m; trať leží 16 m od osy budovy (+Z)
  silo            4 betonová sila o průměru 7 m a výšce 24 m, elevátorová věž 34 m, příjmový koš s roštem
                  pod přístřeškem (vjezd z jihu), výsypka nad vlečkou (22,5 m od osy sil, +Z), kancelář s váhou
  lokomotiva      motorová lokomotiva 15 m (kabina vpředu, kapota), bez značek
  vůz na obilí    výsypný vůz 14 m se čtyřmi násypkami
  motorák         osobní motorový vůz 18 m s okny a dveřmi
Počátek modelu = střed půdorysu na temeni kolejnice / terénu. Vozy míří podélně na +X.
"""
from __future__ import annotations

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
from lef_farm import (CONCRETE, COUNTER, DARK_METAL, FLOOR, GLASS, LAMP, PLASTER, STEEL, TILES, TIMBER, WALL_IN,  # noqa: E402
                      Builder, ceiling_lamp, wall, window)
from meshkit import box, cylinder, merge, write_glb  # noqa: E402

OUT = F.HERE.parent / "Assets" / "Models" / "rail"
BALLAST = dict(F.pbr("beton", 0.8), name="sterk loze", color=(0.58, 0.55, 0.52))
SLEEPER = dict(name="prazec beton", color=(0.6, 0.59, 0.56), roughness=0.9)
RAIL = dict(name="kolejnice", color=(0.45, 0.42, 0.4), roughness=0.35, metallic=0.85)
RUST = dict(name="rez", color=(0.36, 0.22, 0.14), roughness=0.85, metallic=0.2)
WHITE = dict(name="white", color=(0.93, 0.93, 0.9), roughness=0.5)
RED = dict(name="red", color=(0.7, 0.13, 0.1), roughness=0.45, metallic=0.2)
BLUE = dict(name="blue paint", color=(0.12, 0.25, 0.48), roughness=0.4, metallic=0.25)
GREY = dict(name="grey paint", color=(0.55, 0.56, 0.56), roughness=0.5, metallic=0.3)
SILO = dict(name="beton silo", color=(0.8, 0.79, 0.75), roughness=0.85)
YELLOW = dict(name="yellow", color=(0.95, 0.76, 0.12), roughness=0.5)
GAUGE = 1.435
RAIL_TOP = 0.35


def save(b: Builder, name: str):
    OUT.mkdir(parents=True, exist_ok=True)
    parts = [(merge(*meshes), mat) for meshes, mat in b.parts.values()]
    write_glb(str(OUT / f"{name}.glb"), parts, name=name)
    tris = sum(len(m.I) for m, _ in parts)
    print(f"{name}.glb: {len(parts)} materiálů, {tris} trojúhelníků")


def rails(b: Builder, x0, x1, ballast=True):
    """Kolej podél osy X (z = 0): lože, pražce, kolejnice. Temeno kolejnice ve výšce RAIL_TOP."""
    if ballast:
        b.box(BALLAST, x0, -0.6, -1.7, x1, 0.12, 1.7)
        b.box(BALLAST, x0, -0.6, -2.4, x1, -0.05, -1.7)
        b.box(BALLAST, x0, -0.6, 1.7, x1, -0.05, 2.4)
    x = x0 + 0.3
    while x < x1:
        b.box(SLEEPER, x - 0.13, 0.08, -1.3, x + 0.13, 0.22, 1.3)
        x += 0.6
    for s in (-1, 1):
        z = s * GAUGE / 2
        b.box(RAIL, x0, 0.22, z - 0.07, x1, 0.25, z + 0.07)
        b.box(RAIL, x0, 0.25, z - 0.012, x1, 0.32, z + 0.012)
        b.box(RAIL, x0, 0.32, z - 0.036, x1, RAIL_TOP, z + 0.036)


def track():
    b = Builder()
    rails(b, -10.0, 10.0)
    save(b, "track")


def bridge():
    """Příhradový ocelový most 40 m; mostovka nese kolej, pilíře sahají 9 m pod temeno."""
    b = Builder()
    L = 40.0
    b.box(DARK_METAL, -L / 2, -0.35, -2.3, L / 2, 0.08, 2.3)
    rails(b, -L / 2, L / 2, ballast=False)
    for s in (-1, 1):
        z = s * 2.6
        b.box(GREY, -L / 2, -0.6, z - 0.2, L / 2, 0.0, z + 0.2)
        b.box(GREY, -L / 2 + 2, 4.6, z - 0.18, L / 2 - 2, 5.0, z + 0.18)
        n = 8
        for i in range(n + 1):
            x = -L / 2 + 2 + (L - 4) * i / n
            b.box(GREY, x - 0.15, 0.0, z - 0.15, x + 0.15, 4.8, z + 0.15)
        for i in range(n):
            xa = -L / 2 + 2 + (L - 4) * i / n
            xb = xa + (L - 4) / n
            # diagonála (krátké kvádry po šikmé čáře)
            for k in range(8):
                t = (k + 0.5) / 8
                xx = xa + (xb - xa) * t
                yy = (4.8 * t) if i % 2 == 0 else 4.8 * (1 - t)
                b.box(GREY, xx - 0.3, yy - 0.3, z - 0.1, xx + 0.3, yy + 0.3, z + 0.1)
        b.box(GREY, -L / 2, 0.0, z - 0.15, -L / 2 + 2.2, 4.8, z + 0.15)
        b.box(GREY, L / 2 - 2.2, 0.0, z - 0.15, L / 2, 4.8, z + 0.15)
    for i in range(9):
        x = -L / 2 + 2 + (L - 4) * i / 8
        b.box(GREY, x - 0.12, 4.6, -2.6, x + 0.12, 4.85, 2.6)
    for x in (-L / 2 + 1.0, 0.0, L / 2 - 1.0):
        b.box(CONCRETE, x - 1.0, -9.0, -2.8, x + 1.0, -0.35, 2.8)
    save(b, "bridge")


# ------------------------------------------------------------------ nádraží
def station():
    b = Builder()
    plaster = dict(PLASTER, name="omitka nadrazi", color=(0.93, 0.84, 0.62))
    x0, x1, z0, z1 = -10.0, 10.0, -4.5, 4.5
    t = 0.35
    fy = 0.55
    H1, H2 = 4.2, 3.2
    b.box(CONCRETE, x0 - 0.6, -0.6, z0 - 0.6, x1 + 0.6, fy, z1 + 0.4)
    doors_s = [(-6.0, 1.4, fy, fy + 2.5), (0.0, 1.8, fy, fy + 2.8), (6.0, 1.4, fy + 0.9, fy + 2.9)]
    doors_n = [(-6.0, 1.4, fy + 0.9, fy + 2.9), (0.0, 1.8, fy, fy + 2.8), (6.0, 1.4, fy, fy + 2.5)]
    for mat, a, bb in ((plaster, 0.0, 0.15), (WALL_IN, 0.15, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy, fy + H1, doors_n)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy, fy + H1, doors_s)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy, fy + H1, [(0.0, 1.4, fy + 0.9, fy + 2.9)])
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy, fy + H1, [(0.0, 1.4, fy + 0.9, fy + 2.9)])
        win2 = [(x, 1.2, fy + H1 + 0.9, fy + H1 + 2.4) for x in (-7.0, -3.5, 0.0, 3.5, 7.0)]
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy + H1, fy + H1 + H2, win2)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy + H1, fy + H1 + H2, win2)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy + H1, fy + H1 + H2)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy + H1, fy + H1 + H2)
    for x in (-6.0, 6.0):
        for z, top in ((z1, None), (z0, None)):
            pass
    window(b, "x", z1 - t / 2, -6.0, 1.4, fy + 0.9, fy + 2.9, t)
    window(b, "x", z0 + t / 2, 6.0, 1.4, fy + 0.9, fy + 2.9, t)
    window(b, "z", x0 + t / 2, 0.0, 1.4, fy + 0.9, fy + 2.9, t)
    window(b, "z", x1 - t / 2, 0.0, 1.4, fy + 0.9, fy + 2.9, t)
    # dveře (zárubně, křídla otevřená dovnitř): hlavní vchod z obou stran, boční dveře
    F.door(b, "x", z1 - t, z1, 1, 0.0, 1.8, fy, fy + 2.8, double=True)
    F.door(b, "x", z0, z0 + t, -1, 0.0, 1.8, fy, fy + 2.8, double=True)
    F.door(b, "x", z1 - t, z1, 1, 6.0, 1.4, fy, fy + 2.5)
    F.door(b, "x", z0, z0 + t, -1, -6.0, 1.4, fy, fy + 2.5)
    for x in (-7.0, -3.5, 0.0, 3.5, 7.0):
        window(b, "x", z1 - t / 2, x, 1.2, fy + H1 + 0.9, fy + H1 + 2.4, t)
        window(b, "x", z0 + t / 2, x, 1.2, fy + H1 + 0.9, fy + H1 + 2.4, t)
    # podlahy, římsa, střecha
    b.box(FLOOR, x0 + t, fy, z0 + t, x1 - t, fy + 0.05, z1 - t)
    b.box(FLOOR, x0 + t, fy + H1 - 0.05, z0 + t, x1 - t, fy + H1 + 0.05, z1 - t)
    b.box(WHITE, x0 - 0.1, fy + H1 - 0.1, z0 - 0.1, x1 + 0.1, fy + H1 + 0.15, z1 + 0.1)
    top = fy + H1 + H2
    for i in range(10):
        f = i / 10
        y = top + 3.0 * f
        inset = 4.9 * f
        b.box(TILES, x0 - 0.4 + inset * 0.3, y, z0 - 0.5 + inset, x1 + 0.4 - inset * 0.3, y + 0.3, z1 + 0.5 - inset)
    # čekárna: lavice, pokladna, jízdní řád
    for x in (-8.6, -7.0):
        b.box(TIMBER, x - 0.3, fy + 0.45, -3.6, x + 0.3, fy + 0.5, 3.6)
    b.box(COUNTER, 2.0, fy, -1.2, 2.3, fy + 1.1, 3.6)
    b.box(GLASS, 2.1, fy + 1.1, -1.2, 2.2, fy + 2.4, 3.6)
    b.box(WALL_IN, 2.0, fy, -4.15, 2.3, fy + H1, -1.2)
    b.box(dict(name="timetable", color=(0.95, 0.95, 0.92), roughness=0.6), -2.0, fy + 1.3, 4.14, -0.6, fy + 2.3, 4.16)
    ceiling_lamp(b, -5.0, 0.0, fy + H1)
    ceiling_lamp(b, 5.0, 0.0, fy + H1)
    # nástupiště (80 m, výška 0,55 m) a zastřešení 30 m
    b.box(CONCRETE, -40.0, -0.6, z1, 40.0, 0.55, 14.3)
    b.box(WHITE, -40.0, 0.55, 13.9, 40.0, 0.56, 14.25)
    for x in range(-13, 15, 6):
        b.box(DARK_METAL, x - 0.12, 0.55, 9.3, x + 0.12, 4.2, 9.55)
    b.box(DARK_METAL, -15.0, 4.2, 5.0, 15.0, 4.45, 13.6)
    b.box(LAMP, -14.0, 4.15, 9.2, 14.0, 4.2, 9.6)
    for x in (-24.0, 20.0, 30.0):
        b.box(TIMBER, x - 1.0, 0.98, 7.6, x + 1.0, 1.03, 8.0)
        b.box(DARK_METAL, x - 0.9, 0.55, 7.7, x - 0.82, 0.98, 7.9)
        b.box(DARK_METAL, x + 0.82, 0.55, 7.7, x + 0.9, 0.98, 7.9)
    # název stanice nad vchodem (text nese hra), hodiny
    b.box(WHITE, -3.0, fy + H1 + 0.2, z1 + 0.02, 3.0, fy + H1 + 0.8, z1 + 0.08)
    clock = cylinder(0.4, 0.4, 0.08, seg=20)
    clock.rotate(90, 0, 0)
    clock.translate(0.0, 3.6, 9.4)
    b.add(clock, WHITE)
    # kolej u nástupiště je samostatný model (hra klade úseky trati)
    save(b, "station")


# ------------------------------------------------------------------ silo
def silo():
    b = Builder()
    # plocha
    b.box(CONCRETE, -22.0, -0.6, -14.0, 22.0, 0.08, 25.0)
    # 4 sila v řadě (osy x = -12, -4, 4, 12; z = -4)
    for x in (-12.0, -4.0, 4.0, 12.0):
        c = cylinder(3.5, 3.5, 24.0, seg=28)
        c.translate(x, 0.08, -4.0)
        b.add(c, SILO)
        cap = cylinder(3.6, 1.0, 1.6, seg=28)
        cap.translate(x, 24.08, -4.0)
        b.add(cap, SILO)
        b.box(DARK_METAL, x - 0.6, 0.08, -0.6, x + 0.6, 2.4, -0.2)
    # dopravník nahoře přes všechna sila
    b.box(GREY, -14.0, 25.6, -5.0, 17.0, 27.4, -3.0)
    # elevátorová věž
    b.box(SILO, 16.0, 0.08, -7.5, 21.0, 34.0, -0.5)
    b.box(GREY, 15.5, 34.0, -8.0, 21.5, 36.5, 0.0)
    for y in range(4, 33, 4):
        b.box(GLASS, 18.0, y, -0.52, 19.0, y + 1.2, -0.48)
    # příjmový koš s roštem a přístřeškem (vjezd vozidel podélně po ose x)
    b.box(DARK_METAL, 5.0, 0.0, 5.0, 13.0, 0.1, 9.0)
    for x in range(5, 14):
        b.box(STEEL, x - 0.04, 0.1, 5.0, x + 0.04, 0.14, 9.0)
    for x in (4.0, 14.0):
        for z in (4.0, 10.0):
            b.box(GREY, x - 0.15, 0.08, z - 0.15, x + 0.15, 6.0, z + 0.15)
    b.box(GREY, 3.5, 6.0, 3.5, 14.5, 6.4, 10.5)
    b.box(YELLOW, 3.5, 5.7, 10.4, 14.5, 6.0, 10.5)
    # šikmý dopravník z koše do věže
    for k in range(14):
        t = (k + 0.5) / 14
        xx = 13.5 + (18.5 - 13.5) * t
        zz = 7.0 + (-0.5 - 7.0) * t
        yy = 1.0 + 26.0 * t
        b.box(GREY, xx - 0.6, yy - 1.2, zz - 0.6, xx + 0.6, yy + 1.2, zz + 0.6)
    # výsypka nad vlečkou (osa vlečky z = 22,5): rameno z věže, šikmá roura
    b.box(GREY, 17.0, 9.0, -0.5, 19.0, 10.4, 23.5)
    for x in (16.8, 19.2):
        b.box(GREY, x - 0.2, 0.08, 15.0, x + 0.2, 9.0, 15.4)
    b.box(DARK_METAL, 17.5, 6.0, 22.0, 18.5, 9.0, 23.0)
    # kancelář s mostovou váhou
    ox0, ox1, oz0, oz1 = -21.0, -13.0, 8.0, 14.0
    fy = 0.08
    H = 3.0
    for mat, a, bb in ((WHITE, 0.0, 0.15), (WALL_IN, 0.15, 0.3)):
        wall(b, mat, "x", oz1 - bb, oz1 - a, ox0 + a, ox1 - a, fy, H, [(-17.0, 1.0, fy, fy + 2.2), (-14.5, 1.4, fy + 0.9, fy + 2.2)])
        wall(b, mat, "x", oz0 + a, oz0 + bb, ox0 + a, ox1 - a, fy, H)
        wall(b, mat, "z", ox0 + a, ox0 + bb, oz0 + bb, oz1 - bb, fy, H)
        wall(b, mat, "z", ox1 - bb, ox1 - a, oz0 + bb, oz1 - bb, fy, H, [(11.0, 1.6, fy + 0.9, fy + 2.2)])
    window(b, "x", oz1 - 0.15, -14.5, 1.4, fy + 0.9, fy + 2.2, 0.3)
    window(b, "z", ox1 - 0.15, 11.0, 1.6, fy + 0.9, fy + 2.2, 0.3)
    b.box(DARK_METAL, ox0 - 0.2, H, oz0 - 0.2, ox1 + 0.2, H + 0.3, oz1 + 0.2)
    b.box(COUNTER, -16.0, fy, 9.0, -14.0, fy + 1.0, 9.6)
    ceiling_lamp(b, -17.0, 11.0, H)
    b.box(DARK_METAL, -12.0, 0.08, 16.0, -4.0, 0.2, 19.0)
    b.box(YELLOW, -12.0, 0.2, 16.0, -11.8, 0.22, 19.0)
    b.box(YELLOW, -4.2, 0.2, 16.0, -4.0, 0.22, 19.0)
    save(b, "silo")


# ------------------------------------------------------------------ vlaky
def bogie(b, x):
    b.box(DARK_METAL, x - 1.3, 0.5, -1.1, x + 1.3, 0.9, 1.1)
    for dx in (-0.9, 0.9):
        for s in (-1, 1):
            w = cylinder(0.46, 0.46, 0.14, seg=16)
            w.rotate(90, 0, 0)
            w.translate(x + dx, 0.46 + RAIL_TOP - 0.35 + 0.0, s * GAUGE / 2)
            b.add(w, DARK_METAL)


def locomotive():
    b = Builder()
    L = 15.0
    for x in (-L / 2 + 2.6, L / 2 - 2.6):
        bogie(b, x)
    b.box(DARK_METAL, -L / 2, 0.9, -1.45, L / 2, 1.35, 1.45)
    b.box(DARK_METAL, -L / 2 - 0.3, 0.9, -1.2, -L / 2, 1.2, 1.2)
    b.box(DARK_METAL, L / 2, 0.9, -1.2, L / 2 + 0.3, 1.2, 1.2)
    # kabina vpředu (+X), kapota s motorem
    b.add(box(3.2, 2.55, 3.0, center=(L / 2 - 1.9, 1.35 + 2.55 / 2, 0), bevel=0.08), RED)
    b.add(box(L - 4.0, 2.0, 2.4, center=(-1.7, 1.35 + 1.0, 0), bevel=0.08), RED)
    b.box(WHITE, -L / 2 + 0.3, 1.5, -1.21, L / 2 - 3.6, 1.7, 1.21)
    b.box(GLASS, L / 2 - 0.32, 2.5, -1.3, L / 2 - 0.28, 3.5, 1.3)
    for s in (-1, 1):
        b.box(GLASS, L / 2 - 3.2, 2.6, s * 1.5 - 0.02, L / 2 - 1.0, 3.5, s * 1.5 + 0.02)
    b.box(DARK_METAL, L / 2 - 3.6, 3.9, -1.4, L / 2 - 0.2, 4.0, 1.4)
    for x in (-5.0, -2.0):
        b.box(DARK_METAL, x, 3.35, -0.3, x + 0.6, 3.6, 0.3)
    b.box(LAMP, L / 2 - 0.3, 1.5, -0.9, L / 2 - 0.26, 1.7, -0.6)
    b.box(LAMP, L / 2 - 0.3, 1.5, 0.6, L / 2 - 0.26, 1.7, 0.9)
    b.box(LAMP, L / 2 - 0.3, 3.75, -0.15, L / 2 - 0.26, 3.9, 0.15)
    b.box(YELLOW, L / 2 + 0.0, 0.9, -1.45, L / 2 + 0.02, 1.35, 1.45)
    save(b, "locomotive")


def wagon_grain():
    b = Builder()
    L = 14.0
    for x in (-L / 2 + 2.0, L / 2 - 2.0):
        bogie(b, x)
    b.box(DARK_METAL, -L / 2, 0.9, -1.4, L / 2, 1.15, 1.4)
    paint = dict(name="wagon grey", color=(0.62, 0.62, 0.58), roughness=0.55, metallic=0.4)
    # čtyři násypky
    for i in range(4):
        cx = -L / 2 + 1.75 + i * 3.5
        for k in range(5):
            t = k / 5
            w2 = 0.6 + 1.1 * t
            b.box(paint, cx - w2, 1.15 + 0.6 * t, -1.4, cx + w2, 1.15 + 0.6 * (t + 0.2), 1.4)
    b.add(box(L - 0.4, 2.0, 3.0, center=(0, 2.95, 0), bevel=0.05), paint)
    b.box(DARK_METAL, -L / 2 + 0.6, 3.95, -0.45, L / 2 - 0.6, 4.05, 0.45)
    for x in range(-6, 7, 2):
        b.box(DARK_METAL, x - 0.05, 1.95, -1.52, x + 0.05, 3.95, 1.52)
    save(b, "wagon_grain")


def railcar():
    b = Builder()
    L = 18.0
    for x in (-L / 2 + 2.8, L / 2 - 2.8):
        bogie(b, x)
    body = dict(name="railcar body", color=(0.85, 0.82, 0.74), roughness=0.4, metallic=0.2)
    b.add(box(L, 2.9, 2.9, center=(0, 1.0 + 1.45, 0), bevel=0.18), body)
    b.box(BLUE, -L / 2 - 0.01, 1.0, -1.46, L / 2 + 0.01, 1.6, 1.46)
    for s in (-1, 1):
        for i in range(8):
            x = -L / 2 + 2.6 + i * 1.8
            b.box(GLASS, x - 0.65, 2.0, s * 1.45 - 0.02, x + 0.65, 3.0, s * 1.45 + 0.02)
        for x in (-L / 2 + 1.2, L / 2 - 1.2):
            b.box(BLUE, x - 0.55, 1.05, s * 1.46 - 0.02, x + 0.55, 3.1, s * 1.46 + 0.02)
    for sx in (-1, 1):
        b.box(GLASS, sx * (L / 2 + 0.01) - 0.02, 2.1, -1.1, sx * (L / 2 + 0.01) + 0.02, 3.1, 1.1)
        b.box(LAMP, sx * (L / 2 + 0.02) - 0.02, 1.25, -1.0, sx * (L / 2 + 0.02) + 0.02, 1.45, -0.7)
        b.box(LAMP, sx * (L / 2 + 0.02) - 0.02, 1.25, 0.7, sx * (L / 2 + 0.02) + 0.02, 1.45, 1.0)
    b.box(DARK_METAL, -4.0, 3.9, -0.6, 4.0, 4.2, 0.6)
    save(b, "railcar")


def generate():
    track()
    bridge()
    station()
    silo()
    locomotive()
    wagon_grain()
    railcar()


if __name__ == "__main__":
    generate()
