-- Kooperace: hra s přítelem v místní síti. Hostuje ji přímo počítač hráče – žádný server.
--   Hostitel dostane náhodný kód hry (např. K7Q-2MX-9AB); přítel zadá jen kód, ne IP adresu. Kód v sobě nese
--   adresu hostitele v síti (místní síť nebo VPN jako Tailscale/ZeroTier) a náhodnou část, kterou hostitel ověří.
--   Hostitel: jeho svět je ten pravý (ukládá ho), počítá čas, počasí, zvířata, peníze a seno ve stodole.
--   Spoluhráč: dostane při připojení celý stav statku, hraje svou postavou (inventář a potřeby si ukládá u sebe),
--   změny peněz a stodoly posílá hostiteli jako rozdíly. Sečení, řádky, kolečko, stroje a vleky si hráči posílají
--   navzájem (host zprávy přeposílá dál). Kdo sedí ve stroji, ten ho řídí; ostatní ho vidí jet.
local world = require("lef.world")
local player = require("lef.player")
local farm = require("lef.farm")
local vehicles = require("lef.vehicles")
local animals = require("lef.animals")
local inventory = require("lef.inventory")
local items = require("lef.items")
local creator = require("lef.creator")
local crops = require("lef.crops")

local M = { role = nil, port = 27016, players = {}, chat = {}, chatOpen = false, chatText = "", addr = "", status = nil,
            cuts = {}, sendT = 0, stateT = 0, swathT = 0, animT = 0, me = 0 }
local GAME = "life-estate-farm"
-- verze protokolu: zvýšit při každé změně stavu, který se posílá spoluhráči (etapa 14–17: půda, sláma, mléčnice, sad)
local VERSION = 2
local sin, cos, rad, sqrt, exp, max, min, floor = math.sin, math.cos, math.rad, math.sqrt, math.exp, math.max, math.min, math.floor
local G, api

local function r1(v) return floor((v or 0) * 100 + 0.5) / 100 end
local function log(t, c) if api and api.log then api.log(t, c) end end

function M.Bind(g, a) G, api = g, a end
function M.Active() return M.role == "host" or M.role == "client" end
function M.IsClient() return M.role == "client" end
function M.IsHost() return M.role == "host" end

-- ------------------------------------------------------------------ odesílání
local applying = false          -- právě aplikujeme zprávu z jiného počítače: háčky nic neposílají
local onAct                     -- žádosti spoluhráče (stánek, mléčnice, sad) – definováno níže
local function send(msg, peer, except)
    if not M.Active() then return end
    lan.send(msg, peer, except)
end

-- host přeposílá zprávy klientů ostatním (except = odesílatel)
local function relay(msg, from)
    if M.role == "host" then send(msg, nil, from) end
end

local function anyPlayers()
    if M.role == "client" then return true end
    for _ in pairs(M.players) do return true end
    return false
end

-- ------------------------------------------------------------------ háčky modulů hry
local function installHooks()
    farm.OnCut = function(mid, k)
        if applying or not M.Active() then return end
        M.cuts[#M.cuts + 1] = { mid, k }
    end
    farm.OnSwath = function(s)
        if applying or not M.Active() then return end
        send({ t = "sw+", u = s.u, x = r1(s.x), z = r1(s.z), yaw = floor(s.yaw or 0), kg = r1(s.kg), dry = r1(s.dry), wet = r1(s.wet) })
    end
    farm.OnSwathKg = function(s)
        if applying or not M.Active() then return end
        send({ t = "swkg", u = s.u, kg = r1(s.kg) })
    end
    farm.OnBarrow = function()
        if applying or not M.Active() then return end
        M.barrowDirty = true
    end
    vehicles.OnSpawn = function(v)
        if applying or not M.Active() then return end
        send({ t = "v+", u = v.uid, kind = v.kind, x = r1(v.x), z = r1(v.z), yaw = floor(v.yaw or 0) })
    end
    vehicles.OnLoad = function(v)
        if applying or not M.Active() or not v.uid then return end
        send({ t = "vload", u = v.uid, hay = r1(v.hay), grass = r1(v.grass), grain = r1(v.grain), gk = v.grainKind, mn = r1(v.manure) })
    end
    -- pole: spoluhráč posílá práci strojů hostiteli (ten ji provede a rozešle stav parcel)
    crops.OnWork = function(work, x, z, fx, fz, width, crop)
        if M.role ~= "client" then return end
        send({ t = "crw", w = work, x = r1(x), z = r1(z), fx = r1(fx), fz = r1(fz), wd = width, crop = crop, from = M.me })
    end
    animals.net = nil
end

local function clearHooks()
    animals.net = nil
    animals.remote = false
    crops.remote = false
    require("lef.build").remote = false
end

-- ------------------------------------------------------------------ vzdálení hráči (postavy)
local function removePlayer(id)
    local p = M.players[id]
    if not p then return end
    if p.view then entity.destroy(p.view) end
    if p.held then entity.destroy(p.held) end
    -- stroje, které řídil, zase stojí
    for _, v in ipairs(vehicles.list) do if v.owner == id then v.owner = nil; v.placed = false end end
    if farm.barrow and farm.barrow.netHeld == id then farm.barrow.netHeld = nil end
    M.players[id] = nil
end

local function addPlayer(id, char, x, z, yaw)
    removePlayer(id)
    if type(char) ~= "table" then char = {} end
    local model, h = player.ModelFor(char)
    x, z = x or world.Layout.spawn.x, z or world.Layout.spawn.z
    local y = world.Ground(x, z)
    local p = { id = id, char = char, name = char.name or "Farmář", x = x, y = y, z = z, yaw = yaw or 0, model = model }
    p.view = _G.world.spawn(model, x, y, z, { fit = h, name = p.name, yaw = yaw or 0 })
    p.anim = "Farm_Idle"
    anim.play(p.view, "Farm_Idle", 0.2, true)
    M.players[id] = p
    return p
end

local function playerCount()
    local n = 1
    for _ in pairs(M.players) do n = n + 1 end
    return n
end

local function updatePlayers(dt)
    local k = 1 - exp(-12 * dt)
    for _, p in pairs(M.players) do
        if p.tx and p.view then
            local dx, dy, dz = p.tx - p.x, p.ty - p.y, p.tz - p.z
            if dx * dx + dz * dz > 100 then p.x, p.y, p.z = p.tx, p.ty, p.tz
            else p.x, p.y, p.z = p.x + dx * k, p.y + dy * k, p.z + dz * k end
            p.yaw = p.yaw + (((p.tyaw or p.yaw) - p.yaw + 540) % 360 - 180) * k
            entity.set_position(p.view, p.x, p.y, p.z)
            entity.set_rotation(p.view, 0, p.yaw, 0)
            entity.set_visible(p.view, p.visible ~= false)
        end
    end
end

-- poloha a animace jednoho hráče (zpráva "p")
local function applyPos(id, m)
    local p = M.players[id]
    if not p then return end
    p.tx, p.ty, p.tz, p.tyaw, p.visible = m.x, m.y, m.z, m.yaw, m.vis ~= false
    if m.a and m.a ~= p.anim and p.view then
        p.anim = m.a
        local once = m.once == true
        anim.play(p.view, m.a, 0.15, not once, once)
        if m.sp then anim.speed(p.view, m.sp) end
    end
    -- nářadí v ruce
    if m.h ~= p.heldModel then
        if p.held then entity.destroy(p.held); p.held = nil end
        p.heldModel = m.h
        local d = m.hid and items.Defs[m.hid]
        if m.h and d and p.view then
            p.held = G.SpawnHeld(m.hid, d)
            p.heldId, p.heldMode = m.hid, nil
        end
    end
    -- úchop podle toho, co spoluhráč dělá (sečení / nabírání = pracovní úchop)
    if p.held then
        local mode = (p.anim == "Farm_Mow" or p.anim == "Farm_Fork") and "work" or "hold"
        if mode ~= p.heldMode then
            p.heldMode = mode
            G.HoldTool(p.held, p.view, p.heldId, mode, p.model)
        end
    end
    -- stroj, který řídí
    if m.vs then
        for _, s in ipairs(m.vs) do
            local v = vehicles.ByUid(s[1])
            if v and v ~= vehicles.driving then
                v.owner = id
                v.tx, v.tz, v.tyaw, v.v = s[2], s[3], s[4], s[5]
                v.hay, v.grass = s[6] or v.hay, s[7] or v.grass
                v.lowered = s[8] == 1
                v.sink = s[11] or v.sink
                local h = s[9] and vehicles.ByUid(s[9]) or nil
                if h ~= v.hitch then
                    if v.hitch then v.hitch.towedBy = nil end
                    v.hitch = h
                    if h then h.towedBy = v end
                end
                local o = s[10] and vehicles.ByUid(s[10]) or nil
                if o ~= v.towing then
                    if v.towing then vehicles.DetachRope(v) end
                    if o then vehicles.AttachRope(v, o, true) end
                end
                if v.k.cap then applying = true; vehicles.UpdateLoad(v); applying = false end
            end
        end
    end
    -- kolečko, které veze
    if m.b and farm.barrow then
        local b = farm.barrow
        b.x, b.z, b.yaw = m.b[1], m.b[2], m.b[3]
        b.hay, b.grass = m.b[4], m.b[5]
        b.netHeld = m.b[6] == 1 and id or nil
        b.netPitch = tonumber(m.b[7])
        if b.held and b.netHeld then b.held = false end
        applying = true; farm.UpdateBarrowFill(); applying = false
    end
end

-- stroje řízené ostatními: plynulý pohyb k poslední známé poloze
local function updateRemoteVehicles(dt)
    local k = 1 - exp(-10 * dt)
    for _, v in ipairs(vehicles.list) do
        if v.tx and v ~= vehicles.driving then
            local dx, dz = v.tx - v.x, v.tz - v.z
            if dx * dx + dz * dz > 400 then v.x, v.z = v.tx, v.tz else v.x, v.z = v.x + dx * k, v.z + dz * k end
            v.yaw = v.yaw + (((v.tyaw or v.yaw) - v.yaw + 540) % 360 - 180) * k
            vehicles.Place(v)
            if v.rope and v.towBy then
                local t = v.towBy
                local mx, mz = (t.x + v.x) / 2, (t.z + v.z) / 2
                local ddx, ddz = v.x - t.x, v.z - t.z
                local len = sqrt(ddx * ddx + ddz * ddz)
                entity.set_position(v.rope, mx, (t.y + v.y) / 2 + 0.7, mz)
                entity.set_rotation(v.rope, 0, math.deg(math.atan(ddx, ddz)), 0)
                entity.set_scale(v.rope, 1, 1, max(0.1, len))
            end
            if math.abs(dx) + math.abs(dz) < 0.01 and math.abs(v.v or 0) < 0.05 then v.tx = nil end
        end
    end
end

-- ------------------------------------------------------------------ moje poloha pro ostatní
local function myPos()
    local m = { t = "p" }
    local v = player.view
    if v then
        local p = entity.get_position(v)
        m.x, m.y, m.z = r1(p.x or p[1]), r1(p.y or p[2]), r1(p.z or p[3])
        m.yaw = floor(vehicles.driving and vehicles.driving.yaw or player.facing)
    else
        local x, y, z = player.Pos()
        m.x, m.y, m.z, m.yaw = r1(x), r1(y - 1), r1(z), floor(player.facing)
    end
    m.a = player.anim or "Farm_Idle"
    m.once = player.actionT and game.time() < player.actionT or nil
    if G.heldModel then m.h = G.heldModel; m.hid = inventory.Selected() end
    local d = vehicles.driving
    m.vis = not (d and d.k.car)
    if d and not d.k.horse then
        local list = { d }
        if d.hitch then list[#list + 1] = d.hitch end
        if d.towing then list[#list + 1] = d.towing end
        m.vs = {}
        for _, v in ipairs(list) do
            m.vs[#m.vs + 1] = { v.uid, r1(v.x), r1(v.z), r1(v.yaw), r1(v.v), r1(v.hay), r1(v.grass), v.lowered and 1 or 0,
                                v.hitch and v.hitch.uid or false, v.towing and v.towing.uid or false, r1(v.sink) }
        end
    end
    local b = farm.barrow
    if b and (b.held or M.barrowDirty) then
        m.b = { r1(b.x), r1(b.z), r1(b.yaw or 0), r1(b.hay), r1(b.grass), b.held and 1 or 0, r1(b.pitch or 0) }
        M.barrowDirty = false
    end
    -- pes hostitele běhá za hostitelem; ostatní ho vidí
    if M.role == "host" and animals.dog then
        local g = animals.dog
        m.dog = { r1(g.x), r1(g.z), floor(g.yaw), g.clip or "Idle", r1(g.animSpeed or 1) }
    end
    return m
end

-- ------------------------------------------------------------------ hostitel: stav světa
function M.Snapshot()
    local e = _G.world.environment() or {}
    local w = _G.world.weather() or {}
    local list = { { id = 0, char = G.char } }
    for id, p in pairs(M.players) do list[#list + 1] = { id = id, char = p.char, x = r1(p.x), z = r1(p.z), yaw = floor(p.yaw) } end
    local hx, _, hz = player.Pos()
    return { v = VERSION, money = G.money, day = G.day, tod = e.time_of_day or 8, snow = w.snow_cover or 0, wet = w.wetness or 0,
             weather = G.lastWeather, clouds = G.lastClouds, farm = farm.Serialize(), vehicles = vehicles.Serialize(),
             animals = animals.Serialize(), crops = crops.Serialize(), rail = require("lef.rail").Serialize(), build = require("lef.build").Serialize(), players = list, hx = r1(hx), hz = r1(hz) }
end

local function economy()
    return { t = "eco", money = r1(G.money), hay = r1(farm.barnHay), grass = r1(farm.barnGrass), fed = animals.fedDay }
end

local function hostState()
    local e = _G.world.environment() or {}
    local w = _G.world.weather() or {}
    local m = economy()
    m.t = "state"
    m.day, m.tod = G.day, r1(e.time_of_day or 12)
    m.weather, m.clouds = G.lastWeather, G.lastClouds
    m.snow, m.wet = r1(w.snow_cover), r1(w.wetness)
    m.an = animals.NetState()
    return m
end

local function swathSync()
    local out = {}
    for _, s in ipairs(farm.swaths) do out[#out + 1] = { s.u, r1(s.kg), r1(s.dry), r1(s.wet) } end
    return { t = "swsync", s = out }
end

-- ------------------------------------------------------------------ příjem zpráv (společné)
local function onChat(m)
    M.chat[#M.chat + 1] = { name = m.name or "?", text = tostring(m.text or ""), t = game.time() }
    while #M.chat > 8 do table.remove(M.chat, 1) end
end

local function applyShared(m, from)
    local t = m.t
    if t == "p" then applyPos(from, m)
    elseif t == "cut" then
        for _, c in ipairs(m.c or {}) do farm.ApplyCut(c[1], c[2]) end
    elseif t == "sw+" then
        if not farm.SwathByUid(m.u) then farm.SpawnSwath(m.x, m.z, m.yaw, m.kg, m.dry, m.wet, m.u) end
    elseif t == "swkg" then
        local s = farm.SwathByUid(m.u)
        if s then
            s.kg = m.kg
            if s.kg <= 0.05 then farm.RemoveSwath(s) else entity.set_scale(s.id, 0.8 + min(0.5, s.kg / 12)) end
        end
    elseif t == "v+" then
        if not vehicles.ByUid(m.u) and vehicles.Kinds[m.kind] then vehicles.Spawn(m.kind, m.x, m.z, m.yaw, { uid = m.u }) end
    elseif t == "vload" then
        local v = vehicles.ByUid(m.u)
        if v then v.hay, v.grass, v.grain, v.grainKind, v.manure = m.hay, m.grass, m.grain or 0, m.gk, m.mn; vehicles.UpdateLoad(v) end
    elseif t == "vfree" then
        local v = vehicles.ByUid(m.u)
        if v and v.owner == from then v.owner = nil end
    elseif t == "chat" then onChat(m)
    end
end

-- ------------------------------------------------------------------ kód hry (místo IP adresy)
local ALPHA = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"   -- 32 znaků bez 0/O a 1/I (nejdou splést)
local P32 = 4294967296

local function ipParts(ip)
    local a, b, c, d = tostring(ip or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not (a and a < 256 and b < 256 and c < 256 and d < 256) then return nil end
    return a, b, c, d
end

-- adresa pro kód: přednost má místní síť, pak VPN (100.x Tailscale), pak cokoli IPv4
local function pickAddress(list)
    local best, score = nil, -1
    for _, ip in ipairs(list or {}) do
        local a, b = ipParts(ip)
        if a and a ~= 127 then
            local sc = (a == 192 and b == 168) and 5 or a == 10 and 4 or (a == 172 and b >= 16 and b < 32) and 3
                or a == 100 and 2 or 1
            if sc > score then best, score = ip, sc end
        end
    end
    return best or "127.0.0.1"
end

function M.EncodeCode(ip, r)
    local a, b, c, d = ipParts(ip)
    if not a then return nil end
    local n = ((a * 256 + b) * 256 + c) * 256 + d
    local v = ((r % 1024) * P32 + n) * 8 + (a + b + c + d + r) % 8      -- 45 bitů = 9 znaků
    local out = {}
    for i = 1, 9 do
        local k = math.floor(v % 32)
        out[10 - i] = ALPHA:sub(k + 1, k + 1)
        v = math.floor(v / 32)
    end
    local t = table.concat(out)
    return t:sub(1, 3) .. "-" .. t:sub(4, 6) .. "-" .. t:sub(7, 9)
end

-- "k7q 2mx-9ab" -> ip, normalizovaný kód | nil, chyba
function M.DecodeCode(text)
    local t = tostring(text or ""):upper():gsub("[^%w]", "")
    if #t ~= 9 then return nil, "Kód má 9 znaků (např. K7Q-2MX-9AB)." end
    local v = 0
    for i = 1, 9 do
        local k = ALPHA:find(t:sub(i, i), 1, true)
        if not k then return nil, "V kódu je neplatný znak „" .. t:sub(i, i) .. "“." end
        v = v * 32 + (k - 1)
    end
    local chk = math.floor(v % 8); v = math.floor(v / 8)
    local n = math.floor(v % P32); local r = math.floor(v / P32)
    local d = n % 256; n = math.floor(n / 256)
    local c = n % 256; n = math.floor(n / 256)
    local b = n % 256; local a = math.floor(n / 256)
    if (a + b + c + d + r) % 8 ~= chk then return nil, "Kód nesedí – zkontroluj ho, prosím." end
    return string.format("%d.%d.%d.%d", a, b, c, d), t:sub(1, 3) .. "-" .. t:sub(4, 6) .. "-" .. t:sub(7, 9)
end

-- kód hry ze jména nalezené hry v místní síti ("Jan – statek  #K7Q-2MX-9AB")
local function codeFromName(name)
    return tostring(name or ""):match("#(%w%w%w%-%w%w%w%-%w%w%w)$")
end
M.CodeFromName = codeFromName

-- ------------------------------------------------------------------ hostitel
function M.Host()
    M.Leave()
    M.myAddress = pickAddress(lan.addresses())
    M.code = M.EncodeCode(M.myAddress, math.random(0, 1023))
    local ok, err = lan.host(M.port, { name = (G.char and G.char.name or "Farmář") .. " – statek  #" .. M.code, game = GAME, max = 4 })
    if not ok then log("Hru se nepodařilo hostovat: " .. tostring(err), "#ffb27a"); M.code = nil; return false end
    M.role = "host"
    M.players = {}
    installHooks()
    log("Hra je otevřená pro přítele. Kód hry: " .. M.code .. " – přítel ho zadá v menu „Hrát s přítelem“.", "#e9c46a")
    return true
end

local function hostMessage(from, m)
    if type(m) ~= "table" then return end
    if m.t == "hello" then
        if m.v ~= VERSION then
            send({ t = "bye", why = "Jiná verze hry – aktualizujte oba Life Estate Farm." }, from)
            lan.kick(from); return
        end
        if m.code and m.code ~= M.code then
            send({ t = "bye", why = "Špatný kód hry – hostitel má jiný kód (hra se mezitím mohla otevřít znovu)." }, from)
            lan.kick(from); return
        end
        local hx, _, hz = player.Pos()
        local p = addPlayer(from, m.char, hx + 2, hz + 1)
        local snap = M.Snapshot()
        snap.t, snap.you = "welcome", from
        send(snap, from)
        send({ t = "join", id = from, char = m.char }, nil, from)
        lan.set_players(playerCount())
        log(p.name .. " se připojil(a) ke hře.", "#e9c46a")
        return
    end
    if not M.players[from] then return end
    if m.t == "p" or m.t == "cut" or m.t == "sw+" or m.t == "swkg" or m.t == "v+" or m.t == "vload" or m.t == "vfree" or m.t == "chat" then
        m.from = from
        applying = true
        applyShared(m, from)
        applying = false
        relay(m, from)
    elseif m.t == "act" then
        onAct(from, m)
    elseif m.t == "crw" then
        if m.w == "plough" or m.w == "sow" or m.w == "harvest" or m.w == "spread" then   -- lis jen u hostitele (balíky)
            crops.Work(m.w, tonumber(m.x) or 0, tonumber(m.z) or 0, tonumber(m.fx) or 0, tonumber(m.fz) or 1,
                min(m.w == "spread" and 8 or 6, tonumber(m.wd) or 3), { crop = crops.CROPS[m.crop or ""] and m.crop or nil, day = G.day })
        end
    elseif m.t == "delta" then
        -- peníze a stodola: klient posílá rozdíly, host je sečte a rozešle výsledek
        G.money = max(0, G.money + (tonumber(m.money) or 0))
        farm.barnHay = max(0, farm.barnHay + (tonumber(m.hay) or 0))
        farm.barnGrass = max(0, farm.barnGrass + (tonumber(m.grass) or 0))
        farm.UpdateBarnBales()
    elseif m.t == "animal" then
        local a = m.i and animals.list[m.i]
        if m.a == "buy" and animals.Kinds[m.kind] then
            local k = animals.Kinds[m.kind]
            local p = animals.PASTURE
            animals.Spawn(m.kind, (p[1] + p[3]) / 2 + math.random() * 6 - 3, (p[2] + p[4]) / 2 + math.random() * 6 - 3, math.random() * 360)
            log(string.format("%s koupil(a) do výběhu: %s.", M.players[from].name, k.name:lower()), "#cfe3b8")
        elseif m.a == "sell" and a and a.kind == m.kind then
            local name = animals.log
            animals.log = function() end
            animals.Sell(a)
            animals.log = name
            log(string.format("%s prodal(a): %s.", M.players[from].name, a.k.name:lower()), "#cfe3b8")
        elseif m.a == "col" and a then
            a.product = max(0, a.product - (tonumber(m.got) or 0))
            a.collectT = 3.0
        elseif m.a == "feed" then
            animals.fedDay = math.max(animals.fedDay, tonumber(m.day) or 0)
        end
        M.stateT = 0
    end
end

-- ------------------------------------------------------------------ akce spoluhráče u stánku, mléčnice a sadu
-- spoluhráč nemá vlastní stav stánku ani sadu: pošle žádost a hostitel ji provede na pravém statku
function M.Act(a, data)
    if M.role ~= "client" then return false end
    local m = data or {}
    m.t, m.a = "act", a
    send(m)
    return true
end

onAct = function(from, m)
    local who = M.players[from] and M.players[from].name or "Spoluhráč"
    local reply = { t = "actret", a = m.a }
    if m.a == "stall" then
        local dairy = require("lef.dairy")
        local back, parts = {}, {}
        for id, n in pairs(type(m.goods) == "table" and m.goods or {}) do
            n = tonumber(n) or 0
            local cap = dairy.STALL_MAX[id]
            if cap and n > 0 then
                local put = min(n, max(0, cap - (dairy.stall[id] or 0)))
                if id == "egg" then put = floor(put) end
                dairy.stall[id] = (dairy.stall[id] or 0) + put
                if n - put > 0.001 then back[id] = n - put end
                if put > 0.001 then parts[#parts + 1] = items.Name(id):lower() end
            elseif n > 0 then back[id] = n end
        end
        dairy.UpdateStall()
        reply.goods = back
        reply.msg = #parts > 0 and "Zboží je na pultu stánku u silnice." or "Na pultu už není místo – zboží ti zůstalo."
        if #parts > 0 then log(who .. " vyložil(a) na pult stánku: " .. table.concat(parts, ", ") .. ".", "#cfe3b8") end
    elseif m.a == "milk" then
        local got = 0
        for _, id in ipairs({ "milk", "goat_milk" }) do
            local n = max(0, tonumber(m[id]) or 0)
            if n > 0 then
                local rest = inventory.Add(id, n) or 0
                if rest > 0.001 then reply.goods = reply.goods or {}; reply.goods[id] = rest end
                got = got + n - rest
            end
        end
        reply.msg = got > 0.001 and string.format("Hostitel převzal %.1f l mléka do mléčnice.", got) or "Hostitel už nemá kam mléko uložit."
        if got > 0.001 then log(string.format("%s přinesl(a) %.1f l mléka do mléčnice.", who, got), "#cfe3b8") end
    elseif m.a == "pick" then
        local orchard = require("lef.orchard")
        local work = orchard.workFn
        orchard.workFn = nil
        local got = orchard.Pick()
        orchard.workFn = work
        reply.msg = got > 0 and string.format("Očesal(a) jsi %.0f kg ovoce do beden v moštárně.", got) or
            "Na stromech teď nic není, nebo jsou bedny v moštárně plné."
        if got > 0 then log(string.format("%s očesal(a) %.0f kg ovoce.", who, got), "#cfe3b8") end
    else
        return
    end
    send(reply, from)
    M.stateT = 0
end

-- ------------------------------------------------------------------ klient
-- addr = kód hry (K7Q-2MX-9AB) nebo adresa (192.168.1.20[:port])
function M.Join(addr, char)
    M.Leave()
    addr = (addr or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local host, port, code
    if addr:match("^[%d%.]+$") or addr:match("^[%d%.]+:%d+$") or addr:match("^[%a][%w%-%.]*%.[%a]+") then
        host, port = addr:match("^([^:]+):(%d+)$")
        host = host or addr
    else
        if addr == "" then M.status = "Zadej kód hry od přítele (např. K7Q-2MX-9AB)."; return false end
        local ip, c = M.DecodeCode(addr)
        if not ip then M.status = c; return false end
        host, code = ip, c
        -- v místní síti může mít hostitel jinou adresu, než je v kódu (víc síťovek): přednost má nalezená hra
        for _, s in ipairs(lan.servers() or {}) do
            if codeFromName(s.name) == c then host, port = s.address, s.port end
        end
    end
    local ok, err = lan.join(host, tonumber(port) or M.port)
    if not ok then M.status = "Připojení selhalo: " .. tostring(err); return false end
    M.role = "joining"
    M.joinChar = char
    M.joinCode = code
    M.status = code and ("Připojuji se ke hře " .. code .. "…") or ("Připojuji se k " .. host .. "…")
    M.joinT = os.time()
    return true
end

local lastEco = {}
local function clientMessage(m)
    if type(m) ~= "table" then return end
    if m.t == "welcome" then
        M.role = "client"
        M.me = m.you or 0
        M.players = {}
        installHooks()
        animals.remote = true
        animals.net = function(req) req.t = "animal"; send(req) end
        lastEco = { money = m.money, hay = m.farm and m.farm.barnHay or 0, grass = m.farm and m.farm.barnGrass or 0 }
        applying = true
        api.StartClient(M.joinChar, m)
        applying = false
        for _, p in ipairs(m.players or {}) do
            if p.id == 0 then M.hostChar = p.char end
            if p.id ~= M.me then addPlayer(p.id, p.char, p.x or m.hx, p.z or m.hz, p.yaw) end
        end
        lastEco = { money = G.money, hay = farm.barnHay, grass = farm.barnGrass }
        M.status = nil
        local host = M.players[0]
        log("Připojeno ke statku hráče " .. (host and host.name or "hostitel") .. ". Peníze a stodola jsou společné.", "#e9c46a")
        return
    end
    if M.role ~= "client" then
        if m.t == "bye" then M.status = m.why or "Hostitel spojení odmítl." end
        return
    end
    local from = m.from or 0
    if m.t == "join" then
        local p = addPlayer(m.id, m.char)
        log(p.name .. " se připojil(a) ke hře.", "#e9c46a")
    elseif m.t == "leave" then
        local p = M.players[m.id]
        if p then log(p.name .. " odešel/odešla ze hry.", "#cfe3b8") end
        removePlayer(m.id)
    elseif m.t == "eco" or m.t == "state" then
        G.money = m.money or G.money
        farm.barnHay, farm.barnGrass = m.hay or farm.barnHay, m.grass or farm.barnGrass
        lastEco = { money = G.money, hay = farm.barnHay, grass = farm.barnGrass }
        farm.UpdateBarnBales()
        if m.fed then animals.fedDay = m.fed end
        if m.t == "state" then
            if m.day and m.day ~= G.day then api.SetDay(m.day) end
            local e = _G.world.environment() or {}
            local d = ((m.tod or 0) - (e.time_of_day or 0) + 36) % 24 - 12
            if math.abs(d) > 0.08 then _G.world.environment({ time_of_day = m.tod }); G.lastTod = m.tod end
            local wkey = m.weather and table.concat({ m.weather.rain or 0, m.weather.snow or 0, m.weather.clouds or 0, m.clouds or 0 }, "/")
            if wkey and wkey ~= M.wkey then
                M.wkey = wkey
                _G.world.weather(m.weather)
                if m.clouds then _G.world.environment({ clouds = m.clouds }) end
                G.snowing = (m.weather.snow or 0) > 0
            end
            local w = _G.world.weather() or {}
            if math.abs((w.snow_cover or 0) - (m.snow or 0)) > 0.12 or math.abs((w.wetness or 0) - (m.wet or 0)) > 0.2 then
                _G.world.weather({ snow_cover = m.snow, wetness = m.wet })
            end
            animals.ApplyNet(m.an, m.fed)
        end
    elseif m.t == "crsync" then
        crops.ApplyNet(m.c)
    elseif m.t == "bsync" then
        if M.role == "client" then require("lef.build").ApplyNet(m.b) end
    elseif m.t == "swsync" then
        for _, e in ipairs(m.s or {}) do
            local s = farm.SwathByUid(e[1])
            if s then s.kg, s.dry, s.wet = e[2], e[3], e[4]; farm.ColorSwath(s) end
        end
    elseif m.t == "actret" then
        for id, n in pairs(type(m.goods) == "table" and m.goods or {}) do inventory.Add(id, tonumber(n) or 0) end
        if m.msg then log(m.msg, "#cfe3b8") end
    elseif m.t == "sleep" then
        farm.Advance(m.hours or 0, _G.world.weather())
        _G.world.environment({ time_of_day = m.tod or 6 })
        G.lastTod = m.tod or 6
        log("Hostitel se vyspal – je ráno.", "#e9c46a")
    elseif m.t == "bye" then
        M.byeWhy = m.why
    else
        if m.t == "p" and m.dog then animals.ApplyDog(m.dog) end
        applying = true
        applyShared(m, from)
        applying = false
    end
end

-- host se vyspal: ostatním se posune čas
function M.Slept(hours, tod)
    if M.role == "host" then send({ t = "sleep", hours = hours, tod = tod }); M.stateT = 0 end
end

-- ------------------------------------------------------------------ hlavní smyčka
function M.Update(dt)
    if not M.role then return end
    -- klient: rozdíly peněz a stodoly proti poslednímu stavu od hostitele (posílat dřív, než přijde další stav)
    if M.role == "client" then
        local dm, dh, dg = G.money - (lastEco.money or G.money), farm.barnHay - (lastEco.hay or farm.barnHay),
            farm.barnGrass - (lastEco.grass or farm.barnGrass)
        if math.abs(dm) > 0.001 or math.abs(dh) > 0.001 or math.abs(dg) > 0.001 then
            send({ t = "delta", money = dm, hay = dh, grass = dg })
            lastEco = { money = G.money, hay = farm.barnHay, grass = farm.barnGrass }
        end
    end
    for _, e in ipairs(lan.poll() or {}) do
        if game.env("VOXARIO_SELFTEST_ONLY") and e.type ~= "message" then
            game.log("LAN událost: " .. tostring(e.type) .. " peer " .. tostring(e.peer) .. " " .. tostring(e.error or e.address or ""))
        end
        if e.type == "connect" and M.role == "joining" then
            -- představit se hostiteli; ten odpoví celým stavem statku
            lan.send({ t = "hello", v = VERSION, char = M.joinChar, code = M.joinCode })
        elseif e.type == "message" then
            if M.role == "host" then hostMessage(e.peer, e.data) else clientMessage(e.data) end
        elseif e.type == "disconnect" then
            if M.role == "host" then
                local p = M.players[e.peer]
                if p then log(p.name .. " odešel/odešla ze hry.", "#cfe3b8") end
                removePlayer(e.peer)
                send({ t = "leave", id = e.peer })
                lan.set_players(playerCount())
            else
                local why = M.byeWhy or "Spojení s hostitelem se přerušilo."
                local wasClient = M.role == "client"
                M.Leave()
                M.status = why
                if wasClient then api.Lost(why) end
                return
            end
        elseif e.type == "failed" then
            M.Leave()
            M.status = "Nepodařilo se připojit: " .. tostring(e.error or "hostitel neodpovídá") ..
                ". Zkontroluj kód a že má hostitel hru otevřenou (a povolenou ve firewallu)."
            return
        end
    end
    if M.role == "joining" and M.joinT and os.time() - M.joinT > 60 then
        M.Leave(); M.status = "Hostitel neodpověděl. Zkontroluj kód a firewall (port " .. M.port .. ")."
    end
    if not M.Active() or G.mode ~= "play" then return end
    updatePlayers(dt)
    updateRemoteVehicles(dt)
    if not anyPlayers() then M.cuts = {}; return end
    M.sendT = M.sendT - dt
    if M.sendT <= 0 then
        M.sendT = 0.1
        local m = myPos()
        if M.role == "client" then m.from = M.me end
        send(m)
        if #M.cuts > 0 then send({ t = "cut", c = M.cuts }); M.cuts = {} end
    end
    if M.role == "host" then
        M.stateT = M.stateT - dt
        local eco = economy()
        local key = table.concat({ eco.money, eco.hay, eco.grass, eco.fed or 0 }, "/")
        if key ~= M.ecoKey then M.ecoKey = key; send(eco) end
        if M.stateT <= 0 then M.stateT = 1.0; send(hostState()) end
        M.cropT = (M.cropT or 0) - dt
        if M.cropT <= 0 and crops.version ~= M.cropV then
            M.cropT, M.cropV = 1.5, crops.version
            send({ t = "crsync", c = crops.Serialize() })
        end
        local build = require("lef.build")
        M.buildT = (M.buildT or 0) - dt
        if M.buildT <= 0 and build.version ~= M.buildV then
            M.buildT, M.buildV = 1.0, build.version
            send({ t = "bsync", b = build.Serialize() })
        end
        M.swathT = M.swathT - dt
        if M.swathT <= 0 then M.swathT = 10; send(swathSync()) end
    end
end

-- vystoupení ze stroje: ostatní ho zase můžou řídit
function M.VehicleFreed(v)
    if M.Active() and v and v.uid then send({ t = "vfree", u = v.uid, from = M.me }) end
end

function M.Leave()
    if M.role then lan.close() end
    for id in pairs(M.players) do removePlayer(id) end
    M.players = {}
    M.role = nil
    M.cuts = {}
    M.ecoKey, M.wkey, M.byeWhy, M.code, M.joinCode = nil, nil, nil, nil, nil
    clearHooks()
end

-- ------------------------------------------------------------------ chat [Enter]
function M.Say(text)
    text = tostring(text or ""):sub(1, 160)
    if text:gsub("%s", "") == "" then return end
    local m = { t = "chat", name = G.char and G.char.name or "Farmář", text = text, from = M.me }
    onChat(m)
    send(m)
end

function M.HandleKeys(typing)
    if not M.Active() then return end
    if not M.chatOpen and not typing and input.pressed("Enter") then M.chatOpen = true; M.chatFocus = true; M.chatText = "" end
end

function M.ChatOpen() return M.chatOpen end

function M.DrawChat()
    if not M.Active() then return end
    local sw, sh = ui.screen()
    local now = game.time()
    local y = sh - 330
    for i = #M.chat, 1, -1 do
        local c = M.chat[i]
        if M.chatOpen or now - c.t < 12 then
            ui.text(24, y, c.name .. ": " .. c.text, { size = 20, color = "#f1ede2", shadow = true })
            y = y - 26
        end
    end
    if M.chatOpen then
        ui.window("Chat##lefcoop", 20, sh - 296, 520, 56, { title = false, move = false, resize = false, background = true,
            font = "body", font_size = 22 }, function()
            ui.item_width(-1)
            local text, _, enter = ui.input("##chat", M.chatText, { hint = "Zpráva pro ostatní (Enter odešle, Esc zavře)", max = 160,
                focus = M.chatFocus })
            M.chatFocus = false
            M.chatText = text
            if enter then M.Say(M.chatText); M.chatText = ""; M.chatOpen = false end
        end)
        if input.pressed("Escape") then M.chatOpen = false end
    end
end

-- jmenovky nad ostatními hráči + seznam hráčů vpravo nahoře
function M.DrawLabels()
    if not M.Active() then return end
    for _, p in pairs(M.players) do
        if p.view then ui.world_label(p.x, p.y + 2.05, p.z, p.name, { size = 20, color = "#e9c46a", max_distance = 140 }) end
    end
    local sw = ui.screen()
    local lines = { (M.role == "host" and "Hostuješ" or "Hra s přítelem") .. " · hráčů " .. playerCount() }
    if M.role == "host" and M.code then lines[#lines + 1] = "Kód hry pro přítele: " .. M.code end
    for i, l in ipairs(lines) do ui.text(sw - 24, 120 + (i - 1) * 24, l, { align = "right", size = 18, color = "#cfe3b8", shadow = true }) end
end

-- ------------------------------------------------------------------ menu „Hrát s přítelem“
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a0"
function M.DrawMenu(button)
    local sw, sh = ui.screen()
    local list = creator.list or creator.LoadList()
    ui.rect(80, 80, 980, sh - 160, "#0f1411e8", 12)
    ui.font("h1"); ui.text(120, 110, "Hrát s přítelem", { size = 44, color = ACCENT }); ui.pop_font()
    ui.text(120, 170, "Statek hostuje přímo tvůj počítač – žádný server. Hostitel dostane kód hry, přítel ho jen opíše.",
        { size = 20, color = DIM, wrap = 900 })
    if #list == 0 then
        ui.text(120, 240, "Nejdřív si vytvoř postavu (Nová postava).", { size = 24, color = TEXT })
        if button(120, sh - 140, 260, 52, "Zpět") then return { action = "back" } end
        return nil
    end
    M.charIdx = M.charIdx or 1
    if M.charIdx > #list then M.charIdx = 1 end
    local c = list[M.charIdx]
    ui.text(120, 230, "Postava:", { size = 22, color = DIM })
    if button(240, 220, 420, 48, c.name .. "  ·  " .. creator.CityById(c.city).name .. "  (změnit)") then
        M.charIdx = M.charIdx % #list + 1
    end
    -- hostovat
    ui.text(120, 300, "Hostovat můj statek", { size = 26, color = ACCENT })
    ui.text(120, 334, "Hraješ své uložené hospodářství, přítel přijde na návštěvu a pomáhá. Kód hry uvidíš vpravo nahoře.", { size = 19, color = DIM })
    if button(120, 368, 300, 54, "Hostovat hru", true) then return { action = "host", char = c } end
    -- připojit kódem
    ui.text(120, 450, "Připojit se k příteli", { size = 26, color = ACCENT })
    if M.role ~= "joining" and (not M.discT or game.time() - M.discT > 3) then
        M.discT = game.time()
        lan.discover(M.port, GAME)
    end
    ui.text(120, 488, "Kód hry od přítele:", { size = 20, color = DIM })
    local joinNow = false
    ui.window("Kód##lefcoop", 120, 518, 420, 56, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.item_width(-1)
        local t, _, enter = ui.input("##addr", M.addr or "", { hint = "např. K7Q-2MX-9AB", max = 64 })
        M.addr = t
        if enter then joinNow = true end
    end)
    if button(560, 518, 200, 50, M.role == "joining" and "Připojuji…" or "Připojit") or joinNow then
        if M.role ~= "joining" then M.Join(M.addr, c) end
    end
    -- hry nalezené v místní síti: stačí kliknout (kód se vezme z nalezené hry)
    local servers = lan.servers() or {}
    local y = 590
    ui.text(120, y, #servers == 0 and "Hledám hry v místní síti…" or "Hry v místní síti:", { size = 20, color = DIM }); y = y + 34
    for _, s in ipairs(servers) do
        local code = codeFromName(s.name)
        local label = string.format("%s  ·  %d/%d hráčů", (s.name or ""):gsub("%s*#[%w%-]+$", ""), s.players, s.max)
        if button(120, y, 640, 50, label) and M.role ~= "joining" then
            M.addr = code or (s.address .. (s.port ~= M.port and (":" .. s.port) or ""))
            M.Join(M.addr, c)
        end
        y = y + 60
        if y > sh - 300 then break end
    end
    y = math.max(y, 560)
    if M.status then ui.text(120, y + 20, M.status, { size = 20, color = "#ffb27a", wrap = 880 }) end
    if button(120, sh - 140, 260, 52, "Zpět") then
        if M.role == "joining" then M.Leave() end
        M.status = nil
        return { action = "back" }
    end
    return nil
end

return M
