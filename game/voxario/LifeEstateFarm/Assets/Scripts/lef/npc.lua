-- Vesnice a sousedé (etapa 6): obyvatelé Lipové s vlastním domem, prací a denním programem.
--   Poloha každého souseda se počítá jen z denní doby (a počasí) – v kooperaci tedy u obou hráčů
--   chodí stejně bez posílání dat. Ráno odchází do práce, odpoledne nakupuje nebo sedí na lavičce,
--   večer jde do hospody U Lípy, v noci spí doma (v okně svítí, dokud nejde spát).
--   [E] u souseda = rozhovor; sousedé nabízejí drobné zakázky (seno, mléko, nákup), za které platí
--   a víc se s tebou kamarádí. V hospodě se dá objednat u výčepu (na místě nebo s sebou).
local world = require("lef.world")
local items = require("lef.items")
local inventory = require("lef.inventory")
local needs = require("lef.needs")
local farm = require("lef.farm")
local M = { list = {}, lights = {}, rel = {}, jobs = {}, talked = {}, talk = nil, pubOpen = false }
local ACCENT, TEXT, DIM, GOOD = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd38a"
local sin, cos, rad, deg, atan, sqrt, floor = math.sin, math.cos, math.rad, math.deg, math.atan, math.sqrt, math.floor

M.WALK = 1.35                    -- m/s
M.HOURS_PER_SEC = 24 / (48 * 60) -- herní hodiny za reálnou sekundu (den = 48 min)

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- ------------------------------------------------------------------ místa ve vesnici
-- spot = kde soused stojí/sedí (místní souřadnice budovy), path = body od ulice ke spotu (venkovní mají out = true),
-- yaw = natočení vůči budově (0 = k přední straně), pose = hidden | sit | stand | look, floor = výška podlahy nad budovou
local PLACES = {}
local function place(key, bld, spot, path, opts)
    opts = opts or {}
    PLACES[key] = { key = key, bld = bld, spot = spot, path = path or {}, yaw = opts.yaw or 0, pose = opts.pose or "stand",
                    floor = opts.floor, light = opts.light }
end
for i = 1, 7 do
    local b = "dum_" .. i
    place("home" .. i, b, { 0, 2.6 }, { { 0, 6.2, out = true }, { 0, 4.6, out = true } }, { pose = "hidden", floor = 0.35 })
    place("bench" .. i, b, { 2.6, 4.75 }, { { 2.6, 6.4, out = true } }, { pose = "sit", floor = 0.0 })
    place("bench" .. i .. "b", b, { 3.3, 4.75 }, { { 3.3, 6.4, out = true } }, { pose = "sit", floor = 0.0 })
    place("garden" .. i, b, { -3.6, 6.6 }, { { -3.6, 7.6, out = true } }, { pose = "look" })
end
place("pub_bar", "pub", { 4.2, -3.75 }, { { 0, 10.6, out = true }, { 0, 6.2, out = true }, { 0, 4.2 }, { 1.0, -1.0 }, { 1.0, -3.75 } },
    { floor = 0.3 })
place("pub_back", "pub", { 6.5, -4.3 }, { { 0, 10.6, out = true }, { 0, 6.2, out = true }, { 0, 4.2 }, { 7.0, 0.0 } },
    { pose = "hidden", floor = 0.3 })
place("shop_counter", "shop", { -1.9, 2.5 }, { { -2.0, 7.2, out = true }, { -2.0, 5.8, out = true }, { -2.0, 3.6 } },
    { yaw = 180, floor = 0.3 })
place("shop_counter2", "shop", { -0.9, 2.9 }, { { -2.0, 7.2, out = true }, { -2.0, 5.8, out = true }, { -1.2, 3.8 } },
    { yaw = 200, floor = 0.3 })
place("bank_clerk", "bank", { -0.6, -1.7 }, { { 0, 7.0, out = true }, { 0, 5.8, out = true }, { 0, 3.5 }, { 4.2, 2.0 }, { 4.2, -1.7 } },
    { pose = "sit", floor = 0.3 })
place("dealer_yard", "dealer", { 2.5, 11.5 }, { { 2.5, 19.0, out = true } }, { pose = "look" })
place("dealer_yard2", "dealer", { -6.0, 12.0 }, { { -6.0, 19.0, out = true } }, { yaw = 160, pose = "look" })
-- pivní sety na předzahrádce (lavice blíž k hospodě sedí čelem ke stolu, druhá zády k ulici)
local OUT = { { -5.4, 7.22, 0 }, { -4.6, 8.57, 180 }, { -1.9, 7.22, 0 }, { -1.1, 8.57, 180 }, { 3.1, 7.22, 0 }, { 3.9, 8.57, 180 } }
local IN = { { -5.6, -3.3, 0 }, { -5.6, 2.1, 180 }, { -2.2, -3.3, 0 }, { -2.2, 2.1, 180 }, { 2.6, 0.7, 0 }, { 5.6, 2.1, 180 } }
for i = 1, 6 do
    local o, n = OUT[i], IN[i]
    place("pub_out" .. i, "pub", { o[1], o[2] }, { { o[1], 10.6, out = true } }, { yaw = o[3], pose = "sit", floor = 0.12 })
    place("pub_in" .. i, "pub", { n[1], n[2] }, { { 0, 10.6, out = true }, { 0, 6.2, out = true }, { 0, 4.2 }, { n[1], n[2] > 0 and 3.6 or 0.2 } },
        { yaw = n[3], pose = "sit", floor = 0.3 })
end

-- ------------------------------------------------------------------ obyvatelé
-- program: { hodina, místo } – od té hodiny soused jde na místo a zůstane tam do další položky
-- "pub" = místo v hospodě (venku za hezkého počasí, jinak uvnitř), číslo = stůl
M.People = {
    { id = "josef", name = "Josef Dvořák", model = "man_casual", h = 1.74, home = 1, job = "hay",
      about = "Výměnkář. Celý život hospodařil na statku za řekou, teď radí všem, kdy se má sekat.",
      plan = { { 0, "home1" }, { 8, "bench1" }, { 11, "shop_counter" }, { 11.8, "bench1" }, { 17.5, "pub", 1 }, { 21.5, "home1" } } },
    { id = "vera", name = "Věra Dvořáková", model = "woman_work", h = 1.63, home = 1, job = "milk",
      about = "Pracuje na přepážce ve venkovské bance. Josefova žena, peče nejlepší koláče ve vsi.",
      plan = { { 0, "home1" }, { 7.4, "bank_clerk" }, { 16, "shop_counter2" }, { 16.7, "bench1b" }, { 20.5, "home1" } } },
    { id = "petr", name = "Petr Horák", model = "man_work", h = 1.82, home = 2, job = "hay",
      about = "Mechanik v prodejně strojů. Ví o traktorech všechno a rád to každému poví.",
      plan = { { 0, "home2" }, { 6.8, "dealer_yard" }, { 15.5, "home2" }, { 19, "pub", 3 }, { 22.5, "home2" } } },
    { id = "lenka", name = "Lenka Horáková", model = "woman_casual", h = 1.66, home = 2, job = "goods",
      about = "Zahradnice. Na zahradě pěstuje rajčata, papriky a nejvyšší slunečnice v okrese.",
      plan = { { 0, "home2" }, { 8.5, "garden2" }, { 10, "shop_counter" }, { 10.7, "bench2" }, { 13, "home2" }, { 15, "pub", 4 },
               { 16.8, "garden2" }, { 19, "home2" } } },
    { id = "anna", name = "Anna Kučerová", model = "woman_casual", h = 1.70, home = 3, job = "milk",
      about = "Učitelka z místní školy. Po vyučování chodí s kamarádkami na kofolu.",
      plan = { { 0, "home3" }, { 7.2, "garden3" }, { 8, "shop_counter2" }, { 8.6, "home3" }, { 14, "pub", 6 }, { 16.5, "home3" } } },
    { id = "tomas", name = "Tomáš Malý", model = "man_casual", h = 1.86, home = 4, job = "goods",
      about = "Mladý brigádník, pomáhá v prodejně strojů a šetří na vlastní traktor.",
      plan = { { 0, "home4" }, { 10, "dealer_yard2" }, { 13, "shop_counter2" }, { 13.6, "bench4" }, { 17, "pub", 5 }, { 23, "home4" } } },
    { id = "jiri", name = "Jiří Svoboda", model = "man_work", h = 1.78, home = 6, job = "hay",
      about = "Chová koně a ovce na pastvině za vsí. Seno potřebuje pořád.",
      plan = { { 0, "home6" }, { 5.8, "garden6" }, { 6.6, "dealer_yard2" }, { 9, "garden6" }, { 14, "home6" }, { 18, "pub", 2 },
               { 22, "home6" } } },
    { id = "bozena", name = "Božena Svobodová", model = "woman_casual", h = 1.60, home = 7, job = "goods",
      about = "Babička z č. p. 7. Ví o každém ve vsi všechno a nikdy nezapomene na narozeniny.",
      plan = { { 0, "home7" }, { 8.5, "bench7" }, { 11.5, "shop_counter" }, { 12.2, "home7" }, { 14, "bench7" }, { 18, "home7" } } },
    { id = "karel", name = "Karel Lípa", model = "man_casual", h = 1.80, home = nil, job = nil, publican = true,
      about = "Hostinský U Lípy. Čepuje od půl desáté ráno do půl dvanácté v noci.",
      plan = { { 0, "pub_back" }, { 9.5, "pub_bar" }, { 23.5, "pub_back" } } },
}
local MODELS = { man_casual = "Models/people/man_casual.glb", man_work = "Models/people/man_work.glb",
                 woman_casual = "Models/people/woman_casual.glb", woman_work = "Models/people/woman_work.glb" }

-- ------------------------------------------------------------------ geometrie
local function roadZ(x)
    local r = world.Layout.road
    for i = 1, #r - 1 do
        local a, b = r[i], r[i + 1]
        if x >= a[1] and x <= b[1] then return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1]) end
    end
    return 80
end

local function bldYaw(id) return world.buildings[id] and world.buildings[id].yaw or 0 end

-- místo -> body cesty ve světových souřadnicích (od ulice ke spotu) + yaw + výška
local function resolve(key, k)
    local p = PLACES[key]
    local pts = {}
    for _, q in ipairs(p.path) do
        local x, z = world.ToWorld(p.bld, q[1], q[2])
        pts[#pts + 1] = { x, z, out = q.out }
    end
    local sx, sz, b = world.ToWorld(p.bld, p.spot[1], p.spot[2])
    pts[#pts + 1] = { sx, sz }
    local street = pts[1]
    local side = street[2] < roadZ(street[1]) and -5.8 or 5.8
    return { place = p, pts = pts, street = { street[1], roadZ(street[1]) + side }, yaw = (b.yaw + p.yaw) % 360,
             y = p.floor and b.y + p.floor or nil, bld = p.bld }
end

-- hezky = venku na předzahrádce; v dešti, zimě nebo pozdě večer uvnitř
function M.Indoor(tod, w, temp)
    w = w or {}
    return (w.rain or 0) > 0.15 or (w.snow or 0) > 0.1 or (temp or 15) < 9 or tod >= 21.0 or tod < 6
end

local function placeKey(entry, indoor)
    if entry[2] == "pub" then return (indoor and "pub_in" or "pub_out") .. (entry[3] or 1) end
    return entry[2]
end

-- body cesty z místa A na místo B (stejná budova = jen uvnitř, jinak přes ulici)
local function route(A, B)
    local pts = {}
    if A.bld == B.bld then
        for i = #A.pts, 1, -1 do if not A.pts[i].out then pts[#pts + 1] = A.pts[i] end end
        for _, q in ipairs(B.pts) do if not q.out then pts[#pts + 1] = q end end
        if #pts == 0 then pts = { A.pts[#A.pts], B.pts[#B.pts] } end
        return pts
    end
    for i = #A.pts, 1, -1 do pts[#pts + 1] = A.pts[i] end
    pts[#pts + 1] = A.street
    pts[#pts + 1] = B.street
    for _, q in ipairs(B.pts) do pts[#pts + 1] = q end
    return pts
end

local function pathLength(pts)
    local L = 0
    for i = 2, #pts do
        local dx, dz = pts[i][1] - pts[i - 1][1], pts[i][2] - pts[i - 1][2]
        L = L + sqrt(dx * dx + dz * dz)
    end
    return L
end

local function along(pts, s)
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        local dx, dz = b[1] - a[1], b[2] - a[2]
        local l = sqrt(dx * dx + dz * dz)
        if s <= l and l > 1e-4 then
            local t = s / l
            return a[1] + dx * t, a[2] + dz * t, deg(atan(dx, dz)), i
        end
        s = s - l
    end
    local a, b = pts[#pts - 1] or pts[#pts], pts[#pts]
    return b[1], b[2], deg(atan(b[1] - a[1], b[2] - a[2])), #pts
end

-- kde soused je v danou denní dobu: x, z, yaw, stav ("walk" / pose místa), cíl
function M.StateAt(p, tod, indoor)
    local plan = p.plan
    local cur = #plan
    for i = 1, #plan do if plan[i][1] <= tod then cur = i end end
    local prev = cur > 1 and cur - 1 or #plan
    local elapsed = (tod - plan[cur][1]) % 24
    local B = resolve(placeKey(plan[cur], indoor), p)
    local A = resolve(placeKey(plan[prev], indoor), p)
    local pts = route(A, B)
    local L = pathLength(pts)
    local walked = elapsed / M.HOURS_PER_SEC * M.WALK
    if walked < L then
        local x, z, yaw, seg = along(pts, walked)
        -- uvnitř budovy (body bez out za ulicí) chodí po podlaze
        local onFloor = nil
        local q = pts[seg]
        if q and not q.out and q ~= A.street and q ~= B.street then
            local tgt = (seg > #pts - #B.pts) and B or A
            onFloor = tgt.y
        end
        return x, z, yaw, "walk", B, onFloor
    end
    return B.pts[#B.pts][1], B.pts[#B.pts][2], B.yaw, B.place.pose, B, B.y
end

-- ------------------------------------------------------------------ entity
function M.Spawn()
    M.Destroy()
    for i, p in ipairs(M.People) do
        local e = { p = p, idx = i }
        local x, z = world.ToWorld(p.home and ("dum_" .. p.home) or "pub", 0, 6)
        e.id = _G.world.spawn(MODELS[p.model], x, world.Height(x, z), z, { fit = p.h, name = p.name })
        e.x, e.z, e.yaw, e.y = x, z, 0, world.Height(x, z)
        M.list[#M.list + 1] = e
    end
    -- světla v domech a lampy nad vchody, v hospodě (jen večer a v noci)
    for i = 1, 7 do
        local x, z, b = world.ToWorld("dum_" .. i, -3.0, 0.5)
        M.lights[#M.lights + 1] = _G.world.spawn("light", x, b.y + 2.7, z,
            { light = { color = { 1.0, 0.8, 0.58 }, intensity = 8, range = 6.5, night_only = true } })
        x, z = world.ToWorld("dum_" .. i, 0.9, 4.7)
        M.lights[#M.lights + 1] = _G.world.spawn("light", x, b.y + 2.6, z,
            { light = { color = { 1.0, 0.76, 0.48 }, intensity = 7, range = 6, night_only = true } })
    end
    for _, q in ipairs({ { -3.6, -0.6, 3.3 }, { 3.8, -1.2, 3.3 }, { 0.0, 7.9, 3.0 } }) do
        local x, z, b = world.ToWorld("pub", q[1], q[2])
        M.lights[#M.lights + 1] = _G.world.spawn("light", x, b.y + q[3], z,
            { light = { color = { 1.0, 0.78, 0.52 }, intensity = 11, range = 9, night_only = true } })
    end
end

function M.Destroy()
    for _, e in ipairs(M.list) do if e.id then entity.destroy(e.id) end end
    for _, l in ipairs(M.lights) do if l then entity.destroy(l) end end
    M.list, M.lights = {}, {}
    M.talk, M.pubOpen = nil, false
end

local function play(e, clip, loop)
    if e.anim == clip then return end
    e.anim = clip
    anim.play(e.id, clip, 0.3, loop ~= false)
end

local function angleLerp(a, b, t)
    local d = (b - a + 540) % 360 - 180
    return a + d * t
end

-- px, pz = poloha hráče (sousedé daleko od hráče se jen přesunou bez animace)
function M.Update(dt, tod, weather, temp, px, pz)
    if #M.list == 0 then return end
    M.tod = tod
    local indoor = M.Indoor(tod, weather, temp)
    for _, e in ipairs(M.list) do
        local x, z, yaw, state, B, floorY = M.StateAt(e.p, tod, indoor)
        e.state, e.at = state, B
        local hidden = state == "hidden"
        if hidden ~= e.hidden then entity.set_visible(e.id, not hidden); e.hidden = hidden end
        if not hidden then
            local y = floorY or world.Height(x, z)
            if M.talk == e and px then
                yaw = deg(atan(px - e.x, pz - e.z))
                state = "talk"
            end
            local dx, dz = x - (e.x or x), z - (e.z or z)
            if dx * dx + dz * dz > 25 then e.yaw = yaw else e.yaw = angleLerp(e.yaw or yaw, yaw, math.min(1, dt * 5)) end
            e.x, e.y, e.z = x, y, z
            entity.set_position(e.id, x, y, z)
            entity.set_rotation(e.id, 0, e.yaw, 0)
            if state == "walk" then play(e, "Farm_Walk")
            elseif state == "sit" then play(e, "Sit_Chair_Idle")
            elseif state == "talk" then play(e, (floor(game.time() / 3) % 2 == 0) and "Talking_A" or "Talking_B")
            elseif state == "look" then play(e, "Idle_LookAround")
            else play(e, "Farm_Idle") end
        end
    end
    if M.talk and px then
        local dx, dz = M.talk.x - px, M.talk.z - pz
        if M.talk.hidden or dx * dx + dz * dz > 16 then M.talk = nil end
    end
    M.UpdateFaces(px, pz)
end

-- ------------------------------------------------------------------ mimika (engine 1.46+: API face)
--   Soused v rozhovoru mluví (pohyb úst podle hlásek), dívá se na hráče a podle vztahu se usmívá.
--   Sousedé poblíž hráče se po něm ohlédnou očima. Starší engine bez API face: nic se neděje.
local function faceApi() return rawget(_G, "face") end
local function playerView()
    local pl = package.loaded["lef.player"]
    return pl and pl.view
end

function M.UpdateFaces(px, pz)
    local face = faceApi()
    if not face or not px then return end
    local view = playerView()
    for _, e in ipairs(M.list) do
        if e.id and not e.hidden then
            local dx, dz = e.x - px, e.z - pz
            local near = dx * dx + dz * dz < 36 and e.state ~= "walk"
            local talking = M.talk == e
            local look = (talking or near) and view or nil
            if look ~= e.faceLook then
                face.look_at(e.id, look)
                e.faceLook = look
            end
            local mood = "neutral"
            if talking then
                local r = M.rel[e.p.id] or 0
                mood = r >= 25 and "smile" or "neutral"
            end
            if mood ~= e.faceMood then
                face.expression(e.id, mood, mood == "smile" and 0.55 or 1.0, 0.6)
                e.faceMood = mood
            end
            if talking then
                local text = M.shownText
                if text and text ~= e.saidText then
                    face.stop(e.id)
                    face.say(e.id, text)
                    e.saidText = text
                end
            elseif e.saidText then
                face.stop(e.id)
                e.saidText = nil
            end
        end
    end
end

function M.Nearest(px, pz, r)
    local best, bd = nil, r * r
    for _, e in ipairs(M.list) do
        if not e.hidden then
            local dx, dz = e.x - px, e.z - pz
            local d = dx * dx + dz * dz
            if d < bd then best, bd = e, d end
        end
    end
    return best
end

function M.ByName(id)
    for _, e in ipairs(M.list) do if e.p.id == id then return e end end
end

-- ------------------------------------------------------------------ zakázky
local function hash(a, b)
    local h = (a * 73856093 + b * 19349663) % 1000003
    return h / 1000003
end

M.JOB_TEXT = {
    hay = { item = "hay", n = { 40, 60, 80, 120 }, mult = 2.3,
            ask = "Došlo mi seno pro zvířata. Nepřivezl bys mi %s?", done = "Výborně, to mi vystačí na celý týden!" },
    milk = { item = "milk", n = { 4, 6, 8, 10 }, mult = 2.0,
             ask = "Potřebovala bych %s čerstvého mléka na koláče. Přineseš?", done = "Děkuju, z toho bude buchet pro celou ves." },
    goods = { items = { "bread", "sausage", "beer", "apple", "coffee", "cola" }, n = { 1, 2, 2, 3 }, mult = 1.6, tip = 2.0,
              ask = "Nohy už mě tak neposlouchají. Skočil bys mi do obchodu pro %s?", done = "Ty jsi poklad. Tady máš i něco navíc." },
}

-- nabídka zakázky na daný den (deterministicky – stejná pro oba hráče v kooperaci)
function M.Offer(e, day)
    local p = e.p
    if not p.job then return nil end
    if hash(day, e.idx * 7 + 3) > 0.6 then return nil end
    local J = M.JOB_TEXT[p.job]
    local n = J.n[1 + floor(hash(day, e.idx * 11 + 5) * #J.n) % #J.n]
    local item = J.item or J.items[1 + floor(hash(day, e.idx * 13 + 1) * #J.items) % #J.items]
    local d = items.Defs[item]
    local value = (J.item and d.sell or d.price) * n * J.mult + (J.tip or 0)
    local unit = d.unit and (" " .. d.unit) or " ks"
    local what = string.format("%g%s – %s", n, unit, d.name:lower())
    return { npc = p.id, item = item, n = n, reward = math.floor(value * 10 + 0.5) / 10, day = day, what = what,
             ask = string.format(J.ask, what), done = J.done }
end

-- kolik má hráč daného zboží (u sena a trávy i v kolečku / na vleku poblíž)
local function have(item)
    local n = inventory.Count(item)
    if item == "hay" or item == "grass" then
        local c = farm.NearContainer(18)
        if c then n = n + (c.box[item] or 0) end
    end
    return n
end

local function take(item, n)
    local inInv = math.min(inventory.Count(item), n)
    if inInv > 0 then inventory.Remove(item, inInv) end
    n = n - inInv
    if n > 0.001 and (item == "hay" or item == "grass") then
        local c = farm.NearContainer(18)
        if c then
            c.box[item] = math.max(0, (c.box[item] or 0) - n)
            if c.Changed then c.Changed() end
        end
    end
end

function M.Deliver(e, day)
    local j = M.jobs[e.p.id]
    if not j then return false end
    if have(j.item) + 0.01 < j.n then
        M.log(string.format("Ještě nemáš %s.", j.what), "#ffb27a")
        return false
    end
    take(j.item, j.n)
    M.addMoney(j.reward)
    M.jobs[e.p.id] = nil
    M.rel[e.p.id] = math.min(100, (M.rel[e.p.id] or 0) + 8)
    M.doneDay = M.doneDay or {}
    M.doneDay[e.p.id] = day
    M.log(string.format("%s: „%s“ (+%s)", e.p.name, j.done, items.Money(j.reward)), ACCENT)
    return true
end

-- ------------------------------------------------------------------ rozhovor
local GREET_NEW = { "Dobrý den. Vy jste ten nový ze statku, že jo?", "Á, soused ze statku! Vítejte v Lipové.",
                    "Dobrý den. Prý jste koupil ten starý statek u lesa." }
local GREET_FRIEND = { "Nazdar, sousede! Jak se daří na statku?", "Ahoj! Zrovna jsem na tebe myslel.", "Čau! Co tráva, roste?" }
local function weatherLine(w, tod, temp)
    w = w or {}
    if (w.rain or 0) > 0.3 then return "Tohle počasí… Seno dneska nesuš, to by ti zplesnivělo." end
    if (w.snow_cover or 0) > 0.3 then return "Sněhu napadlo, co? Zvířata teď potřebují hodně sena." end
    if (temp or 15) > 25 then return "To je ale vedro. Ideální na sušení sena – a večer na pivo." end
    if tod < 9 then return "Ráno je nejlepší sekat, dokud je chládek." end
    if tod > 19 then return "Večer patří hospodě. Karel tam dneska čepuje." end
    return "Hezký den na práci venku. Jen se nepředři."
end

function M.Interaction(px, pz, day)
    if M.talk or M.pubOpen then return nil end
    if world.buildings.pub then
        local x, z = world.ToWorld("pub", 4.2, -1.9)
        local dx, dz = px - x, pz - z
        if dx * dx + dz * dz < 2.4 * 2.4 then
            if M.PubIsOpen() then return "[E] Výčep – objednat", function() M.pubOpen = true end end
            return "Hospoda má zavřeno (otevírá v 9:30)", nil
        end
    end
    local e = M.Nearest(px, pz, 2.2)
    if e then
        return "[E] Promluvit: " .. e.p.name, function() M.Talk(e, day) end
    end
end

function M.PubIsOpen()
    local k = M.ByName("karel")
    return k and k.state ~= "hidden" and k.state ~= "walk"
end

function M.Talk(e, day)
    M.talk = e
    M.talkDay = day
    M.line = nil
    local r = M.rel[e.p.id] or 0
    local pool = r >= 25 and GREET_FRIEND or GREET_NEW
    M.greet = pool[1 + (day + e.idx) % #pool]
    if M.talked[e.p.id] ~= day then
        M.talked[e.p.id] = day
        M.rel[e.p.id] = math.min(100, r + 2)
    end
end

function M.Close() M.talk = nil; M.pubOpen = false end
function M.IsOpen() return M.talk ~= nil or M.pubOpen end

local function relText(r)
    if r >= 60 then return "přítel", GOOD end
    if r >= 25 then return "dobrý soused", "#cfe3b8" end
    if r >= 8 then return "známý", TEXT end
    return "cizí", DIM
end

function M.DrawTalk(w, temp)
    local e = M.talk
    if not e then return end
    local sw, sh = ui.screen()
    local W, H = 760, 430
    local x, y = sw - W - 40, sh * 0.5 - H / 2
    ui.rect(x, y, W, H, "#0f1411f2", 12)
    ui.window("Rozhovor##npc", x + 18, y + 14, W - 36, H - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 22 }, function()
        local rt, rc = relText(M.rel[e.p.id] or 0)
        ui.font("h2"); ui.label(e.p.name, ACCENT); ui.pop_font()
        ui.same_line(); ui.label("   " .. rt, rc)
        ui.text_wrapped(e.p.about, DIM)
        ui.spacing()
        M.shownText = M.line or (M.greet .. " " .. weatherLine(w, M.tod or 12, temp))
        ui.text_wrapped("„" .. M.shownText .. "“", TEXT)
        ui.spacing()
        local day = M.talkDay or 1
        local j = M.jobs[e.p.id]
        if j then
            local ok = have(j.item) + 0.01 >= j.n
            ui.label(string.format("Zakázka: %s  (odměna %s)", j.what, items.Money(j.reward)), ok and GOOD or TEXT)
            if ui.button(ok and "Předat" or "Předat (nemáš dost)", 300, 42) then
                if M.Deliver(e, day) then M.line = M.JOB_TEXT[e.p.job].done end
            end
            ui.same_line()
            if ui.button("Zrušit zakázku", 220, 42) then
                M.jobs[e.p.id] = nil
                M.rel[e.p.id] = math.max(0, (M.rel[e.p.id] or 0) - 3)
                M.line = "No nic, tak to zkusím jinak."
            end
        else
            local o = (M.doneDay or {})[e.p.id] ~= day and M.Offer(e, day)
            if o then
                ui.label(string.format("Nabízí zakázku: %s – odměna %s", o.what, items.Money(o.reward)), ACCENT)
                if ui.button("Vezmu to", 220, 42) then
                    M.jobs[e.p.id] = o
                    M.line = o.ask .. " Odměnu ti dám, až to přineseš."
                    M.log(string.format("Nová zakázka od %s: %s.", e.p.name, o.what), "#cfe3b8")
                end
                ui.same_line()
                if not M.line then M.line = o.ask end
            end
        end
        if ui.button("Na shledanou (Esc)", 260, 42) then M.Close() end
    end)
end

-- ------------------------------------------------------------------ hospoda
M.PUB = {
    here = { "tap_beer", "tap_lemonade", "slivovice", "goulash", "toast", "pickled_sausage" },
    takeaway = { "beer", "wine", "sausage", "cigarettes" },
}

function M.DrawPub()
    if not M.pubOpen then return end
    local sw, sh = ui.screen()
    local W, H = 780, 640
    local x, y = sw / 2 - W / 2, sh / 2 - H / 2
    ui.fade(0.4, "#000000")
    ui.rect(x, y, W, H, "#120f0cf4", 12)
    ui.window("Hospoda##npc", x + 18, y + 14, W - 36, H - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 22 }, function()
        ui.font("h1"); ui.label("Hospoda U Lípy", ACCENT); ui.pop_font()
        ui.label("Peníze: " .. items.Money(M.getMoney()) .. "     Hostinský Karel: „Co to bude?“", TEXT)
        if ui.begin_list("##pub", -1, 440) then
            ui.label("Na místě", ACCENT)
            for _, id in ipairs(M.PUB.here) do
                local d = items.Defs[id]
                ui.label(d.name .. "  ", TEXT); ui.same_line(); ui.label(items.Money(d.price), ACCENT)
                ui.text_wrapped(d.desc or "", DIM)
                if ui.button("Objednat##" .. id, 180, 36) then
                    if M.getMoney() < d.price then M.log("Na to nemáš peníze.")
                    else
                        M.addMoney(-d.price)
                        local t = needs.Consume(id)
                        M.log(t or ("Objednáno: " .. d.name))
                        if d.alcohol and needs.alcohol > 0.5 then M.log("Karel: „Hlavně pak neřiď, jo?“", "#ffb27a") end
                    end
                end
                ui.separator()
            end
            ui.label("S sebou", ACCENT)
            for _, id in ipairs(M.PUB.takeaway) do
                local d = items.Defs[id]
                local price = d.price * 1.2
                ui.label(d.name .. "  ", TEXT); ui.same_line(); ui.label(items.Money(price), ACCENT)
                if ui.button("Koupit##pub" .. id, 180, 36) then
                    if M.getMoney() < price then M.log("Na to nemáš peníze.")
                    elseif inventory.Add(id, d.uses or 1) > 0 then M.log("Inventář je plný.")
                    else M.addMoney(-price); M.log("Koupeno s sebou: " .. d.name) end
                end
                ui.separator()
            end
            ui.end_list()
        end
        ui.label("Alkohol a cigarety jen pro dospělé. S alkoholem nejezdi.", DIM)
        if ui.button("Zavřít (Esc)", 200, 42) then M.pubOpen = false end
    end)
end

-- ------------------------------------------------------------------ popisky a seznam zakázek
function M.DrawLabels()
    for _, e in ipairs(M.list) do
        if not e.hidden then
            ui.world_label(e.x, e.y + e.p.h + 0.3, e.z, e.p.name, { size = 17, color = "#f1ede2", max_distance = 14 })
        end
    end
    local pub = world.buildings.pub
    if pub then ui.world_label(pub.x, pub.y + 4.4, pub.z, "Hospoda U Lípy", { size = 20, color = "#f1ede2", max_distance = 110 }) end
end

function M.DrawJobs()
    local n = 0
    for _ in pairs(M.jobs) do n = n + 1 end
    if n == 0 then return end
    local sw, sh = ui.screen()
    local y = sh * 0.36
    ui.text(24, y, "Zakázky sousedů", { size = 19, color = ACCENT, shadow = true })
    for id, j in pairs(M.jobs) do
        y = y + 24
        local e = M.ByName(id)
        local ok = have(j.item) + 0.01 >= j.n
        ui.text(24, y, string.format("%s %s: %s", ok and "✓" or "•", e and e.p.name or id, j.what),
            { size = 17, color = ok and GOOD or TEXT, shadow = true })
    end
end

-- ------------------------------------------------------------------ uložení
function M.Serialize()
    local jobs = {}
    for id, j in pairs(M.jobs) do jobs[#jobs + 1] = { id, j.item, j.n, j.reward, j.day, j.what } end
    return { rel = M.rel, jobs = jobs }
end

function M.Deserialize(d)
    M.rel, M.jobs, M.talked, M.doneDay = {}, {}, {}, {}
    if type(d) ~= "table" then return end
    if type(d.rel) == "table" then for k, v in pairs(d.rel) do M.rel[k] = tonumber(v) or 0 end end
    for _, j in ipairs(d.jobs or {}) do
        local p
        for _, q in ipairs(M.People) do if q.id == j[1] then p = q end end
        if p then
            M.jobs[j[1]] = { npc = j[1], item = j[2], n = tonumber(j[3]) or 1, reward = tonumber(j[4]) or 0, day = tonumber(j[5]) or 1,
                             what = j[6] or "", done = M.JOB_TEXT[p.job].done }
        end
    end
end

return M
