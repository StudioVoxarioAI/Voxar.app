-- Sláma a balíky (etapa 15): po sklizni pšenice a ječmene zůstane na strništi řádek slámy, svinovací lis z něj
-- dělá kulaté balíky (280 kg), které padají za lis na pole. Na vlek za traktorem se naloží [U] (7 balíků),
-- u stohu vedle stodoly se složí [U]. Ze stohu se denně bere podestýlka pro zvířata – s podestýlkou dávají
-- o 30 % víc hnoje (lef/soil.lua). Přebytek slámy koupí soused [E] u stohu.
-- Modely z tools/lef_straw.py (balík, lis, řádek slámy na buňce pole).
local world = require("lef.world")
local items = require("lef.items")
local M = { bales = {}, stack = 0, stackIds = {}, made = 0 }
local floor, min, max, sqrt, sin, cos, rad = math.floor, math.min, math.max, math.sqrt, math.sin, math.cos, math.rad

M.BALE_KG = 280
M.TRAILER_MAX = 7
M.STACK = { x = -58, z = 18, yaw = 0 }      -- stoh mezi stodolou a výběhem
M.STACK_MAX = 30                            -- viditelných balíků ve stohu
M.SELL_N, M.SELL_PRICE = 5, 0.07            -- prodej sousedovi: 5 balíků, €/kg
-- kg podestýlky na kus a den
M.BEDDING = { cow = 5, horse = 5, pig = 1.5, goat = 0.8, sheep = 0.8, ram = 0.8, hen = 0.05, rooster = 0.05 }

function M.getMoney() return 0 end
function M.addMoney(v) end
function M.log(text, color) end
function M.OnBale() end
function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

local function spawnBale(b)
    b.id = _G.world.spawn("Models/farm/bale_round.glb", b.x, world.Height(b.x, b.z) - 0.03, b.z,
        { yaw = b.yaw, collider = "box", name = "Balík slámy" })
end

-- nový balík na poli (za lisem)
function M.Drop(x, z, yaw)
    local b = { x = x, z = z, yaw = yaw }
    spawnBale(b)
    M.bales[#M.bales + 1] = b
    M.made = M.made + 1
    M.OnBale()
    return b
end

-- ------------------------------------------------------------------ stoh
local function stackSlots()
    local out, S = {}, M.STACK
    local fx, fz = sin(rad(S.yaw + 90)), cos(rad(S.yaw + 90))     -- řada balíků podél osy stohu
    local bx, bz = sin(rad(S.yaw)), cos(rad(S.yaw))
    for row = 0, 1 do
        for layer = 0, 2 do
            local n = 6 - layer
            for i = 0, n - 1 do
                local along = (i - (n - 1) / 2) * 1.25
                out[#out + 1] = { S.x + fx * along + bx * row * 1.3, layer * 1.08, S.z + fz * along + bz * row * 1.3 }
            end
        end
    end
    return out
end

function M.UpdateStack()
    for _, id in ipairs(M.stackIds) do entity.destroy(id) end
    M.stackIds = {}
    local n = min(M.STACK_MAX, floor(M.stack / M.BALE_KG + 0.001))
    local slots = stackSlots()
    table.sort(slots, function(a, b) return a[2] < b[2] end)
    local gy = world.Height(M.STACK.x, M.STACK.z)
    for i = 1, min(n, #slots) do
        local s = slots[i]
        M.stackIds[#M.stackIds + 1] = _G.world.spawn("Models/farm/bale_round.glb", s[1], gy + s[2] - 0.03, s[3],
            { yaw = M.STACK.yaw, collider = i <= 12 and "box" or nil, name = "Stoh slámy" })
    end
end

function M.Build()
    M.Destroy(true)
    for _, b in ipairs(M.bales) do spawnBale(b) end
    M.UpdateStack()
end

function M.Destroy(keep)
    for _, b in ipairs(M.bales) do if b.id then entity.destroy(b.id); b.id = nil end end
    for _, id in ipairs(M.stackIds) do entity.destroy(id) end
    M.stackIds = {}
end

-- vlek u stohu (do 16 m)
function M.NearStack(v)
    local dx, dz = v.x - M.STACK.x, v.z - M.STACK.z
    return dx * dx + dz * dz < 16 * 16
end

-- balíky na poli v dosahu vleku
function M.NearBales(v, r)
    local out = {}
    r = r or 14
    for i, b in ipairs(M.bales) do
        local dx, dz = b.x - v.x, b.z - v.z
        if dx * dx + dz * dz < r * r then out[#out + 1] = i end
    end
    return out
end

-- naložit balíky z pole na vlek (vrací text)
function M.LoadTrailer(tl)
    if (tl.hay or 0) + (tl.grass or 0) + (tl.grain or 0) > 1 then return "Na vleku je seno nebo obilí – nejdřív ho vylož." end
    local free = M.TRAILER_MAX - (tl.bales or 0)
    if free <= 0 then return "Vlek je plný – odvez balíky ke stohu u stodoly a slož je [U]." end
    local near = M.NearBales(tl)
    if #near == 0 then return nil end
    local n = 0
    for k = #near, 1, -1 do
        if n >= free then break end
        local b = table.remove(M.bales, near[k])
        if b.id then entity.destroy(b.id) end
        n = n + 1
    end
    tl.bales = (tl.bales or 0) + n
    return string.format("Naloženo %d %s (na vleku %d / %d).", n, n == 1 and "balík" or (n < 5 and "balíky" or "balíků"), tl.bales,
        M.TRAILER_MAX)
end

function M.UnloadTrailer(tl)
    local n = tl.bales or 0
    if n <= 0 then return nil end
    M.stack = M.stack + n * M.BALE_KG
    tl.bales = 0
    M.UpdateStack()
    return string.format("Složeno %d balíků do stohu – ve stohu je %.1f t slámy.", n, M.stack / 1000)
end

-- denní podestýlka; vrací násobek hnoje (1 až 1,3)
function M.NewDay(counts)
    local need = 0
    for kind, n in pairs(counts or {}) do need = need + (M.BEDDING[kind] or 0) * n end
    if need <= 0 then return 1 end
    local used = min(need, M.stack)
    local before = floor(M.stack / M.BALE_KG + 0.001)
    M.stack = M.stack - used
    if floor(M.stack / M.BALE_KG + 0.001) ~= before then M.UpdateStack() end
    if used < need and M.stack <= 0 and not M.toldEmpty then
        M.toldEmpty = true
        M.log("Došla sláma na podestýlku – zvířata dávají méně hnoje. Lisuj slámu po žních.", "#ffb27a")
    elseif M.stack > 0 then M.toldEmpty = false end
    return 1 + 0.3 * used / need
end

function M.Sell()
    local kg = min(M.stack, M.SELL_N * M.BALE_KG)
    if kg < M.BALE_KG * 0.5 then M.log("Ve stohu není co prodat.", "#ffb27a"); return false end
    local pay = kg * M.SELL_PRICE
    M.stack = M.stack - kg
    M.addMoney(pay)
    M.UpdateStack()
    M.log(string.format("Soused koupil %.1f t slámy za %s.", kg / 1000, items.Money(pay)), "#e9c46a")
    return true
end

-- [E] pěšky u stohu
function M.Interaction(px, pz, client)
    local dx, dz = px - M.STACK.x, pz - M.STACK.z
    if dx * dx + dz * dz > 7.5 * 7.5 then return nil end
    local head = string.format("Stoh slámy: %.1f t (%d balíků)", M.stack / 1000, floor(M.stack / M.BALE_KG + 0.001))
    if client then return head .. " (spravuje hostitel)", nil end
    if M.stack < M.BALE_KG * 0.5 then return head .. " – slámu nalisuješ po žních", nil end
    return string.format("%s  ·  [E] prodat %d balíků sousedovi za %s", head, M.SELL_N,
        items.Money(min(M.stack, M.SELL_N * M.BALE_KG) * M.SELL_PRICE)), M.Sell
end

function M.Serialize()
    local list = {}
    for _, b in ipairs(M.bales) do list[#list + 1] = { floor(b.x * 10) / 10, floor(b.z * 10) / 10, floor(b.yaw) } end
    return { bales = list, stack = floor(M.stack * 100 + 0.5) / 100, made = M.made }
end

function M.Deserialize(d)
    M.Destroy()
    d = type(d) == "table" and d or {}
    M.bales = {}
    for _, b in ipairs(type(d.bales) == "table" and d.bales or {}) do
        if tonumber(b[1]) and tonumber(b[2]) then M.bales[#M.bales + 1] = { x = b[1], z = b[2], yaw = tonumber(b[3]) or 0 } end
    end
    -- uložení ze starší verze (před etapou 15) dostane stejný začátek jako nová hra: 4 balíky ve stohu
    M.stack = max(0, tonumber(d.stack) or (d.made == nil and 4 * M.BALE_KG or 0))
    M.made = tonumber(d.made) or 0
end

function M.NewGame()
    M.Destroy()
    M.bales, M.stack, M.made = {}, 4 * M.BALE_KG, 0
end

return M
