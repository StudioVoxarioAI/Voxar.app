-- Roční období (etapa 3): kalendář, slunce podle data, teplota, sníh v zimě, růst a schnutí trávy podle měsíce.
--   * herní den -> datum: `daysPerMonth` herních dní na měsíc (nastavení, výchozí 3), hra začíná 1. dubna
--   * slunce: engine počítá východ a západ z data (world.environment day_of_year, latitude ≥ 1.42) – v létě
--     vychází před pátou a zapadá po deváté, v prosinci je světlo jen od osmi do čtyř
--   * teplota: měsíční průměr pro českou nížinu + denní chod + náhodná odchylka dne, déšť ochladí
--   * srážky pod +1 °C padají jako sníh; sníh leží a taje (engine snow_cover), pod sněhem se nedá sekat
--   * tráva roste od března do října (nejvíc v květnu), seno schne podle teploty
local M = { daysPerMonth = 3, startMonth = 4 }

M.MONTHS = { "leden", "únor", "březen", "duben", "květen", "červen", "červenec", "srpen", "září", "říjen", "listopad", "prosinec" }
M.MONTHS_GEN = { "ledna", "února", "března", "dubna", "května", "června", "července", "srpna", "září", "října", "listopadu", "prosince" }
M.SEASON_OF = { "Zima", "Zima", "Jaro", "Jaro", "Jaro", "Léto", "Léto", "Léto", "Podzim", "Podzim", "Podzim", "Zima" }
-- průměrná teplota (°C), denní rozkmit, růst trávy (1 = plný), šance na srážky
local CLIMATE = {
    { t = -1.0, amp = 3.0, grow = 0.0, wet = 0.40 },  -- leden
    { t = 0.5, amp = 3.5, grow = 0.0, wet = 0.35 },
    { t = 4.5, amp = 4.5, grow = 0.25, wet = 0.35 },
    { t = 9.5, amp = 5.5, grow = 0.8, wet = 0.35 },
    { t = 14.5, amp = 6.0, grow = 1.25, wet = 0.42 },
    { t = 17.5, amp = 6.0, grow = 1.0, wet = 0.45 },
    { t = 19.5, amp = 6.5, grow = 0.7, wet = 0.42 },
    { t = 19.0, amp = 6.5, grow = 0.7, wet = 0.38 },
    { t = 14.5, amp = 5.5, grow = 0.6, wet = 0.32 },
    { t = 9.5, amp = 4.5, grow = 0.3, wet = 0.32 },
    { t = 4.5, amp = 3.0, grow = 0.05, wet = 0.38 },
    { t = 0.5, amp = 2.5, grow = 0.0, wet = 0.42 },  -- prosinec
}
M.CLIMATE = CLIMATE
local MONTH_START = { 1, 32, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335 }

-- herní den -> měsíc (1..12), den v měsíci (1..30), rok (od 1), podíl měsíce 0..1
function M.Date(day)
    local dpm = math.max(1, M.daysPerMonth)
    local idx = (day - 1) // dpm + (M.startMonth - 1)
    local month = idx % 12 + 1
    local year = idx // 12 + 1
    local within = ((day - 1) % dpm) / dpm
    local dom = math.floor(within * 30) + 1
    return month, dom, year, within
end

function M.DayOfYear(day)
    local month, dom = M.Date(day)
    return math.min(365, MONTH_START[month] + dom - 1)
end

function M.Season(day) return M.SEASON_OF[(M.Date(day))] end

function M.DateText(day)
    local month, dom, year = M.Date(day)
    return string.format("%d. %s, rok %d", dom, M.MONTHS_GEN[month], year)
end

-- klima plynule mezi měsíci (střed měsíce = tabulka)
local function climate(day)
    local month, _, _, within = M.Date(day)
    local a = CLIMATE[month]
    local nb = within < 0.5 and ((month + 10) % 12 + 1) or (month % 12 + 1)
    local b = CLIMATE[nb]
    local f = math.abs(within - 0.5)
    local out = {}
    for k, v in pairs(a) do out[k] = v + (b[k] - v) * f end
    return out
end
M.Climate = climate

-- náhodná, ale pro daný den stálá odchylka počasí (−1..1)
local function dayNoise(day)
    local x = math.sin(day * 12.9898 + 78.233) * 43758.5453
    return (x - math.floor(x)) * 2 - 1
end

-- teplota vzduchu ve °C v herní den a hodinu
function M.Temperature(day, tod, weather)
    local c = climate(day)
    local diurnal = math.cos((tod - 15) / 24 * 2 * math.pi) * c.amp
    local t = c.t + diurnal + dayNoise(day) * 3.0
    local rain = weather and (weather.rain_now or 0) or 0
    return t - rain * 2.5
end

-- růst trávy (násobek) a schnutí sena (násobek) – farm.Advance je čte
function M.GrowFactor(day, temp)
    local g = climate(day).grow
    if temp and temp < 5 then g = g * math.max(0, (temp - 1) / 4) end
    return math.max(0, g)
end

function M.DryFactor(temp)
    return math.max(0.12, math.min(1.3, (temp - 2) / 16))
end

-- nastaví slunce v enginu podle data (výška a délka dne)
function M.ApplySun(day)
    _G.world.environment({ day_of_year = M.DayOfYear(day), latitude = 49.8 })
end

-- výběr počasí na další úsek podle měsíce; vrací tabulku pro world.weather a pokrytí mraky
function M.PickWeather(day, temp)
    local c = climate(day)
    local r = math.random()
    local snow = temp < 1.0
    if r < (1 - c.wet) * 0.65 then
        return { rain = 0, snow = 0, storm = 0, wind = 0.2 }, 0.25 + math.random() * 0.2
    elseif r < 1 - c.wet then
        return { rain = 0, snow = 0, storm = 0, wind = 0.45 }, 0.75
    elseif r < 1 - c.wet * 0.15 then
        if snow then return { rain = 0, snow = 0.6 + math.random() * 0.4, storm = 0, wind = 0.35 }, 0.95 end
        return { rain = 0.7, snow = 0, storm = 0, wind = 0.45 }, 0.9
    else
        if snow then return { rain = 0, snow = 1, storm = 0, wind = 0.9 }, 1.0 end
        -- bouřky jen v teplé části roku
        if c.t > 10 then return { rain = 1, snow = 0, storm = 1, wind = 0.85 }, 1.0 end
        return { rain = 0.9, snow = 0, storm = 0, wind = 0.6 }, 1.0
    end
end

-- text do HUD: "Jaro · 11. dubna · 14 °C"
function M.HudText(day, tod, weather)
    local month, dom = M.Date(day)
    local t = M.Temperature(day, tod, weather)
    return string.format("%s · %d. %s · %.0f °C", M.SEASON_OF[month], dom, M.MONTHS_GEN[month], t)
end

return M
