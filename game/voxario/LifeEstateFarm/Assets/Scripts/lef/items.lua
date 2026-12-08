-- Předměty Life Estate Farm: nářadí, plodiny, jídlo a pití (ceny v eurech).
--   kind: tool (v ruce, levé tlačítko = práce), food / drink (levé tlačítko = sníst / vypít), crop (prodej)
local M = {}

M.Defs = {
    scythe = { name = "Kosa", kind = "tool", model = "Models/tools/scythe.glb", fit = 1.65, stack = 1, price = 45,
               desc = "Ruční sečení trávy. Drž levé tlačítko a pomalu jdi vpřed – za tebou zůstává řádek posečené trávy." },
    pitchfork = { name = "Vidle", kind = "tool", model = "Models/tools/pitchfork.glb", fit = 1.5, stack = 1, price = 30,
                  desc = "Nabírání sena a trávy z řádků. U kolečka nakládají rovnou do něj." },
    wheelbarrow = { name = "Kolečko", kind = "tool", stack = 1, price = 80,
                    desc = "Stojí v kůlně. [E] u kolečka = vzít / položit. Uveze až 80 kg sena." },
    rope = { name = "Tažné lano", kind = "tool", stack = 1, price = 45,
             desc = "Ocelové lano 7 m. Ve stroji stiskni H u uvízlého stroje – traktor ho vytáhne z bláta." },
    hay = { name = "Seno", kind = "crop", unit = "kg", stack = 25, price = 0.18, sell = 0.14,
            desc = "Suchá tráva. Prodej ve výkupně nebo krmivo pro zvířata." },
    grass = { name = "Čerstvá tráva", kind = "crop", unit = "kg", stack = 25, price = 0.06, sell = 0.04,
              desc = "Posečená, ještě neusušená tráva. Nech ji na louce uschnout (za sucha pár hodin)." },
    egg = { name = "Vejce", kind = "crop", unit = "ks", stack = 30, price = 0.3, sell = 0.16,
            desc = "Čerstvá vejce z vlastního kurníku. Výkupna je vezme do obchodu." },
    milk = { name = "Kravské mléko", kind = "crop", unit = "l", stack = 40, price = 0.9, sell = 0.42,
             desc = "Čerstvě nadojené mléko. Výkupna ho vykoupí do mlékárny." },
    goat_milk = { name = "Kozí mléko", kind = "crop", unit = "l", stack = 20, price = 2.0, sell = 1.1,
                  desc = "Kozí mléko – ve výkupně se prodá dráž než kravské." },
    wool = { name = "Ovčí vlna", kind = "crop", unit = "kg", stack = 20, price = 4.0, sell = 2.4,
             desc = "Ostříhaná vlna. Prodej ve výkupně." },
    -- mléčnice (etapa 16)
    cheese = { name = "Sýr", kind = "crop", unit = "kg", stack = 20, price = 9.0, sell = 6.5,
               desc = "Zrající sýr z vlastní mléčnice. Nejlépe se prodá ve stánku u silnice." },
    goat_cheese = { name = "Kozí sýr", kind = "crop", unit = "kg", stack = 10, price = 15.0, sell = 11.0,
                    desc = "Měkký kozí sýr z mléčnice – nejdražší z výrobků." },
    butter = { name = "Máslo", kind = "crop", unit = "kg", stack = 10, price = 12.0, sell = 9.5,
               desc = "Čerstvě stlučené máslo z máselnice." },
    curd = { name = "Tvaroh", kind = "crop", unit = "kg", stack = 20, price = 4.0, sell = 2.8,
             desc = "Měkký tvaroh z kravského mléka." },
    wheat = { name = "Pšenice", kind = "crop", unit = "kg", stack = 50, price = 0.28, sell = 0.21,
              desc = "Potravinářská pšenice z vlastního pole. Výkupna ji vezme z vleku nebo rovnou z kombajnu." },
    barley = { name = "Ječmen", kind = "crop", unit = "kg", stack = 50, price = 0.25, sell = 0.19,
               desc = "Sladovnický ječmen. Výkupna ho vezme z vleku nebo rovnou z kombajnu." },
    rapeseed = { name = "Řepka", kind = "crop", unit = "kg", stack = 50, price = 0.55, sell = 0.42,
                 desc = "Semeno řepky olejky – nejdražší z obilnin, ale výnos z hektaru je menší." },
    bread = { name = "Chléb", kind = "food", stack = 10, price = 2.2, hunger = 30, desc = "Čerstvý venkovský chléb." },
    sausage = { name = "Klobása", kind = "food", stack = 10, price = 3.5, hunger = 40, thirst = -5, desc = "Uzená klobása." },
    apple = { name = "Jablko", kind = "food", unit = "ks", stack = 20, price = 0.6, sell = 0.06, hunger = 10, thirst = 6,
              desc = "Jablko z místního sadu." },
    -- ovocný sad (etapa 17)
    plum = { name = "Švestky", kind = "crop", unit = "kg", stack = 20, price = 1.2, sell = 0.4,
             desc = "Zralé modré švestky z vlastního sadu." },
    juice = { name = "Jablečný mošt", kind = "drink", unit = "l", stack = 30, price = 2.0, sell = 0.95, thirst = 35, energy = 4,
              desc = "Čerstvě vylisovaný mošt z vlastních jablek." },
    jam = { name = "Švestková povidla", kind = "food", unit = "ks", stack = 24, price = 4.5, sell = 2.4, hunger = 15,
            desc = "Sklenice domácích povidel vařených v měděném kotli." },
    sandwich = { name = "Bageta", kind = "food", stack = 10, price = 3.9, hunger = 45, desc = "Bageta se šunkou a sýrem." },
    chips = { name = "Chipsy", kind = "food", stack = 10, price = 1.8, hunger = 12, thirst = -8, desc = "Slaný snack." },
    water = { name = "Voda", kind = "drink", stack = 10, price = 0.9, thirst = 40, desc = "Láhev neperlivé vody 1,5 l." },
    cola = { name = "Limonáda", kind = "drink", stack = 10, price = 1.6, thirst = 30, energy = 8, desc = "Sladká limonáda." },
    coffee = { name = "Káva v plechovce", kind = "drink", stack = 10, price = 2.1, thirst = 15, energy = 25, desc = "Dodá energii." },
    beer = { name = "Pivo", kind = "drink", stack = 10, price = 1.5, thirst = 25, alcohol = 0.22, desc = "Plzeňský ležák. S alkoholem nejezdi." },
    wine = { name = "Víno", kind = "drink", stack = 5, price = 6.5, thirst = 10, alcohol = 0.45, desc = "Láhev červeného." },
    -- hospoda U Lípy (na místě)
    tap_beer = { name = "Točené pivo 0,5 l", kind = "drink", stack = 1, price = 1.9, thirst = 30, alcohol = 0.22,
                 desc = "Desítka z pípy, s pěnou jak smetana." },
    tap_lemonade = { name = "Točená limonáda 0,5 l", kind = "drink", stack = 1, price = 1.5, thirst = 35, energy = 6,
                     desc = "Bylinná limonáda z pípy." },
    slivovice = { name = "Slivovice 0,04 l", kind = "drink", stack = 1, price = 1.7, thirst = 0, alcohol = 0.3,
                  desc = "Domácí ze švestek od Svobodů." },
    goulash = { name = "Guláš s knedlíkem", kind = "food", stack = 1, price = 6.8, hunger = 65, thirst = -8,
                desc = "Hovězí guláš, šest knedlíků, cibulka." },
    toast = { name = "Topinka s česnekem", kind = "food", stack = 1, price = 2.4, hunger = 22, desc = "Smažená na sádle." },
    pickled_sausage = { name = "Utopenec", kind = "food", stack = 1, price = 2.8, hunger = 25, thirst = -5,
                        desc = "Nakládaný špekáček s cibulí a chlebem." },
    espresso = { name = "Espresso", kind = "drink", stack = 1, price = 1.9, thirst = 4, energy = 30,
                 desc = "Silná káva z kavárny U Kašny." },
    cappuccino = { name = "Cappuccino", kind = "drink", stack = 1, price = 2.6, thirst = 10, energy = 24, hunger = 4,
                   desc = "Káva s napěněným mlékem." },
    vetrnik = { name = "Větrník", kind = "food", stack = 1, price = 2.2, hunger = 18, energy = 8, desc = "Velký větrník s karamelem." },
    kolac = { name = "Domácí koláč", kind = "food", stack = 1, price = 1.4, hunger = 14, desc = "Tvarohový koláč s povidly." },
    cigarettes = { name = "Cigarety", kind = "smoke", stack = 20, price = 7.0, stress = -25, uses = 20,
                   desc = "Krabička cigaret (20 ks). Kouření škodí zdraví." },
}

-- pořadí zboží v obchodě
M.Shop = { "bread", "sausage", "apple", "sandwich", "chips", "water", "cola", "coffee", "beer", "wine", "cigarettes" }

function M.Name(id) return (M.Defs[id] or {}).name or id end

-- Peníze se ve hře vedou v eurech; zobrazují se v měně z nastavení (výchozí Kč, kurz pevný).
M.RATE = { CZK = 25.0, EUR = 1.0 }
M.currency = "CZK"

function M.Money(v)
    v = (v or 0) * (M.RATE[M.currency] or 1)
    local neg = v < 0
    local s = string.format("%.2f", math.abs(v))
    local int, frac = s:match("^(%d+)%.(%d+)$")
    int = int:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
    if M.currency == "CZK" then
        -- koruny: větší částky bez haléřů, drobné (ceny za kg) s haléři
        if math.abs(v) >= 100 or frac == "00" then return (neg and "−" or "") .. int .. " Kč" end
        return (neg and "−" or "") .. int .. "," .. frac .. " Kč"
    end
    return (neg and "−" or "") .. int .. "," .. frac .. " €"
end

return M
