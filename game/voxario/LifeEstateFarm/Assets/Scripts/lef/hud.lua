-- Rozhraní ve hře: čas a počasí, peníze, potřeby (hlad, žízeň, energie), akční lišta, nápověda k interakci,
-- oznámení, zaměřovač v první osobě a mapa okolí (M).
local items = require("lef.items")
local M = { notes = {}, mapOpen = false }
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"

function M.Init()
    ui.reference(1920, 1080)
    ui.load_font("title", "UI/fonts/Barlow-Bold.ttf", 76, 84)
    ui.load_font("h1", "UI/fonts/Barlow-Bold.ttf", 34, 40)
    ui.load_font("h2", "UI/fonts/BarlowCondensed-SemiBold.ttf", 26, 30)
    ui.load_font("body", "UI/fonts/Barlow-SemiBold.ttf", 24, 28)
    ui.load_font("small", "UI/fonts/Barlow-Regular.ttf", 18, 22)
    ui.style({ window_bg = "#0f1411f0", text = TEXT, button = "#2c3a2f", button_hover = "#3d5a2a", button_active = "#4f7436",
               frame_bg = "#1b231d", border = "#3a4a3c", title_bg = "#1d2a20", header = "#2c3a2f", tab = "#1b231d",
               tab_active = "#3d5a2a", slider = "#e9c46a", check = "#e9c46a", progress = "#e9c46a", rounding = 6,
               border_size = 0, padding = 10, font_size = 24 })
end

function M.Note(text, color)
    table.insert(M.notes, 1, { text = text, color = color or TEXT, t = game.time() })
    while #M.notes > 6 do table.remove(M.notes) end
end

local function bar(x, y, w, label, v, color)
    ui.text(x, y, label, { size = 18, color = DIM, shadow = true })
    ui.bar(x + 96, y + 3, w, 16, math.max(0, math.min(1, v / 100)), v < 20 and "#d0573f" or color, "", "#00000088")
end

function M.Clock(tod)
    local hh = math.floor(tod) % 24
    local mm = math.floor((tod - math.floor(tod)) * 60)
    return string.format("%02d:%02d", hh, mm)
end

-- s = stav hry: {money, day, tod, weather, needs, place, prompt, fp, carry, barrow}
function M.Draw(s)
    local sw, sh = ui.screen()
    -- vlevo nahoře: den, čas, počasí, místo
    ui.rect(24, 22, 480, 112, "#0b0f0cb0", 10)
    ui.font("h1")
    ui.text(42, 30, M.Clock(s.tod), { size = 40, color = TEXT })
    ui.pop_font()
    ui.text(160, 36, "Den " .. s.day .. " · " .. s.season, { size = 20, color = ACCENT })
    ui.text(160, 62, s.weatherText or "", { size = 18, color = DIM })
    ui.text(42, 96, s.place or "", { size = 18, color = DIM })
    -- vpravo nahoře: peníze
    local money = items.Money(s.money)
    ui.rect(sw - 300, 22, 276, 64, "#0b0f0cb0", 10)
    ui.font("h1"); ui.text(sw - 44, 32, money, { align = "right", size = 36, color = ACCENT }); ui.pop_font()
    -- vlevo dole: potřeby
    local n = s.needs
    local bx, by = 30, sh - 160
    ui.rect(bx - 12, by - 12, 360, 132, "#0b0f0cb0", 10)
    bar(bx, by, 230, "Hlad", n.hunger, "#c9a227")
    bar(bx, by + 28, 230, "Žízeň", n.thirst, "#3d8ad0")
    bar(bx, by + 56, 230, "Energie", n.energy, "#6fb04a")
    if n.alcohol > 0.05 then ui.text(bx, by + 86, string.format("Alkohol v krvi %.1f ‰", n.alcohol), { size = 18, color = "#ffb27a" })
    else ui.text(bx, by + 86, string.format("Nese: %.1f / 20 kg", s.carry or 0), { size = 18, color = DIM }) end
    -- kolečko
    if s.barrow then
        ui.text(sw - 44, 96, string.format("Kolečko: %.0f / 80 kg", s.barrow), { align = "right", size = 20, color = TEXT, shadow = true })
    end
    -- oznámení (nad potřebami)
    local y = sh - 210
    for _, e in ipairs(M.notes) do
        local age = game.time() - e.t
        if age < 7 then
            ui.text(30, y, e.text, { size = 20, color = e.color, shadow = true })
            y = y - 28
        end
    end
    -- interakce
    if s.prompt then
        ui.font("body")
        ui.text(sw / 2, sh - 190, s.prompt, { align = "center", size = 26, color = "#fff6dc", shadow = true })
        ui.pop_font()
    end
    if s.fp then ui.circle(sw / 2, sh / 2, 3, "#ffffffcc", true) end
end

-- mapa okolí: louky, pole, cesty, budovy, řeka (z layoutu), poloha hráče
function M.DrawMap(layout, px, pz, facing)
    local sw, sh = ui.screen()
    ui.fade(0.6, "#000000")
    local size = 900
    local x0, y0 = sw / 2 - size / 2, sh / 2 - size / 2
    local span = 2000   -- m zobrazených (statek, Lipová i město Kamenice)
    local cx = 300
    ui.rect(x0, y0, size, size, "#3f5a2fee", 10)
    local function P(x, z) return x0 + ((x - cx) / span + 0.5) * size, y0 + (z / span + 0.5) * size end
    local function rect(r, color)
        local ax, ay = P(r[1], r[2]); local bx, by = P(r[3], r[4])
        ui.rect(ax, ay, bx - ax, by - ay, color, 2)
    end
    for _, r in ipairs(layout.fields) do rect(r, "#6b5236ee") end
    -- parcely (etapa 9): vlastní zvýrazněné
    for _, p in ipairs(M.parcels and M.parcels() or {}) do
        local r = p.rect
        if p.owned then
            rect({ r[1] + 1, r[2] + 1, r[3] - 1, r[4] - 1 }, "#c9a24aee")
            local ax, ay = P((r[1] + r[3]) / 2, (r[2] + r[4]) / 2)
            ui.text(ax, ay - 9, p.name, { size = 16, color = "#1b1a12", align = "center" })
        else
            rect({ r[1] + 1, r[2] + 1, r[3] - 1, r[4] - 1 }, "#7a5e3eee")
        end
    end
    for _, m in ipairs(layout.meadows) do rect(m.rect, "#7fae4aee") end
    rect(layout.yard, "#9a927cee")
    if layout.town then rect(layout.town.rect, "#a8a092ee") end
    local function line(pts, color, w)
        for i = 1, #pts - 1 do
            local ax, ay = P(pts[i][1], pts[i][2]); local bx, by = P(pts[i + 1][1], pts[i + 1][2])
            ui.line(ax, ay, bx, by, color, w)
        end
    end
    ui.clip(x0, y0, size, size)
    line(layout.river, "#4f86b8", 9)
    line(layout.road, "#2c2c2c", 6)
    line(layout.driveway, "#b8ad94", 3)
    for _, t in ipairs(layout.tracks) do line(t, "#8c7556", 2) end
    if layout.rail then
        local R = layout.rail
        line({ { R.x0, R.z }, { R.x1, R.z } }, "#3a3a3a", 4)
        for xx = R.x0, R.x1, 40 do
            local ax, ay = P(xx, R.z)
            ui.line(ax, ay - 4, ax, ay + 4, "#3a3a3a", 2)
        end
        line({ { R.siding[1], R.siding[3] }, { R.siding[2], R.siding[3] } }, "#3a3a3a", 3)
    end
    for _, b in ipairs(layout.buildings) do
        local bx, by = P(b.x, b.z)
        ui.rect(bx - 4, by - 4, 8, 8, "#d8d0bc", 2)
        if not b.minor and b.r > 2 then ui.text(bx + 8, by - 10, b.name, { size = 15, color = TEXT, shadow = true }) end
    end
    if layout.town then
        local tx, ty = P(layout.town.center[1], layout.town.center[2])
        ui.text(tx, ty - 70, layout.town.name, { size = 26, color = "#e9c46a", shadow = true, align = "center" })
    end
    for _, m in ipairs(layout.meadows) do
        local ax, ay = P(m.rect[1], m.rect[2])
        ui.text(ax + 4, ay + 4, m.name, { size = 15, color = "#1b231d" })
    end
    local hx, hy = P(px, pz)
    ui.circle(hx, hy, 8, "#e9c46a", true)
    local a = math.rad(facing)
    ui.line(hx, hy, hx + math.sin(a) * 18, hy + math.cos(a) * 18, "#e9c46a", 3)
    ui.pop_clip()
    ui.text(x0 + 16, y0 + size - 34, "Mapa okolí statku (2 km) · M zavře", { size = 18, color = TEXT, shadow = true })
end

return M
