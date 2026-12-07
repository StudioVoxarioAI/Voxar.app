#!/usr/bin/env node
"use strict";

/**
 * Připraví sestavení hry (Unity nebo Voxario) k nahrání do bucketu game-updates/unity:
 *   node game/unity/make-manifest.cjs <složka sestavení> <výstup> <verze> [latest.json | latest-beta.json | latest-candidate.json | latest-fantasy.json | latest-life-estate-farm.json] [předpona]
 * Předpona (např. „fantasy/“) oddělí soubory jiné hry ve stejném bucketu (Eryndor v kanálu Fantasy).
 * Výstup: <výstup>/<verze>/<soubory> (velké soubory rozdělené na .partN) a <výstup>/<manifest>.
 * latest-beta.json je testovací kanál launcheru, latest-candidate.json připravená ostrá verze
 * (ostrý kanál ji uvidí až po zkopírování na latest.json).
 */

const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const PART = 45 * 1024 * 1024;
const [src, out, version, manifestName = "latest.json", prefix = ""] = process.argv.slice(2);
if (!src || !out || !version || !/^latest(-beta|-candidate|-fantasy|-life-estate-farm)?\.json$/.test(manifestName) || !/^([a-z0-9-]+\/)?$/.test(prefix)) {
  console.error("Použití: make-manifest.cjs <build> <out> <verze> [latest.json | latest-beta.json | latest-candidate.json | latest-fantasy.json | latest-life-estate-farm.json]");
  process.exit(1);
}

const skip = /(_BurstDebugInformation_DoNotShip|_BackUpThisFolder_ButDontShipItWithYourGame)/;
const files = [];
(function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (skip.test(p)) continue;
    if (e.isDirectory()) walk(p);
    else files.push(p);
  }
})(src);

const exe = files.map((f) => path.relative(src, f)).find((f) => /^[^/\\]+\.exe$/i.test(f) && !/UnityCrashHandler/i.test(f));
if (!exe) throw new Error("Ve složce není .exe hry");

// Voxario sestavení poznáme podle game.vgame (launcher podle toho převezme klávesy z Unity verze)
const engine = files.some((f) => path.relative(src, f) === "game.vgame") ? "voxario" : "unity";
const manifest = { version, exe, engine, publishedAt: new Date().toISOString(), files: [] };
for (const file of files) {
  const rel = path.relative(src, file).split(path.sep).join("/");
  const data = fs.readFileSync(file);
  const url = `${prefix}${version}/${rel}`;
  const target = path.join(out, ...url.split("/"));
  fs.mkdirSync(path.dirname(target), { recursive: true });
  const parts = Math.ceil(data.length / PART) || 1;
  if (parts > 1) {
    for (let i = 0; i < parts; i += 1) fs.writeFileSync(`${target}.part${i + 1}`, data.subarray(i * PART, (i + 1) * PART));
  } else {
    fs.writeFileSync(target, data);
  }
  manifest.files.push({ path: rel, url, size: data.length, sha256: crypto.createHash("sha256").update(data).digest("hex"), ...(parts > 1 ? { parts } : {}) });
}
fs.writeFileSync(path.join(out, manifestName), JSON.stringify(manifest, null, 2));
const total = manifest.files.reduce((a, f) => a + f.size, 0);
console.log(`${manifest.files.length} souborů, ${(total / 1048576).toFixed(1)} MB, exe ${exe}`);
