-- Stroje a auta (etapa 2 a 3): traktor bez značky, vlek na seno, žací stroj, osobní auta, pick-up, dodávka
-- a přívěs za auto. Jízda je vlastní fyzika ve skriptu:
--   * přilnavost podle povrchu pod koly (silnice, štěrk, louka, pole, hlína) a mokra po dešti
--   * valivý odpor, svah, bláto: na mokrém poli a v hlíně kola prokluzují a stroj se zahrabává (až uvízne)
--   * natočení podle terénu pod nápravami, náraz do budov a stromů (paprsek před čelem)
--   * vlek na závěsu (skutečná kinematika přívěsu), žací stroj vzadu (sečení pruhem 2,4 m)
--   * tažné lano: traktor vytáhne uvízlý stroj, odtahová služba za peníze
-- Ovládání ve stroji: W/S plyn a brzda (couvání), A/D řízení, mezerník ruční brzda, E vystoupit,
-- L zvednout / spustit žací stroj, H připojit / odpojit vlek, přívěs nebo lano, V kamera z kabiny.
-- Auta mají menší přilnavost mimo zpevněné cesty (offroad < 1): na mokré louce a v blátě uvíznou dřív než traktor.
local world = require("lef.world")
local player = require("lef.player")
local farm = require("lef.farm")
local crops = require("lef.crops")
local items = require("lef.items")
local straw = require("lef.straw")

local M = { list = {}, driving = nil, cam = { yaw = 0, pitch = 14, distance = 9.5, fp = false }, log = nil }
local sin, cos, rad, deg, sqrt, exp, abs, max, min, atan = math.sin, math.cos, math.rad, math.deg, math.sqrt, math.exp,
    math.abs, math.max, math.min, math.atan
local G_ACC = 9.81

-- druhy strojů: model míří přední částí na −X (yawFix = +90), fit = skutečná výška v m
M.Kinds = {
    tractor = { name = "Traktor 45 k", short = "traktoru", model = "Models/machines/tractor.glb", fit = 2.7, yawFix = 90,
                length = 3.8, width = 1.85, wheelbase = 2.25, rear = 1.55, front = 1.9, seat = { 0.35, 1.55 }, maxSpeed = 10.5,
                reverse = 3.5, accel = 3.2, brake = 5.5, power = 1.0, mass = 2600, drive = true, offroad = 1.0, price = 7900, fuelCap = 110, fuelRate = 8.0,
                tows = { trailer = true, mower = true, car_trailer = true, plough = true, seeder = true, spreader = true, baler = true } },
    trailer = { name = "Vlek na seno", model = "Models/machines/trailer.glb", fit = 1.71, yawFix = 90, length = 6.0, width = 1.85,
                drawbar = 4.1, mass = 1400, cap = 1500, price = 2200, fillY = 1.12, fillScale = { 1.4, 1.6 } },
    -- osobní a užitková auta (bez značek); hatchback tvarem podle běžného levného evropského supermini (typ Sandero III)
    hatchback = { eye = 1.22, name = "Městský hatchback", short = "auta", model = "Models/machines/hatchback.glb", fit = 1.45, yawFix = 90,
                  length = 4.1, width = 1.75, wheelbase = 2.6, rear = 2.15, front = 2.0, seat = { -0.1, 0.95 }, maxSpeed = 41,
                  reverse = 6, accel = 3.4, brake = 8.0, power = 1.0, mass = 1150, drive = true, offroad = 0.45, car = true,
                  price = 13900, tows = { car_trailer = true } },
    crossover = { eye = 1.3, name = "Malý crossover", short = "auta", model = "Models/machines/crossover.glb", fit = 1.85, yawFix = 90,
                  length = 4.1, width = 1.75, wheelbase = 2.6, rear = 2.15, front = 2.0, seat = { -0.1, 1.0 }, maxSpeed = 41,
                  reverse = 6, accel = 3.4, brake = 8.0, power = 1.0, mass = 1150, drive = true, offroad = 0.55, car = true,
                  price = 15900, tows = { car_trailer = true } },
    estate = { eye = 1.18, name = "Rodinné kombi", short = "auta", model = "Models/machines/estate.glb", fit = 1.55, yawFix = 90, length = 4.6,
               width = 1.8, wheelbase = 2.7, rear = 2.4, front = 2.2, seat = { -0.1, 1.0 }, maxSpeed = 44, reverse = 6, accel = 3.3,
               brake = 8.0, power = 1.0, mass = 1350, drive = true, offroad = 0.4, car = true, price = 18500,
               tows = { car_trailer = true } },
    suv = { eye = 1.38, name = "Kompaktní SUV 4x4", short = "auta", model = "Models/machines/suv.glb", fit = 1.79, yawFix = 90, length = 4.3,
            width = 1.82, wheelbase = 2.67, rear = 2.25, front = 2.05, seat = { -0.1, 1.1 }, maxSpeed = 46, reverse = 6, accel = 3.6,
            brake = 8.0, power = 1.0, mass = 1450, drive = true, offroad = 0.7, car = true, price = 21900,
            tows = { car_trailer = true } },
    pickup = { eye = 1.5, name = "Pick-up 4x4 s dvojkabinou", short = "pick-upu", model = "Models/machines/pickup.glb", fit = 1.9, yawFix = 90,
               length = 5.3, width = 1.86, wheelbase = 3.1, rear = 2.75, front = 2.55, seat = { 0.3, 1.2 }, maxSpeed = 47,
               reverse = 6, accel = 3.4, brake = 7.5, power = 1.0, mass = 2100, drive = true, offroad = 0.8, car = true,
               price = 32900, cap = 900, fillY = 1.0, fillOff = -1.6, fillScale = { 0.9, 1.0 },
               tows = { car_trailer = true, trailer = true } },
    van = { eye = 1.75, name = "Dodávka", short = "dodávky", model = "Models/machines/van.glb", fit = 2.26, yawFix = 90, length = 5.0, width = 1.95,
            wheelbase = 3.0, rear = 2.55, front = 2.45, seat = { 1.3, 1.25 }, maxSpeed = 40, reverse = 5.5, accel = 2.9, brake = 7.5,
            power = 1.0, mass = 2000, drive = true, offroad = 0.35, car = true, price = 27900, tows = { car_trailer = true } },
    car_trailer = { name = "Přívěs za auto", model = "Models/machines/car_trailer.glb", fit = 0.98, yawFix = 90, length = 3.4,
                    width = 1.5, drawbar = 2.6, mass = 300, cap = 750, price = 1100, fillY = 0.55, fillScale = { 0.85, 1.4 } },
    mower = { name = "Diskový žací stroj 2,4 m", model = "Models/machines/mower.glb", fit = 0.96, yawFix = 0, width = 2.4,
              mass = 450, price = 3400, mounted = true, workSpeed = 4.2, offset = 0.6, label = "žací stroj" },
    -- etapa 9: polní stroje (nesené na tříbodovém závěsu, L = spustit / zvednout)
    plough = { name = "Otočný pluh 5radličný", model = "Models/machines/plough.glb", fit = 1.5, yawFix = 90, width = 3.0, length = 3.6,
               mass = 1100, price = 2900, mounted = true, work = "plough", workSpeed = 3.0, offset = 1.7, label = "pluh",
               verb = "orá", drag = 0.12 },
    seeder = { name = "Secí stroj 3,6 m", model = "Models/machines/seeder.glb", fit = 1.5, yawFix = 0, width = 3.6, length = 1.8,
               mass = 900, price = 4600, mounted = true, work = "sow", workSpeed = 3.6, offset = 1.1, label = "secí stroj",
               verb = "seje", drag = 0.05 },
    -- etapa 14: tažené rozmetadlo hnoje (model kódem z tools/lef_soil.py), rozmetá pruh 8 m za sebou
    spreader = { name = "Rozmetadlo hnoje 6 t", model = "Models/machines/spreader.glb", fit = 2.47, yawFix = 90, length = 5.8,
                 width = 2.7, drawbar = 3.45, mass = 2300, manureCap = 6000, price = 5200, work = "spread", workSpeed = 4.5,
                 spread = 8.0, label = "rozmetadlo", verb = "rozmetá", drag = 0.03, fillY = 1.08, fillOff = -0.1 },
    -- etapa 15: svinovací lis (model kódem z tools/lef_straw.py), sběrač 2,2 m, balík 280 kg padá za lis
    baler = { name = "Svinovací lis na balíky", model = "Models/machines/baler.glb", fit = 2.07, yawFix = 90, length = 4.3,
              width = 2.4, drawbar = 3.1, mass = 2300, price = 6900, work = "bale", workSpeed = 3.3, pickup = 2.2,
              label = "lis", verb = "lisuje", drag = 0.05 },
    combine = { eye = 3.5, name = "Kombajn s lištou 4,5 m", short = "kombajnu", model = "Models/machines/combine.glb", fit = 3.8,
                yawFix = 90, length = 8.0, width = 3.4, wheelbase = 3.8, rear = 4.1, front = 4.0, seat = { 2.0, 3.0 }, maxSpeed = 7.5,
                reverse = 2.5, accel = 1.8, brake = 4.5, power = 1.0, mass = 10500, drive = true, offroad = 1.0, price = 39000,
                fuelCap = 400, fuelRate = 24, combine = true, work = "harvest", workSpeed = 2.6, header = 4.5, tank = 6000 },
}
-- nádrž a spotřeba (l za herní hodinu při plném plynu; volnoběh ~15 %)
for _, k in pairs(M.Kinds) do
    if k.car and not k.fuelCap then
        k.fuelCap = (k.cap or k.mass > 1900) and 70 or 45
        k.fuelRate = (k.cap or k.mass > 1900) and 7.0 or 5.0
    end
end
M.TIME_SCALE = 30   -- herní sekundy za reálnou sekundu (den = 48 minut)

-- přilnavost a valivý odpor podle povrchu (sucho), a jak moc je mění mokro
local SURF = {
    r = { grip = 0.95, roll = 0.015, wetGrip = 0.12, wetRoll = 0.0, name = "silnice" },
    s = { grip = 0.82, roll = 0.03, wetGrip = 0.12, wetRoll = 0.01, name = "štěrk" },
    g = { grip = 0.72, roll = 0.05, wetGrip = 0.35, wetRoll = 0.04, name = "louka" },
    p = { grip = 0.62, roll = 0.08, wetGrip = 0.4, wetRoll = 0.04, name = "pole", soft = 0.7 },
    b = { grip = 0.5, roll = 0.1, wetGrip = 0.5, wetRoll = 0.14, name = "hlína", soft = 1.0 },
}
M.SURF = SURF

local function angleLerp(a, b, t)
    local d = (b - a + 540) % 360 - 180
    return a + d * t
end

local function fwd(yaw) return sin(rad(yaw)), cos(rad(yaw)) end

-- ------------------------------------------------------------------ vytvoření a uložení
function M.Spawn(kind, x, z, yaw, data)
    local k = M.Kinds[kind]
    local v = { kind = kind, k = k, x = x, z = z, yaw = yaw or 0, v = 0, steer = 0, sink = 0, y = world.Height(x, z),
                hay = 0, grass = 0, lowered = false, pitch = 0, roll = 0 }
    if data then for key, val in pairs(data) do v[key] = val end end
    if k.fuelCap and v.fuel == nil then v.fuel = k.fuelCap end
    if not v.uid then
        M.uidPrefix = M.uidPrefix or string.format("v%x_", math.floor(game.time() * 1000) % 1048576 + math.random(1, 1e6))
        M.uidN = (M.uidN or 0) + 1
        v.uid = M.uidPrefix .. M.uidN
    end
    v.id = _G.world.spawn(k.model, x, v.y, z, { fit = k.fit, yaw = v.yaw + k.yawFix, name = k.name, collider = "box" })
    M.list[#M.list + 1] = v
    if k.cap or k.manureCap then M.UpdateLoad(v) end
    M.Place(v)
    if M.OnSpawn and not (data and data.uid) then M.OnSpawn(v) end
    return v
end

function M.ByUid(u)
    for _, v in ipairs(M.list) do if v.uid == u then return v end end
end

function M.Remove(v)
    if v.fill then entity.destroy(v.fill) end
    if v.rope then entity.destroy(v.rope) end
    if v.dust then entity.destroy(v.dust) end
    for _, id in ipairs(v.baleIds or {}) do entity.destroy(id) end
    entity.destroy(v.id)
    for i, o in ipairs(M.list) do if o == v then table.remove(M.list, i); break end end
end

function M.ClearAll()
    if M.driving then M.Exit(true) end
    for i = #M.list, 1, -1 do M.Remove(M.list[i]) end
end

function M.Serialize()
    local out = {}
    for i, v in ipairs(M.list) do
        v.index = i
    end
    for _, v in ipairs(M.list) do
        out[#out + 1] = { kind = v.kind, x = v.x, z = v.z, yaw = v.yaw, sink = v.sink, hay = v.hay, grass = v.grass,
                          lowered = v.lowered, uid = v.uid, fuel = v.fuel, grain = v.grain, manure = v.manure, bales = v.bales, straw = v.straw, grainKind = v.grainKind, hitch = v.hitch and v.hitch.index or nil, towBy = v.towBy and v.towBy.index or nil }
    end
    return out
end

function M.Deserialize(list)
    M.ClearAll()
    if type(list) ~= "table" then return end
    for _, d in ipairs(list) do
        if M.Kinds[d.kind] then
            M.Spawn(d.kind, d.x, d.z, d.yaw, { sink = d.sink or 0, hay = d.hay or 0, grass = d.grass or 0, lowered = d.lowered, uid = d.uid,
                                               fuel = d.fuel, grain = d.grain or 0, grainKind = d.grainKind, manure = d.manure, bales = d.bales, straw = d.straw })
        end
    end
    for i, d in ipairs(list) do
        local v = M.list[i]
        if v and d.hitch and M.list[d.hitch] then
            local h = M.list[d.hitch]
            v.hitch, h.towedBy = h, v
            if h.k.mounted or h.k.work then v.implement = h end
            if h.kind == "mower" then v.mower = h end
        end
        if v and d.towBy and M.list[d.towBy] then M.AttachRope(M.list[d.towBy], v, true) end
    end
end

-- ------------------------------------------------------------------ náklad vleku (seno)
function M.Load(v) return (v.hay or 0) + (v.grass or 0) + (v.grain or 0) + (v.manure or 0) + (v.bales or 0) * straw.BALE_KG end
-- barva zrna na vleku
local GRAIN_COLOR = { wheat = { 0.86, 0.7, 0.36 }, barley = { 0.9, 0.78, 0.48 }, rapeseed = { 0.2, 0.15, 0.12 } }

function M.UpdateLoad(v)
    if v.k.manureCap then
        -- rozmetadlo: hrbolatá vrstva hnoje v korbě, výška podle náplně
        local f = min(1, (v.manure or 0) / v.k.manureCap)
        if f > 0.01 and not v.fill then
            v.fill = _G.world.spawn("Models/machines/manure_load.glb", v.x, v.y, v.z, { name = "Hnůj v rozmetadle" })
        elseif f <= 0.01 and v.fill then
            entity.destroy(v.fill); v.fill = nil
        end
        if v.fill then entity.set_scale(v.fill, 1, 0.25 + f * 1.45, 1); M.Place(v) end
        if M.OnLoad then M.OnLoad(v) end
        return
    end
    local kg = M.Load(v) - (v.bales or 0) * straw.BALE_KG
    local want = kg > 5
    if want and not v.fill then
        v.fill = _G.world.spawn("Models/farm/hay_swath.glb", v.x, v.y, v.z, { name = "Náklad sena" })
    elseif not want and v.fill then
        entity.destroy(v.fill); v.fill = nil
    end
    if v.fill then
        local f = min(1, kg / v.k.cap)
        local sc = v.k.fillScale or { 1.4, 1.6 }
        entity.set_scale(v.fill, sc[1], 0.6 + f * 3.2 * (sc[2] / 1.6), sc[2])
        local d = (v.hay or 0) / max(kg, 1)
        if (v.grain or 0) > kg * 0.5 then
            entity.material_color(v.fill, "*", GRAIN_COLOR[v.grainKind] or GRAIN_COLOR.wheat)
        else
            entity.material_color(v.fill, "*", { 0.42 + 0.4 * d, 0.56 + 0.16 * d, 0.2 + 0.22 * d })
        end
    end    if M.OnLoad then M.OnLoad(v) end
end

-- farm.NearContainer: vlek v dosahu hráče (nebo bodu) jako nádoba na seno
farm.Containers = function(x, z, r)
    local best, bd
    for _, v in ipairs(M.list) do
        if v.k.cap and M.driving ~= v then
            local dx, dz = v.x - x, v.z - z
            local d = dx * dx + dz * dz
            if d < (r + 2.5) ^ 2 and (not bd or d < bd) then best, bd = v, d end
        end
    end
    if best then
        return { box = best, cap = best.k.cap, name = best.k.drive and "korby" or (best.kind == "trailer" and "vleku" or "přívěsu"),
                 Changed = function() M.UpdateLoad(best) end }
    end
end

-- ------------------------------------------------------------------ povrch a terén
-- offroad: 1 = traktor, menší = auto (silniční pneumatiky, malá světlost) – mimo zpevněné cesty horší
function M.Surface(x, z, wet, offroad)
    local ch = world.GroundType(x, z)
    local s = SURF[ch] or SURF.g
    local grip = s.grip * (1 - s.wetGrip * wet)
    local roll = s.roll + s.wetRoll * wet
    offroad = offroad or 1
    if offroad < 1 and ch ~= "r" and ch ~= "s" then
        grip = grip * (0.7 + 0.3 * offroad)
        roll = roll * (1 + (1 - offroad) * 0.8)
    end
    return grip, roll, s
end

-- výška, sklon a náklon stroje z terénu pod nápravami a koly
local function terrainPose(v)
    local k = v.k
    local fx, fz = fwd(v.yaw)
    local lx, lz = -fz, fx
    local half = (k.length or 3) * 0.42
    local hw = (k.width or 1.8) * 0.45
    local hf = world.Height(v.x + fx * half, v.z + fz * half)
    local hb = world.Height(v.x - fx * half, v.z - fz * half)
    local hl = world.Height(v.x + lx * hw, v.z + lz * hw)
    local hr = world.Height(v.x - lx * hw, v.z - lz * hw)
    local pitch = deg(atan(hf - hb, half * 2))
    local roll = deg(atan(hl - hr, hw * 2))
    return (hf + hb + hl + hr) * 0.25, pitch, roll
end

-- balíky slámy na vleku: 4 dole, 3 nahoře, osou podél vleku
local BALE_SLOTS = { { -1.875, 0 }, { -0.625, 0 }, { 0.625, 0 }, { 1.875, 0 }, { -1.25, 1 }, { 0, 1 }, { 1.25, 1 } }
function M.PlaceBales(v)
    local n = v.bales or 0
    v.baleIds = v.baleIds or {}
    while #v.baleIds > n do entity.destroy(table.remove(v.baleIds)) end
    while #v.baleIds < n and #v.baleIds < #BALE_SLOTS do
        v.baleIds[#v.baleIds + 1] = _G.world.spawn("Models/farm/bale_round.glb", v.x, v.y, v.z, { name = "Balík na vleku" })
    end
    if n == 0 then return end
    local fx, fz = fwd(v.yaw)
    local off = (v.k.fillOff or 0.6) - 1.4
    for i, id in ipairs(v.baleIds) do
        local sl = BALE_SLOTS[i]
        local a = off + sl[1]
        entity.set_position(id, v.x + fx * a, v.y + (v.k.fillY or 1.12) - 0.08 + sl[2] * 1.12, v.z + fz * a)
        entity.set_rotation(id, 0, v.yaw + 90, 0)
    end
end

function M.Place(v)
    local y, pitch, roll = terrainPose(v)
    v.y = y - (v.sink or 0)
    v.pitch, v.roll = pitch, roll
    entity.set_position(v.id, v.x, v.y, v.z)
    -- model míří na −X: náklon vpřed = rotace kolem osy Z modelu, boční náklon kolem X
    if v.k.yawFix == 90 then
        entity.set_rotation(v.id, roll, v.yaw + 90, -pitch)
    else
        entity.set_rotation(v.id, -pitch, v.yaw, roll)
    end
    if v.k.cap and v.kind == "trailer" then M.PlaceBales(v) end
    if v.fill then
        local fx, fz = fwd(v.yaw)
        local off = v.k.fillOff or 0.6
        entity.set_position(v.fill, v.x + fx * off, v.y + (v.k.fillY or 1.12), v.z + fz * off)
        entity.set_rotation(v.fill, 0, v.yaw + 90, 0)
    end
end

-- ------------------------------------------------------------------ nastupování
function M.Nearest(r, kindFilter)
    local px, _, pz = player.Pos()
    local best, bd
    for _, v in ipairs(M.list) do
        if not kindFilter or v.kind == kindFilter or (kindFilter == "drive" and v.k.drive) then
            local dx, dz = v.x - px, v.z - pz
            local d = sqrt(dx * dx + dz * dz)
            if d < (r or 3.5) + (v.k.length or 2) * 0.4 and (not bd or d < bd) then best, bd = v, d end
        end
    end
    return best, bd
end

function M.Enter(v)
    M.driving = v
    v.v = v.v or 0
    M.cam.yaw = v.yaw
    M.cam.x = nil
    if player.view and v.k.car then
        entity.set_visible(player.view, false)   -- v autě řidič schovaný za střechou (kamera z kabiny = pohled řidiče)
    elseif player.view then
        entity.set_visible(player.view, true)
        anim.play(player.view, "Sit_Chair_Idle", 0.2, true)
        player.anim = "Sit_Chair_Idle"
    end
end

function M.Exit(silent)
    local v = M.driving
    if not v then return end
    M.driving = nil
    v.v = 0
    if v.mower then farm.FlushMachine(v.yaw) end
    local fx, fz = fwd(v.yaw)
    local lx, lz = -fz, fx
    -- vystoupit vlevo od kabiny (pokud je tam místo, jinak vpravo)
    local side = 1
    local ox, oz = v.x + lx * 1.8 - fx * 0.2, v.z + lz * 1.8 - fz * 0.2
    local hit = physics.raycast(v.x, v.y + 1.0, v.z, lx, 0, lz, 2.0, v.id)
    if hit then side = -1; ox, oz = v.x - lx * 1.8, v.z - lz * 1.8 end
    player.Teleport(ox, oz, v.yaw + 90 * side)
    if player.view then entity.set_visible(player.view, not player.cam.fp) end
    player.anim = nil
    player.Play("Farm_Idle")
    if not silent and M.log then M.log("Vystoupil jsi z " .. (v.k.short or "stroje") .. ".") end
end

-- ------------------------------------------------------------------ zapojení: vlek, žací stroj, lano
local function hitchPoint(v)
    local fx, fz = fwd(v.yaw)
    return v.x - fx * v.k.rear, v.z - fz * v.k.rear
end

-- nejbližší stroj u zadního závěsu (kind = jeden druh, nebo nic = cokoli, co tažné vozidlo smí táhnout)
function M.NearHitch(t, kind)
    local hx, hz = hitchPoint(t)
    local best, bd
    local tows = t.k.tows or {}
    for _, v in ipairs(M.list) do
        if v ~= t and (kind and v.kind == kind or (not kind and tows[v.kind])) and not v.towedBy and not v.k.drive then
            local fx, fz = fwd(v.yaw)
            local ax, az
            if v.k.drawbar then ax, az = v.x + fx * v.k.drawbar, v.z + fz * v.k.drawbar
            else ax, az = v.x, v.z end
            local dx, dz = ax - hx, az - hz
            local d = dx * dx + dz * dz
            if d < 3.0 * 3.0 and (not bd or d < bd) then best, bd = v, d end
        end
    end
    return best
end

function M.ToggleHitch(t)
    if t.hitch then
        local h = t.hitch
        t.hitch, h.towedBy = nil, nil
        if t.mower == h then farm.FlushMachine(t.yaw); t.mower = nil end
        if t.implement == h then t.implement = nil end
        return "Odpojeno: " .. h.k.name
    end
    local tr = M.NearHitch(t)
    if not tr then
        return t.k.car and "Za autem není přívěs (couvni tažným zařízením k oji přívěsu)."
            or "Za traktorem není nic k zapojení (couvni závěsem k oji vleku nebo k nesenému stroji)."
    end
    t.hitch, tr.towedBy = tr, t
    if tr.k.mounted or tr.k.work then t.implement = tr; tr.lowered = false end
    if tr.kind == "mower" then t.mower = tr end
    local hint = tr.kind == "mower" and " – L spustí žací lišty" or (tr.k.work and " – L spustí " .. tr.k.label) or ""
    if tr.kind == "seeder" then hint = hint .. ", C vybere osivo (" .. crops.CROPS[crops.seedCrop].short .. ")" end
    return "Zapojeno: " .. tr.k.name .. hint
end

-- tažné lano mezi traktorem a uvízlým (nebo nepojízdným) strojem
function M.AttachRope(t, other, silent)
    other.towBy = t
    t.towing = other
    if not other.rope then
        other.rope = _G.world.spawn("cube", other.x, other.y, other.z, { size = { 0.04, 0.04, 1.0 }, color = { 0.75, 0.55, 0.15 },
            name = "Tažné lano" })
    end
    if not silent and M.log then M.log("Lano zapojeno – rozjeď se pomalu, uvízlý stroj se vytáhne.") end
end

function M.DetachRope(t)
    local o = t.towing
    if not o then return end
    if o.rope then entity.destroy(o.rope); o.rope = nil end
    o.towBy, t.towing = nil, nil
end

-- stroj, ke kterému jde natáhnout lano (do 9 m za traktorem nebo před ním)
function M.RopeTarget(t)
    local best, bd
    for _, v in ipairs(M.list) do
        if v ~= t and v ~= t.hitch and not v.k.mounted and not v.towedBy then
            local dx, dz = v.x - t.x, v.z - t.z
            local d = sqrt(dx * dx + dz * dz)
            if d < 11 and (not bd or d < bd) then best, bd = v, d end
        end
    end
    return best
end

-- ------------------------------------------------------------------ fyzika
local function collides(v, dirSign, dist)
    local fx, fz = fwd(v.yaw)
    fx, fz = fx * dirSign, fz * dirSign
    local reach = (dirSign > 0 and (v.k.front or 2.0) or (v.k.rear or 1.8))
    local ox, oz = v.x + fx * (reach - 0.3), v.z + fz * (reach - 0.3)
    local lx, lz = -fz, fx
    for _, o in ipairs({ 0, -0.75, 0.75 }) do
        local sx, sz = ox + lx * o, oz + lz * o
        local hit = physics.raycast(sx, v.y + 0.9, sz, fx, 0, fz, dist + 0.35, v.id)
        if hit and hit.entity ~= v.id and (not v.hitch or hit.entity ~= v.hitch.id) and (not v.towing or hit.entity ~= v.towing.id)
            and (not hit.normal or abs(hit.normal[2] or hit.normal.y or 0) < 0.7) then
            return true
        end
    end
    return false
end

-- přívěs: oj míří k závěsu taženého stroje (skutečná kinematika přívěsu)
local function followHitch(t, tr)
    local hx, hz = hitchPoint(t)
    if tr.k.mounted then
        tr.yaw = t.yaw
        local fx, fz = fwd(t.yaw)
        local off = tr.k.offset or 0.6
        tr.x, tr.z = hx - fx * off, hz - fz * off
        M.Place(tr)
        -- zvednutý stroj nad zemí
        if not tr.lowered then
            entity.set_position(tr.id, tr.x, tr.y + 0.35, tr.z)
        end
        return
    end
    local dx, dz = hx - tr.x, hz - tr.z
    local d = sqrt(dx * dx + dz * dz)
    if d < 0.01 then return end
    tr.yaw = deg(atan(dx, dz))
    local L = tr.k.drawbar
    tr.x, tr.z = hx - dx / d * L, hz - dz / d * L
    tr.v = t.v
    M.Place(tr)
end

-- lano: tažený stroj se drží v délce lana za traktorem, smýká se po zemi (řízení nemá)
local function followRope(t, o, dt)
    local dx, dz = t.x - o.x, t.z - o.z
    local d = sqrt(dx * dx + dz * dz)
    local L = 7.0
    if d > L then
        local pull = d - L
        o.x, o.z = o.x + dx / d * pull, o.z + dz / d * pull
        o.yaw = angleLerp(o.yaw, deg(atan(dx, dz)), min(1, dt * 1.5))
        -- vytahování z bláta
        if (o.sink or 0) > 0 then o.sink = max(0, o.sink - pull * 0.6) end
    end
    M.Place(o)
    if o.rope then
        local fx, fz = fwd(t.yaw)
        local ax, ay, az = t.x - fx * t.k.rear, t.y + 0.7, t.z - fz * t.k.rear
        local ofx, ofz = fwd(o.yaw)
        local bx, by, bz = o.x + ofx * (o.k.front or (o.k.drawbar or 2)), o.y + 0.6, o.z + ofz * (o.k.front or (o.k.drawbar or 2))
        local rx, ry, rz = bx - ax, by - ay, bz - az
        local len = max(0.1, sqrt(rx * rx + ry * ry + rz * rz))
        entity.set_position(o.rope, (ax + bx) / 2, (ay + by) / 2 - (d < L and 0.4 or 0), (az + bz) / 2)
        entity.set_rotation(o.rope, -deg(atan(ry, sqrt(rx * rx + rz * rz))), deg(atan(rx, rz)), 0)
        entity.set_scale(o.rope, 1, 1, len)
    end
end

-- jeden krok jízdy traktoru; input = {throttle -1..1, steer -1..1, handbrake}
function M.Step(v, dt, inp, wet)
    local k = v.k
    local grip, roll, surf = M.Surface(v.x, v.z, wet, k.offroad)
    -- tažená hmota (vlek s nákladem, lano s uvízlým strojem)
    local mass = k.mass
    if v.hitch then mass = mass + v.hitch.k.mass + M.Load(v.hitch) end
    if v.towing then mass = mass + v.towing.k.mass + (v.towing.sink or 0) * 6000 end
    local loadFactor = k.mass / mass
    -- bláto: zabořená kola = vyšší odpor
    local sinkRoll = (v.sink or 0) * 1.2
    if v.towing then
        local tg, tr = M.Surface(v.towing.x, v.towing.z, wet)
        roll = roll + tr * 0.3 * (1 - loadFactor) + (v.towing.sink or 0) * 0.3
    end
    if v.hitch and (v.hitch.k.mounted or v.hitch.k.work) and v.hitch.lowered then roll = roll + (v.hitch.k.drag or 0.04) end
    local slope = sin(rad(v.pitch or 0))
    -- síla motoru omezená přilnavostí (kola prokluzují), hmotnost soupravy zpomalí rozjezd
    local want = inp.throttle
    local a = 0
    local spin = 0
    if want > 0.01 and v.v >= -0.2 then
        a = want * k.accel * k.power * (0.5 + 0.5 * loadFactor)
    elseif want < -0.01 and v.v > 0.3 then
        a = want * k.brake
    elseif want < -0.01 then
        a = want * k.accel * 0.7 * (0.5 + 0.5 * loadFactor)
    end
    local maxTraction = grip * G_ACC * 0.55
    if abs(a) > maxTraction then
        spin = (abs(a) - maxTraction) / max(abs(a), 0.01)
        a = maxTraction * (a > 0 and 1 or -1)
    end
    -- odpor valení + svah (proti pohybu)
    local resist = (roll + sinkRoll) * G_ACC
    a = a - G_ACC * slope * 0.9
    if abs(v.v) > 0.02 then
        a = a - resist * (v.v > 0 and 1 or -1)
    elseif abs(a) <= resist then
        a = 0
    else
        a = a - resist * (a > 0 and 1 or -1)
    end
    if inp.handbrake then
        local b = min(abs(v.v) / dt, grip * G_ACC * 0.8)
        a = a - b * (v.v > 0 and 1 or -1)
    end
    local vmax = k.maxSpeed
    if v.hitch and (v.hitch.k.mounted or v.hitch.k.work) and v.hitch.lowered then vmax = v.hitch.k.workSpeed or 4.2 end
    if k.combine and v.lowered then vmax = k.workSpeed end
    local nv = v.v + a * dt
    if v.v ~= 0 and nv * v.v < 0 and abs(want) < 0.01 then nv = 0 end
    nv = max(-k.reverse, min(vmax, nv))
    -- zahrabávání: prokluz na měkkém mokrém povrchu kola zaboří, jízda bez prokluzu je zase vytáhne
    local soft = (surf.soft or 0) * wet * (2 - (k.offroad or 1))
    if spin > 0.05 and soft > 0.15 then
        v.sink = min(0.35, (v.sink or 0) + dt * 0.05 * spin * soft)
    elseif abs(nv) > 1.0 then
        v.sink = max(0, (v.sink or 0) - dt * 0.03)
    end
    v.spin = spin
    v.stuck = (v.sink or 0) > 0.22 and abs(nv) < 0.3 and abs(want) > 0.5
    -- řízení: menší přilnavost = traktor se hůř stáčí a klouže předníma kolama
    v.steer = v.steer + (inp.steer * 0.62 - v.steer) * min(1, dt * 3.2)
    local steerEff = min(1, grip / 0.55) * (1 - min(0.7, abs(nv) / 24))
    local yawRate = deg(nv / k.wheelbase * math.tan(v.steer * steerEff))
    local newYaw = v.yaw - yawRate * dt
    local fx, fz = fwd(newYaw)
    local dist = nv * dt
    if abs(dist) > 0 and collides(v, dist > 0 and 1 or -1, abs(dist)) then
        if abs(nv) > 3 and M.log then M.log("Náraz!", "#ffb27a") end
        nv, dist = 0, 0
    end
    v.v = nv
    v.yaw = newYaw
    v.x, v.z = v.x + fx * dist, v.z + fz * dist
    M.Place(v)
    if v.hitch then followHitch(v, v.hitch) end
    if v.towing then followRope(v, v.towing, dt) end
    -- žací stroj: seče pruh za traktorem
    if v.mower and v.mower.lowered and abs(nv) > 0.4 then
        v.mowAcc = (v.mowAcc or 0) + abs(dist)
        if v.mowAcc >= 1.6 then
            v.mowAcc = 0
            local m = v.mower
            v.mowedKg = (v.mowedKg or 0) + farm.MowStrip(m.x, m.z, fx, fz, m.k.width, v.yaw - 90)
        end
    end
    -- pluh, secí stroj: pruh za traktorem; kombajn: lišta před kabinou
    local imp = v.implement
    -- rozmetadlo: hnědý oblak rozhazovaného hnoje za válci
    if imp and imp.k.work == "spread" then
        local on = imp.lowered and abs(nv) > 0.3 and (imp.manure or 0) > 0
        local bx, bz = fwd(imp.yaw)
        local rx, ry, rz = imp.x - bx * (imp.k.length / 2 - 0.2), imp.y + 1.6, imp.z - bz * (imp.k.length / 2 - 0.2)
        if on and not imp.dust and _G.world.particles then
            imp.dust = _G.world.particles(rx, ry, rz, { preset = "dust", mode = "smoke", rate = 140, life = 1.6, speed = 6.0,
                dir = { -bx, 0.45, -bz }, spread = 0.8, gravity = 3.5, drag = 0.5, size = { 0.35, 1.2 },
                color = { 0.24, 0.17, 0.1 }, color_end = { 0.33, 0.27, 0.18 }, opacity = 0.85, distance = 220 })
        elseif not on and imp.dust then
            entity.destroy(imp.dust); imp.dust = nil
        end
        if imp.dust then entity.set_position(imp.dust, rx, ry, rz) end
    end
    if imp and imp.k.work and imp.lowered and abs(nv) > 0.3 then
        v.workAcc = (v.workAcc or 0) + abs(dist)
        if v.workAcc >= 1.25 then
            v.workAcc = 0
            local n
            if imp.k.work == "bale" then
                local bx, bz = fwd(imp.yaw)
                if crops.remote then
                    n = 0
                    if M.log then M.log("Lisovat slámu může jen hostitel hry.", "#ffb27a") end
                    imp.lowered = false
                else
                    local kg
                    n, kg = crops.Work("bale", imp.x + bx * 1.3, imp.z + bz * 1.3, bx, bz, imp.k.pickup, {})
                    imp.straw = (imp.straw or 0) + (kg or 0)
                    if imp.straw >= straw.BALE_KG then
                        imp.straw = imp.straw - straw.BALE_KG
                        straw.Drop(imp.x - bx * 2.3, imp.z - bz * 2.3, imp.yaw + 90)
                        if M.log then M.log(string.format("Balík slámy hotový (%d. balík).", straw.made), "#cfe3b8") end
                    end
                end
            elseif imp.k.work == "spread" then
                -- rozmetadlo: pruh za válci, hnůj ubývá z korby
                local bx, bz = fwd(imp.yaw)
                local ctx = { manure = not crops.remote and (imp.manure or 0) or nil }
                local back = imp.k.length / 2 + 2.5
                n = crops.Work("spread", imp.x - bx * back, imp.z - bz * back, bx, bz, imp.k.spread, ctx)
                if ctx.manure then imp.manure = max(0, ctx.manure)
                elseif n > 0 then imp.manure = max(0, (imp.manure or 0) - n * crops.MANURE_CELL) end
                if n > 0 then M.UpdateLoad(imp) end
                if (imp.manure or 0) < crops.MANURE_CELL then
                    imp.lowered = false
                    if M.log then M.log("Rozmetadlo je prázdné – naložíš ho u hnojiště za stodolou [U].", "#ffb27a") end
                end
            else
                n = crops.Work(imp.k.work, imp.x, imp.z, fx, fz, imp.k.width, { crop = crops.seedCrop, day = M.day })
            end
            v.worked = (v.worked or 0) + n
        end
    end
    if k.combine and v.lowered and abs(nv) > 0.3 then
        v.workAcc = (v.workAcc or 0) + abs(dist)
        if v.workAcc >= 1.25 then
            v.workAcc = 0
            local hx, hz = v.x + fx * (k.front - 0.4), v.z + fz * (k.front - 0.4)
            local n, kg, kind = crops.Work("harvest", hx, hz, fx, fz, k.header,
                { day = M.day, tankKind = v.grainKind, tankKg = v.grain or 0, free = k.tank - (v.grain or 0) })
            if kg > 0 then
                v.grain = (v.grain or 0) + kg
                v.grainKind = kind
                v.harvested = (v.harvested or 0) + kg
            end
        end
    end
    v.surface = surf
    v.grip = grip
    return spin
end

-- ------------------------------------------------------------------ kamera za strojem / v kabině
function M.UpdateCamera(dt, look)
    local v = M.driving
    local camId = player.camera or entity.find("Camera")
    if not v or not camId then return end
    local c = M.cam
    if look then
        local dx, dy = input.mouse_delta()
        local sens = (player.sensitivity or 1.0) * 0.12
        c.yaw = c.yaw - dx * sens
        c.pitch = max(-30, min(70, c.pitch + dy * sens * (player.invertY and -1 or 1)))
        c.free = (c.free or 0) + abs(dx) + abs(dy)
        local w = input.wheel()
        if w ~= 0 and not c.fp then c.distance = max(5, min(22, c.distance - w * 0.8)) end
    end
    -- kamera se po chvíli bez myši srovná za stroj
    c.idle = (look and (input.mouse_delta()) ~= 0) and 0 or (c.idle or 0) + dt
    if c.idle > 1.2 and abs(v.v) > 1 then c.yaw = angleLerp(c.yaw, v.yaw + (v.v < 0 and 180 or 0), 1 - exp(-1.6 * dt)) end
    local fx, fz = fwd(v.yaw)
    if c.fp then
        local s = v.k.seat
        local ex, ey, ez = v.x + fx * s[1], v.y + (v.k.eye or 2.25), v.z + fz * s[1]
        local cp, sp = cos(rad(c.pitch)), sin(rad(c.pitch))
        local yaw = c.yaw
        entity.set_position(camId, ex, ey, ez)
        entity.set_rotation(camId, -c.pitch, yaw + 180, 0)
        return
    end
    local cp, sp = cos(rad(c.pitch)), sin(rad(c.pitch))
    local dx, dy, dz = sin(rad(c.yaw)) * cp, -sp, cos(rad(c.yaw)) * cp
    local tx, ty, tz = v.x, v.y + 2.0, v.z
    local dist = c.distance
    local hit = physics.raycast(tx, ty, tz, -dx, -dy, -dz, dist + 0.3, v.id)
    if hit and hit.distance and hit.entity ~= (v.hitch and v.hitch.id) then dist = max(2.5, min(dist, hit.distance - 0.3)) end
    local wx, wy, wz = tx - dx * dist, ty - dy * dist, tz - dz * dist
    local ground = world.Height(wx, wz) + 0.5
    if wy < ground then wy = ground end
    local k = 1 - exp(-12 * dt)
    c.x = c.x and c.x + (wx - c.x) * k or wx
    c.y = c.y and c.y + (wy - c.y) * k or wy
    c.z = c.z and c.z + (wz - c.z) * k or wz
    local lx, ly, lz = tx - c.x, ty - c.y, tz - c.z
    entity.set_position(camId, c.x, c.y, c.z)
    entity.set_rotation(camId, deg(atan(ly, sqrt(lx * lx + lz * lz))), deg(atan(-lx, -lz)), 0)
end

-- ------------------------------------------------------------------ snímek hry
function M.Update(dt, wet, controls)
    local v = M.driving
    if v then
        local inp = { throttle = 0, steer = 0, handbrake = false }
        if controls then
            if input.key("W") or input.key("Up") then inp.throttle = inp.throttle + 1 end
            if input.key("S") or input.key("Down") then inp.throttle = inp.throttle - 1 end
            if input.key("D") or input.key("Right") then inp.steer = inp.steer + 1 end
            if input.key("A") or input.key("Left") then inp.steer = inp.steer - 1 end
            inp.handbrake = input.key("Space")
        else
            inp.handbrake = true
        end
        if M.autopilot then inp = M.autopilot(v, dt) or inp end
        -- palivo: prázdná nádrž = motor nejede (brzdit jde dál)
        if v.k.fuelCap then
            if v.fuel == nil then v.fuel = v.k.fuelCap * 0.75 end
            if v.fuel <= 0 and (inp.throttle > 0 or v.v <= 0.3) then inp.throttle = 0 end
            local use = v.k.fuelRate * (0.15 + 0.85 * abs(inp.throttle)) * dt * M.TIME_SCALE / 3600
            v.fuel = max(0, v.fuel - use * (M.fuelMult or 1))
        end
        if v.k.Step then v.k.Step(v, dt, inp) else M.Step(v, dt, inp, wet) end
        -- řidič sedí v kabině
        if player.body then entity.set_position(player.body, v.x, v.y + 3.0, v.z) end
        if player.view then
            local fx, fz = fwd(v.yaw)
            local s = v.k.seat
            entity.set_position(player.view, v.x + fx * s[1], v.y + s[2] - 0.55, v.z + fz * s[1])
            entity.set_rotation(player.view, 0, v.yaw, 0)
            entity.set_visible(player.view, not M.cam.fp)
        end
    end
    -- odstavené vleky a stroje bez traktoru: drží na terénu (po načtení)
    for _, o in ipairs(M.list) do
        if o ~= v and not o.towedBy and not o.towBy and not o.placed then
            M.Place(o); o.placed = true
        end
    end
end

-- text pro HUD: rychlost, povrch, prokluz, bláto
function M.Status()
    local v = M.driving
    if not v then return nil end
    if v.k.horse then return string.format("Na koni · %s · %.0f km/h", v.gait or "stojí", abs(v.v) * 3.6), false end
    local s = {}
    s[#s + 1] = string.format("%.0f km/h", abs(v.v) * 3.6)
    if v.surface then s[#s + 1] = v.surface.name end
    if (v.spin or 0) > 0.1 then s[#s + 1] = "kola prokluzují" end
    if (v.sink or 0) > 0.05 then s[#s + 1] = string.format("zabořeno %.0f cm", v.sink * 100) end
    if v.hitch then
        if v.hitch.k.cap then s[#s + 1] = string.format("%s %.0f / %d kg", v.hitch.kind == "trailer" and "vlek" or "přívěs",
            M.Load(v.hitch), v.hitch.k.cap)
        elseif v.hitch.kind == "mower" then s[#s + 1] = v.hitch.lowered and "žací stroj seče" or "žací stroj zvednutý"
        elseif v.hitch.k.work then
            local t = v.hitch.k.label .. " " .. (v.hitch.lowered and v.hitch.k.verb or "zvednutý")
            if v.hitch.kind == "seeder" then t = t .. " (" .. crops.CROPS[crops.seedCrop].short .. ")" end
            s[#s + 1] = t
        end
    end
    if v.k.combine then
        s[#s + 1] = (v.lowered and "lišta sklízí" or "lišta zvednutá") .. string.format(" · zásobník %.0f / %d kg%s", v.grain or 0, v.k.tank,
            (v.grain or 0) > 1 and v.grainKind and " " .. crops.CROPS[v.grainKind].short or "")
    end
    if v.k.cap and M.Load(v) > 1 then s[#s + 1] = string.format("korba %.0f / %d kg", M.Load(v), v.k.cap) end
    if v.towing then s[#s + 1] = "táhne na laně: " .. v.towing.k.name end
    if v.k.fuelCap and v.fuel then
        if v.fuel <= 0 then s[#s + 1] = "DOŠLA NAFTA"
        else s[#s + 1] = string.format("nafta %.0f / %d l", v.fuel, v.k.fuelCap) end
    end
    return table.concat(s, " · "), v.stuck or (v.k.fuelCap and v.fuel and v.fuel < v.k.fuelCap * 0.1)
end

-- ------------------------------------------------------------------ kombajn: vysypání zásobníku
-- vlek / přívěs / pick-up do 10 m od kombajnu
function M.UnloadTarget(c)
    local best, bd
    for _, v in ipairs(M.list) do
        if v ~= c and v.k.cap then
            local dx, dz = v.x - c.x, v.z - c.z
            local d = dx * dx + dz * dz
            if d < 11 * 11 and (not bd or d < bd) then best, bd = v, d end
        end
    end
    return best
end

-- přesype obilí z kombajnu na vlek; vrací text pro log
function M.Unload(c)
    local g = c.grain or 0
    if g < 1 then return "Zásobník je prázdný." end
    local t = M.UnloadTarget(c)
    if not t then return nil end
    if (t.grain or 0) > 1 and t.grainKind ~= c.grainKind then
        return "Na " .. (t.kind == "trailer" and "vleku" or "přívěsu") .. " je jiná plodina."
    end
    if (t.hay or 0) + (t.grass or 0) > 5 then return "Na vleku je seno – obilí se k němu nesype." end
    local room = t.k.cap - M.Load(t)
    local kg = min(g, room)
    if kg < 1 then return "Vlek je plný." end
    t.grain, t.grainKind = (t.grain or 0) + kg, c.grainKind
    c.grain = g - kg
    if c.grain < 1 then c.grain, c.grainKind = 0, nil end
    M.UpdateLoad(t)
    return string.format("Přesypáno %.0f kg (%s) na %s.", kg, crops.CROPS[t.grainKind].short, t.k.name:lower())
end

return M
