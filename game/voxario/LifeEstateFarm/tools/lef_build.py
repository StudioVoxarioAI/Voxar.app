#!/usr/bin/env python3
"""Opravy statku a stavby z plánů (etapa 11) – vlastní tvorba, generováno kódem (bez AI modelů).

  python3 tools/lef_build.py         -> Assets/Models/build/*.glb

Poškození statku (modely v souřadnicích statku 14 x 10 m, spawnují se na jeho místo a s jeho natočením):
  house_dmg_roof_a/b     díra v krytině (odkryté latě, uvolněné tašky) na přední / zadní straně střechy
  house_dmg_win_a/b      rozbité okno zatlučené prkny (přední vlevo / zadní vpravo)
  house_dmg_plaster_a/b  opadaná omítka s odhalenými cihlami a vlhkými mapami (průčelí / západní štít)
  house_dmg_gutter       utržený okap visící k zemi;  house_gutter  opravený okap se svodem
Stavby (vždy tři fáze: _s1 základy s bedněním a paletou materiálu, _s2 hrubá stavba s lešením, plný model):
  machine_shed  kůlna na stroje 18 x 11 m (okap 5 m), otevřená vpředu, dílna, naftová nádrž 2000 l
  greenhouse    skleník 16 x 7 m (hřeben 4,2 m), záhony s rajčaty a okurkami
  grain_store   obilní sklad: 2 plechová sila Ø 6 m / 8 m, příjmový koš, šnekový dopravník (60 t)
  beehouse      včelín 6 x 3,5 m s barevnými česny, 8 úlů
  site_sign     cedule staveniště
Počátek = střed půdorysu na terénu, vchod / otevřená strana na +Z.
"""
from __future__ import annotations

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
from lef_farm import (BRICK, CONCRETE, DARK_METAL, FRAME, PLANKS, PLASTER, STEEL, TILES, TIMBER, Builder,  # noqa: E402
                      gable_roof, prism_x, wall)
from meshkit import box, cone, cylinder, merge, write_glb  # noqa: E402

OUT = F.HERE.parent / "Assets" / "Models" / "build"

HOLE = dict(name="hole dark", color=(0.045, 0.04, 0.035), roughness=0.95)
DAMP = dict(name="damp plaster", color=(0.5, 0.48, 0.43), roughness=0.95)
OLD_WOOD = dict(name="old boards", color=(0.42, 0.33, 0.24), roughness=0.9)
GALV = dict(name="galvanized", color=(0.68, 0.7, 0.71), roughness=0.35, metallic=0.85)
SHEET = dict(name="trapez sheet", color=(0.36, 0.38, 0.4), roughness=0.45, metallic=0.75)
ALU = dict(name="aluminium", color=(0.78, 0.8, 0.82), roughness=0.3, metallic=0.9)
GH_GLASS = dict(name="clear glass greenhouse", color=(0.62, 0.72, 0.7), roughness=0.04, metallic=0.35)
SOIL = dict(name="soil", color=(0.2, 0.14, 0.09), roughness=1.0)
LEAF = dict(name="leaf", color=(0.16, 0.36, 0.12), roughness=0.8)
TOMATO = dict(name="tomato", color=(0.75, 0.1, 0.06), roughness=0.4)
RED_TANK = dict(name="tank red", color=(0.62, 0.1, 0.08), roughness=0.45, metallic=0.4)
YELLOW = dict(name="yellow", color=(0.95, 0.76, 0.12), roughness=0.5)
SIGN = dict(name="sign white", color=(0.92, 0.92, 0.88), roughness=0.6)
REBAR = dict(name="rebar", color=(0.32, 0.2, 0.13), roughness=0.8, metallic=0.5)
PALLET = dict(name="pallet", color=(0.62, 0.5, 0.34), roughness=0.9)
HIVES = [dict(name="hive %d" % i, color=c, roughness=0.6) for i, c in
         enumerate([(0.85, 0.65, 0.12), (0.2, 0.42, 0.7), (0.72, 0.2, 0.15), (0.3, 0.58, 0.3)])]
CREAM = dict(name="cream paint", color=(0.88, 0.82, 0.68), roughness=0.7)

# rozměry statku (tools/lef_farm.py: farmhouse)
HW, HD = 14.0, 10.0
FY = 0.45
KNEE = FY + 2.8 + 0.3 + 1.1
PITCH = 40.0
RISE = HD / 2 * math.tan(math.radians(PITCH))
RIDGE = KNEE + RISE
THICK = 0.22


def save(b: Builder, name: str):
    OUT.mkdir(parents=True, exist_ok=True)
    parts = [(merge(*meshes), mat) for meshes, mat in b.parts.values()]
    write_glb(str(OUT / f"{name}.glb"), parts, name=name)
    print(f"{name}.glb: {len(parts)} materiálů, {sum(len(m.I) for m, _ in parts)} trojúhelníků")


def on_roof(b, mat, x, d, sx, sl, h, side, off=0.02, tilt=0.0, yaw=0.0):
    """Kvádr položený na rovině střechy statku: x, d = vzdálenost od hřebene (vodorovně), sx šířka, sl délka po spádu."""
    p = math.radians(PITCH)
    top = RIDGE - d * math.tan(p) + THICK / math.cos(p)
    n = (0.0, math.cos(p), side * math.sin(p))
    k = off + h / 2
    m = box(sx, h, sl).rotate(tilt, yaw, 0).rotate(side * PITCH, 0, 0)
    m.translate(x + n[0] * k, top + n[1] * k, side * d + n[2] * k)
    b.add(m, mat)


# ------------------------------------------------------------------ poškození statku
def roof_damage(side, xc, seed):
    rnd = random.Random(seed)
    b = Builder()
    # díra: tmavé podstřeší s latěmi
    on_roof(b, HOLE, xc, 2.6, 2.6, 2.0, 0.02, side, off=0.005)
    for i in range(5):
        on_roof(b, TIMBER, xc, 1.85 + i * 0.36, 2.7, 0.05, 0.04, side, off=0.025)
    for i in range(3):
        on_roof(b, TIMBER, xc - 1.0 + i, 2.6, 0.08, 2.1, 0.06, side, off=0.0)
    # uvolněné a posunuté tašky kolem díry
    for _ in range(14):
        a = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(1.15, 1.7)
        on_roof(b, TILES, xc + math.cos(a) * r * 1.1, 2.6 + math.sin(a) * r * 0.75, 0.34, 0.42, 0.025, side,
                off=rnd.uniform(0.01, 0.06), tilt=rnd.uniform(-8, 8), yaw=rnd.uniform(-25, 25))
    # dvě tašky dole na zemi pod okapem
    for i in range(2):
        z = side * (HD / 2 + 1.3 + i * 0.5)
        m = box(0.34, 0.025, 0.42).rotate(rnd.uniform(-10, 10), rnd.uniform(0, 90), 0).translate(xc + i * 0.8 - 0.4, 0.02, z)
        b.add(m, TILES)
    return b


def window_damage(side, xc, bot=FY + 0.9):
    b = Builder()
    zf = side * HD / 2
    top, w = FY + 2.3, 1.2
    # tmavý otvor místo skla (zakryje původní sklo)
    b.box(HOLE, xc - w / 2 + 0.07, bot + 0.07, zf - side * 0.16 - 0.01, xc + w / 2 - 0.07, top - 0.07, zf - side * 0.16 + 0.01)
    # střepy v rámu
    for (sx, sy, a) in ((-0.42, 1.05, 18), (0.38, 0.3, -24), (0.3, 1.1, 40)):
        m = box(0.16, 0.24, 0.006).rotate(0, 0, a).translate(xc + sx, bot + sy, zf - side * 0.14)
        b.add(m, F.GLASS)
    # prkna přitlučená přes okno
    for (y, a) in ((bot + 0.35, 14), (bot + 0.9, -11), (top - 0.15, 6)):
        m = box(1.55, 0.16, 0.03).rotate(0, 0, a).translate(xc, y, zf + side * 0.03)
        b.add(m, OLD_WOOD)
    return b


def plaster_damage(face, seed):
    """face 'front' (z = +5, pod okny vpravo od dveří) nebo 'west' (x = -7, štít)."""
    rnd = random.Random(seed)
    b = Builder()
    patches = []
    if face == "front":
        for _ in range(9):
            patches.append((rnd.uniform(1.0, 3.8), rnd.uniform(0.55, 1.2), rnd.uniform(0.3, 0.8), rnd.uniform(0.2, 0.45)))
    else:
        for _ in range(12):
            patches.append((rnd.uniform(-1.4, 1.2), rnd.uniform(0.9, 3.8), rnd.uniform(0.35, 0.9), rnd.uniform(0.25, 0.6)))
    for c, y, w, h in patches:
        if face == "front":
            b.box(BRICK, c - w / 2, y - h / 2, HD / 2 - 0.005, c + w / 2, y + h / 2, HD / 2 + 0.012)
            b.box(DAMP, c - w / 2 - 0.12, y - h / 2 - 0.1, HD / 2 + 0.001, c + w / 2 + 0.12, y + h / 2 + 0.08, HD / 2 + 0.006)
        else:
            b.box(BRICK, -HW / 2 - 0.012, y - h / 2, c - w / 2, -HW / 2 + 0.005, y + h / 2, c + w / 2)
            b.box(DAMP, -HW / 2 - 0.006, y - h / 2 - 0.1, c - w / 2 - 0.12, -HW / 2 - 0.001, y + h / 2 + 0.08, c + w / 2 + 0.12)
    # vlhký pruh u soklu
    if face == "front":
        b.box(DAMP, 0.7, 0.4, HD / 2 + 0.0005, 4.2, 0.62, HD / 2 + 0.004)
    else:
        b.box(DAMP, -HW / 2 - 0.004, 0.4, -2.0, -HW / 2 - 0.0005, 0.7, 2.0)
    # kusy omítky na zemi
    for _ in range(6):
        if face == "front":
            x, z = rnd.uniform(1.0, 3.8), HD / 2 + rnd.uniform(0.1, 0.6)
        else:
            x, z = -HW / 2 - rnd.uniform(0.1, 0.6), rnd.uniform(-1.2, 1.2)
        m = box(rnd.uniform(0.08, 0.2), 0.03, rnd.uniform(0.08, 0.18)).rotate(0, rnd.uniform(0, 90), 0).translate(x, 0.015, z)
        b.add(m, PLASTER)
    return b


def gutter(ok: bool):
    b = Builder()
    p = math.radians(PITCH)
    over = 0.6
    ye = RIDGE - (HD / 2 + over) * math.tan(p) + THICK / math.cos(p) - 0.12
    z = HD / 2 + over + 0.05
    x0, x1 = -HW / 2 - over, HW / 2 + over

    def run(xa, xb, y_a, y_b, zz):
        L = math.hypot(xb - xa, y_b - y_a)
        ang = math.degrees(math.atan2(y_b - y_a, xb - xa))
        m = cylinder(0.075, 0.075, L, seg=10).rotate(0, 0, -90).rotate(0, 0, ang).translate(xa, y_a, zz)
        b.add(m, GALV)
    if ok:
        run(x0, x1, ye, ye - 0.08, z)
        # svod do země u rohu
        m = cylinder(0.05, 0.05, ye - 0.1, seg=10).translate(x1 - 0.25, 0.1, z)
        b.add(m, GALV)
        for y in (1.0, 2.4, 3.6):
            b.box(GALV, x1 - 0.32, y, HD / 2, x1 - 0.18, y + 0.04, z)
    else:
        run(-1.0, x1, ye, ye - 0.06, z)
        # utržená část visí šikmo k zemi
        run(x0 + 0.4, -1.0, 0.25, ye, z + 0.15)
        # háky bez okapu
        for x in (-6.5, -4.5, -2.5):
            b.box(GALV, x - 0.03, ye - 0.05, HD / 2 + 0.3, x + 0.03, ye + 0.02, z + 0.1)
    return b


def house_damage():
    save(roof_damage(1, -2.6, 3), "house_dmg_roof_a")
    save(roof_damage(-1, 3.2, 7), "house_dmg_roof_b")
    save(window_damage(1, -4.6), "house_dmg_win_a")
    save(window_damage(-1, 4.45, FY + 1.05), "house_dmg_win_b")   # okno kuchyně nad linkou
    save(plaster_damage("front", 11), "house_dmg_plaster_a")
    save(plaster_damage("west", 13), "house_dmg_plaster_b")
    save(gutter(False), "house_dmg_gutter")
    save(gutter(True), "house_gutter")


# ------------------------------------------------------------------ staveniště: společné prvky
def slab(b, W, D, depth=0.9):
    b.box(CONCRETE, -W / 2, -depth, -D / 2, W / 2, 0.12, D / 2)


def formwork(b, W, D):
    """Bednění a výztuž – základy těsně po betonáži."""
    slab(b, W, D)
    for s in (-1, 1):
        b.box(PLANKS, -W / 2 - 0.05, -0.1, s * D / 2 - 0.03, W / 2 + 0.05, 0.3, s * D / 2 + 0.03)
        b.box(PLANKS, s * W / 2 - 0.03, -0.1, -D / 2, s * W / 2 + 0.03, 0.3, D / 2)
    for i in range(int(W // 3) + 1):
        x = -W / 2 + 0.4 + i * (W - 0.8) / max(1, int(W // 3))
        b.box(REBAR, x - 0.02, 0.12, -D / 2 + 0.3, x + 0.02, 1.1, -D / 2 + 0.34)
        b.box(REBAR, x - 0.02, 0.12, D / 2 - 0.34, x + 0.02, 1.1, D / 2 - 0.3)


def pallet(b, x, z, kind="brick"):
    b.box(PALLET, x - 0.6, 0.0, z - 0.4, x + 0.6, 0.14, z + 0.4)
    if kind == "brick":
        b.box(BRICK, x - 0.55, 0.14, z - 0.35, x + 0.55, 0.95, z + 0.35)
    elif kind == "wood":
        for i in range(6):
            b.box(TIMBER, x - 0.58, 0.14 + i * 0.13, z - 0.35, x + 0.58, 0.26 + i * 0.13, z + 0.35)
    else:
        for i in range(10):
            b.box(SHEET, x - 0.58, 0.14 + i * 0.03, z - 0.38, x + 0.58, 0.16 + i * 0.03, z + 0.38)


def scaffold(b, W, D, H):
    """Lešení kolem hrubé stavby (trubky, podlážky, zábradlí)."""
    g = 0.8
    lv = [1.9 * i for i in range(1, int(H / 1.9) + 1)]
    for side in (-1, 1):
        z = side * (D / 2 + g)
        n = int(W / 2.5) + 1
        for i in range(n + 1):
            x = -W / 2 - g + i * (W + 2 * g) / n
            m = cylinder(0.024, 0.024, H + 1.0, seg=6).translate(x, 0, z)
            b.add(m, GALV)
            m = cylinder(0.024, 0.024, H + 1.0, seg=6).translate(x, 0, z - side * 0.7)
            b.add(m, GALV)
        for y in lv:
            b.box(PLANKS, -W / 2 - g, y, min(z, z - side * 0.7), W / 2 + g, y + 0.05, max(z, z - side * 0.7))
            b.box(GALV, -W / 2 - g, y + 1.0, z - 0.02, W / 2 + g, y + 1.04, z + 0.02)


def sign_board():
    b = Builder()
    for x in (-0.9, 0.9):
        b.box(TIMBER, x - 0.05, 0, -0.05, x + 0.05, 2.2, 0.05)
    b.box(SIGN, -1.1, 1.2, 0.05, 1.1, 2.1, 0.09)
    b.box(YELLOW, -1.1, 1.12, 0.05, 1.1, 1.2, 0.09)
    save(b, "site_sign")


# ------------------------------------------------------------------ kůlna na stroje
def machine_shed(stage):
    W, D, He = 18.0, 11.0, 5.0
    b = Builder()
    if stage == 1:
        formwork(b, W, D)
        pallet(b, W / 2 + 2.0, D / 2 - 1.0, "wood")
        pallet(b, W / 2 + 2.0, D / 2 - 2.4, "sheet")
        return b
    slab(b, W, D)
    # ocelové sloupy a vaznice
    posts = [-W / 2 + 0.15 + i * (W - 0.3) / 4 for i in range(5)]
    for x in posts:
        for z in (-D / 2 + 0.15, D / 2 - 0.15):
            b.box(STEEL, x - 0.12, 0.12, z - 0.12, x + 0.12, He, z + 0.12)
    rise = 1.4
    for x in posts:
        # vazník (sedlo): dvě šikmé tyče
        for s in (-1, 1):
            L = math.hypot(D / 2, rise)
            a = math.degrees(math.atan2(rise, D / 2))
            m = box(0.16, 0.22, L).rotate(s * a, 0, 0).translate(x, He + rise / 2, s * D / 4)
            b.add(m, STEEL)
    # zadní a boční stěna z prken (spodní část betonová)
    b.box(CONCRETE, -W / 2, 0.12, -D / 2, W / 2, 1.0, -D / 2 + 0.2)
    b.box(PLANKS, -W / 2, 1.0, -D / 2, W / 2, He, -D / 2 + 0.06)
    for s in (-1, 1):
        b.box(CONCRETE, s * W / 2 - 0.1, 0.12, -D / 2, s * W / 2 + 0.1, 1.0, D / 2 - 0.3)
        b.box(PLANKS, s * W / 2 - 0.03, 1.0, -D / 2, s * W / 2 + 0.03, He, D / 2 - 0.3)
        # štít
        tri = [(He, -D / 2), (He, D / 2), (He + rise, 0.0)]
        b.add(prism_x(tri, s * W / 2 - 0.03, s * W / 2 + 0.03), PLANKS)
    if stage == 2:
        scaffold(b, W, D, He)
        pallet(b, W / 2 + 2.0, D / 2 - 2.4, "sheet")
        return b
    # střecha z trapézového plechu (vlny)
    ang = math.degrees(math.atan2(rise, D / 2))
    L = math.hypot(D / 2 + 0.5, (D / 2 + 0.5) * rise / (D / 2))
    for s in (-1, 1):
        m = box(W + 0.6, 0.05, L).rotate(s * ang, 0, 0).translate(0, He + rise / 2 + 0.16, s * (D / 4 + 0.12))
        b.add(m, SHEET)
        for i in range(int((W + 0.6) / 0.6)):
            x = -W / 2 - 0.3 + 0.3 + i * 0.6
            m = box(0.06, 0.04, L).rotate(s * ang, 0, 0).translate(x, He + rise / 2 + 0.2, s * (D / 4 + 0.12))
            b.add(m, SHEET)
    # dílna v levém zadním rohu: ponk, regál, kompresor
    b.box(TIMBER, -W / 2 + 0.4, 0.12, -D / 2 + 0.3, -W / 2 + 3.4, 0.95, -D / 2 + 1.1)
    for y in (1.4, 2.0, 2.6):
        b.box(STEEL, -W / 2 + 4.0, y, -D / 2 + 0.2, -W / 2 + 6.5, y + 0.04, -D / 2 + 0.7)
    m = cylinder(0.25, 0.25, 0.9, seg=14).rotate(0, 0, 90).translate(-W / 2 + 7.4, 0.45, -D / 2 + 0.6)
    b.add(m, RED_TANK)
    # žlutý pruh v podlaze (parkovací stání)
    for x in (-3.0, 3.0):
        b.box(YELLOW, x - 0.05, 0.12, -D / 2 + 1.5, x + 0.05, 0.125, D / 2 - 0.4)
    # naftová nádrž 2000 l na stojanu vpravo vedle kůlny + výdejní stojan
    tx = W / 2 + 1.6
    m = cylinder(0.7, 0.7, 2.4, seg=20).rotate(90, 0, 0).translate(tx, 1.35, -1.2)
    b.add(m, RED_TANK)
    for z in (-0.8, 0.8):
        b.box(STEEL, tx - 0.55, 0.0, z - 0.06, tx + 0.55, 0.7, z + 0.06)
    b.box(CONCRETE, tx - 1.0, -0.3, -1.6, tx + 1.0, 0.1, 2.6)
    b.box(DARK_METAL, tx - 0.25, 0.1, 1.8, tx + 0.25, 1.3, 2.2)
    b.box(YELLOW, tx - 0.26, 1.0, 1.79, tx + 0.26, 1.2, 2.21)
    return b


# ------------------------------------------------------------------ skleník
def greenhouse(stage):
    W, D, He = 16.0, 7.0, 2.6
    rise = 1.6
    b = Builder()
    if stage == 1:
        formwork(b, W, D)
        pallet(b, 0, D / 2 + 1.6, "sheet")
        return b
    # podezdívka a hliníkové rámy
    b.box(CONCRETE, -W / 2, -0.6, -D / 2, W / 2, 0.08, D / 2)
    b.box(BRICK, -W / 2, 0.08, -D / 2, W / 2, 0.6, -D / 2 + 0.25)
    b.box(BRICK, -W / 2, 0.08, D / 2 - 0.25, W / 2, 0.6, D / 2)
    nx = 9
    for i in range(nx):
        x = -W / 2 + 0.05 + i * (W - 0.1) / (nx - 1)
        for z in (-D / 2 + 0.12, D / 2 - 0.12):
            b.box(ALU, x - 0.04, 0.6, z - 0.04, x + 0.04, He, z + 0.04)
        for s in (-1, 1):
            L = math.hypot(D / 2, rise)
            a = math.degrees(math.atan2(rise, D / 2))
            m = box(0.06, 0.08, L).rotate(s * a, 0, 0).translate(x, He + rise / 2, s * D / 4)
            b.add(m, ALU)
    b.box(ALU, -W / 2, He + rise - 0.05, -0.05, W / 2, He + rise + 0.03, 0.05)
    # záhony
    for z in (-1.9, 1.9):
        b.box(TIMBER, -W / 2 + 0.6, 0.08, z - 0.75, W / 2 - 0.6, 0.38, z + 0.75)
        b.box(SOIL, -W / 2 + 0.65, 0.38, z - 0.7, W / 2 - 0.65, 0.4, z + 0.7)
    if stage == 2:
        scaffold(b, W, D, He)
        return b
    # skla: boky, střecha, štíty s dveřmi
    for z in (-D / 2 + 0.12, D / 2 - 0.12):
        b.box(GH_GLASS, -W / 2, 0.6, z - 0.006, W / 2, He, z + 0.006)
    for s in (-1, 1):
        L = math.hypot(D / 2 + 0.1, rise)
        a = math.degrees(math.atan2(rise, D / 2))
        m = box(W, 0.012, L).rotate(s * a, 0, 0).translate(0, He + rise / 2 + 0.05, s * D / 4)
        b.add(m, GH_GLASS)
        tri = [(He, -D / 2), (He, D / 2), (He + rise, 0.0)]
        b.add(prism_x(tri, s * W / 2 - 0.006, s * W / 2 + 0.006), GH_GLASS)
        b.box(GH_GLASS, s * W / 2 - 0.006, 0.08, -D / 2, s * W / 2 + 0.006, He, -0.6)
        b.box(GH_GLASS, s * W / 2 - 0.006, 0.08, 0.6, s * W / 2 + 0.006, He, D / 2)
        b.box(ALU, s * W / 2 - 0.05, 0.08, -0.62, s * W / 2 + 0.05, 2.2, -0.56)
        b.box(ALU, s * W / 2 - 0.05, 0.08, 0.56, s * W / 2 + 0.05, 2.2, 0.62)
    # rostliny: rajčata u tyček a okurky
    rnd = random.Random(5)
    for z in (-1.9, 1.9):
        for i in range(22):
            x = -W / 2 + 1.0 + i * (W - 2.0) / 21
            for dz in (-0.35, 0.35):
                h = rnd.uniform(1.2, 1.7)
                b.box(TIMBER, x - 0.012, 0.4, z + dz - 0.012, x + 0.012, 0.4 + h + 0.2, z + dz + 0.012)
                m = cone(0.22, h, seg=7).translate(x, 0.4, z + dz)
                b.add(m, LEAF)
                if (i + (dz > 0)) % 2 == 0 or z < 0:
                    for _ in range(3):
                        y = 0.4 + rnd.uniform(0.3, h - 0.2)
                        m = F.box(0.07, 0.07, 0.07).translate(x + rnd.uniform(-0.15, 0.15), y, z + dz + rnd.uniform(-0.15, 0.15))
                        b.add(m, TOMATO if z < 0 else LEAF)
    return b


# ------------------------------------------------------------------ obilní sklad
def grain_store(stage):
    b = Builder()
    R, H = 3.0, 8.0
    xs = (-3.6, 3.6)
    if stage == 1:
        b.box(CONCRETE, -7.2, -0.8, -3.8, 7.2, 0.15, 3.8)
        for x in xs:
            for i in range(16):
                a = 2 * math.pi * i / 16
                b.box(REBAR, x + R * math.cos(a) - 0.02, 0.15, R * math.sin(a) - 0.02, x + R * math.cos(a) + 0.02, 0.9,
                      R * math.sin(a) + 0.02)
        pallet(b, 0, 5.2, "sheet")
        return b
    b.box(CONCRETE, -7.2, -0.8, -3.8, 7.2, 0.15, 3.8)
    hh = H if stage == 3 else H * 0.55
    for x in xs:
        m = cylinder(R, R, hh, seg=36).translate(x, 0.15, 0)
        b.add(m, GALV)
        # prolisy (vodorovné pruhy)
        for k in range(1, int(hh / 0.8)):
            m = cylinder(R + 0.02, R + 0.02, 0.05, seg=36, caps=False).translate(x, 0.15 + k * 0.8, 0)
            b.add(m, SHEET)
        if stage == 3:
            m = cone(R + 0.15, 1.8, seg=36).translate(x, 0.15 + H, 0)
            b.add(m, GALV)
            # žebřík
            for k in range(int(H / 0.3)):
                b.box(STEEL, x - 0.25, 0.4 + k * 0.3, R + 0.15, x + 0.25, 0.43 + k * 0.3, R + 0.19)
            for s in (-1, 1):
                b.box(STEEL, x + s * 0.25 - 0.02, 0.15, R + 0.13, x + s * 0.25 + 0.02, H + 0.2, R + 0.21)
    if stage == 2:
        scaffold(b, 14.0, 6.6, hh)
        return b
    # příjmový koš s roštem (vjezd na +Z) a šikmý šnek do sil
    b.box(CONCRETE, -1.6, -0.6, 3.8, 1.6, 0.12, 7.0)
    b.box(DARK_METAL, -1.2, 0.0, 4.4, 1.2, 0.125, 6.4)
    for i in range(9):
        x = -1.1 + i * 0.275
        b.box(STEEL, x - 0.03, 0.125, 4.4, x + 0.03, 0.15, 6.4)
    L = math.hypot(H + 1.0, 4.0)
    a = math.degrees(math.atan2(H + 1.0, 4.0))
    m = cylinder(0.18, 0.18, L, seg=10).rotate(-(90 - a), 0, 0).translate(0, 0.2, 5.0)
    b.add(m, GALV)
    for x in xs:
        m = cylinder(0.12, 0.12, abs(x) - 0.2, seg=8).rotate(0, 0, 90 if x > 0 else -90).translate(0, H + 1.2, 1.0)
        b.add(m, GALV)
    b.box(DARK_METAL, -0.5, 0.12, 3.9, 0.5, 1.1, 4.4)
    return b


# ------------------------------------------------------------------ včelín
def beehouse(stage):
    W, D, He = 6.0, 3.5, 2.3
    b = Builder()
    if stage == 1:
        b.box(CONCRETE, -W / 2 - 0.1, -0.5, -D / 2 - 0.1, W / 2 + 0.1, 0.15, D / 2 + 0.1)
        pallet(b, W / 2 + 1.4, 0, "wood")
        return b
    b.box(CONCRETE, -W / 2 - 0.1, -0.5, -D / 2 - 0.1, W / 2 + 0.1, 0.15, D / 2 + 0.1)
    wall(b, PLANKS, "x", -D / 2, -D / 2 + 0.08, -W / 2, W / 2, 0.15, He)
    wall(b, PLANKS, "z", -W / 2, -W / 2 + 0.08, -D / 2, D / 2, 0.15, He, [(0.0, 0.9, 0.15, 2.0)])
    wall(b, PLANKS, "z", W / 2 - 0.08, W / 2, -D / 2, D / 2, 0.15, He)
    # průčelí (+Z) s česny a barevnými čely úlů
    wall(b, CREAM, "x", D / 2 - 0.08, D / 2, -W / 2, W / 2, 0.15, He)
    for i in range(8):
        x = -W / 2 + 0.55 + (i % 4) * 1.6
        y = 0.55 if i < 4 else 1.45
        mat = HIVES[i % 4]
        b.box(mat, x - 0.42, y, D / 2, x + 0.42, y + 0.7, D / 2 + 0.03)
        b.box(F.DARK_METAL, x - 0.15, y + 0.05, D / 2 + 0.03, x + 0.15, y + 0.09, D / 2 + 0.05)
        b.box(TIMBER, x - 0.2, y - 0.02, D / 2 + 0.03, x + 0.2, y + 0.02, D / 2 + 0.18)
    if stage == 2:
        scaffold(b, W, D, He)
        return b
    gable_roof(b, TILES, -W / 2, W / 2, -D / 2, D / 2, He, 35.0, overhang=0.45, thick=0.15)
    for s in (-1, 1):
        rise = D / 2 * math.tan(math.radians(35))
        tri = [(He, -D / 2), (He, D / 2), (He + rise, 0.0)]
        b.add(prism_x(tri, s * W / 2 - 0.08 if s > 0 else -W / 2, s * W / 2 if s > 0 else -W / 2 + 0.08), PLANKS)
    return b


BUILDINGS = {"machine_shed": machine_shed, "greenhouse": greenhouse, "grain_store": grain_store, "beehouse": beehouse}


def generate():
    house_damage()
    sign_board()
    for name, fn in BUILDINGS.items():
        save(fn(1), f"{name}_s1")
        save(fn(2), f"{name}_s2")
        save(fn(3), name)


if __name__ == "__main__":
    generate()
