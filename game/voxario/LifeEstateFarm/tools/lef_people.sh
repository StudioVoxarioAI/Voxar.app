#!/usr/bin/env bash
# Fotorealistické postavy Life Estate Farm (muž, žena, oblečení) – Meshy text-to-3D, kostra a animace enginu.
#   tools/lef_people.sh <engine/bin> [jméno…]      (MESHY_API_KEY v prostředí; VOXARIO_MOTION_DIR = tools/motion enginu)
# Kostra se napasuje podle realistické postavy Eryndoru (MakeHuman, CC0) – stejné jméno kostí, všechny klipy enginu.
set -euo pipefail
bin="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
out="$here/../Assets/Models/people"
rig="$here/../../Eryndor/Assets/Models/humans"
mkdir -p "$out"
STYLE="photorealistic, realistic human proportions, realistic skin pores and fabric, PBR, neutral studio light, full body, standing in A-pose, arms slightly away from body, no weapon, no fantasy elements"
TEX="photorealistic scanned human, natural skin tones, real fabric textures, no painted look, no outlines"
gen() {   # gen <jméno> <kostra> <styl pohybu> <popis>
    local name="$1" rigm="$2" motion="$3" desc="$4"
    [ -f "$out/$name.glb" ] && { echo "$name: už existuje"; return; }
    "$bin/VoxarioImageTo3D" - "$out/$name.glb" --backend meshy --pose a-pose --rig-model "$rig/$rigm.glb" --fit 1 \
        --motion "$motion" --prompt "$desc, $STYLE" --texture-prompt "$TEX, $desc"
}
want() { [ $# -eq 0 ] && return 0; for w in "${ONLY[@]}"; do [ "$w" = "$1" ] && return 0; done; return 1; }
ONLY=("$@")
all() {
    want man_work && gen man_work syl_knight_m clovek "Modern European farmer man about 35 years old, short dark brown hair, light stubble, red and dark green plaid flannel shirt with rolled sleeves, worn blue denim jeans, brown leather belt, brown leather work boots" &
    want woman_work && gen woman_work syl_mage_f elf "Modern European farmer woman about 30 years old, long light brown hair in a ponytail, light blue denim shirt with rolled sleeves, dark green work trousers, brown leather work boots" &
    want man_casual && gen man_casual syl_knight_m clovek "Modern European man about 30 years old, short blond hair, clean shaven, plain grey hooded sweatshirt, dark blue jeans, white sneakers" &
    want woman_casual && gen woman_casual syl_mage_f elf "Modern European woman about 28 years old, shoulder length dark hair, cream knitted sweater, black slim jeans, white sneakers" &
    wait
}
if [ ${#ONLY[@]} -eq 0 ]; then ONLY=(man_work woman_work man_casual woman_casual); fi
all
ls -la "$out"
