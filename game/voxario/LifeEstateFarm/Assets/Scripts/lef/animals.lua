-- Hospodářská zvířata a pes (etapa 4). Modely: Quadruped Forge v enginu (tools/creatures/quadruped_forge.py –
-- kráva české strakaté, ovce, koza, prase, ovčácký pes; srst z vrstev, kostra a klipy chůze, pastvy, ležení, hlasu).
--   * výběh s plotem západně od stodoly, vrata ke dvoru; zvířata se pasou, chodí, v noci a v dešti leží
--   * nákup a prodej zvířat ve výkupně (záložka Zvířata), nové zvíře přivezou do výběhu
--   * krmení: jednou denně [E] u vrat výběhu – seno (nebo tráva) ze stodoly; v době růstu trávy se zvířata
--     z poloviny napasou sama. Nenakrmené zvíře nedává mléko ani vlnu a prase nepřibírá
--   * užitek: kráva a koza mléko (dojení [E] u zvířete), ovce vlna (stříhání, když je dost dlouhá),
--     prase přibírá a prodává se živé podle váhy; mléko a vlna se prodávají ve výkupně
--   * pes Rek: hlídá statek (courá se kolem boudy); [E] u psa = „pojď se mnou“ / „zůstaň na statku“;
--     když jde s tebou a jedeš strojem, počká a pak přiběhne
local world = require("lef.world")
local items = require("lef.items")
local inventory = require("lef.inventory")
local farm = require("lef.farm")
local player = require("lef.player")
local M = { list = {}, fedDay = 0, log = nil }
local sin, cos, rad, deg, sqrt, atan, exp, max, min, random, abs = math.sin, math.cos, math.rad, math.deg, math.sqrt,
    math.atan, math.exp, math.max, math.min, math.random, math.abs

-- výběh (x0, z0, x1, z1) a vrata na východní straně (ke dvoru)
M.PASTURE = { -86, 30, -46, 66 }
M.GATE = { -46, 48 }
-- etapa 7: výběh slepic s kurníkem (pletivo, branka na západní straně) a hnízda na boku kurníku
M.RUN = { 14, 12, 32, 24 }
M.RUN_GATE = { 14, 16.5 }
M.AREAS = { pasture = M.PASTURE, run = M.RUN }

-- druhy: cena (€), seno na den (kg), užitek za den, rychlosti klipů z generátoru (SPEEDS)
M.Kinds = {
    cow = { name = "Kráva", full = "Kráva – česká strakatá", model = "cow", price = 1450, hay = 12, product = "milk", per = 16,
            max = 40, verb = "Podojit", ref = { Walk = 1.1, Trot = 2.6, Run = 6.5 }, walk = 0.9,
            desc = "Dojnice českého strakatého plemene. Denně asi 16 l mléka, sní 12 kg sena. Dojí se ručně [E]." },
    goat = { name = "Koza", full = "Koza – bílá krátkosrstá", model = "goat", price = 240, hay = 2.5, product = "goat_milk", per = 2.5,
             max = 8, verb = "Podojit", ref = { Walk = 1.0, Trot = 2.5, Run = 6.5 }, walk = 0.85,
             desc = "Skromná a zvědavá. Denně kolem 2,5 l kozího mléka, které se ve výkupně prodá dráž než kravské." },
    sheep = { name = "Ovce", full = "Ovce", model = "sheep", price = 190, hay = 2, product = "wool", per = 0.12,
              max = 4, min = 2.5, verb = "Ostříhat", ref = { Walk = 1.0, Trot = 2.4, Run = 6.0 }, walk = 0.8,
              desc = "Vlna dorůstá zhruba 120 g denně. Ostříhat ji můžeš, když má aspoň 2,5 kg." },
    pig = { name = "Prase", full = "Prase – bílé ušlechtilé", model = "pig", price = 260, hay = 3, gain = 0.75, start = 35, sellKg = 1.55,
            ref = { Walk = 0.9, Trot = 2.2, Run = 5.5 }, walk = 0.7,
            desc = "Kupuje se jako běhoun (35 kg), dobře krmené přibírá 0,75 kg denně. Prodává se živé podle váhy." },
    -- etapa 7
    horse = { name = "Kůň", full = "Kůň – český teplokrevník", model = "horse", price = 3200, hay = 9, ride = true, r = 2.4,
              ref = { Walk = 1.7, Trot = 4.0, Run = 11.0 }, walk = 1.2,
              desc = "Klidný hnědák pod sedlo. [E] u koně = nasednout; W krok, Shift klus, Shift + mezerník cval, A/D zatáčení, E sesednout." },
    ram = { name = "Beran", full = "Beran se stočenými rohy", model = "ram", price = 280, hay = 2.4, product = "wool", per = 0.16,
            max = 5, min = 2.5, verb = "Ostříhat", ref = { Walk = 1.0, Trot = 2.4, Run = 6.0 }, walk = 0.85,
            desc = "Mohutnější než ovce, dává víc vlny (160 g denně). Stříhá se od 2,5 kg." },
    hen = { name = "Slepice", full = "Slepice – hnědá nosnice", model = "hen", price = 9, hay = 0.12, product = "egg", per = 0.85,
            max = 6, area = "run", r = 0.45, nest = true, bird = true, ref = { Walk = 0.35, Trot = 0.8, Run = 1.8 }, walk = 0.3,
            desc = "Snáší skoro každý den. Vejce sbíráš [E] u hnízd na boku kurníku. V noci spí v kurníku." },
    rooster = { name = "Kohout", full = "Kohout", model = "rooster", price = 14, hay = 0.13, area = "run", r = 0.5, bird = true,
                ref = { Walk = 0.4, Trot = 0.9, Run = 2.0 }, walk = 0.35,
                desc = "Hlídá slepice a za svítání kokrhá. S kohoutem slepice snášejí o něco víc." },
}
M.ORDER = { "cow", "goat", "sheep", "ram", "pig", "horse", "hen", "rooster" }
M.DOG_REF = { Walk = 1.2, Trot = 3.0, Run = 8.5 }
M.DOG_NAME = "Rek"

local function areaOf(kind) return M.AREAS[(M.Kinds[kind] or {}).area or "pasture"] end

local function inPasture(x, z, kind)
    local p = kind and areaOf(kind) or M.PASTURE
    return x > p[1] + 1.0 and x < p[3] - 1.0 and z > p[2] + 1.0 and z < p[4] - 1.0
end

-- kurník uprostřed výběhu slepic: místo, kam slepice nevstupují (mimo lávku)
local function coopCenter()
    local b = world.buildings and world.buildings.henhouse
    if b then return b.x, b.z end
    return 27, 21
end

local function randomSpot(kind)
    local p = kind and areaOf(kind) or M.PASTURE
    local m = (p == M.RUN) and 1.2 or 3
    for _ = 1, 8 do
        local x, z = p[1] + m + random() * (p[3] - p[1] - 2 * m), p[2] + m + random() * (p[4] - p[2] - 2 * m)
        local cx, cz = coopCenter()
        if p ~= M.RUN or (x - cx) ^ 2 + (z - cz) ^ 2 > 2.4 * 2.4 then return x, z end
    end
    return p[1] + m, p[2] + m
end

local function play(a, clip, speed, fade)
    if a.clip ~= clip then
        anim.play(a.id, clip, fade or 0.4, true)
        a.clip = clip
    end
    speed = speed or 1
    if abs((a.animSpeed or 1) - speed) > 0.03 then anim.speed(a.id, speed); a.animSpeed = speed end
end

-- ------------------------------------------------------------------ výběh (plot)
function M.BuildPasture()
    if M.fence then return end
    local p = M.PASTURE
    local pts = {}
    local sides = { { p[1], p[2], p[3], p[2] }, { p[3], p[2], p[3], p[4] }, { p[3], p[4], p[1], p[4] }, { p[1], p[4], p[1], p[2] } }
    for si, s in ipairs(sides) do
        local dx, dz = s[3] - s[1], s[4] - s[2]
        local len = sqrt(dx * dx + dz * dz)
        local n = math.floor(len / 3.0)
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local x, z = s[1] + dx * t, s[2] + dz * t
            local gate = si == 2 and abs(z - M.GATE[2]) < 2.2
            if not gate then pts[#pts + 1] = { x, world.Height(x, z), z, deg(atan(dx, dz)) + 90, 1 } end
        end
    end
    M.fence = _G.world.instances("Models/farm/fence.glb", pts, { distance = 400, collider = "capsule", radius = 0.12, height = 1.4 })
    M.fenceWall = world.FenceWall(pts, 3.0)
end

-- výběh slepic: pletivo s brankou
function M.BuildRun()
    if M.runFence then return end
    local p = M.RUN
    local pts = {}
    local sides = { { p[1], p[2], p[3], p[2] }, { p[3], p[2], p[3], p[4] }, { p[3], p[4], p[1], p[4] }, { p[1], p[4], p[1], p[2] } }
    for si, s in ipairs(sides) do
        local dx, dz = s[3] - s[1], s[4] - s[2]
        local len = sqrt(dx * dx + dz * dz)
        local n = math.floor(len / 3.0 + 0.5)
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local x, z = s[1] + dx * t, s[2] + dz * t
            local gate = si == 4 and abs(z - M.RUN_GATE[2]) < 1.6
            if not gate then pts[#pts + 1] = { x, world.Height(x, z), z, deg(atan(dx, dz)) + 90, 1 } end
        end
    end
    M.runFence = _G.world.instances("Models/farm/wire_fence.glb", pts, { distance = 300, collider = "capsule", radius = 0.06, height = 1.25 })
    M.runWall = world.FenceWall(pts, 3.0, 0.1, 1.2)
end

-- ------------------------------------------------------------------ zvířata
local function spawn(kind, x, z, yaw, data)
    local k = M.Kinds[kind]
    local y = world.Height(x, z)
    local id = _G.world.spawn("Models/animals/" .. k.model .. ".glb", x, y, z, { yaw = yaw, name = k.name, lod = "auto",
        lod_distance = 30, tag = "animal" })
    local a = { id = id, kind = kind, k = k, x = x, y = y, z = z, yaw = yaw, state = "idle", timer = random() * 4,
                product = 0, hungry = 0, weight = k.start, v = 0 }
    if data then
        a.product = tonumber(data.product) or 0
        a.hungry = tonumber(data.hungry) or 0
        a.weight = tonumber(data.weight) or k.start
    end
    if kind == "pig" then a.scale = 0.75 + 0.25 * min(1, (a.weight or 35) / 110); entity.set_scale(id, a.scale, a.scale, a.scale) end
    M.list[#M.list + 1] = a
    play(a, "Idle")
    return a
end

function M.Buy(kind)
    local k = M.Kinds[kind]
    if M.getMoney() < k.price then M.log("Na " .. k.name:lower() .. " nemáš peníze (" .. items.Money(k.price) .. ")."); return end
    M.addMoney(-k.price)
    if M.net then
        -- kooperace (host spravuje zvířata): koupi provede hostitel, zvíře dorazí se stavem farmy
        M.net({ a = "buy", kind = kind })
        M.log(string.format("Koupeno: %s za %s. Přivezou ji do výběhu.", k.full, items.Money(k.price)), "#e9c46a")
        return
    end
    local x, z = randomSpot(kind)
    spawn(kind, x, z, random() * 360)
    M.log(string.format("Koupeno: %s za %s. %s", k.full, items.Money(k.price),
        k.area == "run" and "Je ve výběhu u kurníku." or "Přivezli ji do výběhu u stodoly."), "#e9c46a")
end

-- prodejní cena zvířete
function M.Value(a)
    if a.kind == "pig" then return a.weight * a.k.sellKg end
    return a.k.price * 0.7
end

function M.Sell(a)
    if M.net then
        for i, b in ipairs(M.list) do if b == a then M.net({ a = "sell", i = i, kind = a.kind }) end end
        M.log(string.format("Prodáno: %s za %s (peníze připíše hostitel).", a.k.name, items.Money(M.Value(a))), "#e9c46a")
        return
    end
    for i, b in ipairs(M.list) do
        if b == a then table.remove(M.list, i); break end
    end
    entity.destroy(a.id)
    local pay = M.Value(a)
    M.addMoney(pay)
    M.log(string.format("Prodáno: %s za %s.", a.k.name, items.Money(pay)), "#e9c46a")
end

function M.Count(kind)
    local n = 0
    for _, a in ipairs(M.list) do if not kind or a.kind == kind then n = n + 1 end end
    return n
end

-- denní potřeba krmiva (kg) – v době růstu trávy se zvířata z části napasou
function M.FeedNeed()
    local s = 0
    for _, a in ipairs(M.list) do s = s + a.k.hay end
    return s * (1 - 0.5 * min(1, farm.growFactor or 0))
end

-- [E] u vrat: nakrmit seno (a trávu) ze stodoly
function M.Feed(day)
    local need = M.FeedNeed()
    if #M.list == 0 then M.log("Ve výběhu nejsou žádná zvířata."); return end
    if M.fedDay >= day then M.log("Dnes už jsou nakrmená."); return end
    local have = farm.barnHay + farm.barnGrass
    if have < need then
        M.log(string.format("Ve stodole je jen %.0f kg krmiva, potřebuješ %.0f kg. Naseč a usuš seno.", have, need), "#ffb27a")
        return
    end
    local fromHay = min(farm.barnHay, need)
    farm.barnHay = farm.barnHay - fromHay
    farm.barnGrass = farm.barnGrass - (need - fromHay)
    farm.UpdateBarnBales()
    M.fedDay = day
    if M.net then M.net({ a = "feed", day = day }) end
    M.log(string.format("Nakrmeno: %.0f kg krmiva ze stodoly. Zbývá %.0f kg.", need, farm.barnHay + farm.barnGrass), "#cfe3b8")
end

-- nový den: užitek nakrmených zvířat, hlad u nenakrmených
function M.NewDay(day)
    local fed = M.fedDay >= day - 1
    local hungry = 0
    for _, a in ipairs(M.list) do
        if fed then
            a.hungry = 0
            if a.k.product then
                local per = a.k.per
                if a.kind == "hen" and M.Count("rooster") > 0 then per = per * 1.1 end
                a.product = min(a.k.max, a.product + per)
            end
            if a.kind == "pig" then
                a.weight = min(130, a.weight + a.k.gain)
                a.scale = 0.75 + 0.25 * min(1, a.weight / 110)
                entity.set_scale(a.id, a.scale, a.scale, a.scale)
            end
        else
            a.hungry = a.hungry + 1
            hungry = hungry + 1
            if a.kind == "pig" then a.weight = max(30, a.weight - 0.3) end
            if a.kind == "cow" or a.kind == "goat" then a.product = a.product * 0.5 end
        end
    end
    if hungry > 0 then M.log(string.format("Zvířata (%d) včera nedostala krmivo – nedávají užitek. Nakrm je u vrat výběhu.", hungry), "#ffb27a") end
end

-- nejbližší zvíře u hráče
function M.Nearest(r)
    local px, _, pz = player.Pos()
    local best, bd = nil, r * r
    for _, a in ipairs(M.list) do
        local d = (a.x - px) ^ 2 + (a.z - pz) ^ 2
        if d < bd then best, bd = a, d end
    end
    return best
end

-- dojení / stříhání
function M.Collect(a)
    local k = a.k
    local amount = a.product
    if not k.product or amount < (k.min or 0.5) then
        M.log(k.product == "wool" and "Vlna ještě nedorostla." or "Teď nemá mléko – přijď zítra (a nakrm ji).")
        return
    end
    local left = inventory.Add(k.product, amount)
    local got = amount - left
    if got <= 0.01 then M.log("Inventář je plný."); return end
    a.product = a.product - got
    if M.net then for i, b in ipairs(M.list) do if b == a then M.net({ a = "col", i = i, got = got }) end end end
    a.collectT = 3.0
    player.Action("Use_Item", 2.0)
    M.log(string.format("%s: %.1f %s %s.", k.verb == "Podojit" and "Podojeno" or "Ostříháno", got, items.Defs[k.product].unit,
        items.Defs[k.product].name:lower()), "#cfe3b8")
end

-- sběr vajec ze všech hnízd
function M.CollectEggs()
    local n = 0
    for _, h in ipairs(M.list) do if h.k.nest then n = n + h.product end end
    n = math.floor(n + 1e-6)
    if n < 1 then return end
    local left = inventory.Add("egg", n)
    local got = n - left
    if got <= 0 then M.log("Inventář je plný."); return end
    local need = got
    for i, h in ipairs(M.list) do
        if h.k.nest and need > 0 then
            local take = min(h.product, need)
            h.product = h.product - take
            need = need - take
            if M.net and take > 0 then M.net({ a = "col", i = i, got = take }) end
        end
    end
    player.Action("PickUp", 1.2)
    M.log(string.format("Sebráno %d vajec.", got), "#cfe3b8")
end

-- ------------------------------------------------------------------ jízda na koni (kůň jako „stroj“ pro vehicles)
local HORSE_VK = { name = "Kůň", short = "koně", seat = { 0.12, 1.45 }, eye = 2.4, horse = true, length = 2.4 }
M.HORSE_VK = HORSE_VK

function HORSE_VK.Step(v, dt, inp)
    local a = v.animal
    local want = 0
    if inp.throttle > 0 then
        want = 1.7
        if input.key("Shift") then want = input.key("Space") and 9.5 or 4.0 end
    elseif inp.throttle < 0 then want = -0.9 end
    if M.autoGait then want = M.autoGait end
    local acc = want > v.v and 2.6 or 4.5
    v.v = v.v + max(-acc * dt, min(acc * dt, want - v.v))
    local turn = (55 - min(30, abs(v.v) * 3)) * inp.steer
    v.yaw = v.yaw + turn * dt
    local f = rad(v.yaw)
    local fx, fz = sin(f), cos(f)
    local step = v.v * dt
    if abs(step) > 1e-4 then
        local dir = step > 0 and 1 or -1
        local hit = physics.raycast(v.x, v.y + 1.0, v.z, fx * dir, 0, fz * dir, abs(step) + 1.3, v.id)
        if hit and hit.distance and hit.entity ~= (player.body) then v.v = 0; step = 0 end
    end
    v.x, v.z = v.x + fx * step, v.z + fz * step
    v.y = world.Height(v.x, v.z)
    a.x, a.y, a.z, a.yaw = v.x, v.y, v.z, v.yaw
    a.ridden = game.time()
    entity.set_position(a.id, a.x, a.y, a.z)
    entity.set_rotation(a.id, 0, a.yaw, 0)
    local sp = abs(v.v)
    if sp > 6 then play(a, "Run", sp / a.k.ref.Run); v.gait = "cval"
    elseif sp > 2.6 then play(a, "Trot", sp / a.k.ref.Trot); v.gait = "klus"
    elseif sp > 0.2 then play(a, "Walk", max(0.5, sp / a.k.ref.Walk)); v.gait = v.v < 0 and "couvá" or "krok"
    else play(a, "Idle"); v.gait = "stojí" end
end

function M.Ride(a)
    local vehicles = require("lef.vehicles")
    local v = { animal = a, id = a.id, x = a.x, y = a.y, z = a.z, yaw = a.yaw, v = 0, k = HORSE_VK, kind = "horse_ride" }
    a.ridden = game.time()
    a.state = "idle"
    vehicles.Enter(v)
    M.log("W krok, Shift klus, Shift + mezerník cval, A/D zatáčení, E sesednout.", "#cfe3b8")
end

-- prompt [E] pro hlavní smyčku
function M.Interaction(day)
    local px, _, pz = player.Pos()
    if (px - M.GATE[1]) ^ 2 + (pz - M.GATE[2]) ^ 2 < 3.2 * 3.2 and #M.list > 0 then
        if M.fedDay < day then
            return string.format("[E] Nakrmit zvířata (%.0f kg sena ze stodoly)", M.FeedNeed()), function() M.Feed(day) end
        end
    end
    -- hnízda na boku kurníku: vejce ode všech slepic
    if world.buildings and world.buildings.henhouse then
        local nx, nz = world.ToWorld("henhouse", 1.75, 0)
        if (px - nx) ^ 2 + (pz - nz) ^ 2 < 1.6 * 1.6 then
            local eggs = 0
            for _, h in ipairs(M.list) do if h.k.nest then eggs = eggs + h.product end end
            if math.floor(eggs) >= 1 then
                return string.format("[E] Sebrat vejce z hnízd (%d ks)", math.floor(eggs)), function() M.CollectEggs() end
            end
            return M.Count("hen") > 0 and "Hnízda jsou prázdná – slepice snesou zítra" or "Kurník – kup slepice ve výkupně", nil
        end
    end
    local a = M.Nearest(2.4)
    if a and a.k.ride and not a.ridden then
        if M.net then return "Na koni může jezdit hostitel hry", nil end
        return "[E] Nasednout na koně", function() M.Ride(a) end
    end
    if a then
        if a.k.product and not a.k.nest and a.product >= (a.k.min or 0.5) then
            return string.format("[E] %s: %s (%.1f %s)", a.k.verb, a.k.name:lower(), a.product, items.Defs[a.k.product].unit),
                function() M.Collect(a) end
        end
        local info = a.kind == "pig" and string.format("%s, %.0f kg", a.k.name, a.weight) or a.k.name
        return info .. (a.hungry > 0 and " – má hlad" or (a.k.product and " – užitek zítra" or "")), nil
    end
    if M.dog and (M.dog.x - px) ^ 2 + (M.dog.z - pz) ^ 2 < 2.2 * 2.2 then
        -- [E] pohladit a zároveň říct, jestli má jít s tebou, nebo hlídat statek
        if M.dogFollow then
            return "[E] " .. M.DOG_NAME .. ", zůstaň na statku", function()
                M.dogFollow = false; M.dog.happyT = 2.0; M.dog.wanderT = 0
                M.log(M.DOG_NAME .. " zůstane hlídat statek.", "#cfe3b8")
            end
        end
        return "[E] Pohladit psa – " .. M.DOG_NAME .. ", pojď se mnou", function()
            M.dogFollow = true; M.dog.happyT = 2.5
            M.log(M.DOG_NAME .. " vrtí ocasem a jde s tebou.", "#cfe3b8")
        end
    end
end

-- chování ve výběhu: pastva, stání, chůze k novému místu, v noci a v dešti ležení
local function think(a, night, rain)
    a.timer = 3 + random() * 7
    if a.k.bird and night then
        -- slepice jdou spát do kurníku (po lávce)
        a.state = "walk"
        a.tx, a.tz = world.ToWorld("henhouse", 0.6, 2.4)
        a.roost = true
        a.timer = 60
        return
    end
    if a.k.bird and rain > 0.5 and random() < 0.7 then
        a.state = "lie"; a.timer = 15 + random() * 20   -- schoulené pod stříškou kurníku
        return
    end
    if night or (rain > 0.4 and random() < 0.6) then
        a.state = "lie"; a.timer = 20 + random() * 30
        return
    end
    local r = random()
    if r < 0.45 then a.state = "graze"
    elseif r < 0.65 then a.state = "idle"
    else
        a.state = "walk"
        a.tx, a.tz = randomSpot(a.kind)
        a.timer = 30
    end
end

local function setHidden(a, h)
    if (a.hidden or false) ~= h then entity.set_visible(a.id, not h); a.hidden = h end
end

local function updateAnimal(a, dt, night, rain, near, tod)
    if a.ridden and game.time() - a.ridden < 0.25 then return end
    a.ridden = nil
    -- kůň po sesednutí mimo výběh: dojde zpátky přes vrata
    if not a.k.area and not inPasture(a.x, a.z) and not a.homing then
        a.homing = 1
        a.state = "walk"
        a.tx, a.tz = M.GATE[1] + 4, M.GATE[2]
        a.timer = 120
    end
    if a.homing then
        local dx, dz = a.tx - a.x, a.tz - a.z
        if dx * dx + dz * dz < 1.0 then
            if a.homing == 1 then a.homing = 2; a.tx, a.tz = M.GATE[1] - 4, M.GATE[2]
            else a.homing = nil; a.state = "idle"; a.timer = 2 end
        end
        a.state = "walk"
        a.timer = math.max(a.timer, 5)
    end
    -- slepice v kurníku (noc): schované, ráno vyjdou po lávce
    if a.roosting then
        if night then setHidden(a, true); return end
        a.roosting = nil; a.roost = nil
        a.x, a.z = world.ToWorld("henhouse", 0.6, 2.6)
        setHidden(a, false)
        a.state = "idle"; a.timer = random() * 3
    end
    -- kohout za svítání kokrhá
    if a.kind == "rooster" and tod and tod > 5.0 and tod < 6.5 and (a.crowT or 0) <= 0 and random() < dt * 0.05 then
        a.crowT = 40
        a.callT = 2.0
        if anim then anim.play(a.id, "Call", 0.2, false); a.clip = "Call" end
    end
    if a.crowT then a.crowT = a.crowT - dt end
    if a.callT then
        a.callT = a.callT - dt
        if a.callT > 0 then return end
        a.callT = nil
    end
    a.timer = a.timer - dt
    if a.collectT then
        a.collectT = a.collectT - dt
        if a.collectT <= 0 then a.collectT = nil end
        play(a, "Idle"); return
    end
    if a.timer <= 0 then think(a, night, rain) end
    local speed = 0
    if a.state == "walk" then
        local dx, dz = a.tx - a.x, a.tz - a.z
        local d = sqrt(dx * dx + dz * dz)
        if d < 0.6 and a.roost then a.roosting = true; a.state = "roost"; setHidden(a, true); return
        elseif d < (a.k.bird and 0.25 or 0.6) then a.state = "graze"; a.timer = 4 + random() * 6
        else
            speed = a.k.walk * (a.hungry > 0 and 1.15 or 1)
            local want = deg(atan(dx, dz))
            local diff = (want - a.yaw + 540) % 360 - 180
            a.yaw = a.yaw + max(-70 * dt, min(70 * dt, diff))
            local f = max(0, cos(rad(diff)))
            a.x = a.x + sin(rad(a.yaw)) * speed * f * dt
            a.z = a.z + cos(rad(a.yaw)) * speed * f * dt
        end
    end
    -- zvířata se nepřekrývají
    for _, b in ipairs(M.list) do
        if b ~= a then
            local dx, dz = a.x - b.x, a.z - b.z
            local d2 = dx * dx + dz * dz
            local r = ((a.k.r or 1.6) + (b.k.r or 1.6)) * 0.5
            if d2 < r * r and d2 > 1e-4 and not b.hidden then
                local d = sqrt(d2)
                a.x, a.z = a.x + dx / d * (r - d) * 0.5, a.z + dz / d * (r - d) * 0.5
            end
        end
    end
    if not a.homing then
        local p = areaOf(a.kind)
        local m = a.k.area and 0.5 or 1.5
        a.x = max(p[1] + m, min(p[3] - m, a.x))
        a.z = max(p[2] + m, min(p[4] - m, a.z))
        if a.k.area == "run" and not a.roost then   -- kolem kurníku
            local cx, cz = coopCenter()
            local dx, dz = a.x - cx, a.z - cz
            local dd = sqrt(dx * dx + dz * dz)
            if dd < 1.9 and dd > 1e-3 then a.x, a.z = cx + dx / dd * 1.9, cz + dz / dd * 1.9 end
        end
    end
    a.y = world.Height(a.x, a.z)
    if near then
        entity.set_position(a.id, a.x, a.y, a.z)
        entity.set_rotation(a.id, 0, a.yaw, 0)
    end
    if a.state == "walk" then play(a, "Walk", speed / a.k.ref.Walk)
    elseif a.state == "graze" then play(a, "Graze")
    elseif a.state == "lie" then play(a, "Lie", 1, 1.2)
    else play(a, "Idle") end
end

-- ------------------------------------------------------------------ pes
function M.SpawnDog(x, z, yaw)
    if M.dog then entity.destroy(M.dog.id) end
    local y = world.Height(x, z)
    local id = _G.world.spawn("Models/animals/dog.glb", x, y, z, { yaw = yaw or 0, name = M.DOG_NAME, lod = "auto", lod_distance = 30,
        tag = "dog" })
    M.dog = { id = id, x = x, y = y, z = z, yaw = yaw or 0, v = 0, clip = nil }
    play(M.dog, "Idle")
end

-- pes bez povelu „pojď se mnou“ zůstává na statku: courá se kolem boudy, sedí, leží, kouká na pána
M.DOG_ROAM = 11      -- poloměr toulání kolem místa před boudou (m)
local function dogHome(d, dt, px, pz, feet)
    local hx, hz = world.ToWorld("doghouse", 0, 2.5)
    local hd2 = (d.x - hx) ^ 2 + (d.z - hz) ^ 2
    if hd2 > 70 * 70 and (px - d.x) ^ 2 + (pz - d.z) ^ 2 > 50 * 50 then
        d.x, d.z = hx, hz; d.tx = nil                  -- daleko od statku a mimo dohled: je zpátky doma
    end
    d.wanderT = (d.wanderT or 0) - dt
    if not d.tx or d.wanderT <= 0 then
        -- nový cíl: kousek k pánovi, pokud je na dvoře, jinak náhodné místo u boudy; cesta nesmí vést přes překážku
        for _ = 1, 6 do
            local tx, tz
            local pd = sqrt((px - hx) ^ 2 + (pz - hz) ^ 2)
            if pd < M.DOG_ROAM + 6 and random() < 0.6 then
                local k = min(1, M.DOG_ROAM / max(pd, 0.01)) * (0.6 + random() * 0.3)
                tx, tz = hx + (px - hx) * k + (random() - 0.5) * 2, hz + (pz - hz) * k + (random() - 0.5) * 2
            else
                local a, r = random() * math.pi * 2, sqrt(random()) * M.DOG_ROAM
                tx, tz = hx + sin(a) * r, hz + cos(a) * r
            end
            local dx, dz = tx - d.x, tz - d.z
            local len = sqrt(dx * dx + dz * dz)
            local hit = len > 0.2 and physics.raycast(d.x, d.y + 0.45, d.z, dx / len, 0, dz / len, len + 0.5, d.id)
            if not (hit and hit.distance and hit.entity ~= player.body) then d.tx, d.tz = tx, tz; break end
        end
        d.tx, d.tz = d.tx or hx, d.tz or hz
        d.wanderT = 6 + random() * 10
        d.restT = 2 + random() * 4
    end
    local dx, dz = d.tx - d.x, d.tz - d.z
    local dist = sqrt(dx * dx + dz * dz)
    local speed = 0
    if dist > 0.4 then speed = hd2 > (M.DOG_ROAM + 8) ^ 2 and 3.0 or 1.1 end
    if speed > 0 then
        d.yaw = d.yaw + (((deg(atan(dx, dz))) - d.yaw + 540) % 360 - 180) * (1 - exp(-6 * dt))
        local step = min(dist, speed * dt)
        d.x, d.z = d.x + dx / dist * step, d.z + dz / dist * step
        d.idleT = 0
    else
        d.idleT = (d.idleT or 0) + dt
        if (px - d.x) ^ 2 + (pz - d.z) ^ 2 < 15 * 15 then
            local diff = (deg(atan(px - d.x, pz - d.z)) - d.yaw + 540) % 360 - 180
            d.yaw = d.yaw + diff * (1 - exp(-3 * dt))
        end
    end
    d.v = d.v + (speed - d.v) * (1 - exp(-8 * dt))
    d.y = world.Ground(d.x, d.z, max(feet, world.Height(d.x, d.z)) + 1.2)
    entity.set_position(d.id, d.x, d.y, d.z)
    entity.set_rotation(d.id, 0, d.yaw, 0)
    if d.happyT and d.happyT > 0 then d.happyT = d.happyT - dt; play(d, "Idle_Happy")
    elseif d.v > 2.2 then play(d, "Trot", d.v / M.DOG_REF.Trot)
    elseif d.v > 0.25 then play(d, "Walk", max(0.5, d.v / M.DOG_REF.Walk))
    elseif d.idleT > 9 then play(d, "Lie", 1, 0.8)
    elseif d.idleT > 3 then play(d, "Sit")
    else play(d, "Idle") end
    return true
end

local function updateDog(dt, driving, night)
    local d = M.dog
    if not d then return end
    local px, py, pz = player.Pos()
    local feet = py - 1.0
    -- v noci spí pes v boudě
    local dh = world.buildings and world.buildings.doghouse
    -- (pes, který jde s hráčem, jde spát, jen když je hráč v noci doma; jinak spí v boudě vždy)
    if night and dh and (not M.dogFollow or (not driving and (px - dh.x) ^ 2 + (pz - dh.z) ^ 2 < 45 * 45)) then
        local ix, iz = world.ToWorld("doghouse", 0, -0.05)
        local ox, oz = world.ToWorld("doghouse", 0, 1.6)
        local tx, tz = d.inKennel and ix or ox, d.inKennel and iz or oz
        local dx, dz = tx - d.x, tz - d.z
        local dist = sqrt(dx * dx + dz * dz)
        if dist > 0.15 then
            local sp = min(dist > 8 and 6.5 or 3.0, dist * 2 + 0.6)
            d.yaw = d.yaw + (((deg(atan(dx, dz))) - d.yaw + 540) % 360 - 180) * (1 - exp(-8 * dt))
            d.x, d.z = d.x + dx / dist * min(dist, sp * dt), d.z + dz / dist * min(dist, sp * dt)
            play(d, sp > 4.5 and "Run" or sp > 2.2 and "Trot" or "Walk")
        elseif not d.inKennel then d.inKennel = true
        else
            d.yaw = d.yaw + (((dh.yaw + 180) - d.yaw + 540) % 360 - 180) * (1 - exp(-3 * dt))
            play(d, "Lie", 1, 0.8)
        end
        d.y = dh.y + (d.inKennel and dist < 0.6 and 0.1 or 0)
        if not d.inKennel then d.y = world.Height(d.x, d.z) end
        entity.set_position(d.id, d.x, d.y, d.z)
        entity.set_rotation(d.id, 0, d.yaw, 0)
        d.sleeping = d.inKennel
        return
    end
    if d.inKennel then
        d.inKennel = nil; d.sleeping = nil
        d.x, d.z = world.ToWorld("doghouse", 0, 1.4)
    end
    if driving and M.dogFollow then
        -- čeká, sedí; když se stroj vzdálí, běží za ním jen kousek, pak sedí na místě
        d.waiting = true
        play(d, "Sit")
        return
    end
    local far2 = (d.x - px) ^ 2 + (d.z - pz) ^ 2
    if d.waiting and far2 > 40 * 40 then
        -- hráč vystoupil daleko: pes přiběhne (objeví se kousek za ním)
        local a = rad(player.facing + 160)
        d.x, d.z = px + sin(a) * 6, pz + cos(a) * 6
        M.log(M.DOG_NAME .. " přiběhl za tebou.", "#cfe3b8")
    end
    d.waiting = false
    if not M.dogFollow and dh and dogHome(d, dt, px, pz, feet) then return end
    -- rychlost hráče z posunu
    local ps = 0
    if d.lpx then ps = sqrt((px - d.lpx) ^ 2 + (pz - d.lpz) ^ 2) / max(dt, 1e-3) end
    d.lpx, d.lpz = px, pz
    d.ps = (d.ps or 0) + (ps - (d.ps or 0)) * (1 - exp(-4 * dt))
    local a = rad(player.facing - 125)
    local tx, tz = px + sin(a) * 2.0, pz + cos(a) * 2.0
    local dx, dz = tx - d.x, tz - d.z
    local dist = sqrt(dx * dx + dz * dz)
    local speed = 0
    if dist > 0.7 then speed = min(max(d.ps * 1.1, dist * 1.5), 10) end
    if speed > 0.05 then
        local want = deg(atan(dx, dz))
        local diff = (want - d.yaw + 540) % 360 - 180
        d.yaw = d.yaw + diff * (1 - exp(-8 * dt))
        local step = min(dist, speed * dt)
        d.x, d.z = d.x + dx / dist * step, d.z + dz / dist * step
        d.idleT = 0
    else
        d.idleT = (d.idleT or 0) + dt
        local want = deg(atan(px - d.x, pz - d.z))   -- kouká na pána
        local diff = (want - d.yaw + 540) % 360 - 180
        d.yaw = d.yaw + diff * (1 - exp(-3 * dt))
    end
    d.v = d.v + (speed - d.v) * (1 - exp(-8 * dt))
    d.y = world.Ground(d.x, d.z, feet + 1.2)
    entity.set_position(d.id, d.x, d.y, d.z)
    entity.set_rotation(d.id, 0, d.yaw, 0)
    if d.happyT and d.happyT > 0 then
        d.happyT = d.happyT - dt
        play(d, "Idle_Happy")
    elseif d.v > 5.5 then play(d, "Run", d.v / M.DOG_REF.Run)
    elseif d.v > 2.2 then play(d, "Trot", d.v / M.DOG_REF.Trot)
    elseif d.v > 0.25 then play(d, "Walk", max(0.5, d.v / M.DOG_REF.Walk))
    elseif d.idleT > 4 then play(d, "Sit")
    else play(d, "Idle") end
end

-- ------------------------------------------------------------------ kooperace: zvířata simuluje hostitel
M.Play = play
M.Spawn = spawn

-- host: stav zvířat pro ostatní hráče
function M.NetState()
    local out = {}
    for _, a in ipairs(M.list) do
        out[#out + 1] = { a.kind, math.floor(a.x * 10) / 10, math.floor(a.z * 10) / 10, math.floor(a.yaw), a.state,
                          math.floor(a.product * 10) / 10, a.hungry, math.floor((a.weight or 0) * 10) / 10 }
    end
    return out
end

-- klient: převzít stav od hostitele (seznam se přestaví, jen když se změnil počet nebo druhy)
function M.ApplyNet(list, fedDay)
    if type(list) ~= "table" then return end
    M.fedDay = tonumber(fedDay) or M.fedDay
    local same = #list == #M.list
    if same then for i, e in ipairs(list) do if M.list[i].kind ~= e[1] then same = false; break end end end
    if not same then
        for _, a in ipairs(M.list) do entity.destroy(a.id) end
        M.list = {}
        M.BuildPasture()
        M.BuildRun()
        for _, e in ipairs(list) do
            if M.Kinds[e[1]] then spawn(e[1], e[2], e[3], e[4], { product = e[6], hungry = e[7], weight = e[8] }) end
        end
    end
    for i, e in ipairs(list) do
        local a = M.list[i]
        if a then
            a.nx, a.nz, a.nyaw, a.state = e[2], e[3], e[4], e[5] or "idle"
            a.product, a.hungry = e[6] or a.product, e[7] or a.hungry
            if a.kind == "pig" and e[8] and math.abs((a.weight or 0) - e[8]) > 0.05 then
                a.weight = e[8]; a.scale = 0.75 + 0.25 * min(1, a.weight / 110)
                entity.set_scale(a.id, a.scale, a.scale, a.scale)
            end
        end
    end
end

-- klient: plynulý pohyb k poloze od hostitele
local function updateRemote(a, dt)
    if not a.nx then return end
    local dx, dz = a.nx - a.x, a.nz - a.z
    local d = sqrt(dx * dx + dz * dz)
    local k = 1 - exp(-3 * dt)
    if d > 8 then a.x, a.z = a.nx, a.nz else a.x, a.z = a.x + dx * k, a.z + dz * k end
    local diff = ((a.nyaw or a.yaw) - a.yaw + 540) % 360 - 180
    a.yaw = a.yaw + diff * k
    a.y = world.Height(a.x, a.z)
    entity.set_position(a.id, a.x, a.y, a.z)
    entity.set_rotation(a.id, 0, a.yaw, 0)
    if a.collectT then a.collectT = a.collectT - dt; if a.collectT <= 0 then a.collectT = nil end; play(a, "Idle"); return end
    setHidden(a, a.state == "roost")
    if a.state == "walk" then play(a, "Walk", max(0.6, min(1.4, d / 1.2)))
    elseif a.state == "graze" then play(a, "Graze")
    elseif a.state == "lie" then play(a, "Lie", 1, 1.2)
    else play(a, "Idle") end
end

-- pes hostitele u klienta
function M.ApplyDog(d)
    if not M.dog or type(d) ~= "table" then return end
    M.dog.nx, M.dog.nz, M.dog.nyaw, M.dog.nclip, M.dog.nspeed = d[1], d[2], d[3], d[4], d[5]
end

local function updateRemoteDog(dt)
    local d = M.dog
    if not d or not d.nx then return end
    local k = 1 - exp(-8 * dt)
    local dx, dz = d.nx - d.x, d.nz - d.z
    if dx * dx + dz * dz > 400 then d.x, d.z = d.nx, d.nz else d.x, d.z = d.x + dx * k, d.z + dz * k end
    d.yaw = d.yaw + (((d.nyaw or d.yaw) - d.yaw + 540) % 360 - 180) * k
    d.y = world.Height(d.x, d.z)
    entity.set_position(d.id, d.x, d.y, d.z)
    entity.set_rotation(d.id, 0, d.yaw, 0)
    if d.nclip then play(d, d.nclip, d.nspeed or 1) end
end

function M.Update(dt, tod, weather, driving)
    if M.remote then
        for _, a in ipairs(M.list) do updateRemote(a, dt) end
        updateRemoteDog(dt)
        return
    end
    local night = tod < 5.5 or tod > 21.0
    M.night = night
    local rain = (weather and weather.rain_now) or 0
    local px, _, pz = player.Pos()
    for _, a in ipairs(M.list) do
        local near = (a.x - px) ^ 2 + (a.z - pz) ^ 2 < 260 * 260
        updateAnimal(a, dt, night, rain, near, tod)
    end
    updateDog(dt, driving, night)
end

-- ------------------------------------------------------------------ uložení
function M.ClearAll()
    for _, a in ipairs(M.list) do entity.destroy(a.id) end
    M.list = {}
    if M.dog then entity.destroy(M.dog.id); M.dog = nil end
    M.fedDay = 0
end

function M.Serialize()
    local out = { fedDay = M.fedDay, list = {} }
    for _, a in ipairs(M.list) do
        out.list[#out.list + 1] = { kind = a.kind, x = a.x, z = a.z, yaw = a.yaw, product = a.product, hungry = a.hungry, weight = a.weight }
    end
    if M.dog then out.dog = { x = M.dog.x, z = M.dog.z, yaw = M.dog.yaw, follow = M.dogFollow and true or false } end
    return out
end

function M.Deserialize(d, px, pz)
    M.ClearAll()
    M.BuildPasture()
    M.BuildRun()
    if type(d) == "table" then
        M.fedDay = tonumber(d.fedDay) or 0
        for _, e in ipairs(d.list or {}) do
            if M.Kinds[e.kind] then
                local x, z = tonumber(e.x), tonumber(e.z)
                if not x or not inPasture(x, z, e.kind) then x, z = randomSpot(e.kind) end
                spawn(e.kind, x, z, tonumber(e.yaw) or 0, e)
            end
        end
    end
    M.dogFollow = type(d) == "table" and type(d.dog) == "table" and d.dog.follow == true
    if M.dogFollow or not (world.buildings and world.buildings.doghouse) then
        M.SpawnDog((px or 0) + 1.5, (pz or 0) + 1.5, 0)
    else
        local hx, hz = world.ToWorld("doghouse", 0, 2.5)
        M.SpawnDog(hx, hz, 0)
    end
end

-- start nové hry: pes a dvě kozy (ať je výběh od začátku živý)
function M.NewGame(px, pz)
    M.ClearAll()
    M.BuildPasture()
    M.BuildRun()
    for _ = 1, 2 do local x, z = randomSpot(); spawn("goat", x, z, random() * 360) end
    for _ = 1, 3 do local x, z = randomSpot("hen"); spawn("hen", x, z, random() * 360) end
    M.fedDay = 1
    M.dogFollow = false
    M.SpawnDog(px + 1.5, pz + 1.5, 0)
end

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- záložka Zvířata ve výkupně (lef/shop)
function M.DrawShopTab(TEXT, ACCENT, DIM)
    if ui.begin_list("##animals", -1, 470) then
        for _, kind in ipairs(M.ORDER) do
            local k = M.Kinds[kind]
            ui.label(k.full, TEXT); ui.same_line(); ui.label("  " .. items.Money(k.price), ACCENT)
            ui.text_wrapped(k.desc, DIM)
            if ui.button("Koupit##a" .. kind, 180, 40) then M.Buy(kind) end
            ui.same_line(); ui.label(string.format("  ve výběhu: %d", M.Count(kind)), DIM)
            ui.separator()
        end
        if #M.list > 0 then
            ui.label("Prodej zvířat (výkup živých zvířat)", ACCENT)
            for i, a in ipairs(M.list) do
                local info = a.kind == "pig" and string.format("%s, %.0f kg", a.k.name, a.weight) or a.k.name
                ui.label(info, TEXT); ui.same_line(); ui.label("  " .. items.Money(M.Value(a)), ACCENT); ui.same_line()
                if ui.button("Prodat##an" .. i, 130, 34) then M.Sell(a); break end
            end
        end
        ui.end_list()
    end
end

return M
