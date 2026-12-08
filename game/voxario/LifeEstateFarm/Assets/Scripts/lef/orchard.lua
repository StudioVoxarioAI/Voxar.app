-- Ovocný sad a moštárna (etapa 17).
--   * Sad je stavba z plánů (lef/build.lua, plán "orchard"): plot 30 × 22 m, 10 jabloní, 4 švestky a dřevěná
--     moštárna s lisem a kotlem. Stromy spawnuje tento modul (s plody / bez plodů podle úrody).
--   * Švestky zrají v červenci až září, jablka v srpnu až říjnu (úroda na měsíc, rozpočítaná na dny podle délky
--     měsíce v nastavení). Měsíc po sezóně ovoce ještě visí, pak co se neočeše, opadá.
--   * [E] v sadu = očesat stromy (ovoce jde do beden v moštárně, trvá to hodiny práce).
--   * [E] u moštárny: lis (jablka → mošt), kotel (švestky → povidla), ovoce do inventáře na stánek, výkup ovoce.
--   * Včelín na statku opyluje sad: o 10 % víc ovoce.
-- Modely z tools/lef_orchard.py.
local world = require("lef.world")
local items = require("lef.items")
local inventory = require("lef.inventory")
local seasons = require("lef.seasons")
local M = { open = false, fruit = { apple = 0, plum = 0 }, crate = { apple = 0, plum = 0 }, vats = {}, trees = {},
            picked = 0, juiced = 0, ver = -1, ripeShown = {} }
local floor, min, max, sin, cos, rad = math.floor, math.min, math.max, math.sin, math.cos, math.rad
local ACCENT, TEXT, DIM, GOOD, WARN = "#e9c46a", "#f1ede2", "#a9b3a3", "#9ee07a", "#ffb27a"

-- stejné jako tools/lef_orchard.py
M.TREES = {}
for _, z in ipairs({ -8.0, -3.0 }) do
    for _, x in ipairs({ -11.0, -5.5, 0.0, 5.5, 11.0 }) do M.TREES[#M.TREES + 1] = { x, z, "apple" } end
end
for _, x in ipairs({ -11.0, -5.5, 0.0, 5.5 }) do M.TREES[#M.TREES + 1] = { x, 2.0, "plum" } end
M.W, M.D = 30.0, 22.0
M.SHED_DOOR = { 10.5, 5.2 }     -- před otevřenou stranou moštárny (uvnitř sadu)

M.KINDS = {
    apple = { name = "Jablka", months = { [8] = true, [9] = true, [10] = true }, last = 10, perMonth = 20, cap = 60, item = "apple",
              perItem = 0.2, sell = 0.22 },
    plum = { name = "Švestky", months = { [7] = true, [8] = true, [9] = true }, last = 9, perMonth = 13, cap = 40, item = "plum",
             perItem = 1.0, sell = 0.32 },
}
M.CRATE_MAX = 1200
M.PICK_PER_H = 90          -- kg očesaného ovoce za hodinu práce
M.RECIPES = {
    { id = "juice", from = "apple", per = 1.6, hours = 2, max = 160, name = "Mošt", tool = "Lis", unit = "l" },
    { id = "jam", from = "plum", per = 2.5, hours = 6, max = 100, name = "Povidla", tool = "Kotel", unit = "ks" },
}

function M.getMoney() return 0 end
function M.addMoney(v) end
function M.log(text, color) end
function M.OnPick(kg) end
function M.OnPress(n, id) end
function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end
function M.IsOpen() return M.open end
function M.Close() M.open = false end

local function build() return require("lef.build") end

function M.Site()
    for _, s in ipairs(build().sites or {}) do if s.kind == "orchard" and s.stage > 3 then return s end end
    return nil
end

function M.HasOrchard() return M.Site() ~= nil end

local function toWorld(s, lx, lz)
    local a = rad(s.yaw)
    return s.x + lx * cos(a) + lz * sin(a), s.z - lx * sin(a) + lz * cos(a)
end

local function toLocal(s, x, z)
    local a = rad(s.yaw)
    local dx, dz = x - s.x, z - s.z
    return dx * cos(a) - dz * sin(a), dx * sin(a) + dz * cos(a)
end
function M.ToWorld(s, lx, lz) return toWorld(s, lx, lz) end
function M.ToLocal(s, x, z) return toLocal(s, x, z) end

function M.TreeCount(kind)
    local n = 0
    for _, t in ipairs(M.TREES) do if t[3] == kind then n = n + 1 end end
    return n
end

function M.Capacity(kind) return M.KINDS[kind].cap * M.TreeCount(kind) end

local function ripe(kind) return M.fruit[kind] >= M.Capacity(kind) * 0.25 end

-- ------------------------------------------------------------------ stromy
function M.Destroy()
    for _, id in ipairs(M.trees) do entity.destroy(id) end
    M.trees = {}
    M.ripeShown = {}
end

function M.Build()
    M.Destroy()
    local s = M.Site()
    M.ver = build().version
    if not s then return end
    M.ripeShown = { apple = ripe("apple"), plum = ripe("plum") }
    for i, t in ipairs(M.TREES) do
        local x, z = toWorld(s, t[1], t[2])
        local model = "Models/nature/fruit_" .. t[3] .. (M.ripeShown[t[3]] and "_ripe" or "") .. ".glb"
        M.trees[#M.trees + 1] = _G.world.spawn(model, x, world.Height(x, z) - 0.05, z,
            { yaw = (i * 67) % 360, name = t[3] == "apple" and "Jabloň" or "Švestka" })
    end
end

-- volá se každý snímek: přestavba stromů po změně staveb nebo zralosti
function M.Update()
    if build().version ~= M.ver or (M.HasOrchard() and (ripe("apple") ~= M.ripeShown.apple or ripe("plum") ~= M.ripeShown.plum)) then
        M.Build()
    end
end

-- ------------------------------------------------------------------ den
function M.NewDay(day)
    if not M.HasOrchard() then return end
    local month = (seasons.Date(day))
    local bees = build().Built("beehouse") and 1.1 or 1.0
    for kind, k in pairs(M.KINDS) do
        if k.months[month] then
            local dpm = math.max(1, seasons.daysPerMonth or 3)
            M.fruit[kind] = min(M.Capacity(kind), M.fruit[kind] + k.perMonth / dpm * M.TreeCount(kind) * bees)
        elseif month ~= k.last + 1 and M.fruit[kind] > 0 then
            M.log(string.format("%s v sadu přezrály a opadaly (%.0f kg). Příště je očesej včas [E].", k.name, M.fruit[kind]), WARN)
            M.fruit[kind] = 0
        end
    end
end

-- ------------------------------------------------------------------ práce v sadu
function M.InOrchard(px, pz)
    local s = M.Site()
    if not s then return false end
    local lx, lz = toLocal(s, px, pz)
    return math.abs(lx) < M.W / 2 + 0.5 and math.abs(lz) < M.D / 2 + 0.5
end

function M.NearShed(px, pz)
    local s = M.Site()
    if not s then return false end
    local x, z = toWorld(s, M.SHED_DOOR[1], M.SHED_DOOR[2])
    return (px - x) ^ 2 + (pz - z) ^ 2 < 2.8 * 2.8
end

-- očesat všechno zralé ovoce do beden; vrací kg
function M.Pick()
    local total = M.fruit.apple + M.fruit.plum
    local room = M.CRATE_MAX - M.crate.apple - M.crate.plum
    if total < 1 then M.log("Na stromech teď nic není.", DIM); return 0 end
    if room < 1 then M.log("Bedny v moštárně jsou plné – zpracuj nebo prodej ovoce.", WARN); return 0 end
    local take = min(total, room)
    local hours = take / M.PICK_PER_H
    if M.workFn and not M.workFn(hours, "Češeš ovoce do beden…") then return 0 end
    local got = 0
    for _, kind in ipairs({ "plum", "apple" }) do
        local n = min(M.fruit[kind], take - got)
        M.fruit[kind] = M.fruit[kind] - n
        M.crate[kind] = M.crate[kind] + n
        got = got + n
    end
    M.picked = M.picked + got
    M.OnPick(got)
    M.log(string.format("Očesáno %.0f kg ovoce do beden v moštárně (jablka %.0f kg, švestky %.0f kg).", got, M.crate.apple,
        M.crate.plum), GOOD)
    return got
end

-- ------------------------------------------------------------------ moštárna
function M.Start(recipeId, now)
    local r
    for _, x in ipairs(M.RECIPES) do if x.id == recipeId then r = x end end
    if not r then return false end
    if M.vats[r.id] then M.log(r.tool .. " je obsazený – počkej, až bude várka hotová.", WARN); return false end
    local kg = min(r.max, M.crate[r.from])
    local n = floor(kg / r.per + 1e-6)
    if n < 1 then M.log(string.format("V bednách není dost ovoce (%s).", M.KINDS[r.from].name:lower()), WARN); return false end
    M.crate[r.from] = M.crate[r.from] - n * r.per
    M.vats[r.id] = { n = n, ready = now + r.hours }
    M.log(string.format("%s: %.0f kg ovoce – %s %d %s bude hotové za %d h.", r.tool, n * r.per, r.name:lower(), n, r.unit, r.hours), GOOD)
    return true
end

function M.ReadyCount(now)
    local c = 0
    for _, v in pairs(M.vats) do if now >= v.ready then c = c + 1 end end
    return c
end

function M.Collect(now)
    local got = 0
    for id, v in pairs(M.vats) do
        if now >= v.ready then
            local rest = inventory.Add(id, v.n) or 0
            local n = v.n - rest
            got = got + n
            if n > 0 then M.juiced = M.juiced + (id == "juice" and n or 0); M.OnPress(n, id) end
            if rest > 0 then v.n = rest else M.vats[id] = nil end
        end
    end
    if got > 0 then M.log(string.format("Z moštárny vyzvednuto %d ks / l výrobků.", floor(got + 0.5)), GOOD) end
    return got
end

-- vzít ovoce z beden do inventáře (na stánek)
function M.TakeFruit(kind, kg)
    local k = M.KINDS[kind]
    kg = min(kg, M.crate[kind])
    local n = floor(kg / k.perItem + 1e-6)
    if n < 1 then return 0 end
    local rest = inventory.Add(k.item, n) or 0
    local put = n - rest
    M.crate[kind] = M.crate[kind] - put * k.perItem
    return put
end

function M.SellFruit(kind)
    local k = M.KINDS[kind]
    local kg = M.crate[kind]
    if kg < 1 then return 0 end
    local pay = kg * k.sell
    M.crate[kind] = 0
    M.addMoney(pay)
    M.log(string.format("Výkupce odvezl %.0f kg (%s) za %s.", kg, k.name:lower(), items.Money(pay)), ACCENT)
    return pay
end

-- ------------------------------------------------------------------ interakce pěšky
function M.Interaction(px, pz, client, now)
    if not M.HasOrchard() then return nil end
    if M.NearShed(px, pz) then
        if client then return "Moštárna (spravuje hostitel)", nil end
        local r = M.ReadyCount(now or 0)
        return string.format("[E] Moštárna – v bednách %.0f kg ovoce%s", M.crate.apple + M.crate.plum,
            r > 0 and string.format(", hotové várky: %d", r) or ""), function() M.open = true end
    end
    if M.InOrchard(px, pz) then
        local total = M.fruit.apple + M.fruit.plum
        if client then
            local month = (seasons.Date(require("lef.crops").day or 1))
            if month < 7 or month > 10 then return "Ovocný sad – teď není sezóna (švestky od července, jablka od srpna)", nil end
            return "[E] Pomoct očesat sad – ovoce půjde do beden v moštárně", function() require("lef.coop").Act("pick") end
        end
        if total >= 1 then
            return string.format("[E] Očesat sad – %.0f kg ovoce (asi %.1f h práce)", total,
                min(total, M.CRATE_MAX - M.crate.apple - M.crate.plum) / M.PICK_PER_H), M.Pick
        end
        local month = (seasons.Date(require("lef.crops").day or 1))
        return month < 7 and "Ovocný sad – švestky zrají od července, jablka od srpna" or
            (month > 10 and "Ovocný sad – sezóna skončila, na jaře stromy znovu nasadí" or "Ovocný sad – ovoce dozrává"), nil
    end
    return nil
end

-- ------------------------------------------------------------------ okno moštárny
function M.Draw(now)
    if not M.open then return end
    now = now or 0
    local sw, sh = ui.screen()
    local w, h = 860, 700
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Mostarna##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label("Moštárna v sadu", ACCENT); ui.pop_font()
        ui.text_wrapped("Z beden lisuješ mošt a vaříš povidla. Ovoce i výrobky prodáš ve stánku u silnice, přebytek odveze výkupce.", DIM)
        ui.spacing()
        ui.label(string.format("Bedny: jablka %.0f kg, švestky %.0f kg (místo pro %d kg)", M.crate.apple, M.crate.plum, M.CRATE_MAX), TEXT)
        ui.label(string.format("Na stromech: jablka %.0f kg, švestky %.0f kg", M.fruit.apple, M.fruit.plum), DIM)
        ui.spacing()
        for _, r in ipairs(M.RECIPES) do
            local v = M.vats[r.id]
            if v then
                local left = v.ready - now
                ui.label(string.format("%s: %s %d %s – %s", r.tool, r.name:lower(), v.n, r.unit,
                    left <= 0 and "hotovo" or string.format("ještě %d h %02d min", floor(left), floor((left % 1) * 60))), left <= 0 and GOOD or TEXT)
            else
                local n = floor(min(r.max, M.crate[r.from]) / r.per + 1e-6)
                if n >= 1 then
                    if ui.button(string.format("%s: %.0f kg → %s %d %s za %d h##%s", r.tool, n * r.per, r.name:lower(), n, r.unit, r.hours, r.id),
                        760, 44) then M.Start(r.id, now) end
                else
                    ui.label(string.format("%s: potřebuješ aspoň %.1f kg (%s)", r.tool, r.per, M.KINDS[r.from].name:lower()), DIM)
                end
            end
        end
        if M.ReadyCount(now) > 0 then
            ui.spacing()
            if ui.button("Vyzvednout hotové výrobky", 420, 46) then M.Collect(now) end
        end
        ui.spacing()
        for _, kind in ipairs({ "apple", "plum" }) do
            local k = M.KINDS[kind]
            if M.crate[kind] >= 1 then
                if ui.button(string.format("Vzít %s do inventáře (na stánek)##t%s", k.name:lower(), kind), 420, 40) then
                    M.TakeFruit(kind, kind == "apple" and 8 or 20)
                end
                ui.same_line()
                if ui.button(string.format("Prodat výkupci (%s)##s%s", items.Money(M.crate[kind] * k.sell), kind), 320, 40) then
                    M.SellFruit(kind)
                end
            end
        end
        ui.spacing()
        if ui.button("Zavřít (Esc)", 200, 42) then M.open = false end
    end)
end

-- ------------------------------------------------------------------ uložení
local function r2(v) return floor(v * 100 + 0.5) / 100 end

function M.Serialize()
    local vats = {}
    for id, v in pairs(M.vats) do vats[id] = { v.n, r2(v.ready) } end
    return { fruit = { r2(M.fruit.apple), r2(M.fruit.plum) }, crate = { r2(M.crate.apple), r2(M.crate.plum) }, vats = vats,
             picked = r2(M.picked), juiced = M.juiced }
end

function M.Deserialize(d)
    d = type(d) == "table" and d or {}
    local f, c = type(d.fruit) == "table" and d.fruit or {}, type(d.crate) == "table" and d.crate or {}
    M.fruit = { apple = max(0, tonumber(f[1]) or 0), plum = max(0, tonumber(f[2]) or 0) }
    M.crate = { apple = max(0, tonumber(c[1]) or 0), plum = max(0, tonumber(c[2]) or 0) }
    M.vats = {}
    for _, r in ipairs(M.RECIPES) do
        local v = type(d.vats) == "table" and d.vats[r.id]
        if type(v) == "table" and tonumber(v[1]) and tonumber(v[2]) then M.vats[r.id] = { n = tonumber(v[1]), ready = tonumber(v[2]) } end
    end
    M.picked, M.juiced = tonumber(d.picked) or 0, tonumber(d.juiced) or 0
    M.open, M.ver = false, -1
end

function M.NewGame()
    M.fruit, M.crate, M.vats, M.picked, M.juiced, M.open, M.ver = { apple = 0, plum = 0 }, { apple = 0, plum = 0 }, {}, 0, 0, false, -1
end

return M
