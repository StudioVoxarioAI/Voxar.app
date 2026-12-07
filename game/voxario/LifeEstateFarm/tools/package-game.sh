#!/usr/bin/env bash
# Složí hru Life Estate Farm z VoxarioPlayeru a Assets projektu (jako `VoxarioEditor --build-game`, bez editoru – CI).
#   tools/package-game.sh <složka enginu s VoxarioPlayer(.exe)> <výstup> [verze]
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
engine="${1:?složka enginu}"
out="${2:?výstupní složka}"
version="${3:-dev}"
player="$(find "$engine" -maxdepth 6 -type f \( -name VoxarioPlayer.exe -o -name VoxarioPlayer \) | head -n 1)"
[ -n "$player" ] || { echo "VoxarioPlayer nebyl ve složce $engine nalezen" >&2; exit 1; }
bin="$(dirname "$player")"
case "$player" in *.exe) exe="LifeEstateFarm.exe" ;; *) exe="LifeEstateFarm" ;; esac
# assety se generují kódem (tools/*.py, tools/lef_*.sh) – když chybí, vytvořit; postavy a nářadí z Meshy jsou v repozitáři
[ -f "$here/Assets/Terrain/layout.json" ] || python3 "$here/tools/lef_terrain.py" >/dev/null
[ -f "$here/Assets/Models/farm/farmhouse.glb" ] || python3 "$here/tools/lef_farm.py" >/dev/null
for model in people/man_work people/woman_work people/man_casual people/woman_casual tools/scythe tools/pitchfork tools/wheelbarrow tools/hay_bale; do
    [ -f "$here/Assets/Models/$model.glb" ] || { echo "Chybí model: $model.glb (tools/lef_people.sh, tools/lef_props.sh)" >&2; exit 1; }
done
rm -rf "$out"
mkdir -p "$out"
cp "$player" "$out/$exe"
chmod +x "$out/$exe"
find "$bin" -maxdepth 1 -type f \( -name "*.dll" -o -name "libnvidia-ngx-dlss.so*" \) -exec cp {} "$out/" \;
[ -d "$bin/dzn" ] && cp -r "$bin/dzn" "$out/dzn"   # DirectX 12 záloha (Mesa Dozen, jen Windows)
[ -d "$bin/licenses" ] && cp -r "$bin/licenses" "$out/licenses"
[ -d "$bin/../share/voxario-studio/licenses" ] && cp -r "$bin/../share/voxario-studio/licenses" "$out/licenses"
cp -r "$here/Assets" "$out/GameData"
cat > "$out/game.vgame" <<EOV
{
  "Name": "Life Estate Farm",
  "StartupScene": "Scenes/Main.vscene",
  "Gravity": [0.0, -9.81, 0.0],
  "EnableDLSS": true,
  "Version": "$version"
}
EOV
echo "Hra složena do $out ($exe, verze $version, $(du -sh "$out" | cut -f1))"
