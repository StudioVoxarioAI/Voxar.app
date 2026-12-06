#!/usr/bin/env bash
# Fotorealistické předměty farmy z Meshy (text-to-3D): nářadí, seno. Rozměry nastaví hra (fit = skutečná výška v m).
#   tools/lef_props.sh <engine/bin> [jméno…]      (MESHY_API_KEY v prostředí)
set -euo pipefail
bin="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
out="$here/../Assets/Models/tools"
mkdir -p "$out"
STYLE="photorealistic product scan, real materials, worn and used, PBR, isolated object, no base, no text, no logo"
gen() {
    local name="$1" desc="$2"
    [ -f "$out/$name.glb" ] && { echo "$name: už existuje"; return; }
    "$bin/VoxarioImageTo3D" - "$out/$name.glb" --backend meshy --prompt "$desc, $STYLE" --texture-prompt "$desc, photorealistic" --polycount 20000
}
want() { for w in "${ONLY[@]}"; do [ "$w" = "$1" ] && return 0; done; return 1; }
ONLY=("$@")
[ ${#ONLY[@]} -eq 0 ] && ONLY=(scythe pitchfork wheelbarrow hay_bale)
want scythe && gen scythe "Traditional European hand scythe for mowing grass, long curved wooden snath with two wooden handles, long thin curved steel blade, full object" &
want pitchfork && gen pitchfork "Farm hay pitchfork, long straight wooden handle, steel head with three long thin curved tines, full object" &
want wheelbarrow && gen wheelbarrow "Old farm wheelbarrow, galvanized steel tray, red painted steel frame, single front wheel with black rubber tyre, two wooden handles, full object" &
want hay_bale && gen hay_bale "Small rectangular hay bale tied with two orange twines, dry golden yellow hay with loose straws" &
wait
ls -la "$out"
