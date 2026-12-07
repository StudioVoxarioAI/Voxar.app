-- Nastavení: grafika (předvolby, stíny, textury, dohled, tráva, voda, mraky, ray tracing), obraz (režim okna,
-- rozlišení, VSync, limit FPS, zorné pole), upscaling (NVIDIA DLSS / DLAA, AMD FSR, vlastní měřítko), zvuk,
-- ovládání (citlivost myši, obrácená osa, klávesy) a rozhraní. Ukládá se (settings) a použije se při startu.
local M = { open = false }
local KEY = "lef.settings"
local ACCENT, TEXT, DIM, WARN = "#e9c46a", "#f1ede2", "#a9b3a3", "#ff9a80"

M.Presets = {
    { id = "low", name = "Nízké", shadows = "low", texture = 1, view = 0.6, detail = 0.3, water = 0, clouds = 0, cull = 70, rt = false },
    { id = "medium", name = "Střední", shadows = "medium", texture = 2, view = 0.85, detail = 0.6, water = 1, clouds = 1, cull = 110, rt = false },
    { id = "high", name = "Vysoké", shadows = "high", texture = 3, view = 1.0, detail = 0.85, water = 2, clouds = 2, cull = 150, rt = false },
    { id = "ultra", name = "Ultra", shadows = "ultra", texture = 3, view = 1.35, detail = 1.0, water = 3, clouds = 3, cull = 240, rt = true },
}
M.Shadows = { "off", "low", "medium", "high", "ultra" }
M.ShadowNames = { "Vypnuto", "Nízké", "Střední", "Vysoké", "Ultra" }
M.Upscalers = { "off", "dlss", "fsr", "scale" }
M.UpscalerNames = { "Vypnuto (nativní rozlišení)", "NVIDIA DLSS", "AMD FSR", "Vlastní měřítko" }
M.Profiles = { "dlaa", "quality", "balanced", "performance", "ultra_performance" }
M.ProfileNames = { "DLAA (nativní, nejostřejší)", "Kvalita", "Vyvážený", "Výkon", "Ultra výkon" }
M.Modes = { "windowed", "borderless", "fullscreen" }
M.ModeNames = { "V okně", "Okno přes celou obrazovku", "Celá obrazovka" }
M.Fps = { 0, 30, 60, 90, 120, 144, 165, 240 }

local function defaults()
    local p = M.Presets[3]
    return { preset = "high", shadows = p.shadows, texture = p.texture, view = p.view, detail = p.detail, water = p.water,
             clouds = p.clouds, cull = p.cull, rt = false, upscaler = "off", profile = "quality", scale = 1.0, fps = 0,
             vsync = true, framegen = false, mode = "borderless", res = nil, fov = 70, fov_fp = 80, master = 0.9,
             music = 0.5, effects = 0.9, sens = 1.0, invert = false, hud = 1.0, fp = false, bloom = 1.0,
             currency = "CZK", days_per_month = 3 }
end

function M.Load()
    local saved = settings and settings.get and settings.get(KEY)
    M.s = defaults()
    if type(saved) == "table" then for k, v in pairs(saved) do M.s[k] = v end end
    return M.s
end

function M.Save() if settings and settings.set then settings.set(KEY, M.s) end end

local function call(fn, ...) if fn then pcall(fn, ...) end end

function M.Apply()
    local s = M.s or M.Load()
    local g = graphics or {}
    call(g.shadows, s.shadows)
    call(g.texture_quality, s.texture)
    call(g.view_distance, s.view)
    call(g.detail_density, s.detail)
    call(g.water_quality, s.water)
    call(g.clouds, s.clouds)
    call(g.object_cull, s.cull)
    call(g.bloom, s.bloom)
    call(g.ray_tracing, s.rt)
    call(g.upscaler, s.upscaler)
    if s.upscaler == "dlss" then call(g.dlss_quality, s.profile) end
    if s.upscaler == "fsr" then
        call(g.render_scale, ({ quality = 0.77, balanced = 0.67, performance = 0.5, ultra_performance = 0.4, dlaa = 1.0 })[s.profile] or 0.77)
    elseif s.upscaler == "scale" then call(g.render_scale, s.scale)
    elseif s.upscaler == "off" then call(g.render_scale, 1.0) end
    call(g.fps_limit, s.fps)
    call(g.vsync, s.vsync)
    if not game.selftest() then
        call(g.window_mode, s.mode)
        if s.res and s.mode ~= "borderless" then call(g.resolution, s.res[1], s.res[2]) end
    end
    if audio then
        call(audio.volume, "master", s.master)
        call(audio.volume, "music", s.music)
        call(audio.volume, "effects", s.effects)
    end
    if ui.ui_scale then call(ui.ui_scale, s.hud) end
    local okI, items = pcall(require, "lef.items")
    if okI and items then items.currency = s.currency or "CZK" end
    local okS, seasons = pcall(require, "lef.seasons")
    if okS and seasons then seasons.daysPerMonth = math.floor(s.days_per_month or 3) end
    local ok, player = pcall(require, "lef.player")
    if ok and player then player.sensitivity, player.invertY = s.sens, s.invert end
end

function M.SetPreset(id)
    for _, p in ipairs(M.Presets) do
        if p.id == id then
            for _, k in ipairs({ "shadows", "texture", "view", "detail", "water", "clouds", "cull", "rt" }) do M.s[k] = p[k] end
            M.s.preset = id
        end
    end
end

local function indexOf(list, v)
    for i, x in ipairs(list) do if x == v then return i end end
    return 1
end

function M.Toggle() M.open = not M.open end

-- výkonový přehled pro záložku Výkon
local function perfLine()
    if not (graphics and graphics.info) then return "" end
    local gi = graphics.info()
    return string.format("%s · %d FPS · %s · vykreslování %d x %d", gi.gpu or "?", math.floor(gi.fps or 0), gi.upscaler or "-",
        gi.render_width or 0, gi.render_height or 0)
end

function M.Draw()
    if not M.open then return end
    local s = M.s or M.Load()
    local sw, sh = ui.screen()
    local w, h = 900, 760
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.55, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    local changed = false
    ui.window("Nastavení##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label("Nastavení", ACCENT); ui.pop_font()
        local function combo(label, key, values, names, keepPreset)
            ui.label(label, DIM)
            ui.item_width(-1)
            local i, ch = ui.combo("##" .. key, indexOf(values, s[key]), names)
            if ch then s[key] = values[i]; if not keepPreset then s.preset = "custom" end; changed = true end
        end
        local function slider(label, key, lo, hi, fmt, keepPreset)
            ui.label(label, DIM)
            ui.item_width(-1)
            local v, ch = ui.slider("##" .. key, s[key], lo, hi, fmt or "%.2f")
            if ch then s[key] = v; if not keepPreset then s.preset = "custom" end; changed = true end
        end
        local function check(label, key, keepPreset)
            local v, ch = ui.checkbox(label, s[key])
            if ch then s[key] = v; if not keepPreset then s.preset = "custom" end; changed = true end
        end
        if ui.begin_tabs("##lefopt") then
            if ui.tab("Grafika") then
                ui.label("Předvolba kvality", DIM)
                for i, p in ipairs(M.Presets) do
                    if i > 1 then ui.same_line() end
                    if ui.selectable(p.name .. "##p" .. i, s.preset == p.id) then M.SetPreset(p.id); changed = true end
                end
                ui.separator()
                combo("Kvalita stínů", "shadows", M.Shadows, M.ShadowNames)
                combo("Rozlišení textur", "texture", { 0, 1, 2, 3 }, { "512 px", "1024 px", "2048 px", "Plné" })
                slider("Dohled", "view", 0.4, 1.8)
                slider("Hustota trávy a porostu", "detail", 0.0, 1.0)
                slider("Ořez drobných předmětů", "cull", 40, 320, "%.0f m")
                combo("Kvalita vody", "water", { 0, 1, 2, 3 }, { "Nízká", "Střední", "Vysoká", "Ultra" })
                combo("Mraky", "clouds", { 0, 1, 2, 3 }, { "Vypnuto", "Nízké", "Střední", "Vysoké" })
                slider("Záře (bloom)", "bloom", 0.0, 2.0)
                local rtAvail = true
                if graphics and graphics.ray_tracing then
                    local _, avail = graphics.ray_tracing()
                    rtAvail = avail ~= false
                end
                check("Ray tracing (RTX) – stíny slunce a odrazy vody", "rt")
                if not rtAvail then ui.text_wrapped("Grafická karta nebo ovladač ray tracing nepodporuje.", WARN) end
                ui.end_tab()
            end
            if ui.tab("DLSS a výkon") then
                combo("Upscaling", "upscaler", M.Upscalers, M.UpscalerNames, true)
                if s.upscaler == "dlss" or s.upscaler == "fsr" then combo("Režim", "profile", M.Profiles, M.ProfileNames, true) end
                if s.upscaler == "scale" then slider("Měřítko vykreslování", "scale", 0.5, 1.0, "%.2f", true) end
                if s.upscaler == "dlss" and graphics and graphics.dlss then
                    local _, avail = graphics.dlss()
                    if not avail then ui.text_wrapped("DLSS na této kartě není dostupné (potřeba NVIDIA RTX a aktuální ovladač) – použije se FSR.", WARN) end
                end
                local fg, ch = ui.checkbox("Generování snímků (DLSS Frame Generation)", s.framegen)
                if ch then s.framegen = fg; changed = true end
                ui.text_wrapped("Generování snímků připravujeme v enginu (NVIDIA Streamline). Volba se uloží a zapne se, jakmile ji engine podpoří.", DIM)
                -- grafické API: Vulkan nebo DirectX 12 (Windows, přes přibalený Mesa Dozen), platí po restartu
                if graphics and graphics.api and graphics.set_api then
                    local info = graphics.api() or {}
                    ui.separator()
                    ui.label("Grafické API (teď: " .. tostring(info.active or "Vulkan") .. ")", DIM)
                    local vals = { "auto", "vulkan", "d3d12" }
                    local names = { "Automaticky (Vulkan, při potížích DirectX 12)", "Vulkan", "DirectX 12" }
                    ui.item_width(-1)
                    local ai, ach = ui.combo("##api", indexOf(vals, info.preference or "auto"), names)
                    if ach then graphics.set_api(vals[ai]); M.apiChanged = true end
                    if not info.d3d12 then ui.text_wrapped("DirectX 12 je k dispozici ve Windows verzi hry.", DIM)
                    elseif M.apiChanged then ui.text_wrapped("Změna se projeví po restartu hry.", WARN)
                    else ui.text_wrapped("DirectX 12 běží přes překladač Mesa Dozen – je pomalejší a bez ray tracingu a DLSS.", DIM) end
                end
                ui.separator()
                ui.label("Limit FPS", DIM)
                ui.item_width(-1)
                local fi, fch = ui.combo("##fps", indexOf(M.Fps, s.fps), { "Bez limitu", "30", "60", "90", "120", "144", "165", "240" })
                if fch then s.fps = M.Fps[fi]; changed = true end
                check("Vertikální synchronizace (VSync)", "vsync", true)
                ui.spacing()
                ui.label(perfLine(), DIM)
                ui.end_tab()
            end
            if ui.tab("Obraz") then
                combo("Režim okna", "mode", M.Modes, M.ModeNames, true)
                if graphics and graphics.resolutions then
                    local list = graphics.resolutions() or {}
                    local names, cur = {}, 1
                    for i, r in ipairs(list) do
                        names[i] = string.format("%d x %d", r[1] or r.w or 0, r[2] or r.h or 0)
                        if s.res and (r[1] or r.w) == s.res[1] and (r[2] or r.h) == s.res[2] then cur = i end
                    end
                    if #names > 0 then
                        ui.label("Rozlišení", DIM)
                        ui.item_width(-1)
                        local ri, rch = ui.combo("##res", cur, names)
                        if rch then local r = list[ri]; s.res = { r[1] or r.w, r[2] or r.h }; changed = true end
                    end
                end
                slider("Zorné pole – třetí osoba", "fov", 50, 100, "%.0f°", true)
                slider("Zorné pole – první osoba", "fov_fp", 60, 110, "%.0f°", true)
                check("Začínat v pohledu z první osoby", "fp", true)
                ui.end_tab()
            end
            if ui.tab("Zvuk") then
                slider("Celková hlasitost", "master", 0, 1, "%.2f", true)
                slider("Hudba", "music", 0, 1, "%.2f", true)
                slider("Efekty a okolí", "effects", 0, 1, "%.2f", true)
                ui.end_tab()
            end
            if ui.tab("Ovládání") then
                slider("Citlivost myši", "sens", 0.2, 3.0, "%.2f", true)
                check("Obrátit svislou osu myši", "invert", true)
                ui.separator()
                ui.text_wrapped(
                    "W A S D – chůze · Shift – běh · Ctrl – pomalá chůze · Mezerník – skok\n" ..
                    "Myš – rozhlížení · V – první / třetí osoba · Shift + kolečko – vzdálenost kamery\n" ..
                    "1–9 nebo kolečko – akční lišta · levé tlačítko – použít (sekat, nabírat, jíst)\n" ..
                    "E – interakce (kolečko, stodola, obchod, postel, lednice) · I / Tab – inventář\n" ..
                    "M – mapa okolí · O – nastavení · Esc – menu (uložit, hlavní menu)\n" ..
                    "Ve stroji a v autě: W/S plyn a brzda · A/D řízení · mezerník ruční brzda · E vystoupit\n" ..
                    "H zapojit vlek, přívěs nebo lano · L žací lišty · V kamera z kabiny · T odtahová služba", TEXT)
                ui.end_tab()
            end
            if ui.tab("Hra a rozhraní") then
                slider("Velikost rozhraní", "hud", 0.7, 1.6, "%.2f", true)
                combo("Měna", "currency", { "CZK", "EUR" }, { "Koruna česká (Kč)", "Euro (€)" }, true)
                ui.text_wrapped("Ceny se jen přepočítají (1 € = 25 Kč), uložené peníze zůstávají stejné.", DIM)
                ui.spacing()
                slider("Herních dní v měsíci (délka ročních období)", "days_per_month", 1, 10, "%.0f", true)
                ui.text_wrapped("Rok má 12 měsíců. Při 3 dnech je celý rok 36 herních dní (asi 29 hodin hraní).", DIM)
                ui.end_tab()
            end
            ui.end_tabs()
        end
        ui.spacing(); ui.separator()
        if ui.button("Zavřít", 180, 44) then M.open = false end
        ui.same_line()
        if ui.button("Výchozí", 180, 44) then M.s = defaults(); s = M.s; changed = true end
    end)
    if changed then M.Apply(); M.Save() end
end

return M
