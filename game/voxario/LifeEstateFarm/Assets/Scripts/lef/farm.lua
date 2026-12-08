-- Práce na louce: sečení kosou (tráva se v enginu skutečně zkrátí – world.grass_cut), řádky posečené trávy,
-- které na slunci schnou na seno (déšť je zase namočí), nabírání vidlemi, kolečko (80 kg) a uskladnění
-- ve stodole. Tráva na louce pomalu dorůstá. Výnos: 2 x 2 m vzrostlé louky = asi 1 kg sena.
local world = require("lef.world")
local player = require("lef.player")
local inventory = require("lef.inventory")
local items = require("lef.items")

local M = { swaths = {}, barnHay = 0, barnGrass = 0, cells = {}, log = nil }

-- háček pro kroniku statku (přepíše main.lua)
function M.OnHay(kg) end
local CELL = 2.0
local CARRY = 20          -- kg v náručí / batohu
local BARROW_CAP = 80     -- kg v kolečku
local sin, cos, rad, sqrt, floor, max, min = math.sin, math.cos, math.rad, math.sqrt, math.floor, math.max, math.min

-- ------------------------------------------------------------------ mřížka louky (růst trávy)
local function meadowGrid(m)
    local r = m.rect
    m.nx = floor((r[3] - r[1]) / CELL)
    m.nz = floor((r[4] - r[2]) / CELL)
    m.growth = m.growth or {}
    return m
end

function M.Init()
    for _, m in ipairs(world.Layout.meadows) do meadowGrid(m) end
end

local function cellOf(m, x, z)
    local i = floor((x - m.rect[1]) / CELL)
    local j = floor((z - m.rect[2]) / CELL)
    if i < 0 or j < 0 or i >= m.nx or j >= m.nz then return nil end
    return j * m.nx + i, m.rect[1] + (i + 0.5) * CELL, m.rect[2] + (j + 0.5) * CELL
end

local function growthOf(m, k) return m.growth[k] or 1.0 end

-- viditelná výška trávy po krocích (nepřestavovat buňky trávy každý snímek)
local function level(g)
    if g >= 0.95 then return 1.0 end
    return max(0.12, floor(g * 5 + 0.5) / 5)
end

local function applyCell(cx, cz, g)
    if world.grass and _G.world.grass_cut then _G.world.grass_cut(world.grass, cx, cz, 0.75, level(g)) end
end

-- ------------------------------------------------------------------ řádky (posečená tráva / seno)
local GREEN, STRAW = { 0.42, 0.56, 0.2 }, { 0.82, 0.72, 0.42 }

local function swathColor(s)
    local d, w = s.dry, s.wet or 0
    local c = {}
    for i = 1, 3 do c[i] = (GREEN[i] * (1 - d) + STRAW[i] * d) * (1 - w * 0.35) end
    return c
end

-- jednoznačné id řádku (kooperace: řádky se posílají mezi hráči)
M.uidN = 0
function M.NewUid()
    M.uidPrefix = M.uidPrefix or string.format("s%x_", math.floor(game.time() * 1000) % 1048576 + math.random(1, 1e6))
    M.uidN = M.uidN + 1
    return M.uidPrefix .. M.uidN
end

function M.SwathByUid(u)
    for _, s in ipairs(M.swaths) do if s.u == u then return s end end
end

-- posečená buňka z jiného počítače (kooperace)
function M.ApplyCut(mid, k)
    for _, m in ipairs(world.Layout.meadows) do
        if m.id == mid and m.nx then
            m.growth[k] = 0.12
            local i, j = k % m.nx, floor(k / m.nx)
            applyCell(m.rect[1] + (i + 0.5) * CELL, m.rect[2] + (j + 0.5) * CELL, 0.12)
            return
        end
    end
end

function M.SpawnSwath(x, z, yaw, kg, dry, wet, u)
    local y = world.Height(x, z)
    local s = { x = x, z = z, yaw = yaw, kg = kg, dry = dry or 0, wet = wet or 0, u = u or M.NewUid() }
    s.id = _G.world.spawn("Models/farm/hay_swath.glb", x, y, z, { yaw = yaw, name = "Řádek trávy",
        scale = 0.8 + min(0.5, kg / 12) })
    s.shown = -1
    M.swaths[#M.swaths + 1] = s
    M.ColorSwath(s)
    if not u and M.OnSwath then M.OnSwath(s) end
    return s
end

function M.ColorSwath(s)
    local key = floor(s.dry * 10) + floor((s.wet or 0) * 3) * 100
    if key == s.shown then return end
    s.shown = key
    entity.material_color(s.id, "*", swathColor(s))
end

function M.RemoveSwath(s)
    entity.destroy(s.id)
    for i, o in ipairs(M.swaths) do if o == s then table.remove(M.swaths, i); break end end
end

function M.ClearAll()
    for _, s in ipairs(M.swaths) do entity.destroy(s.id) end
    M.swaths = {}
    if M.barrow and M.barrow.id then entity.destroy(M.barrow.id); if M.barrow.fill then entity.destroy(M.barrow.fill) end end
    M.barrow = nil
    for _, b in ipairs(M.barnBales or {}) do entity.destroy(b) end
    M.barnBales = {}
    if world.grass then _G.world.grass_cut(world.grass) end
    for _, m in ipairs(world.Layout.meadows) do m.growth = {} end
end

-- ------------------------------------------------------------------ sečení
M.pending = { kg = 0, x = 0, z = 0, n = 0 }

local function flushSwath(yaw)
    local p = M.pending
    if p.kg <= 0.05 then return end
    M.SpawnSwath(p.x / p.n, p.z / p.n, yaw, p.kg, 0, 0)
    M.pending = { kg = 0, x = 0, z = 0, n = 0 }
end

-- jeden záběr kosou před hráčem (oblouk ~2,6 m); vrací posečené kg
function M.Swing()
    local px, _, pz = player.Pos()
    local fx, fz = sin(rad(player.facing)), cos(rad(player.facing))
    local cx, cz = px + fx * 1.1, pz + fz * 1.1
    local m = world.MeadowAt(cx, cz)
    if M.snowBlock then return 0, m ~= nil, "snow" end
    if not m then
        -- mimo louku jen zkrátí trávu (okrasný trávník), výnos žádný
        if world.grass then _G.world.grass_cut(world.grass, cx, cz, 1.2, 0.2) end
        return 0, false
    end
    local got = 0
    for dz = -1, 1 do
        for dx = -1, 1 do
            local k, ccx, ccz = cellOf(m, cx + dx * CELL * 0.6, cz + dz * CELL * 0.6)
            if k then
                local g = growthOf(m, k)
                local ddx, ddz = ccx - cx, ccz - cz
                if g > 0.3 and ddx * ddx + ddz * ddz < 2.0 * 2.0 then
                    got = got + g * 1.0
                    m.growth[k] = 0.12
                    if M.OnCut then M.OnCut(m.id, k) end
                    applyCell(ccx, ccz, 0.12)
                end
            end
        end
    end
    if got > 0 then
        -- řádek padá vlevo od sekáče (jako při ručním sečení)
        local lx, lz = -fz, fx
        local p = M.pending
        p.kg = p.kg + got
        p.x, p.z, p.n = p.x + cx + lx * 0.9, p.z + cz + lz * 0.9, p.n + 1
        if p.kg >= 4.5 then flushSwath(player.facing - 90) end
    end
    return got, true
end

-- sečení strojem: pruh šířky width napříč směrem jízdy (fx, fz) v bodě (cx, cz); posečená hmota se sbírá
-- a každých ~30 kg padá řádek do středu záběru (jako za diskovou sekačkou)
M.machinePending = { kg = 0, x = 0, z = 0, n = 0 }
function M.MowStrip(cx, cz, fx, fz, width, yaw)
    if M.snowBlock then return 0 end
    local m = world.MeadowAt(cx, cz)
    local lx, lz = -fz, fx
    local got = 0
    local steps = math.max(2, math.floor(width / CELL + 0.5))
    for i = 0, steps - 1 do
        local o = (i + 0.5) / steps * width - width / 2
        local x, z = cx + lx * o, cz + lz * o
        local mm = m or world.MeadowAt(x, z)
        if mm then
            local k, ccx, ccz = cellOf(mm, x, z)
            if k and growthOf(mm, k) > 0.3 then
                got = got + growthOf(mm, k)
                mm.growth[k] = 0.12
                if M.OnCut then M.OnCut(mm.id, k) end
                applyCell(ccx, ccz, 0.12)
            end
        elseif world.grass then
            _G.world.grass_cut(world.grass, x, z, 1.0, 0.2)
        end
    end
    if got > 0 then
        local p = M.machinePending
        p.kg, p.x, p.z, p.n = p.kg + got, p.x + cx, p.z + cz, p.n + 1
        if p.kg >= 30 then
            M.SpawnSwath(p.x / p.n, p.z / p.n, yaw, p.kg, 0, 0)
            M.machinePending = { kg = 0, x = 0, z = 0, n = 0 }
        end
    end
    return got
end

function M.FlushMachine(yaw)
    local p = M.machinePending
    if p.kg > 0.5 then M.SpawnSwath(p.x / p.n, p.z / p.n, yaw, p.kg, 0, 0) end
    M.machinePending = { kg = 0, x = 0, z = 0, n = 0 }
end

-- ------------------------------------------------------------------ nádoby na seno: kolečko a vleky
-- vleky registruje lef/vehicles (M.Containers = function(x, z, r) -> {hay, grass, cap, name, Changed}?)
function M.NearContainer(r, x, z)
    if not x then x, _, z = player.Pos() end
    if M.barrow and M.NearBarrow(r) then
        return { box = M.barrow, cap = BARROW_CAP, name = "kolečka", Changed = M.UpdateBarrowFill }
    end
    if M.Containers then return M.Containers(x, z, r) end
end

local function containerLoad(c) return c.box.hay + c.box.grass + (c.box.grain or 0) end

-- ------------------------------------------------------------------ kolečko
function M.SpawnBarrow(x, z, yaw, hay, grass)
    local y = world.Height(x, z)
    M.barrow = { x = x, z = z, yaw = yaw or 0, hay = hay or 0, grass = grass or 0, held = false, groundY = y }
    M.barrow.id = _G.world.spawn("Models/tools/wheelbarrow.glb", x, y + 0.36, z, { fit = 0.72, yaw = yaw or 0, name = "Kolečko" })
    M.barrow.fill = _G.world.spawn("Models/tools/hay_bale.glb", x, y + 0.6, z, { fit = 0.3, name = "Náklad kolečka" })
    M.UpdateBarrowFill()
end

function M.BarrowLoad() return M.barrow and (M.barrow.hay + M.barrow.grass) or 0 end

function M.UpdateBarrowFill()
    local b = M.barrow
    if not b then return end
    local f = M.BarrowLoad() / BARROW_CAP
    entity.set_visible(b.fill, f > 0.01)
    if f > 0.01 then
        local green = b.grass / max(0.01, M.BarrowLoad())
        entity.material_color(b.fill, "*", { 1 - 0.45 * green, 1 - 0.2 * green, 1 - 0.6 * green })
        entity.set_scale(b.fill, 0.3 + 0.25 * f, 0.18 + 0.32 * f, 0.36 + 0.15 * f)
    end
    if M.OnBarrow then M.OnBarrow() end
end

local function placeBarrow(dt)
    local b = M.barrow
    if not b then return end
    if b.held then
        local px, _, pz = player.Pos()
        local fx, fz = sin(rad(player.facing)), cos(rad(player.facing))
        b.x, b.z = px + fx * 1.15, pz + fz * 1.15
        b.yaw = player.facing + 90
    end
    -- povrch hledat jen kousek nad nohama / nad posledním místem (pod přístřeškem by paprsek shora trefil střechu)
    local from = (b.held and player.viewY or b.groundY or world.Height(b.x, b.z)) + 1.0
    local y = world.Ground(b.x, b.z, from, player.body)
    b.groundY = y
    entity.set_position(b.id, b.x, y + 0.36, b.z)
    entity.set_rotation(b.id, b.held and -6 or 0, b.yaw, 0)
    entity.set_position(b.fill, b.x, y + 0.62, b.z)
    entity.set_rotation(b.fill, 0, b.yaw, 0)
end

function M.NearBarrow(r)
    if not M.barrow or M.barrow.netHeld then return false end
    local px, _, pz = player.Pos()
    local dx, dz = M.barrow.x - px, M.barrow.z - pz
    return dx * dx + dz * dz < (r or 2.2) ^ 2
end

function M.ToggleBarrow()
    local b = M.barrow
    if not b then return end
    b.held = not b.held
    M.Log(b.held and "Vezmeš kolečko. [E] ho zase položí." or "Kolečko stojí.")
    if M.OnBarrow then M.OnBarrow() end
end

-- ------------------------------------------------------------------ vidle
function M.CarryKg() return inventory.Count("hay") + inventory.Count("grass") end

function M.NearSwath(r)
    local px, _, pz = player.Pos()
    local fx, fz = sin(rad(player.facing)), cos(rad(player.facing))
    local best, bd
    for _, s in ipairs(M.swaths) do
        local dx, dz = s.x - (px + fx * 0.8), s.z - (pz + fz * 0.8)
        local d = dx * dx + dz * dz
        if d < (r or 2.0) ^ 2 and (not bd or d < bd) then best, bd = s, d end
    end
    return best
end

-- nabrat řádek: do kolečka (je-li u hráče), jinak do náruče
function M.Fork()
    local s = M.NearSwath(2.2)
    if not s then return false, "Tady není žádný řádek trávy." end
    local kind = s.dry >= 0.9 and s.wet < 0.2 and "hay" or "grass"
    local take = min(s.kg, 6)
    local where
    local c = M.NearContainer(4.0)
    if c and (c.box.grain or 0) > 1 then return false, "Na vleku je obilí – seno se k němu nenakládá." end
    if c then
        local room = c.cap - containerLoad(c)
        take = min(take, room)
        if take <= 0.05 then
            return false, string.format("Nádoba %s je plná (%.0f kg). Odvez ji do stodoly nebo do výkupny.", c.name, c.cap)
        end
        c.box[kind] = c.box[kind] + take
        if c.Changed then c.Changed() end
        where = "do " .. c.name
    else
        local room = CARRY - M.CarryKg()
        take = min(take, room)
        if take <= 0.05 then return false, "Víc neuneseš (20 kg). Přivez si kolečko z kůlny." end
        local left = inventory.Add(kind, take)
        take = take - left
        if take <= 0.05 then return false, "Batoh je plný." end
        where = "do náruče"
    end
    s.kg = s.kg - take
    if s.kg <= 0.05 then M.RemoveSwath(s) else entity.set_scale(s.id, 0.8 + min(0.5, s.kg / 12)) end
    if M.OnSwathKg then M.OnSwathKg(s) end
    return true, string.format("%s %.1f kg %s", items.Name(kind), take, where)
end

-- ------------------------------------------------------------------ stodola
function M.InBarn()
    local x, _, z = player.Pos()
    local lx, lz = world.Local("barn", x, z)
    return math.abs(lx) < 12.5 and math.abs(lz) < 7.5
end

function M.UnloadToBarn()
    local hay, grass = inventory.Count("hay"), inventory.Count("grass")
    inventory.Remove("hay", hay)
    inventory.Remove("grass", grass)
    local c = M.NearContainer(9)
    if c then
        hay, grass = hay + c.box.hay, grass + c.box.grass
        c.box.hay, c.box.grass = 0, 0
        if c.Changed then c.Changed() end
    end
    M.barnHay = M.barnHay + hay
    if hay > 0 and M.OnHay then M.OnHay(hay) end
    M.barnGrass = M.barnGrass + grass
    M.UpdateBarnBales()
    return hay, grass
end

-- vizuál zásob: balíky v rohu stodoly (1 balík = 20 kg)
function M.UpdateBarnBales()
    M.barnBales = M.barnBales or {}
    local want = min(90, floor((M.barnHay + M.barnGrass) / 20))
    while #M.barnBales < want do
        local i = #M.barnBales
        local col, row, lay = i % 6, floor(i / 6) % 5, floor(i / 30)
        local lx, lz = -10.8 + row * 0.95, -6.0 + col * 0.5
        local x, z, b = world.ToWorld("barn", lx, lz)
        M.barnBales[#M.barnBales + 1] = _G.world.spawn("Models/tools/hay_bale.glb", x, b.y + 0.32 + lay * 0.42, z,
            { fit = 0.42, yaw = b.yaw, name = "Balík sena" })
    end
    while #M.barnBales > want do entity.destroy(table.remove(M.barnBales)) end
end

-- ------------------------------------------------------------------ čas: schnutí, déšť, růst
local accum, accHours = 0, 0
function M.Update(dt, gameHours, weather)
    placeBarrow(dt)
    accum = accum + dt
    accHours = accHours + (gameHours or 0)
    if accum < 1.0 then return end
    accum = 0
    local hours = accHours
    accHours = 0
    M.Advance(hours, weather)
end

-- posun času o `hours` herních hodin (schnutí, déšť, dorůstání; i spánek)
function M.Advance(hours, weather)
    local rain = weather and (weather.rain_now or weather.rain or 0) or 0
    local wetness = weather and weather.wetness or 0
    for _, s in ipairs(M.swaths) do
        if rain > 0.1 then
            s.wet = min(1, (s.wet or 0) + hours * 1.2 * rain)
            s.dry = max(0, s.dry - hours * 0.05 * rain)
        else
            -- nejdřív oschne povrch (mokro), pak se suší tráva; v noci (gameHours se počítá i tak) pomaleji
            if (s.wet or 0) > 0 then s.wet = max(0, s.wet - hours * 0.5 * (1 - wetness * 0.6))
            else s.dry = min(1, s.dry + hours * 0.25 * (M.dryFactor or 1) * (1 - wetness * 0.7)) end
        end
        M.ColorSwath(s)
    end
    -- dorůstání trávy: v květnu plná výška asi za 16 herních hodin, v zimě neroste (lef/seasons)
    for _, m in ipairs(world.Layout.meadows) do
        for k, g in pairs(m.growth) do
            local ng = min(1, g + hours * 0.045 * (M.growFactor or 1))
            if level(ng) ~= level(g) then
                local i, j = k % m.nx, floor(k / m.nx)
                applyCell(m.rect[1] + (i + 0.5) * CELL, m.rect[2] + (j + 0.5) * CELL, ng)
            end
            if ng >= 0.999 then m.growth[k] = nil else m.growth[k] = ng end
        end
    end
end

-- ------------------------------------------------------------------ uložení
function M.Serialize()
    local out = { swaths = {}, barnHay = M.barnHay, barnGrass = M.barnGrass, meadows = {} }
    for _, s in ipairs(M.swaths) do
        out.swaths[#out.swaths + 1] = { math.floor(s.x * 10) / 10, math.floor(s.z * 10) / 10, math.floor(s.yaw),
            math.floor(s.kg * 100) / 100, math.floor(s.dry * 100) / 100, math.floor((s.wet or 0) * 100) / 100, s.u }
    end
    if M.barrow then
        local b = M.barrow
        out.barrow = { b.x, b.z, b.yaw, b.hay, b.grass }
    end
    for _, m in ipairs(world.Layout.meadows) do
        local g = {}
        for k, v in pairs(m.growth) do g[#g + 1] = { k, math.floor(v * 100) / 100 } end
        out.meadows[m.id] = g
    end
    return out
end

function M.Deserialize(d, shedX, shedZ)
    M.ClearAll()
    d = d or {}
    M.barnHay, M.barnGrass = tonumber(d.barnHay) or 0, tonumber(d.barnGrass) or 0
    for _, s in ipairs(d.swaths or {}) do M.SpawnSwath(s[1], s[2], s[3], s[4], s[5], s[6], s[7] or M.NewUid()) end
    local b = d.barrow
    if b then M.SpawnBarrow(b[1], b[2], b[3], b[4], b[5]) else M.SpawnBarrow(shedX, shedZ, 90, 0, 0) end
    for _, m in ipairs(world.Layout.meadows) do
        m.growth = {}
        for _, e in ipairs((d.meadows or {})[m.id] or {}) do
            local k, g = e[1], e[2]
            m.growth[k] = g
            local i, j = k % m.nx, floor(k / m.nx)
            applyCell(m.rect[1] + (i + 0.5) * CELL, m.rect[2] + (j + 0.5) * CELL, g)
        end
    end
    M.UpdateBarnBales()
end

M.Flush = flushSwath
M.BarrowCap = BARROW_CAP
M.Carry = CARRY

return M
