-- Pole a plodiny (etapa 9): pozemky (parcely) na polích z Terrain/layout.json, buňky 5 x 5 m se stavem
-- strniště -> zoráno -> oseto -> růst -> zralé -> sklizeno. Orá pluh, seje secí stroj (osivo se platí při setí),
-- sklízí kombajn do zásobníku (obilí se přesype na vlek nebo prodá ve výkupně). Plodiny rostou podle měsíce
-- (kalendář lef/seasons.lua): ozimá pšenice (setí září–říjen), jarní ječmen (březen–duben), ozimá řepka (srpen–září).
-- Pole sousedů (nekoupené parcely) se mění podle kalendáře samy – vypadají jako obdělávaná krajina.
-- Etapa 14 – půda: každá parcela má úrodnost (p.soil 0,3–1,0), předplodinu (p.prev) a pohnojené buňky (p.fert).
-- Výnos buňky = základ × (0,6 + 0,5 × úrodnost) × 1,2 po hnoji × střídání (stejná plodina po sobě 0,85, jiná 1,08).
-- Po sklizni celé parcely úrodnost klesne o 0,14 a hnůj ji vrátí (+0,3 při pohnojení celé parcely); úhor se pomalu zotavuje.
-- Porost = instance modelů z tools/lef_crops.py; parcela se překreslí jen při změně (orba, setí, sklizeň, nový den).
local world = require("lef.world")
local seasons = require("lef.seasons")
local items = require("lef.items")
local M = { parcels = {}, byId = {}, inst = {}, dirty = {}, seedCrop = "barley", version = 0 }
local floor, min, max, abs, sqrt = math.floor, math.min, math.max, math.abs, math.sqrt
local ACCENT, TEXT, DIM, GOOD = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd38a"

M.CELL = 5.0
M.PRICE_HA = 6500
M.STRAW_CELL = { wheat = 14, barley = 12 }   -- kg slámy z buňky po žních (řepka slámu nedává)
M.MANURE_CELL = 60          -- kg hnoje na buňku 5 x 5 m (24 t/ha)
M.SOIL_START = 0.75
-- růst za herní den podle měsíce (1 = plný růst); need = součet do zralosti
M.CROPS = {
    wheat = { name = "Ozimá pšenice", short = "pšenice", sow = { 9, 10 }, need = 14.5, yield = 15.0, seed = 0.26,
              grow = { 0.05, 0.05, 0.5, 1, 1, 1, 1, 0.6, 1, 0.6, 0.2, 0.05 }, tall = "wheat_tall", ripe = "wheat_ripe" },
    barley = { name = "Jarní ječmen", short = "ječmen", sow = { 3, 4 }, need = 9.0, yield = 13.5, seed = 0.22,
               grow = { 0, 0, 0.5, 1, 1, 1, 1, 0.6, 0.6, 0.3, 0, 0 }, tall = "barley_tall", ripe = "barley_ripe" },
    rapeseed = { name = "Ozimá řepka", short = "řepka", sow = { 8, 9 }, need = 15.5, yield = 8.5, seed = 0.15,
                 grow = { 0.05, 0.05, 0.5, 1, 1, 1, 1, 1, 1, 0.6, 0.2, 0.05 }, tall = "rape_tall", ripe = "rape_ripe",
                 flower = "rape_flower" },
}
M.ORDER = { "wheat", "barley", "rapeseed" }
-- sousedé: co je na nekoupené parcele v daném měsíci
local NEIGHBOR = {
    wheat = { "young", "young", "young", "wheat_tall", "wheat_tall", "wheat_tall", "wheat_ripe", "stubble", "soil_ploughed",
              "sprout", "young", "young" },
    barley = { "stubble", "stubble", "soil_ploughed", "sprout", "young", "barley_tall", "barley_ripe", "stubble", "stubble",
               "stubble", "soil_ploughed", "soil_ploughed" },
    rapeseed = { "young", "young", "young", "rape_flower", "rape_tall", "rape_ripe", "stubble", "soil_ploughed", "sprout",
                 "young", "young", "young" },
}

-- háček pro kroniku statku (přepíše main.lua)
function M.OnHarvest(kg) end

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- ------------------------------------------------------------------ parcely
-- pole se rozdělí na parcely ~1–1,5 ha (písmena A, B, …); první parcela u statku patří hráči od začátku
local function makeParcels()
    local L = world.Layout
    M.parcels, M.byId = {}, {}
    for fi, r in ipairs(L.fields or {}) do
        local w, d = r[3] - r[1], r[4] - r[2]
        local nx = max(1, floor(w / 110 + 0.5))
        local nz = max(1, floor(d / 105 + 0.5))
        local k = 0
        for j = 0, nz - 1 do
            for i = 0, nx - 1 do
                k = k + 1
                local x0 = r[1] + w * i / nx
                local x1 = r[1] + w * (i + 1) / nx
                local z0 = r[2] + d * j / nz
                local z1 = r[2] + d * (j + 1) / nz
                -- buňky po 5 m (zarovnané na parcelu)
                local cx, cz = floor((x1 - x0) / M.CELL), floor((z1 - z0) / M.CELL)
                local id = fi .. string.char(64 + k)
                local p = { id = id, name = "Pole " .. id, rect = { x0, z0, x0 + cx * M.CELL, z0 + cz * M.CELL }, nx = cx, nz = cz,
                            ha = cx * cz * M.CELL * M.CELL / 10000, owned = false, crop = nil, growth = 0,
                            neighbor = M.ORDER[(fi + k) % 3 + 1] }
                p.price = floor(p.ha * M.PRICE_HA / 50 + 0.5) * 50
                p.cells = string.rep("3", cx * cz)
                p.fert = string.rep("0", cx * cz)
                p.soil = 0.55 + ((fi * 7 + k * 13) % 7) * 0.05
                M.parcels[#M.parcels + 1] = p
                M.byId[id] = p
            end
        end
    end
end
makeParcels()

-- parcela nejblíž statku (začáteční)
function M.StartParcel()
    local best, bd
    for _, p in ipairs(M.parcels) do
        local cx, cz = (p.rect[1] + p.rect[3]) / 2, (p.rect[2] + p.rect[4]) / 2
        local d = cx * cx + cz * cz
        if not bd or d < bd then best, bd = p, d end
    end
    return best
end

function M.At(x, z)
    for _, p in ipairs(M.parcels) do
        local r = p.rect
        if x >= r[1] and x < r[3] and z >= r[2] and z < r[4] then
            local i, j = floor((x - r[1]) / M.CELL), floor((z - r[2]) / M.CELL)
            return p, j * p.nx + i + 1
        end
    end
end

-- změna parcely: překreslit a (v kooperaci) poslat spoluhráčům
local function touch(p) M.dirty[p.id] = true; M.version = M.version + 1 end

local function cellAt(p, idx) return p.cells:sub(idx, idx) end
local function setCell(p, idx, c) p.cells = p.cells:sub(1, idx - 1) .. c .. p.cells:sub(idx + 1) end
local function fertAt(p, idx) return p.fert:sub(idx, idx) == "1" end
local function setFert(p, idx, on) p.fert = p.fert:sub(1, idx - 1) .. (on and "1" or "0") .. p.fert:sub(idx + 1) end

-- ------------------------------------------------------------------ půda (etapa 14)
function M.FertCount(p)
    local n = 0
    for _ in p.fert:gmatch("1") do n = n + 1 end
    return n
end

-- střídání plodin: násobek výnosu podle předplodiny
function M.Rotation(p, crop)
    if not p.prev or not crop then return 1 end
    return p.prev == crop and 0.85 or 1.08
end

-- násobek výnosu jedné buňky
function M.CellFactor(p, idx, crop)
    local f = (0.6 + 0.5 * (p.soil or M.SOIL_START)) * M.Rotation(p, crop or p.crop)
    if idx and fertAt(p, idx) then f = f * 1.2 end
    return f
end

-- průměrný násobek parcely (osetých buněk) – přehled v bance a sklizeň firmou
function M.ParcelFactor(p, crop)
    local sum, n = 0, 0
    for idx = 1, #p.cells do
        if p.cells:sub(idx, idx) == "2" or not crop then sum = sum + M.CellFactor(p, idx, crop); n = n + 1 end
    end
    return n > 0 and sum / n or M.CellFactor(p, nil, crop)
end

-- po sklizni celé parcely: úrodnost, předplodina, hnůj se spotřeboval
function M.Settle(p, crop)
    local share = M.FertCount(p) / max(1, #p.fert)
    local s = (p.soil or M.SOIL_START) - 0.14 + 0.3 * share
    if p.prev and p.prev ~= crop then s = s + 0.03 end
    p.soil = max(0.3, min(1.0, s))
    p.prev = crop
    p.fert = string.rep("0", #p.cells)
    touch(p)
end

function M.SoilText(p)
    local t = string.format("úrodnost %d %%", floor((p.soil or M.SOIL_START) * 100 + 0.5))
    if p.owned then
        if p.prev then t = t .. " · předplodina " .. M.CROPS[p.prev].short end
        local f = M.FertCount(p)
        if f > 0 then t = t .. string.format(" · pohnojeno %d %%", floor(f / #p.fert * 100 + 0.5)) end
    end
    return t
end

function M.Counts(p)
    local n = { ["0"] = 0, ["1"] = 0, ["2"] = 0, ["3"] = 0, ["4"] = 0 }
    for c in p.cells:gmatch(".") do n[c] = (n[c] or 0) + 1 end
    return n
end

function M.Month(day) return (seasons.Date(day)) end

function M.Ripe(p) return p.crop and p.growth >= M.CROPS[p.crop].need end

-- vzhled oseté buňky podle růstu
local function sownModel(p)
    local c = M.CROPS[p.crop]
    if not c then return "soil_sown" end
    local g = p.growth / c.need
    if g >= 1 then return c.ripe end
    if g < 0.06 then return "soil_sown" end
    if g < 0.2 then return "sprout" end
    if g < 0.5 then return "young" end
    if c.flower and g >= 0.62 and g < 0.85 then return c.flower end
    return c.tall
end

local MODEL_OF = { ["0"] = "stubble", ["1"] = "soil_ploughed", ["3"] = "stubble", ["4"] = "stubble_straw" }

-- ------------------------------------------------------------------ vykreslení
-- výška buňky = nejvyšší bod terénu pod ní (porost a země shora nesmí terén prořezávat)
local function cellHeights(p)
    if p.hgt then return p.hgt end
    local corner = {}
    for j = 0, p.nz do
        for i = 0, p.nx do corner[j * (p.nx + 1) + i] = world.Height(p.rect[1] + i * M.CELL, p.rect[2] + j * M.CELL) end
    end
    local h = {}
    for j = 0, p.nz - 1 do
        for i = 0, p.nx - 1 do
            local a, b = corner[j * (p.nx + 1) + i], corner[j * (p.nx + 1) + i + 1]
            local c, d = corner[(j + 1) * (p.nx + 1) + i], corner[(j + 1) * (p.nx + 1) + i + 1]
            local m = world.Height(p.rect[1] + (i + 0.5) * M.CELL, p.rect[2] + (j + 0.5) * M.CELL)
            h[j * p.nx + i + 1] = max(a, b, c, d, m) - 0.01
        end
    end
    p.hgt = h
    return h
end

function M.RebuildParcel(p)
    for _, id in ipairs(M.inst[p.id] or {}) do entity.destroy(id) end
    local groups = {}
    local hgt = cellHeights(p)
    if p.owned then
        local sown = sownModel(p)
        for j = 0, p.nz - 1 do
            for i = 0, p.nx - 1 do
                local c = cellAt(p, j * p.nx + i + 1)
                local model = c == "2" and sown or MODEL_OF[c]
                if c ~= "2" and c ~= "4" and fertAt(p, j * p.nx + i + 1) then model = c == "1" and "soil_manure" or "stubble_manure" end
                local list = groups[model]
                if not list then list = {}; groups[model] = list end
                local x, z = p.rect[1] + (i + 0.5) * M.CELL, p.rect[2] + (j + 0.5) * M.CELL
                -- řádky slámy navazují podél pole (stejné natočení), ostatní buňky náhodně kvůli opakování
                local rot = model == "stubble_straw" and ((j % 2) * 180) or ((i * 7 + j * 13) % 4) * 90
                list[#list + 1] = { x, hgt[j * p.nx + i + 1], z, rot, 1 }
            end
        end
    else
        local model = NEIGHBOR[p.neighbor][M.month or 4]
        local list = {}
        for j = 0, p.nz - 1 do
            for i = 0, p.nx - 1 do
                list[#list + 1] = { p.rect[1] + (i + 0.5) * M.CELL, hgt[j * p.nx + i + 1], p.rect[2] + (j + 0.5) * M.CELL,
                                    ((i * 7 + j * 13) % 4) * 90, 1 }
            end
        end
        groups[model] = list
    end
    local ids = {}
    for model, list in pairs(groups) do
        ids[#ids + 1] = _G.world.instances("Models/crops/" .. model .. ".glb", list,
            { ground = false, distance = p.owned and 700 or 550, shadow = false })
    end
    M.inst[p.id] = ids
    M.dirty[p.id] = nil
end

function M.Build(day)
    M.month = M.Month(day or 1)
    for _, p in ipairs(M.parcels) do M.RebuildParcel(p) end
end

function M.Destroy()
    for _, ids in pairs(M.inst) do for _, id in ipairs(ids) do entity.destroy(id) end end
    M.inst, M.dirty = {}, {}
end

-- překreslení změněných parcel nejvýš dvakrát za sekundu
local acc = 0
function M.Update(dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    for id in pairs(M.dirty) do if M.byId[id] then M.RebuildParcel(M.byId[id]) end end
end

-- ------------------------------------------------------------------ práce strojů
-- work = "plough" | "sow" | "harvest"; pruh šířky `width` napříč směrem jízdy (fx, fz) v bodě (x, z)
-- vrací počet změněných buněk a u sklizně kg a plodinu
function M.Work(work, x, z, fx, fz, width, ctx)
    local lx, lz = -fz, fx
    local changed, kg, kind = 0, 0, nil
    local n = max(2, floor(width / 1.25 + 0.5))
    for s = 0, n - 1 do
        local o = -width / 2 + width * (s + 0.5) / n
        local p, idx = M.At(x + lx * o, z + lz * o)
        if p and p.owned then
            local c = cellAt(p, idx)
            if work == "plough" and (c == "0" or c == "3" or c == "4") then
                setCell(p, idx, "1"); changed = changed + 1; touch(p)
            elseif work == "bale" and c == "4" then
                -- lis: řádek slámy -> strniště, kg slámy do komory
                setCell(p, idx, "3"); changed = changed + 1; touch(p)
                kg = kg + (M.STRAW_CELL[p.strawKind or "wheat"] or 12)
            elseif work == "spread" and not fertAt(p, idx) then
                -- rozmetadlo: ctx.manure = hnůj v korbě (u spoluhráče ho hostitel neodečítá – nil)
                if not ctx or ctx.manure == nil or ctx.manure >= M.MANURE_CELL then
                    if ctx and ctx.manure then ctx.manure = ctx.manure - M.MANURE_CELL end
                    setFert(p, idx, true); changed = changed + 1; touch(p)
                    M.spreadKg = (M.spreadKg or 0) + M.MANURE_CELL
                end
            elseif work == "sow" and c == "1" then
                local crop = ctx and ctx.crop or M.seedCrop
                local def = M.CROPS[crop]
                local month = M.Month(ctx and ctx.day or M.day or 1)
                local inSeason = month == def.sow[1] or month == def.sow[2]
                local cnt = M.Counts(p)
                if p.crop and p.crop ~= crop and cnt["2"] > 0 then
                    M.Warn(string.format("Na %s už roste %s – sej stejnou plodinu, nebo nejdřív sklízej.", p.name, M.CROPS[p.crop].short))
                elseif not inSeason then
                    M.Warn(string.format("%s se seje v %s a %s.", def.name, seasons.MONTHS[def.sow[1]], seasons.MONTHS[def.sow[2]]))
                elseif M.getMoney() < def.seed then
                    M.Warn("Na osivo nemáš peníze.")
                else
                    if cnt["2"] == 0 then p.crop, p.growth = crop, 0 end
                    if not M.remote then M.addMoney(-def.seed) end
                    M.seedSpent = (M.seedSpent or 0) + def.seed
                    setCell(p, idx, "2"); changed = changed + 1; touch(p)
                end
            elseif work == "harvest" and c == "2" and M.Ripe(p) then
                if ctx and ctx.tankKind and ctx.tankKind ~= p.crop and (ctx.tankKg or 0) > 1 then
                    M.Warn("V zásobníku je jiná plodina – nejdřív ho vysyp.")
                elseif ctx and ctx.free and ctx.free < kg + M.CROPS[p.crop].yield then
                    M.Warn("Zásobník kombajnu je plný – přesyp obilí na vlek [U] nebo do výkupny.")
                else
                    setCell(p, idx, M.STRAW_CELL[p.crop] and "4" or "3"); changed = changed + 1; touch(p)
                    if M.STRAW_CELL[p.crop] then p.strawKind = p.crop end
                    kg = kg + M.CROPS[p.crop].yield * ((M.yieldBonus or {})[p.crop] or 1) * M.CellFactor(p, idx)
                    kind = p.crop
                    if M.Counts(p)["2"] == 0 then M.Settle(p, p.crop); p.crop, p.growth = nil, 0 end
                end
            end
        end
    end
    if changed > 0 and work == "spread" and M.OnSpread then M.OnSpread(changed * M.MANURE_CELL) end
    if changed > 0 and M.OnWork and M.remote then M.OnWork(work, x, z, fx, fz, width, ctx and ctx.crop or M.seedCrop) end
    if kg > 0 and work == "harvest" and M.OnHarvest then M.OnHarvest(kg) end
    return changed, kg, kind
end

local lastWarn = {}
function M.Warn(text)
    local t = game.time()
    if lastWarn[text] and t - lastWarn[text] < 6 then return end
    lastWarn[text] = t
    if M.log then M.log(text, "#ffb27a") end
end

-- ------------------------------------------------------------------ nový den: růst, sousedé
function M.NewDay(day)
    local month = M.Month(day)
    for _, p in ipairs(M.parcels) do
        if p.owned and p.crop and M.Counts(p)["2"] > 0 then
            local before = sownModel(p)
            p.growth = p.growth + M.CROPS[p.crop].grow[month]
            if sownModel(p) ~= before then touch(p) end
            if M.Ripe(p) and not p.ripeTold then
                p.ripeTold = true
                if M.log then M.log(string.format("%s: %s je zralá – můžeš sklízet.", p.name, M.CROPS[p.crop].name), ACCENT) end
            end
        elseif p.crop == nil then p.ripeTold = nil end
        if p.owned and not p.crop and (p.soil or M.SOIL_START) < 0.8 then p.soil = min(0.8, (p.soil or M.SOIL_START) + 0.002) end
    end
    M.version = M.version + 1
    if month ~= M.month then
        M.month = month
        for _, p in ipairs(M.parcels) do if not p.owned then touch(p) end end
    end
end

-- ------------------------------------------------------------------ koupě, služba, uložení
function M.Buy(p)
    if p.owned then return end
    if M.getMoney() < p.price then M.log("Na " .. p.name .. " nemáš peníze (" .. items.Money(p.price) .. "). Zkus úvěr.", "#ffb27a"); return end
    M.addMoney(-p.price)
    p.owned, p.crop, p.growth = true, nil, 0
    p.cells = string.rep("3", p.nx * p.nz)
    p.fert = string.rep("0", p.nx * p.nz)
    touch(p)
    M.log(string.format("Koupil jsi %s (%.2f ha) za %s.", p.name, p.ha, items.Money(p.price)), ACCENT)
end

-- sklizeň najatou firmou: výnos rovnou prodaný, firma si vezme 25 %
function M.ContractHarvest(p)
    if not M.Ripe(p) then return 0 end
    local n = M.Counts(p)["2"]
    local kg = n * M.CROPS[p.crop].yield * ((M.yieldBonus or {})[p.crop] or 1) * M.ParcelFactor(p, p.crop)
    local pay = kg * items.Defs[p.crop].sell * 0.75
    M.addMoney(pay)
    if M.OnHarvest then M.OnHarvest(kg) end
    M.log(string.format("Firma sklidila %s: %.0f kg %s, po odečtení 25 %% dostáváš %s.", p.name, kg, M.CROPS[p.crop].short,
        items.Money(pay)), ACCENT)
    p.cells = p.cells:gsub("2", "3")
    M.Settle(p, p.crop)
    p.crop, p.growth = nil, 0
    touch(p)
    return pay
end

function M.Serialize()
    local out = {}
    for _, p in ipairs(M.parcels) do
        if p.owned then out[p.id] = { crop = p.crop, growth = p.growth, cells = p.cells, fert = p.fert, soil = p.soil, prev = p.prev, sk = p.strawKind } end
    end
    return { parcels = out, seedCrop = M.seedCrop, heap = M.heapState and M.heapState() or nil }
end

function M.Deserialize(d)
    makeParcels()
    d = type(d) == "table" and d or nil
    if not d or type(d.parcels) ~= "table" then
        M.StartParcel().owned = true
        return
    end
    M.seedCrop = d.seedCrop or M.seedCrop
    for id, s in pairs(d.parcels) do
        local p = M.byId[id]
        if p then
            p.owned = true
            p.crop = s.crop
            p.growth = s.growth or 0
            if type(s.cells) == "string" and #s.cells == p.nx * p.nz then p.cells = s.cells end
            if type(s.fert) == "string" and #s.fert == p.nx * p.nz then p.fert = s.fert end
            p.soil = tonumber(s.soil) or M.SOIL_START
            p.prev = M.CROPS[s.prev or ""] and s.prev or nil
            p.strawKind = M.STRAW_CELL[s.sk or ""] and s.sk or nil
        end
    end
end

-- spoluhráč: stav parcel od hostitele
function M.ApplyNet(d)
    if type(d) ~= "table" or type(d.parcels) ~= "table" then return end
    if d.heap and M.applyHeap then M.applyHeap(d.heap) end
    for _, p in ipairs(M.parcels) do
        local st = d.parcels[p.id]
        local owned = st ~= nil
        local cells = st and type(st.cells) == "string" and #st.cells == p.nx * p.nz and st.cells or string.rep("3", p.nx * p.nz)
        local fert = st and type(st.fert) == "string" and #st.fert == p.nx * p.nz and st.fert or p.fert
        if owned ~= p.owned or cells ~= p.cells or fert ~= p.fert or (st and (st.crop ~= p.crop or math.abs((st.growth or 0) - p.growth) > 0.01)) then
            p.owned, p.cells, p.fert = owned, cells, fert
            p.crop, p.growth = st and st.crop, st and st.growth or 0
            M.dirty[p.id] = true
        end
        if st then p.soil, p.prev = tonumber(st.soil) or p.soil, st.prev end
    end
end

function M.NewGame()
    makeParcels()
    local p = M.StartParcel()
    p.owned, p.soil = true, M.SOIL_START
end

function M.CycleSeed()
    local i = 1
    for k, id in ipairs(M.ORDER) do if id == M.seedCrop then i = k end end
    M.seedCrop = M.ORDER[i % #M.ORDER + 1]
    return M.CROPS[M.seedCrop]
end

-- ------------------------------------------------------------------ banka: karta Pozemky
function M.DrawBankTab(day)
    local month = M.Month(day)
    ui.text_wrapped("Pole se dělí na parcely po 5 x 5 m buňkách. Orba pluhem, setí secím strojem (osivo se platí při setí), " ..
        "sklizeň kombajnem – nebo si sklizeň objednej u firmy (vezme si 25 % výnosu). Každá sklizeň půdu vyčerpá: " ..
        "hnůj z hnojiště rozvez rozmetadlem (+20 % výnosu buňky, vrací úrodnost) a střídej plodiny.", DIM)
    if ui.begin_list("##parcels", -1, 430) then
        for _, p in ipairs(M.parcels) do
            local n = M.Counts(p)
            ui.label(string.format("%s – %.2f ha", p.name, p.ha), p.owned and GOOD or TEXT)
            if p.owned then
                local st
                if p.crop then
                    local c = M.CROPS[p.crop]
                    st = string.format("%s: %d %% růstu%s, oseto %d buněk", c.name, floor(min(1, p.growth / c.need) * 100),
                        M.Ripe(p) and " – ZRALÉ" or "", n["2"])
                else
                    st = string.format("zoráno %d / %d buněk, strniště %d", n["1"], p.nx * p.nz, n["0"] + n["3"] + n["4"])
                    if n["4"] > 0 then st = st .. string.format(", řádky slámy %d (lis)", n["4"]) end
                end
                ui.label("  " .. st, DIM)
                ui.label("  Půda: " .. M.SoilText(p) .. string.format(" – výnos %d %%", floor(M.ParcelFactor(p, p.crop) * 100 + 0.5)),
                    (p.soil or 0) < 0.5 and "#ffb27a" or DIM)
                if M.Ripe(p) and ui.button("Objednat sklizeň firmou##" .. p.id, 320, 36) then M.ContractHarvest(p) end
            else
                ui.label("  " .. items.Money(p.price) .. "  (soused: " .. M.CROPS[p.neighbor].short .. ", " .. M.SoilText(p) .. ")", ACCENT)
                if ui.button("Koupit##" .. p.id, 160, 36) then M.Buy(p) end
            end
            ui.separator()
        end
        ui.end_list()
    end
    local s = {}
    for _, id in ipairs(M.ORDER) do
        local c = M.CROPS[id]
        s[#s + 1] = string.format("%s: setí %s–%s", c.short, seasons.MONTHS[c.sow[1]], seasons.MONTHS[c.sow[2]])
    end
    ui.label(table.concat(s, " · "), DIM)
    ui.label("Teď je " .. seasons.MONTHS[month] .. ".", ACCENT)
end

-- mapa: parcely hráče
function M.MapRects()
    local out = {}
    for _, p in ipairs(M.parcels) do out[#out + 1] = { rect = p.rect, owned = p.owned, name = p.name } end
    return out
end

return M
