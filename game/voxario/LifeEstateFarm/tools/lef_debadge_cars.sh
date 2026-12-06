#!/usr/bin/env bash
# Odstranění znaků výrobců a nápisů z aut vygenerovaných Meshy (licence). Spouštět jen na ČERSTVĚ vygenerovaných
# modelech (tools/lef_machines.sh) – souřadnice oblastí platí pro modely uložené v repozitáři (prosinec 2026).
# Vystouplé znaky v síti (front:flat / rear:flat) se zarovnají do hladké plochy – bez symbolu.
# Kontrola: ortografický pohled zepředu / zezadu / z boků (viz lef_debadge.py), žádné logo ani text nesmí zůstat.
set -euo pipefail
cd "$(dirname "$0")/.."
M=Assets/Models/machines
d() { python3 tools/lef_debadge.py "$@"; }
[ "${1:-}" = "" ] || [ "$1" = hatchback ] && d $M/hatchback.glb front:box 0 -0.025 0.075 0.022 "#16181a" front:box 0 -0.094 0.12 0.026 "#c2c2c0" \
    rear 0 0.0875 0.03 0.025 0.07 rear:box 0 0.031 0.105 0.028 "#c2c2c0" rear 0.29 0.0775 0.022 0.014 0.04 \
    rear 0.2125 0.085 0.045 0.014 y-0.025 rear -0.29 0.0775 0.022 0.014 -0.04
[ "${1:-}" = "" ] || [ "$1" = crossover ] && d $M/crossover.glb front 0 -0.055 0.075 0.035 0.17 rear 0 0.08 0.03 0.03 0.07 \
    front:flat 0 -0.055 0.075 0.032 0 rear:flat 0 0.08 0.028 0.028 0 front 0 -0.005 0.03 0.012 0.06
[ "${1:-}" = "" ] || [ "$1" = estate ] && d $M/estate.glb front 0 -0.02 0.06 0.036 "#0c0c0d" front 0 -0.1 0.07 0.018 0.15 rear 0 0.075 0.12 0.02 y0.032 \
    front:flat 0 -0.017 0.04 0.04 0 rear:flat 0 0.087 0.025 0.022 0
[ "${1:-}" = "" ] || [ "$1" = suv ] && d $M/suv.glb front 0 -0.025 0.032 0.032 0.075 rear 0 0.11 0.028 0.028 0.065 \
    front:flat 0 -0.012 0.2 0.028 0 rear:flat 0 0.112 0.04 0.036 0
[ "${1:-}" = "" ] || [ "$1" = pickup ] && d $M/pickup.glb front 0 0.05 0.04 0.025 0.09 front 0 -0.12 0.045 0.022 0.1 rear 0 0.105 0.065 0.03 0.15 \
    left 0.8 0.14 0.06 0.022 y-0.05 left -0.345 -0.04 0.07 0.018 y0.05 right -0.325 -0.04 0.07 0.018 y0.05 \
    right 0.2375 -0.04 0.07 0.018 y0.05 right 0.8 0.1375 0.05 0.02 y-0.05 rear:flat 0 0.105 0.05 0.022 0 \
    front:box 0 -0.052 0.15 0.042 "#d6d8d9" front 0.25 -0.094 0.03 0.026 -0.5 front 0 0.1 0.03 0.012 0.07
[ "${1:-}" = "" ] || [ "$1" = van ] && d $M/van.glb front 0 -0.1 0.045 0.042 0.1 rear 0.2 -0.045 0.03 0.02 -0.07 rear -0.175 -0.0375 0.045 0.02 0.1 front:flat 0 -0.093 0.05 0.035 0
true
