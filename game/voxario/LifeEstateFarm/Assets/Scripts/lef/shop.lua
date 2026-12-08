-- Výkupna a smíšené zboží u silnice: výkup sena a trávy (z náruče i z kolečka před obchodem) a prodej jídla,
-- pití, alkoholu a cigaret. Prodavačka stojí za pultem.
local items = require("lef.items")
local inventory = require("lef.inventory")
local farm = require("lef.farm")
local animals = require("lef.animals")
local M = { open = false, tab = 1, money = nil }
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"

function M.Toggle() M.open = not M.open end

-- hra předá peníze přes get/set (lef/main)
function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

local function sell(kind, fromBarrow)
    local d = items.Defs[kind]
    local kg = inventory.Count(kind)
    inventory.Remove(kind, kg)
    local c = fromBarrow and farm.NearContainer(16)
    if c then
        kg = kg + c.box[kind]
        c.box[kind] = 0
        if c.Changed then c.Changed() end
    end
    if kg <= 0.01 then return end
    local pay = kg * d.sell
    M.addMoney(pay)
    M.log(string.format("Prodáno %.1f %s (%s) za %s", kg, d.unit or "kg", d.name, items.Money(pay)))
end

-- obilí z vleku nebo rovnou ze zásobníku kombajnu (v = vůz s v.grain a v.grainKind)
function M.SellGrain(v, changed)
    local kg = v.grain or 0
    local d = items.Defs[v.grainKind or ""]
    if kg < 1 or not d then return 0 end
    local pay = kg * d.sell
    v.grain, v.grainKind = 0, nil
    if changed then changed() end
    M.addMoney(pay)
    M.log(string.format("Výkupna převzala %.0f kg (%s) za %s", kg, d.name:lower(), items.Money(pay)), ACCENT)
    return pay
end

function M.Draw()
    if not M.open then return end
    local sw, sh = ui.screen()
    local w, h = 820, 700
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Obchod##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label("Výkupna a smíšené zboží", ACCENT); ui.pop_font()
        ui.label("Peníze: " .. items.Money(M.getMoney()), TEXT)
        if ui.begin_tabs("##shop") then
            if ui.tab("Výkup") then
                local hay, grass = inventory.Count("hay"), inventory.Count("grass")
                local bh, bg = 0, 0
                local c = farm.NearContainer(16)
                if c then bh, bg = c.box.hay, c.box.grass end
                ui.text_wrapped("Seno vykupujeme za " .. items.Money(items.Defs.hay.sell) .. "/kg, čerstvou trávu za " ..
                    items.Money(items.Defs.grass.sell) .. "/kg. Kolečko nebo vlek nech stát u vchodu.", DIM)
                ui.spacing()
                ui.label(string.format("Seno: %.1f kg v náruči, %.1f kg v kolečku / na vleku", hay, bh), TEXT)
                if ui.button("Prodat seno (" .. items.Money((hay + bh) * items.Defs.hay.sell) .. ")", 420, 46) then sell("hay", true) end
                ui.spacing()
                ui.label(string.format("Tráva: %.1f kg v náruči, %.1f kg v kolečku / na vleku", grass, bg), TEXT)
                if ui.button("Prodat trávu (" .. items.Money((grass + bg) * items.Defs.grass.sell) .. ")", 420, 46) then sell("grass", true) end
                if c and (c.box.grain or 0) > 1 and items.Defs[c.box.grainKind or ""] then
                    local d = items.Defs[c.box.grainKind]
                    ui.spacing()
                    ui.label(string.format("%s na vleku: %.0f kg (%s/kg)", d.name, c.box.grain, items.Money(d.sell)), TEXT)
                    if ui.button("Prodat obilí (" .. items.Money(c.box.grain * d.sell) .. ")", 420, 46) then M.SellGrain(c.box, c.Changed) end
                end
                for _, id in ipairs({ "milk", "goat_milk", "wool", "egg", "cheese", "goat_cheese", "butter", "curd", "plum", "juice", "jam" }) do
                    local n = inventory.Count(id)
                    if n > 0.01 then
                        local d = items.Defs[id]
                        ui.spacing()
                        ui.label(string.format("%s: %.1f %s (%s/%s)", d.name, n, d.unit, items.Money(d.sell), d.unit), TEXT)
                        if ui.button("Prodat##" .. id, 420, 46) then sell(id) end
                    end
                end
                ui.end_tab()
            end
            if ui.tab("Stavebniny") then
                require("lef.build").DrawShopTab()
                ui.end_tab()
            end
            if ui.tab("Zvířata") then
                animals.DrawShopTab(TEXT, ACCENT, DIM)
                ui.end_tab()
            end
            if ui.tab("Potraviny a nápoje") then
                if ui.begin_list("##goods", -1, 470) then
                    for _, id in ipairs(items.Shop) do
                        local d = items.Defs[id]
                        ui.label(d.name, TEXT)
                        ui.same_line()
                        ui.label("  " .. items.Money(d.price), ACCENT)
                        ui.text_wrapped(d.desc or "", DIM)
                        local can = M.getMoney() >= d.price
                        if ui.button("Koupit##" .. id, 160, 38) then
                            if not can then M.log("Na to nemáš peníze.")
                            elseif inventory.Add(id, d.uses or 1) > 0 then M.log("Inventář je plný.")
                            else M.addMoney(-d.price); M.log("Koupeno: " .. d.name) end
                        end
                        ui.same_line()
                        if ui.button("5 ks##" .. id, 110, 38) then
                            local total = d.price * 5
                            if M.getMoney() < total then M.log("Na to nemáš peníze.")
                            else
                                local left = inventory.Add(id, 5 * (d.uses or 1))
                                local bought = 5 - math.ceil(left / (d.uses or 1))
                                M.addMoney(-d.price * bought)
                                M.log(string.format("Koupeno %d x %s", bought, d.name))
                            end
                        end
                        ui.separator()
                    end
                    ui.end_list()
                end
                ui.label("Alkohol a cigarety jen pro dospělé. S alkoholem nejezdi.", DIM)
                ui.end_tab()
            end
            ui.end_tabs()
        end
        if ui.button("Zavřít (Esc)", 200, 44) then M.open = false end
    end)
end

return M
