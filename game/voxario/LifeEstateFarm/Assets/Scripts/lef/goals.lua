-- Kronika statku [K]: statistiky hospodaření, úspěchy s odměnou a roční vyúčtování.
-- Dává hře cíle i po skončení příběhu. Statistiky se počítají z peněz (příjmy a výdaje), sklizně,
-- uloženého sena, ujeté vzdálenosti a stavu statku. Vše se ukládá do uložené hry.
local items = require("lef.items")

local M = { open = false, stats = {}, unlocked = {}, yearStart = nil, year = 1, summary = nil,
            toast = nil, toastT = 0, checkT = 0 }
local ACCENT, TEXT, DIM, GOOD, BAR = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd36b", "#26302a"

local STAT_KEYS = { "earned", "spent", "harvestKg", "hayKg", "km", "eggs", "manureKg", "bales", "dairyKg", "stallEur", "fruitKg", "juiceL" }

local function zero()
    local s = {}
    for _, k in ipairs(STAT_KEYS) do s[k] = 0 end
    return s
end

local function copy(t)
    local o = {}
    for k, v in pairs(t or {}) do o[k] = v end
    return o
end

function M.getMoney() return 0 end
function M.addMoney(v) end
function M.log(text, color) end

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- ------------------------------------------------------------------ úspěchy
-- c = { money, day, year, build, rail, owned (včetně začáteční parcely), animals, storyDone, s = stats }
-- prog(c) -> aktuální hodnota, need = cíl; odměna v základní měně (zobrazení přes items.Money)
local ACH = {
    { id = "roof", name = "Suchou nohou", desc = "Oprav střechu nad ložnicí",
      prog = function(c) return c.build.broken.roof_a and 0 or 1 end, need = 1, reward = 80 },
    { id = "hay1", name = "Plná stodola", desc = "Ulož do stodoly celkem 1 t sena",
      prog = function(c) return c.s.hayKg end, need = 1000, reward = 150, unit = "kg" },
    { id = "house", name = "Dům jako dřív", desc = "Měj statek opravený na 100 %",
      prog = function(c) return math.floor(c.build.Condition() * 100 + 0.5) end, need = 100, reward = 300, unit = "%" },
    { id = "build1", name = "Stavitel", desc = "Postav první stavbu z plánů",
      prog = function(c) return c.build.BuiltTotal() end, need = 1, reward = 250 },
    { id = "build3", name = "Mistr stavitel", desc = "Postav 3 stavby z plánů",
      prog = function(c) return c.build.BuiltTotal() end, need = 3, reward = 900 },
    { id = "land1", name = "Vlastní půda", desc = "Kup první pozemek navíc",
      prog = function(c) return c.owned - 1 end, need = 1, reward = 250 },
    { id = "land3", name = "Velkostatkář", desc = "Kup 3 pozemky navíc",
      prog = function(c) return c.owned - 1 end, need = 3, reward = 1200 },
    { id = "harv1", name = "První žně", desc = "Skliď 1 t úrody",
      prog = function(c) return c.s.harvestKg end, need = 1000, reward = 300, unit = "kg" },
    { id = "harv50", name = "Zlatý klas", desc = "Skliď celkem 50 t úrody",
      prog = function(c) return c.s.harvestKg end, need = 50000, reward = 2500, unit = "kg" },
    { id = "manure1", name = "Zlatá půda", desc = "Rozvez rozmetadlem 6 t hnoje",
      prog = function(c) return c.s.manureKg end, need = 6000, reward = 200, unit = "kg" },
    { id = "soil100", name = "Živá půda", desc = "Zvedni úrodnost některé parcely na 100 %",
      prog = function(c) return c.bestSoil or 0 end, need = 100, reward = 600, unit = "%" },
    { id = "bale20", name = "Balíkář", desc = "Nalisuj 20 balíků slámy",
      prog = function(c) return c.s.bales or 0 end, need = 20, reward = 300 },
    { id = "cheese25", name = "Sýrař", desc = "Vyrob v mléčnici 25 kg výrobků",
      prog = function(c) return math.floor(c.s.dairyKg or 0) end, need = 25, reward = 350, unit = "kg" },
    { id = "stall300", name = "Z farmy", desc = "Utrž ve stánku u silnice {need}",
      prog = function(c) return c.s.stallEur or 0 end, need = 300, reward = 400, money = true },
    { id = "fruit500", name = "Sadař", desc = "Očesej v sadu 500 kg ovoce",
      prog = function(c) return math.floor(c.s.fruitKg or 0) end, need = 500, reward = 400, unit = "kg" },
    { id = "juice100", name = "Moštař", desc = "Vylisuj 100 l moštu",
      prog = function(c) return math.floor(c.s.juiceL or 0) end, need = 100, reward = 350, unit = "l" },
    { id = "train1", name = "Až do Hamburku", desc = "Doruč vlakem první zásilku",
      prog = function(c) return c.rail.delivered or 0 end, need = 1, reward = 400 },
    { id = "train10", name = "Obchodník Evropy", desc = "Doruč vlakem 10 zásilek",
      prog = function(c) return c.rail.delivered or 0 end, need = 10, reward = 2500 },
    { id = "herd5", name = "Chovatel", desc = "Měj 10 zvířat",
      prog = function(c) return c.animals end, need = 10, reward = 250 },
    { id = "herd20", name = "Plný dvůr", desc = "Měj 25 zvířat",
      prog = function(c) return c.animals end, need = 25, reward = 1200 },
    { id = "km100", name = "Na cestách", desc = "Ujeď a uchoď 100 km",
      prog = function(c) return math.floor(c.s.km) end, need = 100, reward = 300, unit = "km" },
    { id = "earn50", name = "Hospodář", desc = "Vydělej celkem {need}",
      prog = function(c) return c.s.earned end, need = 50000, reward = 1000, money = true },
    { id = "earn500", name = "Boháč z Lipové", desc = "Vydělej celkem {need}",
      prog = function(c) return c.s.earned end, need = 500000, reward = 5000, money = true },
    { id = "year2", name = "Rok na statku", desc = "Vydrž na statku celý rok",
      prog = function(c) return c.year - 1 end, need = 1, reward = 1000 },
    { id = "story", name = "Hospodář roku", desc = "Dokonči příběh statku",
      prog = function(c) return c.storyDone and 1 or 0 end, need = 1, reward = 0 },
}
M.ACH = ACH

function M.NewGame()
    M.stats, M.unlocked, M.year, M.summary, M.toast = zero(), {}, 1, nil, nil
    M.yearStart = copy(M.stats)
    M.yearStart.delivered, M.yearStart.unlocked = 0, 0
    M.open, M.checkT, M.lastX, M.lastZ = false, 0, nil, nil
end

function M.Serialize()
    local u = {}
    for id in pairs(M.unlocked) do u[#u + 1] = id end
    table.sort(u)
    return { stats = copy(M.stats), unlocked = u, year = M.year, yearStart = copy(M.yearStart) }
end

function M.Deserialize(d)
    M.NewGame()
    if type(d) ~= "table" then return end
    for _, k in ipairs(STAT_KEYS) do M.stats[k] = tonumber((d.stats or {})[k]) or 0 end
    for _, id in ipairs(d.unlocked or {}) do M.unlocked[id] = true end
    M.year = tonumber(d.year) or 1
    if type(d.yearStart) == "table" then M.yearStart = copy(d.yearStart) end
end

local function unlockedCount()
    local n = 0
    for _ in pairs(M.unlocked) do n = n + 1 end
    return n
end

-- ------------------------------------------------------------------ sběr statistik
-- volá addMoney v main.lua: kladné = příjem, záporné = výdaj
function M.Money(v)
    if M.transfer then return end   -- úvěr a spoření nejsou příjem ani výdaj
    if v > 0 then M.stats.earned = M.stats.earned + v elseif v < 0 then M.stats.spent = M.stats.spent - v end
end
function M.Harvest(kg) M.stats.harvestKg = M.stats.harvestKg + (kg or 0) end
function M.Hay(kg) M.stats.hayKg = M.stats.hayKg + (kg or 0) end
function M.Bale() M.stats.bales = (M.stats.bales or 0) + 1 end
function M.Dairy(kg) M.stats.dairyKg = (M.stats.dairyKg or 0) + (kg or 0) end
function M.Fruit(kg) M.stats.fruitKg = (M.stats.fruitKg or 0) + (kg or 0) end
function M.Juice(l) M.stats.juiceL = (M.stats.juiceL or 0) + (l or 0) end
function M.Stall(eur) M.stats.stallEur = (M.stats.stallEur or 0) + (eur or 0) end
function M.Manure(kg) M.stats.manureKg = (M.stats.manureKg or 0) + (kg or 0) end

-- vzdálenost: poloha hráče nebo stroje každý snímek; skoky (teleport, autobus, načtení) se nepočítají
function M.Track(x, z)
    if M.lastX then
        local d = math.sqrt((x - M.lastX) ^ 2 + (z - M.lastZ) ^ 2)
        if d < 25 then M.stats.km = M.stats.km + d / 1000 end
    end
    M.lastX, M.lastZ = x, z
end

-- ------------------------------------------------------------------ vyhodnocení
local function check(c)
    c.s = M.stats
    for _, a in ipairs(ACH) do
        if not M.unlocked[a.id] then
            local ok, v = pcall(a.prog, c)
            if ok and v and v >= a.need then
                M.unlocked[a.id] = true
                if a.reward > 0 and M.addMoney then M.addMoney(a.reward) end
                M.toast, M.toastT = a, 7
                if M.log then
                    M.log("Úspěch: " .. a.name .. (a.reward > 0 and (" – odměna " .. items.Money(a.reward)) or ""), ACCENT)
                end
                return   -- jeden úspěch za kontrolu, ať se oznámení nepřekrývají
            end
        end
    end
end

-- roční vyúčtování: na začátku nového roku shrne uplynulý rok a začne počítat znovu
local function yearTurn(c)
    if c.year <= M.year then return end
    local y0 = M.yearStart or {}
    M.summary = {
        year = M.year,
        earned = M.stats.earned - (y0.earned or 0),
        spent = M.stats.spent - (y0.spent or 0),
        harvestKg = M.stats.harvestKg - (y0.harvestKg or 0),
        hayKg = M.stats.hayKg - (y0.hayKg or 0),
        km = M.stats.km - (y0.km or 0),
        delivered = (c.rail.delivered or 0) - (y0.delivered or 0),
        unlocked = unlockedCount() - (y0.unlocked or 0),
        money = c.money,
    }
    M.year = c.year
    M.yearStart = copy(M.stats)
    M.yearStart.delivered, M.yearStart.unlocked = c.rail.delivered or 0, unlockedCount()
end

function M.Update(dt, c)
    if M.toastT > 0 then
        M.toastT = M.toastT - dt
        if M.toastT <= 0 then M.toast = nil end
    end
    M.checkT = M.checkT - dt
    if M.checkT > 0 then return end
    M.checkT = 2
    yearTurn(c)
    check(c)
end

function M.IsOpen() return M.open or M.summary ~= nil end
function M.Close() M.open = false; M.summary = nil end
function M.Toggle() M.open = not M.open end

-- ------------------------------------------------------------------ kreslení
local function fmtNum(v)
    local s = string.format("%.0f", v)
    local r = s:reverse():gsub("(%d%d%d)", "%1 "):reverse()
    return (r:gsub("^ ", ""))
end

local function valueText(a, v)
    if a.money then return items.Money(v) end
    if a.unit == "kg" and a.need >= 1000 then return string.format("%.1f t", v / 1000) end
    if a.unit then return fmtNum(v) .. " " .. a.unit end
    return fmtNum(v)
end

local function statBox(x, y, w, label, value)
    ui.rect(x, y, w, 76, BAR, 8)
    ui.text(x + w / 2, y + 10, label, { align = "center", size = 17, color = DIM })
    ui.text(x + w / 2, y + 36, value, { align = "center", size = 24, color = TEXT })
end

local function drawBook(sw, sh, c)
    ui.fade(0.55, "#000000")
    local w, h = math.min(1180, sw - 40), math.min(680, sh - 30)
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.font("h1"); ui.text(sw / 2, y + 16, "Kronika statku", { align = "center", size = 34, color = ACCENT }); ui.pop_font()
    ui.text(sw / 2, y + 60, string.format("Rok %d na statku  ·  úspěchy %d / %d", M.year, unlockedCount(), #ACH),
        { align = "center", size = 19, color = DIM })

    local s = M.stats
    local boxes = {
        { "Vyděláno", items.Money(s.earned) }, { "Utraceno", items.Money(s.spent) },
        { "Sklizeno", string.format("%.1f t", s.harvestKg / 1000) }, { "Seno do stodoly", string.format("%.1f t", s.hayKg / 1000) },
        { "Ujeto a ušlo", string.format("%.1f km", s.km) }, { "Vlaky do Evropy", fmtNum(c.rail.delivered or 0) },
    }
    local bw = (w - 60 - 5 * 10) / 6
    for i, b in ipairs(boxes) do statBox(x + 30 + (i - 1) * (bw + 10), y + 92, bw, b[1], b[2]) end

    -- úspěchy ve dvou sloupcích
    c.s = M.stats
    local colW = (w - 70) / 2
    local rows = math.ceil(#ACH / 2)
    local rowH = math.min(50, (h - 240) / rows)
    for i, a in ipairs(ACH) do
        local col = (i - 1) // rows
        local row = (i - 1) % rows
        local ax, ay = x + 30 + col * (colW + 10), y + 186 + row * rowH
        local done = M.unlocked[a.id]
        ui.rect(ax, ay, colW, rowH - 6, done and "#24331f" or "#1a201c", 6)
        ui.rect(ax + 10, ay + (rowH - 6) / 2 - 11, 22, 22, done and GOOD or "#39423b", 11)
        ui.text(ax + 44, ay + 4, a.name, { size = 19, color = done and GOOD or TEXT })
        ui.text(ax + 44, ay + 4 + 21, (a.desc:gsub("{need}", items.Money(a.need))), { size = 15, color = DIM })
        local right = ax + colW - 14
        if done then
            ui.text(right, ay + 12, a.reward > 0 and ("+" .. items.Money(a.reward)) or "splněno", { align = "right", size = 18, color = GOOD })
        else
            local ok, v = pcall(a.prog, c)
            v = (ok and v) or 0
            local pw = 150
            ui.rect(right - pw, ay + 10, pw, 8, "#39423b", 4)
            ui.rect(right - pw, ay + 10, pw * math.max(0, math.min(1, v / a.need)), 8, ACCENT, 4)
            ui.text(right, ay + 22, valueText(a, math.min(v, a.need)) .. " / " .. valueText(a, a.need),
                { align = "right", size = 15, color = DIM })
        end
    end
    ui.text(sw / 2, y + h - 30, "K nebo Esc zavře kroniku", { align = "center", size = 18, color = DIM })
end

local function drawSummary(sw, sh)
    local r = M.summary
    ui.fade(0.55, "#000000")
    local w, h = 640, math.min(580, sh - 30)
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.font("h1"); ui.text(sw / 2, y + 22, string.format("Vyúčtování %d. roku", r.year), { align = "center", size = 34, color = ACCENT }); ui.pop_font()
    local profit = r.earned - r.spent
    local lines = {
        { "Příjmy", items.Money(r.earned) }, { "Výdaje", items.Money(r.spent) },
        { "Zisk", (profit >= 0 and "+" or "−") .. items.Money(math.abs(profit)) },
        { "Sklizeno", string.format("%.1f t", r.harvestKg / 1000) }, { "Seno do stodoly", string.format("%.1f t", r.hayKg / 1000) },
        { "Zásilky vlakem", fmtNum(r.delivered) }, { "Ujeto a ušlo", string.format("%.1f km", r.km) },
        { "Nové úspěchy", fmtNum(r.unlocked) },
    }
    local cy = y + 84
    for i, l in ipairs(lines) do
        if i % 2 == 1 then ui.rect(x + 40, cy - 4, w - 80, 36, "#1a201c", 6) end
        ui.text(x + 60, cy + 2, l[1], { size = 21, color = TEXT })
        ui.text(x + w - 60, cy + 2, l[2], { align = "right", size = 21,
            color = (l[1] == "Zisk") and (profit >= 0 and GOOD or "#e07a5f") or ACCENT })
        cy = cy + 39
    end
    local verdict = profit > 20000 and "Výborný rok – statek vzkvétá." or profit > 0 and "Statek je v zisku. Jen tak dál."
        or "Rok skončil ve ztrátě. Zkus víc polí, zvířat nebo vývoz."
    ui.text(sw / 2, cy + 10, verdict, { align = "center", size = 20, color = DIM })
    if ui.button_at(sw / 2 - 130, y + h - 76, 260, 52, "Pokračovat", { color = "#3d5a2a", hover = "#4f7436", rounding = 8, font = "h2", size = 24 }) then
        M.summary = nil
    end
end

function M.Draw(c)
    local sw, sh = ui.screen()
    if M.summary then drawSummary(sw, sh); return end
    if M.open then drawBook(sw, sh, c) end
end

-- oznámení o úspěchu nahoře (mimo okna)
function M.DrawToast()
    local a = M.toast
    if not a then return end
    local sw = ui.screen()
    local w, h = 460, 82
    local x, y = sw / 2 - w / 2, 58
    local alpha = math.min(1, M.toastT / 0.6)
    ui.rect(x, y, w, h, string.format("#0b0f0c%02x", math.floor(220 * alpha)), 10)
    ui.rect(x, y, 6, h, ACCENT, 3)
    ui.text(x + 24, y + 10, "Úspěch odemčen", { size = 18, color = ACCENT })
    ui.text(x + 24, y + 36, a.name, { size = 24, color = TEXT })
    if a.reward > 0 then ui.text(x + w - 20, y + 40, "+" .. items.Money(a.reward), { align = "right", size = 21, color = GOOD }) end
end

return M
