#!/usr/bin/env bash
# Stroje a auta z Meshy (text-to-3D), bez značek a log: traktor, vlek na seno, žací stroj (etapa 2),
# osobní auta, pick-up, dodávka a přívěs za auto (etapa 3).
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
CAR="realistic proportions, clean body without any emblem, plain grille, plain wheel hubs, blank license plates"
want crossover && gen crossover "Modern compact five-door budget hatchback city car, 4.1 m long, tall roofline, short bonnet, black roof rails, black plastic wheel arches, horizontal grille, metallic silver-grey paint, steel wheels, $CAR" &
# hatchback tvarem podle běžné (ne Stepway) třetí generace levného evropského supermini, bez značky
want hatchback && gen hatchback "Modern European supermini five-door hatchback, 4.09 m long, 1.85 m wide, 1.50 m high, low smooth roof without roof rails, roof gently sloping down to a short rear hatch with integrated spoiler, body-colour front and rear bumpers, no plastic cladding, slim horizontal LED headlights with a Y-shaped daytime running light signature, a thin horizontal chrome-accented grille band joining the two headlights, wide trapezoid lower air intake, strong straight horizontal shoulder crease along the whole side, pronounced wheel arches, rear LED tail lights with Y-shaped graphics stretching horizontally toward the tailgate, black door mirrors, 16-inch dark grey alloy wheels, low ride height, metallic light grey-blue paint, $CAR" &
want estate && gen estate "Practical five-door estate station wagon family car, 4.6 m long, long flat roof, large rear window, dark blue paint, alloy wheels, $CAR" &
want suv && gen suv "Compact five-door SUV crossover, 4.3 m long, raised ground clearance, black plastic cladding on wheel arches and bumpers, roof rails, orange-brown metallic paint, $CAR" &
wait
want pickup && gen pickup "Double cab pickup truck, 5.3 m long, open cargo bed at rear, high ground clearance, tow ball hitch at rear bumper, white paint, off-road tyres, $CAR" &
want van && gen van "Medium panel delivery van, 5.0 m long, high roof, sliding side door, no rear side windows, white paint, steel wheels, $CAR" &
want car_trailer && gen car_trailer "Single axle small car utility box trailer, galvanised steel open box with low drop sides, A-frame drawbar with tow coupling at front, two wheels with mudguards, rear lights, full object" &
wait
ls -la "$out"
