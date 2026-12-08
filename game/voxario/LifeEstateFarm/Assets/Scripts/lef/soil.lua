-- Půda a hnojení (etapa 14): hnojiště za stodolou, kam zvířata denně přidávají hnůj (podle druhu a počtu),
-- nakládání do rozmetadla [U] a dovoz hnoje od souseda, když vlastní nestačí. Úrodnost parcel, pohnojené buňky
-- a střídání plodin počítá lef/crops.lua; tady je jen hromada hnoje a její vzhled.
-- Modely z tools/lef_soil.py (betonová plocha se zídkami, hrouda hnoje zvětšovaná podle množství).
local world = require("lef.world")
local items = require("lef.items")
local M = { manure = 0, total = 0, ents = {} }
local floor, min, max, sqrt, sin, cos, rad = math.floor, math.min, math.max, math.sqrt, math.sin, math.cos, math.rad

M.HEAP = { x = -72, z = 4, yaw = 90 }          -- střed betonové plochy, otevřená strana míří ke stodole (+X)
M.CAP = 40000                                   -- kg, plná hnojiště (hromada až 2,6 m)
M.START = 6000                                  -- na začátku hry leží na hnojišti hnůj po předchozím hospodáři
M.BUY_KG, M.BUY_PRICE = 5000, 95               -- dovoz od souseda: 5 t za 95 € (~19 €/t)
-- kg hnoje za den na kus (s podestýlkou)
M.PER_DAY = { cow = 45, horse = 25, pig = 6, goat = 3, sheep = 3, ram = 3.5, hen = 0.15, rooster = 0.15 }

function M.getMoney() return 0 end
function M.addMoney(v) end
function M.log(text, color) end
function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- bod před otevřenou stranou (sem couvá rozmetadlo, sem chodí hráč)
function M.Front(dist)
    local fx, fz = sin(rad(M.HEAP.yaw)), cos(rad(M.HEAP.yaw))
    dist = dist or 6.5
    return M.HEAP.x + fx * dist, M.HEAP.z + fz * dist
end

function M.Build()
    M.Destroy()
    local h = M.HEAP
    local y = world.Height(h.x, h.z)
    M.ents.pad = _G.world.spawn("Models/farm/manure_pad.glb", h.x, y, h.z, { yaw = h.yaw, collider = "mesh", name = "Hnojiště" })
    -- tráva na betonu a na příjezdu neroste
    if world.grass and _G.world.grass_cut then
        for _, d in ipairs({ -6, -2, 2, 6, 10 }) do
            local fx, fz = M.Front(d)
            _G.world.grass_cut(world.grass, fx, fz, 6.5, 0)
        end
    end
    M.UpdatePile()
end

function M.Destroy()
    for _, id in pairs(M.ents) do entity.destroy(id) end
    M.ents = {}
end

-- hromada roste podle množství (do výšky i do plochy)
function M.UpdatePile()
    local f = min(1, M.manure / M.CAP)
    if M.manure < 60 then
        if M.ents.pile then entity.destroy(M.ents.pile); M.ents.pile = nil end
        return
    end
    local h = M.HEAP
    if not M.ents.pile then
        M.ents.pile = _G.world.spawn("Models/farm/manure_pile.glb", h.x, world.Height(h.x, h.z) + 0.1, h.z,
            { yaw = h.yaw, name = "Hromada hnoje" })
    end
    local s = 0.45 + 0.55 * min(1, f * 2.5)
    entity.set_scale(M.ents.pile, s, 0.12 + 2.5 * f, s)
end

-- denní přírůstek od zvířat; counts = { druh = počet }
function M.NewDay(counts, factor)
    local add = 0
    for kind, n in pairs(counts or {}) do add = add + (M.PER_DAY[kind] or 0) * n end
    add = add * (factor or 1)      -- podestýlka ze slámy (lef/straw.lua) přidá až 30 %
    if add <= 0 then return 0 end
    local before = M.manure
    M.manure = min(M.CAP, M.manure + add)
    if before < M.CAP and M.manure >= M.CAP then M.log("Hnojiště je plné – rozvez hnůj na pole rozmetadlem.", "#ffb27a") end
    M.UpdatePile()
    return add
end

-- rozmetadlo u hnojiště (oj nebo korba do 9 m od otevřené strany)
function M.Near(v)
    local fx, fz = M.Front(4.0)
    local dx, dz = v.x - fx, v.z - fz
    return dx * dx + dz * dz < 9.0 * 9.0
end

-- naložit hnůj do rozmetadla; vrací text pro hráče
function M.Load(sp)
    local cap = sp.k.manureCap or 0
    local free = cap - (sp.manure or 0)
    if free < 1 then return "Rozmetadlo je plné – vyjeď na pole a spusť ho [L]." end
    if M.manure < 1 then return string.format("Hnojiště je prázdné. Hnůj od souseda: [E] u hnojiště, %s za %d t.",
        items.Money(M.BUY_PRICE), M.BUY_KG / 1000) end
    local kg = min(free, M.manure)
    M.manure = M.manure - kg
    sp.manure = (sp.manure or 0) + kg
    M.UpdatePile()
    return string.format("Naloženo %.1f t hnoje (na hnojišti zbývá %.1f t). Na poli spusť rozmetadlo [L].", kg / 1000, M.manure / 1000)
end

-- dovoz hnoje od souseda
function M.Buy()
    if M.manure + M.BUY_KG > M.CAP then M.log("Na hnojiště se už tolik nevejde.", "#ffb27a"); return false end
    if M.getMoney() < M.BUY_PRICE then M.log("Na dovoz hnoje nemáš peníze.", "#ffb27a"); return false end
    M.addMoney(-M.BUY_PRICE)
    M.manure = M.manure + M.BUY_KG
    M.UpdatePile()
    M.log(string.format("Soused přivezl %d t hnoje za %s.", M.BUY_KG / 1000, items.Money(M.BUY_PRICE)), "#e9c46a")
    return true
end

-- [E] pěšky u hnojiště
function M.Interaction(px, pz, client)
    local fx, fz = M.Front(3.0)
    local dx, dz = px - M.HEAP.x, pz - M.HEAP.z
    local ex, ez = px - fx, pz - fz
    if dx * dx + dz * dz > 10 * 10 and ex * ex + ez * ez > 4 * 4 then return nil end
    local head = string.format("Hnojiště: %.1f t hnoje", M.manure / 1000)
    if client then return head .. " (spravuje hostitel)", nil end
    return string.format("%s  ·  [E] dovézt %d t od souseda za %s", head, M.BUY_KG / 1000, items.Money(M.BUY_PRICE)), M.Buy
end

function M.Serialize() return { manure = floor(M.manure + 0.5), total = floor(M.total + 0.5) } end

function M.Deserialize(d)
    d = type(d) == "table" and d or {}
    M.manure = max(0, min(M.CAP, tonumber(d.manure) or M.START))
    M.total = tonumber(d.total) or 0
    M.UpdatePile()
end

function M.NewGame()
    M.manure, M.total = M.START, 0
    M.UpdatePile()
end

return M
