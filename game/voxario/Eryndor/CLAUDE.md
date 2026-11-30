# Eryndor – pokyny pro Claude Code

Správce hry: vlastník StudioVoxario. Hra běží na Voxario Studio Engine (Lua skripty v `Assets/Scripts`).

## Před každým commitem úprav hry
1. Spusť kontrolu hry z enginu (≥ 1.34):
   `VoxarioEditor --check-game game/voxario/Eryndor --prompt /tmp/eryndor-prompt.md`
   (návratový kód 1 = chyby). Kontrola najde chyby syntaxe Lua, volání neexistujících funkcí enginu
   a modulů (`hud.neco()` když ji `hud.lua` nemá), chybějící modely / textury / moduly, skripty, které nic
   nenačítá, obří textury a nepoužité soubory.
2. Každou CHYBU oprav (zadání v `/tmp/eryndor-prompt.md` obsahuje soubor, řádek, kód a návrh opravy).
   VAROVÁNÍ a TIPY posuď – pokud jsou oprávněné, oprav je, jinak je zdůvodni v popisu commitu.
3. Hotovo = kontrola bez CHYBY + samotest (`VOXARIO_SELFTEST_ONLY=game`) prošel.

CI (`.github/workflows/eryndor-game.yml`, krok „Kontrola hry“) totéž hlídá a při chybě vypíše zadání pro Clauda.

## Pravidla
- Nic nemaž bez náhrady (ani assety – soubory jen pro generátory v `tools/` zůstávají).
- Assety vznikají generátory v `tools/` – chybějící soubor vytvoř generátorem, nevymýšlej cesty.
- Komentáře česky, odsazení 4 mezery, styl okolního kódu.
