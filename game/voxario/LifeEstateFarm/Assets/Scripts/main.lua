-- Life Estate Farm – fotorealistický simulátor venkovského života (Voxario Studio Engine ≥ 1.42).
-- Etapa 1: hlavní menu, tvorba a ukládání postav, statek s interiérem, louka, sečení kosou, schnutí sena,
-- vidle, kolečko, stodola, výkupna s obchodem, hlad / žízeň / energie, akční lišta s inventářem,
-- kamera z první i třetí osoby, plné nastavení grafiky (DLSS / FSR / RT), zvuku a ovládání.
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
local function addMoney(v) G.money = math.max(0, G.money + v) end
shop.Bind(getMoney, addMoney, log)

-- ------------------------------------------------------------------ nářadí v ruce
local function updateHeld()
    local id = inventory.Selected()
    local d = id and items.Defs[id]
    local want = d and d.model or nil
    if want == G.heldModel then return end
    if G.held then entity.destroy(G.held); G.held = nil end
    G.heldModel = want
    if want and player.view then
        G.held = _G.world.spawn(want, 0, 0, 0, { fit = d.fit, name = d.name })
        entity.attach(G.held, player.view, "handslot.r")
        entity.set_position(G.held, 0, 0, 0)
        -- násada podél předloktí, kov nahoře před tělem
        entity.set_rotation(G.held, 0, 90, 75)
    end
end

-- ------------------------------------------------------------------ ukládání
local function saveKey() return "lef.save." .. (G.char and G.char.id or "test") end

function G.Save()
    if not G.char or G.mode ~= "play" then return end
    local x, _, z = player.Pos()
    local e = env()
    settings.set(saveKey(), { v = 1, money = G.money, day = G.day, tod = e.time_of_day or 8, x = x, z = z, yaw = player.facing,
        fp = player.cam.fp, inv = inventory.Serialize(), needs = needs.Serialize(), farm = farm.Serialize() })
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
    anim.play(G.keeper, "Idle", 0, true)
end

function G.StartGame(char)
    G.char = char
    creator.HidePreview()
    local data = settings.get(saveKey())
    local L = world.Layout
    if type(data) == "table" and data.v then
        G.money, G.day = tonumber(data.money) or 250, tonumber(data.day) or 1
        player.Create(char, data.x or L.spawn.x, data.z or L.spawn.z, data.yaw or L.spawn.yaw)
        inventory.Deserialize(data.inv)
        needs.Deserialize(data.needs)
        farm.Deserialize(data.farm, shedSpot())
        _G.world.environment({ time_of_day = data.tod or 8 })
        if data.fp and not player.cam.fp then player.ToggleView() end
        log("Hra načtena. Vítej zpátky, " .. char.name .. ".", "#e9c46a")
    else
        G.money, G.day = 250, 1
        player.Create(char, L.spawn.x, L.spawn.z, L.spawn.yaw)
        inventory.Reset({ { "scythe", 1 }, { "pitchfork", 1 }, { "bread", 2 }, { "water", 2 } })
        needs.Reset()
        farm.Deserialize(nil, shedSpot())
        _G.world.environment({ time_of_day = 7.5 })
        if options.s.fp then player.ToggleView() end
        local city = creator.CityById(char.city)
        log(string.format("Vítej na statku u města %s, %s. Máš 250 €, kosu, vidle a kolečko v kůlně.", city.name, char.name), "#e9c46a")
        log("Louka je za kůlnou. Vezmi kosu (1), drž levé tlačítko a seč.", "#cfe3b8")
    end
    spawnShopkeeper()
    G.mode = "play"
    G.lastTod = env().time_of_day
    G.heldModel = nil
    updateHeld()
end

function G.ToMenu()
    G.Save()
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
    if farm.InBarn() then
        local carry = farm.CarryKg() + (farm.NearBarrow(5) and farm.BarrowLoad() or 0)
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
        return "[E] Spát do rána (uloží hru)", function()
            local e = env()
            local tod = e.time_of_day or 22
            local hours = (24 - tod) + 6
            if tod < 6 then hours = 6 - tod else G.day = G.day + 1 end
            needs.Sleep(hours)
            farm.Advance(hours, _G.world.weather())
            _G.world.environment({ time_of_day = 6.0 })
            G.lastTod = 6.0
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
                swingT = 1.15
                player.Action("2H_Melee_Attack_Slice", 1.1, 0.75)
                timer.after(0.45, function()
                    local kg, onMeadow = farm.Swing()
                    if not onMeadow and not G.warnedMeadow then
                        G.warnedMeadow = true
                        log("Seno se dělá na loukách (mapa M). Tady jen zkrátíš trávník.", "#cfe3b8")
                    end
                end)
            end
        else
            if swingT > 0 then farm.Flush(player.facing - 90) end
            swingT = 0
        end
    elseif id == "pitchfork" then
        if input.pressed("Mouse1") then
            player.Action("2H_Melee_Attack_Stab", 0.9, 0.9)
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
    if G.noWeather or game.time() < nextWeather then return end
    nextWeather = game.time() + 240 + math.random() * 240
    local r = math.random()
    if r < 0.55 then _G.world.weather({ rain = 0, storm = 0, wind = 0.2 }); _G.world.environment({ clouds = 0.3 + math.random() * 0.2 })
    elseif r < 0.8 then _G.world.weather({ rain = 0, storm = 0, wind = 0.45 }); _G.world.environment({ clouds = 0.75 })
    elseif r < 0.95 then _G.world.weather({ rain = 0.7, storm = 0, wind = 0.45 }); _G.world.environment({ clouds = 0.9 })
    else _G.world.weather({ rain = 1, storm = 1, wind = 0.85 }); _G.world.environment({ clouds = 1.0 }) end
end

local function weatherText(w)
    local rain = w.rain_now or 0
    if (w.lightning or 0) > 0 and rain > 0.6 then return "Bouřka" end
    if rain > 0.5 then return "Déšť" elseif rain > 0.1 then return "Mrholení" end
    if (w.wetness or 0) > 0.3 then return "Po dešti – mokrá tráva" end
    return "Jasno, sucho"
end

local function advanceTime()
    local tod = env().time_of_day or 12
    local last = G.lastTod or tod
    local d = tod - last
    if d < -12 then d = d + 24; G.day = G.day + 1; log("Nový den: " .. G.day, "#e9c46a") end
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
        player.Action("2H_Melee_Attack_Slice", 1.1, 0.75)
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
    G.Save()
    local ok = settings.get("lef.save.selftest")
    game.log(ok and "SELFTEST uložení OK" or "SELFTEST uložení CHYBA")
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
    if game.selftest() then timer.start(Selftest); return end
    nextWeather = game.time() + 300
end

local function overlay()
    return G.menuOpen or options.open or shop.open or inventory.open or hud.mapOpen
end

function on_update(dt)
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
    local typing = ui.wants_keyboard()
    if not typing then
        if input.pressed("Escape") then
            if shop.open then shop.open = false
            elseif options.open then options.open = false
            elseif inventory.open then inventory.open = false
            elseif hud.mapOpen then hud.mapOpen = false
            else G.menuOpen = not G.menuOpen end
        end
        if not G.menuOpen and not options.open and not shop.open then
            if input.pressed("I") or input.pressed("Tab") then inventory.Toggle() end
            if input.pressed("M") then hud.mapOpen = not hud.mapOpen end
            if input.pressed("O") then options.Toggle() end
        end
    end
    local free = not overlay()
    player.inputEnabled = free and not typing
    if free then
        inventory.HandleKeys()
        if input.pressed("V") then player.ToggleView() end
        if input.pressed("E") then
            local _, fn = interaction()
            if fn then fn() end
        end
        useItem(dt)
    end
    updateHeld()
    -- klouzání: mokrá tráva po dešti, bláto u řeky a na polních cestách
    local wet = w.wetness or 0
    local grip = 14 - wet * 9
    player.slow = needs.Fitness()
    player.drunk = math.min(1, needs.alcohol * 0.8)
    player.Update(dt, { heavy = farm.barrow and farm.barrow.held, walk = G.working, grip = grip, carry = farm.CarryKg() > 8,
                        faceCamera = G.working })
    if input.lock_mouse then input.lock_mouse(free and not G.noLook) end
    if not G.freeCam then player.UpdateCamera(dt, free and not G.noLook) end
    if game.camera_fov then game.camera_fov(player.cam.fp and options.s.fov_fp or options.s.fov) end
    farm.Update(dt, hours, w)
    needs.Update(hours, G.working)
    weatherCycle()
    -- automatické uložení každé 2 herní hodiny
    G.saveAcc = (G.saveAcc or 0) + hours
    if G.saveAcc > 2 then G.saveAcc = 0; G.Save() end
    G.tod = tod
    G.weather = w
end

local SEASONS = { "Zima", "Zima", "Jaro", "Jaro", "Jaro", "Léto", "Léto", "Léto", "Podzim", "Podzim", "Podzim", "Zima" }

local function pauseMenu()
    local sw, sh = ui.screen()
    ui.fade(0.55, "#000000")
    local w, h = 460, 470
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
    if b("Uložit hru") then G.Save(); log("Hra uložena.", "#e9c46a"); G.menuOpen = false end
    if b("Nastavení") then options.open = true end
    if b("Hlavní menu (uloží)") then G.ToMenu() end
    if b("Ukončit hru (uloží)") then G.Save(); game.quit() end
end

function on_gui()
    if G.mode == "menu" then
        local r = creator.Draw()
        options.Draw()
        if r then
            if r.action == "play" then G.StartGame(r.char)
            elseif r.action == "options" then options.open = true
            elseif r.action == "quit" then game.quit() end
        end
        return
    end
    if G.mode ~= "play" then return end
    local e = env()
    local w = G.weather or {}
    local city = creator.CityById(G.char.city)
    local prompt = nil
    if not overlay() then prompt = interaction() end
    if not prompt and not overlay() then
        local id = inventory.Selected()
        if id == "pitchfork" and farm.NearSwath(2.2) then prompt = "[Levé tlačítko] Nabrat vidlemi" end
        if id == "scythe" and world.MeadowAt(player.Pos()) and not G.working then prompt = "[Drž levé tlačítko] Sekat" end
    end
    local name = world.Layout.buildings[4]
    ui.world_label(name.x, world.buildings.shop.y + 4.6, name.z, name.name, { size = 20, color = "#f1ede2", max_distance = 90 })
    hud.Draw({ money = G.money, day = G.day, tod = e.time_of_day or 12, season = SEASONS[6], weatherText = weatherText(w),
               needs = needs, place = string.format("Statek u města %s (%s)", city.name, city.country), prompt = prompt,
               fp = player.cam.fp, carry = farm.CarryKg(), barrow = farm.barrow and farm.barrow.held and farm.BarrowLoad() or nil })
    inventory.DrawBar()
    inventory.Draw()
    if hud.mapOpen then local x, _, z = player.Pos(); hud.DrawMap(world.Layout, x, z, player.facing) end
    shop.Draw()
    if G.menuOpen and not options.open then pauseMenu() end
    options.Draw()
end
