-- Life Estate Farm – fotorealistický simulátor venkovského života (Voxario Studio Engine ≥ 1.43).
-- Etapa 1: hlavní menu, tvorba a ukládání postav, statek s interiérem, louka, sečení kosou, schnutí sena,
-- vidle, kolečko, stodola, výkupna s obchodem, hlad / žízeň / energie, akční lišta s inventářem,
-- kamera z první i třetí osoby, plné nastavení grafiky (DLSS / FSR / RT), zvuku a ovládání.
-- Etapa 2: stroje bez značek (traktor, vlek, žací stroj) s vlastní fyzikou jízdy, bláto a uvíznutí, tažné lano
-- a odtahová služba, prodejna strojů a venkovská banka (úvěr, spoření, výpis).
-- Etapa 5: hra s přítelem – hostuje počítač hráče (bez serveru), připojení přes místní síť nebo IP, společný statek.
-- Etapa 8: okresní město Kamenice (náměstí, kostel, obchody, kavárna, trh s denními cenami), čerpací stanice a nafta
-- ve strojích, autobus Lipová – Kamenice podle jízdního řádu (lef/town.lua, tools/lef_town.py).
-- Etapa 7: kůň s jízdou, beran, slepice a kohout s kurníkem (vejce), psí bouda.
-- Etapa 9: pole a plodiny – parcely ke koupi (banka, karta Pozemky), orba pluhem, setí secím strojem (pšenice, ječmen,
-- řepka podle kalendáře), růst po dnech, sklizeň kombajnem do zásobníku, přesyp na vlek, prodej ve výkupně (lef/crops.lua).
-- Etapa 10: železnice přes krajinu (most přes řeku, nádraží Kamenice, osobní a nákladní vlaky podle jízdního řádu),
-- silo Agro (příjem obilí, sklad, výkup) a vývoz vlakem do měst Evropy s denními cenami a zakázkami (lef/rail.lua, lef/europe.lua).
-- Etapa 11: opravy statku (střecha, okna, omítka, okap) a stavby z plánů ze stavebnin – kůlna s naftovou nádrží, skleník,
-- obilní sklad, včelín; stavební režim s náhledem, staveniště po fázích, stavební firma (lef/build.lua, tools/lef_build.py).
-- Příběh: statek po dědovi Františkovi – kapitoly s úkoly, dopisy, deník [J] (lef/story.lua).
-- Etapa 6: vesnice Lipová – domy sousedů, hospoda U Lípy, sousedé s denním programem, rozhovory a zakázky (lef/npc.lua).
local world = require("lef.world")
local player = require("lef.player")
local farm = require("lef.farm")
local items = require("lef.items")
local inventory = require("lef.inventory")
local needs = require("lef.needs")
local options = require("lef.options")
local creator = require("lef.creator")
local shop = require("lef.shop")
local hud = require("lef.hud")
local vehicles = require("lef.vehicles")
local bank = require("lef.bank")
local dealer = require("lef.dealer")
local seasons = require("lef.seasons")
local animals = require("lef.animals")
local coop = require("lef.coop")
local npc = require("lef.npc")
local town = require("lef.town")
local crops = require("lef.crops")
local rail = require("lef.rail")
local europe = require("lef.europe")
local build = require("lef.build")
local story = require("lef.story")
local guide = require("lef.guide")
local goals = require("lef.goals")
local soil = require("lef.soil")
local straw = require("lef.straw")
local dairy = require("lef.dairy")
local orchard = require("lef.orchard")

local G = { mode = "menu", money = 250, day = 1, char = nil, menuOpen = false, lastTod = nil, held = nil, heldId = nil }
_G.lef = G
local DAY_MINUTES = 48          -- reálné minuty na herní den
local deg, atan, sqrt, sin, cos, rad = math.deg, math.atan, math.sqrt, math.sin, math.cos, math.rad

local function log(text, color) hud.Note(text, color) end
farm.Log = log

local function lookFrom(x, y, z, tx, ty, tz)
    local cam = G.camera or entity.find("Camera")
    G.camera = cam
    local dx, dy, dz = tx - x, ty - y, tz - z
    entity.set_position(cam, x, y, z)
    entity.set_rotation(cam, deg(atan(dy, sqrt(dx * dx + dz * dz))), deg(atan(-dx, -dz)), 0)
end
G.LookFrom = lookFrom

local function env() return _G.world.environment() or {} end

-- ------------------------------------------------------------------ peníze
local function getMoney() return G.money end
local function addMoney(v)
    local before = G.money
    G.money = math.max(0, G.money + v)
    goals.transfer = bank.transfer
    goals.Money(G.money - before)
end
shop.Bind(getMoney, addMoney, log)
dealer.Bind(getMoney, addMoney, log)
bank.Bind(getMoney, addMoney, log, function() return G.day end)
animals.Bind(getMoney, addMoney, log)
npc.Bind(getMoney, addMoney, log)
town.Bind(getMoney, addMoney, log)
crops.Bind(getMoney, addMoney, log)
rail.Bind(getMoney, addMoney, log)
build.Bind(getMoney, addMoney, log)
story.Bind(getMoney, addMoney, log)
goals.Bind(getMoney, addMoney, log)
crops.OnHarvest = function(kg) goals.Harvest(kg) end
soil.Bind(getMoney, addMoney, log)
straw.Bind(getMoney, addMoney, log)
straw.OnBale = function() goals.Bale() end
dairy.Bind(getMoney, addMoney, log)
dairy.OnMade = function(kg) goals.Dairy(kg) end
dairy.OnSold = function(eur) goals.Stall(eur) end
orchard.Bind(getMoney, addMoney, log)
orchard.OnPick = function(kg) goals.Fruit(kg) end
orchard.OnPress = function(n, id) if id == "juice" then goals.Juice(n) end end
crops.OnSpread = function(kg) goals.Manure(kg); soil.total = soil.total + kg end
crops.heapState = function() return math.floor(soil.manure + 0.5) end
crops.applyHeap = function(v) soil.manure = tonumber(v) or soil.manure; soil.UpdatePile() end
-- denní hnůj od zvířat na hnojiště
local function animalCounts()
    local c = {}
    for _, kind in ipairs(animals.ORDER) do c[kind] = animals.Count(kind) end
    return c
end
farm.OnHay = function(kg) goals.Hay(kg) end
build.OnEvent = function(kind) story.Event(kind) end
hud.parcels = crops.MapRects
town.advance = function(h)
    local tod = env().time_of_day or 12
    _G.world.environment({ time_of_day = (tod + h) % 24 })
end
vehicles.log = log
coop.Bind(G, {
    log = log,
    StartClient = function(char, snap) G.StartGame(char, snap) end,
    SetDay = function(d) G.day = d; crops.day = d; seasons.ApplySun(d) end,
    Lost = function(why) G.ToMenu(); creator.screen = "coop" end,
})

-- absolutní herní čas v hodinách (den * 24 + denní doba) – mléčnice a stánek
function G.AbsHours()
    local e = _G.world.environment() or {}
    return (G.day or 1) * 24 + (e.time_of_day or G.tod or 12)
end

-- nový herní den: úroky v bance, slunce podle data (roční období)
local function newDay(n)
    n = n or 1
    local oldSeason = seasons.Season(G.day)
    G.day = G.day + n
    bank.NewDay(n)
    for d = G.day - n + 1, G.day do
        animals.NewDay(d)
        if not coop.IsClient() then crops.NewDay(d); rail.NewDay(d); build.NewDay(d)
            local cnt = animalCounts()
            soil.NewDay(cnt, straw.NewDay(cnt))
            orchard.NewDay(d)
        end
    end
    crops.day = G.day
    seasons.ApplySun(G.day)
    local s = seasons.Season(G.day)
    if s ~= oldSeason then
        local msg = { Jaro = "Přišlo jaro – tráva se rozrůstá, louky budou za pár dní k sečení.",
                      ["Léto"] = "Začíná léto – hlavní senoseč, seno za sucha uschne za pár hodin.",
                      Podzim = "Podzim – tráva roste pomaleji a seno schne déle. Připrav zásoby na zimu.",
                      Zima = "Zima – tráva neroste, v mrazu padá sníh. Prodávej zásoby ze stodoly." }
        log(msg[s] or s, "#e9c46a")
    end
end

-- ------------------------------------------------------------------ nářadí v ruce
-- uchycení nástroje v pravé ruce (kost handslot.r). Kosa a vidle mají úchop spočítaný s animacemi postavy
-- (lef/grips.lua): "hold" = nesení svisle u boku, "work" = při sečení / nabírání. Ostatní věci jen v dlani.
local GRIPS = require("lef.grips")
G.GRIP_TOOLS = { scythe = true, pitchfork = true }
function G.GripFor(model, id, mode)
    local m = model and GRIPS[model]
    local g = m and m[id]
    if not g then return nil end
    return g[mode or "hold"] or g.hold, g.scale
end
-- nástroj se spawnuje bez fit (fit by posunul počátek modelu ke spodku a úchop by neseděl)
function G.SpawnHeld(id, d)
    if G.GRIP_TOOLS[id] then return _G.world.spawn(d.model, 0, 0, 0, { name = d.name }) end
    return _G.world.spawn(d.model, 0, 0, 0, { fit = d.fit, name = d.name })
end
function G.HoldTool(tool, view, id, mode, model)
    entity.attach(tool, view, "handslot.r")
    local g, scale = G.GripFor(model or player.ModelFor(player.appearance or {}), id, mode)
    if g then
        entity.set_position(tool, g.pos[1], g.pos[2], g.pos[3])
        entity.set_rotation(tool, g.rot[1], g.rot[2], g.rot[3])
        entity.set_scale(tool, scale, scale, scale)
    else
        entity.set_position(tool, 0, 0, 0)
        entity.set_rotation(tool, 0, 90, 75)
    end
end
-- přepnutí úchopu hráčova nástroje (nesení / práce)
function G.SetGrip(mode)
    if not G.held or G.heldMode == mode then return end
    G.heldMode = mode
    G.HoldTool(G.held, player.view, G.heldId, mode)
end

local function updateHeld()
    local id = inventory.Selected()
    local d = id and items.Defs[id]
    local want = d and d.model or nil
    if farm.barrow and farm.barrow.held then want = nil end   -- obě ruce na kolečku: nástroj zůstane v inventáři
    player.hold = G.GRIP_TOOLS[id] and want ~= nil or false
    if want == G.heldModel then return end
    if G.held then entity.destroy(G.held); G.held = nil end
    G.heldModel, G.heldId, G.heldMode = want, id, "hold"
    if want and player.view then
        G.held = G.SpawnHeld(id, d)
        G.HoldTool(G.held, player.view, id, "hold")
    end
end

-- ------------------------------------------------------------------ ukládání
-- práce na opravě nebo stavbě: posune čas, stojí energii a jídlo (true = hotovo)
function G.Work(hours, msg)
    if needs.energy < hours * 6 + 4 then log("Jsi moc unavený – nejdřív se vyspi nebo se najez.", "#ffb27a"); return false end
    local tod = env().time_of_day or 12
    tod = tod + hours
    if tod >= 24 then tod = tod - 24; newDay(1) end
    _G.world.environment({ time_of_day = tod })
    G.lastTod = tod
    farm.Advance(hours, _G.world.weather())
    needs.energy = math.max(0, needs.energy - hours * 6)
    needs.hunger = math.max(0, needs.hunger - hours * 3)
    needs.thirst = math.max(0, needs.thirst - hours * 4)
    if coop.IsHost and coop.IsHost() then coop.Slept(0, tod) end
    player.Action("Use_Item", 1.5)
    log(string.format("%s %.1f h práce (je %d:%02d).", msg or "Pracuješ…", hours, math.floor(tod), math.floor((tod % 1) * 60)), "#cfe3b8")
    return true
end
build.workFn = function(h, msg) return G.Work(h, msg) end
orchard.workFn = function(h, msg) return G.Work(h, msg) end

local function saveKey() return "lef.save." .. (G.char and G.char.id or "test") end
local function coopKey() return "lef.coop." .. (G.char and G.char.id or "test") end

function G.Save()
    if not G.char or G.mode ~= "play" then return end
    if coop.IsClient() then
        -- u přítele se ukládá jen vlastní postava (inventář, potřeby); statek ukládá hostitel
        settings.set(coopKey(), { v = 1, inv = inventory.Serialize(), needs = needs.Serialize(), fp = player.cam.fp, npc = npc.Serialize() })
        if settings.save then settings.save() end
        return
    end
    local x, _, z = player.Pos()
    local e = env()
    settings.set(saveKey(), { v = 1, money = G.money, day = G.day, tod = e.time_of_day or 8, x = x, z = z, yaw = player.facing,
        fp = player.cam.fp, inv = inventory.Serialize(), needs = needs.Serialize(), farm = farm.Serialize(),
        vehicles = vehicles.Serialize(), bank = bank.Serialize(), animals = animals.Serialize(), npc = npc.Serialize(), crops = crops.Serialize(), rail = rail.Serialize(), build = build.Serialize(), story = story.Serialize(), guide = guide.Serialize(), goals = goals.Serialize(), soil = soil.Serialize(), straw = straw.Serialize(), dairy = dairy.Serialize(), orchard = orchard.Serialize(), snow = (_G.world.weather() or {}).snow_cover or 0 })
    if settings.save then settings.save() end
end

local function shedSpot()
    local x, z = world.ToWorld("shed", -1.6, 0.8)
    return x, z
end

local function spawnShopkeeper()
    if G.keeper then entity.destroy(G.keeper) end
    local x, z, b = world.ToWorld("shop", -2.6, 0.55)
    G.keeper = _G.world.spawn("Models/people/woman_casual.glb", x, b.y + 0.15, z, { fit = 1.66, yaw = b.yaw, name = "Prodavačka Marta" })
    anim.play(G.keeper, "Farm_Idle", 0, true)
end

function G.StartGame(char, snap)
    G.char = char
    creator.HidePreview()
    local data = settings.get(saveKey())
    local L = world.Layout
    if snap then
        -- spoluhráč: statek podle hostitele, vlastní inventář a potřeby z dřívějších návštěv
        local own = settings.get(coopKey())
        G.money, G.day = tonumber(snap.money) or 0, tonumber(snap.day) or 1
        local hx, hz = tonumber(snap.hx) or L.spawn.x, tonumber(snap.hz) or L.spawn.z
        player.Create(char, hx - 2, hz + 1.5, L.spawn.yaw)
        if type(own) == "table" and own.v then
            inventory.Deserialize(own.inv)
            needs.Deserialize(own.needs)
            npc.Deserialize(own.npc)
        else
            inventory.Reset({ { "scythe", 1 }, { "pitchfork", 1 }, { "bread", 2 }, { "water", 2 } })
            needs.Reset()
            npc.Deserialize(nil)
        end
        farm.Deserialize(snap.farm, shedSpot())
        vehicles.Deserialize(snap.vehicles)
        bank.Reset()
        animals.Deserialize(snap.animals, hx, hz)
        crops.Deserialize(snap.crops); crops.ApplyNet(snap.crops); crops.remote = true
        rail.Deserialize(snap.rail); rail.remote = true
        build.Deserialize(snap.build); build.remote = true
        story.Deserialize(nil); story.remote = true
        guide.Deserialize(nil)
        goals.Deserialize(nil)
        soil.Deserialize({ manure = type(snap.crops) == "table" and snap.crops.heap or 0 })
        straw.Deserialize(nil)
        dairy.Deserialize(nil)
        orchard.Deserialize(nil)
        _G.world.environment({ time_of_day = snap.tod or 8 })
        _G.world.weather({ snow_cover = tonumber(snap.snow) or 0, wetness = tonumber(snap.wet) or 0 })
        if type(snap.weather) == "table" then _G.world.weather(snap.weather) end
        if snap.clouds then _G.world.environment({ clouds = snap.clouds }) end
        if (type(own) == "table" and own.fp or options.s.fp) and not player.cam.fp then player.ToggleView() end
    elseif type(data) == "table" and data.v then
        G.money, G.day = tonumber(data.money) or 250, tonumber(data.day) or 1
        player.Create(char, data.x or L.spawn.x, data.z or L.spawn.z, data.yaw or L.spawn.yaw)
        inventory.Deserialize(data.inv)
        needs.Deserialize(data.needs)
        npc.Deserialize(data.npc)
        farm.Deserialize(data.farm, shedSpot())
        vehicles.Deserialize(data.vehicles)
        bank.Deserialize(data.bank)
        animals.Deserialize(data.animals, data.x or L.spawn.x, data.z or L.spawn.z)
        crops.Deserialize(data.crops); crops.remote = false
        rail.Deserialize(data.rail); rail.remote = false
        build.Deserialize(data.build); build.remote = false
        story.Deserialize(data.story); story.remote = false
        guide.Deserialize(data.guide)
        goals.Deserialize(data.goals)
        soil.Deserialize(data.soil)
        straw.Deserialize(data.straw)
        dairy.Deserialize(data.dairy)
        orchard.Deserialize(data.orchard)
        -- uložení ze starší verze: nové části statku dostanou výchozí stav, hráč se to dozví
        if data.soil == nil or data.straw == nil or data.dairy == nil or data.orchard == nil then
            G.upgraded = true
            log("Hra je aktualizovaná – tvůj statek zůstal. Nově: hnojiště, sláma a balíky, stánek u silnice a plány mléčnice a sadu.", "#e9c46a")
        end
        _G.world.environment({ time_of_day = data.tod or 8 })
        _G.world.weather({ snow_cover = tonumber(data.snow) or 0 })
        if data.fp and not player.cam.fp then player.ToggleView() end
        log("Hra načtena. Vítej zpátky, " .. char.name .. ".", "#e9c46a")
    else
        G.money, G.day = 250, 1
        player.Create(char, L.spawn.x, L.spawn.z, L.spawn.yaw)
        inventory.Reset({ { "scythe", 1 }, { "pitchfork", 1 }, { "bread", 2 }, { "water", 2 } })
        needs.Reset()
        npc.Deserialize(nil)
        farm.Deserialize(nil, shedSpot())
        vehicles.ClearAll()
        bank.Reset()
        animals.NewGame(L.spawn.x, L.spawn.z)
        crops.NewGame(); crops.remote = false
        rail.Deserialize(nil); rail.remote = false
        build.Deserialize(nil); build.remote = false
        story.NewGame(char); story.remote = false
        guide.NewGame()
        goals.NewGame()
        soil.NewGame()
        straw.NewGame()
        dairy.NewGame()
        orchard.NewGame()
        if G.selftest or game.env("VOXARIO_SELFTEST_ONLY") then story.popup, story.queue = nil, nil; guide.welcome = false end
        _G.world.environment({ time_of_day = 7.5 })
        if options.s.fp then player.ToggleView() end
        local city = creator.CityById(char.city)
        log(string.format("Vítej na statku u města %s, %s. Máš %s, kosu, vidle a kolečko v kůlně.", city.name, char.name, items.Money(250)), "#e9c46a")
        log("Louka je za kůlnou. Vezmi kosu (1), drž levé tlačítko a seč.", "#cfe3b8")
    end
    spawnShopkeeper()
    npc.Spawn()
    town.Build()
    crops.day = G.day
    crops.Build(G.day)
    soil.Build()
    straw.Build()
    dairy.Build()
    orchard.Build()
    do
        local home = creator.CityById(coop.IsClient() and coop.hostChar and coop.hostChar.city or char.city)
        rail.home = europe.byId[home.id] or { id = home.id, name = home.name, lat = home.lat or 50, lon = home.lon or 14 }
    end
    rail.Build()
    build.Build()
    story.SetPlayer(char)
    seasons.ApplySun(G.day)
    G.mode = "play"
    G.lastTod = env().time_of_day
    G.heldModel = nil
    updateHeld()
end

function G.ToMenu()
    G.Save()
    coop.Leave()
    vehicles.ClearAll()
    animals.ClearAll()
    npc.Destroy()
    town.Destroy(); town.Close()
    crops.Destroy()
    soil.Destroy()
    straw.Destroy()
    dairy.Destroy(); dairy.Close()
    orchard.Destroy(); orchard.Close()
    rail.Destroy(); rail.Close()
    build.Destroy(); build.Close(); story.open, story.popup = false, nil
    guide.Close(); guide.tip = nil; goals.Close(); goals.toast = nil
    bank.open, dealer.open = false, false
    farm.ClearAll()
    player.Destroy()
    if G.held then entity.destroy(G.held); G.held = nil end
    if G.keeper then entity.destroy(G.keeper); G.keeper = nil end
    G.mode = "menu"
    G.menuOpen = false
    creator.screen = "main"
    creator.LoadList()
    creator.ShowPreview(creator.New())
end

-- ------------------------------------------------------------------ interakce [E]
local function near(id, lx, lz, r, minY, maxY)
    local x, y, z = player.Pos()
    local ax, az, b = world.ToWorld(id, lx, lz)
    local dx, dz = ax - x, az - z
    if dx * dx + dz * dz > r * r then return false end
    local fy = (player.viewY or y) - b.y
    if minY and fy < minY then return false end
    if maxY and fy > maxY then return false end
    return true
end

local function interaction()
    if farm.barrow and farm.barrow.held then return "[E] Položit kolečko", farm.ToggleBarrow end
    if near("shop", -2.6, 2.6, 2.2) then return "[E] Obchod a výkup sena", function() shop.open = true end end
    if near("bank", -0.6, 0.9, 2.6) then
        if coop.IsClient() then return "Bankovní účet statku spravuje hostitel hry", nil end
        return "[E] Přepážka banky – úvěr a spoření", function() bank.open = true end
    end
    if near("dealer", -6.3, 2.2, 2.4) then return "[E] Prodej strojů a servis", function() dealer.open = true end end
    do
        local px, _, pz = player.Pos()
        local np, nfn = npc.Interaction(px, pz, G.day)
        if np then return np, nfn end
    end
    local ap, afn = animals.Interaction(G.day)
    if ap then return ap, afn end
    do
        local tp, tfn = town.Interaction(env().time_of_day or 12, coop.IsClient())
        if tp then return tp, tfn end
        local rp, rfn = rail.Interaction(env().time_of_day or 12, coop.IsClient())
        if rp then return rp, rfn end
        local bp, bfn = build.Interaction()
        if bp then return bp, bfn end
        local px, _, pz = player.Pos()
        local sp, sfn = soil.Interaction(px, pz, coop.IsClient())
        if sp then return sp, sfn end
        local stp, stfn = straw.Interaction(px, pz, coop.IsClient())
        if stp then return stp, stfn end
        local dp, dfn = dairy.Interaction(px, pz, coop.IsClient(), G.AbsHours())
        if dp then return dp, dfn end
        local op, ofn = orchard.Interaction(px, pz, coop.IsClient(), G.AbsHours())
        if op then return op, ofn end
    end
    local tractor = vehicles.Nearest(1.6, "drive")
    if tractor and tractor.owner and coop.Active() then
        local p = coop.players[tractor.owner]
        return string.format("%s – řídí %s", tractor.k.name, p and p.name or "spoluhráč"), nil
    end
    if tractor and not (farm.barrow and farm.barrow.held) then
        return "[E] Nastoupit: " .. tractor.k.name, function()
            vehicles.Enter(tractor)
            log("W/S plyn a brzda, A/D řízení, mezerník ruční brzda, H zapojit, L žací lišty, V kabina, E vystoupit.", "#cfe3b8")
        end
    end
    if farm.InBarn() then
        local c = farm.NearContainer(9)
        local carry = farm.CarryKg() + (c and (c.box.hay + c.box.grass) or 0)
        if carry > 0.05 then
            return string.format("[E] Uložit %.0f kg do stodoly", carry), function()
                local h, g = farm.UnloadToBarn()
                log(string.format("Ve stodole je %.0f kg sena a %.0f kg trávy (+%.1f kg).", farm.barnHay, farm.barnGrass, h + g))
            end
        elseif farm.barnHay + farm.barnGrass > 1 then
            local pay = farm.barnHay * items.Defs.hay.sell * 0.8 + farm.barnGrass * items.Defs.grass.sell * 0.8
            return string.format("[E] Zavolat výkupce – odvoz ze stodoly za %s (−20 %%)", items.Money(pay)), function()
                addMoney(pay)
                log(string.format("Výkupce odvezl %.0f kg za %s.", farm.barnHay + farm.barnGrass, items.Money(pay)), "#e9c46a")
                farm.barnHay, farm.barnGrass = 0, 0
                farm.UpdateBarnBales()
            end
        end
    end
    if farm.NearBarrow(2.0) then return "[E] Vzít kolečko", farm.ToggleBarrow end
    if near("farmhouse", -4.6, 1.0, 1.9, 2.5) or near("farmhouse", 4.8, 1.0, 1.6, 2.5) then
        if coop.IsClient() then return "Spát a posouvat čas může jen hostitel hry", nil end
        return "[E] Spát do rána (uloží hru)", function()
            local e = env()
            local tod = e.time_of_day or 22
            local hours = (24 - tod) + 6
            if tod < 6 then hours = 6 - tod else newDay(1) end
            local w0 = _G.world.weather() or {}
            if build.RoofLeaks() and ((w0.rain or 0) > 0.2 or (w0.wetness or 0) > 0.5) then
                needs.Sleep(hours * 0.6)
                needs.energy = math.min(needs.energy, 70)
                log("Celou noc ti kapalo na postel děravou střechou – moc ses nevyspal.", "#ffb27a")
            else
                needs.Sleep(hours)
            end
            farm.Advance(hours, _G.world.weather())
            _G.world.environment({ time_of_day = 6.0 })
            G.lastTod = 6.0
            coop.Slept(hours, 6.0)
            G.Save()
            log("Vyspal ses. Den " .. G.day .. ", 6:00. Hra uložena.", "#e9c46a")
        end
    end
    if near("farmhouse", 4.4, -3.6, 1.3, -0.5, 1.5) then
        return "[E] Napít se vody z kohoutku", function()
            needs.thirst = math.min(100, needs.thirst + 35)
            player.Action("Use_Item", 1.2)
            log("Napil ses vody.")
        end
    end
    return nil
end

-- ------------------------------------------------------------------ použití vybraného předmětu (levé tlačítko)
local swingT = 0
local function useItem(dt)
    local id, slot = inventory.Selected()
    if not id then return end
    local d = items.Defs[id]
    if id == "scythe" then
        if input.key("Mouse1") then
            if farm.barrow and farm.barrow.held then return end
            G.working = true
            swingT = swingT - dt
            if swingT <= 0 then
                swingT = 1.6
                G.SetGrip("work")
                player.Action("Farm_Mow", 1.6, 1.0)
                timer.after(0.55, function()
                    local kg, onMeadow, why = farm.Swing()
                    if why == "snow" then
                        if not G.warnedSnow then G.warnedSnow = true; log("Pod sněhem se sekat nedá. Počkej na jaro.", "#cfe3b8") end
                    elseif not onMeadow and not G.warnedMeadow then
                        G.warnedMeadow = true
                        log("Seno se dělá na loukách (mapa M). Tady jen zkrátíš trávník.", "#cfe3b8")
                    end
                end)
            end
        else
            if swingT > 0 then farm.Flush(player.facing - 90) end
            swingT = 0
            if not player.actionT then G.SetGrip("hold") end
        end
    elseif id == "pitchfork" then
        if not player.actionT then G.SetGrip("hold") end
        if input.pressed("Mouse1") and not player.actionT then
            G.SetGrip("work")
            player.Action("Farm_Fork", 1.5, 1.0)
            local ok, msg = farm.Fork()
            log(msg, ok and "#cfe3b8" or "#ffb27a")
        end
    elseif d and (d.kind == "food" or d.kind == "drink" or d.kind == "smoke") then
        if input.pressed("Mouse1") then
            local msg = needs.Consume(id)
            if msg then
                inventory.Remove(id, 1)
                player.Action("Use_Item", 1.4)
                log(msg)
            end
        end
    end
end

-- ------------------------------------------------------------------ čas, počasí, roční období
local nextWeather = 0
local function weatherCycle()
    if G.noWeather or coop.IsClient() or game.time() < nextWeather then return end
    nextWeather = game.time() + 240 + math.random() * 240
    -- počasí podle měsíce; v mrazu místo deště sněží (lef/seasons)
    local wt, clouds = seasons.PickWeather(G.day, G.temp or 10)
    G.snowing = (wt.snow or 0) > 0
    _G.world.weather(wt)
    _G.world.environment({ clouds = clouds })
    G.lastWeather, G.lastClouds = wt, clouds
end

local function weatherText(w)
    local rain = w.rain_now or 0
    if G.snowing then return (w.snow_cover or 0) > 0.3 and "Sněží – leží sníh" or "Sněží" end
    if (w.snow_cover or 0) > 0.3 then return "Leží sníh" end
    if (w.lightning or 0) > 0 and rain > 0.6 then return "Bouřka" end
    if rain > 0.5 then return "Déšť" elseif rain > 0.1 then return "Mrholení" end
    if (w.wetness or 0) > 0.3 then return "Po dešti – mokrá tráva" end
    return "Jasno, sucho"
end

local function advanceTime()
    local tod = env().time_of_day or 12
    local last = G.lastTod or tod
    local d = tod - last
    if d < -12 then
        d = d + 24
        -- u spoluhráče den počítá hostitel (stav světa)
        if not coop.IsClient() then newDay(1); log("Nový den: " .. G.day, "#e9c46a") end
    end
    if d < 0 or d > 6 then d = 0 end
    G.lastTod = tod
    return d, tod
end

-- ------------------------------------------------------------------ samotest a snímky
local function shot(name) game.screenshot(name .. ".png"); timer.sleep(0.3) end

local function Selftest()
    local only = game.env("VOXARIO_SELFTEST_ONLY") or "game"
    G.noWeather = true
    if graphics and graphics.detail_density then graphics.detail_density(0.5) end
    _G.world.environment({ time_of_day = 10.5, day_length = 0 })
    _G.world.weather({ rain = 0, snow = 0, storm = 0, wind = 0.25, instant = true })
    timer.sleep(2)
    timer.wait_until(function() return _G.world.loading() == 0 end)
    -- jen auta: rychlé záběry všech aut a přívěsu před prodejnou (VOXARIO_SELFTEST_ONLY=cars)
    if only == "cars" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.noHud, G.freeCam = true, true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        G.money = 200000
        for _, kind in ipairs(dealer.CARS) do dealer.Buy(kind) end
        timer.sleep(2.0)
        local onlyKind = game.env("VOXARIO_LEF_CAR") or game.env("LEF_CAR")
        if onlyKind == "" then onlyKind = nil end
        for _, v in ipairs(vehicles.list) do
          if not onlyKind or onlyKind == v.kind then
            -- auto na volné místo na příjezdu (ostatní stojí na ploše), po záběrech zpět
            local ox, oz, oyaw = v.x, v.z, v.yaw
            local sx, sz = world.ToWorld("dealer", 0, 30)
            v.x, v.z, v.yaw = sx, sz, 90
            vehicles.Place(v)
            timer.sleep(0.3)
            local fx, fz = math.sin(math.rad(v.yaw)), math.cos(math.rad(v.yaw))
            local lx, lz = -fz, fx
            -- tři čtvrtě zepředu (osa jízdy = yaw) a z boku
            local cx, cz = v.x + fx * 5.5 + lx * 4.0, v.z + fz * 5.5 + lz * 4.0
            lookFrom(cx, world.Height(cx, cz) + 1.7, cz, v.x, v.y + 0.7, v.z); timer.sleep(1.5); shot("car-" .. v.kind .. "-predek")
            cx, cz = v.x + lx * 6.5, v.z + lz * 6.5
            lookFrom(cx, world.Height(cx, cz) + 1.4, cz, v.x, v.y + 0.7, v.z); timer.sleep(1.2); shot("car-" .. v.kind .. "-bok")
            -- zezadu a detail přídě (kontrola, že na masce není žádný znak)
            cx, cz = v.x - fx * 6.0 - lx * 3.0, v.z - fz * 6.0 - lz * 3.0
            lookFrom(cx, world.Height(cx, cz) + 1.6, cz, v.x, v.y + 0.7, v.z); timer.sleep(1.2); shot("car-" .. v.kind .. "-zad")
            local fr = v.k.front or (v.k.length or 3.4) / 2
            cx, cz = v.x + fx * (fr + 1.6), v.z + fz * (fr + 1.6)
            lookFrom(cx, world.Height(cx, cz) + 0.9, cz, v.x + fx * fr, v.y + 0.6, v.z + fz * fr); timer.sleep(1.2)
            shot("car-" .. v.kind .. "-maska")
            v.x, v.z, v.yaw = ox, oz, oyaw
            vehicles.Place(v)
          end
        end
        game.log("SELFTEST auta hotovo")
        game.quit()
        return
    end
    -- menu kooperace a pauzy (VOXARIO_SELFTEST_ONLY=menus)
    if only == "menus" then
        creator.LoadList()
        if #(creator.list or {}) == 0 then
            creator.list = { { id = "menus", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" } }
        end
        timer.sleep(1.0); shot("62-menu-hlavni")
        creator.screen = "coop"
        timer.sleep(4.0); shot("63-menu-hrat-s-pritelem")
        creator.screen = "main"
        G.StartGame({ id = "menus", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        G.menuOpen = true
        timer.sleep(1.5); shot("64-pauza-hra-pro-pritele")
        G.menuOpen = false
        options.open = true
        timer.sleep(1.5); shot("65-nastaveni")
        options.open = false
        game.log("SELFTEST menu hotovo")
        game.quit()
        return
    end
    -- etapa 5: hra s přítelem – dvě instance hry (VOXARIO_SELFTEST_ONLY=coophost / coopjoin, stejný počítač)
    if only == "coophost" or only == "coopjoin" then
        local function wait(cond, sec)
            -- reálný čas (při dvou instancích se software Vulkanem běží hra pod 1 snímek/s)
            local w0 = os.time()
            while not cond() do
                timer.sleep(0.1)
                if os.time() - w0 > sec then return false end
            end
            return true
        end
        local M1 = world.Layout.meadows[1]
        local mx, mz = (M1.rect[1] + M1.rect[3]) / 2, (M1.rect[2] + M1.rect[4]) / 2
        if only == "coophost" then
            settings.set("lef.save.cooph", nil)
            G.StartGame({ id = "cooph", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
            timer.wait_until(function() return _G.world.loading() == 0 end)
            G.money = 5000
            for _, k in ipairs({ "cow", "sheep", "pig" }) do animals.Buy(k) end
            farm.SpawnSwath(mx + 3, mz, 0, 5, 0.5, 0)
            player.Teleport(mx, mz - 3, 0)
            assert(coop.Host(), "hostování selhalo")
            local back = coop.DecodeCode(coop.code)
            game.log("SELFTEST coop: hostuji, adresy " .. table.concat(lan.addresses() or {}, ", ") .. ", kód " .. tostring(coop.code) ..
                " -> " .. tostring(back) .. (back == coop.myAddress and " (sedí)" or " (NESEDÍ)"))
            local joined = wait(function() for _ in pairs(coop.players) do return true end return false end, 900)
            game.log("SELFTEST coop host: připojen hráč = " .. tostring(joined))
            if not joined then game.quit(); return end
            local money0 = G.money
            local swaths0 = #farm.swaths
            local milk0 = inventory.Count("milk")
            -- počkat na chat a změny od spoluhráče
            wait(function() return #coop.chat > 0 and #farm.swaths > swaths0 and G.money < money0 end, 300)
            local p
            for _, q in pairs(coop.players) do p = q end
            game.log(string.format("SELFTEST coop host: chat=%q, peníze %.0f -> %.0f, řádků %d -> %d, spoluhráč %s na %.1f %.1f",
                coop.chat[1] and coop.chat[1].text or "", money0, G.money, swaths0, #farm.swaths, p and p.name or "?", p and p.x or 0, p and p.z or 0))
            if p then
                G.noLook, G.freeCam = true, true
                local hx, _, hz = player.Pos()
                lookFrom(hx - 2.5, world.Height(hx, hz) + 2.4, hz - 4.0, p.x, p.y + 1.2, p.z)
                timer.sleep(2.0); shot("60-coop-host")
                G.noLook, G.freeCam = false, false
            end
            coop.Say("vítej na statku")
            -- spoluhráč vyloží vejce na stánek a odevzdá mléko do mléčnice
            local okAct = wait(function() return (dairy.stall.egg or 0) >= 6 and inventory.Count("milk") >= milk0 + 4.9 end, 300)
            game.log(string.format("SELFTEST coop host: zboží od spoluhráče: %s (vejce na pultu %.0f, mléko %.1f l)", tostring(okAct),
                dairy.stall.egg or 0, inventory.Count("milk")))
            wait(function() for _ in pairs(coop.players) do return false end return true end, 300)
            game.log("SELFTEST coop host: spoluhráč odešel, hotovo")
            game.quit()
            return
        end
        -- klient
        settings.set("lef.coop.coopc", nil)
        local char = { id = "coopc", name = "Eva Dvořáková", gender = "f", outfit = "casual", height = 1.0, city = "brno" }
        local ok = false
        -- kód hry: z nalezené hry v místní síti (jako hráč, který kód opíše); když vyhledání v CI nejde, přímo přes IP
        local code
        for _ = 1, 40 do
            lan.discover(coop.port, "life-estate-farm")
            timer.sleep(0.5)
            for _, s in ipairs(lan.servers() or {}) do code = code or coop.CodeFromName(s.name) end
            if code then break end
        end
        local ip = code and coop.DecodeCode(code)
        game.log("SELFTEST coop klient: kód hry " .. tostring(code) .. " -> " .. tostring(ip))
        for _ = 1, 400 do
            if coop.Join(code or "127.0.0.1", char) then
                ok = wait(function() return coop.role ~= "joining" end, 240) and coop.IsClient()
                if ok then break end
            end
            timer.sleep(2)
        end
        game.log("SELFTEST coop klient: připojeno = " .. tostring(ok) .. " " .. tostring(coop.status))
        if not ok then game.quit(); return end
        timer.wait_until(function() return _G.world.loading() == 0 end)
        wait(function() return coop.players[0] ~= nil and coop.players[0].tx ~= nil end, 30)
        local host = coop.players[0]
        game.log(string.format("SELFTEST coop klient: zvířat %d, řádků %d, peníze %.0f, den %d, hostitel %s",
            #animals.list, #farm.swaths, G.money, G.day, host and host.name or "?"))
        -- změny: chat, utracené peníze, nový řádek, posečení strojem
        coop.Say("ahoj, jdu sekat")
        G.money = G.money - 100
        farm.SpawnSwath(mx - 3, mz, 90, 4, 0, 0)
        farm.MowStrip(mx, mz + 4, 1, 0, 3, 90)
        player.Teleport(mx + 1.5, mz - 1.5, 200)
        -- stánek u silnice a mléčnice: spoluhráč použije stejné [E] akce jako ve hře
        inventory.Add("egg", 6)
        local _, putFn = dairy.Interaction(dairy.STALL.x, dairy.STALL.z, true, G.AbsHours())
        if putFn then putFn() end
        inventory.Add("milk", 5)
        coop.Act("milk", { milk = 5 }); inventory.Remove("milk", 5)
        local gone = wait(function() return inventory.Count("egg") < 0.5 and inventory.Count("milk") < 0.05 end, 30)
        game.log("SELFTEST coop klient: zboží předáno = " .. tostring(putFn ~= nil and gone))
        wait(function() return #coop.chat > 1 end, 120)
        game.log("SELFTEST coop klient: odpověď hostitele = " .. tostring(coop.chat[#coop.chat].text))
        if host then
            G.noLook, G.freeCam = true, true
            local cx, _, cz = player.Pos()
            lookFrom(cx + 2.0, world.Height(cx, cz) + 2.2, cz + 3.0, host.x, host.y + 1.1, host.z)
            timer.sleep(2.0); shot("61-coop-klient")
            G.noLook, G.freeCam = false, false
        end
        G.ToMenu()
        game.log("SELFTEST coop klient: hotovo")
        timer.sleep(1.0)
        game.quit()
        return
    end
    -- etapa 7: kůň (jízda), beran, slepice s kurníkem a vejci, kohout, pes v boudě (VOXARIO_SELFTEST_ONLY=farmyard)
    -- etapa 11: opravy statku, stavby z plánů a příběh (VOXARIO_SELFTEST_ONLY=build)
    if only == "build" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 10.0 })
        _G.world.weather({ rain = 0, clouds = 0.3, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local fh = world.buildings.farmhouse
        local function lookL(name, lx, ly, lz, tx, ty, tz, wait)
            local x, z = world.ToWorld("farmhouse", lx, lz)
            local ax, az = world.ToWorld("farmhouse", tx, tz)
            lookFrom(x, fh.y + ly, z, ax, fh.y + ty, az); timer.sleep(wait or 1.5); shot(name)
        end
        game.log(string.format("SELFTEST statek: stav %d %%, zatéká %s", math.floor(build.Condition() * 100), tostring(build.RoofLeaks())))
        lookL("111-statek-poskozeny", -3, 3.2, 19, -1, 3.0, 0, 2.0)
        lookL("112-statek-zezadu", 6, 4.0, -17, 2, 4.0, 0, 1.5)
        lookL("113-strecha-detail", -2.6, 6.5, 12, -2.6, 6.2, 2.6, 1.0)
        -- příběh: dopis a deník
        G.noHud = false
        story.popup, story.queue = "notar", { "deda" }
        timer.sleep(0.8); shot("114-dopis-notar")
        story.Close(); timer.sleep(0.6); shot("115-dopis-deda")
        story.Close(); story.open = true; timer.sleep(0.6); shot("116-denik"); story.open = false
        -- stavebniny
        do local qx, qz = world.ToWorld("shop", -2.6, 5.0); player.Teleport(qx, qz, 0) end
        shop.open = true; timer.sleep(1.0); shot("117-stavebniny"); shop.open = false
        for k, n in pairs({ tasky = 6, late = 4, okno = 2, malta = 9, barva = 2, okap = 1 }) do build.BuyMaterial(k, n) end
        -- oprava na místě
        local sp = build.spotById.roof_a
        local sx, sz = world.ToWorld("farmhouse", sp.at[1], sp.at[2])
        player.Teleport(sx, sz, 180)
        timer.sleep(0.5)
        local prompt = build.Interaction()
        game.log("SELFTEST oprava prompt: " .. tostring(prompt))
        needs.energy = 100
        game.log("SELFTEST oprava střechy: " .. tostring(build.Repair(sp)))
        for _, id in ipairs({ "roof_b", "win_a", "win_b", "plaster_a", "plaster_b", "gutter" }) do
            needs.energy = 100
            build.Repair(build.spotById[id])
        end
        game.log(string.format("SELFTEST statek po opravě: %d %%, materiál zbývá tasky %d", math.floor(build.Condition() * 100), build.stock.tasky or 0))
        _G.world.environment({ time_of_day = 11.0 })
        G.noHud = true
        lookL("118-statek-opraveny", -3, 3.2, 19, -1, 3.0, 0, 2.0)
        lookL("119-opraveny-zezadu", 6, 4.0, -17, 2, 4.0, 0, 1.5)
        story.Update(G.StoryCtx()); story.Update(G.StoryCtx()); story.Update(G.StoryCtx())
        game.log("SELFTEST příběh kapitola: " .. story.chapter)
        story.popup, story.queue = nil, nil
        -- plány a místa pro stavby kolem statku
        local function findSpot(kind, r0)
            for r = r0, 140, 6 do
                for a = 0, 345, 15 do
                    local x = fh.x + math.sin(math.rad(a)) * r
                    local z = fh.z + math.cos(math.rad(a)) * r
                    local yaw = (a + 180) % 360
                    local ok = build.CheckPlace(kind, x, z, yaw)
                    if ok then return x, z, yaw end
                end
            end
        end
        build.BuyPlan("greenhouse")
        local gx, gz, gyaw = findSpot("greenhouse", 26)
        game.log(string.format("SELFTEST místo skleník: %s %s", tostring(gx), tostring(gz)))
        -- náhled stavby (stavební režim)
        local px = gx - math.sin(math.rad(gyaw + 180)) * 0
        player.Teleport(gx + math.sin(math.rad(gyaw)) * 14, gz + math.cos(math.rad(gyaw)) * 14, (gyaw + 180) % 360)
        timer.sleep(0.6)
        build.StartPlace("greenhouse")
        build.rot = gyaw
        for _ = 1, 10 do build.UpdatePlace(function() return false end); timer.sleep(0.05) end
        G.noHud = false
        lookFrom(gx + math.sin(math.rad(gyaw)) * 22, world.Height(gx, gz) + 7, gz + math.cos(math.rad(gyaw)) * 22, gx, world.Height(gx, gz) + 1, gz)
        timer.sleep(1.2); shot("120-nahled-stavby")
        game.log(string.format("SELFTEST náhled: jde stavět %s (%s)", tostring(build.placeOk), tostring(build.placeWhy)))
        build.CancelPlace()
        local placed = build.Place("greenhouse", gx, gz, gyaw)
        game.log("SELFTEST položeno: " .. tostring(placed))
        local site = build.sites[#build.sites]
        local function siteShot(name)
            G.noHud = true
            lookFrom(gx + math.sin(math.rad(gyaw + 35)) * 22, world.Height(gx, gz) + 6, gz + math.cos(math.rad(gyaw + 35)) * 22, gx, world.Height(gx, gz) + 1.5, gz)
            timer.sleep(1.5); shot(name)
        end
        siteShot("121-stavba-zaklady")
        -- fáze 1 vlastníma rukama (materiál ze skladu), další fáze stavební firma přes noc
        build.BuyMaterial("beton", 8); build.BuyMaterial("cihly", 1)
        for _ = 1, 3 do needs.energy = 100; build.Work(site, 2) end
        game.log(string.format("SELFTEST stavba po práci: fáze %d", site.stage))
        siteShot("122-stavba-hruba")
        build.HireCrew(site); newDay(1)
        build.HireCrew(site); newDay(1)
        game.log(string.format("SELFTEST skleník hotov: %s, fáze %d", tostring(build.Built("greenhouse")), site.stage))
        _G.world.environment({ time_of_day = 15.0 })
        siteShot("123-sklenik-hotovy")
        lookFrom(gx + math.sin(math.rad(gyaw)) * 5, world.Height(gx, gz) + 1.7, gz + math.cos(math.rad(gyaw)) * 5, gx - math.sin(math.rad(gyaw)) * 3, world.Height(gx, gz) + 1.0, gz - math.cos(math.rad(gyaw)) * 3)
        timer.sleep(1.2); shot("124-sklenik-zblizka")
        -- další stavby (hotové rovnou přes stavební firmu)
        for _, kind in ipairs({ "machine_shed", "grain_store", "beehouse" }) do
            build.BuyPlan(kind)
            local x, z, yaw = findSpot(kind, 30)
            if x and build.Place(kind, x, z, yaw) then
                local s2 = build.sites[#build.sites]
                for _ = 1, 3 do build.HireCrew(s2); newDay(1) end
                game.log(string.format("SELFTEST %s: fáze %d na %.0f %.0f", kind, s2.stage, x, z))
            else
                game.log("SELFTEST " .. kind .. ": místo nenalezeno")
            end
        end
        game.log(string.format("SELFTEST stavby hotové: %d, zelenina %.0f kg, med %.1f kg", build.BuiltTotal(), build.veg, build.honey))
        -- nádrž a sklad obilí
        build.OrderDiesel(1500)
        game.log(string.format("SELFTEST nafta v nádrži: %.0f l", build.diesel))
        G.noHud = true
        lookFrom(fh.x + 60, fh.y + 55, fh.z + 75, fh.x, fh.y, fh.z - 5)
        timer.sleep(2.0); shot("125-statek-z-vysky")
        for _, s2 in ipairs(build.sites) do
            if s2.kind ~= "greenhouse" then
                local p2 = build.PLANS[s2.kind]
                local d = math.max(p2.w, p2.d) * 1.3 + 6
                lookFrom(s2.x + math.sin(math.rad(s2.yaw + 30)) * d, s2.y + 5, s2.z + math.cos(math.rad(s2.yaw + 30)) * d, s2.x, s2.y + 2.5, s2.z)
                timer.sleep(1.5); shot("126-" .. s2.kind)
            end
        end
        -- okno Statek a uložení
        G.noHud = false
        build.open = true; build.tab = 2; timer.sleep(0.8); shot("127-okno-stavby"); build.open = false
        story.Update(G.StoryCtx())
        story.popup, story.queue = nil, nil
        story.open = true; timer.sleep(0.6); shot("128-denik-dal"); story.open = false
        local ser = build.Serialize()
        local n = #build.sites
        build.Deserialize(ser); build.Build()
        game.log(string.format("SELFTEST uložení staveb: %s", tostring(#build.sites == n and build.Condition() >= 0.999)))
        G.Save()
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 12: hratelnost – úvod, nápověda F1, tipy, uložení a načtení celé hry (VOXARIO_SELFTEST_ONLY=play)
    if only == "play" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        _G.world.environment({ time_of_day = 9.0 })
        _G.world.weather({ rain = 0, clouds = 0.3, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local fh = world.buildings.farmhouse
        do
            local x, z = world.ToWorld("farmhouse", -3, 19)
            local ax, az = world.ToWorld("farmhouse", -1, 0)
            lookFrom(x, fh.y + 3.2, z, ax, fh.y + 3.0, az)
        end
        guide.welcome = true; timer.sleep(1.0); shot("131-uvod")
        guide.Close(); guide.Toggle(); timer.sleep(0.8); shot("132-ovladani")
        game.log("SELFTEST nápověda F1 otevřená: " .. tostring(guide.helpOpen))
        guide.Close()
        -- tip při hladu (jednou)
        needs.hunger = 30
        guide.checkT = 0
        guide.Update(0.1, G.GuideCtx())
        timer.sleep(0.8); shot("133-tip-hlad")
        game.log("SELFTEST tip hlad: " .. tostring(guide.seen.hunger and guide.tip ~= nil))
        local again = guide.tip
        guide.tip = nil; guide.checkT = 0
        guide.Update(0.1, G.GuideCtx())
        game.log("SELFTEST tip se neopakuje: " .. tostring(guide.tip == nil or guide.tip ~= again))
        -- změny stavu, uložení, návrat do menu a opětovné načtení
        G.money = 4321
        G.day = 7
        build.BuyMaterial("tasky", 3)
        inventory.Add("bread", 3)
        needs.hunger, needs.thirst = 55, 66
        story.chapter = 2
        local px, _, pz = player.Pos()
        local before = { money = G.money, day = G.day, tasky = build.stock.tasky, bread = inventory.Count("bread"),
                         hunger = needs.hunger, thirst = needs.thirst, chapter = story.chapter, cond = build.Condition(),
                         x = px, z = pz, parcels = 0, seen = guide.seen.hunger }
        for _, p in ipairs(crops.parcels) do if p.owned then before.parcels = before.parcels + 1 end end
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(2.0)
        local ax, _, az = player.Pos()
        local after = { money = G.money, day = G.day, tasky = build.stock.tasky, bread = inventory.Count("bread"),
                        hunger = needs.hunger, thirst = needs.thirst, chapter = story.chapter, cond = build.Condition(),
                        x = ax, z = az, parcels = 0, seen = guide.seen.hunger }
        for _, p in ipairs(crops.parcels) do if p.owned then after.parcels = after.parcels + 1 end end
        local bad = {}
        for k, v in pairs(before) do
            local w = after[k]
            local same = type(v) == "number" and type(w) == "number" and math.abs(v - w) < 0.6 or v == w
            if not same then bad[#bad + 1] = string.format("%s %s -> %s", k, tostring(v), tostring(w)) end
        end
        table.sort(bad)
        game.log("SELFTEST uložení a načtení: " .. tostring(#bad == 0) .. (#bad > 0 and (" (" .. table.concat(bad, "; ") .. ")") or ""))
        game.log("SELFTEST úvod po načtení skrytý: " .. tostring(not guide.welcome))
        G.noHud = false
        do
            local x, z = world.ToWorld("farmhouse", -3, 19)
            local tx, tz = world.ToWorld("farmhouse", -1, 0)
            lookFrom(x, fh.y + 3.2, z, tx, fh.y + 3.0, tz)
        end
        timer.sleep(1.5); shot("134-po-nacteni")
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 13: kronika statku – statistiky, úspěchy s odměnou, roční vyúčtování (VOXARIO_SELFTEST_ONLY=chronicle)
    if only == "chronicle" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        _G.world.environment({ time_of_day = 10.0 })
        _G.world.weather({ rain = 0, clouds = 0.3, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local fh = world.buildings.farmhouse
        local x, z = world.ToWorld("farmhouse", -3, 19)
        local ax, az = world.ToWorld("farmhouse", -1, 0)
        lookFrom(x, fh.y + 3.2, z, ax, fh.y + 3.0, az)
        -- příjmy a výdaje přes společnou funkci peněz
        goals.addMoney(800); goals.addMoney(-300)
        game.log(string.format("SELFTEST statistiky peněz: %s (vyděláno %.0f, utraceno %.0f)",
            tostring(goals.stats.earned == 800 and goals.stats.spent == 300), goals.stats.earned, goals.stats.spent))
        -- seno a sklizeň přes háčky farmy a polí
        farm.OnHay(1100); crops.OnHarvest(1200)
        local m1 = G.money
        goals.checkT = 0; goals.Update(0.1, G.GoalsCtx())
        goals.checkT = 0; goals.Update(0.1, G.GoalsCtx())
        game.log(string.format("SELFTEST úspěchy: %s (seno %s, žně %s, odměny %.0f)",
            tostring(goals.unlocked.hay1 == true and goals.unlocked.harv1 == true),
            tostring(goals.unlocked.hay1), tostring(goals.unlocked.harv1), G.money - m1))
        timer.sleep(1.0); shot("141-uspech")
        local before = G.money
        goals.checkT = 0; goals.Update(0.1, G.GoalsCtx())
        game.log("SELFTEST úspěch se neopakuje: " .. tostring(G.money == before))
        goals.toast = nil
        goals.Toggle(); timer.sleep(0.8); shot("142-kronika")
        game.log("SELFTEST kronika K otevřená: " .. tostring(goals.open))
        goals.Close()
        -- vzdálenost
        local km0 = goals.stats.km
        goals.lastX, goals.lastZ = nil, nil
        for i = 0, 100 do goals.Track(i * 10, 0) end
        goals.Track(5000, 0)   -- skok (autobus, načtení) se nepočítá
        game.log(string.format("SELFTEST vzdálenost: %s (%.2f km)", tostring(math.abs(goals.stats.km - km0 - 1.0) < 0.01), goals.stats.km - km0))
        -- roční vyúčtování: přeskok do dalšího roku
        G.day = seasons.daysPerMonth * 12 + 1
        goals.checkT = 0; goals.Update(0.1, G.GoalsCtx())
        game.log("SELFTEST roční vyúčtování: " .. tostring(goals.summary ~= nil and goals.summary.year == 1 and goals.year == 2))
        timer.sleep(0.8); shot("143-vyuctovani")
        goals.Close()
        -- uložení a načtení kroniky
        local st = { earned = goals.stats.earned, harvest = goals.stats.harvestKg, year = goals.year, n = 0 }
        for _ in pairs(goals.unlocked) do st.n = st.n + 1 end
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local n = 0
        for _ in pairs(goals.unlocked) do n = n + 1 end
        game.log(string.format("SELFTEST kronika po načtení: %s", tostring(goals.stats.earned == st.earned and
            goals.stats.harvestKg == st.harvest and goals.year == st.year and n == st.n)))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- kolečko zblízka (VOXARIO_SELFTEST_ONLY=barrow nebo součást people)
    local function barrowShots(px, pz)
    -- kolečko: v klidu stojí kolem i nohama na zemi; v rukou za rukojeti (obě ruce), kolo na zemi
    local b = farm.barrow
    if b then
        local bxr, bzr = px - 4, pz + 4
        b.x, b.z, b.yaw, b.held, b.groundY = bxr, bzr, 0, false, nil
        timer.sleep(0.6)
        local gy = world.Ground(bxr, bzr)
        local wx, wy, wz = farm.BarrowPoint(farm.BarrowModel.wheel[1], farm.BarrowModel.wheel[2], 0)
        local lx, ly, lz = farm.BarrowPoint(farm.BarrowModel.legs[1], farm.BarrowModel.legs[2], 0.2)
        local offW, offL = wy - world.Ground(wx, wz), ly - world.Ground(lx, lz)
        game.log(string.format("SELFTEST kolečko stojí: %s (kolo %.3f nad zemí, noha %.3f nad zemí, náklon %.1f°)",
            tostring(math.abs(offW) < 0.04 and math.abs(offL) < 0.06), offW, offL, b.pitch or 0))
        lookFrom(bxr + 0.1, gy + 0.45, bzr - 2.3, bxr, gy + 0.25, bzr)
        timer.sleep(0.4); shot("210-kolecko-stoji")
        if player.view then entity.set_visible(player.view, true) end
        player.Teleport(bxr - 1.5, bzr, 90)
        b.held = true
        timer.sleep(1.2)
        local x, y, z = player.Pos()
        local vy = player.viewY or (y - 1)
        lookFrom(x + 0.9, vy + 1.1, z - 3.4, x + 0.9, vy + 0.7, z)
        timer.sleep(0.4); shot("211-kolecko-v-rukou-bok")
        lookFrom(x - 1.6, vy + 1.6, z - 1.8, x + 0.9, vy + 0.6, z)
        timer.sleep(0.4); shot("212-kolecko-v-rukou-zezadu")
        local worst = 0
        for _, side in ipairs({ { "hand_l", 1 }, { "hand_r", -1 } }) do
            local h = entity.bone_position(player.view, side[1])
            -- rukojeť: model z = -strana (levá ruka postavy je u rukojeti z < 0 při pohledu ve směru jízdy)
            local gx, gy2, gz = farm.BarrowPoint(farm.BarrowModel.grip[1], farm.BarrowModel.grip[2], -side[2] * 0.261)
            if h then
                worst = math.max(worst, math.sqrt((h.x - gx) ^ 2 + (h.y - gy2) ^ 2 + (h.z - gz) ^ 2))
                game.log(string.format("SELFTEST kolečko %s: zápěstí %.2f %.2f %.2f, rukojeť %.2f %.2f %.2f (hráč %.2f %.2f %.2f, směr %.0f, klip %s)",
                    side[1], h.x, h.y, h.z, gx, gy2, gz, x, vy, z, player.facing, tostring(player.anim)))
            end
        end
        wx, wy, wz = farm.BarrowPoint(farm.BarrowModel.wheel[1], farm.BarrowModel.wheel[2], 0)
        local offH = wy - world.Ground(wx, wz)
        game.log(string.format("SELFTEST kolečko v rukou: %s (zápěstí–rukojeť max %.2f m, kolo %.3f nad zemí, náklon %.1f°)",
            tostring(worst < 0.15 and math.abs(offH) < 0.05), worst, offH, b.pitch or 0))
        b.held = false
        if player.view then entity.set_visible(player.view, false) end
    end
    end
    -- domy: vchod zvenku, interiér a průchod dveřmi pro každý typ stavby (VOXARIO_SELFTEST_ONLY=houses)
    if only == "houses" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam, G.noHud = true, true, true
        _G.world.environment({ time_of_day = 10.5 })
        _G.world.weather({ rain = 0, clouds = 0.25, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(3.0)
        -- {stavba, x dveří, líc zdi se dveřmi (z, venek na +z), bod uvnitř (z)} v souřadnicích stavby
        local DOORS = {
            { "farmhouse", 0.0, 5.0, 2.0 }, { "dum_1", 0.0, 4.0, 1.5 }, { "dum_2", 0.0, 4.0, 1.5 }, { "dum_3", 0.0, 4.0, 1.5 },
            { "pub", 0.0, 5.5, 2.5 }, { "shop", -2.0, 5.0, 3.0 }, { "bank", 0.0, 5.0, 2.5 }, { "dealer", -1.5, 7.0, 4.0 },
            { "pumpa", -2.5, -3.5, -5.6 }, { "nadrazi", 0.0, 4.5, 1.8 }, { "kostel", 0.0, 16.0, 12.5 },
        }
        local seen = {}
        for _, def in ipairs(world.Layout.buildings) do
            local m = def.model:match("townhouse_(%a)")
            if m and not seen[m] then seen[m] = true; DOORS[#DOORS + 1] = { def.id, -3.0, 6.0, 3.8 } end
        end
        local okAll, n = true, 0
        local only_ids = game.env("VOXARIO_SELFTEST_IDS")      -- ladění: jen vybrané stavby (čárkou)
        for i, d in ipairs(DOORS) do
            local b = world.buildings[d[1]]
            if only_ids and not ("," .. only_ids .. ","):find("," .. d[1] .. ",", 1, true) then b = nil end
            if b then
                n = n + 1
                local ox, oz = world.ToWorld(d[1], d[2], d[3] + 3.0)
                local ix, iz = world.ToWorld(d[1], d[2], d[4])
                local fy = world.Ground(ix, iz, world.Height(ix, iz) + 1.4)   -- podlaha (paprsek pod stropem)
                player.Teleport(ox, oz, (b.yaw + 180) % 360, fy + 2.0)
                timer.wait_until(function() return _G.world.loading() == 0 end)
                timer.sleep(0.6)
                -- zvenku: vchod z 8 m, mírně z boku
                local vx, vz = world.ToWorld(d[1], d[2] + 2.5, d[3] + 8.5)
                lookFrom(vx, world.Ground(vx, vz) + 1.7, vz, ox, world.Ground(ox, oz) + 1.4, oz)
                timer.sleep(0.8); shot(string.format("%02d-%s-vchod", 230 + i, d[1]))
                -- průchod dveřmi: chůze k bodu uvnitř
                local dx, dz = ix - ox, iz - oz
                local l = math.sqrt(dx * dx + dz * dz)
                player.autoMove = { dx / l, dz / l }
                local t0 = game.time()
                timer.wait_until(function()
                    local px, _, pz = player.Pos()
                    return (px - ix) ^ 2 + (pz - iz) ^ 2 < 0.36 or game.time() - t0 > 7
                end)
                player.autoMove = nil
                timer.sleep(0.3)
                local px, py, pz = player.Pos()
                local lx = (px - b.x) * math.cos(math.rad(b.yaw)) - (pz - b.z) * math.sin(math.rad(b.yaw))
                local lz = (px - b.x) * math.sin(math.rad(b.yaw)) + (pz - b.z) * math.cos(math.rad(b.yaw))
                game.log(string.format("SELFTEST dům %s: postava stojí v (%.2f, %.2f) stavby, výška %.2f nad podlahou", d[1], lx, lz, py - fy))
                local dist = math.sqrt((px - ix) ^ 2 + (pz - iz) ^ 2)
                local ok = dist < 0.8
                okAll = okAll and ok
                game.log(string.format("SELFTEST dům %s: vchod %s (%.2f m od cíle uvnitř, podlaha %.2f, terén u dveří %.2f)",
                    d[1], tostring(ok), dist, fy, world.Height(ox, oz)))
                -- uvnitř: pohled od dveří do místnosti
                local kx, kz = world.ToWorld(d[1], d[2] + 0.4, d[4] + 0.6)
                local tx, tz = world.ToWorld(d[1], d[2] - 1.0, d[4] - 4.0)
                lookFrom(kx, fy + 1.65, kz, tx, fy + 1.1, tz)
                timer.sleep(1.0); shot(string.format("%02d-%s-uvnitr", 230 + i, d[1]))
                -- zevnitř ven: dveře a zárubeň (prolínání)
                local jx, jz = world.ToWorld(d[1], d[2] - 0.8, d[4])
                local qx, qz = world.ToWorld(d[1], d[2], d[3] + 1.0)
                lookFrom(jx, fy + 1.6, jz, qx, fy + 1.1, qz)
                timer.sleep(0.8); shot(string.format("%02d-%s-dvere-zevnitr", 230 + i, d[1]))
            end
        end
        -- pumpa a silnice: pohled podél silnice (rovina)
        local p = world.buildings.pumpa
        if p then
            local sx, sz = p.x - 60, p.z - 26
            lookFrom(sx, world.Height(sx, sz) + 3.0, sz, p.x, p.y + 2.0, p.z)
            timer.sleep(1.5); shot("229-pumpa-silnice")
            game.log(string.format("SELFTEST pumpa: výška %.2f, silnice %.2f / %.2f / %.2f", p.y, world.Height(p.x - 40, 60.9),
                world.Height(p.x, 57.1), world.Height(p.x + 40, 53.3)))
        end
        game.log(string.format("SELFTEST domy dovnitř: %s (%d staveb)", tostring(okAll), n))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    if only == "barrow" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "casual", height = 1.0, city = "praha" })
        G.noLook, G.freeCam, G.noHud = true, true, true
        _G.world.environment({ time_of_day = 10.5 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local px, _, pz = player.Pos()
        barrowShots(px, pz)
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- postavy zblízka: muž a žena (pracovní i volné oblečení), klid, chůze po fázích, kosa v ruce a sekání (VOXARIO_SELFTEST_ONLY=people)
    if only == "face" then   -- mimika: obličeje zblízka (klid, mluva, výrazy)
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam, G.noHud = true, true, true
        _G.world.environment({ time_of_day = 10.5 })
        _G.world.weather({ rain = 0, clouds = 0.2, snow_cover = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local px, _, pz = player.Pos()
        if player.view then entity.set_visible(player.view, false) end
        local list = { { "m", "work" }, { "f", "work" }, { "m", "casual" }, { "f", "casual" } }
        local ids = {}
        local bx, bz = px + 6, pz + 6
        for i, v in ipairs(list) do
            local model, h = player.ModelFor({ gender = v[1], outfit = v[2], height = 1.0 })
            local x = bx + (i - 1) * 3.0
            ids[i] = _G.world.spawn(model, x, world.Ground(x, bz), bz, { fit = h, yaw = 180, name = "Tvar" .. i })
            anim.play(ids[i], "Farm_Idle", 0, true)
        end
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.0)
        game.camera_fov(28)
        local function eyes(id)
            local l, r = entity.bone_position(id, "eyeball_l"), entity.bone_position(id, "eyeball_r")
            if not l or not r then local h = entity.bone_position(id, "head"); return h.x, h.y + 0.08, h.z end
            return (l.x + r.x) / 2, (l.y + r.y) / 2, (l.z + r.z) / 2
        end
        local face = rawget(_G, "face")   -- API mimiky enginu (od 1.46), starší engine: nil
        for i, id in ipairs(ids) do
            for j, o in ipairs(ids) do entity.set_visible(o, j == i) end
            local ex, ey, ez = eyes(id)
            lookFrom(ex, ey - 0.02, ez - 0.75, ex, ey - 0.04, ez)
            if face then face.look_at(id, ex, ey - 0.02, ez - 0.75) end   -- dívá se do kamery
            timer.sleep(0.6); shot(string.format("301-tvar-%d-klid", i))
            if i == 3 then   -- ladění: bez doplňků obličeje (oči, zuby, dutina)
                game.log("SELFTEST části: " .. table.concat(entity.parts(id), ", "))
                entity.show_part(id, "face_parts", false)
                timer.sleep(0.3); shot("301-tvar-3-bez-doplnku")
                entity.show_part(id)
            end
            if face then
                local st = face.state(id)
                game.log(string.format("SELFTEST pohled %d: yaw %.1f pitch %.1f hlava %s", i, st._yaw or 0, st._pitch or 0, tostring(st._head)))
            end
            lookFrom(ex + 0.5, ey, ez - 0.55, ex, ey - 0.04, ez)
            timer.sleep(0.3); shot(string.format("302-tvar-%d-z-boku", i))
            lookFrom(ex, ey - 0.02, ez - 0.75, ex, ey - 0.04, ez)
            if face then
                for _, e in ipairs({ "smile", "sad", "angry", "surprise" }) do
                    face.expression(id, e, 1.0, 0)
                    timer.sleep(0.5); shot(string.format("303-tvar-%d-%s", i, e))
                end
                face.expression(id, "neutral", 1.0, 0)
                face.say(id, "Dobrý den, jak se máte? Já se mám výborně.")
                for k = 1, 4 do timer.sleep(0.35); shot(string.format("304-tvar-%d-mluvi-%d", i, k)) end
                face.stop(id)
                -- detail: oči a otevřená ústa zblízka
                lookFrom(ex, ey, ez - 0.32, ex, ey - 0.03, ez)
                face.look_at(id, ex, ey, ez - 0.32)
                timer.sleep(0.5); shot(string.format("305-tvar-%d-detail", i))
                face.set(id, "jawOpen", 0.75)
                timer.sleep(0.4); shot(string.format("306-tvar-%d-pusa", i))
                face.set(id)
            end
        end
        game.log("SELFTEST mimika: " .. (face and "true" or "bez API"))
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    if only == "people" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam, G.noHud = true, true, true
        _G.world.environment({ time_of_day = 10.5 })
        _G.world.weather({ rain = 0, clouds = 0.2, snow_cover = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local px, _, pz = player.Pos()
        if player.view then entity.set_visible(player.view, false) end
        local list = { { "m", "work" }, { "m", "casual" }, { "f", "work" }, { "f", "casual" } }
        local ids, held, models = {}, nil, {}
        local bx, bz = px + 6, pz + 6
        for i, v in ipairs(list) do
            local model, h = player.ModelFor({ gender = v[1], outfit = v[2], height = 1.0 })
            local x = bx + (i - 1) * 1.6
            ids[i] = _G.world.spawn(model, x, world.Ground(x, bz), bz, { fit = h, yaw = 180, name = "Postava" .. i })
            models[i] = model
            anim.play(ids[i], "Farm_Idle", 0, true)
        end
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.0)
        local cy = world.Ground(bx, bz)
        local mid = bx + 2.4
        lookFrom(mid, cy + 1.3, bz - 5.2, mid, cy + 1.0, bz)
        timer.sleep(0.8); shot("201-postavy-zepredu")
        -- každá postava zvlášť zblízka (ostatní skryté), aby nic nezakrývalo
        local function solo(i)
            for j = 1, 4 do entity.set_visible(ids[j], j == i) end
            if held then for j = 1, 4 do if held[j] then entity.set_visible(held[j], j == i) end end end
        end
        local function px_(i) return bx + (i - 1) * 1.6 end
        for i = 1, 4 do
            solo(i)
            local x = px_(i)
            lookFrom(x + 2.6, cy + 1.1, bz, x, cy + 0.95, bz)
            timer.sleep(0.5); shot(string.format("202-bok-%d", i))
            lookFrom(x - 1.2, cy + 1.3, bz + 1.0, x, cy + 1.1, bz)
            timer.sleep(0.5); shot(string.format("203-detail-%d", i))
        end
        -- chůze: fáze kroku (klip zastavený v 6 časech), z boku zblízka
        local walk = "Farm_Walk"
        for i = 1, 4 do anim.play(ids[i], walk, 0, true); anim.speed(ids[i], 0) end
        local len = anim.length(ids[1], walk) or 1.0
        for _, i in ipairs({ 1, 3 }) do
            solo(i)
            local x = px_(i)
            for k = 0, 5 do
                anim.seek(ids[i], len * k / 6)
                lookFrom(x + 3.0, cy + 1.0, bz, x, cy + 0.9, bz)
                timer.sleep(0.35); shot(string.format("204-chuze-%d-%d", i, k))
            end
        end
        -- kosa v ruce (stejně jako ve hře: kost handslot.r) – klid, sekání
        local d = items.Defs.scythe
        held = {}
        for i = 1, 4 do
            held[i] = G.SpawnHeld("scythe", d)
            G.HoldTool(held[i], ids[i], "scythe", "hold", models[i])
            anim.play(ids[i], "Farm_Hold", 0, true); anim.speed(ids[i], 1)
        end
        timer.sleep(1.0)
        for _, i in ipairs({ 1, 3 }) do
            solo(i)
            local x = px_(i)
            lookFrom(x + 2.2, cy + 1.6, bz - 2.2, x, cy + 0.9, bz)
            timer.sleep(0.6); shot(string.format("205-kosa-klid-%d", i))
            lookFrom(x + 3.2, cy + 1.2, bz, x, cy + 0.9, bz)
            timer.sleep(0.6); shot(string.format("206-kosa-z-boku-%d", i))
        end
        -- detail ruky na násadě (kamera těsně u kosti ruky, ze tří stran)
        local function handShots(i, bone, tag)
            local h = entity.bone_position(ids[i], bone)
            if not h then return end
            for a, v in ipairs({ { 0.45, 0.10, 0.0 }, { 0.0, 0.15, -0.45 }, { -0.30, 0.10, -0.35 }, { 0.35, 0.40, 0.50 } }) do
                lookFrom(h.x + v[1], h.y + v[2], h.z + v[3], h.x, h.y - 0.03, h.z)
                timer.sleep(0.3); shot(string.format("%s-%d", tag, a))
            end
        end
        for _, i in ipairs({ 1, 2, 3, 4 }) do solo(i); handShots(i, "hand_r", string.format("205-ruka-drzi-%d", i)) end
        local mow = "Farm_Mow"
        for i = 1, 4 do G.HoldTool(held[i], ids[i], "scythe", "work", models[i]); anim.play(ids[i], mow, 0, true); anim.speed(ids[i], 0) end
        local sl = anim.length(ids[1], mow) or 1.0
        solo(1)
        for k = 0, 3 do
            anim.seek(ids[1], sl * k / 4)
            lookFrom(px_(1) + 2.4, cy + 1.7, bz - 2.4, px_(1), cy + 0.8, bz)
            timer.sleep(0.4); shot(string.format("207-seceni-%d", k))
        end
        for _, i in ipairs({ 1, 3 }) do
            solo(i); anim.seek(ids[i], 0)
            timer.sleep(0.2)
            handShots(i, "hand_r", string.format("207-seceni-prava-%d", i))
            handShots(i, "hand_l", string.format("207-seceni-leva-%d", i))
        end
        for j = 1, 4 do entity.set_visible(ids[j], false); if held[j] then entity.set_visible(held[j], false) end end
        barrowShots(px, pz)
        -- pořadí dialogů po založení postavy: nejdřív průvodce, dopis až po jeho zavření
        guide.welcome = true; story.popup, story.queue = "notar", { "deda" }
        timer.sleep(0.5); shot("208-pruvodce-prvni")
        guide.Close(); timer.sleep(0.5); shot("209-dopis-po-pruvodci")
        game.log("SELFTEST dialogy po sobě: " .. tostring(story.popup == "notar" and not guide.welcome))
        story.popup, story.queue = nil, nil
        game.log("SELFTEST postavy: true")
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- aktualizace: uložení z LEF 0.7.0 (tests/saves/lef_0.7.0.json) se musí načíst bez mazání světa (VOXARIO_SELFTEST_ONLY=upgrade)
    if only == "upgrade" then
        local raw = settings.get("lef.save.upgrade")
        game.log("SELFTEST staré uložení nalezeno: " .. tostring(raw ~= nil))
        local char = { id = "upgrade", name = "Petr Starý", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(2.0)
        game.log("SELFTEST starý den a peníze: " .. tostring(G.day == 7 and math.abs(G.money - 4321.5) < 0.01) .. " (den " .. tostring(G.day) .. ", " .. tostring(G.money) .. ")")
        game.log("SELFTEST starý inventář: " .. tostring(inventory.Count("milk") == 12 and inventory.Count("egg") == 9))
        game.log("SELFTEST oznámení o aktualizaci: " .. tostring(G.upgraded == true))
        game.log("SELFTEST nové části ve výchozím stavu: " .. tostring(straw.stack > 0 and soil.START ~= nil and not build.Built("dairy") and not build.Built("orchard")))
        local fh = world.buildings.farmhouse
        do
            local x, z = world.ToWorld("farmhouse", -3, 19)
            local tx, tz = world.ToWorld("farmhouse", -1, 0)
            lookFrom(x, fh.y + 3.2, z, tx, fh.y + 3.0, tz)
        end
        timer.sleep(1.0); shot("191-aktualizace")
        -- běžný chod po aktualizaci: nový den, stánek, uložení a znovunačtení ve novém formátu
        local okDay = pcall(newDay)
        game.log("SELFTEST nový den po aktualizaci: " .. tostring(okDay))
        G.Save()
        G.ToMenu()
        timer.sleep(1.0)
        G.upgraded = nil
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.0)
        local nd = settings.get("lef.save.upgrade")
        game.log("SELFTEST nový formát uložen: " .. tostring(type(nd) == "table" and nd.orchard ~= nil and nd.dairy ~= nil and nd.straw ~= nil))
        game.log("SELFTEST po znovunačtení bez oznámení: " .. tostring(G.upgraded ~= true and inventory.Count("milk") == 12))
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 17: ovocný sad a moštárna (VOXARIO_SELFTEST_ONLY=orchard)
    if only == "orchard" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 10.0 })
        _G.world.weather({ rain = 0, clouds = 0.3, snow_cover = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        G.noHud = true
        local fh = world.buildings.farmhouse
        local ox, oz, oyaw
        for r = 30, 145, 5 do
            for a = 0, 350, 10 do
                local x, z = fh.x + math.sin(math.rad(a)) * r, fh.z + math.cos(math.rad(a)) * r
                if not ox and build.CheckPlace("orchard", x, z, (a + 180) % 360) then ox, oz, oyaw = x, z, (a + 180) % 360 end
            end
            if ox then break end
        end
        build.BuyPlan("orchard")
        local placed = ox and build.Place("orchard", ox, oz, oyaw)
        local site = build.sites[#build.sites]
        if placed then for _ = 1, 3 do build.HireCrew(site); newDay(1) end end
        _G.world.environment({ time_of_day = 10.0 })
        timer.sleep(0.5)
        game.log(string.format("SELFTEST sad postaven: %s (fáze %d, %.0f %.0f, stromů %d)", tostring(placed and orchard.HasOrchard() and
            #orchard.trees == #orchard.TREES), site and site.stage or 0, ox or 0, oz or 0, #orchard.trees))
        local gy = world.Height(ox or 0, oz or 0)
        local function overview(name)
            local cx, cz = orchard.ToWorld(site, -4, 26)
            local tx, tz = orchard.ToWorld(site, 0, -2)
            lookFrom(cx, gy + 9, cz, tx, gy + 1.5, tz)
            timer.sleep(1.8); shot(name)
        end
        overview("181-sad")
        -- zrání: najít dny v srpnu a v listopadu
        local jul, nov, dec
        for d = 1, 2000 do
            local m = (seasons.Date(d))
            if m == 7 and not jul then jul = d end
            if m == 11 and jul and not nov then nov = d end
            if m == 12 and nov and not dec then dec = d end
        end
        for d = jul, nov - 1 do orchard.NewDay(d) end      -- červenec až říjen (říjen je u švestek měsíc odkladu)
        local capA, capP = orchard.Capacity("apple"), orchard.Capacity("plum")
        local bees = build.Built("beehouse") and 1.1 or 1.0
        local KA, KP = orchard.KINDS.apple, orchard.KINDS.plum
        game.log(string.format("SELFTEST zrání: %s (jablka %.0f / %d kg, švestky %.0f / %d kg)", tostring(
            math.abs(orchard.fruit.apple - math.min(capA, KA.perMonth * 3 * 10 * bees)) < 0.01 and
            math.abs(orchard.fruit.plum - math.min(capP, KP.perMonth * 3 * 4 * bees)) < 0.01),
            orchard.fruit.apple, capA, orchard.fruit.plum, capP))
        timer.sleep(0.5)
        game.log(string.format("SELFTEST stromy s plody: %s (%d stromů)", tostring(orchard.ripeShown.apple and orchard.ripeShown.plum and
            #orchard.trees == #orchard.TREES), #orchard.trees))
        overview("182-sad-ovoce")
        do
            local t = orchard.TREES[3]
            local tx, tz = orchard.ToWorld(site, t[1], t[2])
            local cx, cz = orchard.ToWorld(site, t[1] - 2.2, t[2] + 3.6)
            lookFrom(cx, gy + 2.2, cz, tx, gy + 2.0, tz)
            timer.sleep(1.2); shot("183-jablon")
        end
        -- česání do beden
        needs.energy = 100
        local total = orchard.fruit.apple + orchard.fruit.plum
        local f0 = goals.stats.fruitKg or 0
        local got = orchard.Pick()
        game.log(string.format("SELFTEST česání: %s (%.0f kg, bedny %.0f + %.0f)", tostring(got > 0 and math.abs(got - total) < 0.01 and
            orchard.fruit.apple + orchard.fruit.plum < 0.01 and math.abs(orchard.crate.apple + orchard.crate.plum - got) < 0.01 and
            math.abs((goals.stats.fruitKg or 0) - f0 - got) < 0.01), got, orchard.crate.apple, orchard.crate.plum))
        -- lis a kotel
        local now = G.AbsHours()
        local a0, p0 = orchard.crate.apple, orchard.crate.plum
        local okJ = orchard.Start("juice", now)
        local okM = orchard.Start("jam", now)
        game.log(string.format("SELFTEST lis a kotel: %s (mošt %s l, povidla %s ks, bedny %.0f / %.0f kg)", tostring(okJ and okM and
            orchard.vats.juice.n == 100 and orchard.vats.jam.n == 40 and math.abs(a0 - orchard.crate.apple - 160) < 0.01 and
            math.abs(p0 - orchard.crate.plum - 100) < 0.01), tostring(orchard.vats.juice and orchard.vats.juice.n),
            tostring(orchard.vats.jam and orchard.vats.jam.n), orchard.crate.apple, orchard.crate.plum))
        G.noHud = false
        orchard.open = true
        timer.sleep(0.8); shot("184-mostarna-okno")
        orchard.open = false
        G.noHud = true
        local early = orchard.Collect(now + 3)          -- mošt hotový, povidla ještě ne
        local j0 = inventory.Count("jam")
        local late = orchard.Collect(now + 7)
        local leftJ = orchard.vats.juice and orchard.vats.juice.n or 0
        local leftM = orchard.vats.jam and orchard.vats.jam.n or 0
        game.log(string.format("SELFTEST vyzvednutí: %s (mošt %.0f l + %.0f v lisu, povidla %d + %d v kotli)", tostring(early > 0 and
            j0 == 0 and late > 0 and inventory.Count("juice") + leftJ == 100 and inventory.Count("jam") + leftM == 40 and
            (goals.stats.juiceL or 0) == inventory.Count("juice")), inventory.Count("juice"), leftJ, inventory.Count("jam"), leftM))
        -- ovoce na stánek a výkup
        local ap = orchard.TakeFruit("apple", 4)
        local pl = orchard.TakeFruit("plum", 10)
        local m0, rest = G.money, orchard.crate.apple
        local pay = orchard.SellFruit("apple")
        game.log(string.format("SELFTEST ovoce do inventáře a výkup: %s (jablek %d ks, švestek %d kg, výkup %.2f)", tostring(ap == 20 and
            inventory.Count("apple") >= 20 and pl == 10 and orchard.crate.apple == 0 and math.abs(G.money - m0 - rest * orchard.KINDS.apple.sell) < 0.01),
            ap, pl, pay))
        -- přezrálé ovoce opadá
        orchard.fruit.apple = 50
        orchard.NewDay(nov)
        local graceOk = orchard.fruit.apple == 50
        orchard.NewDay(dec)
        game.log(string.format("SELFTEST konec sezóny: %s (jablka %.0f)", tostring(graceOk and orchard.fruit.apple == 0), orchard.fruit.apple))
        -- stánek s ovocem a moštem
        for _, g in ipairs({ "apple", "plum", "juice", "jam" }) do dairy.Put(g) end
        game.log(string.format("SELFTEST ovoce na pultu: %s (jablka %s, mošt %s, povidla %s)", tostring((dairy.stall.apple or 0) >= 20 and
            (dairy.stall.juice or 0) > 0 and (dairy.stall.jam or 0) > 0 and (dairy.stall.plum or 0) == 10), tostring(dairy.stall.apple),
            tostring(dairy.stall.juice), tostring(dairy.stall.jam)))
        do
            local S = dairy.STALL
            local sy = world.Height(S.x, S.z)
            lookFrom(S.x - 1.7, sy + 1.6, S.z + 0.4, S.x, sy + 0.9, S.z - 0.1)
            timer.sleep(1.2); shot("185-stanek-ovoce")
        end
        -- výzvy
        local t1 = orchard.TREES[1]
        local tx1, tz1 = orchard.ToWorld(site, t1[1] + 1.5, t1[2])
        local sx1, sz1 = orchard.ToWorld(site, orchard.SHED_DOOR[1], orchard.SHED_DOOR[2])
        local ip1 = orchard.Interaction(tx1, tz1, false, G.AbsHours())
        local ip2 = orchard.Interaction(sx1, sz1, false, G.AbsHours())
        game.log(string.format("SELFTEST výzvy v sadu: %s (%s | %s)", tostring(ip1 ~= nil and ip1:find("sad") ~= nil and ip2 ~= nil and
            ip2:find("Moštárna") ~= nil), tostring(ip1), tostring(ip2)))
        -- uložení a načtení
        orchard.fruit.plum = 33
        orchard.crate.apple = 48
        local okS = orchard.Start("juice", G.AbsHours())
        local st = { a = orchard.crate.apple, p = orchard.crate.plum, fp = orchard.fruit.plum, j = orchard.vats.juice and orchard.vats.juice.n,
                     picked = orchard.picked }
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        game.log(string.format("SELFTEST sad po načtení: %s (bedny %.1f / %.1f, na stromech %.0f, lis %s, stromů %d)", tostring(
            math.abs(orchard.crate.apple - st.a) < 0.01 and math.abs(orchard.crate.plum - st.p) < 0.01 and orchard.fruit.plum == st.fp and
            okS and st.j == 30 and (orchard.vats.juice and orchard.vats.juice.n) == st.j and math.abs(orchard.picked - st.picked) < 0.01 and
            #orchard.trees == #orchard.TREES), orchard.crate.apple, orchard.crate.plum, orchard.fruit.plum,
            tostring(orchard.vats.juice and orchard.vats.juice.n), #orchard.trees))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 16: mléčnice a farmářský stánek (VOXARIO_SELFTEST_ONLY=dairy)
    if only == "dairy" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 10.0 })
        _G.world.weather({ rain = 0, clouds = 0.3, snow_cover = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        G.noHud = true
        -- stavba mléčnice (plán + stavební firma)
        local fh = world.buildings.farmhouse
        local dx, dz, dyaw
        for r = 24, 140, 6 do
            for a = 0, 345, 15 do
                local x, z = fh.x + math.sin(math.rad(a)) * r, fh.z + math.cos(math.rad(a)) * r
                if not dx and build.CheckPlace("dairy", x, z, (a + 180) % 360) then dx, dz, dyaw = x, z, (a + 180) % 360 end
            end
            if dx then break end
        end
        build.BuyPlan("dairy")
        local placed = dx and build.Place("dairy", dx, dz, dyaw)
        local site = build.sites[#build.sites]
        if placed then for _ = 1, 3 do build.HireCrew(site); newDay(1) end end
        _G.world.environment({ time_of_day = 10.0 })
        game.log(string.format("SELFTEST mléčnice postavena: %s (fáze %d, %.0f %.0f)", tostring(placed and build.Built("dairy") and
            dairy.HasDairy()), site and site.stage or 0, dx or 0, dz or 0))
        local fx, fz = build.ToWorld(site, 6, 13)
        local cx, cz = build.ToWorld(site, 0, 0)
        local gy = world.Height(cx, cz)
        lookFrom(fx, gy + 4.5, fz, cx, gy + 1.6, cz)
        timer.sleep(1.8); shot("171-mlecnice")
        local ix, iz = build.ToWorld(site, 1.6, 2.2)
        local tx, tz = build.ToWorld(site, -2.0, -2.4)
        lookFrom(ix, gy + 1.75, iz, tx, gy + 0.9, tz)
        timer.sleep(1.2); shot("172-mlecnice-uvnitr")
        -- várky: sýr, tvaroh, kozí sýr
        inventory.Add("milk", 80); inventory.Add("goat_milk", 20)
        local now = G.AbsHours()
        local okC = dairy.Start("cheese", now)
        local okQ = dairy.Start("curd", now)
        local okG = dairy.Start("goat_cheese", now)
        game.log(string.format("SELFTEST várky: %s (mléko zbylo %.0f l, kozí %.0f l, kádě %s/%s/%s)", tostring(okC and okQ and okG and
            inventory.Count("milk") < 0.01 and math.abs(inventory.Count("goat_milk") - 6) < 0.01 and dairy.vats[1].kg == 6 and
            dairy.vats[2].kg == 4 and dairy.vats[3].kg == 2), inventory.Count("milk"), inventory.Count("goat_milk"),
            tostring(dairy.vats[1] and dairy.vats[1].id), tostring(dairy.vats[2] and dairy.vats[2].id), tostring(dairy.vats[3] and dairy.vats[3].id)))
        G.noHud = false
        dairy.open, dairy.tab = true, "dairy"
        timer.sleep(0.8); shot("173-mlecnice-okno")
        dairy.open = false
        local early = dairy.Collect(now + 10)       -- tvaroh hotový, sýry ještě zrají
        local g0 = goals.stats.dairyKg or 0
        local late = dairy.Collect(now + 49)
        game.log(string.format("SELFTEST zrání a vyzvednutí: %s (po 10 h %.1f kg, po 49 h %.1f kg; sýr %.1f, tvaroh %.1f, kozí %.1f)",
            tostring(early == 4 and late == 8 and inventory.Count("cheese") == 6 and inventory.Count("curd") == 4 and
            inventory.Count("goat_cheese") == 2 and dairy.made == 12 and (goals.stats.dairyKg or 0) - g0 == 8 and dairy.FreeVat() == 1),
            early, late, inventory.Count("cheese"), inventory.Count("curd"), inventory.Count("goat_cheese")))
        -- stánek: vyložit zboží
        inventory.Add("egg", 30); inventory.Add("milk", 20); inventory.Add("butter", 3)
        for _, g in ipairs(dairy.STALL_GOODS) do dairy.Put(g) end
        game.log(string.format("SELFTEST vyloženo na pult: %s (vejce %d, sýr %.1f, modelů %d)", tostring(dairy.stall.egg == 30 and
            dairy.stall.cheese == 6 and dairy.stall.milk == 20 and inventory.Count("egg") == 0 and #dairy.ids == 6),
            dairy.stall.egg or 0, dairy.stall.cheese or 0, #dairy.ids))
        G.noHud = true
        local S = dairy.STALL
        local sy = world.Height(S.x, S.z)
        lookFrom(S.x - 4.2, sy + 1.9, S.z + 2.6, S.x, sy + 1.0, S.z)
        timer.sleep(1.5); shot("174-stanek")
        lookFrom(S.x - 1.7, sy + 1.6, S.z + 0.4, S.x, sy + 0.9, S.z - 0.1)
        timer.sleep(1.0); shot("175-stanek-zbozi")
        G.noHud = false
        dairy.open, dairy.tab = true, "stall"
        timer.sleep(0.8); shot("176-stanek-okno")
        dairy.open = false
        -- prodej: hodnota ubytku zboží = tržba v pokladničce
        local function value()
            local v = 0
            for _, g in ipairs(dairy.STALL_GOODS) do v = v + (dairy.stall[g] or 0) * dairy.Price(g) end
            return v
        end
        local v0, c0, s0 = value(), dairy.cash, goals.stats.stallEur or 0
        local h0 = (G.day + 1) * 24 + 6
        dairy.lastHour = h0
        dairy.Update(h0 + 14, { rain = 0, season = "Léto" })          -- 7–19 h: 12 prodejních hodin
        local sold = dairy.cash - c0
        game.log(string.format("SELFTEST prodej ve stánku: %s (utrženo %.2f, ubylo zboží za %.2f, vejce %d)", tostring(sold > 1 and
            math.abs((v0 - value()) - sold) < 0.01 and math.abs((goals.stats.stallEur or 0) - s0 - sold) < 0.01 and dairy.today == 0),
            sold, v0 - value(), dairy.stall.egg or 0))
        local wet = dairy.DemandFactor(3, 0.8, "Zima")
        local we = dairy.DemandFactor(6, 0, "Léto")
        game.log(string.format("SELFTEST poptávka: %s (déšť v zimě %.2f, letní víkend %.2f)", tostring(wet < 0.5 and we > 2), wet, we))
        local m0 = G.money
        local cash = dairy.cash
        dairy.TakeCash()
        game.log(string.format("SELFTEST pokladnička: %s (%.2f)", tostring(math.abs(G.money - m0 - cash) < 0.01 and dairy.cash == 0), cash))
        local ip = dairy.Interaction(S.x - 1.5, S.z, false, G.AbsHours())
        local dxw, dzw = build.DoorPoint("dairy")
        local id2 = dairy.Interaction(dxw, dzw + 0.5, false, G.AbsHours())
        game.log(string.format("SELFTEST výzvy: %s (%s | %s)", tostring(ip ~= nil and ip:find("stánek") ~= nil and id2 ~= nil and
            id2:find("Mléčnice") ~= nil), tostring(ip), tostring(id2)))
        -- uložení a načtení (večer, stánek je zavřený)
        _G.world.environment({ time_of_day = 20.5 })
        timer.sleep(0.4)
        inventory.Add("milk", 40)
        dairy.Start("butter", G.AbsHours())
        dairy.cash = 12.5
        local st = { vat = dairy.vats[1] and dairy.vats[1].kg, ready = dairy.vats[1] and dairy.vats[1].ready, egg = dairy.stall.egg,
                     cheese = dairy.stall.cheese, sold = dairy.sold, made = dairy.made }
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local v1 = dairy.vats[1]
        game.log(string.format("SELFTEST mléčnice po načtení: %s (káď %s %.1f kg, vejce %s, pokladnička %.2f, modelů %d)", tostring(v1 ~= nil and
            v1.id == "butter" and v1.kg == st.vat and math.abs(v1.ready - st.ready) < 0.01 and (dairy.stall.egg or 0) == (st.egg or 0) and
            math.abs((dairy.stall.cheese or 0) - (st.cheese or 0)) < 0.001 and dairy.cash == 12.5 and math.abs(dairy.sold - st.sold) < 0.01 and
            dairy.made == st.made and dairy.HasDairy() and dairy.stallId ~= nil),
            tostring(v1 and v1.id), v1 and v1.kg or 0, tostring(dairy.stall.egg), dairy.cash, #dairy.ids))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 15: sláma a balíky – řádky po žních, lis, vlek, stoh, podestýlka (VOXARIO_SELFTEST_ONLY=straw)
    if only == "straw" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 15.5 })
        _G.world.weather({ rain = 0, clouds = 0.2, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        local function put(v, x, z, yaw) v.x, v.z, v.yaw, v.v, v.sink = x, z, yaw, 0, 0; vehicles.Place(v) end
        -- zralá pšenice na celé startovní parcele -> sklizeň -> řádky slámy
        local p = crops.StartParcel()
        local r = p.rect
        p.cells = string.rep("2", #p.cells); p.crop = "wheat"; p.growth = crops.CROPS.wheat.need
        for zz = r[2] + 1.5, r[4] - 1, 2.5 do crops.Work("harvest", (r[1] + r[3]) / 2, zz, 0, 1, r[3] - r[1] + 1, { day = G.day }) end
        local n = crops.Counts(p)
        game.log(string.format("SELFTEST řádky slámy: %s (%d buněk se slámou z %d, plodina %s)", tostring(n["4"] == #p.cells and p.crop == nil),
            n["4"], #p.cells, tostring(p.strawKind)))
        crops.Update(1.0); timer.sleep(1.0)
        local lane = r[2] + 15
        look("161-radky-slamy", r[1] + 30, 2.2, lane - 12, r[1] + 55, 0.2, lane + 6, 1.5)
        -- lis za traktorem
        dealer.Buy("tractor"); dealer.Buy("baler"); dealer.Buy("trailer")
        local tr, bl, tl
        for _, v in ipairs(vehicles.list) do
            if v.kind == "tractor" then tr = v elseif v.kind == "baler" then bl = v elseif v.kind == "trailer" then tl = v end
        end
        put(tr, r[1] + 6 + bl.k.drawbar + tr.k.rear, lane, 90); put(bl, r[1] + 6, lane, 90)
        tr.hitch, bl.towedBy, tr.implement = bl, tr, bl
        bl.lowered, bl.straw = true, 200
        local c0, made0, g0 = crops.Counts(p)["3"], straw.made, goals.stats.bales or 0
        vehicles.Enter(tr)
        vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
        timer.sleep(9)
        lookFrom(bl.x - 9, bl.y + 3.2, bl.z - 9, bl.x + 1, bl.y + 1.0, bl.z); timer.sleep(0.4); shot("162-lisovani")
        timer.sleep(9)
        vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
        timer.sleep(0.6)
        vehicles.autopilot = nil
        vehicles.Exit(true)
        local baled = crops.Counts(p)["3"] - c0
        game.log(string.format("SELFTEST lisování: %s (sebráno %d buněk, balíků %d, na poli %d, v komoře %.0f kg, kronika %d)",
            tostring(baled > 0 and straw.made > made0 and #straw.bales == straw.made and (goals.stats.bales or 0) - g0 == straw.made - made0),
            baled, straw.made - made0, #straw.bales, bl.straw or 0, (goals.stats.bales or 0) - g0))
        crops.Update(1.0)
        local b1 = straw.bales[1]
        if b1 then look("163-balik-na-poli", b1.x + 7, 2.0, b1.z - 6, b1.x, 0.6, b1.z, 1.5) end
        -- vlek: naložit balíky
        for k = 1, 4 do straw.Drop((b1 and b1.x or r[1] + 30) - k * 3, (b1 and b1.z or lane) + 3, 90 + k * 7) end
        tr.hitch, bl.towedBy, tr.implement, bl.lowered = nil, nil, nil, false
        local bx, bz = b1 and b1.x or r[1] + 30, (b1 and b1.z or lane) - 4
        put(tl, bx, bz, 90); put(tr, bx + tl.k.drawbar + tr.k.rear, bz, 90)
        tr.hitch, tl.towedBy = tl, tr
        local onField = #straw.bales
        local msg = straw.LoadTrailer(tl); vehicles.UpdateLoad(tl); vehicles.Place(tl)
        game.log(string.format("SELFTEST nakládka balíků: %s (%s; na poli zbylo %d)", tostring((tl.bales or 0) == math.min(straw.TRAILER_MAX, onField) and
            #straw.bales == onField - tl.bales and #(tl.baleIds or {}) == tl.bales), tostring(msg), #straw.bales))
        timer.sleep(0.5)
        look("164-vlek-balíky", tl.x - 6, 3.0, tl.z - 8, tl.x, 1.4, tl.z, 1.5)
        -- ke stohu a složit
        local S = straw.STACK
        put(tl, S.x + 8, S.z - 6, 90); put(tr, S.x + 8 + tl.k.drawbar + tr.k.rear, S.z - 6, 90)
        local st0, nb = straw.stack, tl.bales
        local um = straw.UnloadTrailer(tl); vehicles.UpdateLoad(tl); vehicles.Place(tl)
        game.log(string.format("SELFTEST stoh: %s (%s)", tostring(straw.NearStack(tl) and straw.stack == st0 + nb * straw.BALE_KG and
            tl.bales == 0 and #(tl.baleIds or {}) == 0 and #straw.stackIds == math.min(straw.STACK_MAX, math.floor(straw.stack / straw.BALE_KG))),
            tostring(um)))
        straw.stack = 18 * straw.BALE_KG; straw.UpdateStack()
        look("165-stoh", S.x + 12, 3.0, S.z - 10, S.x, 1.2, S.z, 2.0)
        -- podestýlka: víc hnoje
        local cnt = animalCounts()
        local need, want = 0, 0
        for kind, k in pairs(cnt) do need = need + (straw.BEDDING[kind] or 0) * k; want = want + (soil.PER_DAY[kind] or 0) * k end
        local s0, m0 = straw.stack, soil.manure
        newDay(1)
        game.log(string.format("SELFTEST podestýlka: %s (sláma -%.1f kg, hnůj +%.1f kg, bez podestýlky by bylo %.1f)",
            tostring(need > 0 and math.abs(s0 - straw.stack - need) < 0.01 and math.abs(soil.manure - m0 - want * 1.3) < 0.01),
            s0 - straw.stack, soil.manure - m0, want))
        -- prodej sousedovi
        local mb, sb = G.money, straw.stack
        local okSell = straw.Sell()
        local kgSold = sb - straw.stack
        game.log(string.format("SELFTEST prodej slámy: %s (%.0f kg za %.2f)", tostring(okSell and kgSold == straw.SELL_N * straw.BALE_KG and
            math.abs(G.money - mb - kgSold * straw.SELL_PRICE) < 0.01), kgSold, G.money - mb))
        local ip = straw.Interaction(S.x + 3, S.z, false)
        game.log("SELFTEST stoh pěšky: " .. tostring(ip ~= nil and ip:find("Stoh slámy", 1, true) ~= nil))
        -- uložení a načtení (balíky na poli, stoh, vlek s balíky)
        straw.LoadTrailer(tl)
        tl.bales = 3; vehicles.Place(tl)
        local st = { field = #straw.bales, stack = straw.stack, made = straw.made, tb = tl.bales, cells = p.cells }
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local tl2
        for _, v in ipairs(vehicles.list) do if v.kind == "trailer" then tl2 = v end end
        game.log(string.format("SELFTEST sláma po načtení: %s (pole %d, stoh %.0f, vlek %s)", tostring(#straw.bales == st.field and
            math.abs(straw.stack - st.stack) < 0.01 and straw.made == st.made and tl2 ~= nil and tl2.bales == st.tb and #(tl2.baleIds or {}) == st.tb and
            crops.StartParcel().cells == st.cells), #straw.bales, straw.stack, tostring(tl2 and tl2.bales)))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 14: půda a hnojení – hnojiště, rozmetadlo, úrodnost, střídání plodin (VOXARIO_SELFTEST_ONLY=soil)
    if only == "soil" then
        settings.set("lef.save.selftest", nil)
        local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 10.5 })
        _G.world.weather({ rain = 0, clouds = 0.25, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local H = soil.HEAP
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        game.log(string.format("SELFTEST hnojiště: %s (%.0f kg, hromada %s, výška terénu %.2f až %.2f)",
            tostring(soil.manure == soil.START and soil.ents.pad ~= nil and soil.ents.pile ~= nil), soil.manure,
            tostring(soil.ents.pile ~= nil), world.Height(H.x - 7, H.z - 4), world.Height(H.x + 7, H.z + 4)))
        -- denní přírůstek od zvířat
        local want = 0
        for kind, n in pairs(animalCounts()) do want = want + (soil.PER_DAY[kind] or 0) * n end
        local m0 = soil.manure
        straw.stack = 0      -- bez podestýlky (násobek 1)
        newDay(1)
        game.log(string.format("SELFTEST hnůj od zvířat: %s (+%.1f kg, čekáno %.1f)", tostring(want > 0 and math.abs(soil.manure - m0 - want) < 0.01),
            soil.manure - m0, want))
        soil.manure = 26000; soil.UpdatePile()
        look("151-hnojiste", H.x + 16, 5.0, H.z + 13, H.x, 0.8, H.z, 2.0)
        -- rozmetadlo za traktorem u hnojiště
        dealer.Buy("tractor"); dealer.Buy("spreader")
        local tr, sp
        for _, v in ipairs(vehicles.list) do if v.kind == "tractor" then tr = v elseif v.kind == "spreader" then sp = v end end
        local function put(v, x, z, yaw) v.x, v.z, v.yaw, v.v, v.sink = x, z, yaw, 0, 0; vehicles.Place(v) end
        local fx, fz = soil.Front(9.5)
        put(sp, fx, fz, 90); put(tr, fx + sp.k.drawbar + tr.k.rear, fz, 90)
        tr.hitch, sp.towedBy, tr.implement = sp, tr, sp
        local loadMsg = soil.Load(sp); vehicles.UpdateLoad(sp)
        game.log(string.format("SELFTEST nakládka hnoje: %s (%s)", tostring(soil.Near(sp) and sp.manure == sp.k.manureCap and
            soil.manure == 26000 - sp.k.manureCap), loadMsg))
        look("152-rozmetadlo-nalozene", fx + 2, 2.6, fz + 9, fx - 1, 1.2, fz, 2.0)
        -- rozmetání na vlastní parcele
        local p = crops.StartParcel()
        local r = p.rect
        local lane = r[2] + 14
        put(tr, r[1] + 6 + sp.k.drawbar + tr.k.rear, lane, 90); put(sp, r[1] + 6, lane, 90)
        sp.lowered = true
        local g0 = goals.stats.manureKg or 0
        vehicles.Enter(tr)
        vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
        timer.sleep(8)
        lookFrom(sp.x - 12, sp.y + 4.0, sp.z + 11, sp.x + 2, sp.y + 1.0, sp.z); timer.sleep(0.4); shot("153-rozmetani")
        timer.sleep(6)
        vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
        timer.sleep(0.6)
        vehicles.autopilot = nil
        vehicles.Exit(true)
        local nf = crops.FertCount(p)
        game.log(string.format("SELFTEST rozmetání: %s (pohnojeno %d buněk, v korbě %.0f kg, kronika %.0f kg, rychlost max %.1f km/h)",
            tostring(nf > 0 and math.abs(sp.k.manureCap - sp.manure - nf * crops.MANURE_CELL) < 0.5 and
                math.abs((goals.stats.manureKg or 0) - g0 - nf * crops.MANURE_CELL) < 0.5), nf, sp.manure, (goals.stats.manureKg or 0) - g0,
            sp.k.workSpeed * 3.6))
        crops.Update(1.0)
        timer.sleep(0.8)
        look("154-pohnojene-pole", tr.x - 6, 6.0, lane - 22, tr.x - 30, 0.2, lane, 1.5)
        -- výnos podle úrodnosti, hnoje a předplodiny
        local fi, ni
        for i = 1, #p.fert do
            if p.fert:sub(i, i) == "1" then fi = fi or i else ni = ni or i end
        end
        p.soil, p.prev = 0.75, nil
        local base = 0.6 + 0.5 * 0.75
        local okF = math.abs(crops.CellFactor(p, fi, "barley") - base * 1.2) < 1e-6 and math.abs(crops.CellFactor(p, ni, "barley") - base) < 1e-6
        p.prev = "barley"
        local okSame = math.abs(crops.CellFactor(p, ni, "barley") - base * 0.85) < 1e-6
        local okRot = math.abs(crops.CellFactor(p, ni, "wheat") - base * 1.08) < 1e-6
        game.log(string.format("SELFTEST výnos podle půdy: %s (hnůj %s, stejná plodina %s, střídání %s)", tostring(okF and okSame and okRot),
            tostring(okF), tostring(okSame), tostring(okRot)))
        -- úrodnost po sklizni: celá parcela pohnojená, pak bez hnoje
        local saveFert = p.fert
        p.soil, p.prev, p.fert = 0.75, nil, string.rep("1", #p.cells)
        crops.Settle(p, "wheat")
        local s1 = p.soil
        crops.Settle(p, "wheat")
        local s2 = p.soil
        game.log(string.format("SELFTEST úrodnost po sklizni: %s (s hnojem %.2f, bez hnoje %.2f, hnůj spotřebován %s)",
            tostring(math.abs(s1 - 0.91) < 1e-6 and math.abs(s2 - 0.77) < 1e-6 and crops.FertCount(p) == 0), s1, s2,
            tostring(crops.FertCount(p) == 0)))
        p.soil, p.prev, p.fert = 0.62, "wheat", saveFert
        crops.Update(1.0)
        bank.open, bank.selTab = true, "land"
        timer.sleep(1.0); shot("155-banka-puda")
        bank.open = false
        -- dovoz hnoje od souseda
        soil.manure = 0; soil.UpdatePile()
        local mb = G.money
        local okBuy = soil.Buy()
        game.log(string.format("SELFTEST dovoz hnoje: %s (%.0f kg za %.2f)", tostring(okBuy and soil.manure == soil.BUY_KG and
            math.abs(mb - G.money - soil.BUY_PRICE) < 0.01), soil.manure, mb - G.money))
        local px, pz = soil.Front(3.0)
        local ip = soil.Interaction(px, pz, false)
        game.log("SELFTEST hnojiště pěšky: " .. tostring(ip ~= nil and ip:find("Hnojiště", 1, true) ~= nil))
        -- uložení a načtení
        local st = { manure = soil.manure, fert = p.fert, soil = p.soil, prev = p.prev, sp = sp.manure }
        G.Save()
        G.ToMenu()
        timer.sleep(1.5)
        G.StartGame(char)
        G.noLook, G.freeCam = true, true
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(1.5)
        local q = crops.StartParcel()
        local sp2
        for _, v in ipairs(vehicles.list) do if v.kind == "spreader" then sp2 = v end end
        game.log(string.format("SELFTEST půda po načtení: %s", tostring(soil.manure == st.manure and q.fert == st.fert and
            math.abs(q.soil - st.soil) < 1e-6 and q.prev == st.prev and sp2 ~= nil and math.abs((sp2.manure or 0) - st.sp) < 0.5)))
        settings.set("lef.save.selftest", nil)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 10: železnice, silo, vývoz do Evropy (VOXARIO_SELFTEST_ONLY=rail)
    if only == "rail" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 200000
        _G.world.environment({ time_of_day = 8.55 })
        _G.world.weather({ rain = 0, clouds = 0.25, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local R = world.Layout.rail
        game.log(string.format("SELFTEST trať: most x=%s, výška u nádraží %.1f m, segmentů %d", tostring(rail.bridgeX and math.floor(rail.bridgeX)),
            rail.TrackY(880), #rail.segs))
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        player.Teleport(880, 417.5, 0)
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(2.0)
        local tp = rail.Interaction(8.55)
        game.log("SELFTEST nádraží: " .. tostring(tp))
        look("103-nadrazi-vlak", 850, 3.0, 402, 890, 2.5, 436, 2.5)
        local pos = entity.get_position(rail.trains.pass.ids[1]) or {}
        game.log(string.format("SELFTEST osobní vlak: x %.0f (stojí %s)", pos.x or pos[1] or 0, tostring(rail.passState)))
        look("104-nastupiste", 910, 1.8, 432, 860, 1.8, 432, 1.5)
        _G.world.environment({ time_of_day = 9.3 })
        timer.sleep(1.5)
        look("105-silo-vlak", 960, 6, 500, 1010, 8, 455, 2.5)
        local fp = entity.get_position(rail.trains.freight.ids[1]) or {}
        game.log(string.format("SELFTEST nákladní vlak: x %.0f z %.1f, u sila %s", fp.x or fp[1] or 0, fp.z or fp[3] or 0, tostring(rail.freightAtSilo)))
        if rail.bridgeX then look("106-most", rail.bridgeX - 40, 5, R.z - 45, rail.bridgeX, 2, R.z, 2.0) end
        -- příjem obilí z vleku u koše
        dealer.Buy("tractor"); dealer.Buy("trailer")
        local tr, tl
        for _, v in ipairs(vehicles.list) do if v.kind == "tractor" then tr = v elseif v.kind == "trailer" then tl = v end end
        local ix, iz = rail.IntakePoint()
        local function put(v, x, z, yaw) v.x, v.z, v.yaw, v.v, v.sink = x, z, yaw, 0, 0; vehicles.Place(v) end
        put(tr, ix + 6, iz, 270); put(tl, ix + 6 + tr.k.rear + tl.k.drawbar, iz, 270)
        tr.hitch, tl.towedBy = tl, tr
        tl.grain, tl.grainKind = 1400, "wheat"; vehicles.UpdateLoad(tl)
        vehicles.Enter(tr)
        timer.sleep(0.5)
        game.log("SELFTEST silo příjem: " .. tostring(rail.Unload(tr, function(src) vehicles.UpdateLoad(src) end)))
        local cx, cz = world.ToWorld("silo", 2, 19.5)
        look("107-silo-koš", cx, 4.5, cz, ix, 1.0, iz, 1.5)
        vehicles.Exit(true)
        -- výkup a vývoz
        rail.silo.wheat = rail.silo.wheat + 30000
        rail.silo.rapeseed = 12000
        local m0 = G.money
        rail.SellLocal("rapeseed", 12000, G.day)
        game.log(string.format("SELFTEST silo výkup řepky: %.2f", G.money - m0))
        local m1 = G.money
        local ok = rail.Ship("hamburg", "wheat", 10000, G.day)
        local sh = rail.shipments[1]
        game.log(string.format("SELFTEST vývoz Hamburk: %s, doprava %.2f, platba %.2f, dorazí den %d", tostring(ok), m1 - G.money,
            sh and sh.pay or 0, sh and sh.arrive or 0))
        local offers = europe.Offers(G.day, rail.home, crops.Month(G.day))
        local o = offers[1]
        rail.accepted[o.key] = { city = o.city, crop = o.crop, kg = o.kg, price = o.price, due = o.due }
        rail.silo[o.crop] = (rail.silo[o.crop] or 0) + o.kg
        local ok2 = rail.Ship(o.city, o.crop, o.kg, G.day, o.price, o.key)
        game.log(string.format("SELFTEST zakázka: %s %.0f t %s za %d/t, odesláno %s", o.city, o.kg / 1000, o.crop, o.price, tostring(ok2)))
        local m2 = G.money
        for _ = 1, 10 do newDay(1) end
        game.log(string.format("SELFTEST doručení: připsáno %.2f, na cestě %d, zakázka splněna %s", G.money - m2, #rail.shipments,
            tostring(rail.done[o.key] == true)))
        -- uložení
        local ser = rail.Serialize()
        local w = rail.silo.wheat
        rail.Deserialize(ser)
        game.log("SELFTEST uložení sila: " .. tostring(rail.silo.wheat == w))
        _G.world.environment({ time_of_day = 10.5 })
        G.noHud = false
        rail.open = true; rail.sel = "hamburg"; timer.sleep(1.0); shot("108-silo-okno"); rail.open = false
        hud.mapOpen = true; timer.sleep(0.8); shot("109-mapa-trat"); hud.mapOpen = false
        _G.world.environment({ time_of_day = 21.0 })
        timer.sleep(1.0)
        look("110-nadrazi-vecer", 850, 3.0, 402, 890, 2.5, 436, 2.0)
        G.Save()
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 9: pole – orba, setí, růst, sklizeň kombajnem, přesyp na vlek, prodej, koupě parcely (VOXARIO_SELFTEST_ONLY=fields)
    if only == "fields" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 120000
        _G.world.environment({ time_of_day = 10.0 })
        _G.world.weather({ rain = 0, clouds = 0.2, snow = 0, wetness = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local p = crops.StartParcel()
        local r = p.rect
        local nOwned = 0
        for _, q in ipairs(crops.parcels) do if q.owned then nOwned = nOwned + 1 end end
        game.log(string.format("SELFTEST pole: %d parcel, vlastní %d, startovní %s %.2f ha (%d x %d buněk), měsíc %d",
            #crops.parcels, nOwned, p.id, p.ha, p.nx, p.nz, crops.Month(G.day)))
        local cx, cz = (r[1] + r[3]) / 2, (r[2] + r[4]) / 2
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        look("92-pole-krajina", cx - 40, 30, r[2] - 50, cx + 60, 0, cz + 60, 3.0)
        for _, k in ipairs({ "tractor", "plough", "seeder", "combine", "trailer" }) do dealer.Buy(k) end
        local tr, pl, se, cb, tl
        for _, v in ipairs(vehicles.list) do
            if v.kind == "tractor" then tr = v elseif v.kind == "plough" then pl = v elseif v.kind == "seeder" then se = v
            elseif v.kind == "combine" then cb = v elseif v.kind == "trailer" then tl = v end
        end
        local function put(v, x, z, yaw) v.x, v.z, v.yaw, v.v, v.sink = x, z, yaw, 0, 0; vehicles.Place(v) end
        local function drive(v, secs)
            vehicles.Enter(v)
            vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
            timer.sleep(secs)
            game.log(string.format("SELFTEST jízda %s: %.1f km/h", v.k.name, math.abs(v.v) * 3.6))
            vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
            timer.sleep(0.6)
            vehicles.autopilot = nil
            vehicles.Exit(true)
        end
        -- orba: pluh na traktoru, pruh přes parcelu
        local lane = r[2] + 12
        put(tr, r[1] + 6, lane, 90)
        tr.hitch, pl.towedBy, tr.implement = pl, tr, pl
        pl.lowered = true
        drive(tr, 14)
        local n = crops.Counts(p)
        game.log(string.format("SELFTEST orba: zoráno %d buněk, traktor ujel %.0f m", n["1"], tr.x - r[1] - 6))
        look("93-orba", tr.x + 10, 4, lane - 14, tr.x - 12, 0.5, lane, 2.5)
        -- setí: secí stroj místo pluhu
        vehicles.ToggleHitch(tr)
        put(pl, r[1] - 10, r[2] - 12, 0)
        tr.hitch, se.towedBy, tr.implement = se, tr, se
        se.lowered = true
        put(tr, r[1] + 6, lane, 90)
        crops.seedCrop = "barley"
        local m0 = G.money
        drive(tr, 14)
        n = crops.Counts(p)
        game.log(string.format("SELFTEST setí: oseto %d buněk (%s), osivo %.2f", n["2"], tostring(p.crop), m0 - G.money))
        look("94-seti", tr.x + 8, 3.5, lane + 12, tr.x - 14, 0.4, lane, 2.5)
        -- zbytek parcely zorat a osít „rychle“ (jako by jezdil celý den)
        local function sweep(work)
            for zz = r[2] + 1.5, r[4] - 1, 3 do crops.Work(work, (r[1] + r[3]) / 2, zz, 0, 1, r[3] - r[1] + 1, { crop = "barley", day = G.day }) end
        end
        sweep("plough"); sweep("sow")
        n = crops.Counts(p)
        game.log(string.format("SELFTEST parcela oseta: %d / %d buněk", n["2"], p.nx * p.nz))
        vehicles.ToggleHitch(tr)
        put(tr, r[1] - 8, r[2] - 6, 0); put(se, r[1] - 14, r[2] - 6, 0)
        -- růst po dnech (jarní ječmen: duben, květen, červen)
        local stages = {}
        for d = 1, 12 do
            newDay(1)
            stages[#stages + 1] = string.format("%d:%.1f", G.day, p.growth)
            if d == 2 or d == 5 then
                timer.sleep(1.0)
                look(d == 2 and "95-klicky" or "96-porost", cx - 20, 2.2, r[2] - 6, cx, 0.3, cz, 1.5)
            end
            if crops.Ripe(p) then break end
        end
        game.log(string.format("SELFTEST růst: %s, zralé %s (den %d, měsíc %d)", table.concat(stages, " "), tostring(crops.Ripe(p)),
            G.day, crops.Month(G.day)))
        _G.world.environment({ time_of_day = 11.0 })
        timer.sleep(1.5)
        look("97-zrale", cx - 30, 2.4, r[2] - 8, cx, 0.6, cz, 2.0)
        -- sklizeň kombajnem
        local hl = r[2] + 30
        put(cb, r[1] - 3, hl, 90)
        cb.lowered = true
        local f0 = cb.fuel
        vehicles.Enter(cb)
        vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
        timer.sleep(9.0)
        look("98-kombajn", cb.x + 16, 5, hl + 12, cb.x, 1.5, hl, 0.1)
        timer.sleep(7.0)
        vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
        timer.sleep(0.8)
        vehicles.autopilot = nil
        game.log(string.format("SELFTEST sklizeň: zásobník %.0f kg (%s), %.1f km/h, nafta %.1f l", cb.grain or 0, tostring(cb.grainKind),
            0, f0 - cb.fuel))
        look("99-strniste", cb.x - 30, 6, hl - 16, cb.x - 10, 0.5, hl, 2.0)
        -- přesyp na vlek
        put(tl, cb.x - 1, hl + 6, 90)
        local msg = vehicles.Unload(cb)
        game.log(string.format("SELFTEST přesyp: %s vlek %.0f kg, kombajn %.0f kg", tostring(msg), tl.grain or 0, cb.grain or 0))
        vehicles.Exit(true)
        look("100-vlek-obili", tl.x + 7, 3.5, tl.z + 7, tl.x, 1, tl.z, 1.5)
        local m1 = G.money
        shop.SellGrain(tl, function() vehicles.UpdateLoad(tl) end)
        game.log(string.format("SELFTEST výkup obilí: %.2f", G.money - m1))
        -- zbytek sklidí najatá firma
        local m2 = G.money
        local pay = crops.ContractHarvest(p)
        n = crops.Counts(p)
        game.log(string.format("SELFTEST firma: %.2f (oseto zbývá %d)", pay, n["2"]))
        -- koupě další parcely
        local other
        for _, q in ipairs(crops.parcels) do if not q.owned then other = q; break end end
        crops.Buy(other)
        game.log(string.format("SELFTEST koupě: %s vlastní %s za %.0f", other.id, tostring(other.owned), other.price))
        -- uložení a načtení
        local ser = crops.Serialize()
        local cells = p.cells
        crops.Deserialize(ser)
        game.log(string.format("SELFTEST uložení polí: %s", tostring(crops.byId[p.id].owned and crops.byId[p.id].cells == cells
            and crops.byId[other.id].owned)))
        crops.Build(G.day)
        timer.sleep(1.0)
        bank.open = true; G.noHud = false; timer.sleep(0.8); shot("101-banka"); bank.open = false
        hud.mapOpen = true; timer.sleep(0.8); shot("102-mapa-pole"); hud.mapOpen = false
        G.Save()
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    if only == "town" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 60000
        _G.world.environment({ time_of_day = 9.0 })
        _G.world.weather({ rain = 0, clouds = 0.25, snow = 0 })
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        local sq = world.buildings.namesti
        game.log(string.format("SELFTEST město: %d staveb, náměstí ve výšce %.1f m (dlažba +%.2f m), kostel %s", #world.Layout.buildings,
            sq.y, (town.top or sq.y) - sq.y, tostring(world.buildings.kostel ~= nil)))
        player.Teleport(880, 84, 0)
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(3.0)
        look("80-namesti", 880, 14, 52, 880, 4, 120, 3.0)
        look("81-kostel", 868, 2.2, 128, 880, 12, 158, 2.0)
        look("82-domy-namesti", 900, 2.0, 84, 834, 5, 100, 2.0)
        look("83-trh", 880, 2.4, 110, 860, 1.2, 122, 2.0)
        -- trh: prodej vajec za lepší cenu než ve výkupně
        inventory.Add("egg", 12)
        player.Teleport(860, 119.5, 0)
        timer.sleep(0.5)
        local tp = town.Interaction(9.0)
        game.log("SELFTEST trh: " .. tostring(tp))
        town.marketOpen = true; timer.sleep(0.8); shot("84-trh-okno")
        local m0 = G.money
        town.SellAtMarket("egg", G.day)
        town.marketOpen = false
        game.log(string.format("SELFTEST trh: utrženo %.2f (výkupna by dala %.2f)", G.money - m0, 12 * items.Defs.egg.sell))
        -- kavárna a interiér obchodu
        for _, def in ipairs(world.Layout.buildings) do
            if def.name == "Kavárna U Kašny" then
                local ix, iz = world.ToWorld(def.id, -2.6, 4.6)
                local tx, tz = world.ToWorld(def.id, 2.0, -1.0)
                local b = world.buildings[def.id]
                lookFrom(ix, b.y + 1.7, iz, tx, b.y + 1.1, tz); timer.sleep(2.0); shot("85-kavarna")
                local px, pz = world.ToWorld(def.id, 2.4, 1.6)
                player.Teleport(px, pz, 0); timer.sleep(0.3)
                game.log("SELFTEST kavárna: " .. tostring((town.Interaction(9.0))))
                town.cafeOpen = true; timer.sleep(0.6); shot("86-kavarna-menu"); town.cafeOpen = false
            end
        end
        -- autobus: z Lipové do města
        _G.world.environment({ time_of_day = 7.8 })
        local sx, sz = world.ToWorld("zastavka_lipova", 0, 2.0)
        player.Teleport(sx, sz, 0)
        timer.sleep(1.0)
        local bp = town.Interaction(7.8)
        game.log("SELFTEST zastávka: " .. tostring(bp))
        local zl = world.buildings.zastavka_lipova
        look("87-zastavka-lipova", zl.x + 6, 1.8, zl.z - 5, zl.x, 1.2, zl.z, 1.5)
        local _, fn = town.Interaction(7.8)
        if fn then fn() end
        timer.sleep(1.0)
        local px, _, pz = player.Pos()
        local zm = world.buildings.zastavka_mesto
        game.log(string.format("SELFTEST autobus: hráč %.0f m od zastávky ve městě, čas %s", math.sqrt((px - zm.x) ^ 2 + (pz - zm.z) ^ 2),
            town.Clock(env().time_of_day or 0)))
        _G.world.environment({ time_of_day = 8.2 })
        timer.sleep(1.5)
        local st = town.BusState(8.2)
        local bpos = entity.get_position(town.bus) or {}
        local bx, bz = bpos.x or bpos[1], bpos.z or bpos[3]
        game.log(string.format("SELFTEST autobus jede: %s, poloha %.0f %.0f", st, bx or 0, bz or 0))
        if bx then look("88-autobus", bx + 10, 3.0, bz - 12, bx, 1.5, bz, 1.5) end
        -- pumpa: pick-up s prázdnou nádrží
        dealer.Buy("pickup")
        local car = vehicles.list[#vehicles.list]
        local ix, iz = world.ToWorld("pumpa", -1.6, 5.0)
        car.x, car.z, car.yaw, car.v = ix, iz, 0, 0; vehicles.Place(car)
        car.fuel = 0
        vehicles.Enter(car)
        timer.sleep(1.0)
        game.log(string.format("SELFTEST pumpa: u stojanu %s, chybí %.0f l", tostring(town.NearPump(car)), (town.RefuelCost(car))))
        local pp = world.buildings.pumpa
        local cx, cz = world.ToWorld("pumpa", 12, 20)
        lookFrom(cx, pp.y + 4.5, cz, pp.x, pp.y + 2.0, pp.z); timer.sleep(2.0); shot("89-pumpa")
        local m1 = G.money
        town.Refuel(car)
        game.log(string.format("SELFTEST pumpa: nádrž %.0f / %d l, zaplaceno %.2f", car.fuel, car.k.fuelCap, m1 - G.money))
        -- spotřeba: rychlá jízda a docházející nafta
        car.fuel = 0.05
        vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
        timer.sleep(3.0)
        game.log(string.format("SELFTEST nafta došla: %.2f l, %s", car.fuel, tostring((vehicles.Status()))))
        vehicles.autopilot = nil
        town.Rescue(car)
        game.log(string.format("SELFTEST dovoz nafty: %.0f l", car.fuel))
        vehicles.Exit(true)
        -- večer: lampy a okna
        _G.world.environment({ time_of_day = 20.8 })
        timer.sleep(2.0)
        look("90-namesti-vecer", 880, 3.0, 70, 880, 6, 150, 3.0)
        hud.mapOpen = true; G.noHud = false; timer.sleep(0.8); shot("91-mapa"); hud.mapOpen = false
        local saved = G.Save and (G.Save() or true)
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    if only == "farmyard" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 20000
        for _, k in ipairs({ "horse", "ram", "sheep", "rooster", "hen" }) do animals.Buy(k) end
        farm.barnHay = 300
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(6.0)
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        local counts = {}
        for _, a in ipairs(animals.list) do counts[a.kind] = (counts[a.kind] or 0) + 1 end
        local parts = {}
        for k, n in pairs(counts) do parts[#parts + 1] = k .. "=" .. n end
        table.sort(parts)
        game.log("SELFTEST dvůr: zvířata " .. table.concat(parts, " "))
        local function first(kind) for _, a in ipairs(animals.list) do if a.kind == kind then return a end end end
        for _, kind in ipairs({ "horse", "ram" }) do
            local a = first(kind)
            local f = math.rad(a.yaw)
            local dist = kind == "horse" and 5.5 or 3.6
            look("70-" .. kind, a.x + math.sin(f + 1.1) * dist, 1.4, a.z + math.cos(f + 1.1) * dist, a.x, 0.8, a.z, 1.5)
        end
        local hh = world.buildings.henhouse
        look("71-kurnik-vybeh", hh.x - 13, 3.2, hh.z - 9, hh.x - 3, 0.3, hh.z - 2, 2.5)
        local h = first("hen")
        look("72-slepice", h.x + 1.3, 0.55, h.z + 1.0, h.x, 0.25, h.z, 1.5)
        -- vejce: nakrmit, nový den, sběr u hnízd
        animals.Feed(G.day)
        newDay(1)
        local nx, nz = world.ToWorld("henhouse", 1.75, 0)
        player.Teleport(nx + 0.4, nz, 270)
        G.freeCam = false
        timer.sleep(1.2)
        game.log("SELFTEST vejce: " .. tostring((animals.Interaction(G.day))))
        animals.CollectEggs()
        game.log(string.format("SELFTEST sebráno vajec: %d", inventory.Count("egg")))
        -- jízda na koni: klus 4 s
        local horse = first("horse")
        player.Teleport(horse.x + 1.5, horse.z, 270)
        timer.sleep(0.8)
        animals.Ride(horse)
        local x0, z0 = horse.x, horse.z
        animals.autoGait = 4.0
        timer.sleep(4.0)
        shot("73-jizda-na-koni")
        animals.autoGait = 9.5
        timer.sleep(2.0)
        animals.autoGait = 0
        timer.sleep(2.0)
        animals.autoGait = nil
        local moved = math.sqrt((horse.x - x0) ^ 2 + (horse.z - z0) ^ 2)
        game.log(string.format("SELFTEST jízda: ujeto %.1f m, %s", moved, tostring((vehicles.Status()))))
        vehicles.Exit(true)
        timer.sleep(1.0)
        -- noc: pes v boudě, slepice v kurníku
        local dh = world.buildings.doghouse
        G.freeCam = true
        do
            local ox, oz = world.ToWorld("doghouse", 1.6, 3.2)
            look("74-psi-bouda", ox, 1.3, oz, dh.x, 0.4, dh.z, 1.5)
        end
        player.Teleport(dh.x + 4, dh.z + 3, 220)
        _G.world.environment({ time_of_day = 22.5 })
        G.freeCam = true
        local t0 = os.time()
        timer.wait_until(function()
            local n = 0
            for _, a in ipairs(animals.list) do if a.k.bird and a.hidden then n = n + 1 end end
            return (animals.dog.inKennel and n >= 4) or os.time() - t0 > 300
        end)
        local hidden = 0
        for _, a in ipairs(animals.list) do if a.hidden then hidden = hidden + 1 end end
        local px2, _, pz2 = player.Pos()
        game.log(string.format("SELFTEST noc: pes v boudě %s, slepic v kurníku %d (noc %s, pes %.1f %.1f, bouda %.1f %.1f, hráč %.1f %.1f)",
            tostring(animals.dog.inKennel), hidden, tostring(animals.night), animals.dog.x, animals.dog.z, dh.x, dh.z, px2, pz2))
        local ox, oz = world.ToWorld("doghouse", 0.8, 2.6)
        look("76-pes-v-boude-noc", ox, 1.0, oz, dh.x, 0.3, dh.z, 1.5)
        _G.world.environment({ time_of_day = 10.0 })
        shop.open = true; timer.sleep(0.6); shot("75-obchod-zvirata"); shop.open = false
        G.Save()
        local sv = settings.get("lef.save.selftest")
        game.log(string.format("SELFTEST uložená zvířata: %d", #(((sv or {}).animals or {}).list or {})))
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 6: vesnice Lipová, sousedé s denním programem, hospoda, zakázky (VOXARIO_SELFTEST_ONLY=village)
    if only == "village" then
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 2000
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(4.0)
        local function at(t)
            _G.world.environment({ time_of_day = t })
            local px, _, pz = player.Pos()
            npc.Update(1, t, _G.world.weather(), 18, px, pz)
            npc.Update(1, t, _G.world.weather(), 18, px, pz)
        end
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        local function report(t)
            local parts = {}
            for _, e in ipairs(npc.list) do parts[#parts + 1] = string.format("%s=%s@%s", e.p.id, e.state, e.at and e.at.place.key or "?") end
            game.log(string.format("SELFTEST vesnice %.1f h: %s", t, table.concat(parts, " ")))
        end
        local pub = world.buildings.pub
        at(7.6); report(7.6)
        look("60-vesnice-rano", 86, 3.2, 86, 120, 1.2, 62, 2.5)
        at(12.0); report(12.0)
        at(12.8)
        local j = npc.ByName("josef")
        look("61-soused-lavicka", j.x + 2.5, 1.6, j.z + 3.8, j.x, 0.9, j.z, 2.0)
        local v = npc.ByName("vera")
        local bkx, bkz = world.ToWorld("bank", 1.6, -3.6)
        local bnk = world.buildings.bank
        lookFrom(bkx, bnk.y + 1.8, bkz, v.x, bnk.y + 1.0, v.z); timer.sleep(2.0); shot("62-banka-urednice")
        at(19.6); report(19.6)
        local gx, gz = world.ToWorld("pub", 0, 15)
        look("63-hospoda-predzahradka", gx + 5, 2.6, gz, pub.x - 1, 0.8, pub.z - 7.5, 2.5)
        local ix, iz = world.ToWorld("pub", -6.5, 4.2)
        local tx, tz = world.ToWorld("pub", 4.2, -3.6)
        lookFrom(ix, pub.y + 1.9, iz, tx, pub.y + 1.2, tz); timer.sleep(2.0); shot("64-hospoda-vycep")
        at(22.2); report(22.2)
        look("65-vesnice-noc", 86, 4.0, 88, 110, 1.5, 60, 2.5)
        -- rozhovor a zakázka: hráč u Josefa na lavičce (den s nabídkou)
        at(12.0)
        local day = 1
        while not npc.Offer(j, day) do day = day + 1 end
        G.day = day
        player.Teleport(j.x + 1.2, j.z + 1.4, 200)
        G.freeCam = false
        timer.sleep(1.0)
        local px, _, pz = player.Pos()
        local prompt, fn = npc.Interaction(px, pz, G.day)
        game.log("SELFTEST vesnice: " .. tostring(prompt))
        if fn then fn() end
        timer.sleep(1.2)
        shot("66-rozhovor")
        local o = npc.Offer(j, day)
        npc.jobs[j.p.id] = o
        inventory.Add(o.item, o.n)
        local before = G.money
        local ok = npc.Deliver(j, day)
        game.log(string.format("SELFTEST zakázka: %s, předáno %s, odměna %.2f €, vztah %d", o.what, tostring(ok), G.money - before,
            npc.rel.josef or 0))
        npc.Close()
        -- hospoda: objednávka u výčepu
        at(19.6)
        local bx, bz = world.ToWorld("pub", 4.2, -1.9)
        player.Teleport(bx, bz, 0)
        timer.sleep(1.0)
        px, _, pz = player.Pos()
        prompt, fn = npc.Interaction(px, pz, G.day)
        game.log("SELFTEST výčep: " .. tostring(prompt))
        if fn then fn() end
        timer.sleep(0.8)
        shot("67-hospoda-menu")
        npc.pubOpen = false
        G.Save()
        local sv = settings.get("lef.save.selftest")
        game.log(string.format("SELFTEST vesnice uložena: vztah Josef %s", tostring(((sv or {}).npc or {}).rel and sv.npc.rel.josef)))
        game.log("SELFTEST hotovo")
        game.quit()
        return
    end
    -- etapa 4: zvířata ve výběhu, pes u hráče, dojení, obchod se zvířaty (VOXARIO_SELFTEST_ONLY=animals)
    if only == "animals" then   -- v CI samostatný krok (po návratu do menu se software Vulkan extrémně zpomalí)
        settings.set("lef.save.selftest", nil)
        G.StartGame({ id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" })
        G.noLook, G.freeCam = true, true
        G.money = 20000
        for _, k in ipairs({ "cow", "cow", "sheep", "sheep", "sheep", "pig", "pig" }) do animals.Buy(k) end
        farm.barnHay = 400
        timer.wait_until(function() return _G.world.loading() == 0 end)
        timer.sleep(6.0)
        local p = animals.PASTURE
        local cx, cz = (p[1] + p[3]) / 2, (p[2] + p[4]) / 2
        local function look(name, x, y, z, tx, ty, tz, wait)
            lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz); timer.sleep(wait or 2.0); shot(name)
        end
        look("50-vybeh-zvirata", p[3] + 6, 4.5, p[2] - 6, cx, 0.5, cz, 2.5)
        for i, a in ipairs(animals.list) do
            if i == 1 or a.kind ~= animals.list[i - 1].kind then
                local f = math.rad(a.yaw)
                local dx, dz = math.sin(f + 0.9), math.cos(f + 0.9)
                look("51-zvire-" .. a.kind, a.x + dx * 4.2, 1.3, a.z + dz * 4.2, a.x, 0.6, a.z, 1.5)
            end
        end
        -- dojení: hráč u krávy (užitek po nakrmení a novém dni)
        animals.Feed(G.day)
        newDay(1)
        local cow = animals.list[1]
        for _, a in ipairs(animals.list) do if a.kind == "cow" then cow = a; break end end
        player.Teleport(cow.x + 1.8, cow.z, 270)
        G.freeCam = false
        timer.sleep(1.5)
        game.log("SELFTEST zvířata: " .. tostring((animals.Interaction(G.day))))
        shot("52-dojeni-prompt")
        animals.Collect(cow)
        game.log(string.format("SELFTEST nadojeno %.1f l mléka", inventory.Count("milk")))
        -- pes jde s hráčem po dvoře
        player.Teleport(4, 14, 0)
        animals.dog.x, animals.dog.z = 6, 12
        G.freeCam = true
        for _ = 1, 40 do timer.sleep(0.05) end
        look("53-pes-rek", 7.5, 1.3, 17, 4.5, 0.5, 12.5, 2.0)
        shop.open = true; timer.sleep(0.6); shot("54-obchod-zvirata"); shop.open = false
        G.noLook, G.freeCam = false, false
        if only == "animals" then
            G.Save()
            local ok = settings.get("lef.save.selftest")
            game.log(string.format("SELFTEST uložená zvířata: %d", #(((ok or {}).animals or {}).list or {})))
            game.log("SELFTEST hotovo")
            game.quit()
            return
        end
        G.ToMenu()
    end
    -- 1) hlavní menu s náhledem postavy
    shot("01-menu")
    creator.a = creator.New(); creator.a.name = "Jan Novák"; creator.screen = "create"; creator.ShowPreview(creator.a)
    timer.sleep(1.5); shot("02-tvorba-muz")
    creator.a.gender = "f"; creator.a.outfit = "work"; creator.a.name = "Eva Dvořáková"; creator.ShowPreview(creator.a)
    timer.sleep(1.5); shot("03-tvorba-zena")
    local char = { id = "selftest", name = "Jan Novák", gender = "m", outfit = "work", height = 1.0, city = "praha" }
    settings.set("lef.save.selftest", nil)
    G.StartGame(char)
    G.noLook = true
    timer.sleep(2)
    timer.wait_until(function() return _G.world.loading() == 0 end)
    -- 2) statek zvenku, stodola, kůlna, výkupna
    local function view(name, x, y, z, tx, ty, tz, wait)
        G.freeCam = true
        lookFrom(x, world.Height(x, z) + y, z, tx, world.Height(tx, tz) + ty, tz)
        timer.sleep(wait or 2.0)
        shot(name)
    end
    view("04-statek", 22, 3.5, 34, 0, 3, 0)
    view("05-dvur-stodola", 10, 4, 22, -42, 3, -4)
    view("06-kulna-kolecko", 30, 2.2, -2, 26, 1, -14)
    view("07-louka", 30, 2.5, -30, 100, 0.5, -120)
    local sx, sz = world.ToWorld("shop", 0, 14)
    view("08-vykupna", sx, 3, sz, world.Layout.buildings[4].x, 2, world.Layout.buildings[4].z)
    -- 3) interiér: obývák, kuchyně, chodba se schody, podkroví
    local hx, hy = 0, world.buildings.farmhouse.y
    G.freeCam = true
    lookFrom(-2.6, hy + 2.1, 3.9, -5.5, hy + 0.9, -2.0); timer.sleep(1.5); shot("09-obyvak")
    lookFrom(2.6, hy + 2.0, 3.8, 5.5, hy + 0.9, -3.5); timer.sleep(1.5); shot("10-kuchyne")
    lookFrom(-1.2, hy + 1.8, 4.2, 1.0, hy + 2.6, -1.0); timer.sleep(1.5); shot("11-chodba-schody")
    lookFrom(1.0, hy + 5.3, 3.6, -4.6, hy + 3.8, 0.0); timer.sleep(1.5); shot("12-podkrovi")
    local ix, iz = world.ToWorld("shop", 1.0, 3.8)
    local kx, kz = world.ToWorld("shop", -3.0, 0.0)
    lookFrom(ix, world.buildings.shop.y + 1.7, iz, kx, world.buildings.shop.y + 1.2, kz); timer.sleep(1.5); shot("13-obchod-uvnitr")
    -- 4) sečení: hráč na louce, kosa, řádky; schnutí na seno
    G.freeCam = false
    player.Teleport(60, -60, 180)
    timer.sleep(1.5)
    player.cam.pitch = 18
    player.cam.yaw = 200
    timer.sleep(1.0)
    shot("14-hrac-louka-kosa")
    for i = 1, 26 do
        player.facing = 180
        G.SetGrip("work")
        player.Action("Farm_Mow", 1.6, 1.0)
        farm.Swing()
        local x, _, z = player.Pos()
        player.Teleport(x, z - 1.1, 180)
        timer.sleep(0.12)
    end
    farm.Flush(90)
    player.Teleport(63, -62, 200)
    player.cam.yaw = 160; player.cam.pitch = 22
    timer.sleep(2.0)
    shot("15-posekana-louka")
    farm.Advance(6, { rain_now = 0, wetness = 0 })
    timer.sleep(1.0)
    shot("16-seno-uschlo")
    -- 5) vidle a kolečko
    inventory.selected = 2
    updateHeld()
    local sx2, sz2 = shedSpot()
    farm.barrow.x, farm.barrow.z = 61, -66
    timer.sleep(0.5)
    for _ = 1, 4 do farm.Fork() end
    player.Teleport(62, -64, 180)
    timer.sleep(1.5)
    shot("17-vidle-kolecko")
    -- 6) HUD, inventář, první osoba, mapa, obchod, nastavení
    inventory.open = true; timer.sleep(0.6); shot("18-inventar"); inventory.open = false
    player.ToggleView(); player.cam.pitch = 25; timer.sleep(1.2); shot("19-prvni-osoba"); player.ToggleView()
    hud.mapOpen = true; timer.sleep(0.6); shot("20-mapa"); hud.mapOpen = false
    shop.open = true; timer.sleep(0.6); shot("21-obchod"); shop.open = false
    options.open = true; timer.sleep(0.6); shot("22-nastaveni"); options.open = false
    -- 7) večer: světla v domě, západ slunce
    _G.world.environment({ time_of_day = 20.4 })
    G.freeCam = true
    view("23-vecer-statek", 18, 2.5, 26, 0, 3, 0, 2.5)
    _G.world.weather({ rain = 0.9, instant = true })
    _G.world.environment({ time_of_day = 14 })
    view("24-dest-louka", 40, 2.0, -36, 90, 0.5, -110, 2.5)
    -- 8) etapa 2: prodejna strojů, banka, jízda traktorem, žací stroj, vlek, bláto a lano
    _G.world.weather({ rain = 0, storm = 0, wind = 0.2, instant = true })
    _G.world.environment({ time_of_day = 11.0 })
    local function at(id, lx, lz) local x, z = world.ToWorld(id, lx, lz); return x, z end
    local dx0, dz0 = at("dealer", 14, 34)
    view("25-prodejna", dx0, 3.5, dz0, world.buildings.dealer.x, 3, world.buildings.dealer.z, 2.5)
    local bx0, bz0 = at("bank", 5, 15)
    view("26-banka", bx0, 2.4, bz0, world.buildings.bank.x, 3, world.buildings.bank.z, 2.5)
    local by = world.buildings.bank.y
    local ix2, iz2 = at("bank", 2.2, 3.6)
    local tx2, tz2 = at("bank", -1.5, -2.5)
    lookFrom(ix2, by + 1.75, iz2, tx2, by + 1.3, tz2); timer.sleep(1.5); shot("27-banka-prepazka")
    G.money = 600
    bank.Borrow(8000)
    bank.Deposit(500)
    bank.open = true; timer.sleep(0.6); shot("28-banka-ui"); bank.open = false
    dealer.open = true; timer.sleep(0.6); shot("29-prodejna-ui"); dealer.open = false
    G.money = 30000   -- ceny strojů v Kč: na všechny tři musí stačit
    dealer.Buy("tractor"); dealer.Buy("trailer"); dealer.Buy("mower")
    local cnt = #vehicles.list
    game.log("SELFTEST stroje koupeny: " .. cnt .. ", peníze " .. items.Money(G.money))
    local ax, az = at("dealer", 0, 26)
    local ex, ez = at("dealer", 0, 13)
    view("30-stroje-plocha", ax, 3.0, az, ex, 1.0, ez, 2.5)
    local tr, trl, mw = vehicles.list[1], vehicles.list[2], vehicles.list[3]
    -- žací stroj na louce za kůlnou
    G.freeCam = false
    local function put(v, x, z, yaw) v.x, v.z, v.yaw, v.v, v.sink = x, z, yaw, 0, 0; vehicles.Place(v) end
    put(tr, 70, -52, 180)
    put(mw, 70, -54.2, 180)
    tr.hitch, mw.towedBy, tr.mower, mw.lowered = mw, tr, mw, true
    vehicles.Enter(tr)
    vehicles.autopilot = function() return { throttle = 1, steer = 0.08, handbrake = false } end
    vehicles.cam.yaw, vehicles.cam.pitch = 140, 16
    timer.sleep(6.0)
    shot("31-traktor-seci")
    vehicles.cam.fp = true; timer.sleep(1.2); shot("32-kabina"); vehicles.cam.fp = false
    game.log(string.format("SELFTEST sečení strojem: %.0f kg, %.1f km/h", tr.mowedKg or 0, math.abs(tr.v) * 3.6))
    vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
    timer.sleep(1.0)
    -- vlek se senem na silnici
    vehicles.ToggleHitch(tr)
    put(tr, 40, 79, 90)
    put(trl, 40 - tr.k.rear - trl.k.drawbar, 79, 90)
    trl.hay = 650; vehicles.UpdateLoad(trl)
    tr.hitch, trl.towedBy = trl, tr
    vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
    vehicles.cam.yaw, vehicles.cam.pitch = 200, 14
    timer.sleep(5.0)
    shot("33-vlek-seno")
    game.log(string.format("SELFTEST vlek: %.1f km/h", math.abs(tr.v) * 3.6))
    vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
    timer.sleep(1.0)
    vehicles.ToggleHitch(tr)
    -- bláto po dešti: kola prokluzují a traktor se zahrabe
    G.wetOverride = 1.0
    put(tr, 38, -35, 0)
    vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
    vehicles.cam.yaw, vehicles.cam.pitch = 210, 18
    timer.sleep(9.0)
    shot("34-blato-uvizl")
    game.log(string.format("SELFTEST bláto: povrch %s, zabořeno %.0f cm, prokluz %.2f", tr.surface and tr.surface.name or "?",
        (tr.sink or 0) * 100, tr.spin or 0))
    -- druhý traktor ho vytáhne na laně
    vehicles.autopilot = nil
    vehicles.Exit(true)
    local t2 = vehicles.Spawn("tractor", 38, -26, 0)
    inventory.Add("rope", 1)
    vehicles.AttachRope(t2, tr)
    vehicles.Enter(t2)
    vehicles.autopilot = function() return { throttle = 1, steer = 0, handbrake = false } end
    vehicles.cam.yaw, vehicles.cam.pitch = 130, 20
    timer.sleep(5.0)
    shot("35-lano-vytazeni")
    game.log(string.format("SELFTEST lano: uvízlý zabořen %.0f cm, posun %.1f m", (tr.sink or 0) * 100, tr.z + 35))
    vehicles.autopilot = nil
    vehicles.DetachRope(t2)
    vehicles.Exit(true)
    G.wetOverride = nil
    -- 9) etapa 3: auto (hatchback) s přívěsem na silnici
    G.money = G.money + 20000
    put(trl, 30, 62, 0)   -- vlek z předchozího kroku stál na silnici přímo před autem
    dealer.Buy("hatchback"); dealer.Buy("car_trailer")
    local car, ctr = vehicles.list[#vehicles.list - 1], vehicles.list[#vehicles.list]
    put(car, 60, 80, 90)
    put(ctr, 60 - car.k.rear - ctr.k.drawbar, 80, 90)
    ctr.hay = 400; vehicles.UpdateLoad(ctr)
    car.hitch, ctr.towedBy = ctr, car
    vehicles.Enter(car)
    vehicles.autopilot = function() return { throttle = 0.8, steer = 0, handbrake = false } end
    vehicles.cam.yaw, vehicles.cam.pitch, vehicles.cam.distance = 225, 12, 8.5
    timer.sleep(4.0)
    shot("36-auto-privez")
    game.log(string.format("SELFTEST auto s přívěsem: %.0f km/h", math.abs(car.v) * 3.6))
    vehicles.autopilot = function() return { throttle = 0, steer = 0, handbrake = true } end
    timer.sleep(1.5)
    vehicles.cam.fp = true; timer.sleep(1.0); shot("37-auto-kabina"); vehicles.cam.fp = false
    vehicles.autopilot = nil
    vehicles.Exit(true)
    G.freeCam = true
    -- 10) etapa 3: roční období – slunce podle data, sníh, teplota v HUD
    local function season(name, day, tod, wt, snow, x, y, z, tx, ty, tz)
        G.day = day
        seasons.ApplySun(day)
        _G.world.environment({ time_of_day = tod })
        wt.instant, wt.snow_cover, wt.wetness = true, snow, 0
        _G.world.weather(wt)
        G.snowing = (wt.snow or 0) > 0
        view(name, x, y, z, tx, ty, tz, 3.0)
        game.log(string.format("SELFTEST %s: %s, %s, slunce %.2f", name, seasons.DateText(day),
            seasons.HudText(day, tod, _G.world.weather()), (env().sun_direction or { 0, 0 })[2] or 0))
    end
    season("38-leto-vecer-2030", 10, 20.5, { rain = 0, snow = 0, wind = 0.2 }, 0, 26, 3.0, 30, -2, 3.5, 0)
    season("39-podzim", 21, 15.0, { rain = 0, snow = 0, wind = 0.5 }, 0, 36, 1.9, -40, 110, 1.0, -120)
    season("40-zima-snih-statek", 28, 11.5, { rain = 0, snow = 0.7, wind = 0.35 }, 1.0, 26, 3.0, 30, -2, 3.5, 0)
    season("41-zima-1630-tma", 28, 16.6, { rain = 0, snow = 0, wind = 0.2 }, 1.0, 22, 3.5, 34, 0, 3, 0)
    _G.world.weather({ rain = 0, snow = 0, instant = true, snow_cover = 0 })
    G.snowing = false
    G.day = 1
    seasons.ApplySun(1)
    -- 11) záběry bez rozhraní pro katalog StudioVoxario Connect (promo-*.png)
    G.noHud = true
    _G.world.weather({ rain = 0, storm = 0, wind = 0.2, instant = true })
    _G.world.environment({ time_of_day = 18.2, clouds = 0.35 })
    view("promo-1-statek", 26, 3.0, 30, -2, 3.5, 0, 3.0)
    view("promo-2-louka", 36, 1.9, -40, 110, 1.0, -120, 2.5)
    _G.world.environment({ time_of_day = 10.5 })
    view("promo-3-dvur", -14, 5.0, 30, -40, 2.5, -10, 2.5)
    view("promo-4-stodola", -20, 2.2, 14, -42, 4, -4, 2.5)
    G.noHud = false
    G.Save()
    local ok = settings.get("lef.save.selftest")
    game.log(ok and "SELFTEST uložení OK" or "SELFTEST uložení CHYBA")
    if ok then
        game.log(string.format("SELFTEST uložené stroje: %d, úvěr %s", #(ok.vehicles or {}), items.Money((ok.bank or {}).loan or 0)))
    end
    game.log("SELFTEST hotovo")
    game.quit()
end

-- ------------------------------------------------------------------ engine
function on_start()
    hud.Init()
    options.Load()
    options.Apply()
    _G.world.environment({ day_night = true, real_time = false, time_of_day = 9.0, day_length = DAY_MINUTES, fog = 0.00045,
        shadow_distance = 220, haze = 0.35, exposure = 0.95, ambient = 0.55, night_exposure = 1.4, contrast = 1.06,
        saturation = 1.04, clouds = 0.35, bloom = 0.08, style = "realistic" })
    world.Build()
    farm.Init()
    if game.custom_pause then game.custom_pause(true) end
    creator.LoadList()
    creator.ShowPreview(creator.New())
    -- chyba v samotestu = konec s chybou (dřív korutina umřela a hra běžela až do vypršení limitu CI)
    if game.selftest() then timer.start(function()
        local ok, err = pcall(Selftest)
        if not ok then game.log("Script error (selftest): " .. tostring(err)); game.quit() end
    end); return end
    nextWeather = game.time() + 300
end

local function overlay()
    return G.menuOpen or options.open or shop.open or bank.open or dealer.open or inventory.open or hud.mapOpen or npc.IsOpen() or town.IsOpen() or rail.IsOpen() or build.IsOpen() or story.IsOpen() or guide.IsOpen() or goals.IsOpen() or dairy.IsOpen() or orchard.IsOpen()
end

-- kombajn u výkupny (do 30 m od obchodu)
function G.NearShop(v)
    local b = world.buildings.shop
    if not b then return false end
    local dx, dz = v.x - b.x, v.z - b.z
    return dx * dx + dz * dz < 30 * 30
end

function G.UnloadCombine(t)
    if (t.grain or 0) < 1 then log("Zásobník kombajnu je prázdný."); return end
    if math.abs(t.v) > 0.5 then log("Při vysypávání zastav."); return end
    local msg = vehicles.Unload(t)
    if msg then log(msg); return end
    if G.NearShop(t) then shop.SellGrain(t); return end
    log("Obilí se přesype na vlek nebo přívěs vedle kombajnu (do 10 m), nebo ho prodej u výkupny.", "#ffb27a")
end

-- ovládání ve stroji (E, H, L, V, T, C, U)
local function machineKeys()
    local t = vehicles.driving
    if input.pressed("E") then
        if math.abs(t.v) > 1.5 then log(t.k.horse and "Nejdřív koně zastav." or "Nejdřív zastav.")
        elseif t.k.horse then vehicles.Exit(true); log("Sesedl jsi z koně. Sám dojde zpátky do výběhu.")
        else vehicles.Exit(); coop.VehicleFreed(t) end
        return
    end
    if t.k.horse then
        if input.pressed("V") then vehicles.cam.fp = not vehicles.cam.fp end
        return
    end
    if input.pressed("H") then
        if t.towing then
            vehicles.DetachRope(t); log("Lano odpojeno.")
        elseif t.hitch or vehicles.NearHitch(t) then
            log(vehicles.ToggleHitch(t))
        else
            local o = vehicles.RopeTarget(t)
            if o and inventory.Count("rope") > 0 then vehicles.AttachRope(t, o)
            elseif o then log("Na vytažení stroje potřebuješ tažné lano (prodejna strojů).", "#ffb27a")
            else log(vehicles.ToggleHitch(t)) end
        end
    end
    if input.pressed("L") then
        local imp = t.implement
        if t.k.combine then
            t.lowered = not t.lowered
            log(t.lowered and "Lišta spuštěná – jeď pomalu po zralém obilí (do 9 km/h)." or "Lišta zvednutá.")
        elseif t.mower then
            t.mower.lowered = not t.mower.lowered
            if not t.mower.lowered then farm.FlushMachine(t.yaw) end
            log(t.mower.lowered and "Žací lišty spuštěné – jeď pomalu po louce." or "Žací lišty zvednuté.")
        elseif imp then
            imp.lowered = not imp.lowered
            if imp.lowered and imp.k.work == "spread" and (imp.manure or 0) < crops.MANURE_CELL then
                imp.lowered = false
                log("Rozmetadlo je prázdné – naložíš ho u hnojiště za stodolou [U].", "#ffb27a")
            elseif imp.k.work == "bale" then
                log(imp.lowered and "Lis spuštěný – jeď po řádcích slámy po žních (do 12 km/h), balík padá každých 280 kg."
                    or "Lis zvednutý.")
            elseif imp.k.work == "spread" then
                log(imp.lowered and string.format("Rozmetadlo spuštěné – rozmetá hnůj pruhem 8 m (v korbě %.1f t, stačí na %.2f ha).",
                    imp.manure / 1000, imp.manure / crops.MANURE_CELL * 25 / 10000) or "Rozmetadlo vypnuté.")
            else
                log(imp.lowered and (imp.k.work == "plough" and "Pluh spuštěný – orej vlastní pole pruh vedle pruhu."
                    or "Secí stroj spuštěný – seje se " .. crops.CROPS[crops.seedCrop].short .. " na zorané pole.") or
                    (imp.k.label:gsub("^%l", string.upper) .. " zvednutý."))
            end
        elseif t.k.car then log("Auto nemá nesený stroj.")
        else log("Za traktorem není pracovní stroj (žací stroj, pluh, secí stroj, rozmetadlo, lis).") end
    end
    if input.pressed("C") and t.implement and t.implement.kind == "seeder" then
        local c = crops.CycleSeed()
        log(string.format("Osivo: %s (setí %s–%s, %s za buňku 5×5 m).", c.name, seasons.MONTHS[c.sow[1]], seasons.MONTHS[c.sow[2]],
            items.Money(c.seed)))
    end
    local sp = t.hitch and t.hitch.k.manureCap and t.hitch
    local tl = t.hitch and t.hitch.kind == "trailer" and t.hitch
    if input.pressed("U") and tl and (tl.bales or 0) > 0 and straw.NearStack(tl) then
        if coop.IsClient() then log("Stoh slámy spravuje hostitel.", "#ffb27a")
        else log(straw.UnloadTrailer(tl)); vehicles.UpdateLoad(tl); vehicles.Place(tl) end
    elseif input.pressed("U") and tl and #straw.NearBales(tl) > 0 then
        if coop.IsClient() then log("Balíky nakládá hostitel.", "#ffb27a")
        elseif math.abs(t.v) > 0.5 then log("Při nakládání zastav.")
        else log(straw.LoadTrailer(tl) or ""); vehicles.UpdateLoad(tl); vehicles.Place(tl) end
    elseif input.pressed("U") and sp and soil.Near(sp) then
        if coop.IsClient() then log("Hnojiště spravuje hostitel – hnůj naloží on.", "#ffb27a")
        elseif math.abs(t.v) > 0.5 then log("Při nakládání zastav.")
        else log(soil.Load(sp)); vehicles.UpdateLoad(sp) end
    elseif input.pressed("U") and build.NearIntake(t) then
        log(build.UnloadGrain(t, function(src) if src.k.cap then vehicles.UpdateLoad(src) end end) or "")
        story.Event("grain")
    elseif input.pressed("U") and rail.NearIntake(t) then
        story.Event("grain")
        if math.abs(t.v) > 0.5 then log("Při vysypávání zastav.")
        else log(rail.Unload(t, function(src) if src.k.cap then vehicles.UpdateLoad(src) end end) or "") end
    elseif input.pressed("U") and t.k.combine then G.UnloadCombine(t) end
    if input.pressed("V") then vehicles.cam.fp = not vehicles.cam.fp end
    if input.pressed("T") and (t.sink or 0) > 0.12 then dealer.Tow()
    elseif input.pressed("T") and t.k.fuelCap and (t.fuel or 1) <= 0 then town.Rescue(t) end
    if input.pressed("F") and t.k.fuelCap and build.NearTank(t) and math.abs(t.v) < 0.5 then build.Refuel(t)
    elseif input.pressed("F") and t.k.fuelCap and town.NearPump(t) then
        if math.abs(t.v) > 0.5 then log("Nejdřív u stojanu zastav.") else town.Refuel(t) end
    end
end

-- samotest: průběžný záznam (snímky za sekundu, načítání) – kvůli zaseknutí v CI
local dbgT, dbgN = 0, 0
function on_update(dt)
    if G.selftest or game.env("VOXARIO_SELFTEST_ONLY") then
        dbgN = dbgN + 1
        if os.clock() - dbgT > 20 then
            game.log(string.format("SELFTEST tik: %d snímků, dt %.3f, načítání %d, mode %s", dbgN, dt, _G.world.loading and _G.world.loading() or -1, tostring(G.mode)))
            dbgT, dbgN = os.clock(), 0
        end
    end
    coop.Update(dt)
    if G.mode == "menu" then
        creator.Update(dt)
        if not G.freeCam and creator.preview then
            local p = entity.get_position(creator.preview)
            local px, py, pz = p.x or p[1], p.y or p[2], p.z or p[3]
            lookFrom(px - 1.0, py + 1.45, pz + 3.6, px - 1.15, py + 1.05, pz)
        end
        if input.lock_mouse then input.lock_mouse(false) end
        return
    end
    if G.mode ~= "play" then return end
    local hours, tod = advanceTime()
    local w = _G.world.weather()
    G.working = false
    local typing = ui.wants_keyboard() or coop.ChatOpen()
    coop.HandleKeys(typing)
    if not typing then
        if input.pressed("F1") and not G.menuOpen then guide.Toggle() end
        if guide.welcome and input.pressed("Enter") then guide.welcome = false end
        if input.pressed("Escape") then
            if guide.IsOpen() then guide.Close()
            elseif goals.IsOpen() then goals.Close()
            elseif dairy.IsOpen() then dairy.Close()
            elseif orchard.IsOpen() then orchard.Close()
            elseif story.IsOpen() then story.Close()
            elseif build.placing then build.CancelPlace()
            elseif build.IsOpen() then build.Close()
            elseif npc.IsOpen() then npc.Close()
            elseif town.IsOpen() then town.Close()
            elseif rail.IsOpen() then rail.Close()
            elseif shop.open then shop.open = false
            elseif bank.open then bank.open = false
            elseif dealer.open then dealer.open = false
            elseif options.open then options.open = false
            elseif inventory.open then inventory.open = false
            elseif hud.mapOpen then hud.mapOpen = false
            else G.menuOpen = not G.menuOpen end
        end
        if not G.menuOpen and not options.open and not shop.open and not bank.open and not dealer.open then
            if input.pressed("I") or input.pressed("Tab") then inventory.Toggle() end
            if input.pressed("M") then hud.mapOpen = not hud.mapOpen end
            if input.pressed("O") then options.Toggle() end
            if not overlay() or build.open then
                if input.pressed("B") then build.open = not build.open; build.CancelPlace() end
            end
            if not overlay() or story.open then
                if input.pressed("J") then story.open = not story.open end
            end
            if (not overlay() or goals.open) and not goals.summary then
                if input.pressed("K") then goals.Toggle() end
            end
        end
    end
    local free = not overlay()
    local driving = vehicles.driving
    player.inputEnabled = free and not typing and not driving
    if driving then
        if free and not typing then machineKeys() end
    elseif free then
        inventory.HandleKeys()
        if input.pressed("V") then player.ToggleView() end
        if input.pressed("E") then
            local _, fn = interaction()
            if fn then fn() end
        end
        if build.placing then build.UpdatePlace(input.pressed) else useItem(dt) end
    end
    updateHeld()
    -- klouzání: mokrá tráva po dešti, bláto u řeky a na polních cestách
    local wet = G.wetOverride or w.wetness or 0
    local grip = 14 - wet * 9
    player.slow = needs.Fitness()
    player.drunk = math.min(1, needs.alcohol * 0.8)
    vehicles.Update(dt, wet, free and not typing)
    animals.Update(dt, tod, w, vehicles.driving ~= nil)
    if vehicles.driving then
        if not G.freeCam then vehicles.UpdateCamera(dt, free and not G.noLook) end
    else
        player.Update(dt, { heavy = farm.barrow and farm.barrow.held, barrow = farm.barrow and farm.barrow.held, walk = G.working, grip = grip, carry = farm.CarryKg() > 8,
                            faceCamera = G.working })
        if not G.freeCam then player.UpdateCamera(dt, free and not G.noLook) end
    end
    if input.lock_mouse then input.lock_mouse(free and not G.noLook) end
    if game.camera_fov then game.camera_fov(player.cam.fp and options.s.fov_fp or options.s.fov) end
    -- roční období: teplota, růst trávy, schnutí, sníh na loukách
    G.temp = seasons.Temperature(G.day, tod, w)
    farm.growFactor = seasons.GrowFactor(G.day, G.temp)
    farm.dryFactor = seasons.DryFactor(G.temp)
    farm.snowBlock = (w.snow_cover or 0) > 0.35
    if G.snowing and G.temp > 2.5 then _G.world.weather({ snow = 0, rain = 0.5 }); G.snowing = false end
    farm.Update(dt, hours, w)
    needs.Update(hours, G.working)
    weatherCycle()
    -- automatické uložení každé 2 herní hodiny
    G.saveAcc = (G.saveAcc or 0) + hours
    if G.saveAcc > 2 then G.saveAcc = 0; G.Save() end
    G.tod = tod
    G.weather = w
    do
        local px, _, pz = player.Pos()
        npc.Update(dt, tod, w, G.temp, px, pz)
        town.Update(dt, tod, px, pz)
    end
    crops.Update(dt)
    rail.Update(dt, tod)
    if not coop.IsClient() then
        dairy.Update(G.AbsHours(), { rain = w.rain_now or w.rain or 0, season = seasons.Season(G.day) })
    end
    orchard.Update()
    G.storyT = (G.storyT or 0) - dt
    if G.storyT <= 0 then G.storyT = 1.0; story.Update(G.StoryCtx()) end
    if not overlay() then guide.Update(dt, G.GuideCtx()) end
    if not coop.IsClient() then goals.Update(dt, G.GoalsCtx()) end
    do
        local v = vehicles.driving
        if v then goals.Track(v.x, v.z) else local px, _, pz = player.Pos(); goals.Track(px, pz) end
    end
end

function G.GoalsCtx()
    local owned = 0
    local best = 0
    for _, p in ipairs(crops.parcels or {}) do
        if p.owned then owned = owned + 1; best = math.max(best, math.floor((p.soil or 0) * 100 + 0.5)) end
    end
    local _, _, year = seasons.Date(G.day)
    return { money = G.money, day = G.day, year = year, build = build, rail = rail, owned = owned,
             animals = animals.Count(), storyDone = story.done, bestSoil = best }
end

function G.GuideCtx()
    local w = G.weather or {}
    local owned, minSoil = 0, 1
    for _, p in ipairs(crops.parcels or {}) do
        if p.owned then owned = owned + 1; minSoil = math.min(minSoil, p.soil or 1) end
    end
    return { minSoil = minSoil, needs = needs, driving = vehicles.driving ~= nil, tod = G.tod or 12, day = G.day, money = G.money,
             roofLeaks = build.RoofLeaks(), raining = (w.rain or 0) > 0.2, chapter = story.chapter or 1, owned = owned,
             hay = farm.CarryKg() + farm.BarrowLoad(), milk = inventory.Count("milk") + inventory.Count("goat_milk"),
             eggs = inventory.Count("egg"), fruit = orchard.fruit.apple + orchard.fruit.plum }
end

function G.StoryCtx()
    return { build = build, rail = rail, crops = crops, farm = farm, money = G.money, day = G.day }
end


local function pauseMenu()
    local sw, sh = ui.screen()
    ui.fade(0.55, "#000000")
    local w, h = 460, 606
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.font("h1"); ui.text(sw / 2, y + 24, "Pauza", { align = "center", size = 38, color = "#e9c46a" }); ui.pop_font()
    local by = y + 100
    local function b(label)
        local r = ui.button_at(x + 40, by, w - 80, 56, label, { color = "#1b231d", hover = "#3d5a2a", rounding = 8, font = "h2", size = 26 })
        by = by + 68
        return r
    end
    if b("Pokračovat") then G.menuOpen = false end
    if b("Ovládání (F1)") then G.menuOpen = false; guide.helpOpen = true end
    if b("Uložit hru") then G.Save(); log("Hra uložena.", "#e9c46a"); G.menuOpen = false end
    if b("Nastavení") then options.open = true end
    if not coop.Active() then
        if b("Otevřít hru pro přítele") then if coop.Host() then G.menuOpen = false end end
    elseif coop.IsHost() then
        if b("Ukončit hru s přítelem") then coop.Leave(); log("Hra pro přítele je zavřená.", "#e9c46a") end
    else
        if b("Odpojit se (zpět do menu)") then G.ToMenu() end
    end
    if b("Hlavní menu (uloží)") then G.ToMenu() end
    if b("Ukončit hru (uloží)") then G.Save(); game.quit() end
end

function on_gui()
    if G.mode == "menu" then
        local r
        if creator.screen == "coop" then
            ui.vignette(0.45)
            r = coop.DrawMenu(creator.Button)
            if r and r.action == "back" then creator.screen = "main"; r = nil end
            if r and r.action == "host" then G.StartGame(r.char); coop.Host(); r = nil end
        else
            r = creator.Draw()
        end
        options.Draw()
        if r then
            if r.action == "play" then G.StartGame(r.char)
            elseif r.action == "coop" then creator.screen = "coop"
            elseif r.action == "options" then options.open = true
            elseif r.action == "quit" then game.quit() end
        end
        return
    end
    if G.mode ~= "play" or G.noHud then return end
    local e = env()
    local w = G.weather or {}
    -- spoluhráč je na statku hostitele (jeho město)
    local city = creator.CityById(coop.IsClient() and coop.hostChar and coop.hostChar.city or G.char.city)
    local prompt = nil
    local status, stuck
    if vehicles.driving then
        status, stuck = vehicles.Status()
        local t = vehicles.driving
        if not overlay() then
            if t.k.horse then
                if math.abs(t.v) < 0.5 then prompt = "[E] Sesednout" end
            elseif t.k.fuelCap and (t.fuel or 1) <= 0 then prompt = string.format("Došla nafta – [T] dovoz kanystru %d l za %s",
                town.RESCUE_LITRES, items.Money(town.RESCUE_PRICE))
            elseif t.k.fuelCap and town.NearPump(t) and math.abs(t.v) < 0.5 and town.RefuelCost(t) > 0.5 then
                local l, c = town.RefuelCost(t)
                prompt = string.format("[F] Natankovat %.0f l nafty za %s", l, items.Money(c))
            elseif (t.sink or 0) > 0.12 then prompt = string.format("Uvízl jsi v blátě – vytáhni ho traktorem na laně, nebo [T] odtah za %s", items.Money(dealer.TOW_PRICE))
            elseif vehicles.NearHitch(t) then prompt = "[H] Zapojit: " .. vehicles.NearHitch(t).k.name
            elseif t.k.fuelCap and build.NearTank(t) and math.abs(t.v) < 0.5 then
                prompt = string.format("[F] Natankovat z vlastní nádrže (%.0f l)", build.diesel)
            elseif t.hitch and t.hitch.kind == "trailer" and (t.hitch.bales or 0) > 0 and straw.NearStack(t.hitch) then
                prompt = string.format("[U] Složit %d balíků do stohu", t.hitch.bales)
            elseif t.hitch and t.hitch.kind == "trailer" and (t.hitch.bales or 0) < straw.TRAILER_MAX and #straw.NearBales(t.hitch) > 0 then
                prompt = string.format("[U] Naložit balíky slámy (v dosahu %d, na vleku %d / %d)", #straw.NearBales(t.hitch),
                    t.hitch.bales or 0, straw.TRAILER_MAX)
            elseif t.hitch and t.hitch.k.manureCap and soil.Near(t.hitch) and (t.hitch.manure or 0) < t.hitch.k.manureCap - 1 then
                prompt = string.format("[U] Naložit hnůj (na hnojišti %.1f t, v rozmetadle %.1f / %.0f t)", soil.manure / 1000,
                    (t.hitch.manure or 0) / 1000, t.hitch.k.manureCap / 1000)
            elseif build.NearIntake(t) then prompt = string.format("[U] Vysypat %.0f kg obilí do vlastního skladu", build.NearIntake(t).grain or 0)
            elseif rail.NearIntake(t) then prompt = string.format("[U] Vysypat %.0f kg obilí do sila", rail.NearIntake(t).grain or 0)
            elseif t.k.combine and (t.grain or 0) > 1 and vehicles.UnloadTarget(t) then prompt = "[U] Přesypat obilí na " .. vehicles.UnloadTarget(t).k.name:lower()
            elseif t.k.combine and (t.grain or 0) > 1 and G.NearShop(t) then prompt = "[U] Prodat obilí výkupně"
            elseif t.k.combine and not t.lowered and crops.At(t.x, t.z) then prompt = "[L] Spustit lištu"
            elseif t.implement and t.implement.k.work == "bale" and not t.implement.lowered and crops.At(t.x, t.z) then
                prompt = "[L] Spustit lis"
            elseif t.implement and t.implement.k.work == "spread" and not t.implement.lowered and crops.At(t.x, t.z) then
                prompt = string.format("[L] Spustit rozmetadlo (hnůj %.1f t)", (t.implement.manure or 0) / 1000)
            elseif t.implement and t.implement.k.work and not t.implement.lowered and crops.At(t.x, t.z) then
                prompt = "[L] Spustit " .. t.implement.k.label .. (t.implement.kind == "seeder" and "  ·  [C] osivo: " .. crops.CROPS[crops.seedCrop].short or "")
            elseif t.mower and not t.mower.lowered and world.MeadowAt(t.x, t.z) then prompt = "[L] Spustit žací lišty"
            elseif math.abs(t.v) < 0.5 then prompt = "[E] Vystoupit" end
        end
    elseif not overlay() then prompt = interaction() end
    if not prompt and not overlay() and not vehicles.driving then
        local id = inventory.Selected()
        if id == "pitchfork" and farm.NearSwath(2.2) then prompt = "[Levé tlačítko] Nabrat vidlemi" end
        if id == "scythe" and world.MeadowAt(player.Pos()) and not G.working then prompt = "[Drž levé tlačítko] Sekat" end
    end
    local name = world.Layout.buildings[4]
    ui.world_label(name.x, world.buildings.shop.y + 4.6, name.z, name.name, { size = 20, color = "#f1ede2", max_distance = 90 })
    for _, id in ipairs({ "bank", "dealer" }) do
        local b = world.buildings[id]
        if b then ui.world_label(b.x, b.y + (id == "bank" and 7.6 or 7.4), b.z, b.def.name, { size = 20, color = "#f1ede2", max_distance = 110 }) end
    end
    hud.Draw({ money = G.money, day = G.day, tod = e.time_of_day or 12, season = seasons.HudText(G.day, e.time_of_day or 12, w), weatherText = weatherText(w),
               needs = needs, place = string.format("Statek u města %s (%s)", city.name, city.country), prompt = prompt,
               fp = player.cam.fp, carry = farm.CarryKg(), barrow = farm.barrow and farm.barrow.held and farm.BarrowLoad() or nil })
    if status then
        local sw, sh = ui.screen()
        ui.text(sw / 2, sh - 236, status, { align = "center", size = 24, color = stuck and "#ffb27a" or "#e9f0dc", shadow = true })
    end
    inventory.DrawBar()
    inventory.Draw()
    if hud.mapOpen then local x, _, z = player.Pos(); hud.DrawMap(world.Layout, x, z, player.facing) end
    npc.DrawLabels()
    npc.DrawJobs()
    shop.Draw()
    npc.DrawTalk(w, G.temp)
    npc.DrawPub()
    town.DrawLabels()
    town.DrawMarket(G.day, e.time_of_day or 12)
    town.DrawCafe()
    rail.DrawLabels()
    rail.Draw(G.day, e.time_of_day or 12)
    build.DrawLabels()
    build.Draw(G.day, rail, europe)
    build.DrawPlace()
    dairy.Draw(G.AbsHours())
    orchard.Draw(G.AbsHours())
    if not overlay() and not vehicles.driving then
        local line = story.HudLine(G.StoryCtx())
        if line then
            local sw = ui.screen()
            ui.text(sw / 2, 18, line, { align = "center", size = 21, color = "#f1e3b0", shadow = true })
        end
    end
    -- po startu nejdřív úvodní průvodce, dopisy (notář, děda) až po jeho zavření – okna se nepřekrývají
    if not guide.welcome then story.Draw(G.StoryCtx()) end
    if not overlay() then guide.DrawTip() end
    guide.Draw(G.char and G.char.name)
    if not overlay() then goals.DrawToast() end
    goals.Draw(G.GoalsCtx())
    bank.Draw()
    dealer.Draw()
    coop.DrawLabels()
    coop.DrawChat()
    if G.menuOpen and not options.open then pauseMenu() end
    options.Draw()
end
