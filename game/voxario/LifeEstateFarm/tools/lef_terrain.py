#!/usr/bin/env python3
"""Krajina kolem statku Life Estate Farm (4 x 4 km, 2 m na pixel) – generováno kódem, bez služeb.

  python3 tools/lef_terrain.py      -> Assets/Terrain/farm_height.png (16 bit), farm_splat.png, layout.json

Statek leží v počátku (0, 0) na rovině. Kolem: louka na sečení, pastvina, zoraná pole, polní cesty, silnice
k výkupně a obchodu, řeka s rovnou nivou a remízky / lesy na mírných kopcích. Rozložení (budovy, louky, cesty,
stromy) zapíše do layout.json – hra (Assets/Scripts/lef/world.lua) z něj staví svět, takže generátor a hra
se nerozejdou. Vrstvy splat mapy: R louka, G hlína / bláto, B štěrk, A zoraná pole.
"""
from __future__ import annotations

import json
import math
import pathlib
import sys

import numpy as np
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent / "Assets" / "Terrain"
SIZE = 4096.0          # m
RES = 2049             # px (2 m)
BASE = 0.0             # výška statku
RANGE = 60.0           # rozsah výškové mapy (m): -20 .. +40
LOW = -20.0

LAYOUT = {
    "size": SIZE,
    "base": LOW,
    "range": RANGE,
    "water_y": -1.4,
    "buildings": [
        {"id": "farmhouse", "model": "Models/farm/farmhouse.glb", "x": 0.0, "z": 0.0, "yaw": 0.0, "r": 9.5, "name": "Statek"},
        {"id": "barn", "model": "Models/farm/barn.glb", "x": -42.0, "z": -4.0, "yaw": 90.0, "r": 14.0, "name": "Stodola"},
        {"id": "shed", "model": "Models/farm/shed.glb", "x": 26.0, "z": -14.0, "yaw": 0.0, "r": 5.5, "name": "Kůlna"},
        {"id": "shop", "model": "Models/farm/shop.glb", "x": 150.0, "z": 92.0, "yaw": 180.0, "r": 10.0,
         "name": "Výkupna a smíšené zboží"},
        {"id": "dealer", "model": "Models/farm/dealer.glb", "x": 214.0, "z": 104.0, "yaw": 180.0, "r": 16.0,
         "name": "Stroje a auta – prodej a servis"},
        {"id": "bank", "model": "Models/farm/bank.glb", "x": 104.0, "z": 96.0, "yaw": 180.0, "r": 8.5,
         "name": "Venkovská banka"},
        # vesnice Lipová u silnice (etapa 6): hospoda a domy sousedů
        {"id": "pub", "model": "Models/farm/pub.glb", "x": 58.0, "z": 101.0, "yaw": 180.0, "r": 11.0,
         "name": "Hospoda U Lípy"},
        {"id": "dum_1", "model": "Models/farm/house_a.glb", "x": 72.0, "z": 58.0, "yaw": 0.0, "r": 7.5, "name": "Lipová č. p. 1"},
        {"id": "dum_2", "model": "Models/farm/house_b.glb", "x": 100.0, "z": 58.0, "yaw": 0.0, "r": 7.5, "name": "Lipová č. p. 2"},
        {"id": "dum_3", "model": "Models/farm/house_c.glb", "x": 128.0, "z": 58.0, "yaw": 0.0, "r": 7.5, "name": "Lipová č. p. 3"},
        {"id": "dum_4", "model": "Models/farm/house_a.glb", "x": 172.0, "z": 58.0, "yaw": 0.0, "r": 7.5, "name": "Lipová č. p. 4"},
        {"id": "dum_5", "model": "Models/farm/house_b.glb", "x": 248.0, "z": 100.0, "yaw": 180.0, "r": 7.5, "name": "Lipová č. p. 5"},
        {"id": "dum_6", "model": "Models/farm/house_c.glb", "x": 272.0, "z": 100.0, "yaw": 180.0, "r": 7.5, "name": "Lipová č. p. 6"},
        {"id": "dum_7", "model": "Models/farm/house_a.glb", "x": 296.0, "z": 100.0, "yaw": 180.0, "r": 7.5, "name": "Lipová č. p. 7"},
        {"id": "doghouse", "model": "Models/farm/doghouse.glb", "x": -9.0, "z": 12.5, "yaw": 90.0, "r": 1.2, "name": "Psí bouda"},
        {"id": "henhouse", "model": "Models/farm/henhouse.glb", "x": 27.0, "z": 21.0, "yaw": 270.0, "r": 2.2, "name": "Kurník"},
    ],
    # louky na sečení (obdélníky x0, z0, x1, z1) a pastvina
    "meadows": [
        {"id": "louka_1", "name": "Louka za kůlnou", "rect": [34.0, -170.0, 154.0, -40.0]},
        {"id": "louka_2", "name": "Dolní louka", "rect": [-170.0, -190.0, -70.0, -60.0]},
    ],
    "fields": [
        [190.0, -360.0, 420.0, -60.0],
        [-420.0, 140.0, -160.0, 380.0],
        [200.0, 150.0, 460.0, 380.0],
    ],
    "road": [[-2040.0, 96.0], [-1200.0, 140.0], [-600.0, 110.0], [-200.0, 86.0], [0.0, 80.0], [300.0, 78.0],
             [700.0, 40.0], [1200.0, 60.0], [2040.0, 120.0]],
    "driveway": [[0.0, 7.0], [0.0, 30.0], [2.0, 55.0], [0.0, 80.0]],
    "tracks": [
        [[8.0, -8.0], [26.0, -24.0], [40.0, -40.0]],
        [[-30.0, -10.0], [-60.0, -40.0], [-80.0, -60.0]],
        [[300.0, 78.0], [300.0, -60.0]],
    ],
    "yard": [-62.0, -30.0, 40.0, 24.0],
    "river": [[-760.0, -2040.0], [-700.0, -1300.0], [-560.0, -700.0], [-640.0, -100.0], [-520.0, 500.0],
              [-600.0, 1100.0], [-480.0, 2040.0]],
    "river_width": 22.0,
    "spawn": {"x": 0.0, "z": 9.5, "yaw": 180.0},
}


# ------------------------------------------------------------------ etapa 8: okresní město Kamenice, pumpa, zastávky
TOWN_RECT = [776.0, 12.0, 1004.0, 182.0]
SHOPS = ["Pekárna", "Řeznictví", "Kavárna U Kašny", "Lékárna", "Papírnictví", "Železářství", "Květinářství", "Drogerie",
         "Trafika", "Knihkupectví", "Hodinářství", "Cukrárna", "Obuv", "Textil"]


def town_buildings():
    out = []
    n = [0]

    def th(x, z, yaw, shop=None):
        i = n[0]
        n[0] += 1
        var = "abcdef"[(i * 5 + 3) % 6]
        if shop == "Kavárna U Kašny":
            var = "c"
        elif var == "c":
            var = "d"
        out.append({"id": f"mesto_{i + 1}", "model": f"Models/town/townhouse_{var}.glb", "x": round(x, 1), "z": round(z, 1),
                    "yaw": yaw, "r": 7.0, "minor": True, "name": shop or f"Kamenice, Náměstí č. p. {i + 1}"})
    shops = iter(SHOPS)
    for i in range(7):
        th(833.0, 72.0 + 9.2 * i, 90.0, next(shops) if i % 2 == 0 else None)
        th(927.0, 72.0 + 9.2 * i, 270.0, next(shops) if i % 2 == 1 else None)
    for i in range(4):
        th(790.0 + 9.2 * i, 62.0, 180.0)
        th(942.4 + 9.2 * i, 67.0, 180.0, next(shops) if i == 0 else None)
    for i in range(8):
        th(846.0 + 9.2 * i, 28.0, 0.0, next(shops) if i in (2, 5) else None)
    out += [
        {"id": "namesti", "model": "Models/town/square.glb", "x": 880.0, "z": 100.0, "yaw": 0.0, "r": 52.0, "minor": True,
         "name": "Náměstí v Kamenici"},
        {"id": "kostel", "model": "Models/town/church.glb", "x": 880.0, "z": 158.0, "yaw": 180.0, "r": 18.0,
         "name": "Kostel sv. Jakuba"},
        {"id": "pumpa", "model": "Models/town/fuel_station.glb", "x": 520.0, "z": 78.0, "yaw": 180.0, "r": 13.0,
         "name": "Čerpací stanice", "road_pad": True},
        {"id": "zastavka_lipova", "model": "Models/town/bus_stop.glb", "x": 86.0, "z": 71.0, "yaw": 0.0, "r": 2.5, "minor": True,
         "name": "Zastávka Lipová"},
        {"id": "zastavka_mesto", "model": "Models/town/bus_stop.glb", "x": 880.0, "z": 56.0, "yaw": 180.0, "r": 2.5, "minor": True,
         "name": "Zastávka Kamenice, náměstí"},
    ]
    return out


LAYOUT["buildings"] += town_buildings()
LAYOUT["town"] = {"name": "Kamenice", "rect": TOWN_RECT, "center": [880.0, 100.0]}

# ------------------------------------------------------------------ etapa 10: železnice, nádraží, silo
# hlavní trať v ose z = 440 přes celou mapu (most přes řeku), vlečka k silu severně od trati
RAIL = {"z": 440.0, "x0": -2040.0, "x1": 2040.0, "siding": [930.0, 1090.0, 447.5]}
LAYOUT["rail"] = RAIL
LAYOUT["buildings"] += [
    {"id": "nadrazi", "model": "Models/rail/station.glb", "x": 880.0, "z": 424.0, "yaw": 0.0, "r": 14.0,
     "name": "Nádraží Kamenice"},
    {"id": "silo", "model": "Models/rail/silo.glb", "x": 1010.0, "z": 470.0, "yaw": 180.0, "r": 18.0,
     "name": "Silo Agro Kamenice"},
]
LAYOUT["tracks"] += [
    [[880.0, 182.0], [880.0, 300.0], [880.0, 414.0]],
    [[880.0, 414.0], [960.0, 416.0], [1010.0, 430.0], [1010.0, 452.0]],
]


def seg_dist(px, pz, pts):
    """Vzdálenost bodů mřížky od lomené čáry."""
    d = np.full(px.shape, 1e9, np.float32)
    for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
        vx, vz = bx - ax, bz - az
        L2 = vx * vx + vz * vz
        t = np.clip(((px - ax) * vx + (pz - az) * vz) / max(L2, 1e-6), 0.0, 1.0)
        dx, dz = px - (ax + t * vx), pz - (az + t * vz)
        d = np.minimum(d, np.sqrt(dx * dx + dz * dz))
    return d


def rect_dist(px, pz, r):
    x0, z0, x1, z1 = r
    dx = np.maximum(np.maximum(x0 - px, px - x1), 0)
    dz = np.maximum(np.maximum(z0 - pz, pz - z1), 0)
    return np.sqrt(dx * dx + dz * dz)


def value_noise(px, pz, scale, seed):
    rng = np.random.default_rng(seed)
    n = 64
    grid = rng.random((n + 1, n + 1)).astype(np.float32)
    u = (px / scale) % n
    v = (pz / scale) % n
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    fu, fv = u - i, v - j
    fu, fv = fu * fu * (3 - 2 * fu), fv * fv * (3 - 2 * fv)
    a, b = grid[j, i], grid[j, (i + 1) % n]
    c, d = grid[(j + 1) % n, i], grid[(j + 1) % n, (i + 1) % n]
    return (a * (1 - fu) + b * fu) * (1 - fv) + (c * (1 - fu) + d * fu) * fv


def fbm(px, pz, scale, octaves, seed):
    s, amp, tot, norm = scale, 1.0, 0.0, 0.0
    for o in range(octaves):
        tot = tot + amp * value_noise(px, pz, s, seed + o)
        norm += amp
        amp *= 0.5
        s *= 0.5
    return tot / norm


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def seg_proj(px, pz, pts):
    """Vzdálenost od lomené čáry a staničení (m od začátku) nejbližšího bodu."""
    d = np.full(px.shape, 1e9, np.float32)
    st = np.zeros(px.shape, np.float32)
    s0 = 0.0
    for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
        vx, vz = bx - ax, bz - az
        L2 = vx * vx + vz * vz
        ln = math.sqrt(L2)
        t = np.clip(((px - ax) * vx + (pz - az) * vz) / max(L2, 1e-6), 0.0, 1.0)
        dx, dz = px - (ax + t * vx), pz - (az + t * vz)
        dd = np.sqrt(dx * dx + dz * dz)
        m = dd < d
        d = np.where(m, dd, d)
        st = np.where(m, s0 + t * ln, st)
        s0 += ln
    return d, st


def road_profile(h, px, pz, c, driver, w, dtown, tc):
    """Silnice v plynulém podélném sklonu (žádné hrby u staveb, pumpa na rovině u silnice).
    Podélný profil = terén pod osou silnice vyhlazený na ~200 m; ve městě přesně na úrovni náměstí;
    u čerpací stanice vodorovně. Okolí se k silnici přimkne (násep / zářez), stavby pak na rovince."""
    L = LAYOUT
    road = L["road"]
    lens = [math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(road[:-1], road[1:])]
    total = sum(lens)
    ss = np.arange(0.0, total + 2.0, 2.0)
    xs, zs = np.interp(ss, np.cumsum([0.0] + lens), [p[0] for p in road]), np.interp(ss, np.cumsum([0.0] + lens), [p[1] for p in road])

    def grid(a, x, z):
        i = np.clip(np.round((z / SIZE + 0.5) * (RES - 1)).astype(int), 0, RES - 1)
        j = np.clip(np.round((x / SIZE + 0.5) * (RES - 1)).astype(int), 0, RES - 1)
        return a[i, j]
    prof = grid(h, xs, zs).astype(np.float64)
    ok = grid(driver, xs, zs) > w + 30.0            # přes řeku (brod) profil neměří
    prof = np.interp(ss, ss[ok], prof[ok])
    ker = np.ones(101) / 101.0                     # ~200 m
    prof = np.convolve(np.pad(prof, 50, mode="edge"), ker, mode="valid")
    # ve městě přesně na úrovni náměstí; město leží výš, silnice k němu stoupá plynule (~250 m)
    kt = smooth(0.0, 250.0, grid(dtown, xs, zs))
    prof = prof * kt + tc * (1 - kt)
    # stavby u silnice (pumpa): rovný úsek 2 x 40 m kolem nejbližšího bodu, přechod 80 m
    for b in L["buildings"]:
        if not b.get("road_pad"):
            continue
        i = int(np.argmin((xs - b["x"]) ** 2 + (zs - b["z"]) ** 2))
        flat = prof[i]
        k = smooth(40.0, 120.0, np.abs(ss - ss[i]))
        prof = prof * k + flat * (1 - k)
        b["pad_y"] = float(flat)
    droad, sroad = seg_proj(px, pz, road)
    roadh = np.interp(sroad, ss, prof).astype(np.float32)
    k = smooth(4.5, 32.0, droad)
    k = np.maximum(k, 1 - smooth(w + 1.0, w + 12.0, driver))     # koryto řeky zůstane
    h = h * k + roadh * (1 - k)
    # stavby: rovinka přes celý půdorys (i rohy), u silnice ve výšce silnice
    for b in L["buildings"]:
        db = np.sqrt((px - b["x"]) ** 2 + (pz - b["z"]) ** 2)
        core = b["r"] * 1.35 + 2.0
        k = smooth(core, core + 20.0, db)
        if "pad_y" in b:
            y = b.pop("pad_y")
        else:
            y = h[np.abs(c - b["z"]).argmin(), np.abs(c - b["x"]).argmin()]
        h = h * k + y * (1 - k)
    return h


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    c = (np.arange(RES, dtype=np.float32) / (RES - 1) - 0.5) * SIZE
    px, pz = np.meshgrid(c, c)
    L = LAYOUT
    # mírně zvlněná krajina: kopce do ~30 m daleko od statku, u statku a polí rovina
    hills = (fbm(px + 3000, pz + 1700, 900.0, 5, 11) - 0.45) * 70.0
    dfarm = np.sqrt(px * px + pz * pz)
    flat = smooth(260.0, 700.0, dfarm)
    h = hills * flat + (fbm(px, pz, 160.0, 3, 5) - 0.5) * 1.6 * (0.4 + 0.6 * flat)
    for r in [m["rect"] for m in L["meadows"]] + L["fields"]:
        k = smooth(0.0, 60.0, rect_dist(px, pz, r))
        h = h * k + (fbm(px, pz, 120.0, 2, 9) - 0.5) * 0.8 * (1 - k)
    # silnice a příjezd: násep v rovině okolí
    droad = seg_dist(px, pz, L["road"])
    h = h * smooth(6.0, 40.0, droad) + (h * 0.15) * (1 - smooth(6.0, 40.0, droad))
    # řeka: koryto 2,5 m pod nivou, niva rovná
    driver = seg_dist(px, pz, L["river"])
    w = L["river_width"] / 2
    valley = smooth(w + 10.0, w + 140.0, driver)
    h = h * valley
    bed = -3.2 * (1 - smooth(w * 0.4, w + 4.0, driver))
    h = h + bed
    # město na rovině (výška středu náměstí)
    dtown = rect_dist(px, pz, TOWN_RECT)
    tc = h[np.abs(c - 100.0).argmin(), np.abs(c - 880.0).argmin()]
    kt = smooth(0.0, 70.0, dtown)
    h = h * kt + tc * (1 - kt)
    # železnice: násep s plynulým sklonem (podélný profil = vyhlazený terén), přes řeku most (koryto zůstane)
    rz = RAIL["z"]
    row = int(np.abs(c - rz).argmin())
    prof = h[row].astype(np.float64).copy()
    river_row = driver[row]
    ok = river_row > w + 30.0
    xs = np.arange(RES)
    prof = np.interp(xs, xs[ok], prof[ok])
    ker = np.ones(151) / 151.0          # ~300 m
    prof = np.convolve(np.pad(prof, 75, mode="edge"), ker, mode="valid")
    prof = np.maximum(prof, 0.6)        # nad nivou řeky
    dr = np.abs(pz - rz)
    sx0, sx1, sz = RAIL["siding"]
    dr = np.minimum(dr, np.where((px > sx0 - 40) & (px < sx1 + 40), np.abs(pz - sz), 1e9))
    kr = smooth(5.0, 26.0, dr)
    bridge = 1 - smooth(w + 1.0, w + 12.0, driver)      # v korytě řeky násep není (most)
    kr = np.maximum(kr, bridge)
    h = h * kr + prof[None, :].astype(np.float32) * (1 - kr)
    # dvůr přesně rovný (budovy stojí na terénu)
    dyard = rect_dist(px, pz, L["yard"])
    h = h * smooth(0.0, 25.0, dyard)
    for b in L["buildings"]:
        db = np.sqrt((px - b["x"]) ** 2 + (pz - b["z"]) ** 2)
        k = smooth(b["r"] + 2.0, b["r"] + 22.0, db)
        center = h[np.abs(c - b["z"]).argmin(), np.abs(c - b["x"]).argmin()]
        h = h * k + center * (1 - k)   # stavba na rovince (výška středu)
    h_old = h.copy()     # výška pro výběr druhů stromů (beze změny oproti dřívějším verzím – stejné rozmístění)
    h = road_profile(h, px, pz, c, driver, w, dtown, tc)
    hmap = np.clip((h - LOW) / RANGE, 0, 1)
    Image.fromarray((hmap * 65535 + 0.5).astype(np.uint16)).save(OUT / "farm_height.png")

    # splat: louka všude, hlína u řeky / na cestách, štěrk dvůr a cesty, pole
    dtrack = np.full(px.shape, 1e9, np.float32)
    for t in L["tracks"]:
        dtrack = np.minimum(dtrack, seg_dist(px, pz, t))
    ddrive = seg_dist(px, pz, L["driveway"])
    dfield = np.full(px.shape, 1e9, np.float32)
    for r in L["fields"]:
        dfield = np.minimum(dfield, rect_dist(px, pz, r))
    noise = fbm(px, pz, 14.0, 3, 21)
    gravel = np.maximum(1 - smooth(1.6, 3.2, ddrive), 1 - smooth(0.0, 4.0 + noise * 6, dyard))
    gravel = np.maximum(gravel, (1 - smooth(4.0, 7.0, droad)) * 0.6)
    gravel = np.maximum(gravel, (1 - smooth(0.0, 3.0, dtown)) * 0.9)
    mud = np.maximum(1 - smooth(1.0, 2.6, dtrack + noise * 1.5), (1 - smooth(w, w + 6.0, driver)))
    # štěrkové lože trati
    sx0, sx1, sz = RAIL["siding"]
    drail = np.minimum(np.abs(pz - RAIL["z"]), np.where((px > sx0 - 30) & (px < sx1 + 30), np.abs(pz - sz), 1e9))
    gravel = np.maximum(gravel, 1 - smooth(2.6, 4.2, drail))
    mud = np.maximum(mud, smooth(0.62, 0.8, fbm(px, pz, 60.0, 3, 33)) * 0.5 * smooth(150, 300, dfarm))
    field = 1 - smooth(0.0, 3.0 + noise * 3, dfield)
    grass = np.ones_like(px)
    wsum = np.zeros_like(px)
    W = [grass * (1 - np.maximum.reduce([gravel, mud, field])), mud * (1 - gravel), gravel, field * (1 - gravel)]
    for k in W:
        wsum += k
    rgba = np.stack([k / np.maximum(wsum, 1e-4) for k in W], -1)
    # kanály zvlášť (RGBA resize v PIL násobí barvu alfou – vrstvy by se vynulovaly tam, kde nejsou pole)
    chans = [Image.fromarray((rgba[..., i] * 255 + 0.5).astype(np.uint8), "L").resize((2048, 2048), Image.LANCZOS) for i in range(4)]
    Image.merge("RGBA", chans).save(OUT / "farm_splat.png")

    # stromy: remízky a lesy na kopcích (mimo dvůr, cesty, pole, louky, řeku), aleje u silnice
    rng = np.random.default_rng(42)
    trees = []
    forest = fbm(px, pz, 260.0, 4, 77)

    def free(x, z):
        if abs(x) > SIZE / 2 - 40 or abs(z) > SIZE / 2 - 40:
            return False
        if math.hypot(x, z) < 120:
            return False
        for m in L["meadows"]:
            r = m["rect"]
            if r[0] - 8 < x < r[2] + 8 and r[1] - 8 < z < r[3] + 8:
                return False
        for r in L["fields"]:
            if r[0] - 6 < x < r[2] + 6 and r[1] - 6 < z < r[3] + 6:
                return False
        for b in L["buildings"]:
            if math.hypot(x - b["x"], z - b["z"]) < b["r"] + 14:
                return False
        t = TOWN_RECT
        if t[0] - 25 < x < t[2] + 25 and t[1] - 25 < z < t[3] + 25:
            return False
        if abs(z - RAIL["z"]) < 16 or (840 < x < 1110 and 400 < z < 500):
            return False
        return True

    def sample(a, x, z):
        i = int(round((z / SIZE + 0.5) * (RES - 1)))
        j = int(round((x / SIZE + 0.5) * (RES - 1)))
        return a[min(max(i, 0), RES - 1), min(max(j, 0), RES - 1)]

    tries = 0
    while len(trees) < 9000 and tries < 120000:
        tries += 1
        x, z = (rng.random() - 0.5) * SIZE, (rng.random() - 0.5) * SIZE
        f = sample(forest, x, z)
        if rng.random() > smooth(0.52, 0.66, f):
            continue
        if not free(x, z) or sample(droad, x, z) < 12 or sample(driver, x, z) < w + 6 or sample(dtrack, x, z) < 5:
            continue
        kind = ("pine_%d" if sample(h_old, x, z) > 8 and rng.random() < 0.6 else "tree_%d") % rng.integers(0, 3)
        trees.append([kind, round(x, 1), round(z, 1), round(float(rng.random() * 360), 0), round(float(0.9 + rng.random() * 0.8), 2)])
    # alej podél příjezdové cesty a lípy u statku
    for zz in range(30, 76, 12):
        for sx in (-5.5, 5.5):
            trees.append(["tree_%d" % (zz % 3), sx, float(zz), float((zz * 37) % 360), 1.25])
    trees += [["tree_1", -18.0, 16.0, 40.0, 1.6], ["tree_2", 37.0, 21.0, 200.0, 1.4], ["tree_0", 37.0, 8.0, 120.0, 1.5]]
    # rozmístění stromů už vydaného světa se nemění (hráči ho znají; dřívější verze generátoru ho rozmístily
    # jinak) – nové rozmístění jen s přepínačem --new-trees
    prev = OUT / "layout.json"
    if prev.exists() and "--new-trees" not in sys.argv:
        trees = json.loads(prev.read_text(encoding="utf-8")).get("trees", trees)
    L["trees"] = trees
    # mapa povrchů pro hru (trakce, bláto): převládající vrstva po 4 m ve středu mapy 2 x 2 km,
    # řádek = z, znak: g louka, b hlína/bláto, s štěrk, p pole
    half = 1024.0
    i0 = int(round((-half / SIZE + 0.5) * (RES - 1)))
    i1 = int(round((half / SIZE + 0.5) * (RES - 1)))
    dom = np.argmax(np.stack(W, -1), -1)[i0:i1:2, i0:i1:2]
    L["ground"] = {"origin": [-half, -half], "cell": 4.0, "rows": ["".join("gbsp"[v] for v in row) for row in dom]}
    (OUT / "layout.json").write_text(json.dumps(L, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"výšková mapa {RES} px, {len(trees)} stromů, výška {h.min():.1f} .. {h.max():.1f} m")


if __name__ == "__main__":
    main()
