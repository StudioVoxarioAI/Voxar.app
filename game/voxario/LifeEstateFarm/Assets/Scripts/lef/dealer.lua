-- Prodejna a servis zemědělských strojů (etapa 2) a autosalon (etapa 3): nákup strojů a aut bez značek,
-- přívěsy, výkup ojetých (60 % ceny),
-- tažné lano a odtahová služba pro stroj uvízlý v blátě. Nové stroje stojí na betonové ploše před halou.
local items = require("lef.items")
local inventory = require("lef.inventory")
local world = require("lef.world")
local vehicles = require("lef.vehicles")
local M = { open = false }
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"
M.SELL_BACK = 0.6
M.TOW_PRICE = 140
M.ORDER = { "tractor", "trailer", "mower", "plough", "seeder", "spreader", "baler", "combine" }
M.CARS = { "hatchback", "crossover", "estate", "suv", "pickup", "van", "car_trailer" }
M.INFO = {
    tractor = "Kolový traktor 45 k s kabinou. Tahá vlek a žací stroj, na laně vytáhne uvízlý stroj. Na mokrém poli a v hlíně " ..
              "prokluzuje – jezdi po cestách, nebo počkej, až půda vyschne.",
    trailer = "Dvounápravový vlek na seno, nosnost 1 500 kg. Nakládá se vidlemi z řádků, vykládá ve stodole nebo prodává ve výkupně.",
    mower = "Nesený diskový žací stroj, záběr 2,4 m. Zapoj ho za traktor (H), spusť (L) a jeď pomalu po louce.",
    plough = "Nesený otočný pluh, pět radlic, záběr 3 m. Zapoj za traktor (H), na vlastním poli spusť (L) a jeď do 11 km/h. " ..
             "Zorané pole se pak oseje secím strojem.",
    seeder = "Nesený secí stroj, záběr 3,6 m. Osivo (C) vybereš v traktoru, platí se při setí. Seje jen na zorané pole a jen v čas setí.",
    baler = "Svinovací lis s pevnou komorou a sběračem 2,2 m. Po žních pšenice a ječmene zůstane na strništi řádek slámy – " ..
            "lis ho sebere (L) a každých 280 kg vyhodí kulatý balík. Balíky nalož na vlek (U) a slož do stohu u stodoly.",
    spreader = "Tandemové rozmetadlo hnoje 6 t se dvěma svislými válci, záběr 8 m. Zapoj za traktor (H), naložíš ho u hnojiště " ..
               "za stodolou (U) a na poli spustíš (L). Pohnojená buňka dá o 20 % víc a vrací půdě úrodnost.",
    combine = "Samojízdný kombajn s obilní lištou 4,5 m a zásobníkem 6 t. L spustí lištu, U přesype obilí na vlek, " ..
              "u výkupny ho rovnou prodá. Bez kombajnu si sklizeň objednáš v bance u firmy (vezme 25 %).",
    hatchback = "Levné a praktické městské auto, 5 dveří, velký kufr a tažné zařízení. Po silnici rychlé, " ..
                "mimo cestu jen opatrně – na mokré louce uvízne.",
    crossover = "Malý crossover s vyšší světlostí, plastovými lemy a střešními ližinami. Polní cestu zvládne lépe než hatchback.",
    estate = "Prostorné rodinné kombi s velkým kufrem a tažným zařízením. Nejpohodlnější na dlouhé cesty do města.",
    suv = "Kompaktní SUV s pohonem všech kol a vyšší světlostí. Zvládne polní cesty i suchou louku.",
    pickup = "Pick-up 4x4 s dvojkabinou a korbou na 900 kg sena. Utáhne i vlek na seno za traktor.",
    van = "Dodávka s vysokou střechou a velkým nákladovým prostorem. Jen na silnice a zpevněné cesty.",
    car_trailer = "Jednonápravový přívěs za auto, nosnost 750 kg. Zapoj ho (H) couvnutím tažným zařízením k oji.",
}

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

-- volné místo na odstavné ploše před halou (místní souřadnice prodejny, řada strojů vedle sebe)
local SLOTS = { { -9, 15 }, { -3, 15 }, { 3, 15 }, { 9, 15 }, { -9, 9.5 }, { -3, 9.5 }, { 3, 9.5 }, { 9, 9.5 },
                { -12, 20.5 }, { -4, 20.5 }, { 4, 20.5 }, { 12, 20.5 } }
function M.FreeSpot()
    for _, s in ipairs(SLOTS) do
        local x, z, b = world.ToWorld("dealer", s[1], s[2])
        local free = true
        for _, v in ipairs(vehicles.list) do
            local dx, dz = v.x - x, v.z - z
            if dx * dx + dz * dz < 4.5 * 4.5 then free = false; break end
        end
        if free then return x, z, b.yaw end
    end
    local x, z, b = world.ToWorld("dealer", 0, 18)
    return x, z, b.yaw
end

function M.Buy(kind)
    local k = vehicles.Kinds[kind]
    if M.getMoney() < k.price then M.log("Na " .. k.name .. " nemáš peníze (" .. items.Money(k.price) .. "). Zkus úvěr v bance.", "#ffb27a"); return end
    local x, z, yaw = M.FreeSpot()
    M.addMoney(-k.price)
    vehicles.Spawn(kind, x, z, yaw)
    M.log(string.format("Koupeno: %s za %s. Stojí na ploše před prodejnou.", k.name, items.Money(k.price)), ACCENT)
end

function M.Sell(v)
    if vehicles.driving == v then M.log("Nejdřív vystup."); return end
    if v.towedBy then v.towedBy.hitch = nil; if v.towedBy.mower == v then v.towedBy.mower = nil end
        if v.towedBy.implement == v then v.towedBy.implement = nil end end
    if v.hitch then v.hitch.towedBy = nil end
    if v.towing then vehicles.DetachRope(v) end
    if v.towBy then vehicles.DetachRope(v.towBy) end
    local pay = v.k.price * M.SELL_BACK
    vehicles.Remove(v)
    M.addMoney(pay)
    M.log(string.format("Prodáno: %s za %s.", v.k.name, items.Money(pay)), ACCENT)
end

-- uvízlé stroje (zabořené v blátě)
function M.Stuck()
    local out = {}
    for _, v in ipairs(vehicles.list) do if (v.sink or 0) > 0.12 then out[#out + 1] = v end end
    return out
end

-- odtahová služba: vytáhne všechny uvízlé stroje a odveze je na plochu před prodejnou
function M.Tow()
    local list = M.Stuck()
    if #list == 0 then M.log("Žádný stroj neuvízl."); return end
    if M.getMoney() < M.TOW_PRICE then M.log("Odtah stojí " .. items.Money(M.TOW_PRICE) .. " – nemáš dost peněz.", "#ffb27a"); return end
    M.addMoney(-M.TOW_PRICE)
    for _, v in ipairs(list) do
        if vehicles.driving == v then vehicles.Exit(true) end
        local x, z, yaw = M.FreeSpot()
        v.sink, v.v, v.x, v.z, v.yaw = 0, 0, x, z, yaw
        vehicles.Place(v)
        if v.hitch then v.hitch.x, v.hitch.z, v.hitch.yaw = x - 4, z, yaw; vehicles.Place(v.hitch) end
    end
    M.log(string.format("Odtahová služba odvezla %d stroj(e) před prodejnu za %s.", #list, items.Money(M.TOW_PRICE)), ACCENT)
end

function M.Draw()
    if not M.open then return end
    local sw, sh = ui.screen()
    local w, h = 900, 720
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Stroje##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label("Stroje a auta – prodej a servis", ACCENT); ui.pop_font()
        ui.label("Peníze: " .. items.Money(M.getMoney()), TEXT)
        if ui.begin_tabs("##dealer") then
            if ui.tab("Nové stroje") then
                if ui.begin_list("##new", -1, 470) then
                    for _, kind in ipairs(M.ORDER) do
                        local k = vehicles.Kinds[kind]
                        ui.label(k.name, TEXT); ui.same_line(); ui.label("  " .. items.Money(k.price), ACCENT)
                        ui.text_wrapped(M.INFO[kind], DIM)
                        if ui.button("Koupit##" .. kind, 180, 40) then M.Buy(kind) end
                        ui.separator()
                    end
                    local r = items.Defs.rope
                    ui.label(r.name, TEXT); ui.same_line(); ui.label("  " .. items.Money(r.price), ACCENT)
                    ui.text_wrapped(r.desc, DIM)
                    if ui.button("Koupit##rope", 180, 40) then
                        if M.getMoney() < r.price then M.log("Na to nemáš peníze.")
                        elseif inventory.Add("rope", 1) > 0 then M.log("Inventář je plný.")
                        else M.addMoney(-r.price); M.log("Koupeno: " .. r.name) end
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            if ui.tab("Auta a přívěsy") then
                if ui.begin_list("##cars", -1, 470) then
                    for _, kind in ipairs(M.CARS) do
                        local k = vehicles.Kinds[kind]
                        ui.label(k.name, TEXT); ui.same_line(); ui.label("  " .. items.Money(k.price), ACCENT)
                        ui.text_wrapped(M.INFO[kind], DIM)
                        if ui.button("Koupit##" .. kind, 180, 40) then M.Buy(kind) end
                        ui.separator()
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            if ui.tab("Výkup") then
                ui.text_wrapped(string.format("Ojeté stroje vykoupíme za %d %% ceny. Stroj nemusí stát u prodejny.", M.SELL_BACK * 100), DIM)
                if ui.begin_list("##own", -1, 440) then
                    if #vehicles.list == 0 then ui.label("Nemáš žádné stroje.", DIM) end
                    for i, v in ipairs(vehicles.list) do
                        ui.label(v.k.name, TEXT); ui.same_line(); ui.label("  " .. items.Money(v.k.price * M.SELL_BACK), ACCENT)
                        if ui.button("Prodat##v" .. i, 160, 38) then M.Sell(v); break end
                        ui.separator()
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            if ui.tab("Odtahová služba") then
                local st = M.Stuck()
                ui.text_wrapped("Uvízl ti stroj v blátě? Zkus ho vytáhnout druhým traktorem na laně (H). Jinak přijede odtahovka, " ..
                    "stroj vytáhne a odveze ho sem před prodejnu za " .. items.Money(M.TOW_PRICE) .. ".", DIM)
                ui.spacing()
                ui.label(#st > 0 and string.format("Uvízlé stroje: %d", #st) or "Žádný stroj neuvízl.", TEXT)
                if #st > 0 and ui.button("Objednat odtah (" .. items.Money(M.TOW_PRICE) .. ")", 380, 46) then M.Tow() end
                ui.end_tab()
            end
            ui.end_tabs()
        end
        if ui.button("Zavřít (Esc)", 200, 44) then M.open = false end
    end)
end

return M
