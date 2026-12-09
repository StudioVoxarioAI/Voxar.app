-- Etapa 11: opravy statku a stavby podle plánů.
--   * statek chátrá: děravá střecha, rozbitá okna, opadaná omítka, utržený okap (modely tools/lef_build.py);
--     oprava na místě [E] spotřebuje materiál ze skladu a stojí hodiny práce, nebo se objedná řemeslník
--   * stavebniny v obchodě: materiál (dovoz na statek) a plány staveb
--   * stavební režim: náhled stavby před hráčem (zelený = jde postavit, červený = ne), R otočí, levé tlačítko
--     / Enter položí, Esc zruší; staveniště po fázích (základy, hrubá stavba, střecha), práce vlastníma rukama
--     nebo stavební firma (jedna fáze za noc)
--   * hotové stavby: kůlna s naftovou nádrží (tankování [F]), skleník (zelenina), obilní sklad (60 t, [U]),
--     včelín (med)
local world = require("lef.world")
local items = require("lef.items")
local player = require("lef.player")
local crops = require("lef.crops")
local seasons = require("lef.seasons")

local M = { stock = {}, sites = {}, broken = {}, ents = {}, plans = {}, open = false, tab = 1, version = 0,
            diesel = 0, grain = { wheat = 0, barley = 0, rapeseed = 0 }, veg = 0, honey = 0, rot = 0 }
local W = _G.world
local floor, max, min, abs, sin, cos, rad, sqrt = math.floor, math.max, math.min, math.abs, math.sin, math.cos, math.rad, math.sqrt
local TEXT, ACCENT, DIM, GOOD, WARN = "#e8efe0", "#e9c46a", "#9fb09a", "#8fd18a", "#ffb27a"

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end
local function touch() M.version = M.version + 1 end

-- ------------------------------------------------------------------ materiál
M.MATS = {
    beton = { name = "Beton (autodomíchávač)", unit = "m³", price = 95 },
    cihly = { name = "Cihly", unit = "paleta", price = 210 },
    rezivo = { name = "Řezivo a trámy", unit = "m³", price = 240 },
    plech = { name = "Trapézový plech", unit = "tabule", price = 18 },
    sklo = { name = "Tabule skla", unit = "ks", price = 22 },
    tasky = { name = "Pálené tašky", unit = "balík 20 ks", price = 26 },
    late = { name = "Střešní latě", unit = "svazek", price = 14 },
    malta = { name = "Malta", unit = "pytel", price = 7 },
    barva = { name = "Fasádní barva", unit = "kbelík", price = 34 },
    okno = { name = "Okenní křídlo", unit = "ks", price = 160 },
    okap = { name = "Okap se svodem", unit = "sada", price = 120 },
}
M.MAT_ORDER = { "beton", "cihly", "rezivo", "plech", "sklo", "tasky", "late", "malta", "barva", "okno", "okap" }
M.DELIVERY = 25          -- dovoz objednávky na statek
M.DIESEL_PRICE = 1.18    -- velkoodběr nafty do vlastní nádrže (pumpa 1,55)
M.DIESEL_CAP = 2000
M.GRAIN_CAP = 60000
M.HAUL_PER_T = 6         -- odvoz z vlastního skladu do sila Agro

local function needText(need)
    local out = {}
    for _, k in ipairs(M.MAT_ORDER) do
        if need[k] then
            local have = M.stock[k] or 0
            out[#out + 1] = string.format("%s %d/%d", M.MATS[k].name:lower(), min(have, need[k]), need[k])
        end
    end
    return table.concat(out, ", ")
end

local function hasAll(need)
    for k, n in pairs(need) do if (M.stock[k] or 0) < n then return false end end
    return true
end

local function consume(need)
    for k, n in pairs(need) do M.stock[k] = (M.stock[k] or 0) - n end
end

local function matCost(need, mult)
    local c = 0
    for k, n in pairs(need) do c = c + M.MATS[k].price * n end
    return c * (mult or 1)
end

function M.BuyMaterial(k, n)
    local d = M.MATS[k]
    if not d or n < 1 then return false end
    if M.remote then M.log("Materiál nakupuje hostitel hry.", WARN); return false end
    local cost = d.price * n + M.DELIVERY
    if M.getMoney() < cost then M.log("Na to nemáš peníze.", WARN); return false end
    M.addMoney(-cost)
    M.stock[k] = (M.stock[k] or 0) + n
    touch()
    M.log(string.format("Stavebniny přivezou na statek %d × %s (%s) za %s včetně dopravy.", n, d.name:lower(), d.unit,
        items.Money(cost)), ACCENT)
    return true
end

-- ------------------------------------------------------------------ poškození statku
M.SPOTS = {
    { id = "roof_a", name = "Děravá střecha (přední strana)", model = "house_dmg_roof_a", at = { -2.6, 6.3 },
      need = { tasky = 3, late = 2 }, hours = 3, roof = true, labor = 180 },
    { id = "roof_b", name = "Děravá střecha (zadní strana)", model = "house_dmg_roof_b", at = { 3.2, -6.3 },
      need = { tasky = 3, late = 2 }, hours = 3, roof = true, labor = 180 },
    { id = "win_a", name = "Rozbité okno (průčelí)", model = "house_dmg_win_a", at = { -4.6, 5.8 },
      need = { okno = 1 }, hours = 1.5, labor = 70 },
    { id = "win_b", name = "Rozbité okno (dvůr)", model = "house_dmg_win_b", at = { 4.45, -5.8 },
      need = { okno = 1 }, hours = 1.5, labor = 70 },
    { id = "plaster_a", name = "Opadaná omítka (průčelí)", model = "house_dmg_plaster_a", at = { 2.4, 5.9 },
      need = { malta = 4, barva = 1 }, hours = 3, labor = 140 },
    { id = "plaster_b", name = "Opadaná omítka (štít)", model = "house_dmg_plaster_b", at = { -7.9, 0 },
      need = { malta = 5, barva = 1 }, hours = 3.5, labor = 160 },
    { id = "gutter", name = "Utržený okap", model = "house_dmg_gutter", fixed = "house_gutter", at = { -3.0, 6.6 },
      need = { okap = 1 }, hours = 1.5, labor = 60 },
}
M.spotById = {}
for _, s in ipairs(M.SPOTS) do M.spotById[s.id] = s end
M.START_BROKEN = { "roof_a", "roof_b", "win_a", "plaster_a", "plaster_b", "gutter" }

function M.Condition()
    local ok = 0
    for _, s in ipairs(M.SPOTS) do if not M.broken[s.id] then ok = ok + 1 end end
    return ok / #M.SPOTS
end

function M.RoofLeaks()
    for _, s in ipairs(M.SPOTS) do if s.roof and M.broken[s.id] then return true end end
    return false
end

-- ------------------------------------------------------------------ plány staveb
M.PLANS = {
    machine_shed = { name = "Kůlna na stroje s naftovou nádrží", price = 650, w = 22.5, d = 12.5, sign = { 10.5, 6.6 },
        desc = "Ocelová hala 18 × 11 m pro traktory a stroje, dílna a nádrž na 2 000 l nafty. Naftu objednáš levněji (" ..
            "velkoodběr) a natankuješ přímo na statku [F].",
        stages = { { name = "Základy", need = { beton = 18, rezivo = 1 }, hours = 8, labor = 1400 },
                   { name = "Konstrukce a stěny", need = { rezivo = 6, cihly = 1 }, hours = 12, labor = 2600 },
                   { name = "Střecha, nádrž a dokončení", need = { plech = 42, okap = 1 }, hours = 8, labor = 1800 } } },
    greenhouse = { name = "Skleník", price = 420, w = 16.6, d = 7.6, sign = { 9.0, 3.4 },
        desc = "Skleník 16 × 7 m se záhony rajčat a okurek. Každý den dozraje zelenina (v létě víc), sklidíš ji u dveří [E] " ..
            "a odběratel ji rovnou vykoupí.",
        stages = { { name = "Základy a podezdívka", need = { beton = 8, cihly = 1 }, hours = 6, labor = 900 },
                   { name = "Hliníková konstrukce a záhony", need = { rezivo = 1, plech = 6 }, hours = 6, labor = 900 },
                   { name = "Zasklení", need = { sklo = 60 }, hours = 8, labor = 1100 } } },
    grain_store = { name = "Obilní sklad (2 sila, 60 t)", price = 900, w = 14.6, d = 14.2, sign = { 8.0, 6.0 },
        desc = "Dvě plechová sila na 60 t obilí s příjmovým košem. Obilí vysypeš doma [U] a prodáš, až bude cena dobrá – " ..
            "nebo ho necháš odvézt do sila Agro Kamenice k vývozu vlakem.",
        stages = { { name = "Základová deska", need = { beton = 16 }, hours = 6, labor = 1200 },
                   { name = "Plášť sil", need = { plech = 48 }, hours = 10, labor = 2400 },
                   { name = "Střechy, žebříky a dopravník", need = { plech = 20, okap = 1 }, hours = 6, labor = 1500 } } },
    beehouse = { name = "Včelín", price = 180, w = 6.6, d = 4.2, sign = { 3.8, 2.6 },
        desc = "Dřevěný včelín s osmi úly. Od jara do konce léta dávají včely med (sklidíš ho [E]). Včely opylují řepku – " ..
            "o 8 % vyšší úroda řepky.",
        stages = { { name = "Základ", need = { beton = 2 }, hours = 2, labor = 250 },
                   { name = "Stěny a úly", need = { rezivo = 2, barva = 1 }, hours = 5, labor = 450 },
                   { name = "Střecha", need = { tasky = 4, late = 2 }, hours = 3, labor = 350 } } },
    dairy = { name = "Mléčnice", price = 520, w = 9.0, d = 7.0, sign = { 5.2, 3.0 },
        desc = "Bílená mléčnice 8 × 6 m s nerezovou kádí, máselnicí a regálem na zrání sýrů. Z mléka tu uděláš " ..
            "máslo, tvaroh, sýr a kozí sýr [E u dveří] – ve stánku u silnice se prodají mnohem dráž než mléko.",
        stages = { { name = "Základy", need = { beton = 6 }, hours = 4, labor = 600 },
                   { name = "Zdivo a okna", need = { cihly = 2, okno = 3, malta = 4 }, hours = 8, labor = 1300 },
                   { name = "Střecha a vybavení", need = { tasky = 6, late = 3, plech = 4 }, hours = 6, labor = 1000 } } },
    orchard = { name = "Ovocný sad s moštárnou", price = 460, w = 31.0, d = 23.0, sign = { 14.0, 11.6 },
        desc = "Oplocený sad 30 × 22 m: 10 jabloní, 4 švestky a dřevěná moštárna s lisem a kotlem. Švestky zrají v létě, " ..
            "jablka na podzim – očešeš je [E] v sadu, v moštárně z nich uděláš mošt a povidla.",
        stages = { { name = "Příprava půdy a kůly", need = { rezivo = 1, beton = 1 }, hours = 5, labor = 500 },
                   { name = "Pletivo, výsadba a bouda", need = { rezivo = 2, plech = 4 }, hours = 8, labor = 900 },
                   { name = "Lis, kotel a střecha", need = { tasky = 3, late = 2 }, hours = 4, labor = 600 } } },
}
M.PLAN_ORDER = { "beehouse", "dairy", "orchard", "greenhouse", "machine_shed", "grain_store" }

function M.BuyPlan(kind)
    local p = M.PLANS[kind]
    if not p then return false end
    if M.remote then M.log("Plány kupuje hostitel hry.", WARN); return false end
    if M.plans[kind] then M.log("Tenhle plán už máš."); return false end
    if M.getMoney() < p.price then M.log("Na plán nemáš peníze.", WARN); return false end
    M.addMoney(-p.price)
    M.plans[kind] = true
    touch()
    M.log(string.format("Koupen plán: %s (%s). Postavíš ho na statku – [B] Opravy a stavby → Plány.", p.name, items.Money(p.price)), ACCENT)
    return true
end

function M.Count(kind, done)
    local n = 0
    for _, s in ipairs(M.sites) do if s.kind == kind and (not done or s.stage > 3) then n = n + 1 end end
    return n
end

function M.Built(kind) return M.Count(kind, true) > 0 end

function M.BuiltTotal()
    local n = 0
    for _, s in ipairs(M.sites) do if s.stage > 3 then n = n + 1 end end
    return n
end

-- ------------------------------------------------------------------ geometrie
local function toWorld(s, lx, lz)
    local a = rad(s.yaw)
    return s.x + lx * cos(a) + lz * sin(a), s.z - lx * sin(a) + lz * cos(a)
end
M.ToWorld = toWorld

local function corners(x, z, yaw, w, d)
    local s = { x = x, z = z, yaw = yaw }
    local out = {}
    for _, c in ipairs({ { -w / 2, -d / 2 }, { w / 2, -d / 2 }, { w / 2, d / 2 }, { -w / 2, d / 2 }, { 0, 0 } }) do
        local cx, cz = toWorld(s, c[1], c[2])
        out[#out + 1] = { cx, cz }
    end
    return out
end

-- vzdálenost bodu od příjezdové cesty ke statku (lomená čára z layout.json)
local function drivewayDist(x, z)
    local d = 1e9
    local pts = world.Layout.driveway or {}
    for i = 1, #pts - 1 do
        local ax, az, bx, bz = pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]
        local vx, vz = bx - ax, bz - az
        local t = max(0, min(1, ((x - ax) * vx + (z - az) * vz) / max(1e-6, vx * vx + vz * vz)))
        d = min(d, sqrt((x - ax - vx * t) ^ 2 + (z - az - vz * t) ^ 2))
    end
    return d
end
M.DrivewayDist = drivewayDist

-- místo pro stavbu: na statku, mimo cesty, louky, pole a ostatní stavby, ne moc z kopce
function M.CheckPlace(kind, x, z, yaw)
    local p = M.PLANS[kind]
    local fh = world.buildings.farmhouse
    if not fh then return false, "Statek nenalezen" end
    if (x - fh.x) ^ 2 + (z - fh.z) ^ 2 > 150 * 150 then return false, "Stavět můžeš jen na pozemku statku (do 150 m od domu)" end
    local lo, hi = 1e9, -1e9
    local pts = corners(x, z, yaw, p.w, p.d)
    -- mezilehlé body na hranách
    for i = 1, 4 do
        local a, b = pts[i], pts[i % 4 + 1]
        pts[#pts + 1] = { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2 }
    end
    for _, c in ipairs(pts) do
        local h = world.Height(c[1], c[2])
        lo, hi = min(lo, h), max(hi, h)
        local g = world.GroundType(c[1], c[2])
        if g == "r" then return false, "Stavba by stála na silnici" end
        if drivewayDist(c[1], c[2]) < 4.5 then return false, "Stavba by zatarasila příjezdovou cestu" end
        if world.MeadowAt(c[1], c[2]) then return false, "Na louce stavět nejde" end
        if crops.At(c[1], c[2]) then return false, "Na poli stavět nejde" end
        if W.water_level and W.water_level(c[1], c[2]) and W.water_level(c[1], c[2]) > h then return false, "Ve vodě stavět nejde" end
    end
    -- příjezdová cesta nesmí vést skrz půdorys (rohy mohou ležet mimo ni)
    do
        local dp = world.Layout.driveway or {}
        local a = rad(yaw)
        for i = 1, #dp - 1 do
            local ax, az, bx, bz = dp[i][1], dp[i][2], dp[i + 1][1], dp[i + 1][2]
            local n = math.max(1, math.floor(sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) / 2))
            for k = 0, n do
                local px, pz = ax + (bx - ax) * k / n, az + (bz - az) * k / n
                local dx, dz = px - x, pz - z
                local lx, lz = dx * cos(a) - dz * sin(a), dx * sin(a) + dz * cos(a)
                if abs(lx) < p.w / 2 + 3 and abs(lz) < p.d / 2 + 3 then return false, "Stavba by zatarasila příjezdovou cestu" end
            end
        end
    end
    if hi - lo > 1.2 then return false, string.format("Terén je moc svažitý (převýšení %.1f m, max 1,2 m)", hi - lo) end
    local r = sqrt(p.w * p.w + p.d * p.d) / 2
    for _, b in ipairs(world.Layout.buildings) do
        local br = b.r or 6
        if (b.x - x) ^ 2 + (b.z - z) ^ 2 < (br + r * 0.8) ^ 2 then return false, "Překáží " .. (b.name or "budova") end
    end
    for _, s in ipairs(M.sites) do
        local sp = M.PLANS[s.kind]
        local sr = sqrt(sp.w * sp.w + sp.d * sp.d) / 2
        if (s.x - x) ^ 2 + (s.z - z) ^ 2 < (sr * 0.8 + r * 0.8) ^ 2 then return false, "Překáží jiná stavba" end
    end
    return true, nil, hi - 0.05
end

-- ------------------------------------------------------------------ entity
local function destroyEnts()
    for _, id in ipairs(M.ents) do entity.destroy(id) end
    M.ents = {}
    for _, s in ipairs(M.sites) do s.ids = nil end
end

local function spawnSite(s)
    local model
    if s.stage <= 1 then model = s.kind .. "_s1"
    elseif s.stage <= 3 then model = s.kind .. "_s2"
    else model = s.kind end
    s.ids = {}
    local id = W.spawn("Models/build/" .. model .. ".glb", s.x, s.y, s.z, { yaw = s.yaw, collider = "mesh",
        name = M.PLANS[s.kind].name })
    s.ids[#s.ids + 1] = id
    M.ents[#M.ents + 1] = id
    if s.stage <= 3 then
        local sx, sz = toWorld(s, M.PLANS[s.kind].sign[1], M.PLANS[s.kind].sign[2])
        local sid = W.spawn("Models/build/site_sign.glb", sx, world.Height(sx, sz), sz, { yaw = s.yaw, collider = "box", name = "Staveniště" })
        s.ids[#s.ids + 1] = sid
        M.ents[#M.ents + 1] = sid
    end
end

function M.Build()
    M.Destroy()
    local fh = world.buildings.farmhouse
    if fh then
        for _, sp in ipairs(M.SPOTS) do
            local model = M.broken[sp.id] and sp.model or sp.fixed
            if model then
                local id = W.spawn("Models/build/" .. model .. ".glb", fh.x, fh.y, fh.z, { yaw = fh.yaw, name = sp.name })
                M.ents[#M.ents + 1] = id
            end
        end
    end
    for _, s in ipairs(M.sites) do spawnSite(s) end
    M.built = true
end

function M.Destroy()
    destroyEnts()
    if M.ghost then entity.destroy(M.ghost); M.ghost = nil end
    M.placing = nil
    M.built = false
end

local function rebuild() if M.built then M.Build() end end

-- ------------------------------------------------------------------ opravy
local function spotPos(sp)
    return world.ToWorld("farmhouse", sp.at[1], sp.at[2])
end

function M.NearSpot(r)
    if not world.buildings.farmhouse then return nil end
    local px, _, pz = player.Pos()
    local best, bd
    for _, sp in ipairs(M.SPOTS) do
        if M.broken[sp.id] then
            local x, z = spotPos(sp)
            local d = (px - x) ^ 2 + (pz - z) ^ 2
            if d < (r or 2.6) ^ 2 and (not bd or d < bd) then best, bd = sp, d end
        end
    end
    return best
end

function M.Repair(sp)
    if M.remote then return "Opravy statku dělá hostitel hry." end
    if not M.broken[sp.id] then return nil end
    if not hasAll(sp.need) then return "Chybí materiál: " .. needText(sp.need) .. " – kup ho v obchodě (Stavebniny)." end
    if M.workFn and not M.workFn(sp.hours, sp.roof and "Opravuješ střechu ze žebříku…" or "Opravuješ…") then return nil end
    consume(sp.need)
    M.broken[sp.id] = nil
    touch(); rebuild()
    if M.OnEvent then M.OnEvent("repair", sp.id) end
    return string.format("Opraveno: %s. Stav statku %d %%.", sp.name, floor(M.Condition() * 100 + 0.5))
end

-- řemeslník: materiál přiveze sám (o 30 % dráž), hotovo zítra ráno
function M.HireRepair(sp)
    if M.remote then M.log("Řemeslníka objednává hostitel hry.", WARN); return end
    local cost = sp.labor + matCost(sp.need, 1.3)
    if M.getMoney() < cost then M.log("Na řemeslníka nemáš peníze.", WARN); return end
    M.addMoney(-cost)
    M.ordered = M.ordered or {}
    M.ordered[sp.id] = true
    touch()
    M.log(string.format("Řemeslník přijde zítra ráno: %s za %s.", sp.name:lower(), items.Money(cost)), ACCENT)
end

-- ------------------------------------------------------------------ staveniště
function M.NearSite(r)
    local px, _, pz = player.Pos()
    for _, s in ipairs(M.sites) do
        local p = M.PLANS[s.kind]
        local sx, sz = toWorld(s, p.sign[1], p.sign[2])
        if (px - sx) ^ 2 + (pz - sz) ^ 2 < (r or 3.2) ^ 2 then return s end
    end
end

function M.Work(s, hours)
    if M.remote then M.log("Na stavbě pracuje hostitel hry.", WARN); return false end
    local st = M.PLANS[s.kind].stages[s.stage]
    if not st then return false end
    if not s.paid then
        if not hasAll(st.need) then M.log("Chybí materiál: " .. needText(st.need), WARN); return false end
        consume(st.need); s.paid = true
    end
    hours = min(hours, st.hours - s.work)
    if M.workFn and not M.workFn(hours, "Pracuješ na stavbě…") then return false end
    s.work = s.work + hours
    if s.work >= st.hours - 1e-3 then M.Advance(s) end
    touch()
    return true
end

function M.Advance(s)
    local p = M.PLANS[s.kind]
    local st = p.stages[s.stage]
    s.stage, s.work, s.paid, s.crew = s.stage + 1, 0, false, nil
    if s.stage > 3 then
        M.log(string.format("Stavba dokončena: %s!", p.name), GOOD)
        if M.OnEvent then M.OnEvent("built", s.kind) end
    else
        M.log(string.format("%s: hotovo „%s“. Další fáze: %s.", p.name, st.name, p.stages[s.stage].name), GOOD)
    end
    touch(); rebuild()
end

function M.HireCrew(s)
    if M.remote then M.log("Stavební firmu objednává hostitel hry.", WARN); return end
    local st = M.PLANS[s.kind].stages[s.stage]
    if not st or s.crew then return end
    local cost = st.labor * (1 - s.work / st.hours)
    if not s.paid and not hasAll(st.need) then
        cost = cost + matCost(st.need, 1.15)
    end
    if M.getMoney() < cost then M.log("Na stavební firmu nemáš peníze.", WARN); return end
    M.addMoney(-cost)
    if not s.paid then
        if hasAll(st.need) then consume(st.need) end
        s.paid = true
    end
    s.crew = true
    touch()
    M.log(string.format("Stavební firma Kamenice dokončí „%s“ do zítřejšího rána (%s).", st.name, items.Money(cost)), ACCENT)
end

-- ------------------------------------------------------------------ stavební režim (náhled)
function M.StartPlace(kind)
    if M.remote then M.log("Stavět může hostitel hry.", WARN); return end
    if not M.plans[kind] then return end
    local fh = world.buildings.farmhouse
    local px, _, pz = player.Pos()
    if fh and (px - fh.x) ^ 2 + (pz - fh.z) ^ 2 > 170 * 170 then
        M.log("Stavbu umístíš na statku – dojdi domů a otevři [B].", WARN); return
    end
    M.placing = kind
    M.rot = floor(((player.facing or 0) + 180) / 15 + 0.5) * 15
    if M.ghost then entity.destroy(M.ghost) end
    M.ghost = W.spawn("Models/build/" .. kind .. ".glb", px, -100, pz, { yaw = M.rot, name = "Náhled stavby" })
    M.open = false
    M.log("Stavební režim: R otočí o 15°, levé tlačítko nebo Enter postaví, Esc zruší.", "#cfe3b8")
end

function M.CancelPlace()
    if M.ghost then entity.destroy(M.ghost); M.ghost = nil end
    M.placing = nil
end

function M.GhostPose()
    local p = M.PLANS[M.placing]
    local px, _, pz = player.Pos()
    local f = rad(player.cam and player.cam.yaw or player.facing or 0)
    local dist = p.d / 2 + max(p.w, p.d) * 0.35 + 3
    local x = floor((px + sin(f) * dist) * 2 + 0.5) / 2
    local z = floor((pz + cos(f) * dist) * 2 + 0.5) / 2
    return x, z, M.rot
end

function M.UpdatePlace(pressed)
    if not M.placing or not M.ghost then return end
    if pressed("R") then M.rot = (M.rot + 15) % 360 end
    local x, z, yaw = M.GhostPose()
    local ok, why, y = M.CheckPlace(M.placing, x, z, yaw)
    M.placeOk, M.placeWhy = ok, why
    entity.set_position(M.ghost, x, (y or world.Height(x, z)) + 0.02, z)
    entity.set_rotation(M.ghost, 0, yaw, 0)
    if ok then entity.material_color(M.ghost, "*", { 0.55, 1.0, 0.6 }, { 0.05, 0.35, 0.08 })
    else entity.material_color(M.ghost, "*", { 1.0, 0.45, 0.4 }, { 0.45, 0.05, 0.03 }) end
    if (pressed("Mouse1") or pressed("Enter")) then
        if ok then M.Place(M.placing, x, z, yaw)
        else M.log(why or "Tady stavět nejde.", WARN) end
    end
end

function M.Place(kind, x, z, yaw)
    local ok, why, y = M.CheckPlace(kind, x, z, yaw)
    if not ok then return false, why end
    local s = { kind = kind, x = x, z = z, y = y, yaw = yaw, stage = 1, work = 0, paid = false }
    M.sites[#M.sites + 1] = s
    M.plans[kind] = nil       -- plán se spotřebuje (na další stavbu stejného typu nový plán)
    M.CancelPlace()
    touch()
    if M.built then spawnSite(s) end
    M.log(string.format("Staveniště vytyčeno: %s. U cedule [E] – materiál, práce nebo stavební firma.", M.PLANS[kind].name), GOOD)
    if M.OnEvent then M.OnEvent("site", kind) end
    return true
end

-- ------------------------------------------------------------------ hotové stavby: přínosy
local function siteOf(kind)
    for _, s in ipairs(M.sites) do if s.kind == kind and s.stage > 3 then return s end end
end

function M.TankPoint()
    local s = siteOf("machine_shed")
    if not s then return nil end
    return toWorld(s, 10.6, 3.2)
end

function M.NearTank(v)
    local x, z = M.TankPoint()
    if not x or not v then return false end
    return (v.x - x) ^ 2 + (v.z - z) ^ 2 < 7 * 7
end

function M.Refuel(v)
    local l = min(max(0, (v.k.fuelCap or 0) - (v.fuel or 0)), M.diesel)
    if l < 0.5 then
        M.log(M.diesel < 0.5 and "Nádrž na statku je prázdná – objednej naftu ([B] → Stavby)." or "Nádrž stroje je plná.", WARN)
        return
    end
    v.fuel = (v.fuel or 0) + l
    M.diesel = M.diesel - l
    touch()
    M.log(string.format("Natankováno %.0f l z vlastní nádrže (zbývá %.0f l).", l, M.diesel), ACCENT)
end

function M.OrderDiesel(l)
    if M.remote then M.log("Naftu objednává hostitel hry.", WARN); return end
    l = min(l, M.DIESEL_CAP - M.diesel)
    if l < 1 then M.log("Nádrž je plná."); return end
    local cost = l * M.DIESEL_PRICE
    if M.getMoney() < cost then M.log("Na naftu nemáš peníze.", WARN); return end
    M.addMoney(-cost)
    M.diesel = M.diesel + l
    touch()
    M.log(string.format("Cisterna dovezla %.0f l nafty za %s.", l, items.Money(cost)), ACCENT)
end

function M.IntakePoint()
    local s = siteOf("grain_store")
    if not s then return nil end
    return toWorld(s, 0, 5.4)
end

function M.GrainTotal()
    local t = 0
    for _, v in pairs(M.grain) do t = t + v end
    return t
end

function M.NearIntake(v)
    local x, z = M.IntakePoint()
    if not x then return nil end
    local function near(o) return o and (o.x - x) ^ 2 + (o.z - z) ^ 2 < 12 * 12 end
    if (v.grain or 0) > 1 and near(v) then return v end
    if v.hitch and (v.hitch.grain or 0) > 1 and near(v.hitch) then return v.hitch end
end

function M.UnloadGrain(v, onChanged)
    local src = M.NearIntake(v)
    if not src then return nil end
    if M.remote then return "Obilní sklad spravuje hostitel hry." end
    local kg = min(src.grain or 0, M.GRAIN_CAP - M.GrainTotal())
    if kg < 1 then return "Obilní sklad je plný." end
    local kind = src.grainKind or "wheat"
    M.grain[kind] = (M.grain[kind] or 0) + kg
    src.grain = (src.grain or 0) - kg
    if src.grain < 1 then src.grain, src.grainKind = 0, nil end
    if onChanged then onChanged(src) end
    touch()
    return string.format("Do vlastního skladu vysypáno %.0f kg (%s). Ve skladu %.1f t.", kg, crops.CROPS[kind].short, M.GrainTotal() / 1000)
end

-- odvoz do sila Agro Kamenice (pak jde prodat nebo vyvézt vlakem)
function M.HaulToSilo(rail)
    local t = M.GrainTotal()
    if t < 1000 then M.log("Odvoz se vyplatí nejméně od 1 t.", WARN); return end
    local room = rail.SILO_CAP - rail.SiloTotal()
    if room < 1000 then M.log("Silo Agro je plné.", WARN); return end
    local moved = 0
    for k, v in pairs(M.grain) do
        local kg = min(v, room - moved)
        if kg > 0 then rail.silo[k] = (rail.silo[k] or 0) + kg; M.grain[k] = v - kg; moved = moved + kg end
    end
    local cost = moved / 1000 * M.HAUL_PER_T
    M.addMoney(-cost)
    touch()
    M.log(string.format("Nákladní auta odvezla %.1f t do sila Agro Kamenice za %s.", moved / 1000, items.Money(cost)), ACCENT)
end

function M.SellGrainHome(kind, day, rail, europe)
    local kg = M.grain[kind] or 0
    if kg < 1 then return end
    local month = (seasons.Date(day))
    local price = europe.LocalPrice(kind, day, month) - 9      -- výkupce si obilí odveze sám
    local pay = kg / 1000 * price
    M.grain[kind] = 0
    M.addMoney(pay)
    touch()
    M.log(string.format("Výkupce odvezl ze skladu %.1f t (%s) za %s.", kg / 1000, crops.CROPS[kind].short, items.Money(pay)), ACCENT)
end

function M.DoorPoint(kind)
    local s = siteOf(kind)
    if not s then return nil end
    if kind == "greenhouse" then return toWorld(s, 8.6, 0) end
    if kind == "dairy" then return toWorld(s, 2.2, 3.7) end
    if kind == "orchard" then return toWorld(s, 10.5, 5.2) end
    return toWorld(s, 0, 2.6)
end

local function nearDoor(kind, r)
    local x, z = M.DoorPoint(kind)
    if not x then return false end
    local px, _, pz = player.Pos()
    return (px - x) ^ 2 + (pz - z) ^ 2 < (r or 2.4) ^ 2
end

M.VEG_PRICE, M.HONEY_PRICE = 1.25, 7.5

function M.NewDay(day)
    -- řemeslníci a stavební firma
    for id in pairs(M.ordered or {}) do
        if M.broken[id] then M.broken[id] = nil; M.log("Řemeslník opravil: " .. M.spotById[id].name:lower() .. ".", GOOD)
            if M.OnEvent then M.OnEvent("repair", id) end end
    end
    M.ordered = {}
    for _, s in ipairs(M.sites) do
        if s.crew and s.stage <= 3 then M.Advance(s) end
    end
    -- výnosy staveb
    local month = (seasons.Date(day))
    if M.Built("greenhouse") then M.veg = min(400, M.veg + ((month >= 4 and month <= 10) and 16 or 6)) end
    if M.Built("beehouse") then
        local h = (month >= 5 and month <= 8) and 2.6 or ((month == 4 or month == 9) and 0.9 or 0)
        M.honey = min(80, M.honey + h)
    end
    -- chátrání: občas se něco pokazí (vichřice, mráz)
    if day > 12 and M.rand(day) < 0.05 then
        local ok = {}
        for _, sp in ipairs(M.SPOTS) do if not M.broken[sp.id] then ok[#ok + 1] = sp end end
        if #ok > 0 then
            local sp = ok[floor(M.rand(day * 7 + 3) * #ok) + 1]
            M.broken[sp.id] = true
            M.log("V noci se na statku něco pokazilo: " .. sp.name:lower() .. ".", WARN)
        end
    end
    crops.yieldBonus = crops.yieldBonus or {}
    crops.yieldBonus.rapeseed = M.Built("beehouse") and 1.08 or nil
    touch(); rebuild()
end

function M.rand(n)
    local x = sin(n * 12.9898 + 78.233) * 43758.5453
    return x - floor(x)
end

-- ------------------------------------------------------------------ interakce pěšky
function M.Interaction()
    if M.placing then return nil end
    local sp = M.NearSpot(2.8)
    if sp then
        if hasAll(sp.need) then
            return string.format("[E] Opravit: %s (%.1f h práce)", sp.name, sp.hours), function() local r = M.Repair(sp); if r then M.log(r, GOOD) end end
        end
        return string.format("%s – potřeba %s  ·  [B] objednat řemeslníka", sp.name, needText(sp.need)), function() M.open = true; M.tab = 1 end
    end
    local s = M.NearSite()
    if s then
        local p = M.PLANS[s.kind]
        local st = p.stages[s.stage]
        if st then
            return string.format("[E] Staveniště: %s – %s (%d %%)", p.name, st.name, floor(s.work / st.hours * 100)),
                function() M.open = true; M.tab = 2; M.sel = s end
        end
    end
    if nearDoor("greenhouse", 2.6) then
        if M.veg >= 1 then
            return string.format("[E] Sklidit zeleninu – %.0f kg, odběratel vykoupí za %s", M.veg, items.Money(M.veg * M.VEG_PRICE)), function()
                local pay = M.veg * M.VEG_PRICE
                M.addMoney(pay); M.log(string.format("Sklizeno %.0f kg zeleniny, prodáno za %s.", M.veg, items.Money(pay)), GOOD)
                M.veg = 0; touch()
                if M.OnEvent then M.OnEvent("veg") end
            end
        end
        return "Skleník – zelenina dozrává (sklizeň každý den)", nil
    end
    if nearDoor("beehouse", 2.6) then
        if M.honey >= 0.5 then
            return string.format("[E] Vytočit med – %.1f kg za %s", M.honey, items.Money(M.honey * M.HONEY_PRICE)), function()
                local pay = M.honey * M.HONEY_PRICE
                M.addMoney(pay); M.log(string.format("Vytočeno %.1f kg medu, prodáno za %s.", M.honey, items.Money(pay)), GOOD)
                M.honey = 0; touch()
            end
        end
        return "Včelín – med dávají včely od dubna do září", nil
    end
end

-- ------------------------------------------------------------------ uložení
function M.Serialize()
    local broken = {}
    for k in pairs(M.broken) do broken[#broken + 1] = k end
    local sites = {}
    for _, s in ipairs(M.sites) do
        sites[#sites + 1] = { kind = s.kind, x = s.x, z = s.z, y = s.y, yaw = s.yaw, stage = s.stage, work = s.work, paid = s.paid, crew = s.crew }
    end
    local plans = {}
    for k in pairs(M.plans) do plans[#plans + 1] = k end
    local ordered = {}
    for k in pairs(M.ordered or {}) do ordered[#ordered + 1] = k end
    return { stock = M.stock, broken = broken, sites = sites, plans = plans, ordered = ordered, diesel = M.diesel, grain = M.grain,
             veg = M.veg, honey = M.honey }
end

function M.Deserialize(d)
    M.stock, M.broken, M.sites, M.plans, M.ordered = {}, {}, {}, {}, {}
    M.diesel, M.veg, M.honey = 0, 0, 0
    M.grain = { wheat = 0, barley = 0, rapeseed = 0 }
    if type(d) ~= "table" then
        for _, id in ipairs(M.START_BROKEN) do M.broken[id] = true end
        touch()
        return
    end
    for k, v in pairs(d.stock or {}) do if M.MATS[k] then M.stock[k] = tonumber(v) or 0 end end
    for _, k in ipairs(d.broken or {}) do if M.spotById[k] then M.broken[k] = true end end
    for _, s in ipairs(d.sites or {}) do
        if type(s) == "table" and M.PLANS[s.kind] then
            M.sites[#M.sites + 1] = { kind = s.kind, x = tonumber(s.x) or 0, z = tonumber(s.z) or 0, y = tonumber(s.y) or 0,
                yaw = tonumber(s.yaw) or 0, stage = tonumber(s.stage) or 1, work = tonumber(s.work) or 0, paid = s.paid == true, crew = s.crew == true }
        end
    end
    for _, k in ipairs(d.plans or {}) do if M.PLANS[k] then M.plans[k] = true end end
    for _, k in ipairs(d.ordered or {}) do M.ordered[k] = true end
    M.diesel = tonumber(d.diesel) or 0
    for k, v in pairs(d.grain or {}) do if M.grain[k] then M.grain[k] = tonumber(v) or 0 end end
    M.veg, M.honey = tonumber(d.veg) or 0, tonumber(d.honey) or 0
    touch()
end

-- spoluhráč: stav ze sítě
function M.ApplyNet(d)
    M.Deserialize(d)
    rebuild()
end

-- ------------------------------------------------------------------ okna
function M.IsOpen() return M.open end
function M.Close() M.open = false end

local function stockLine()
    local out = {}
    for _, k in ipairs(M.MAT_ORDER) do
        if (M.stock[k] or 0) > 0 then out[#out + 1] = string.format("%s %d", M.MATS[k].name:lower(), M.stock[k]) end
    end
    return #out > 0 and table.concat(out, ", ") or "prázdný"
end

-- záložka „Stavebniny“ v obchodě
function M.DrawShopTab()
    ui.text_wrapped("Materiál přivezeme na statek (doprava " .. items.Money(M.DELIVERY) .. " za objednávku). Plány staveb " ..
        "postavíš na pozemku statku – [B] Opravy a stavby.", DIM)
    ui.label("Na statku: " .. stockLine(), TEXT)
    if ui.begin_list("##stavebniny", -1, 430) then
        ui.label("Materiál", ACCENT)
        for _, k in ipairs(M.MAT_ORDER) do
            local d = M.MATS[k]
            ui.label(string.format("%s – %s / %s", d.name, items.Money(d.price), d.unit), TEXT)
            for _, n in ipairs({ 1, 5, 20 }) do
                if ui.button(string.format("%d##m%s%d", n, k, n), 70, 34) then M.BuyMaterial(k, n) end
                ui.same_line()
            end
            ui.label(string.format(" (máš %d)", M.stock[k] or 0), DIM)
        end
        ui.separator()
        ui.label("Plány staveb", ACCENT)
        for _, k in ipairs(M.PLAN_ORDER) do
            local p = M.PLANS[k]
            ui.label(string.format("%s – %s", p.name, items.Money(p.price)), TEXT)
            ui.text_wrapped(p.desc, DIM)
            local mats = {}
            for i, st in ipairs(p.stages) do
                local parts = {}
                for _, mk in ipairs(M.MAT_ORDER) do
                    if st.need[mk] then parts[#parts + 1] = st.need[mk] .. " " .. M.MATS[mk].unit .. " " .. M.MATS[mk].name:lower() end
                end
                mats[#mats + 1] = string.format("%d. %s (%s, %g h)", i, st.name, table.concat(parts, ", "), st.hours)
            end
            ui.text_wrapped(table.concat(mats, "  ·  "), DIM)
            if M.plans[k] then ui.label("Plán máš – postav ho přes [B].", GOOD)
            elseif ui.button("Koupit plán##" .. k, 200, 38) then M.BuyPlan(k) end
            ui.separator()
        end
        ui.end_list()
    end
end

function M.Draw(day, rail, europe)
    if not M.open then return end
    local sw, sh = ui.screen()
    local w, h = 900, 680
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Statek##build", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 22 }, function()
        ui.font("h1"); ui.label("Statek – opravy a stavby", ACCENT); ui.pop_font()
        ui.label(string.format("Peníze: %s  ·  stav statku %d %%  ·  materiál: %s", items.Money(M.getMoney()),
            floor(M.Condition() * 100 + 0.5), stockLine()), TEXT)
        if ui.begin_tabs("##buildtabs") then
            if ui.tab("Opravy domu") then
                ui.text_wrapped("Opravuj přímo na místě [E] (potřebuješ materiál ze stavebnin), nebo objednej řemeslníka – " ..
                    "materiál přiveze sám (o 30 % dráž) a hotovo bude zítra ráno.", DIM)
                if ui.begin_list("##spots", -1, 430) then
                    for _, sp in ipairs(M.SPOTS) do
                        if M.broken[sp.id] then
                            ui.label(sp.name, WARN)
                            ui.text_wrapped(string.format("Potřeba: %s  ·  %.1f h práce", needText(sp.need), sp.hours), DIM)
                            if M.ordered and M.ordered[sp.id] then ui.label("Řemeslník přijde zítra ráno.", GOOD)
                            elseif ui.button(string.format("Objednat řemeslníka (%s)##%s", items.Money(sp.labor + matCost(sp.need, 1.3)), sp.id), 380, 36) then
                                M.HireRepair(sp)
                            end
                        else
                            ui.label(sp.name .. " – opraveno", GOOD)
                        end
                        ui.separator()
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            if ui.tab("Plány a stavby") then
                local any = false
                for _, k in ipairs(M.PLAN_ORDER) do
                    if M.plans[k] then
                        any = true
                        ui.label("Plán: " .. M.PLANS[k].name, ACCENT)
                        if ui.button("Umístit stavbu##" .. k, 240, 40) then M.StartPlace(k) end
                    end
                end
                if not any then ui.label("Žádný nepostavený plán – kup ho v obchodě (záložka Stavebniny).", DIM) end
                ui.separator()
                if ui.begin_list("##sites", -1, 330) then
                    for i, s in ipairs(M.sites) do
                        local p = M.PLANS[s.kind]
                        if s.stage > 3 then
                            ui.label(p.name .. " – hotovo", GOOD)
                            if s.kind == "machine_shed" then
                                ui.label(string.format("Nafta v nádrži: %.0f / %d l (%s/l)", M.diesel, M.DIESEL_CAP, items.Money(M.DIESEL_PRICE)), TEXT)
                                if ui.button("Objednat 500 l##d" .. i, 200, 36) then M.OrderDiesel(500) end
                                ui.same_line()
                                if ui.button("Dotankovat plnou##d" .. i, 220, 36) then M.OrderDiesel(M.DIESEL_CAP) end
                            elseif s.kind == "grain_store" then
                                ui.label(string.format("Ve skladu %.1f / %d t", M.GrainTotal() / 1000, M.GRAIN_CAP / 1000), TEXT)
                                for _, ck in ipairs({ "wheat", "barley", "rapeseed" }) do
                                    if (M.grain[ck] or 0) > 1 then
                                        local price = europe.LocalPrice(ck, day, (seasons.Date(day))) - 9
                                        if ui.button(string.format("Prodat %s %.1f t (%s/t)##g%s", crops.CROPS[ck].short, M.grain[ck] / 1000,
                                            items.Money(price), ck), 420, 36) then M.SellGrainHome(ck, day, rail, europe) end
                                    end
                                end
                                if M.GrainTotal() >= 1000 and ui.button(string.format("Odvézt do sila Agro (%s/t)##h", items.Money(M.HAUL_PER_T)), 360, 36) then
                                    M.HaulToSilo(rail)
                                end
                            elseif s.kind == "greenhouse" then
                                ui.label(string.format("Zelenina k sklizni: %.0f kg (u dveří [E])", M.veg), TEXT)
                            elseif s.kind == "beehouse" then
                                ui.label(string.format("Med: %.1f kg (u včelína [E])", M.honey), TEXT)
                            elseif s.kind == "orchard" then
                                ui.label("Sad: [E] mezi stromy očesat, [E] u moštárny lis a kotel", TEXT)
                            elseif s.kind == "dairy" then
                                ui.label("Zpracování mléka u dveří [E]: máslo, tvaroh, sýr, kozí sýr", TEXT)
                            end
                        else
                            local st = p.stages[s.stage]
                            ui.label(string.format("%s – fáze %d/3: %s (%d %%)", p.name, s.stage, st.name, floor(s.work / st.hours * 100)), ACCENT)
                            if s.crew then ui.label("Stavební firma pracuje – hotovo zítra ráno.", GOOD)
                            else
                                ui.text_wrapped((s.paid and "Materiál je na stavbě. " or "Potřeba: " .. needText(st.need) .. ". ") ..
                                    string.format("Zbývá %.1f h práce.", st.hours - s.work), DIM)
                                if ui.button("Pracovat 2 h##w" .. i, 200, 38) then
                                    if M.Work(s, 2) then M.open = false end
                                end
                                ui.same_line()
                                local cost = st.labor * (1 - s.work / st.hours) + ((not s.paid and not hasAll(st.need)) and matCost(st.need, 1.15) or 0)
                                if ui.button(string.format("Stavební firma (%s)##c%d", items.Money(cost), i), 330, 38) then M.HireCrew(s) end
                            end
                        end
                        ui.separator()
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            ui.end_tabs()
        end
        if ui.button("Zavřít (Esc)", 200, 42) then M.open = false end
    end)
end

function M.DrawPlace()
    if not M.placing then return end
    local sw, sh = ui.screen()
    local p = M.PLANS[M.placing]
    ui.text(sw / 2, sh - 300, string.format("%s – R otočit · levé tlačítko / Enter postavit · Esc zrušit", p.name),
        { align = "center", size = 24, color = "#e9f0dc", shadow = true })
    ui.text(sw / 2, sh - 268, M.placeOk and "Tady se dá stavět" or (M.placeWhy or ""),
        { align = "center", size = 22, color = M.placeOk and GOOD or WARN, shadow = true })
end

function M.DrawLabels()
    for _, s in ipairs(M.sites) do
        if s.stage <= 3 then
            local p = M.PLANS[s.kind]
            local sx, sz = toWorld(s, p.sign[1], p.sign[2])
            ui.world_label(sx, world.Height(sx, sz) + 2.7, sz, string.format("Staveniště: %s (%d/3)", p.name, s.stage),
                { size = 18, color = "#f1ede2", max_distance = 70 })
        end
    end
end

return M
