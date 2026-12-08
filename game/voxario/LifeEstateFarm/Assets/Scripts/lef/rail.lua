-- Železnice a silo (etapa 10): trať přes celou mapu s mostem přes řeku, nádraží Kamenice, osobní motorák
-- podle jízdního řádu (každé 2 hodiny oběma směry), nákladní vlak k silu (denně v 9 h) a silo Agro Kamenice:
-- příjem obilí z vleku, kombajnu nebo korby, sklad, výkup na místě a vývoz vlakem do měst Evropy (lef/europe.lua).
-- Vlaky jedou podle denní doby, takže je v kooperaci oba hráči vidí stejně bez synchronizace.
local world = require("lef.world")
local items = require("lef.items")
local player = require("lef.player")
local europe = require("lef.europe")
local crops = require("lef.crops")
local seasons = require("lef.seasons")
local M = { segs = {}, trains = {}, open = false, tab = 1, sel = nil,
            silo = { wheat = 0, barley = 0, rapeseed = 0 }, shipments = {}, accepted = {}, done = {} }
local ACCENT, TEXT, DIM, GOOD, WARN = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd38a", "#ffb27a"
local floor, abs, min, max, sqrt = math.floor, math.abs, math.min, math.max, math.sqrt

M.SILO_CAP = 400000             -- kg (4 sila po 100 t)
M.STOP_TOD = 0.18               -- herní hodiny stání osobního vlaku (~11 min)
M.SPEED = 22                    -- m/s
M.ACC = 0.55                    -- m/s²
M.REAL_PER_HOUR = 120           -- reálné sekundy na herní hodinu (den 48 min)

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

local L = world.Layout
local function B(id) return world.buildings and world.buildings[id] end
local function clock(t) t = t % 24; return string.format("%d:%02d", floor(t), floor((t - floor(t)) * 60 + 0.5) % 60) end
M.Clock = clock

-- ------------------------------------------------------------------ trať: výška a most
local function riverX(z)
    local r = L.river
    if not r then return nil end
    for i = 1, #r - 1 do
        local a, b = r[i], r[i + 1]
        if (a[2] - z) * (b[2] - z) <= 0 and a[2] ~= b[2] then
            return a[1] + (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2])
        end
    end
end

local profile = nil
-- výška temene trati (bez kolejnic) v bodě x hlavní trati; přes most lineárně mezi břehy
function M.TrackY(x)
    local R = L.rail
    if not profile then
        profile = {}
        M.bridgeX = riverX(R.z)
        for xx = floor(R.x0), floor(R.x1) + 10, 10 do profile[#profile + 1] = world.Height(xx, R.z) end
        if M.bridgeX then
            local a, b = M.bridgeX - 46, M.bridgeX + 46
            local ya, yb = world.Height(a, R.z), world.Height(b, R.z)
            for i, _ in ipairs(profile) do
                local xx = R.x0 + (i - 1) * 10
                if xx > a and xx < b then profile[i] = ya + (yb - ya) * (xx - a) / (b - a) end
            end
        end
    end
    local f = (x - R.x0) / 10 + 1
    local i = max(1, min(#profile - 1, floor(f)))
    local t = max(0, min(1, f - i))
    return profile[i] * (1 - t) + profile[i + 1] * t
end

function M.Build()
    M.Destroy()
    local R = L.rail
    if not R or not B("nadrazi") then return end
    profile = nil
    local W = _G.world
    local main, side = {}, {}
    M.TrackY(0)
    for x = R.x0 + 10, R.x1 - 10, 20 do
        if not M.bridgeX or abs(x - M.bridgeX) > 50 then main[#main + 1] = { x, M.TrackY(x), R.z, 0, 1 } end
    end
    local sx0, sx1, sz = R.siding[1], R.siding[2], R.siding[3]
    for x = sx0 + 10, sx1 - 10, 20 do side[#side + 1] = { x, M.TrackY(x) + (world.Height(x, sz) - world.Height(x, R.z)) * 0.0, sz, 0, 1 } end
    M.segs[#M.segs + 1] = W.instances("Models/rail/track.glb", main, { ground = false, distance = 700, shadow = true })
    M.segs[#M.segs + 1] = W.instances("Models/rail/track.glb", side, { ground = false, distance = 700, shadow = true })
    if M.bridgeX then
        for _, dx in ipairs({ -20, 20 }) do
            local x = M.bridgeX + dx
            M.segs[#M.segs + 1] = W.spawn("Models/rail/bridge.glb", x, M.TrackY(x), R.z, { collider = "mesh", name = "Železniční most" })
        end
    end
    -- osobní motorák a nákladní vlak (lokomotiva + 5 vozů)
    M.trains.pass = { ids = { W.spawn("Models/rail/railcar.glb", R.x0, -50, R.z, { collider = "box", name = "Osobní vlak" }) },
                      lens = { 18 } }
    local fr = { ids = { W.spawn("Models/rail/locomotive.glb", R.x0, -50, R.z, { collider = "box", name = "Nákladní vlak" }) }, lens = { 15 } }
    for i = 1, 5 do
        fr.ids[#fr.ids + 1] = W.spawn("Models/rail/wagon_grain.glb", R.x0, -50, R.z, { collider = "box", name = "Vůz na obilí" })
        fr.lens[#fr.lens + 1] = 14
    end
    M.trains.freight = fr
    -- světla na nástupišti a u sila
    M.lights = {}
    for _, q in ipairs({ { "nadrazi", -8, 9.4, 4.0 }, { "nadrazi", 8, 9.4, 4.0 }, { "nadrazi", 0, -5.5, 3.2 }, { "silo", 9, 7, 5.6 },
                         { "silo", -17, 14.5, 2.8 } }) do
        local x, z, b = world.ToWorld(q[1], q[2], q[3])
        M.lights[#M.lights + 1] = W.spawn("light", x, b.y + q[4], z,
            { light = { color = { 1.0, 0.86, 0.66 }, intensity = 12, range = 14, night_only = true } })
    end
end

function M.Destroy()
    for _, id in ipairs(M.segs) do entity.destroy(id) end
    for _, t in pairs(M.trains) do for _, id in ipairs(t.ids) do entity.destroy(id) end end
    for _, id in ipairs(M.lights or {}) do entity.destroy(id) end
    M.segs, M.trains, M.lights = {}, {}, {}
end

-- ------------------------------------------------------------------ jízdní řád
-- osobní vlak: na východ stojí v Kamenici v sudé hodiny 6–20 h, na západ v liché 7–21 h
function M.PassengerStops()
    local out = {}
    for h = 6, 21 do out[#out + 1] = { tod = h + 0.5, dir = (h % 2 == 0) and 1 or -1 } end
    return out
end

function M.NextTrain(tod)
    local best
    for _, s in ipairs(M.PassengerStops()) do
        if s.tod >= tod - 0.05 and (not best or s.tod < best.tod) then best = s end
    end
    return best
end

-- vzdálenost od místa zastavení podle času (s = reálné sekundy od zastavení; záporné = před zastavením)
local function travel(s)
    local tb = M.SPEED / M.ACC
    local db = 0.5 * M.ACC * tb * tb
    local t = abs(s)
    local d = t < tb and 0.5 * M.ACC * t * t or db + (t - tb) * M.SPEED
    return s < 0 and -d or d
end

-- poloha čela vlaku na hlavní trati (x) a jestli je vidět
local function trainX(stopX, stopTod, dir, tod, stopLen)
    local s = (tod - stopTod) * M.REAL_PER_HOUR      -- reálné sekundy
    local stopS = stopLen * M.REAL_PER_HOUR
    local off
    if s < 0 then off = travel(s)
    elseif s < stopS then off = 0
    else off = travel(s - stopS) end
    return stopX + dir * off
end

local function placeTrain(t, headX, dir, zOf)
    local R = L.rail
    local x = headX
    for i, id in ipairs(t.ids) do
        local len = t.lens[i]
        local cx = x - dir * len / 2
        local z = zOf and zOf(cx) or R.z
        local y = M.TrackY(cx) + 0.35
        if cx < R.x0 + 5 or cx > R.x1 - 5 then y = -60 end
        entity.set_position(id, cx, y, z)
        entity.set_rotation(id, 0, dir > 0 and 0 or 180, 0)
        x = x - dir * (len + 0.6)
    end
end

-- vlečka: nákladní vlak zajíždí z hlavní trati na vlečku (výhybky u x 930 a 1090)
local function freightZ(x)
    local R = L.rail
    local s0, s1, sz = R.siding[1], R.siding[2], R.siding[3]
    if x < s0 - 30 or x > s1 + 30 then return R.z end
    if x < s0 then return R.z + (sz - R.z) * (x - (s0 - 30)) / 30 end
    if x > s1 then return R.z + (sz - R.z) * ((s1 + 30) - x) / 30 end
    return sz
end

M.FREIGHT_TOD = 9.0             -- příjezd k silu
M.FREIGHT_STOP = 1.0            -- herní hodina nakládky

function M.Update(dt, tod)
    local R = L.rail
    if not R or not M.trains.pass then return end
    -- osobní: nejbližší spoj k aktuálnímu času
    local best, bd
    for _, s in ipairs(M.PassengerStops()) do
        local d = abs(tod - s.tod)
        if not bd or d < bd then best, bd = s, d end
    end
    local stopX = 880 + (best.dir > 0 and 9 or -9)
    placeTrain(M.trains.pass, trainX(stopX, best.tod, best.dir, tod, M.STOP_TOD), best.dir)
    M.passState = bd < 0.02 + M.STOP_TOD and "stojí" or nil
    -- nákladní: z západu k silu, po nakládce dál na východ
    local fx = trainX(1065, M.FREIGHT_TOD, 1, tod, M.FREIGHT_STOP)
    placeTrain(M.trains.freight, fx, 1, freightZ)
    M.freightAtSilo = tod >= M.FREIGHT_TOD and tod <= M.FREIGHT_TOD + M.FREIGHT_STOP
end

-- ------------------------------------------------------------------ silo: příjem obilí
function M.IntakePoint()
    return world.ToWorld("silo", 9, 7)
end

function M.SiloTotal()
    local t = 0
    for _, v in pairs(M.silo) do t = t + v end
    return t
end

-- vozidlo (nebo jeho vlek) s obilím u příjmového koše
function M.NearIntake(v)
    if not B("silo") then return nil end
    local ix, iz = M.IntakePoint()
    local function near(o) return o and (o.x - ix) ^ 2 + (o.z - iz) ^ 2 < 15 * 15 end
    if (v.grain or 0) > 1 and near(v) then return v end
    if v.hitch and (v.hitch.grain or 0) > 1 and near(v.hitch) then return v.hitch end
end

function M.Unload(v, onChanged)
    local src = M.NearIntake(v)
    if not src then return nil end
    if M.remote then return "Silo spravuje hostitel – obilí mu přesyp na jeho vlek, nebo ať vysype sám." end
    local room = M.SILO_CAP - M.SiloTotal()
    local kg = min(src.grain or 0, room)
    if kg < 1 then return "Silo je plné." end
    local kind = src.grainKind
    M.silo[kind] = (M.silo[kind] or 0) + kg
    src.grain = (src.grain or 0) - kg
    if src.grain < 1 then src.grain, src.grainKind = 0, nil end
    if onChanged then onChanged(src) end
    return string.format("Do sila vysypáno %.0f kg (%s). Ve skladu %s: %.1f t.", kg, crops.CROPS[kind].short, crops.CROPS[kind].short,
        M.silo[kind] / 1000)
end

-- ------------------------------------------------------------------ prodej a vývoz
local function month(day) return (seasons.Date(day)) end

function M.SellLocal(crop, kg, day)
    kg = min(kg, M.silo[crop] or 0)
    if kg < 1 then return 0 end
    local pay = kg / 1000 * europe.LocalPrice(crop, day, month(day))
    M.silo[crop] = M.silo[crop] - kg
    M.addMoney(pay)
    M.log(string.format("Silo vykoupilo %.1f t (%s) za %s.", kg / 1000, crops.CROPS[crop].short, items.Money(pay)), ACCENT)
    return pay
end

-- odeslat vlakem do města: zaplatí se přeprava, peníze přijdou po doručení
function M.Ship(cityId, crop, kg, day, pricePerT, contractKey)
    local c = europe.byId[cityId]
    kg = min(kg, M.silo[crop] or 0)
    if not c or kg < 1000 then M.log("Na vlak se nakládá nejméně 1 t.", WARN); return false end
    local km = europe.RailKm(M.home, c)
    local freight = kg / 1000 * europe.Freight(km)
    if M.getMoney() < freight then M.log("Na přepravu nemáš peníze (" .. items.Money(freight) .. ").", WARN); return false end
    pricePerT = pricePerT or europe.Price(c, crop, day, month(day))
    M.silo[crop] = M.silo[crop] - kg
    M.addMoney(-freight)
    local days = max(1, math.ceil(km / europe.KM_PER_DAY))
    M.shipments[#M.shipments + 1] = { city = cityId, crop = crop, kg = kg, pay = kg / 1000 * pricePerT, arrive = day + days,
                                      contract = contractKey }
    M.log(string.format("Vagony s %.0f t (%s) odjedou do %s (%d km). Přeprava %s, platba %s přijde za %d %s.", kg / 1000,
        crops.CROPS[crop].short, c.name, floor(km), items.Money(freight), items.Money(kg / 1000 * pricePerT), days,
        days == 1 and "den" or (days < 5 and "dny" or "dní")), ACCENT)
    return true
end

function M.NewDay(day)
    local keep = {}
    for _, s in ipairs(M.shipments) do
        if day >= s.arrive then
            M.addMoney(s.pay)
            M.delivered = (M.delivered or 0) + 1
            local c = europe.byId[s.city]
            M.log(string.format("Zásilka %.0f t (%s) dorazila do %s – připsáno %s.", s.kg / 1000, crops.CROPS[s.crop].short,
                c and c.name or s.city, items.Money(s.pay)), GOOD)
            if s.contract then M.done[s.contract] = true; M.accepted[s.contract] = nil end
        else keep[#keep + 1] = s end
    end
    M.shipments = keep
    for k, o in pairs(M.accepted) do
        if day > o.due then
            M.accepted[k] = nil
            M.log(string.format("Zakázka do %s propadla (termín byl den %d).", (europe.byId[o.city] or {}).name or o.city, o.due), WARN)
        end
    end
end

function M.Serialize()
    local acc = {}
    for k, o in pairs(M.accepted) do acc[k] = o end
    local done = {}
    for k in pairs(M.done) do done[#done + 1] = k end
    return { silo = M.silo, shipments = M.shipments, accepted = acc, done = done, delivered = M.delivered or 0 }
end

function M.Deserialize(d)
    M.silo = { wheat = 0, barley = 0, rapeseed = 0 }
    M.shipments, M.accepted, M.done = {}, {}, {}
    M.delivered = 0
    if type(d) ~= "table" then return end
    M.delivered = tonumber(d.delivered) or 0
    for k, v in pairs(d.silo or {}) do if M.silo[k] then M.silo[k] = tonumber(v) or 0 end end
    for _, s in ipairs(d.shipments or {}) do if type(s) == "table" and s.crop then M.shipments[#M.shipments + 1] = s end end
    for k, o in pairs(d.accepted or {}) do if type(o) == "table" then M.accepted[k] = o end end
    for _, k in ipairs(d.done or {}) do M.done[k] = true end
end

-- ------------------------------------------------------------------ interakce
function M.Interaction(tod, client)
    if B("silo") then
        local x, z = world.ToWorld("silo", -17, 15.2)
        local px, _, pz = player.Pos()
        if (px - x) ^ 2 + (pz - z) ^ 2 < 3.5 * 3.5 then
            return "[E] Silo Agro – sklad, výkup a vývoz do Evropy", function() M.open = true; M.tab = 1 end
        end
    end
    if B("nadrazi") then
        local x, z = world.ToWorld("nadrazi", 0, -5.4)
        local x2, z2 = world.ToWorld("nadrazi", 0, 8)
        local px, _, pz = player.Pos()
        if (px - x) ^ 2 + (pz - z) ^ 2 < 3.5 * 3.5 or (px - x2) ^ 2 + (pz - z2) ^ 2 < 6 * 6 then
            local n = M.NextTrain(tod)
            if n then
                return string.format("Nádraží Kamenice – další osobní vlak v %s (směr %s)", clock(n.tod), n.dir > 0 and "východ" or "západ"), nil
            end
            return "Nádraží Kamenice – dnes už žádný osobní vlak (první v 6:30)", nil
        end
    end
end

function M.IsOpen() return M.open end
function M.Close() M.open = false end

function M.DrawLabels()
    for _, q in ipairs({ { "nadrazi", 7.6 }, { "silo", 37.5 } }) do
        local b = B(q[1])
        if b then ui.world_label(b.x, b.y + q[2], b.z, b.def.name, { size = 20, color = "#f1ede2", max_distance = 260 }) end
    end
end

-- ------------------------------------------------------------------ okno sila
function M.Draw(day, tod)
    if not M.open then return end
    local sw, sh = ui.screen()
    ui.fade(0.45, "#000000")
    local W, H = min(sw - 40, 1500), min(sh - 40, 820)
    local x0, y0 = sw / 2 - W / 2, sh / 2 - H / 2
    ui.rect(x0, y0, W, H, "#0f1411f4", 12)
    local mapW = floor(W * 0.5)
    local mon = month(day)
    europe.DrawMap(x0 + 16, y0 + 16, mapW - 24, H - 32, M.home, M.sel)
    ui.window("Silo##rail", x0 + mapW + 8, y0 + 14, W - mapW - 24, H - 28, { title = false, move = false, resize = false,
        background = false, font = "body", font_size = 22 }, function()
        ui.font("h1"); ui.label("Silo Agro Kamenice", ACCENT); ui.pop_font()
        ui.label(string.format("Peníze: %s  ·  ve skladu %.1f / %d t", items.Money(M.getMoney()), M.SiloTotal() / 1000, M.SILO_CAP / 1000), TEXT)
        if M.remote then ui.label("Silo spravuje hostitel hry.", WARN) end
        if ui.begin_tabs("##silo") then
            if ui.tab("Sklad a výkup") then
                ui.text_wrapped("Obilí vysyp z vleku, korby nebo kombajnu do příjmového koše pod přístřeškem ([U] ve stroji). " ..
                    "Silo ho vykoupí hned, nebo ho pošli vlakem do města s lepší cenou.", DIM)
                for _, crop in ipairs(europe.CROPS) do
                    local kg = M.silo[crop] or 0
                    local p = europe.LocalPrice(crop, day, mon)
                    ui.label(string.format("%s: %.1f t  ·  výkup %s/t", crops.CROPS[crop].name, kg / 1000, items.Money(p)), TEXT)
                    if kg >= 1 and not M.remote then
                        if ui.button(string.format("Prodat vše (%s)##l%s", items.Money(kg / 1000 * p), crop), 380, 38) then
                            M.SellLocal(crop, kg, day)
                        end
                    end
                    ui.separator()
                end
                ui.end_tab()
            end
            if ui.tab("Vývoz") then
                ui.text_wrapped("Ceny za tunu dnes. Přeprava po železnici se platí při odeslání, peníze přijdou po doručení.", DIM)
                if ui.begin_list("##cities", -1, 330) then
                    for _, c in ipairs(europe.CITIES) do
                        local km = europe.RailKm(M.home, c)
                        local fr = europe.Freight(km)
                        local row = string.format("%s (%d km)", c.name, floor(km))
                        if ui.selectable(row .. "##" .. c.id, M.sel == c.id) then M.sel = c.id end
                        local parts = {}
                        for _, crop in ipairs(europe.CROPS) do
                            local net = europe.Price(c, crop, day, mon) - fr
                            parts[#parts + 1] = string.format("%s %s", crops.CROPS[crop].short, items.Money(net))
                        end
                        ui.label("   po odečtení dopravy: " .. table.concat(parts, " · "), DIM)
                    end
                    ui.end_list()
                end
                local c = M.sel and europe.byId[M.sel]
                if c then
                    local km = europe.RailKm(M.home, c)
                    ui.label(string.format("%s: doprava %s/t, %d %s cesty", c.name, items.Money(europe.Freight(km)),
                        math.max(1, math.ceil(km / europe.KM_PER_DAY)), "dny"), ACCENT)
                    for _, crop in ipairs(europe.CROPS) do
                        local kg = M.silo[crop] or 0
                        if kg >= 1000 and not M.remote then
                            local p = europe.Price(c, crop, day, mon)
                            if ui.button(string.format("Poslat %.0f t (%s) za %s/t##s%s", floor(kg / 1000), crops.CROPS[crop].short,
                                items.Money(p), crop), 520, 38) then
                                M.Ship(c.id, crop, floor(kg / 1000) * 1000, day, p)
                            end
                        end
                    end
                else
                    ui.label("Vyber město v seznamu.", DIM)
                end
                ui.end_tab()
            end
            if ui.tab("Zakázky") then
                ui.text_wrapped("Mlýny, olejárny a přístavy poptávají obilí za pevnou cenu. Přijatou zakázku odešli ze sila do termínu.", DIM)
                for _, o in ipairs(europe.Offers(day, M.home, mon)) do
                    local c = europe.byId[o.city]
                    local acc = M.accepted[o.key]
                    local fin = M.done[o.key]
                    local km = europe.RailKm(M.home, c)
                    ui.label(string.format("%s – %.0f t (%s) za %s/t, do dne %d", c.name, o.kg / 1000, crops.CROPS[o.crop].short,
                        items.Money(o.price), o.due), fin and DIM or TEXT)
                    ui.label(string.format("   doprava %s/t, čistý zisk %s", items.Money(europe.Freight(km)),
                        items.Money(o.kg / 1000 * (o.price - europe.Freight(km)))), DIM)
                    if fin then ui.label("   splněno", GOOD)
                    elseif acc then
                        local has = (M.silo[o.crop] or 0) >= o.kg
                        if not M.remote and ui.button("Odeslat zakázku##" .. o.key, 300, 36) then
                            if has and M.Ship(o.city, o.crop, o.kg, day, o.price, o.key) then acc.sent = true
                            elseif not has then M.log(string.format("Ve silu chybí %s – potřebuješ %.0f t.", crops.CROPS[o.crop].short,
                                o.kg / 1000), WARN) end
                        end
                    elseif not M.remote and ui.button("Přijmout##" .. o.key, 200, 36) then
                        M.accepted[o.key] = { city = o.city, crop = o.crop, kg = o.kg, price = o.price, due = o.due }
                        M.log(string.format("Zakázka přijata: %.0f t (%s) do %s do dne %d.", o.kg / 1000, crops.CROPS[o.crop].short,
                            c.name, o.due), ACCENT)
                    end
                    ui.separator()
                end
                ui.end_tab()
            end
            if ui.tab("Zásilky") then
                if #M.shipments == 0 then ui.label("Žádné vagony na cestě.", DIM) end
                for _, s in ipairs(M.shipments) do
                    local c = europe.byId[s.city]
                    ui.label(string.format("%.0f t %s → %s, dorazí den %d, platba %s", s.kg / 1000, crops.CROPS[s.crop].short,
                        c and c.name or s.city, s.arrive, items.Money(s.pay)), TEXT)
                end
                ui.label(string.format("Nákladní vlak stojí u sila %s–%s h.", clock(M.FREIGHT_TOD), clock(M.FREIGHT_TOD + M.FREIGHT_STOP)), DIM)
                ui.end_tab()
            end
            ui.end_tabs()
        end
        if ui.button("Zavřít (Esc)", 200, 42) then M.open = false end
    end)
end

return M
