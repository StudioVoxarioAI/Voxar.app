#!/usr/bin/env python3
"""Stavby a vybavení farmy Life Estate Farm ve skutečné velikosti (vlastní tvorba, generováno kódem).

  python3 tools/lef_textures.py      # nejdřív fotoskenové materiály (Assets/Textures/build)
  python3 tools/lef_farm.py          -> Assets/Models/farm/*.glb

Rozměry podle skutečných venkovských staveb (metry):
  statek      14 x 10 m, přízemí 2,8 m světlé výšky, obytné podkroví, sedlová střecha 40°, hřeben 9 m,
              dveře 1,1 x 2,2 m, okna 1,2 x 1,4 m (parapet 0,9 m), zdi 0,45 m; uvnitř chodba se schodištěm,
              obývací pokoj, kuchyně, v podkroví ložnice
  stodola     24 x 14 m, stěny 6 m, vrata 4,6 x 4,6 m na obou štítech (projede traktor s vlekem), betonová podlaha
  kůlna       8 x 5 m, otevřená vpředu, pultová střecha (nářadí, kolečko)
  plot        dřevěný ohradník, pole 3 m
  banka       12 x 10 m, dvě podlaží, hala s přepážkou za sklem, trezor, kancelář
  strojírna   hala 20 x 14 m (6 m), výloha, vrata servisu 4,5 m, kancelář, odstavná plocha 28 x 14 m
Celá stavba je jeden model s kolizí sítě (collider = "mesh"): zdi, schody, podlahy i nábytek.
Počátek modelu = střed půdorysu na úrovni terénu, vchod míří na +Z.
"""
from __future__ import annotations

import math
import os
import pathlib
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from meshkit import Mesh, box, cylinder, merge, write_glb  # noqa: E402

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "Assets" / "Models" / "farm"
TEX = HERE.parent / "Assets" / "Textures" / "build"


def pbr(name, tile, **extra):
    return dict(name=name, texture=str(TEX / f"{name}_basecolor.jpg"), normal=str(TEX / f"{name}_normal.jpg"),
                orm=str(TEX / f"{name}_orm.jpg"), uv_scale=tile, roughness=1.0, **extra)


PLASTER = pbr("omitka", 2.5)
TILES = pbr("tasky", 2.0, uv_swap=True)
PLANKS = pbr("prkna", 2.4)
FLOOR = pbr("podlaha", 2.0)
BRICK = pbr("cihla", 1.6)
CONCRETE = pbr("beton", 3.0)
WALL_IN = pbr("stena", 2.0)
TILE_FLOOR = pbr("dlazba", 1.2)
TIMBER = pbr("tramy", 1.6)
GLASS = dict(name="glass", color=(0.05, 0.07, 0.08), roughness=0.05, metallic=0.2)
FRAME = dict(name="window frame", color=(0.92, 0.92, 0.9), roughness=0.45)
STEEL = dict(name="steel", color=(0.55, 0.56, 0.58), roughness=0.4, metallic=0.9)
DARK_METAL = dict(name="dark metal", color=(0.06, 0.06, 0.065), roughness=0.5, metallic=0.7)
FABRIC = dict(name="fabric", color=(0.32, 0.36, 0.42), roughness=0.95)
LINEN = dict(name="linen", color=(0.86, 0.84, 0.8), roughness=0.9)
CERAMIC = dict(name="ceramic", color=(0.94, 0.94, 0.93), roughness=0.25)
COUNTER = dict(name="countertop", color=(0.2, 0.19, 0.18), roughness=0.35)
LAMP = dict(name="lamp", color=(1.0, 0.95, 0.85), emissive=(1.0, 0.86, 0.66), emissive_strength=3.0)


class Builder:
    """Sbírá geometrii podle materiálu (jeden primitiv na materiál = málo draw callů)."""

    def __init__(self):
        self.parts: dict[str, tuple[list, dict]] = {}

    def add(self, mesh: Mesh, mat: dict):
        key = mat["name"]
        if key not in self.parts:
            self.parts[key] = ([], mat)
        self.parts[key][0].append(mesh)

    def box(self, mat, x0, y0, z0, x1, y1, z1):
        if x1 - x0 < 1e-4 or y1 - y0 < 1e-4 or z1 - z0 < 1e-4:
            return
        self.add(box(x1 - x0, y1 - y0, z1 - z0, center=((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)), mat)

    def save(self, name):
        OUT.mkdir(parents=True, exist_ok=True)
        parts = [(merge(*meshes), mat) for meshes, mat in self.parts.values()]
        write_glb(str(OUT / f"{name}.glb"), parts, name=name)
        tris = sum(len(m.I) for m, _ in parts)
        print(f"{name}.glb: {len(parts)} materiálů, {tris} trojúhelníků")


def wall(b: Builder, mat, axis, fixed0, fixed1, a0, a1, y0, y1, openings=()):
    """Zeď podél osy `axis` ('x' nebo 'z') od a0 do a1, tloušťka fixed0..fixed1 v druhé ose.
    openings = [(střed, šířka, spodek, vršek)] – otvory (dveře, okna) se vynechají."""
    def piece(s0, s1, h0, h1):
        if axis == "x":
            b.box(mat, s0, h0, fixed0, s1, h1, fixed1)
        else:
            b.box(mat, fixed0, h0, s0, fixed1, h1, s1)
    # zeď se rozdělí podél osy podle hran všech otvorů; v každém pruhu zůstanou jen výšky mimo otvory,
    # které ho zasahují (dřív dva otvory nad sebou – okno v přízemí a v patře, dveře a okno nad nimi –
    # spodní otvor zase zazdily)
    ops = [(c - w / 2, c + w / 2, bot, top) for c, w, bot, top in openings]
    cuts = sorted({a0, a1} | {min(max(e, a0), a1) for o in ops for e in o[:2]})
    for s0, s1 in zip(cuts[:-1], cuts[1:]):
        if s1 - s0 < 1e-4:
            continue
        mid = (s0 + s1) / 2
        holes = sorted((bot, top) for o0, o1, bot, top in ops if o0 < mid < o1)
        y = y0
        for bot, top in holes:
            if bot > y:
                piece(s0, s1, y, min(bot, y1))
            y = max(y, top)
        if y < y1:
            piece(s0, s1, y, y1)


def window(b: Builder, axis, plane, c, w, bot, top, thick):
    """Rám a sklo okna v otvoru (plane = střed tloušťky zdi)."""
    f = 0.07
    if axis == "x":
        b.box(FRAME, c - w / 2, bot, plane - 0.05, c + w / 2, bot + f, plane + 0.05)
        b.box(FRAME, c - w / 2, top - f, plane - 0.05, c + w / 2, top, plane + 0.05)
        b.box(FRAME, c - w / 2, bot, plane - 0.05, c - w / 2 + f, top, plane + 0.05)
        b.box(FRAME, c + w / 2 - f, bot, plane - 0.05, c + w / 2, top, plane + 0.05)
        b.box(FRAME, c - 0.03, bot, plane - 0.05, c + 0.03, top, plane + 0.05)
        b.box(GLASS, c - w / 2 + f, bot + f, plane - 0.01, c + w / 2 - f, top - f, plane + 0.01)
        b.box(FRAME, c - w / 2 - 0.05, bot - 0.05, plane - thick / 2 - 0.08, c + w / 2 + 0.05, bot, plane + thick / 2 + 0.08)
    else:
        b.box(FRAME, plane - 0.05, bot, c - w / 2, plane + 0.05, bot + f, c + w / 2)
        b.box(FRAME, plane - 0.05, top - f, c - w / 2, plane + 0.05, top, c + w / 2)
        b.box(FRAME, plane - 0.05, bot, c - w / 2, plane + 0.05, top, c - w / 2 + f)
        b.box(FRAME, plane - 0.05, bot, c + w / 2 - f, plane + 0.05, top, c + w / 2)
        b.box(FRAME, plane - 0.05, bot, c - 0.03, plane + 0.05, top, c + 0.03)
        b.box(GLASS, plane - 0.01, bot + f, c - w / 2 + f, plane + 0.01, top - f, c + w / 2 - f)
        b.box(FRAME, plane - thick / 2 - 0.08, bot - 0.05, c - w / 2 - 0.05, plane + thick / 2 + 0.08, bot, c + w / 2 + 0.05)


DOOR_LEAF = dict(TIMBER, name="dvere kridlo", color=(0.72, 0.55, 0.4))
DOOR_FRAME = dict(TIMBER, name="dvere zarubne", color=(0.5, 0.36, 0.25))


def door(b: Builder, axis, s0, s1, out, c, w, bot, top, kind="wood", double=False, angle=90):
    """Dveře v otvoru zdi: zárubeň přes celou tloušťku zdi (lehce přesahuje líce – žádné souběžné plochy
    s ostěním, které by problikávaly) a křídlo otevřené DOVNITŘ kolmo ke zdi, takže průchod zůstane volný.
    axis 'x' = zeď podél X (tloušťka s0..s1 v Z), 'z' = zeď podél Z (tloušťka v X).
    out = +1, když je venek na straně s1, -1 na straně s0. kind 'wood' nebo 'glass'; double = dvoukřídlé."""
    fw, th, eps = 0.07, 0.045, 0.015

    def bx(mat, a0, a1, y0, y1, q0, q1):
        a0, a1 = min(a0, a1), max(a0, a1)
        q0, q1 = min(q0, q1), max(q0, q1)
        if axis == "x":
            b.box(mat, a0, y0, q0, a1, y1, q1)
        else:
            b.box(mat, q0, y0, a0, q1, y1, a1)
    fr = DARK_METAL if kind == "glass" else DOOR_FRAME
    bx(fr, c - w / 2, c - w / 2 + fw, bot, top, s0 - eps, s1 + eps)
    bx(fr, c + w / 2 - fw, c + w / 2, bot, top, s0 - eps, s1 + eps)
    bx(fr, c - w / 2, c + w / 2, top - fw, top, s0 - eps, s1 + eps)
    inner = s0 if out > 0 else s1
    sg = -out                       # směr do místnosti
    clear = w - 2 * fw
    leaves = [(c - w / 2 + fw, 1, clear / 2 if double else clear)]
    if double:
        leaves.append((c + w / 2 - fw, -1, clear / 2))
    for hinge, side, lw in leaves:
        a0 = hinge + side * 0.004
        a1 = a0 + side * th
        q0 = inner + sg * 0.01
        q1 = q0 + sg * lw
        y0, y1 = bot + 0.012, top - fw - 0.008
        if kind == "glass":
            bx(DARK_METAL, a0, a1, y0, y1, q0, q0 + sg * 0.06)
            bx(DARK_METAL, a0, a1, y0, y1, q1 - sg * 0.06, q1)
            bx(DARK_METAL, a0, a1, y0, y0 + 0.12, q0, q1)
            bx(DARK_METAL, a0, a1, y1 - 0.06, y1, q0, q1)
            bx(GLASS, a0 + side * 0.012, a1 - side * 0.012, y0 + 0.12, y1 - 0.06, q0 + sg * 0.06, q1 - sg * 0.06)
        else:
            bx(DOOR_LEAF, a0, a1, y0, y1, q0, q1)
        # klika na volném konci křídla (z obou stran)
        hq = q1 - sg * 0.09
        bx(STEEL, a0 - side * 0.05, a1 + side * 0.05, bot + 1.0, bot + 1.03, hq - 0.07, hq + 0.07)


def prism_x(poly_yz, x0, x1):
    """Konvexní mnohoúhelník v rovině YZ vytažený podél X (štít domu)."""
    n = len(poly_yz)
    P, I = [], []
    for x in (x0, x1):
        for y, z in poly_yz:
            P.append((x, y, z))
    for k in range(1, n - 1):
        I.append((0, k + 1, k))
        I.append((n, n + k, n + k + 1))
    for k in range(n):
        a, c = k, (k + 1) % n
        I.append((a, c, n + c))
        I.append((a, n + c, n + a))
    m = Mesh(np.array(P, np.float32), np.array(I))
    m.flat = True
    return m


def gable_roof(b: Builder, mat, x0, x1, z0, z1, y_eave, pitch, overhang=0.6, thick=0.22):
    """Sedlová střecha s hřebenem podél X; vrací výšku hřebene."""
    half = (z1 - z0) / 2
    zc = (z0 + z1) / 2
    rise = half * math.tan(math.radians(pitch))
    slope = math.hypot(half + overhang, (half + overhang) * math.tan(math.radians(pitch)))
    for side in (-1, 1):
        m = box(x1 - x0 + 2 * overhang, thick, slope, center=(0, 0, 0))
        m.rotate(side * pitch, 0, 0)
        m.translate((x0 + x1) / 2, 0, 0)
        # střed desky: polovina sklonu od hřebene
        dz = side * (half + overhang) / 2
        dy = y_eave + rise - (half + overhang) / 2 * math.tan(math.radians(pitch))
        m.translate(0, dy + thick / 2 / math.cos(math.radians(pitch)), zc + dz)
        b.add(m, mat)
    # hřebenáč
    b.box(mat, x0 - overhang, y_eave + rise + 0.02, zc - 0.18, x1 + overhang, y_eave + rise + 0.28, zc + 0.18)
    return y_eave + rise


def stairs(b: Builder, mat, x0, x1, z_start, z_end, y0, y1, steps):
    """Schodiště podél Z (z_start dole -> z_end nahoře), plné stupně (kolize kapsle)."""
    run = (z_end - z_start) / steps
    rise = (y1 - y0) / steps
    for i in range(steps):
        za, zb = sorted((z_start + i * run, z_start + (i + 1) * run))
        b.box(mat, x0, y0, za, x1, y0 + (i + 1) * rise, zb)


# ------------------------------------------------------------------ nábytek
def table(b, x, z, y, w=1.6, d=0.9, h=0.76):
    b.box(TIMBER, x - w / 2, y + h - 0.05, z - d / 2, x + w / 2, y + h, z + d / 2)
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.box(TIMBER, x + sx * (w / 2 - 0.08) - 0.03, y, z + sz * (d / 2 - 0.08) - 0.03,
                  x + sx * (w / 2 - 0.08) + 0.03, y + h - 0.05, z + sz * (d / 2 - 0.08) + 0.03)


def chair(b, x, z, y, facing):
    b.box(TIMBER, x - 0.22, y + 0.44, z - 0.22, x + 0.22, y + 0.48, z + 0.22)
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.box(TIMBER, x + sx * 0.19 - 0.02, y, z + sz * 0.19 - 0.02, x + sx * 0.19 + 0.02, y + 0.44, z + sz * 0.19 + 0.02)
    bz = z - 0.2 * facing
    b.box(TIMBER, x - 0.22, y + 0.48, bz - 0.02, x + 0.22, y + 0.95, bz + 0.02)


def sofa(b, x0, x1, z, y, depth=0.9, facing=1):
    zb = z - facing * depth / 2
    b.box(FABRIC, x0, y, min(z - depth / 2, z + depth / 2), x1, y + 0.42, max(z - depth / 2, z + depth / 2))
    b.box(FABRIC, x0, y, min(zb, zb + facing * 0.22), x1, y + 0.85, max(zb, zb + facing * 0.22))
    for xa in (x0, x1 - 0.2):
        b.box(FABRIC, xa, y, z - depth / 2, xa + 0.2, y + 0.62, z + depth / 2)


def bed(b, x, z, y, w=1.6, l=2.1):
    b.box(TIMBER, x - w / 2 - 0.05, y, z - l / 2 - 0.05, x + w / 2 + 0.05, y + 0.32, z + l / 2 + 0.05)
    b.box(LINEN, x - w / 2, y + 0.32, z - l / 2, x + w / 2, y + 0.55, z + l / 2)
    b.box(TIMBER, x - w / 2 - 0.05, y, z - l / 2 - 0.1, x + w / 2 + 0.05, y + 1.0, z - l / 2 - 0.05)
    b.box(LINEN, x - w / 2 + 0.1, y + 0.55, z - l / 2 + 0.05, x + w / 2 - 0.1, y + 0.68, z - l / 2 + 0.5)


def kitchen(b, x0, x1, zwall, y, depth=0.62, gap=None):
    """Kuchyňská linka u zdi (zwall = líc zdi, linka míří do místnosti na +Z nebo -Z podle znaménka)."""
    s = 1 if depth > 0 else -1
    za, zb = sorted((zwall, zwall + depth))
    b.box(TIMBER, x0, y, za, x1, y + 0.86, zb)
    b.box(COUNTER, x0 - 0.02, y + 0.86, za, x1 + 0.02, y + 0.9, zb + (0.02 if s > 0 else 0))
    # dřez a varná deska
    xm = (x0 + x1) / 2
    b.box(STEEL, xm - 0.4, y + 0.9, za + 0.1, xm + 0.05, y + 0.905, zb - 0.1)
    b.box(DARK_METAL, x0 + 0.2, y + 0.9, za + 0.06, x0 + 0.8, y + 0.905, zb - 0.06)
    # horní skříňky
    zu0, zu1 = sorted((zwall, zwall + 0.35 * s))
    # nad oknem (gap) žádné skříňky
    for ua, ub in ([(x0, gap[0]), (gap[1], x1)] if gap else [(x0, x1)]):
        if ub - ua > 0.2:
            b.box(TIMBER, ua, y + 1.45, zu0, ub, y + 2.15, zu1)


def fridge(b, x, z, y):
    b.box(CERAMIC, x - 0.3, y, z - 0.32, x + 0.3, y + 1.85, z + 0.32)


def wardrobe(b, x0, x1, z0, z1, y, h=2.1):
    b.box(TIMBER, x0, y, z0, x1, y + h, z1)


def stove(b, x, z, y):
    """Kachlová kamna (obývák)."""
    b.box(BRICK, x - 0.5, y, z - 0.4, x + 0.5, y + 1.5, z + 0.4)
    b.box(DARK_METAL, x - 0.25, y + 0.35, z + 0.4, x + 0.25, y + 0.75, z + 0.42)


def ceiling_lamp(b, x, z, y):
    b.box(DARK_METAL, x - 0.01, y - 0.45, z - 0.01, x + 0.01, y, z + 0.01)
    b.add(cylinder(0.22, 0.08, 0.18, seg=16).translate(x, y - 0.6, z), LAMP)


# ------------------------------------------------------------------ statek
def farmhouse():
    b = Builder()
    W, D = 14.0, 10.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.45            # tloušťka obvodové zdi (omítka venku 0,25 + vnitřní vrstva 0,2)
    fy = 0.45           # podlaha přízemí nad terénem (3 schody)
    ceil = fy + 2.8     # strop přízemí
    slab = ceil + 0.3   # podlaha podkroví
    knee = slab + 1.1   # nadezdívka podkroví
    # sokl z cihel a základová deska
    b.box(BRICK, x0 - 0.05, -0.6, z0 - 0.05, x1 + 0.05, 0.4, z1 + 0.05)
    b.box(FLOOR, x0 + t, 0.4, z0 + t, x1 - t, fy, z1 - t)
    # zápraží se schody před vchodem
    for i in range(3):
        b.box(CONCRETE, -1.4, -0.3, z1, 1.4, 0.15 * (i + 1), z1 + 1.2 - i * 0.3)
    door_w, door_h = 1.1, 2.2
    win = lambda c: (c, 1.2, fy + 0.9, fy + 2.3)  # noqa: E731
    front = [(0.0, door_w, fy, fy + door_h), win(-4.6), win(-2.4), win(2.4), win(4.6)]
    # vzadu: dvě okna v obýváku, v kuchyni okno nad linkou (spodek nad pracovní deskou)
    back = [(0.0, 1.0, fy, fy + door_h), win(-4.6), win(-2.9), (4.45, 1.2, fy + 1.05, fy + 2.3)]
    side = [win(-2.2), win(2.2)]
    top = knee
    for mat, a, bb in ((PLASTER, 0.0, 0.25), (WALL_IN, 0.25, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, 0.4, top, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, 0.4, top, back)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, 0.4, top, side)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, 0.4, top, side)
    for c, w, bot, tp in front[1:]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in back[1:]:
        window(b, "x", z0 + t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in side:
        window(b, "z", x0 + t / 2, c, w, bot, tp, t)
        window(b, "z", x1 - t / 2, c, w, bot, tp, t)
    # vnitřní příčky (obývák | chodba | kuchyně), dveřní otvory
    for xw in (-2.0, 2.0):
        wall(b, WALL_IN, "z", xw - 0.08, xw + 0.08, z0 + t, z1 - t, fy, ceil, [(2.5, 1.0, fy, fy + 2.1), (-3.0, 1.0, fy, fy + 2.1)])
    # strop přízemí s otvorem pro schodiště (x 0,3..1,6, z -1,7..3,1)
    sx0, sx1, sz0, sz1 = 0.3, 1.6, -1.7, 3.1
    b.box(FLOOR, x0 + t, ceil, z0 + t, sx0, slab, z1 - t)
    b.box(FLOOR, sx1, ceil, z0 + t, x1 - t, slab, z1 - t)
    b.box(FLOOR, sx0, ceil, z0 + t, sx1, slab, sz0)
    b.box(FLOOR, sx0, ceil, sz1, sx1, slab, z1 - t)
    # schodiště: 16 stupňů (výška 0,19 m, hloubka 0,3 m) od chodby k podkroví
    stairs(b, TIMBER, sx0 + 0.02, sx1 - 0.02, sz1 - 0.05, sz0 + 0.05, fy, slab, 16)
    # zábradlí kolem otvoru v podkroví
    b.box(TIMBER, sx0 - 0.05, slab, sz0, sx0, slab + 0.95, sz1)
    b.box(TIMBER, sx0, slab + 0.9, sz1, sx1, slab + 0.95, sz1 + 0.05)
    # štíty (trojúhelník nad nadezdívkou)
    pitch = 40.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(knee, z0), (knee, z1), (knee + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLASTER)
    b.add(prism_x(gable, x1 - t, x1), PLASTER)
    # okna ve štítech (podkroví) – sklo na líci
    for xs, sgn in ((x0, -1), (x1, 1)):
        for c in (-1.4, 1.4):
            plane = xs - sgn * 0.0
            b.box(FRAME, plane - 0.04, knee + 0.5, c - 0.6, plane + 0.04, knee + 1.9, c + 0.6)
            b.box(GLASS, plane - 0.05, knee + 0.57, c - 0.53, plane + 0.05, knee + 1.83, c + 0.53)
    ridge = gable_roof(b, TILES, x0, x1, z0, z1, knee, pitch)
    # podhled střechy zevnitř (trámy) – podkroví nepůsobí jako dutý model
    for i in range(8):
        xr = x0 + 0.8 + i * (W - 1.6) / 7
        b.box(TIMBER, xr - 0.08, ridge - 0.5, -0.1, xr + 0.08, ridge - 0.3, 0.1)
    # komín
    # komín vychází z kamen (nezačíná v rovině stropu – jinak na stropě problikává)
    b.box(BRICK, -4.85, fy + 1.45, -2.25, -4.35, ridge + 1.0, -1.75)
    # dveře: zárubně a křídla otevřená dovnitř (vchod a zadní dveře na dvůr)
    door(b, "x", z1 - t, z1, 1, 0.0, door_w, fy, fy + door_h)
    door(b, "x", z0, z0 + t, -1, 0.0, 1.0, fy, fy + door_h)

    # --- přízemí: obývák (západ)
    stove(b, -4.6, -2.0, fy)
    sofa(b, -6.4, -3.6, 1.6, fy, facing=-1)
    table(b, -5.0, 3.6, fy, 1.2, 0.7, 0.45)
    wardrobe(b, -6.95, -6.55, -4.4, -2.8, fy, 1.9)
    # kuchyně (východ)
    kitchen(b, 2.4, 6.5, z0 + t, fy, 0.62, gap=(3.8, 5.1))
    fridge(b, 6.2, -0.6, fy)
    table(b, 4.4, 2.6, fy)
    for dx in (-0.5, 0.5):
        chair(b, 4.4 + dx, 3.4, fy, -1)
        chair(b, 4.4 + dx, 1.8, fy, 1)
    b.box(TILE_FLOOR, 2.08, fy, z0 + t, x1 - t, fy + 0.01, z1 - t)
    # chodba: věšák a botník u dveří
    b.box(TIMBER, -1.9, fy, 3.6, -1.5, fy + 0.5, 4.4)
    # lampy
    for lx, lz in ((-4.5, 0.5), (4.4, 0.0), (0.0, 3.8), (-1.0, -3.5)):
        ceiling_lamp(b, lx, lz, ceil)
    # --- podkroví: ložnice
    bed(b, -4.6, 1.0, slab)
    wardrobe(b, -6.4, -5.8, -3.6, -1.4, slab, 1.6)
    bed(b, 4.8, 1.0, slab, 1.0, 2.0)
    table(b, 4.8, -3.4, slab, 1.2, 0.6)
    chair(b, 4.8, -2.8, slab, -1)
    ceiling_lamp(b, -3.5, 0.0, ridge - 0.5)
    ceiling_lamp(b, 3.5, 0.0, ridge - 0.5)
    b.save("farmhouse")
    print(f"  statek: hřeben {ridge:.2f} m, podlaha přízemí {fy} m, podkroví {slab:.2f} m")


# ------------------------------------------------------------------ stodola
def barn():
    b = Builder()
    W, D, H = 24.0, 14.0, 6.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.2
    b.box(CONCRETE, x0, -0.6, z0, x1, 0.1, z1)
    gate = [(0.0, 4.6, 0.1, 4.7)]
    wall(b, PLANKS, "z", x0, x0 + t, z0, z1, 0.1, H, gate)
    wall(b, PLANKS, "z", x1 - t, x1, z0, z1, 0.1, H, gate)
    wall(b, PLANKS, "x", z1 - t, z1, x0 + t, x1 - t, 0.1, H, [(6.0, 1.2, 0.1, 2.3)])
    wall(b, PLANKS, "x", z0, z0 + t, x0 + t, x1 - t, 0.1, H)
    # sloupy a vaznice
    for i in range(7):
        x = x0 + i * W / 6
        for z in (z0 + 0.3, z1 - 0.3):
            b.box(TIMBER, x - 0.12, 0.1, z - 0.12, x + 0.12, H, z + 0.12)
        b.box(TIMBER, x - 0.1, H - 0.3, z0, x + 0.1, H - 0.1, z1)
    pitch = 30.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(H, z0), (H, z1), (H + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLANKS)
    b.add(prism_x(gable, x1 - t, x1), PLANKS)
    gable_roof(b, TILES, x0, x1, z0, z1, H, pitch, overhang=0.7)
    # otevřená křídla vrat
    for xs, out in ((x0, -1), (x1, 1)):
        for s in (-1, 1):
            xa, xb = sorted((xs, xs + out * 2.3))
            za, zb = sorted((s * 2.35, s * 2.45))
            b.box(PLANKS, xa, 0.15, za, xb, 4.7, zb)
    # sklad: přepážka na seno
    b.box(TIMBER, x0 + 0.2, 0.1, -3.0, x0 + 7.0, 1.2, -2.85)
    b.save("barn")


# ------------------------------------------------------------------ kůlna
def shed():
    b = Builder()
    W, D, Hf, Hb = 8.0, 5.0, 3.2, 2.6
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    b.box(CONCRETE, x0, -0.4, z0, x1, 0.08, z1)
    b.box(PLANKS, x0, 0.08, z0, x1, Hb, z0 + 0.15)
    for xs in (x0, x1 - 0.15):
        b.box(PLANKS, xs, 0.08, z0, xs + 0.15, Hb, z1 - 0.2)
    for x in (x0 + 0.1, 0.0, x1 - 0.1):
        b.box(TIMBER, x - 0.08, 0.08, z1 - 0.3, x + 0.08, Hf, z1 - 0.14)
    # pultová střecha (stoupá dopředu)
    ang = math.degrees(math.atan((Hf - Hb) / D))
    m = box(W + 0.6, 0.12, math.hypot(D, Hf - Hb) + 0.6).rotate(-ang, 0, 0).translate(0, (Hf + Hb) / 2 + 0.08, 0)
    b.add(m, PLANKS)
    # ponk a police
    b.box(TIMBER, x0 + 0.3, 0.08, z0 + 0.2, x0 + 2.6, 0.9, z0 + 0.9)
    for y in (1.3, 1.8):
        b.box(TIMBER, 1.0, y, z0 + 0.15, x1 - 0.3, y + 0.04, z0 + 0.5)
    b.save("shed")


# ------------------------------------------------------------------ ploty, žlab, studna, kopka sena
def fence():
    b = Builder()
    for x in (-1.5, 1.5):
        b.add(cylinder(0.07, 0.07, 1.4, seg=8).translate(x, 0.5, 0), TIMBER)
    for y in (0.45, 0.9, 1.3):
        b.box(TIMBER, -1.55, y - 0.05, -0.03, 1.55, y + 0.05, 0.03)
    b.save("fence")


def hay_swath():
    """Řádek posečené trávy (2 m): ~700 tenkých stébel položených napříč i podélně do nízkého valu (0,6 m
    široký, do 0,18 m vysoký). Barvu (čerstvá zelená -> seno) nastavuje hra přes entity.material_color."""
    rng = np.random.default_rng(7)
    stems = []
    for _ in range(700):
        x = rng.uniform(-1.0, 1.0)
        across = rng.normal(0.0, 0.16)
        h = max(0.0, 0.17 * (1 - (across / 0.34) ** 2)) * rng.uniform(0.2, 1.0)
        length = rng.uniform(0.25, 0.5)
        m = box(length, 0.004, 0.007).rotate(rng.uniform(-25, 25), rng.uniform(-70, 70), rng.uniform(-18, 18))
        m.translate(x, h + 0.01, across)
        m.color((rng.uniform(0.85, 1.1),) * 3)
        stems.append(m)
    b = Builder()
    b.add(merge(*stems), dict(name="hay", color=(0.58, 0.62, 0.3), roughness=0.9, double=True))
    b.save("hay_swath")


# ------------------------------------------------------------------ výkupna a smíšené zboží
def shop():
    """Venkovský obchod 14 x 10 m s výkupnou: prodejna (pult, regály, chladicí vitrína), vjezd do skladu."""
    b = Builder()
    W, D, H = 14.0, 10.0, 3.6
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.35
    fy = 0.15
    b.box(CONCRETE, x0 - 2.0, -0.5, z0, x1, fy, z1 + 2.5)   # podlaha a rampa před vchodem
    win = lambda c: (c, 2.0, fy + 0.6, fy + 2.4)  # noqa: E731
    front = [(-2.0, 1.4, fy, fy + 2.3), win(-5.0), win(1.5), (4.8, 3.2, fy, fy + 3.1)]
    for mat, a, bb in ((PLASTER, 0.0, 0.2), (WALL_IN, 0.2, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy, H, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy, H)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy, H)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy, H)
    for c, w, bot, tp in front[1:3]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    door(b, "x", z1 - t, z1, 1, -2.0, 1.4, fy, fy + 2.3, kind="glass")
    # příčka prodejna | sklad výkupny (sklad vpravo, vrata 3,2 m)
    wall(b, WALL_IN, "z", 2.9, 3.1, z0 + t, z1 - t, fy, H, [(-2.0, 1.2, fy, fy + 2.1)])
    b.box(CONCRETE, x0 - 0.3, H, z0 - 0.3, x1 + 0.3, H + 0.3, z1 + 0.3)   # plochá střecha
    b.box(DARK_METAL, x0 - 0.35, H + 0.3, z0 - 0.35, x1 + 0.35, H + 0.45, z1 + 0.35)
    # štít nad vchodem (název nese hra jako popisek ve světě)
    b.box(dict(name="sign", color=(0.12, 0.28, 0.16), roughness=0.5), -5.5, H - 0.6, z1, 1.5, H + 0.25, z1 + 0.12)
    # prodejna: pult, regály, vitrína
    b.box(TIMBER, -4.2, fy, 1.2, -1.0, fy + 1.0, 1.9)
    b.box(COUNTER, -4.25, fy + 1.0, 1.15, -0.95, fy + 1.05, 1.95)
    for i in range(3):
        xr = -6.3 + i * 2.2
        b.box(TIMBER, xr, fy, z0 + t, xr + 1.6, fy + 2.0, z0 + t + 0.45)
        for y in (0.5, 1.0, 1.5):
            b.box(TIMBER, xr, fy + y, z0 + t, xr + 1.6, fy + y + 0.03, z0 + t + 0.45)
    b.box(CERAMIC, 0.4, fy, z0 + t, 2.6, fy + 2.0, z0 + t + 0.7)
    b.box(GLASS, 0.5, fy + 0.3, z0 + t + 0.7, 2.5, fy + 1.9, z0 + t + 0.72)
    # sklad: palety
    for i in range(3):
        b.box(TIMBER, 3.6 + i * 1.3, fy, -3.8, 4.8 + i * 1.3, fy + 0.15, -2.6)
    for lx, lz in ((-4.0, 0.0), (-1.0, -2.5), (5.0, 0.0)):
        ceiling_lamp(b, lx, lz, H)
    b.save("shop")



# ------------------------------------------------------------------ banka
def bank():
    """Venkovská pobočka banky 12 x 10 m, dvě podlaží (přízemí 3,3 m): hala s přepážkou za sklem, trezor, kancelář."""
    b = Builder()
    W, D = 12.0, 10.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.4
    fy = 0.3
    ceil = fy + 3.3
    slab = ceil + 0.3
    top = slab + 3.0
    b.box(BRICK, x0 - 0.05, -0.6, z0 - 0.05, x1 + 0.05, fy - 0.05, z1 + 0.05)
    b.box(TILE_FLOOR, x0 + t, fy - 0.05, z0 + t, x1 - t, fy, z1 - t)
    for i in range(2):
        b.box(CONCRETE, -2.0, -0.3, z1, 2.0, 0.15 * (i + 1), z1 + 1.0 - i * 0.4)
    win = lambda c, y0=fy + 0.9, y1=fy + 2.7: (c, 1.4, y0, y1)  # noqa: E731
    up = lambda c: (c, 1.4, slab + 0.9, slab + 2.3)  # noqa: E731
    front = [(0.0, 1.8, fy, fy + 2.5), win(-3.8), win(3.8), up(-3.8), up(0.0), up(3.8)]
    back = [win(3.0), up(-3.0), up(3.0)]      # vlevo dole je u zadní zdi trezor – okno tam není
    side = [win(-2.0), win(2.0), up(-2.0), up(2.0)]
    for mat, a, bb in ((PLASTER, 0.0, 0.22), (WALL_IN, 0.22, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy - 0.05, top, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy - 0.05, top, back)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy - 0.05, top, side)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy - 0.05, top, side)
    for c, w, bot, tp in front[1:]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in back:
        window(b, "x", z0 + t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in side:
        window(b, "z", x0 + t / 2, c, w, bot, tp, t)
        window(b, "z", x1 - t / 2, c, w, bot, tp, t)
    # skleněné dveře, strop, patro (kanceláře – zavřené), římsa a valbová střecha jako sedlová
    door(b, "x", z1 - t, z1, 1, 0.0, 1.8, fy, fy + 2.5, kind="glass", double=True)
    b.box(FLOOR, x0 + t, ceil, z0 + t, x1 - t, slab, z1 - t)
    b.box(CONCRETE, x0 - 0.15, slab - 0.15, z0 - 0.15, x1 + 0.15, slab + 0.05, z1 + 0.15)
    pitch = 32.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(top, z0), (top, z1), (top + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLASTER)
    b.add(prism_x(gable, x1 - t, x1), PLASTER)
    gable_roof(b, TILES, x0, x1, z0, z1, top, pitch, overhang=0.5)
    # štít s názvem nad vchodem (název nese hra jako popisek)
    b.box(dict(name="sign", color=(0.1, 0.16, 0.3), roughness=0.4), -3.2, fy + 2.75, z1, 3.2, fy + 3.25, z1 + 0.1)
    # přepážka: pult přes celou šířku se sklem, průchod vpravo
    zc = -0.6
    b.box(TIMBER, x0 + t, fy, zc - 0.35, 3.4, fy + 1.1, zc + 0.35)
    b.box(COUNTER, x0 + t, fy + 1.1, zc - 0.4, 3.4, fy + 1.15, zc + 0.45)
    b.box(GLASS, x0 + t, fy + 1.15, zc - 0.02, 3.4, fy + 2.4, zc + 0.02)
    for xw in (-3.0, -0.6, 1.8):
        b.box(DARK_METAL, xw - 0.6, fy + 1.15, zc - 0.3, xw + 0.6, fy + 1.17, zc + 0.05)  # podložky přepážek
        chair(b, xw, zc - 1.0, fy, 1)
    # čekárna: lavice a stolek s letáky
    sofa(b, x0 + t + 0.2, x0 + t + 2.6, z1 - t - 1.0, fy, facing=-1)
    table(b, 3.6, 2.6, fy, w=1.2, d=0.7, h=0.5)
    # trezor (ocelové dveře ve zdi) a kancelář vzadu
    wall(b, WALL_IN, "z", -1.0, -0.84, z0 + t, zc - 0.4, fy, ceil, [(-2.6, 1.0, fy, fy + 2.1)])
    b.box(DARK_METAL, x0 + t, fy, z0 + t, -1.0, ceil, z0 + t + 0.25)
    b.box(STEEL, -3.6, fy + 0.1, z0 + t + 0.25, -2.2, fy + 2.1, z0 + t + 0.4)
    b.box(STEEL, -2.05, fy + 1.0, z0 + t + 0.4, -1.95, fy + 1.2, z0 + t + 0.55)
    table(b, 2.6, -3.2, fy, w=1.6, d=0.8)
    chair(b, 2.6, -3.9, fy, 1)
    chair(b, 2.6, -2.4, fy, -1)
    for lx, lz in ((-3.0, 2.2), (2.0, 2.2), (-3.0, -3.0), (2.6, -3.0)):
        ceiling_lamp(b, lx, lz, ceil)
    b.save("bank")


# ------------------------------------------------------------------ prodejna strojů
def dealer():
    """Prodejna a servis zemědělských strojů: hala 20 x 14 m (6 m), výloha, vrata servisu 4,5 m, kancelář, odstavná plocha."""
    b = Builder()
    W, D, H = 20.0, 14.0, 6.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.3
    fy = 0.1
    b.box(CONCRETE, x0, -0.6, z0, x1, fy, z1)
    b.box(CONCRETE, x0 - 4.0, -0.6, z1, x1 + 4.0, fy - 0.02, z1 + 14.0)   # odstavná plocha se stroji před halou
    front = [(-6.5, 5.0, fy + 0.5, fy + 4.2), (-1.5, 1.2, fy, fy + 2.3), (5.5, 4.6, fy, fy + 4.6)]
    for mat, a, bb in ((BRICK, 0.0, 0.15), (WALL_IN, 0.15, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, fy, 1.2, front[:2] + [front[2]])
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, fy, 1.2)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, fy, 1.2)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, fy, 1.2)
    for mat, a, bb in ((PLASTER, 0.0, 0.15), (WALL_IN, 0.15, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, 1.2, H, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, 1.2, H, [(-4.0, 3.0, 2.5, 4.0), (4.0, 3.0, 2.5, 4.0)])
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, 1.2, H, [(0.0, 4.0, 2.5, 4.0)])
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, 1.2, H, [(0.0, 4.0, 2.5, 4.0)])
    window(b, "x", z1 - t / 2, -6.5, 5.0, fy + 0.5, fy + 4.2, t)
    for c in (-4.0, 4.0):
        window(b, "x", z0 + t / 2, c, 3.0, 2.5, 4.0, t)
    for xs in (x0, x1):
        window(b, "z", xs + (t / 2 if xs < 0 else -t / 2), 0.0, 4.0, 2.5, 4.0, t)
    door(b, "x", z1 - t, z1, 1, -1.5, 1.2, fy, fy + 2.3, kind="glass")
    # nízká sedlová střecha z plechu
    pitch = 12.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(H, z0), (H, z1), (H + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLASTER)
    b.add(prism_x(gable, x1 - t, x1), PLASTER)
    gable_roof(b, dict(name="roof sheet", color=(0.32, 0.34, 0.36), roughness=0.45, metallic=0.6), x0, x1, z0, z1, H, pitch,
               overhang=0.5, thick=0.12)
    b.box(dict(name="sign", color=(0.62, 0.32, 0.08), roughness=0.4), -9.0, H - 1.3, z1, -2.0, H - 0.3, z1 + 0.12)
    # kancelář prodeje (vlevo vzadu): příčky, pult, stůl
    wall(b, WALL_IN, "x", -1.6, -1.45, x0 + t, -3.0, fy, 3.0, [(-6.0, 1.0, fy, fy + 2.1)])
    wall(b, WALL_IN, "z", -3.15, -3.0, z0 + t, -1.45, fy, 3.0)
    b.box(dict(name="office ceiling", color=(0.85, 0.85, 0.83), roughness=0.9), x0 + t, 3.0, z0 + t, -3.0, 3.12, -1.45)
    b.box(TIMBER, -8.6, fy, 0.4, -4.0, fy + 1.05, 1.1)
    b.box(COUNTER, -8.65, fy + 1.05, 0.35, -3.95, fy + 1.1, 1.15)
    table(b, -6.5, -4.5, fy, w=1.6, d=0.8)
    chair(b, -6.5, -5.2, fy, 1)
    # servis: ponk, regál s díly, montážní jáma (obrubník)
    b.box(TIMBER, 6.0, fy, z0 + t, 9.4, fy + 0.9, z0 + t + 0.8)
    b.box(STEEL, 6.0, fy + 0.9, z0 + t, 9.4, fy + 0.95, z0 + t + 0.8)
    for i in range(4):
        b.box(STEEL, x1 - t - 0.6, fy + i * 0.7, -5.0, x1 - t, fy + i * 0.7 + 0.04, 1.0)
    b.box(STEEL, x1 - t - 0.6, fy, -5.0, x1 - t - 0.55, fy + 2.4, -4.95)
    b.box(STEEL, x1 - t - 0.6, fy, 0.95, x1 - t - 0.55, fy + 2.4, 1.0)
    b.box(dict(name="yellow line", color=(0.85, 0.7, 0.1), roughness=0.6), 2.8, fy, -3.0, 8.2, fy + 0.02, -2.85)
    for lx in (-6.0, 0.0, 6.0):
        for lz in (-3.0, 3.0):
            ceiling_lamp(b, lx, lz, H - 0.3)
    b.save("dealer")


# ------------------------------------------------------------------ vesnice: rodinné domy a hospoda
def house(name, plaster, roof, W=11.0, D=8.0, porch=True):
    """Přízemní venkovský dům (W x D) s obytným podkrovím: chodba, obývák s kuchyní, ložnice, koupelna."""
    b = Builder()
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.4
    fy = 0.35
    ceil = fy + 2.7
    b.box(BRICK, x0 - 0.05, -0.6, z0 - 0.05, x1 + 0.05, 0.3, z1 + 0.05)
    b.box(FLOOR, x0 + t, 0.3, z0 + t, x1 - t, fy, z1 - t)
    for i in range(2):
        b.box(CONCRETE, -1.2, -0.3, z1, 1.2, 0.17 * (i + 1), z1 + 1.0 - i * 0.4)
    win = lambda c: (c, 1.2, fy + 0.9, fy + 2.3)  # noqa: E731
    front = [(0.0, 1.0, fy, fy + 2.15), win(-3.2), win(3.2)]
    back = [win(-3.2), win(0.0), win(3.2)]
    side = [win(-1.6), win(1.6)]
    for mat, a, bb in ((plaster, 0.0, 0.22), (WALL_IN, 0.22, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, 0.3, ceil, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, 0.3, ceil, back)
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, 0.3, ceil, side)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, 0.3, ceil, side)
    for c, w, bot, tp in front[1:]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in back:
        window(b, "x", z0 + t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in side:
        window(b, "z", x0 + t / 2, c, w, bot, tp, t)
        window(b, "z", x1 - t / 2, c, w, bot, tp, t)
    # příčky: obývák s kuchyní (západ) | chodba | ložnice a koupelna (východ)
    wall(b, WALL_IN, "z", -1.08, -0.92, z0 + t, z1 - t, fy, ceil, [(2.4, 1.0, fy, fy + 2.1)])
    wall(b, WALL_IN, "z", 0.92, 1.08, z0 + t, z1 - t, fy, ceil, [(2.4, 1.0, fy, fy + 2.1), (-1.6, 0.9, fy, fy + 2.1)])
    wall(b, WALL_IN, "x", -0.88, -0.72, 1.08, x1 - t, fy, ceil, [(2.6, 0.8, fy, fy + 2.1)])
    b.box(FLOOR, x0, ceil, z0, x1, ceil + 0.2, z1)
    pitch = 42.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(ceil + 0.2, z0), (ceil + 0.2, z1), (ceil + 0.2 + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + 0.3), plaster)
    b.add(prism_x(gable, x1 - 0.3, x1), plaster)
    ridge = gable_roof(b, roof, x0, x1, z0, z1, ceil + 0.2, pitch, overhang=0.5)
    b.box(BRICK, 2.6, ceil, -1.6, 3.2, ridge + 0.8, -1.0)
    door(b, "x", z1 - t, z1, 1, 0.0, 1.0, fy, fy + 2.15)   # vchodové dveře otevřené dovnitř
    if porch:   # lavička před domem
        b.box(TIMBER, 2.0, 0.0, z1 + 0.6, 3.8, 0.45, z1 + 1.0)
    # obývák s kuchyní
    kitchen(b, x0 + t + 0.1, x0 + t + 2.6, z0 + t, fy, 0.62)
    fridge(b, -1.5, z0 + t + 0.4, fy)
    table(b, -3.4, 1.4, fy, 1.4, 0.8)
    for dx in (-0.45, 0.45):
        chair(b, -3.4 + dx, 2.1, fy, -1)
        chair(b, -3.4 + dx, 0.7, fy, 1)
    sofa(b, -4.9, -2.9, 3.0, fy, facing=-1)
    # ložnice a koupelna
    bed(b, 3.4, 2.0, fy)
    wardrobe(b, 4.5, 5.0, -0.4, 0.8, fy, 2.0)
    b.box(TILE_FLOOR, 1.08, fy, z0 + t, x1 - t, fy + 0.01, -0.88)
    b.box(CERAMIC, 3.8, fy, z0 + t, 5.0, fy + 0.55, z0 + t + 0.75)    # vana
    b.box(CERAMIC, 1.4, fy, z0 + t, 1.9, fy + 0.85, z0 + t + 0.45)    # umyvadlo
    for lx, lz in ((-3.2, 0.0), (0.0, 2.0), (3.2, 2.0), (3.0, -2.6)):
        ceiling_lamp(b, lx, lz, ceil)
    b.save(name)


def pub():
    """Venkovská hospoda 16 x 11 m: výčep s pípou, stoly a lavice, kamna, záchody, předzahrádka."""
    b = Builder()
    W, D = 16.0, 11.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.45
    fy = 0.3
    ceil = fy + 3.2
    b.box(BRICK, x0 - 0.05, -0.6, z0 - 0.05, x1 + 0.05, 0.25, z1 + 0.05)
    b.box(FLOOR, x0 + t, 0.25, z0 + t, x1 - t, fy, z1 - t)
    b.box(CONCRETE, -7.0, -0.3, z1, 7.0, 0.12, z1 + 4.5)    # předzahrádka
    win = lambda c: (c, 1.4, fy + 0.95, fy + 2.5)  # noqa: E731
    front = [(0.0, 1.4, fy, fy + 2.3), win(-5.5), win(-3.0), win(3.0), win(5.5)]
    side = [win(-2.5), win(2.0)]
    PUB_PLASTER = dict(PLASTER, name="omitka hospoda", color=(1.0, 0.93, 0.78))
    for mat, a, bb in ((PUB_PLASTER, 0.0, 0.25), (WALL_IN, 0.25, t)):
        wall(b, mat, "x", z1 - bb, z1 - a, x0 + a, x1 - a, 0.25, ceil, front)
        wall(b, mat, "x", z0 + a, z0 + bb, x0 + a, x1 - a, 0.25, ceil, [(-3.9, 1.0, fy, fy + 2.15)])
        wall(b, mat, "z", x0 + a, x0 + bb, z0 + bb, z1 - bb, 0.25, ceil, side)
        wall(b, mat, "z", x1 - bb, x1 - a, z0 + bb, z1 - bb, 0.25, ceil, side)
    for c, w, bot, tp in front[1:]:
        window(b, "x", z1 - t / 2, c, w, bot, tp, t)
    for c, w, bot, tp in side:
        window(b, "z", x0 + t / 2, c, w, bot, tp, t)
        window(b, "z", x1 - t / 2, c, w, bot, tp, t)
    # vchod (dvoukřídlé dveře) a zadní dveře na dvůr – mezi stoly, ne za výčepem
    door(b, "x", z1 - t, z1, 1, 0.0, 1.4, fy, fy + 2.3, double=True)
    door(b, "x", z0, z0 + t, -1, -3.9, 1.0, fy, fy + 2.15)
    b.box(FLOOR, x0, ceil, z0, x1, ceil + 0.25, z1)
    pitch = 38.0
    rise = (D / 2) * math.tan(math.radians(pitch))
    gable = [(ceil + 0.25, z0), (ceil + 0.25, z1), (ceil + 0.25 + rise, 0.0)]
    b.add(prism_x(gable, x0, x0 + 0.3), PUB_PLASTER)
    b.add(prism_x(gable, x1 - 0.3, x1), PUB_PLASTER)
    ridge = gable_roof(b, TILES, x0, x1, z0, z1, ceil + 0.25, pitch)
    b.box(BRICK, -6.0, ceil, -2.0, -5.3, ridge + 0.9, -1.3)
    # vývěsní štít nad vchodem (název nese hra jako popisek)
    b.box(dict(name="sign pub", color=(0.35, 0.12, 0.08), roughness=0.5), -2.4, ceil - 0.75, z1, 2.4, ceil - 0.05, z1 + 0.1)
    # výčep: pult podél zadní stěny vpravo, pípa, police s lahvemi
    b.box(TIMBER, 1.5, fy, -3.2, 6.8, fy + 1.05, -2.5)
    b.box(COUNTER, 1.45, fy + 1.05, -3.25, 6.85, fy + 1.1, -2.45)
    for i in range(3):
        b.box(STEEL, 3.0 + i * 0.35, fy + 1.1, -2.95, 3.08 + i * 0.35, fy + 1.55, -2.87)
    b.box(TIMBER, 1.6, fy + 1.3, z0 + t, 6.8, fy + 2.4, z0 + t + 0.35)
    for i in range(14):
        b.box(dict(name="bottle", color=(0.1, 0.25, 0.12), roughness=0.15), 1.8 + i * 0.35, fy + 1.33, z0 + t + 0.1,
              1.9 + i * 0.35, fy + 1.65, z0 + t + 0.2)
    for i in range(4):   # barové stoličky
        b.box(TIMBER, 2.2 + i * 1.2, fy, -2.1, 2.55 + i * 1.2, fy + 0.75, -1.75)
    # stoly s lavicemi (lokál)
    for tx, tz in ((-5.6, -2.6), (-5.6, 1.4), (-2.2, -2.6), (-2.2, 1.4), (2.6, 1.4), (5.6, 1.4)):
        table(b, tx, tz, fy, 1.8, 0.8)
        b.box(TIMBER, tx - 0.9, fy, tz - 0.85, tx + 0.9, fy + 0.45, tz - 0.55)
        b.box(TIMBER, tx - 0.9, fy, tz + 0.55, tx + 0.9, fy + 0.45, tz + 0.85)
    stove(b, -7.0, 3.6, fy)
    # předzahrádka: pivní sety
    for tx in (-5.0, -1.5, 3.5):
        table(b, tx, z1 + 2.4, 0.12, 2.0, 0.6)
        b.box(TIMBER, tx - 1.0, 0.12, z1 + 1.6, tx + 1.0, 0.57, z1 + 1.85)
        b.box(TIMBER, tx - 1.0, 0.12, z1 + 2.95, tx + 1.0, 0.57, z1 + 3.2)
    for lx, lz in ((-5.0, -0.6), (-1.5, -0.6), (3.8, -0.6), (4.0, 2.5)):
        ceiling_lamp(b, lx, lz, ceil)
    b.save("pub")
    print(f"  hospoda: hřeben {ridge:.2f} m")


def village():
    house("house_a", dict(PLASTER, name="omitka zluta", color=(1.0, 0.9, 0.66)), TILES)
    house("house_b", dict(PLASTER, name="omitka bila", color=(0.97, 0.97, 0.95)), dict(TILES, name="tasky tmave", color=(0.55, 0.5, 0.52)))
    house("house_c", dict(PLASTER, name="omitka zelena", color=(0.82, 0.92, 0.8)), TILES, W=10.0, D=8.0, porch=False)
    pub()


# ------------------------------------------------------------------ etapa 7: psí bouda, kurník, pletivo
def doghouse():
    """Psí bouda 1,3 x 1,0 m se sedlovou stříškou, vchod zepředu (+z), deka uvnitř."""
    b = Builder()
    W, D, H = 1.3, 1.0, 0.85
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.04
    b.box(TIMBER, x0, 0.0, z0, x1, 0.1, z1)                      # podlaha na hranolech
    door = [(0.0, 0.46, 0.1, 0.68)]
    wall(b, PLANKS, "x", z1 - t, z1, x0, x1, 0.1, H, door)
    wall(b, PLANKS, "x", z0, z0 + t, x0, x1, 0.1, H)
    wall(b, PLANKS, "z", x0, x0 + t, z0 + t, z1 - t, 0.1, H)
    wall(b, PLANKS, "z", x1 - t, x1, z0 + t, z1 - t, 0.1, H)
    gable = [(H, z0), (H, z1), (H + 0.38, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLANKS)
    b.add(prism_x(gable, x1 - t, x1), PLANKS)
    gable_roof(b, dict(PLANKS, name="prkna strecha", color=(0.42, 0.3, 0.22)), x0 - 0.1, x1 + 0.1, z0, z1, H, 37.0,
               overhang=0.12, thick=0.04)
    b.box(dict(FABRIC, name="deka", color=(0.45, 0.2, 0.15)), x0 + 0.1, 0.1, z0 + 0.1, x1 - 0.1, 0.14, z1 - 0.2)
    b.box(STEEL, 0.5, 0.0, z1 + 0.15, 0.78, 0.08, z1 + 0.43)    # miska
    b.save("doghouse")


def henhouse():
    """Kurník 2,6 x 2,0 m na nožkách: dvířka s lávkou, okénko, hřady, snášková hnízda na boku, sedlová střecha."""
    b = Builder()
    W, D = 2.6, 2.0
    x0, x1, z0, z1 = -W / 2, W / 2, -D / 2, D / 2
    t = 0.05
    fy = 0.55
    H = fy + 1.5
    for x in (x0 + 0.1, x1 - 0.1):
        for z in (z0 + 0.1, z1 - 0.1):
            b.box(TIMBER, x - 0.06, 0.0, z - 0.06, x + 0.06, fy, z + 0.06)
    b.box(PLANKS, x0, fy, z0, x1, fy + 0.06, z1)
    front = [(0.6, 0.34, fy + 0.06, fy + 0.5), (-0.6, 0.5, fy + 0.7, fy + 1.15)]
    wall(b, PLANKS, "x", z1 - t, z1, x0, x1, fy, H, front)
    wall(b, PLANKS, "x", z0, z0 + t, x0, x1, fy, H, [(0.0, 0.7, fy + 0.06, fy + 1.4)])   # zadní dveře pro sběr vajec
    wall(b, PLANKS, "z", x0, x0 + t, z0 + t, z1 - t, fy, H)
    wall(b, PLANKS, "z", x1 - t, x1, z0 + t, z1 - t, fy, H)
    window(b, "x", z1 - t / 2, -0.6, 0.5, fy + 0.7, fy + 1.15, t)
    b.box(PLANKS, -0.38, fy + 0.06, z0 - 0.04, 0.38, fy + 1.42, z0)                   # zadní dvířka (zavřená)
    gable = [(H, z0), (H, z1), (H + 0.6, 0.0)]
    b.add(prism_x(gable, x0, x0 + t), PLANKS)
    b.add(prism_x(gable, x1 - t, x1), PLANKS)
    gable_roof(b, TILES, x0 - 0.15, x1 + 0.15, z0, z1, H, 31.0, overhang=0.25, thick=0.08)
    # lávka s příčkami od dvířek na zem
    ang = math.degrees(math.atan2(fy, 1.2))
    m = box(0.32, 0.03, math.hypot(1.2, fy)).rotate(ang, 0, 0).translate(0.6, fy / 2 + 0.03, z1 + 0.6)
    b.add(m, TIMBER)
    for i in range(5):
        zz = z1 + 0.15 + i * 0.22
        yy = fy - (zz - z1) / 1.2 * fy + 0.05
        b.box(TIMBER, 0.45, yy, zz - 0.015, 0.75, yy + 0.025, zz + 0.015)
    # snášková hnízda na boku (bedýnka se stříškou)
    b.box(PLANKS, x1, fy + 0.3, -0.6, x1 + 0.45, fy + 0.75, 0.6)
    m = box(0.6, 0.04, 1.3).rotate(0, 0, -20).translate(x1 + 0.22, fy + 0.84, 0.0)
    b.add(m, dict(PLANKS, name="prkna strecha", color=(0.42, 0.3, 0.22)))
    # hřady a sláma uvnitř
    for zz in (-0.45, 0.15):
        b.box(TIMBER, x0 + 0.1, fy + 0.65 + (zz + 0.45) * 0.4, zz - 0.03, x1 - 0.1, fy + 0.7 + (zz + 0.45) * 0.4, zz + 0.03)
    b.box(dict(LINEN, name="slama", color=(0.78, 0.66, 0.36)), x0 + t, fy + 0.06, z0 + t, x1 - t, fy + 0.1, z1 - t)
    b.save("henhouse")


def wire_fence():
    """Pole pletiva 3 m (výška 1,2 m) pro výběh slepic: dva kůly, horní lať a drátěná oka 10 cm."""
    b = Builder()
    for x in (-1.5, 1.5):
        b.add(cylinder(0.05, 0.05, 1.25, seg=8).translate(x, 0.5, 0), TIMBER)
    b.box(TIMBER, -1.55, 1.18, -0.025, 1.55, 1.24, 0.025)
    wire = dict(STEEL, name="pletivo", color=(0.5, 0.52, 0.5), roughness=0.5, metallic=0.8)
    for i in range(31):
        x = -1.5 + i * 0.1
        b.box(wire, x - 0.004, 0.02, -0.004, x + 0.004, 1.18, 0.004)
    for j in range(12):
        y = 0.04 + j * 0.1
        b.box(wire, -1.5, y - 0.004, -0.004, 1.5, y + 0.004, 0.004)
    b.save("wire_fence")


def animals_props():
    doghouse()
    henhouse()
    wire_fence()


def generate():
    animals_props()
    village()
    bank()
    dealer()
    shop()
    farmhouse()
    barn()
    shed()
    fence()
    hay_swath()


if __name__ == "__main__":
    if "--village" in sys.argv:
        village()
    elif "--animals" in sys.argv:
        animals_props()
    else:
        generate()
