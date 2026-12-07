-- Okresní město Kamenice (etapa 8): náměstí s kašnou a kostelem, měšťanské domy s obchody, trh s denními cenami,
-- kavárna, čerpací stanice u Lipové (nafta pro stroje a auta) a autobus Lipová – Kamenice podle jízdního řádu.
-- Vše, co se hýbe (autobus, chodci), plyne z denní doby, takže to v kooperaci vidí oba hráči stejně bez synchronizace.
local world = require("lef.world")
local items = require("lef.items")
local inventory = require("lef.inventory")
local needs = require("lef.needs")
local player = require("lef.player")
local M = { lights = {}, people = {}, marketOpen = false, cafeOpen = false, stalls = {} }
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"
local sin, cos, sqrt, floor, abs, min, max = math.sin, math.cos, math.sqrt, math.floor, math.abs, math.min, math.max

M.NAME = "Kamenice"
M.FUEL_PRICE = 1.55          -- €/l nafty
M.RESCUE_LITRES, M.RESCUE_PRICE = 20, 45
M.TICKET = 1.5
M.MARKET_HOURS = { 7, 15 }
M.MARKET_GOODS = { "egg", "milk", "goat_milk", "wool" }
M.CAFE = { "espresso", "cappuccino", "vetrnik", "kolac", "tap_lemonade" }

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

local L = world.Layout
local function B(id) return world.buildings and world.buildings[id] end

-- ------------------------------------------------------------------ stavba: kašna, stánky, lampy, chodci
local STALLS = { { 852, 122 }, { 860, 122 }, { 868, 122 }, { 892, 122 }, { 900, 122 }, { 908, 122 } }
local MODELS = { "Models/people/man_casual.glb", "Models/people/woman_casual.glb", "Models/people/man_work.glb",
                 "Models/people/woman_work.glb" }

function M.Build()
    M.Destroy()
    if not B("namesti") then return end
    local W = _G.world
    local sq = B("namesti")
    -- dlažba nad nejvyšším bodem terénu pod náměstím (jemné zvlnění terénu by jinak prosvítalo)
    local top = sq.y
    for x = 841, 919, 3 do
        for z = 63, 137, 3 do top = max(top, world.Height(x, z)) end
    end
    M.top = top + 0.04
    entity.set_position(sq.id, sq.x, M.top - 0.06, sq.z)
    M.fountain = W.spawn("Models/town/fountain.glb", 880, M.top, 100, { collider = "mesh", name = "Kašna" })
    for _, p in ipairs(STALLS) do
        M.stalls[#M.stalls + 1] = W.spawn("Models/town/market_stall.glb", p[1], M.top, p[2],
            { yaw = 180, collider = "mesh", name = "Stánek na trhu" })
    end
    -- lampy po obvodu náměstí a podél silnice ve městě; svítí jen každá druhá (úspora světel)
    local lamps, n = {}, 0
    local function lamp(x, z, yaw, lit)
        local y = world.Height(x, z)
        if x > 840 and x < 920 and z > 62 and z < 138 then y = M.top end
        lamps[#lamps + 1] = { x, y, z, yaw, 1 }
        if lit then
            local a = math.rad(yaw)
            M.lights[#M.lights + 1] = W.spawn("light", x + sin(a) * 0.75, y + 4.5, z + cos(a) * 0.75,
                { light = { color = { 1.0, 0.8, 0.55 }, intensity = 14, range = 15, night_only = true } })
        end
    end
    for i = 0, 5 do
        local t = 844 + i * 14.4
        lamp(t, 65, 0, i % 2 == 0); lamp(t, 135, 180, i % 2 == 1)
    end
    for i = 1, 4 do
        local t = 62 + i * 14.6
        lamp(843, t, 90, i % 2 == 0); lamp(917, t, 270, i % 2 == 1)
    end
    for _, x in ipairs({ 790, 815, 950, 975 }) do
        local z = 40 + (x - 700) * 0.04
        lamp(x, z + 6.5, 180, true)
    end
    M.lampInst = W.instances("Models/town/street_lamp.glb", lamps, { distance = 500, collider = "capsule", radius = 0.12, height = 5 })
    -- světlo v kavárně, v kostele a na pumpě
    for _, q in ipairs({ { "pumpa", 0, 5, 5.0, 18 }, { "pumpa", 0, -7, 3.2, 8 }, { "kostel", 0, 0, 8.0, 14 } }) do
        local x, z, b = world.ToWorld(q[1], q[2], q[3])
        if b then
            M.lights[#M.lights + 1] = W.spawn("light", x, b.y + q[4], z,
                { light = { color = { 1.0, 0.88, 0.7 }, intensity = 12, range = q[5], night_only = true } })
        end
    end
    for _, def in ipairs(L.buildings) do
        if def.model:find("townhouse") and not def.name:find("č. p.") then
            local x, z, b = world.ToWorld(def.id, 0, 2.5)
            M.lights[#M.lights + 1] = W.spawn("light", x, b.y + 3.6, z,
                { light = { color = { 1.0, 0.84, 0.62 }, intensity = 7, range = 6, night_only = true } })
        end
    end
    -- autobus (kulisa jezdící podle jízdního řádu)
    M.BuildRoute()
    M.bus = W.spawn("Models/town/bus.glb", M.route[1][1], world.Height(M.route[1][1], M.route[1][2]), M.route[1][2],
        { collider = "box", name = "Autobus Lipová – Kamenice" })
    -- chodci na náměstí
    for i = 1, 8 do
        local id = W.spawn(MODELS[(i - 1) % #MODELS + 1], 880, sq.y, 80, { fit = 1.62 + (i % 3) * 0.08, name = "Obyvatel Kamenice" })
        M.people[#M.people + 1] = { id = id, off = i * 39.0, speed = 1.05 + (i % 4) * 0.12, dir = i % 2 == 0 and 1 or -1 }
    end
end

function M.Destroy()
    for _, id in ipairs(M.lights) do entity.destroy(id) end
    for _, id in ipairs(M.stalls) do entity.destroy(id) end
    for _, p in ipairs(M.people) do entity.destroy(p.id) end
    if M.fountain then entity.destroy(M.fountain) end
    if M.bus then entity.destroy(M.bus) end
    if M.lampInst and _G.world.destroy_instances then _G.world.destroy_instances(M.lampInst) end
    M.lights, M.stalls, M.people, M.fountain, M.bus, M.lampInst = {}, {}, {}, nil, nil, nil
end

-- ------------------------------------------------------------------ autobus: trasa po silnici, jízdní řád
local function roadZ(x)
    local r = L.road
    for i = 1, #r - 1 do
        local a, b = r[i], r[i + 1]
        if x >= a[1] and x <= b[1] then return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1]) end
    end
    return r[#r][2]
end

function M.BuildRoute()
    local ax, az = world.ToWorld("zastavka_lipova", 0, 4.2)
    local bx, bz = world.ToWorld("zastavka_mesto", 0, 4.6)
    local pts = { { ax, az } }
    for x = ax + 30, bx - 30, 20 do pts[#pts + 1] = { x, roadZ(x) } end
    pts[#pts + 1] = { bx, bz }
    local len, acc = 0, { 0 }
    for i = 2, #pts do
        len = len + sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2)
        acc[i] = len
    end
    M.route, M.routeAcc, M.routeLen = pts, acc, len
end

-- poloha na trase (0..1) a směr; posun do pravého pruhu podle směru jízdy
local function routeAt(f, dirSign)
    local s = f * M.routeLen
    local pts, acc = M.route, M.routeAcc
    for i = 2, #pts do
        if s <= acc[i] or i == #pts then
            local seg = max(acc[i] - acc[i - 1], 1e-3)
            local t = min(1, max(0, (s - acc[i - 1]) / seg))
            local x = pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * t
            local z = pts[i - 1][2] + (pts[i][2] - pts[i - 1][2]) * t
            local dx, dz = pts[i][1] - pts[i - 1][1], pts[i][2] - pts[i - 1][2]
            local d = sqrt(dx * dx + dz * dz)
            dx, dz = dx / d * dirSign, dz / d * dirSign
            local lane = (i > 2 and i < #pts) and 1.7 or 0
            return x - dz * lane, z + dx * lane, math.deg(math.atan(dx, dz))
        end
    end
end

-- jízdní řád: z Lipové v celou hodinu, z Kamenice v půl, jízda 25 min (6:00–21:30)
M.FIRST, M.LAST, M.TRIP = 6, 21, 25 / 60
function M.BusState(tod)
    local h = floor(tod)
    local m = tod - h
    if h < M.FIRST or h > M.LAST then return "parked", 0, 1 end
    if m < M.TRIP then return "east", m / M.TRIP, 1 end
    if m < 0.5 then return "town", 1, 1 end
    if m < 0.5 + M.TRIP then return "west", 1 - (m - 0.5) / M.TRIP, -1 end
    return "village", 0, -1
end

function M.NextBus(fromVillage, tod)
    local h = floor(tod)
    local dep = fromVillage and 0 or 0.5
    local t = h + dep
    if t < tod - 1e-6 then t = t + 1 end
    if t < M.FIRST + dep then t = M.FIRST + dep end
    if t > M.LAST + dep then t = M.FIRST + dep + 24 end
    return t
end

local function clock(t)
    t = t % 24
    local h = floor(t)
    return string.format("%d:%02d", h, floor((t - h) * 60 + 0.5))
end
M.Clock = clock

-- ------------------------------------------------------------------ trh: ceny podle dne
local function rnd(day, k)
    local v = sin(day * 12.9898 + k * 78.233) * 43758.5453
    return v - floor(v)
end

function M.MarketPrice(id, day)
    local d = items.Defs[id]
    local k = 0
    for i, g in ipairs(M.MARKET_GOODS) do if g == id then k = i end end
    return d.sell * (1.3 + 0.45 * rnd(day or 1, k)), d.sell
end

function M.MarketOpenAt(tod) return tod >= M.MARKET_HOURS[1] and tod < M.MARKET_HOURS[2] end

function M.SellAtMarket(id, day)
    local n = inventory.Count(id)
    if n <= 0.01 then return 0 end
    local price = M.MarketPrice(id, day)
    inventory.Remove(id, n)
    local pay = n * price
    M.addMoney(pay)
    M.log(string.format("Na trhu prodáno %.1f %s (%s) za %s.", n, items.Defs[id].unit or "kg", items.Defs[id].name, items.Money(pay)),
        ACCENT)
    return pay
end

-- ------------------------------------------------------------------ pumpa
function M.NearPump(v)
    local p = B("pumpa")
    if not p or not v then return false end
    for _, sx in ipairs({ -3.5, 3.5 }) do
        local x, z = world.ToWorld("pumpa", sx, 5)
        if (v.x - x) ^ 2 + (v.z - z) ^ 2 < 6.5 * 6.5 then return true end
    end
    return false
end

function M.RefuelCost(v)
    local l = max(0, (v.k.fuelCap or 0) - (v.fuel or 0))
    return l, l * M.FUEL_PRICE
end

function M.Refuel(v)
    local l, cost = M.RefuelCost(v)
    if l < 0.5 then M.log("Nádrž je plná."); return end
    local money = M.getMoney()
    if money < cost then l = money / M.FUEL_PRICE; cost = money end
    if l < 0.5 then M.log("Na naftu nemáš peníze.", "#ffb27a"); return end
    v.fuel = (v.fuel or 0) + l
    M.addMoney(-cost)
    M.log(string.format("Natankováno %.1f l nafty za %s.", l, items.Money(cost)), ACCENT)
end

function M.Rescue(v)
    if M.getMoney() < M.RESCUE_PRICE then M.log("Na dovoz nafty nemáš peníze.", "#ffb27a"); return end
    M.addMoney(-M.RESCUE_PRICE)
    v.fuel = (v.fuel or 0) + M.RESCUE_LITRES
    M.log(string.format("Servis z pumpy přivezl kanystr %d l nafty za %s.", M.RESCUE_LITRES, items.Money(M.RESCUE_PRICE)), ACCENT)
end

-- ------------------------------------------------------------------ interakce pěšky [E]
local function nearB(id, lx, lz, r)
    local b = B(id)
    if not b then return false end
    local px, _, pz = player.Pos()
    local x, z = world.ToWorld(id, lx, lz)
    return (px - x) ^ 2 + (pz - z) ^ 2 < r * r
end

function M.Interaction(tod, client)
    if not B("namesti") then return nil end
    local px, _, pz = player.Pos()
    for _, p in ipairs(STALLS) do
        local dx, dz = px - p[1], pz - (p[2] - 1.6)
        if dx * dx + dz * dz < 2.6 * 2.6 then
            if not M.MarketOpenAt(tod) then return string.format("Trh je otevřený %d–%d h", M.MARKET_HOURS[1], M.MARKET_HOURS[2]), nil end
            return "[E] Trh – prodat vejce, mléko a vlnu", function() M.marketOpen = true end
        end
    end
    for _, def in ipairs(L.buildings) do
        if def.name == "Kavárna U Kašny" and nearB(def.id, 2.4, 1.6, 2.2) then
            return "[E] Kavárna – objednat", function() M.cafeOpen = true end
        end
    end
    for _, st in ipairs({ { "zastavka_lipova", true }, { "zastavka_mesto", false } }) do
        if nearB(st[1], 0, 0.6, 3.0) then
            local dep = M.NextBus(st[2], tod)
            local where = st[2] and M.NAME or "Lipová"
            local prompt = string.format("[E] Autobus do: %s (odjezd %s, jízdenka %s)", where, clock(dep), items.Money(M.TICKET))
            return prompt, function() M.TakeBus(st[2], tod, client) end
        end
    end
    return nil
end

-- jízda autobusem: počkat na spoj, zaplatit, vystoupit na druhé zastávce
function M.TakeBus(fromVillage, tod, client)
    if M.getMoney() < M.TICKET then M.log("Na jízdenku nemáš peníze.", "#ffb27a"); return end
    local dep = M.NextBus(fromVillage, tod)
    local arrive = dep + M.TRIP
    M.addMoney(-M.TICKET)
    local id = fromVillage and "zastavka_mesto" or "zastavka_lipova"
    local x, z = world.ToWorld(id, 1.5, 2.6)
    player.Teleport(x, z, fromVillage and 0 or 180)
    if not client then
        local wait = arrive - tod
        if wait > 0 then M.advance(wait) end
    end
    M.log(string.format("Vystoupil jsi na zastávce %s v %s.", fromVillage and (M.NAME .. ", náměstí") or "Lipová", clock(arrive)), ACCENT)
end

-- ------------------------------------------------------------------ pohyb autobusu a chodců
function M.Update(dt, tod, px, pz)
    if not M.bus then return end
    local st, f, dir = M.BusState(tod)
    local x, z, yaw = routeAt(f, dir)
    if x then
        entity.set_position(M.bus, x, world.Height(x, z), z)
        entity.set_rotation(M.bus, 0, yaw, 0)
    end
    M.busState = st
    -- chodci: přes den obcházejí náměstí, v noci jsou doma
    local near = (px - 880) ^ 2 + (pz - 100) ^ 2 < 260 * 260
    local day = tod > 6.5 and tod < 21.5
    local sq = B("namesti")
    local x0, z0, x1, z1 = 846, 68, 914, 132
    local per = 2 * ((x1 - x0) + (z1 - z0))
    for i, p in ipairs(M.people) do
        local show = near and day
        entity.set_visible(p.id, show)
        if show then
            local s = ((game.time() * p.speed * p.dir + p.off) % per + per) % per
            local ex, ez, yaw
            local w, h = x1 - x0, z1 - z0
            if s < w then ex, ez, yaw = x0 + s, z0, 90
            elseif s < w + h then ex, ez, yaw = x1, z0 + (s - w), 0
            elseif s < 2 * w + h then ex, ez, yaw = x1 - (s - w - h), z1, 270
            else ex, ez, yaw = x0, z1 - (s - 2 * w - h), 180 end
            if p.dir < 0 then yaw = yaw + 180 end
            -- vnitřní a vnější okruh, ať se nepotkávají
            local inset = (i % 2) * 2.5
            ex = min(max(ex, x0 + inset), x1 - inset)
            ez = min(max(ez, z0 + inset), z1 - inset)
            entity.set_position(p.id, ex, M.top, ez)
            entity.set_rotation(p.id, 0, yaw, 0)
            if not p.walking then anim.play(p.id, "Walking_A", 0.3, true); p.walking = true end
        end
    end
end

-- ------------------------------------------------------------------ popisky a okna
function M.DrawLabels()
    if not B("namesti") then return end
    for _, def in ipairs(L.buildings) do
        if def.model:find("Models/town/") and not def.name:find("č. p.") and def.id ~= "namesti" then
            local b = B(def.id)
            local x, z = world.ToWorld(def.id, 1.3, 6.4)
            local y = b.y + 4.4
            if def.id == "kostel" then x, z = b.x, b.z; y = b.y + 22
            elseif def.id == "pumpa" then x, z = world.ToWorld(def.id, 9.8, 11.0); y = b.y + 7.8
            elseif def.id:find("zastavka") then x, z = world.ToWorld(def.id, 0, 0); y = b.y + 3.0 end
            ui.world_label(x, y, z, def.name, { size = 18, color = TEXT, max_distance = def.id == "kostel" and 160 or 45 })
        end
    end
    local p = B("pumpa")
    if p then
        local x, z = world.ToWorld("pumpa", 9.8, 11.4)
        ui.world_label(x, p.y + 5.4, z, "Nafta " .. items.Money(M.FUEL_PRICE) .. "/l", { size = 18, color = ACCENT, max_distance = 80 })
    end
    for _, s in ipairs(STALLS) do
        if s[1] == 868 then ui.world_label(880, B("namesti").y + 3.4, 122, "Trh (" .. M.MARKET_HOURS[1] .. "–" .. M.MARKET_HOURS[2] ..
            " h)", { size = 20, color = ACCENT, max_distance = 70 }) end
    end
end

function M.IsOpen() return M.marketOpen or M.cafeOpen end
function M.Close() M.marketOpen, M.cafeOpen = false, false end

local function frame(title, w, h, body)
    local sw, sh = ui.screen()
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.4, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window(title .. "##town", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 22 }, body)
end

function M.DrawMarket(day, tod)
    if not M.marketOpen then return end
    frame("Trh", 760, 600, function()
        ui.font("h1"); ui.label("Trh na náměstí v Kamenici", ACCENT); ui.pop_font()
        ui.label("Peníze: " .. items.Money(M.getMoney()), TEXT)
        ui.text_wrapped("Lidé z města platí za čerstvé zboží víc než výkupna. Ceny se mění každý den – vyplatí se počkat na dobrý den.", DIM)
        ui.spacing()
        for _, id in ipairs(M.MARKET_GOODS) do
            local d = items.Defs[id]
            local price, base = M.MarketPrice(id, day)
            local n = inventory.Count(id)
            ui.label(string.format("%s: %s/%s (výkupna %s, +%d %%)", d.name, items.Money(price), d.unit or "kg", items.Money(base),
                floor((price / base - 1) * 100 + 0.5)), TEXT)
            if n > 0.01 then
                if ui.button(string.format("Prodat %.1f %s za %s##m%s", n, d.unit or "kg", items.Money(n * price), id), 460, 40) then
                    M.SellAtMarket(id, day)
                end
            else
                ui.label("  nic s sebou", DIM)
            end
            ui.separator()
        end
        if ui.button("Zavřít (Esc)", 200, 42) then M.marketOpen = false end
    end)
end

function M.DrawCafe()
    if not M.cafeOpen then return end
    frame("Kavárna", 700, 560, function()
        ui.font("h1"); ui.label("Kavárna U Kašny", ACCENT); ui.pop_font()
        ui.label("Peníze: " .. items.Money(M.getMoney()), TEXT)
        if ui.begin_list("##cafe", -1, 360) then
            for _, id in ipairs(M.CAFE) do
                local d = items.Defs[id]
                ui.label(d.name .. "  ", TEXT); ui.same_line(); ui.label(items.Money(d.price), ACCENT)
                ui.text_wrapped(d.desc or "", DIM)
                if ui.button("Objednat##c" .. id, 180, 36) then
                    if M.getMoney() < d.price then M.log("Na to nemáš peníze.")
                    else M.addMoney(-d.price); M.log(needs.Consume(id) or ("Objednáno: " .. d.name)) end
                end
                ui.separator()
            end
            ui.end_list()
        end
        if ui.button("Zavřít (Esc)", 200, 42) then M.cafeOpen = false end
    end)
end

return M
