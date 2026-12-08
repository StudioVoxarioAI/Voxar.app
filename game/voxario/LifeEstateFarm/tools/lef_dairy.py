#!/usr/bin/env python3
"""Mléčnice a farmářský stánek (etapa 16) – vlastní tvorba, generováno kódem (bez AI modelů).

  python3 tools/lef_dairy.py   -> Assets/Models/build/dairy*.glb, Assets/Models/farm/stall*.glb

  dairy_s1 / dairy_s2 / dairy   mléčnice 8 x 6 m (základy, hrubá stavba s lešením, hotová stavba): bílená omítka,
                                tašková střecha, dveře na +Z, uvnitř nerezová sýrařská vana, máselnice,
                                regál se zrajícími sýry a konve na mléko
  stall                         dřevěný stánek u silnice 3 x 1,2 m s pultem, stříškou, pruhovanou markýzou,
                                cedulí a pokladničkou; pult má 6 míst pro zboží (x = -1,25 … 1,25 po 0,5 m, y = 0,92)
  stall_<zboží>                 zboží na pult: eggs, milk, goat_milk, cheese, goat_cheese, butter, curd
Počátek = střed půdorysu na terénu, vchod / přední strana na +Z.
"""
from __future__ import annotations

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lef_farm as F  # noqa: E402
from lef_build import CONCRETE, GALV, scaffold, pallet, formwork  # noqa: E402
from lef_farm import (FRAME, PLANKS, PLASTER, TILES, TIMBER, Builder, gable_roof, prism_x, wall, window)  # noqa: E402
from meshkit import box, cylinder, merge, sphere, write_glb  # noqa: E402

OUT_BUILD = F.HERE.parent / "Assets" / "Models" / "build"
OUT_FARM = F.HERE.parent / "Assets" / "Models" / "farm"

STAINLESS = dict(name="stainless", color=(0.74, 0.75, 0.76), roughness=0.22, metallic=0.95)
WHEY = dict(name="whey", color=(0.93, 0.92, 0.82), roughness=0.15)
CHEESE = dict(name="cheese", color=(0.93, 0.74, 0.3), roughness=0.55)
RIND = dict(name="cheese rind", color=(0.78, 0.55, 0.18), roughness=0.6)
GOAT_CHEESE = dict(name="goat cheese", color=(0.95, 0.94, 0.88), roughness=0.7)
BUTTER = dict(name="butter", color=(0.98, 0.9, 0.55), roughness=0.4)
PAPER = dict(name="wrap paper", color=(0.9, 0.88, 0.8), roughness=0.85)
MILK = dict(name="milk", color=(0.97, 0.97, 0.95), roughness=0.2)
BOTTLE = dict(name="bottle glass", color=(0.85, 0.9, 0.92), roughness=0.05, metallic=0.1)
CAP_BLUE = dict(name="cap blue", color=(0.12, 0.3, 0.7), roughness=0.4)
CAP_GREEN = dict(name="cap green", color=(0.15, 0.5, 0.22), roughness=0.4)
CARTON = dict(name="egg carton", color=(0.62, 0.6, 0.56), roughness=0.95)
EGG = dict(name="egg", color=(0.8, 0.6, 0.42), roughness=0.6)
TUB = dict(name="curd tub", color=(0.96, 0.96, 0.96), roughness=0.35)
LID_RED = dict(name="lid red", color=(0.72, 0.12, 0.1), roughness=0.4)
AWNING_R = dict(name="awning red", color=(0.66, 0.1, 0.09), roughness=0.9)
AWNING_W = dict(name="awning white", color=(0.92, 0.9, 0.84), roughness=0.9)
SIGN_BOARD = dict(name="sign cream", color=(0.88, 0.82, 0.66), roughness=0.7)
SIGN_TEXT = dict(name="sign green", color=(0.12, 0.3, 0.16), roughness=0.6)
CASHBOX = dict(name="cash box", color=(0.16, 0.32, 0.2), roughness=0.4, metallic=0.6)
BOARD = dict(name="cheese board", color=(0.6, 0.44, 0.28), roughness=0.8)
OAK = dict(name="oak barrel", color=(0.45, 0.3, 0.17), roughness=0.75)


def save(b: Builder, out, name: str):
    out.mkdir(parents=True, exist_ok=True)
    parts = [(merge(*meshes), mat) for meshes, mat in b.parts.values()]
    write_glb(str(out / f"{name}.glb"), parts, name=name)
    print(f"{name}.glb: {len(parts)} materiálů, {sum(len(m.I) for m, _ in parts)} trojúhelníků")


def cyl(b, mat, r, h, x, y, z, seg=16, r1=None):
    b.add(cylinder(r, r if r1 is None else r1, h, seg=seg).translate(x, y, z), mat)


# ------------------------------------------------------------------ vybavení mléčnice
def milk_can(b, x, z, y=0.15, s=1.0):
    cyl(b, STAINLESS, 0.17 * s, 0.42 * s, x, y, z)
    cyl(b, STAINLESS, 0.17 * s, 0.12 * s, x, y + 0.42 * s, z, r1=0.08 * s)
    cyl(b, STAINLESS, 0.085 * s, 0.08 * s, x, y + 0.54 * s, z)
    cyl(b, STAINLESS, 0.1 * s, 0.03 * s, x, y + 0.62 * s, z)


def cheese_wheel(b, x, y, z, r=0.17, h=0.1, mat=CHEESE):
    cyl(b, RIND if mat is CHEESE else mat, r, h, x, y, z, seg=18)
    cyl(b, mat, r - 0.012, h + 0.004, x, y - 0.002, z, seg=18)


def dairy_interior(b, W, D):
    y = 0.15
    # sýrařská vana na nohách (vzadu vlevo)
    vx, vz = -W / 2 + 1.6, -D / 2 + 1.0
    for dx in (-0.8, 0.8):
        for dz in (-0.35, 0.35):
            b.box(STAINLESS, vx + dx - 0.03, y, vz + dz - 0.03, vx + dx + 0.03, y + 0.6, vz + dz + 0.03)
    b.box(STAINLESS, vx - 0.9, y + 0.6, vz - 0.45, vx + 0.9, y + 0.66, vz + 0.45)
    for s in (-1, 1):
        b.box(STAINLESS, vx - 0.9, y + 0.66, vz + s * 0.45 - 0.02, vx + 0.9, y + 1.05, vz + s * 0.45 + 0.02)
        b.box(STAINLESS, vx + s * 0.9 - 0.02, y + 0.66, vz - 0.45, vx + s * 0.9 + 0.02, y + 1.05, vz + 0.45)
    b.box(WHEY, vx - 0.88, y + 0.66, vz - 0.43, vx + 0.88, y + 0.92, vz + 0.43)
    # regál se zrajícími sýry (vzadu vpravo)
    rx = W / 2 - 1.5
    for sx in (-0.9, 0.9):
        b.box(TIMBER, rx + sx - 0.03, y, -D / 2 + 0.12, rx + sx + 0.03, y + 2.0, -D / 2 + 0.18)
        b.box(TIMBER, rx + sx - 0.03, y, -D / 2 + 0.6, rx + sx + 0.03, y + 2.0, -D / 2 + 0.66)
    for i, sh in enumerate((0.35, 0.85, 1.35, 1.85)):
        b.box(PLANKS, rx - 0.95, y + sh, -D / 2 + 0.1, rx + 0.95, y + sh + 0.04, -D / 2 + 0.68)
        for k in range(4):
            cheese_wheel(b, rx - 0.68 + k * 0.45, y + sh + 0.04, -D / 2 + 0.39, r=0.16 + 0.02 * ((i + k) % 2))
    # máselnice (dubový soudek na stojanu)
    bx, bz = W / 2 - 1.2, D / 2 - 1.4
    b.box(TIMBER, bx - 0.35, y, bz - 0.25, bx + 0.35, y + 0.45, bz + 0.25)
    m = cylinder(0.28, 0.28, 0.7, seg=16)
    m.rotate(0, 0, 90)
    m.translate(bx + 0.35, y + 0.75, bz)
    b.add(m, OAK)
    # konve na mléko u dveří a pracovní stůl
    for i in range(3):
        milk_can(b, 0.9 + i * 0.42, D / 2 - 0.5, y)
    b.box(STAINLESS, -W / 2 + 0.2, y + 0.86, -0.4, -W / 2 + 0.8, y + 0.9, 1.4)
    for dz in (-0.35, 1.35):
        b.box(STAINLESS, -W / 2 + 0.25, y, dz - 0.02, -W / 2 + 0.3, y + 0.86, dz + 0.02)
    b.box(F.LAMP, -0.2, 2.7, -0.2, 0.2, 2.75, 0.2)


def dairy(stage):
    W, D, He = 8.0, 6.0, 2.9
    b = Builder()
    if stage == 1:
        formwork(b, W, D)
        pallet(b, W / 2 + 1.6, 0.8, "brick")
        pallet(b, W / 2 + 1.6, -0.8, "wood")
        return b
    b.box(CONCRETE, -W / 2 - 0.1, -0.6, -D / 2 - 0.1, W / 2 + 0.1, 0.15, D / 2 + 0.1)
    b.box(F.TILE_FLOOR, -W / 2 + 0.25, 0.15, -D / 2 + 0.25, W / 2 - 0.25, 0.16, D / 2 - 0.25)
    t = 0.25
    door = (2.2, 1.1, 0.15, 2.25)
    win_f = (-1.4, 1.4, 1.0, 2.0)
    wall(b, PLASTER, "x", D / 2 - t, D / 2, -W / 2, W / 2, 0.15, He, [door, win_f])
    wall(b, PLASTER, "x", -D / 2, -D / 2 + t, -W / 2, W / 2, 0.15, He)
    wall(b, PLASTER, "z", -W / 2, -W / 2 + t, -D / 2 + t, D / 2 - t, 0.15, He, [(0.0, 1.2, 1.0, 2.0)])
    wall(b, PLASTER, "z", W / 2 - t, W / 2, -D / 2 + t, D / 2 - t, 0.15, He, [(0.0, 1.2, 1.0, 2.0)])
    if stage == 2:
        scaffold(b, W, D, He)
        pallet(b, W / 2 + 1.8, 0.0, "brick")
        return b
    window(b, "x", D / 2 - t / 2, -1.4, 1.4, 1.0, 2.0, t)
    window(b, "z", -W / 2 + t / 2, 0.0, 1.2, 1.0, 2.0, t)
    window(b, "z", W / 2 - t / 2, 0.0, 1.2, 1.0, 2.0, t)
    # dveře (otevřené dovnitř) se zárubní
    b.box(FRAME, 2.2 - 0.62, 0.15, D / 2 - t - 0.02, 2.2 - 0.55, 2.32, D / 2 + 0.02)
    b.box(FRAME, 2.2 + 0.55, 0.15, D / 2 - t - 0.02, 2.2 + 0.62, 2.32, D / 2 + 0.02)
    b.box(FRAME, 2.2 - 0.62, 2.25, D / 2 - t - 0.02, 2.2 + 0.62, 2.32, D / 2 + 0.02)
    b.box(PLANKS, 2.2 + 0.5, 0.17, D / 2 - t - 1.05, 2.2 + 0.55, 2.22, D / 2 - t)
    # sokl a cedule MLÉČNICE nad oknem
    b.box(F.BRICK, -W / 2 - 0.02, 0.15, -D / 2 - 0.02, W / 2 + 0.02, 0.55, -D / 2 + 0.02)
    b.box(F.BRICK, -W / 2 - 0.02, 0.15, D / 2 - 0.02, 2.2 - 0.62, 0.55, D / 2 + 0.02)
    b.box(F.BRICK, 2.2 + 0.62, 0.15, D / 2 - 0.02, W / 2 + 0.02, 0.55, D / 2 + 0.02)
    b.box(SIGN_BOARD, -2.4, 2.2, D / 2, -0.4, 2.6, D / 2 + 0.05)
    for i in range(8):
        x = -2.25 + i * 0.235
        b.box(SIGN_TEXT, x, 2.3, D / 2 + 0.05, x + 0.15, 2.5, D / 2 + 0.06)
    gable_roof(b, TILES, -W / 2, W / 2, -D / 2, D / 2, He, 38.0, overhang=0.45, thick=0.16)
    b.box(F.WALL_IN, -W / 2 + t, He - 0.04, -D / 2 + t, W / 2 - t, He + 0.02, D / 2 - t)   # podhled
    rise = D / 2 * math.tan(math.radians(38))
    tri = [(He, -D / 2), (He, D / 2), (He + rise, 0.0)]
    b.add(prism_x(tri, -W / 2, -W / 2 + t), PLASTER)
    b.add(prism_x(tri, W / 2 - t, W / 2), PLASTER)
    # komínek na udírnu a lavička se konvemi venku
    b.box(F.BRICK, -W / 2 + 1.0, He + rise * 0.4, -1.0, -W / 2 + 1.5, He + rise + 0.7, -0.5)
    dairy_interior(b, W, D)
    b.box(TIMBER, -3.6, 0.15, D / 2 + 0.3, -1.6, 0.6, D / 2 + 0.7)
    milk_can(b, -3.2, D / 2 + 0.5, 0.6, 0.8)
    milk_can(b, -2.6, D / 2 + 0.5, 0.6, 0.8)
    return b


# ------------------------------------------------------------------ stánek u silnice
def stall():
    b = Builder()
    W, Dd, Hc = 3.0, 1.2, 0.9
    # pult z prken
    b.box(PLANKS, -W / 2, 0.0, -Dd / 2, W / 2, Hc - 0.05, -Dd / 2 + 0.04)
    b.box(PLANKS, -W / 2, 0.0, Dd / 2 - 0.04, W / 2, Hc - 0.05, Dd / 2)
    for s in (-1, 1):
        b.box(PLANKS, s * W / 2 - 0.04 if s > 0 else -W / 2, 0.0, -Dd / 2, s * W / 2 if s > 0 else -W / 2 + 0.04, Hc - 0.05,
              Dd / 2)
    b.box(TIMBER, -W / 2 - 0.05, Hc - 0.05, -Dd / 2 - 0.05, W / 2 + 0.05, Hc, Dd / 2 + 0.08)
    b.box(PLANKS, -W / 2 + 0.05, 0.35, -Dd / 2 + 0.05, W / 2 - 0.05, 0.38, Dd / 2 - 0.05)
    # sloupky a pultová stříška (vzadu výš)
    for x in (-W / 2 + 0.05, W / 2 - 0.05):
        b.box(TIMBER, x - 0.05, 0.0, -Dd / 2 - 0.05, x + 0.05, 2.45, -Dd / 2 + 0.05)
        b.box(TIMBER, x - 0.05, 0.0, Dd / 2 - 0.05, x + 0.05, 2.2, Dd / 2 + 0.05)
    roof = box(W + 0.5, 0.05, Dd + 0.7, center=(0, 0, 0))
    roof.rotate(-math.degrees(math.atan2(0.25, Dd)), 0, 0)
    roof.translate(0, 2.36, 0.1)
    b.add(roof, TILES)
    # pruhovaná markýza vpředu
    n = 10
    for i in range(n):
        m = box(W / n, 0.02, 0.55, center=(0, 0, 0))
        m.rotate(-28, 0, 0)
        m.translate(-W / 2 + (i + 0.5) * W / n, 2.08, Dd / 2 + 0.55)
        b.add(m, AWNING_R if i % 2 == 0 else AWNING_W)
    # cedule „Z FARMY“ nad pultem
    b.box(SIGN_BOARD, -0.9, 2.2, Dd / 2 + 0.04, 0.9, 2.5, Dd / 2 + 0.08)
    for i in range(7):
        if i == 1:
            continue
        x = -0.78 + i * 0.23
        b.box(SIGN_TEXT, x, 2.27, Dd / 2 + 0.08, x + 0.15, 2.43, Dd / 2 + 0.09)
    # pokladnička (vpravo vzadu) a cenovky
    b.box(CASHBOX, W / 2 - 0.42, Hc, -Dd / 2 + 0.1, W / 2 - 0.12, Hc + 0.16, -Dd / 2 + 0.32)
    b.box(F.DARK_METAL, W / 2 - 0.3, Hc + 0.16, -Dd / 2 + 0.18, W / 2 - 0.24, Hc + 0.165, -Dd / 2 + 0.24)
    for i in range(6):
        x = -1.25 + i * 0.5
        b.box(SIGN_BOARD, x - 0.07, Hc - 0.2, Dd / 2 + 0.08, x + 0.07, Hc - 0.1, Dd / 2 + 0.09)
    # bedýnky pod pultem vpředu
    for x in (-0.9, 0.2):
        b.box(PLANKS, x - 0.3, 0.0, Dd / 2 + 0.15, x + 0.3, 0.3, Dd / 2 + 0.55)
    return b


# zboží: počátek = střed místa na pultu (y = 0 je deska pultu)
def goods(kind):
    b = Builder()
    if kind == "eggs":
        for k, (dx, dz) in enumerate(((-0.1, -0.08), (0.1, 0.06))):
            y = 0.0 if k == 0 else 0.0
            b.box(CARTON, dx - 0.15, y, dz - 0.1, dx + 0.15, y + 0.05, dz + 0.1)
            for i in range(5):
                for j in range(2):
                    e = sphere(0.022, seg=10, rings=6)
                    e.scale(1.0, 1.3, 1.0)
                    e.translate(dx - 0.12 + i * 0.06, y + 0.07, dz - 0.03 + j * 0.06)
                    b.add(e, EGG)
    elif kind in ("milk", "goat_milk"):
        cap = CAP_BLUE if kind == "milk" else CAP_GREEN
        pts = ((-0.12, -0.06), (0.0, 0.06), (0.12, -0.06), (-0.06, 0.12)) if kind == "milk" else ((-0.06, 0.0), (0.08, 0.04))
        for dx, dz in pts:
            cyl(b, MILK, 0.04, 0.17, dx, 0.0, dz, seg=12)
            cyl(b, BOTTLE, 0.042, 0.04, dx, 0.17, dz, seg=12, r1=0.02)
            cyl(b, cap, 0.022, 0.03, dx, 0.21, dz, seg=10)
    elif kind in ("cheese", "goat_cheese"):
        b.box(BOARD, -0.2, 0.0, -0.14, 0.2, 0.025, 0.14)
        if kind == "cheese":
            cheese_wheel(b, -0.05, 0.025, 0.0, r=0.14, h=0.09)
            cheese_wheel(b, -0.05, 0.115, 0.0, r=0.12, h=0.08)
            b.box(CHEESE, 0.08, 0.025, -0.06, 0.18, 0.1, 0.05)
        else:
            for dx, dz in ((-0.1, -0.05), (0.06, -0.06), (-0.02, 0.07), (0.12, 0.06)):
                cheese_wheel(b, dx, 0.025, dz, r=0.055, h=0.05, mat=GOAT_CHEESE)
    elif kind == "butter":
        for i in range(3):
            for j in range(2):
                x, z = -0.12 + i * 0.12, -0.05 + j * 0.1
                b.box(PAPER, x - 0.05, 0.0, z - 0.035, x + 0.05, 0.045, z + 0.035)
                b.box(BUTTER, x - 0.05, 0.045, z - 0.035, x + 0.05, 0.05, z + 0.035)
    elif kind == "curd":
        for dx, dz in ((-0.1, -0.04), (0.02, 0.05), (0.12, -0.05)):
            cyl(b, TUB, 0.05, 0.07, dx, 0.0, dz, seg=14, r1=0.06)
            cyl(b, LID_RED, 0.062, 0.012, dx, 0.07, dz, seg=14)
    return b


GOODS = ("eggs", "milk", "goat_milk", "cheese", "goat_cheese", "butter", "curd")


def generate():
    save(dairy(1), OUT_BUILD, "dairy_s1")
    save(dairy(2), OUT_BUILD, "dairy_s2")
    save(dairy(3), OUT_BUILD, "dairy")
    save(stall(), OUT_FARM, "stall")
    for g in GOODS:
        save(goods(g), OUT_FARM, f"stall_{g}")


if __name__ == "__main__":
    generate()
