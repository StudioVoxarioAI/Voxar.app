-- Mléčnice a farmářský stánek (etapa 16).
--   * Mléčnice je stavba z plánů (lef/build.lua, plán "dairy"). U jejích dveří [E] se otevře zpracování mléka:
--     čtyři kádě, do každé jde jedna várka (sýr, máslo, tvaroh, kozí sýr). Várka zraje v herních hodinách,
--     hotové výrobky se vyzvednou do inventáře.
--   * Stánek „Z farmy“ stojí u příjezdové cesty u silnice. Hráč na pult vyloží vejce, mléko a výrobky z mléčnice,
--     kolemjdoucí a projíždějící od 7 do 19 h kupují (víc o víkendu a v létě, méně v dešti a v zimě) za ceny vyšší
--     než ve výkupně. Peníze se sbírají v pokladničce, vybírá se [E] u stánku.
-- Modely z tools/lef_dairy.py.
local world = require("lef.world")
local items = require("lef.items")
local inventory = require("lef.inventory")
local M = { open = false, vats = {}, stall = {}, cash = 0, sold = 0, made = 0, today = 0, ids = {}, lastHour = nil }
local floor, min, max, sin, cos, rad = math.floor, math.min, math.max, math.sin, math.cos, math.rad
local ACCENT, TEXT, DIM, GOOD, WARN = "#e9c46a", "#f1ede2", "#a9b3a3", "#9ee07a", "#ffb27a"

M.VATS = 4
M.BATCH_MAX = 60          -- l mléka na várku
-- recepty: kolik litrů na 1 kg výrobku a kolik hodin zraje
M.RECIPES = {
    { id = "butter", from = "milk", per = 20, hours = 3, name = "Máslo" },
    { id = "curd", from = "milk", per = 5, hours = 8, name = "Tvaroh" },
    { id = "cheese", from = "milk", per = 10, hours = 48, name = "Sýr" },
    { id = "goat_cheese", from = "goat_milk", per = 7, hours = 24, name = "Kozí sýr" },
}
M.recipeById = {}
for _, r in ipairs(M.RECIPES) do M.recipeById[r.id] = r end

M.STALL = { x = 6.5, z = 71, yaw = 270 }     -- u příjezdové cesty, pultem k cestě
M.STALL_GOODS = { "egg", "milk", "goat_milk", "cheese", "goat_cheese", "butter", "curd", "apple", "plum", "juice", "jam" }
M.STALL_MODEL = { egg = "eggs", milk = "milk", goat_milk = "goat_milk", cheese = "cheese", goat_cheese = "goat_cheese",
                  butter = "butter", curd = "curd", apple = "apples", plum = "plums", juice = "juice", jam = "jam" }
M.STALL_MAX = { egg = 120, milk = 60, goat_milk = 30, cheese = 30, goat_cheese = 15, butter = 20, curd = 20, apple = 200,
                plum = 40, juice = 60, jam = 40 }
M.MARKUP = 1.7            -- cena u stánku = výkup × 1,7
-- průměrný prodej za hodinu (jednotky) za běžného dne
M.DEMAND = { egg = 2.4, milk = 1.6, goat_milk = 0.5, cheese = 0.4, goat_cheese = 0.18, butter = 0.3, curd = 0.35, apple = 3.0,
             plum = 0.6, juice = 0.9, jam = 0.35 }
M.OPEN_H = { 7, 19 }

function M.getMoney() return 0 end
function M.addMoney(v) end
function M.log(text, color) end
function M.OnMade(kg) end
function M.OnSold(eur) end
function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

function M.IsOpen() return M.open end
function M.Close() M.open = false end

function M.Price(id) return (items.Defs[id].sell or 0) * M.MARKUP end

local function unitOf(id) return items.Defs[id].unit or "kg" end
local function amount(id, n)
    if unitOf(id) == "ks" then return string.format("%d ks", floor(n + 0.5)) end
    return string.format("%.1f %s", n, unitOf(id))
end

-- ------------------------------------------------------------------ mléčnice
local function build() return require("lef.build") end

function M.HasDairy() return build().Built("dairy") end

function M.FreeVat()
    for i = 1, M.VATS do if not M.vats[i] then return i end end
    return nil
end

-- založit várku; now = absolutní herní hodiny
function M.Start(recipeId, now)
    local r = M.recipeById[recipeId]
    if not r then return false end
    local i = M.FreeVat()
    if not i then M.log("Všechny kádě jsou plné – počkej, až várky dozrají.", WARN); return false end
    local l = min(M.BATCH_MAX, inventory.Count(r.from))
    if l < r.per then
        M.log(string.format("Na %s potřebuješ aspoň %d l (%s).", r.name:lower(), r.per, items.Defs[r.from].name:lower()), WARN)
        return false
    end
    l = floor(l / r.per) * r.per
    inventory.Remove(r.from, l)
    M.vats[i] = { id = r.id, kg = l / r.per, ready = now + r.hours, l = l }
    M.log(string.format("Do kádě %d jde %d l mléka – %s %.1f kg bude hotové za %d h.", i, l, r.name:lower(), l / r.per, r.hours), GOOD)
    return true
end

function M.ReadyCount(now)
    local n = 0
    for i = 1, M.VATS do local v = M.vats[i]; if v and now >= v.ready then n = n + 1 end end
    return n
end

-- vyzvednout hotové várky do inventáře
function M.Collect(now)
    local got, left = 0, false
    for i = 1, M.VATS do
        local v = M.vats[i]
        if v and now >= v.ready then
            local rest = inventory.Add(v.id, v.kg) or 0
            got = got + (v.kg - rest)
            M.made = M.made + (v.kg - rest)
            M.OnMade(v.kg - rest)
            if rest > 0.001 then v.kg = rest; left = true else M.vats[i] = nil end
        end
    end
    if got > 0 then
        M.log(string.format("Vyzvednuto %.1f kg výrobků z mléčnice.", got) .. (left and " Zbytek se nevešel do inventáře." or ""), GOOD)
    elseif left then M.log("Inventář je plný.", WARN) end
    return got
end

-- ------------------------------------------------------------------ stánek
local function stallWorld(lx, lz)
    local a = rad(M.STALL.yaw)
    return M.STALL.x + lx * cos(a) + lz * sin(a), M.STALL.z - lx * sin(a) + lz * cos(a)
end

function M.UpdateStall()
    for _, id in ipairs(M.ids) do entity.destroy(id) end
    M.ids = {}
    if not M.stallId then return end
    local gy = world.Height(M.STALL.x, M.STALL.z)
    local slot = 0
    for _, g in ipairs(M.STALL_GOODS) do
        if (M.stall[g] or 0) >= (g == "egg" and 1 or 0.25) and slot < 6 then
            local x, z = stallWorld(-1.25 + slot * 0.5, 0.05)
            M.ids[#M.ids + 1] = _G.world.spawn("Models/farm/stall_" .. M.STALL_MODEL[g] .. ".glb", x, gy + 0.9, z,
                { yaw = M.STALL.yaw, name = items.Defs[g].name })
            slot = slot + 1
        end
    end
end

function M.Build()
    M.Destroy()
    local gy = world.Height(M.STALL.x, M.STALL.z)
    M.stallId = _G.world.spawn("Models/farm/stall.glb", M.STALL.x, gy, M.STALL.z,
        { yaw = M.STALL.yaw, collider = "box", name = "Farmářský stánek" })
    if world.grass and _G.world.grass_cut then
        for _, lx in ipairs({ -3, 0, 3 }) do
            for _, lz in ipairs({ -2, 1, 4 }) do
                local x, z = stallWorld(lx, lz)
                _G.world.grass_cut(world.grass, x, z, 3.2, 0)
            end
        end
    end
    M.UpdateStall()
end

function M.Destroy()
    for _, id in ipairs(M.ids) do entity.destroy(id) end
    M.ids = {}
    if M.stallId then entity.destroy(M.stallId); M.stallId = nil end
end

function M.NearStall(px, pz, r)
    local dx, dz = px - M.STALL.x, pz - M.STALL.z
    return dx * dx + dz * dz < (r or 3.6) ^ 2
end

function M.StallStock()
    local n = 0
    for _, g in ipairs(M.STALL_GOODS) do n = n + (M.stall[g] or 0) end
    return n
end

-- vyložit zboží z inventáře na pult
function M.Put(id)
    local have = inventory.Count(id)
    local room = M.STALL_MAX[id] - (M.stall[id] or 0)
    local n = min(have, room)
    if id == "egg" then n = floor(n) end
    if n <= 0.001 then return 0 end
    inventory.Remove(id, n)
    M.stall[id] = (M.stall[id] or 0) + n
    M.UpdateStall()
    return n
end

function M.Take(id)
    local n = M.stall[id] or 0
    if n <= 0.001 then return 0 end
    local rest = inventory.Add(id, n) or 0
    M.stall[id] = rest
    M.UpdateStall()
    return n - rest
end

-- násobek poptávky podle dne a počasí
function M.DemandFactor(day, rain, season)
    local f = 1.0
    local wd = (day - 1) % 7
    if wd >= 5 then f = f * 1.6 end
    if (rain or 0) > 0.3 then f = f * 0.4 end
    if season == "Léto" then f = f * 1.3 elseif season == "Zima" then f = f * 0.7 end
    return f
end

local function rnd(n)
    local x = sin(n * 12.9898 + 78.233) * 43758.5453
    return x - floor(x)
end

-- jedna prodejní hodina; vrací tržbu
function M.SellHour(hourIndex, f)
    local pay = 0
    for k, g in ipairs(M.STALL_GOODS) do
        local have = M.stall[g] or 0
        if have > 0.001 then
            local want = M.DEMAND[g] * f * (0.4 + 1.2 * rnd(hourIndex * 7.3 + k))
            if g == "egg" then want = floor(want + 0.5) end
            local n = min(have, want)
            if n > 0 then
                M.stall[g] = have - n
                pay = pay + n * M.Price(g)
            end
        end
    end
    if pay > 0 then
        M.cash = M.cash + pay
        M.sold = M.sold + pay
        M.today = M.today + pay
        M.OnSold(pay)
        M.UpdateStall()
    end
    return pay
end

-- volá se každý snímek (jen hostitel); now = absolutní herní hodiny (den * 24 + čas)
function M.Update(now, ctx)
    local h = floor(now)
    if not M.lastHour or h < M.lastHour then M.lastHour = h; return end
    local from = max(M.lastHour + 1, h - 72)
    for k = from, h do
        local tod = k % 24
        if tod >= M.OPEN_H[1] and tod < M.OPEN_H[2] then
            M.SellHour(k, M.DemandFactor(floor(k / 24), ctx and ctx.rain, ctx and ctx.season))
        end
        if tod == M.OPEN_H[2] and M.today > 0 then
            M.log(string.format("Stánek dnes utržil %s – v pokladničce je %s.", items.Money(M.today), items.Money(M.cash)), ACCENT)
            M.today = 0
        elseif tod == M.OPEN_H[2] then M.today = 0 end
    end
    M.lastHour = h
end

function M.TakeCash()
    if M.cash < 0.01 then return 0 end
    local c = M.cash
    M.addMoney(c)
    M.cash = 0
    M.log(string.format("Z pokladničky u stánku vybráno %s.", items.Money(c)), GOOD)
    return c
end

-- [E] pěšky: stánek a dveře mléčnice
function M.Interaction(px, pz, client, now)
    if M.NearStall(px, pz) then
        if client then
            local any = false
            for _, g in ipairs(M.STALL_GOODS) do if inventory.Count(g) > 0.001 then any = true end end
            if not any then return "Farmářský stánek – nemáš u sebe nic na prodej (pokladničku spravuje hostitel)", nil end
            return "[E] Vyložit své zboží na pult stánku (tržba jde do společné pokladny)", function()
                local goods = {}
                for _, g in ipairs(M.STALL_GOODS) do
                    local n = inventory.Count(g)
                    if g == "egg" then n = floor(n) end
                    if n > 0.001 then inventory.Remove(g, n); goods[g] = n end
                end
                require("lef.coop").Act("stall", { goods = goods })
            end
        end
        return string.format("[E] Farmářský stánek – na pultu %s, v pokladničce %s", M.StallText(), items.Money(M.cash)),
            function() M.open = true; M.tab = "stall" end
    end
    if M.HasDairy() then
        local x, z = build().DoorPoint("dairy")
        if x and (px - x) ^ 2 + (pz - z) ^ 2 < 2.6 * 2.6 then
            if client then
                local milk, goat = inventory.Count("milk"), inventory.Count("goat_milk")
                if milk + goat < 0.05 then return "Mléčnice – přines mléko, zpracuje ho hostitel", nil end
                return string.format("[E] Odevzdat %.1f l mléka do mléčnice (zpracuje hostitel)", milk + goat), function()
                    if milk > 0 then inventory.Remove("milk", milk) end
                    if goat > 0 then inventory.Remove("goat_milk", goat) end
                    require("lef.coop").Act("milk", { milk = milk, goat_milk = goat })
                end
            end
            local r = M.ReadyCount(now or 0)
            return r > 0 and string.format("[E] Mléčnice – hotové várky: %d", r) or "[E] Mléčnice – zpracování mléka",
                function() M.open = true; M.tab = "dairy" end
        end
    end
    return nil
end

function M.StallText()
    local n = 0
    for _, g in ipairs(M.STALL_GOODS) do if (M.stall[g] or 0) > 0.001 then n = n + 1 end end
    if n == 0 then return "nic" end
    return n == 1 and "1 druh zboží" or string.format("%d druhy zboží", n)
end

-- ------------------------------------------------------------------ okno
function M.Draw(now)
    if not M.open then return end
    local sw, sh = ui.screen()
    local w, h = 860, 700
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Mlecnice##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label(M.tab == "dairy" and "Mléčnice" or "Farmářský stánek „Z farmy“", ACCENT); ui.pop_font()
        if M.tab == "dairy" then M.DrawDairy(now or 0) else M.DrawStall() end
        ui.spacing()
        if ui.button("Zavřít (Esc)", 200, 42) then M.open = false end
    end)
end

function M.DrawDairy(now)
    ui.text_wrapped("Mléko z inventáře zpracuješ v kádích. Každá várka zraje sama – vyzvedni ji, až bude hotová. " ..
        "Výrobky prodáš ve stánku u silnice dráž než mléko ve výkupně.", DIM)
    ui.spacing()
    ui.label(string.format("Kravské mléko: %.0f l   ·   Kozí mléko: %.0f l", inventory.Count("milk"), inventory.Count("goat_milk")), TEXT)
    ui.spacing()
    for i = 1, M.VATS do
        local v = M.vats[i]
        if not v then
            ui.label(string.format("Káď %d: prázdná", i), DIM)
        else
            local r = M.recipeById[v.id]
            local left = v.ready - now
            ui.label(string.format("Káď %d: %s %.1f kg – %s", i, r.name:lower(), v.kg,
                left <= 0 and "hotovo" or string.format("zraje ještě %d h %02d min", floor(left), floor((left % 1) * 60))),
                left <= 0 and GOOD or TEXT)
        end
    end
    ui.spacing()
    if M.ReadyCount(now) > 0 then
        if ui.button("Vyzvednout hotové výrobky", 420, 46) then M.Collect(now) end
        ui.spacing()
    end
    if M.FreeVat() then
        for _, r in ipairs(M.RECIPES) do
            local l = floor(min(M.BATCH_MAX, inventory.Count(r.from)) / r.per) * r.per
            local d = items.Defs[r.id]
            if l >= r.per then
                if ui.button(string.format("%s: %d l → %.1f kg za %d h (u stánku %s/kg)##%s", r.name, l, l / r.per, r.hours,
                    items.Money(M.Price(r.id)), r.id), 760, 44) then M.Start(r.id, now) end
            else
                ui.label(string.format("%s: potřebuješ aspoň %d l (%s), zraje %d h", r.name, r.per, items.Defs[r.from].name:lower(),
                    r.hours), DIM)
            end
        end
    else
        ui.label("Všechny kádě jsou obsazené.", DIM)
    end
end

function M.DrawStall()
    ui.text_wrapped(string.format("Kolemjdoucí nakupují od %d do %d h – víc o víkendu a v létě, v dešti málo. Ceny jsou o 70 %% " ..
        "vyšší než ve výkupně. Tržba se sbírá v pokladničce.", M.OPEN_H[1], M.OPEN_H[2]), DIM)
    ui.spacing()
    ui.label(string.format("V pokladničce: %s   ·   Celkem utrženo: %s", items.Money(M.cash), items.Money(M.sold)), TEXT)
    if M.cash >= 0.01 and ui.button("Vybrat pokladničku (" .. items.Money(M.cash) .. ")", 420, 46) then M.TakeCash() end
    ui.spacing()
    for _, g in ipairs(M.STALL_GOODS) do
        local d = items.Defs[g]
        local on, inv = M.stall[g] or 0, inventory.Count(g)
        if on > 0.001 or inv > 0.001 then
            ui.label(string.format("%s – na pultu %s, v inventáři %s, cena %s/%s", d.name, amount(g, on), amount(g, inv),
                items.Money(M.Price(g)), unitOf(g)), TEXT)
            if inv > 0.001 and on < M.STALL_MAX[g] then
                if ui.button("Vyložit na pult##p" .. g, 260, 40) then M.Put(g) end
                if on > 0.001 then ui.same_line() end
            end
            if on > 0.001 and ui.button("Vzít zpět##t" .. g, 220, 40) then M.Take(g) end
        end
    end
    if M.StallStock() < 0.001 then
        ui.spacing()
        ui.text_wrapped("Pult je prázdný. Přines vejce, mléko nebo výrobky z mléčnice.", DIM)
    end
end

-- ------------------------------------------------------------------ uložení
function M.Serialize()
    local vats = {}
    for i = 1, M.VATS do
        local v = M.vats[i]
        if v then vats[#vats + 1] = { i, v.id, floor(v.kg * 1000 + 0.5) / 1000, floor(v.ready * 100 + 0.5) / 100 } end
    end
    local st = {}
    for _, g in ipairs(M.STALL_GOODS) do if (M.stall[g] or 0) > 0.0005 then st[g] = floor(M.stall[g] * 1000 + 0.5) / 1000 end end
    return { vats = vats, stall = st, cash = floor(M.cash * 100 + 0.5) / 100, sold = floor(M.sold * 100 + 0.5) / 100,
             made = floor(M.made * 1000 + 0.5) / 1000, today = floor(M.today * 100 + 0.5) / 100 }
end

function M.Deserialize(d)
    d = type(d) == "table" and d or {}
    M.vats, M.stall = {}, {}
    for _, v in ipairs(type(d.vats) == "table" and d.vats or {}) do
        local i = tonumber(v[1])
        if i and i >= 1 and i <= M.VATS and M.recipeById[v[2]] and tonumber(v[3]) and tonumber(v[4]) then
            M.vats[i] = { id = v[2], kg = tonumber(v[3]), ready = tonumber(v[4]) }
        end
    end
    for _, g in ipairs(M.STALL_GOODS) do
        local n = type(d.stall) == "table" and tonumber(d.stall[g])
        if n and n > 0 then M.stall[g] = min(n, M.STALL_MAX[g]) end
    end
    M.cash, M.sold = max(0, tonumber(d.cash) or 0), tonumber(d.sold) or 0
    M.made, M.today = tonumber(d.made) or 0, tonumber(d.today) or 0
    M.lastHour = nil
    M.open = false
end

function M.NewGame()
    M.vats, M.stall, M.cash, M.sold, M.made, M.today, M.lastHour, M.open = {}, {}, 0, 0, 0, 0, nil, false
end

return M
