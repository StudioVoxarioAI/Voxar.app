#!/usr/bin/env bash
# Stroje etapy 2 z Meshy (text-to-3D), bez značek a log: traktor, vlek na seno, žací stroj, lisovaný balík.
# Rozměry a natočení nastaví hra (lef/vehicles.lua – fit podle skutečné délky, osa jízdy z rozměrů modelu).
#   tools/lef_machines.sh <engine/bin> [jméno…]      (MESHY_API_KEY v prostředí)
set -euo pipefail
bin="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
out="$here/../Assets/Models/machines"
mkdir -p "$out"
STYLE="photorealistic, real materials, slightly worn and dusty, PBR, isolated vehicle, side view proportions, no base, no text, no logo, no brand markings, no decals"
gen() {
    local name="$1" desc="$2"
    [ -f "$out/$name.glb" ] && { echo "$name: už existuje"; return; }
    "$bin/VoxarioImageTo3D" - "$out/$name.glb" --backend meshy --prompt "$desc, $STYLE" --texture-prompt "$desc, photorealistic, unbranded" --polycount 30000
}
want() { for w in "${ONLY[@]}"; do [ "$w" = "$1" ] && return 0; done; return 1; }
ONLY=("$@")
[ ${#ONLY[@]} -eq 0 ] && ONLY=(tractor trailer mower)
want tractor && gen tractor "Small old two-axle farm tractor from the 1980s, 45 horsepower, faded dark green bodywork and hood, closed cab with glass windows, large rear wheels with deep agricultural tread tyres, small front wheels, exhaust pipe on hood, rear three-point hitch, full vehicle" &
want trailer && gen trailer "Two-axle farm hay trailer, flat wooden deck with low wooden side boards, red painted steel chassis, drawbar at front, four rubber tyres, full object" &
want mower && gen mower "Tractor mounted rotary disc mower attachment, orange painted steel cover over cutting discs, 2.4 m wide, three-point hitch frame, full object" &
wait
ls -la "$out"
