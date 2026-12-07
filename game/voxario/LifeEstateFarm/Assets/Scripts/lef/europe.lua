-- Evropa (etapa 10): města se skutečnou polohou, denní ceny obilí a řepky v každém městě, nákladní doprava
-- po železnici (cena za tunu a km) a vývozní zakázky. Mapa Evropy se kreslí z vlastního zjednodušeného obrysu
-- pobřeží (body délka / šířka), žádná stažená data.
local items = require("lef.items")
local M = {}
local sin, cos, rad, sqrt, floor, abs, min, max, asin = math.sin, math.cos, math.rad, math.sqrt, math.floor, math.abs, math.min,
    math.max, math.asin
local ACCENT, TEXT, DIM, GOOD = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd38a"

-- město: poloha, přístav (vývoz po moři = vyšší cena), poptávka (násobek ceny pro plodiny)
M.CITIES = {
    { id = "praha", name = "Praha", lat = 50.08, lon = 14.42 },
    { id = "brno", name = "Brno", lat = 49.19, lon = 16.61 },
    { id = "bratislava", name = "Bratislava", lat = 48.15, lon = 17.11 },
    { id = "wien", name = "Vídeň", lat = 48.21, lon = 16.37 },
    { id = "budapest", name = "Budapešť", lat = 47.50, lon = 19.04 },
    { id = "krakow", name = "Krakov", lat = 50.06, lon = 19.94 },
    { id = "warszawa", name = "Varšava", lat = 52.23, lon = 21.01 },
    { id = "gdansk", name = "Gdaňsk", lat = 54.35, lon = 18.65, port = true },
    { id = "berlin", name = "Berlín", lat = 52.52, lon = 13.40 },
    { id = "hamburg", name = "Hamburk", lat = 53.55, lon = 9.99, port = true },
    { id = "munchen", name = "Mnichov", lat = 48.14, lon = 11.58 },
    { id = "frankfurt", name = "Frankfurt", lat = 50.11, lon = 8.68 },
    { id = "koln", name = "Kolín nad Rýnem", lat = 50.94, lon = 6.96 },
    { id = "rotterdam", name = "Rotterdam", lat = 51.92, lon = 4.48, port = true },
    { id = "amsterdam", name = "Amsterdam", lat = 52.37, lon = 4.90 },
    { id = "antwerpen", name = "Antverpy", lat = 51.22, lon = 4.40, port = true },
    { id = "paris", name = "Paříž", lat = 48.86, lon = 2.35 },
    { id = "lyon", name = "Lyon", lat = 45.76, lon = 4.84 },
    { id = "milano", name = "Milán", lat = 45.46, lon = 9.19 },
    { id = "genova", name = "Janov", lat = 44.41, lon = 8.93, port = true },
    { id = "roma", name = "Řím", lat = 41.90, lon = 12.50 },
    { id = "ljubljana", name = "Lublaň", lat = 46.06, lon = 14.51 },
    { id = "zagreb", name = "Záhřeb", lat = 45.81, lon = 15.98 },
    { id = "kobenhavn", name = "Kodaň", lat = 55.68, lon = 12.57, port = true },
    { id = "london", name = "Londýn", lat = 51.51, lon = -0.13 },
    { id = "barcelona", name = "Barcelona", lat = 41.39, lon = 2.17, port = true },
    { id = "madrid", name = "Madrid", lat = 40.42, lon = -3.70 },
    { id = "constanta", name = "Konstanca", lat = 44.17, lon = 28.63, port = true },
}
M.byId = {}
for _, c in ipairs(M.CITIES) do M.byId[c.id] = c end

M.CROPS = { "wheat", "barley", "rapeseed" }
M.BASE = { wheat = 225, barley = 200, rapeseed = 470 }   -- € za tunu
M.FREIGHT_KM = 0.032                                       -- € za tunu a km
M.FREIGHT_FIX = 6.0                                        -- € za tunu (nakládka, vlečka)
M.RAIL_FACTOR = 1.25                                       -- trať je delší než vzdušná čára
M.KM_PER_DAY = 650

-- obrys pobřeží (délka, šířka) – vlastní zjednodušení
M.COAST = {
    { { -9.5, 37.0 }, { -8.9, 42.9 }, { -8.0, 43.7 }, { -1.8, 43.4 }, { -1.2, 46.2 }, { -2.5, 47.3 }, { -4.7, 48.4 }, { -1.6, 48.7 },
      { -1.4, 49.6 }, { 1.6, 50.1 }, { 2.5, 51.1 }, { 4.0, 51.9 }, { 4.7, 52.9 }, { 6.9, 53.5 }, { 8.6, 53.9 }, { 8.6, 55.4 },
      { 8.1, 56.8 }, { 10.6, 57.7 }, { 10.6, 56.2 }, { 10.0, 55.0 }, { 11.0, 54.0 }, { 14.2, 53.9 }, { 18.5, 54.8 }, { 21.1, 55.9 },
      { 21.0, 57.0 }, { 24.1, 57.5 }, { 24.4, 59.4 }, { 28.0, 59.5 }, { 30.5, 60.0 } },
    { { -5.6, 36.0 }, { -2.0, 36.8 }, { 0.2, 38.7 }, { 0.9, 40.8 }, { 3.2, 41.9 }, { 3.1, 43.1 }, { 4.8, 43.4 }, { 7.4, 43.7 },
      { 8.8, 44.4 }, { 10.5, 42.9 }, { 12.2, 41.8 }, { 14.0, 40.8 }, { 15.8, 39.9 }, { 15.7, 38.0 }, { 16.6, 38.9 }, { 17.2, 39.4 },
      { 16.6, 40.4 }, { 18.5, 40.1 }, { 18.0, 40.6 }, { 16.0, 41.4 }, { 14.0, 42.6 }, { 12.4, 44.2 }, { 12.3, 45.4 }, { 13.8, 45.6 },
      { 14.5, 45.2 }, { 15.9, 43.5 }, { 18.4, 42.5 }, { 19.5, 41.7 }, { 19.4, 40.3 }, { 21.0, 38.4 }, { 22.4, 36.5 }, { 23.2, 38.0 },
      { 22.8, 40.5 }, { 24.0, 40.9 }, { 26.0, 40.8 }, { 28.9, 41.1 }, { 28.0, 43.4 }, { 28.6, 44.3 }, { 29.6, 45.3 }, { 30.7, 46.5 } },
    { { -5.7, 50.1 }, { 1.4, 51.2 }, { 1.7, 52.7 }, { 0.1, 53.6 }, { -1.6, 55.6 }, { -2.0, 57.6 }, { -3.1, 58.6 }, { -5.0, 58.6 },
      { -6.2, 56.6 }, { -4.9, 55.0 }, { -3.0, 53.6 }, { -4.7, 53.3 }, { -4.6, 52.0 }, { -5.3, 51.7 }, { -3.0, 51.4 }, { -5.7, 50.1 } },
    { { -6.0, 52.2 }, { -6.2, 53.4 }, { -6.0, 54.6 }, { -7.6, 55.2 }, { -10.0, 54.2 }, { -10.0, 51.6 }, { -8.0, 51.7 }, { -6.0, 52.2 } },
    { { 5.0, 58.9 }, { 7.0, 58.0 }, { 8.5, 58.3 }, { 10.5, 59.2 }, { 11.9, 58.3 }, { 12.6, 56.0 }, { 12.9, 55.4 }, { 14.3, 55.5 },
      { 16.0, 56.2 }, { 16.6, 57.9 }, { 18.0, 59.3 }, { 17.2, 61.0 } },
    { { 5.0, 58.9 }, { 5.3, 60.4 }, { 5.0, 61.0 } },
    { { 8.6, 41.0 }, { 9.6, 41.4 }, { 9.4, 43.0 }, { 8.6, 42.5 }, { 8.6, 41.0 } },
    { { 8.4, 39.0 }, { 9.8, 39.2 }, { 9.7, 41.0 }, { 8.2, 40.9 }, { 8.4, 39.0 } },
    { { 12.4, 37.9 }, { 15.6, 38.3 }, { 15.1, 36.7 }, { 12.4, 37.9 } },
}

-- ------------------------------------------------------------------ vzdálenost, ceny
function M.Km(a, b)
    local R = 6371
    local dlat, dlon = rad(b.lat - a.lat), rad(b.lon - a.lon)
    local h = sin(dlat / 2) ^ 2 + cos(rad(a.lat)) * cos(rad(b.lat)) * sin(dlon / 2) ^ 2
    return 2 * R * asin(min(1, sqrt(h)))
end

function M.RailKm(home, c)
    return max(25, M.Km(home, c) * M.RAIL_FACTOR)
end

local function hash(s)
    local h = 2166136261
    for i = 1, #s do h = (h ~ s:byte(i)) * 16777619 % 4294967296 end
    return h / 4294967296
end

-- cena za tunu v městě c v daný den (deterministická: v kooperaci vidí oba hráči totéž)
function M.Price(c, crop, day, month)
    local base = M.BASE[crop]
    local f = 0.93 + 0.22 * hash(c.id .. crop)
    if c.port then f = f + 0.06 end
    local wave = 0.07 * sin(day * 0.53 + hash(c.id) * 6.28) + 0.03 * sin(day * 1.7 + hash(crop .. c.id) * 6.28)
    local season = (month == 7 or month == 8) and -0.08 or ((month == 4 or month == 5) and 0.05 or 0)
    return base * (f + wave + season)
end

-- výkupní cena sila u domova (za tunu)
function M.LocalPrice(crop, day, month)
    local base = M.BASE[crop]
    local season = (month == 7 or month == 8) and -0.07 or ((month == 4 or month == 5) and 0.04 or 0)
    return base * (0.95 + 0.04 * sin(day * 0.41) + season)
end

function M.Freight(km) return M.FREIGHT_FIX + M.FREIGHT_KM * km end

-- zakázky: tři nabídky, obměna každé 3 dny (deterministické podle dne)
function M.Offers(day, home, month)
    local period = floor((day - 1) / 3)
    local out = {}
    for i = 1, 3 do
        local r1, r2, r3 = hash("o" .. period .. "_" .. i .. "a"), hash("o" .. period .. "_" .. i .. "b"), hash("o" .. period .. "_" .. i .. "c")
        local c = M.CITIES[floor(r1 * #M.CITIES) + 1]
        if c == home then c = M.CITIES[(floor(r1 * #M.CITIES) + 5) % #M.CITIES + 1] end
        local crop = M.CROPS[floor(r2 * 3) + 1]
        local tons = ({ 8, 12, 20, 30 })[floor(r3 * 4) + 1]
        local prem = 1.08 + 0.14 * hash("p" .. period .. i)
        out[i] = { key = period .. "_" .. i, city = c.id, crop = crop, kg = tons * 1000,
                   price = floor(M.Price(c, crop, period * 3 + 1, month) * prem + 0.5), due = period * 3 + 1 + 7 }
    end
    return out
end

-- ------------------------------------------------------------------ mapa
M.VIEW = { lon0 = -11, lon1 = 31, lat0 = 35, lat1 = 61 }

function M.DrawMap(x0, y0, w, h, home, sel)
    local V = M.VIEW
    ui.rect(x0, y0, w, h, "#1c3448f2", 10)
    local function P(lon, lat)
        local u = (lon - V.lon0) / (V.lon1 - V.lon0)
        local v = (lat - V.lat0) / (V.lat1 - V.lat0)
        return x0 + u * w, y0 + (1 - v) * h
    end
    ui.clip(x0, y0, w, h)
    for _, line in ipairs(M.COAST) do
        for i = 1, #line - 1 do
            local ax, ay = P(line[i][1], line[i][2]); local bx, by = P(line[i + 1][1], line[i + 1][2])
            ui.line(ax, ay, bx, by, "#b9c7a0", 3)
        end
    end
    local hx, hy = P(home.lon, home.lat)
    for _, c in ipairs(M.CITIES) do
        local cx, cy = P(c.lon, c.lat)
        if sel and c.id == sel then ui.line(hx, hy, cx, cy, ACCENT, 2) end
        local col = c.port and "#7ec3ff" or "#f1ede2"
        if c.id == sel then col = ACCENT end
        ui.circle(cx, cy, c.id == sel and 7 or 5, col, true)
        ui.text(cx + 8, cy - 9, c.name, { size = 14, color = col, shadow = true })
    end
    ui.circle(hx, hy, 8, GOOD, true)
    ui.text(hx + 10, hy + 6, "Statek", { size = 15, color = GOOD, shadow = true })
    ui.pop_clip()
    ui.text(x0 + 12, y0 + h - 28, "Modře přístavy (vyšší výkupní cena)  ·  zeleně tvůj statek", { size = 15, color = DIM, shadow = true })
end

return M
