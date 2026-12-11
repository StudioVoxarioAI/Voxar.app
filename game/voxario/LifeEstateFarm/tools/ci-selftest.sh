#!/usr/bin/env bash
# Jeden samotest Life Estate Farm v CI (workflow life-estate-farm-game.yml, matrix – každý test na vlastním stroji).
#   ci-selftest.sh <test> <složená hra> <složka snímků> <složka logů>
# Spustí hru v režimu VOXARIO_SELFTEST_ONLY a ověří výsledky v logu. Konec s chybou = test neprošel.
set -uo pipefail

mode="$1"
game="$2"
shots="$3"
logs="$4"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$shots" "$logs"

fail() { echo "::error::$1"; [ -n "${2:-}" ] && grep "SELFTEST" "$2" || true; exit 1; }

# run <režim> <limit s> <obrazovka> [HOME]: spustí hru a uloží log do $logs/<režim>.log
run() {
    local m="$1" limit="$2" screen="$3" home="${4:-$HOME}"
    ( cd "$(dirname "$game")" && HOME="$home" VOXARIO_SELFTEST_ONLY="$m" VOXARIO_NO_AUDIO=1 timeout "$limit" \
        xvfb-run -a -s "-screen 0 ${screen}x24" "./$(basename "$game")/LifeEstateFarm" --selftest "$shots" ) > "$logs/$m.log" 2>&1
    local code=$?
    tail -n 40 "$logs/$m.log" | grep -v "^\s*$" | tail -n 15 || true
    return $code
}

noscript() { if grep -E "Script error|disabled after repeated errors" "$@"; then fail "Chyba skriptu"; fi; }
done_ok() { grep -q "SELFTEST hotovo" "$1" || fail "$2" "$1"; }
keys() {  # keys <log> <popis> <klíč>... – každý řádek „SELFTEST <klíč>: true“
    local log="$1" what="$2"; shift 2
    for k in "$@"; do grep -q "SELFTEST $k: true" "$log" || fail "$what: $k nesedí" "$log"; done
}

L="$logs/$mode.log"
case "$mode" in
game)
    run game 2400 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest nedoběhl"
    echo "Záběrů: $(ls "$shots"/*.png 2>/dev/null | wc -l)" ;;
animals)
    run animals 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest zvířat nedoběhl" ;;
village)
    run village 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest vesnice nedoběhl" ;;
farmyard)
    run farmyard 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest dvora nedoběhl"
    grep -q "pes v boudě true" "$L" || fail "Pes v noci není v boudě" "$L" ;;
town)
    run town 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest města nedoběhl"
    grep -q "SELFTEST pumpa: nádrž 70 / 70" "$L" || fail "Tankování nefunguje" "$L" ;;
fields)
    run fields 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest polí nedoběhl"
    grep -q "SELFTEST růst: .* zralé true" "$L" || fail "Obilí nedozrálo" "$L"
    grep -q "SELFTEST uložení polí: true" "$L" || fail "Uložení polí nefunguje" "$L" ;;
rail)
    run rail 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest železnice nedoběhl"
    grep -q "SELFTEST doručení: .* zakázka splněna true" "$L" || fail "Vývoz nefunguje" "$L" ;;
build)
    run build 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest staveb nedoběhl"
    grep -q "SELFTEST statek po opravě: 100 %" "$L" || fail "Opravy statku nefungují" "$L"
    grep -q "SELFTEST stavby hotové: 4" "$L" || fail "Stavby z plánů nefungují" "$L" ;;
play)
    run play 900 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest hratelnosti nedoběhl"
    grep -q "SELFTEST uložení a načtení: true" "$L" || fail "Uložení a načtení hry nesedí" "$L"
    grep -q "SELFTEST tip hlad: true" "$L" || fail "Tipy nefungují" "$L" ;;
chronicle)
    run chronicle 900 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest kroniky nedoběhl"
    keys "$L" Kronika "statistiky peněz" "úspěchy" "úspěch se neopakuje" "vzdálenost" "roční vyúčtování" "kronika po načtení" ;;
soil)
    run soil 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest půdy nedoběhl"
    keys "$L" Půda "hnojiště" "hnůj od zvířat" "nakládka hnoje" "rozmetání" "výnos podle půdy" "úrodnost po sklizni" \
        "dovoz hnoje" "hnojiště pěšky" "půda po načtení" ;;
straw)
    run straw 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest slámy nedoběhl"
    keys "$L" Sláma "řádky slámy" "lisování" "nakládka balíků" "stoh" "podestýlka" "prodej slámy" "stoh pěšky" "sláma po načtení" ;;
dairy)
    run dairy 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest mléčnice nedoběhl"
    keys "$L" Mléčnice "mléčnice postavena" "várky" "zrání a vyzvednutí" "vyloženo na pult" "prodej ve stánku" "poptávka" \
        "pokladnička" "výzvy" "mléčnice po načtení" ;;
orchard)
    run orchard 1200 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest sadu nedoběhl"
    keys "$L" Sad "sad postaven" "zrání" "stromy s plody" "česání" "lis a kotel" "vyzvednutí" "ovoce do inventáře a výkup" \
        "konec sezóny" "ovoce na pultu" "výzvy v sadu" "sad po načtení" ;;
barrow)
    run barrow 600 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest kolečka nedoběhl"
    keys "$L" Kolečko "kolečko stojí" "kolečko v rukou" ;;
houses)
    run houses 2400 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest domů nedoběhl"
    keys "$L" Domy "domy dovnitř" ;;
people)
    run people 900 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest postav nedoběhl"
    keys "$L" Postavy "postavy" ;;
face)
    run face 900 1600x900 || fail "Hra skončila s chybou" "$L"
    noscript "$L"; done_ok "$L" "Samotest mimiky nedoběhl" ;;
coop)
    # dvě instance hry na jednom stroji: hostitel a spoluhráč (každý s vlastním HOME)
    tmp="$(mktemp -d)"; mkdir -p "$tmp/h" "$tmp/c"
    run coophost 1500 1280x720 "$tmp/h" &
    host=$!
    sleep 5
    run coopjoin 1500 1280x720 "$tmp/c" || true
    wait $host || true
    H="$logs/coophost.log"; C="$logs/coopjoin.log"
    grep -h "SELFTEST coop" "$H" "$C" || true
    noscript "$H" "$C"
    grep -q "SELFTEST coop klient: hotovo" "$C" || fail "Klient kooperace nedoběhl"
    grep -q "SELFTEST coop host: spoluhráč odešel" "$H" || fail "Hostitel kooperace nedoběhl"
    grep -q "SELFTEST coop klient: zboží předáno = true" "$C" || fail "Spoluhráč nepředal zboží"
    grep -q "SELFTEST coop host: zboží od spoluhráče: true" "$H" || fail "Hostitel nepřevzal zboží od spoluhráče" ;;
upgrade)
    # uložení ze starší verze hry (LEF 0.7.0) se musí načíst bez mazání světa
    tmp="$(mktemp -d)"; mkdir -p "$tmp/.local/share/voxario-studio/GameSettings"
    cp "$here/../tests/saves/lef_0.7.0.json" "$tmp/.local/share/voxario-studio/GameSettings/GameData.json"
    run upgrade 900 1280x720 "$tmp" || true
    grep "SELFTEST" "$L" || true
    noscript "$L"; done_ok "$L" "Samotest aktualizace nedoběhl"
    keys "$L" Aktualizace "staré uložení nalezeno" "starý den a peníze" "starý inventář" "oznámení o aktualizaci" \
        "nové části ve výchozím stavu" "nový den po aktualizaci" "nový formát uložen" "po znovunačtení bez oznámení" ;;
*)
    fail "Neznámý samotest: $mode" ;;
esac
echo "Samotest $mode: prošel"
