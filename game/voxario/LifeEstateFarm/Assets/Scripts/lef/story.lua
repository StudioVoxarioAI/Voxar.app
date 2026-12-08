-- Příběh: statek po dědovi Františkovi. Kapitoly s úkoly (deník [J]), dopisy od dědy, notáře a sousedů,
-- odměny. Úkoly se plní samy podle stavu hry (opravy, stavby, seno, pole, silo, vývoz).
local items = require("lef.items")

local M = { chapter = 1, letters = {}, flags = {}, open = false, popup = nil, done = false }
local TEXT, ACCENT, DIM, GOOD = "#e8efe0", "#e9c46a", "#9fb09a", "#8fd18a"

function M.Bind(getMoney, addMoney, log) M.getMoney, M.addMoney, M.log = getMoney, addMoney, log end

local function g(m, f) return (M.gender == "f") and f or m end

-- ------------------------------------------------------------------ dopisy
local LETTERS = {
    notar = function() return {
        from = "JUDr. Pavel Kratochvíl, notář v Kamenici",
        title = "Dědictví",
        text = g("Vážený pane", "Vážená paní") .. ",\n\n" ..
            "s lítostí Vám oznamuji, že Váš dědeček František " .. (M.surname or "") .. " zemřel ve věku 84 let. " ..
            "Podle jeho závěti " .. g("jste jediným dědicem", "jste jedinou dědičkou") .. " statku u Kamenice: obytný dům, " ..
            "stodola, kůlna a louky.\n\nUpozorňuji, že statek je poslední roky zanedbaný – střecha zatéká, okna jsou rozbitá " ..
            "a omítka opadává. V kuchyni na stole Vám dědeček nechal dopis.\n\nS úctou\nJUDr. Kratochvíl" }
    end,
    deda = function() return {
        from = "Děda František",
        title = "Dopis na kuchyňském stole",
        text = g("Milý vnuku", "Milá vnučko") .. ",\n\n" ..
            "jestli tohle čteš, statek je teď " .. g("tvůj", "tvůj") .. ". Vím, že vypadá smutně. Po babiččině smrti jsem " ..
            "na všechno zůstal sám a síly mi docházely. Nejdřív oprav střechu nad ložnicí – v obchodě v Lipové mají " ..
            "stavebniny, tašky a latě ti přivezou až na dvůr.\n\nKosu najdeš v kůlně a louky za domem dají dobré seno. " ..
            "Soused Josef Dvořák ti rád poradí, je to dobrý chlap.\n\nVěřím, že tu zase bude živo.\nTvůj děda" }
    end,
    josef = function() return {
        from = "Josef Dvořák, soused",
        title = "Lístek ve schránce",
        text = "Ahoj sousede" .. g("", "ko") .. ",\n\nviděl jsem tě na střeše – Franta by měl radost. Až budeš mít seno, " ..
            "ukládej ho do stodoly, ať nezmokne. A to okno v průčelí bys měl" .. g("", "a") .. " zasklít, než přijde zima. " ..
            "Kdyby něco, jsem v čísle 1.\n\nJosef" }
    end,
    babicka = function() return {
        from = "Z dědova deníku",
        title = "Stránka z deníku (1987)",
        text = "Marie dnes zase mluvila o skleníku. Rajčata a okurky celý rok, říká, a med od vlastních včel. " ..
            "Slíbil jsem jí, že ho postavím, až splatíme traktor. Nikdy jsem se k tomu nedostal.\n\n" ..
            "(Plány skleníku i ostatních staveb prodávají v obchodě – záložka Stavebniny. Postavíš je přes [B].)" }
    end,
    sklenik = function() return {
        from = "Věra Dvořáková",
        title = "Pozdrav od sousedky",
        text = "To je ale krásný skleník! Marie by plakala radostí. Josef říká, že bys měl" .. g("", "a") ..
            " zkusit i pole – v bance v Lipové prodávají pozemky a v Kamenici mají stroje. " ..
            "Obilí se dá prodat do sila, nebo poslat vlakem až do ciziny.\n\nVěra" }
    end,
    zne = function() return {
        from = "Silo Agro Kamenice",
        title = "Obchodní nabídka",
        text = "Vážený zemědělče,\n\nděkujeme za první dodávku obilí. Ze sila Agro Kamenice vypravujeme každé ráno " ..
            "nákladní vlak – do Hamburku, Rotterdamu i Janova. V kanceláři sila najdete ceny ve 28 evropských městech " ..
            "a zakázky odběratelů.\n\nS pozdravem\nAgro Kamenice a.s." }
    end,
    hamburk = function() return {
        from = "Karel Lípa, hostinský",
        title = "Pozvánka na dožínky",
        text = "Celá vesnice o tobě mluví – obilí až do ciziny! Postav ještě jednu stavbu a udělej statek pořádně " ..
            "prosperujícím, a o dožínkách tě vyhlásíme hospodářem roku. Pivo platím já.\n\nKarel, hospoda U Lípy" }
    end,
    konec = function() return {
        from = "Obec Lipová",
        title = "Hospodář roku",
        text = "Na dožínkách v hospodě U Lípy " .. g("byl jsi vyhlášen hospodářem", "byla jsi vyhlášena hospodářkou") ..
            " roku. Statek Františka " .. (M.surname or "") .. " je zase plný života – opravený dům, nové stavby, " ..
            "pole a obilí až do ciziny.\n\nDěda by byl pyšný.\n\n(Příběh je u konce, statek ale žije dál – hraj, jak chceš.)" }
    end,
}

-- ------------------------------------------------------------------ kapitoly
-- c = { build, rail, crops, farm, money, day }
local CH = {
    { title = "Dědictví", text = "Statek po dědovi je v žalostném stavu. Nejdřív střecha nad ložnicí – v dešti do ní teče " ..
        "a v noci se pořádně nevyspíš.",
      goals = {
          { "Kup v obchodě (Stavebniny) 3 balíky tašek a 2 svazky latí", function(c) return ((c.build.stock.tasky or 0) >= 3 and
              (c.build.stock.late or 0) >= 2) or not c.build.broken.roof_a end },
          { "Oprav děravou střechu nad ložnicí (u průčelí [E])", function(c) return not c.build.broken.roof_a end },
      }, reward = 250, letter = "josef" },
    { title = "Sousedská rada", text = "Josef radí: seno do stodoly a zasklít okno, než přijde zima.",
      goals = {
          { "Ulož do stodoly 300 kg sena", function(c) return (c.farm.barnHay or 0) >= 300 end,
            function(c) return string.format("%.0f / 300 kg", c.farm.barnHay or 0) end },
          { "Vyměň rozbité okno v průčelí", function(c) return not c.build.broken.win_a end },
      }, reward = 300 },
    { title = "Dům jako dřív", text = "Ještě zadní střecha, okno do dvora, omítka a okap. Materiál kup ve stavebninách, " ..
        "nebo zavolej řemeslníka ([B] Opravy a stavby).",
      goals = {
          { "Oprav celý dům (stav statku 100 %)", function(c) return c.build.Condition() >= 0.999 end,
            function(c) return string.format("%d %%", math.floor(c.build.Condition() * 100 + 0.5)) end },
      }, reward = 500, letter = "babicka" },
    { title = "Babiččin skleník", text = "Děda slíbil babičce Marii skleník. Splň jeho slib.",
      goals = {
          { "Kup plán skleníku (obchod → Stavebniny)", function(c) return c.build.plans.greenhouse or c.build.Count("greenhouse") > 0 end },
          { "Postav skleník (základy, konstrukce, zasklení)", function(c) return c.build.Built("greenhouse") end },
          { "Skliď první zeleninu", function() return M.flags.veg end },
      }, reward = 400, letter = "sklenik" },
    { title = "Vlastní pole", text = "Louky nestačí. V bance v Lipové prodávají pozemky, v Kamenici stroje.",
      goals = {
          { "Kup pozemek (banka → Pozemky)", function(c)
              local start = c.crops.StartParcel()
              for _, p in ipairs(c.crops.parcels or {}) do if p.owned and p ~= start then return true end end
              return false end },
          { "Zasej na něm plodinu", function(c)
              for _, p in ipairs(c.crops.parcels or {}) do if p.owned and p.crop then return true end end
              return false end },
      }, reward = 600 },
    { title = "Žně", text = "Až obilí dozraje, skliď ho kombajnem a vysyp do sila Agro Kamenice nebo do vlastního obilního skladu.",
      goals = {
          { "Dej sklizené obilí do sila nebo skladu", function(c) return M.flags.grain or c.rail.SiloTotal() > 0 or c.build.GrainTotal() > 0 end },
      }, reward = 700, letter = "zne" },
    { title = "Až do Hamburku", text = "Ze sila jezdí vlaky do celé Evropy. V kanceláři sila vyber město s nejlepší cenou.",
      goals = {
          { "Pošli vlakem zásilku obilí a nech ji doručit", function(c) return (c.rail.delivered or 0) >= 1 end },
      }, reward = 800, letter = "hamburk" },
    { title = "Hospodář roku", text = "Karel slíbil dožínky. Ukaž vesnici, že statek zase žije.",
      goals = {
          { "Postav celkem 2 stavby z plánů", function(c) return c.build.BuiltTotal() >= 2 end,
            function(c) return string.format("%d / 2", c.build.BuiltTotal()) end },
          { "Měj na účtu 20 000 €", function(c) return c.money >= 20000 end,
            function(c) return items.Money(c.money) .. " / " .. items.Money(20000) end },
          { "Měj statek v pořádku (100 %)", function(c) return c.build.Condition() >= 0.999 end },
      }, reward = 2000, letter = "konec" },
}
M.CHAPTERS = CH

local function receive(id)
    for _, l in ipairs(M.letters) do if l == id then return end end
    M.letters[#M.letters + 1] = id
    M.popup = id
end

function M.NewGame(char)
    M.chapter, M.flags, M.done = 1, {}, false
    M.letters = { "notar", "deda" }
    M.popup, M.queue = "notar", { "deda" }      -- notář první, dědův dopis po něm
end

function M.Event(kind)
    if kind == "veg" then M.flags.veg = true end
    if kind == "grain" then M.flags.grain = true end
end

function M.Update(c)
    if M.done or M.remote then return end
    local ch = CH[M.chapter]
    if not ch then M.done = true; return end
    for _, goal in ipairs(ch.goals) do
        if not goal[2](c) then return end
    end
    M.addMoney(ch.reward)
    M.log(string.format("Kapitola splněna: %s (odměna %s).", ch.title, items.Money(ch.reward)), GOOD)
    if ch.letter then receive(ch.letter) end
    M.chapter = M.chapter + 1
    if not CH[M.chapter] then M.done = true end
end

function M.Serialize()
    local flags = {}
    for k, v in pairs(M.flags) do if v then flags[#flags + 1] = k end end
    return { chapter = M.chapter, letters = M.letters, flags = flags, done = M.done }
end

function M.Deserialize(d, char)
    M.chapter, M.letters, M.flags, M.done, M.popup, M.queue = 1, {}, {}, false, nil, nil
    if type(d) ~= "table" then
        -- starší uložená hra: příběh začne od první kapitoly bez úvodních dopisů
        return false
    end
    M.chapter = tonumber(d.chapter) or 1
    for _, l in ipairs(d.letters or {}) do if LETTERS[l] then M.letters[#M.letters + 1] = l end end
    for _, f in ipairs(d.flags or {}) do M.flags[f] = true end
    M.done = d.done == true
    return true
end

function M.SetPlayer(char)
    M.gender = char and char.gender or "m"
    local full = char and char.name or ""
    M.name = full
    M.surname = full:match("%s(%S+)$") or full
end

function M.IsOpen() return M.open or M.popup ~= nil end
function M.Close()
    if M.popup then
        M.popup = nil
        if M.queue and #M.queue > 0 then M.popup = table.remove(M.queue, 1) end
    else M.open = false end
end

local function drawLetter(id, x, y, w, h)
    local l = LETTERS[id]()
    ui.rect(x, y, w, h, "#efe6cff6", 10)
    ui.window("Dopis##story", x + 30, y + 22, w - 60, h - 44, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 23 }, function()
        ui.label(l.from, "#5b4a32")
        ui.font("h1"); ui.label(l.title, "#2d2416"); ui.pop_font()
        ui.separator()
        ui.text_wrapped(l.text, "#2d2416")
        ui.spacing()
        if ui.button("Zavřít##letter", 180, 42) then M.Close() end
    end)
end

function M.Draw(c)
    local sw, sh = ui.screen()
    if M.popup then
        ui.fade(0.5, "#000000")
        drawLetter(M.popup, sw / 2 - 360, sh / 2 - 300, 720, 600)
        return
    end
    if not M.open then return end
    local w, h = 860, 640
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Deník##story", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 23 }, function()
        ui.font("h1"); ui.label("Deník – statek po dědovi", ACCENT); ui.pop_font()
        if ui.begin_tabs("##storytabs") then
            if ui.tab("Úkoly") then
                local ch = CH[M.chapter]
                if not ch then
                    ui.label("Příběh je dokončen. Statek je tvůj – hraj, jak chceš.", GOOD)
                else
                    ui.label(string.format("Kapitola %d/%d: %s", M.chapter, #CH, ch.title), ACCENT)
                    ui.text_wrapped(ch.text, TEXT)
                    ui.spacing()
                    for _, goal in ipairs(ch.goals) do
                        local ok = goal[2](c)
                        local extra = goal[3] and ("  (" .. goal[3](c) .. ")") or ""
                        ui.label((ok and "[x] " or "[ ] ") .. goal[1] .. extra, ok and GOOD or TEXT)
                    end
                    ui.spacing()
                    ui.label("Odměna: " .. items.Money(ch.reward), DIM)
                end
                ui.separator()
                for i = 1, M.chapter - 1 do
                    if CH[i] then ui.label("✓ " .. CH[i].title, DIM) end
                end
                ui.end_tab()
            end
            if ui.tab("Dopisy") then
                if ui.begin_list("##letters", -1, 420) then
                    for i = #M.letters, 1, -1 do
                        local l = LETTERS[M.letters[i]]()
                        if ui.selectable(l.title .. " – " .. l.from .. "##l" .. i, false) then M.popup = M.letters[i] end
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

-- krátký řádek s aktuálním úkolem pro HUD
function M.HudLine(c)
    local ch = CH[M.chapter]
    if not ch or M.remote then return nil end
    for _, goal in ipairs(ch.goals) do
        if not goal[2](c) then return "Úkol: " .. goal[1] .. "  [J] deník" end
    end
end

return M
