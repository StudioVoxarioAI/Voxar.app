#!/usr/bin/env python3
"""Fotorealistické PBR povrchy Life Estate Farm z fotoskenů Poly Haven (CC0).

  python3 tools/lef_textures.py [--cache <složka>] [--only louka omitka …]

Terén (engine ≥ 1.19, world.terrain layers[i].surface):
  Assets/Textures/terrain/<jméno>_albedo.jpg   sRGB barva se zapečenou okluzí
  Assets/Textures/terrain/<jméno>_surface.png  lineární RGBA: R, G = normála (OpenGL), B = drsnost, A = výška
Stavby a předměty (glTF PBR, vkládají se do modelů tools/lef_farm.py):
  Assets/Textures/build/<jméno>_{basecolor,normal,orm}.jpg
Jen fotoskeny CC0 a deterministické úpravy, žádná generativní služba.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import sys
import urllib.request

import numpy as np
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
ASSETS = HERE.parent / "Assets" / "Textures"
API = "https://api.polyhaven.com/files/"
USER_AGENT = {"User-Agent": "lef-pbr/1.0"}   # Poly Haven odmítá výchozí agent urllib

# vrstva terénu -> (fotosken, barevná úprava RGB)
TERRAIN = {
    "louka": ("leafy_grass", (0.82, 0.96, 0.7)),     # 1 louka a pastviny
    "blato": ("brown_mud_02", (1.0, 1.0, 1.0)),      # 2 hlína, bláto, vyjeté koleje
    "sterk": ("gravel_road", (0.95, 0.97, 1.02), 0.45),  # 3 polní cesty a dvůr (šedý štěrk, sytost 45 %)
    "pole": ("farm_soil", (1.0, 1.0, 1.0)),          # 4 zoraná pole
}
# materiál stavby -> (fotosken, úprava RGB)
BUILD = {
    "omitka": ("plastered_wall_02", (1.0, 0.97, 0.9)),       # fasáda statku
    "tasky": ("clay_roof_tiles_02", (1.0, 1.0, 1.0)),        # pálené tašky
    "prkna": ("raw_plank_wall", (0.86, 0.8, 0.74)),          # stodola, kůlna, ploty
    "podlaha": ("old_wooden_floor_02", (1.0, 1.0, 1.0)),     # dřevěné podlahy uvnitř
    "cihla": ("brick_wall_02", (1.0, 1.0, 1.0)),             # sokl, komín
    "beton": ("concrete_floor_02", (1.0, 1.0, 1.0)),         # podlaha stodoly, chodníky
    "stena": ("beige_wall_001", (1.0, 1.0, 1.0)),            # vnitřní malované stěny
    "dlazba": ("floor_tiles_06", (1.0, 1.0, 1.0)),           # kuchyně a koupelna
    "asfalt": ("asphalt_02", (1.0, 1.0, 1.0)),               # silnice
    "tramy": ("old_planks_02", (0.72, 0.64, 0.58)),          # tmavé trámy, dveře, nábytek
}
TERRAIN_MAPS = {"albedo": "Diffuse", "normal": "nor_gl", "rough": "Rough", "height": "Displacement", "ao": "AO"}
BUILD_MAPS = {"albedo": "Diffuse", "normal": "nor_gl", "arm": "arm"}


def fetch(asset: str, cache: pathlib.Path, maps: dict[str, str]) -> dict[str, pathlib.Path]:
    """Stáhne mapy fotoskenu ve 2k (JPG, kde existuje, jinak PNG) do cache."""
    folder = cache / asset
    folder.mkdir(parents=True, exist_ok=True)
    meta_path = folder / "files.json"
    if not meta_path.exists():
        with urllib.request.urlopen(urllib.request.Request(API + asset, headers=USER_AGENT), timeout=60) as r:
            meta_path.write_bytes(r.read())
    meta = json.loads(meta_path.read_text())
    paths = {}
    for key, name in maps.items():
        if name not in meta:
            continue
        formats = meta[name]["2k"]
        fmt = "jpg" if "jpg" in formats else "png"
        target = folder / f"{name}.{fmt}"
        if not target.exists():
            print(f"  stahuji {asset}/{name}")
            tmp = target.with_suffix(".part")
            with urllib.request.urlopen(urllib.request.Request(formats[fmt]["url"], headers=USER_AGENT), timeout=120) as r, \
                    open(tmp, "wb") as f:
                f.write(r.read())
            os.replace(tmp, target)
        paths[key] = target
    return paths


def load(path: pathlib.Path, size: int, mode: str) -> np.ndarray:
    img = Image.open(path)
    if img.mode in ("I;16", "I;16B", "I"):
        a = np.asarray(img, dtype=np.float32)
        a = a / (65535.0 if a.max() > 255 else 255.0)
        img = Image.fromarray(np.clip(a * 255.0, 0, 255).astype(np.uint8), "L")
    img = img.convert(mode).resize((size, size), Image.LANCZOS)
    return np.asarray(img, dtype=np.float32) / 255.0


def stretch(h: np.ndarray) -> np.ndarray:
    lo, hi = np.percentile(h, 1.5), np.percentile(h, 98.5)
    return np.clip((h - lo) / max(hi - lo, 1e-4), 0.0, 1.0)


def save_rgb(a: np.ndarray, path: pathlib.Path, quality: int = 90) -> None:
    Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(path, quality=quality, optimize=True)


def build_terrain(name: str, cache: pathlib.Path, albedo_size: int, surface_size: int) -> None:
    asset, tint, *rest = TERRAIN[name]
    sat = rest[0] if rest else 1.0
    print(f"terén {name}: {asset}")
    p = fetch(asset, cache, TERRAIN_MAPS)
    out = ASSETS / "terrain"
    out.mkdir(parents=True, exist_ok=True)
    albedo = load(p["albedo"], albedo_size, "RGB")
    if sat != 1.0:   # odbarvení (červenohnědý fotosken -> šedý štěrk dvora)
        luma = albedo @ np.array([0.2126, 0.7152, 0.0722], np.float32)
        albedo = luma[..., None] + (albedo - luma[..., None]) * sat
    albedo = albedo * np.array(tint, np.float32)
    ao = load(p["ao"], albedo_size, "L") if "ao" in p else np.ones(albedo.shape[:2], np.float32)
    albedo = albedo * (0.45 + 0.55 * ao)[..., None]   # zapečená okluze (G-buffer nemá kanál AO)
    save_rgb(albedo, out / f"{name}_albedo.jpg")
    normal = load(p["normal"], surface_size, "RGB")
    nxy = normal[..., :2] * 2.0 - 1.0
    nxy -= nxy.mean(axis=(0, 1), keepdims=True)   # sken bývá nakloněný – průměrná normála kolmo z povrchu
    rough = load(p["rough"], surface_size, "L")
    height = stretch(load(p["height"], surface_size, "L"))
    surface = np.dstack([nxy * 0.5 + 0.5, rough, height])
    Image.fromarray((np.clip(surface, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(out / f"{name}_surface.png", optimize=True)


def build_material(name: str, cache: pathlib.Path, size: int) -> None:
    asset, tint = BUILD[name]
    print(f"materiál {name}: {asset}")
    p = fetch(asset, cache, BUILD_MAPS)
    out = ASSETS / "build"
    out.mkdir(parents=True, exist_ok=True)
    save_rgb(load(p["albedo"], size, "RGB") * np.array(tint, np.float32), out / f"{name}_basecolor.jpg")
    save_rgb(load(p["normal"], size, "RGB"), out / f"{name}_normal.jpg", 95)
    orm = load(p["arm"], size, "RGB")
    orm[..., 2] = 0   # nekovové povrchy
    save_rgb(orm, out / f"{name}_orm.jpg")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--cache", default=os.environ.get("LEF_TEXTURE_CACHE", str(pathlib.Path.home() / ".cache" / "lef-polyhaven")))
    ap.add_argument("--albedo", type=int, default=2048)
    ap.add_argument("--surface", type=int, default=1024)
    ap.add_argument("--build", type=int, default=1024)
    ap.add_argument("--only", nargs="*")
    args = ap.parse_args()
    cache = pathlib.Path(args.cache)
    for name in TERRAIN:
        if not args.only or name in args.only:
            build_terrain(name, cache, args.albedo, args.surface)
    for name in BUILD:
        if not args.only or name in args.only:
            build_material(name, cache, args.build)
    (ASSETS / "CREDITS.txt").write_text(
        "Povrchy a materiály: fotoskeny Poly Haven (https://polyhaven.com), licence CC0 1.0.\n"
        "Vygenerováno skriptem tools/lef_textures.py.\n\n" +
        "".join(f"{n}: https://polyhaven.com/a/{a}\n" for n, (a, *_) in {**TERRAIN, **BUILD}.items()), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
