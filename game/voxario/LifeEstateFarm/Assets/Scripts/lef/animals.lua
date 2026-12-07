-- Hospodářská zvířata a pes (etapa 4). Modely: Quadruped Forge v enginu (tools/creatures/quadruped_forge.py –
-- kráva české strakaté, ovce, koza, prase, ovčácký pes; srst z vrstev, kostra a klipy chůze, pastvy, ležení, hlasu).
--   * výběh s plotem západně od stodoly, vrata ke dvoru; zvířata se pasou, chodí, v noci a v dešti leží
--   * nákup a prodej zvířat ve výkupně (záložka Zvířata), nové zvíře přivezou do výběhu
--   * krmení: jednou denně [E] u vrat výběhu – seno (nebo tráva) ze stodoly; v době růstu trávy se zvířata
--     z poloviny napasou sama. Nenakrmené zvíře nedává mléko ani vlnu a prase nepřibírá
--   * užitek: kráva a koza mléko (dojení [E] u zvířete), ovce vlna (stříhání, když je dost dlouhá),
--     prase přibírá a prodává se živé podle váhy; mléko a vlna se prodávají ve výkupně
--   * pes Rek: chodí s hráčem, sedne si, když stojíš, [E] pohladit; když jedeš strojem, počká a pak přiběhne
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
}
M.ORDER = { "cow", "goat", "sheep", "pig" }
M.DOG_REF = { Walk = 1.2, Trot = 3.0, Run = 8.5 }
M.DOG_NAME = "Rek"

local function inPasture(x, z)
    local p = M.PASTURE
    return x > p[1] + 1.5 and x < p[3] - 1.5 and z > p[2] + 1.5 and z < p[4] - 1.5
end

local function randomSpot()
    local p = M.PASTURE
    return p[1] + 3 + random() * (p[3] - p[1] - 6), p[2] + 3 + random() * (p[4] - p[2] - 6)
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
        M.log(string.format("Koupeno: %s za %s. Přivezou ji do výběhu u stodoly.", k.full, items.Money(k.price)), "#e9c46a")
        return
    end
    local x, z = randomSpot()
    spawn(kind, x, z, random() * 360)
    M.log(string.format("Koupeno: %s za %s. Přivezli ji do výběhu u stodoly.", k.full, items.Money(k.price)), "#e9c46a")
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
            if a.k.product then a.product = min(a.k.max, a.product + a.k.per) end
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

-- prompt [E] pro hlavní smyčku
function M.Interaction(day)
    local px, _, pz = player.Pos()
    if (px - M.GATE[1]) ^ 2 + (pz - M.GATE[2]) ^ 2 < 3.2 * 3.2 and #M.list > 0 then
        if M.fedDay < day then
            return string.format("[E] Nakrmit zvířata (%.0f kg sena ze stodoly)", M.FeedNeed()), function() M.Feed(day) end
        end
    end
    local a = M.Nearest(2.4)
    if a then
        if a.k.product and a.product >= (a.k.min or 0.5) then
            return string.format("[E] %s: %s (%.1f %s)", a.k.verb, a.k.name:lower(), a.product, items.Defs[a.k.product].unit),
                function() M.Collect(a) end
        end
        local info = a.kind == "pig" and string.format("%s, %.0f kg", a.k.name, a.weight) or a.k.name
        return info .. (a.hungry > 0 and " – má hlad" or (a.k.product and " – užitek zítra" or "")), nil
    end
    if M.dog and (M.dog.x - px) ^ 2 + (M.dog.z - pz) ^ 2 < 2.2 * 2.2 then
        return "[E] Pohladit psa " .. M.DOG_NAME, function()
            M.dog.happyT = 3.5
            M.log(M.DOG_NAME .. " vrtí ocasem.", "#cfe3b8")
        end
    end
end

-- chování ve výběhu: pastva, stání, chůze k novému místu, v noci a v dešti ležení
local function think(a, night, rain)
    a.timer = 3 + random() * 7
    if night or (rain > 0.4 and random() < 0.6) then
        a.state = "lie"; a.timer = 20 + random() * 30
        return
    end
    local r = random()
    if r < 0.45 then a.state = "graze"
    elseif r < 0.65 then a.state = "idle"
    else
        a.state = "walk"
        a.tx, a.tz = randomSpot()
        a.timer = 30
    end
end

local function updateAnimal(a, dt, night, rain, near)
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
        if d < 0.6 then a.state = "graze"; a.timer = 4 + random() * 6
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
            local r = 1.6
            if d2 < r * r and d2 > 1e-4 then
                local d = sqrt(d2)
                a.x, a.z = a.x + dx / d * (r - d) * 0.5, a.z + dz / d * (r - d) * 0.5
            end
        end
    end
    local p = M.PASTURE
    a.x = max(p[1] + 1.5, min(p[3] - 1.5, a.x))
    a.z = max(p[2] + 1.5, min(p[4] - 1.5, a.z))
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

local function updateDog(dt, driving)
    local d = M.dog
    if not d then return end
    local px, py, pz = player.Pos()
    local feet = py - 1.0
    if driving then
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
    local rain = (weather and weather.rain_now) or 0
    local px, _, pz = player.Pos()
    for _, a in ipairs(M.list) do
        local near = (a.x - px) ^ 2 + (a.z - pz) ^ 2 < 260 * 260
        updateAnimal(a, dt, night, rain, near)
    end
    updateDog(dt, driving)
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
    if M.dog then out.dog = { x = M.dog.x, z = M.dog.z, yaw = M.dog.yaw } end
    return out
end

function M.Deserialize(d, px, pz)
    M.ClearAll()
    M.BuildPasture()
    if type(d) == "table" then
        M.fedDay = tonumber(d.fedDay) or 0
        for _, e in ipairs(d.list or {}) do
            if M.Kinds[e.kind] then
                local x, z = tonumber(e.x), tonumber(e.z)
                if not x or not inPasture(x, z) then x, z = randomSpot() end
                spawn(e.kind, x, z, tonumber(e.yaw) or 0, e)
            end
        end
    end
    M.SpawnDog((px or 0) + 1.5, (pz or 0) + 1.5, 0)
end

-- start nové hry: pes a dvě kozy (ať je výběh od začátku živý)
function M.NewGame(px, pz)
    M.ClearAll()
    M.BuildPasture()
    for _ = 1, 2 do local x, z = randomSpot(); spawn("goat", x, z, random() * 360) end
    M.fedDay = 1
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
