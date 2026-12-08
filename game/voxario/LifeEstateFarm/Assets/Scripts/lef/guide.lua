-- Průvodce hrou: přehled ovládání (F1), uvítací karta na začátku nové hry a krátké tipy, které se ukážou
-- jednou ve chvíli, kdy se hodí (hlad, únava, první stroj, první noc…). Viděné tipy se ukládají.
local M = { helpOpen = false, welcome = false, seen = {}, tip = nil, tipT = 0, checkT = 0 }
local ACCENT, TEXT, DIM, GOOD = "#e9c46a", "#f1ede2", "#a9b3a3", "#9fd36b"

-- ------------------------------------------------------------------ ovládání (F1)
local KEYS = {
    { "Pěšky", {
        { "W A S D", "chůze" }, { "Shift", "běh" }, { "Mezerník", "skok" }, { "Myš", "rozhlížení" },
        { "V", "první / třetí osoba" }, { "E", "akce u věci, dveří, stroje, zvířete" },
        { "1 – 9, kolečko", "výběr předmětu na liště" }, { "Levé tlačítko", "použít předmět (sekat, nabírat, jíst, pít)" },
        { "I / Tab", "batoh" }, { "M", "mapa okolí" } } },
    { "Ve stroji", {
        { "W / S", "plyn, brzda a couvání" }, { "A / D", "zatáčení" }, { "E", "vystoupit (stát na místě)" },
        { "H", "zapojit / odpojit nářadí" }, { "L", "spustit / zvednout nářadí" }, { "C", "osivo secího stroje" },
        { "U", "vysypat obilí / naložit hnůj / naložit a složit balíky" }, { "F", "natankovat (u pumpy nebo vlastní nádrže)" },
        { "T", "odtah z bláta / dovoz nafty" }, { "V", "pohled z kabiny" } } },
    { "Okna a statek", {
        { "J", "deník – úkoly a dopisy" }, { "K", "kronika – statistiky a úspěchy" }, { "B", "opravy domu a stavby" }, { "R", "otočit stavbu při umisťování" },
        { "O", "nastavení" }, { "Esc", "zavřít okno / pauza a uložení" }, { "F1", "tato nápověda" } } },
}

-- ------------------------------------------------------------------ tipy (každý jednou)
-- cond(c) -> true = ukázat; c = { needs, driving, tod, day, money, roofLeaks, raining, chapter, owned, hay }
local TIPS = {
    { id = "hunger", cond = function(c) return c.needs.hunger < 35 end,
      text = "Máš hlad. Vyber na liště chléb (číslo 1–9) a klikni levým tlačítkem. Jídlo koupíš v obchodě ve vesnici." },
    { id = "thirst", cond = function(c) return c.needs.thirst < 35 end,
      text = "Máš žízeň. Napij se z láhve na liště, nebo z kohoutku na zápraží domu [E]." },
    { id = "tired", cond = function(c) return c.needs.energy < 30 end,
      text = "Docházejí ti síly. Postel je v domě – [E] Spát do rána. Spánek hru i uloží." },
    { id = "night", cond = function(c) return c.tod >= 21 or c.tod < 4 end,
      text = "Je noc. Obchod a banka mají zavřeno – vyspi se, ať máš ráno plnou energii." },
    { id = "drive", cond = function(c) return c.driving end,
      text = "Stroj: W/S plyn a brzda, A/D zatáčení. Nářadí zapojíš [H] a spustíš [L]. Přehled kláves je pod F1." },
    { id = "leak", cond = function(c) return c.roofLeaks and c.raining end,
      text = "Prší a střecha zatéká – v noci se pořádně nevyspíš. Tašky a latě koupíš v obchodě (Stavebniny), opravu najdeš pod [B]." },
    { id = "hay", cond = function(c) return c.hay >= 15 end,
      text = "Seno nos do stodoly [E] – v rukou uneseš 20 kg, na kolečku mnohem víc. Prodáš ho v obchodě ve vesnici." },
    { id = "build", cond = function(c) return c.chapter >= 2 end,
      text = "Okno staveb [B]: opravy domu po kouskách a plány nových budov. Plány se kupují v obchodě." },
    { id = "field", cond = function(c) return c.chapter >= 5 and c.owned < 2 end,
      text = "Další pole koupíš v bance (záložka Pole). Orbu, setí a sklizeň uděláš stroji od prodejce strojů." },
    { id = "soil", cond = function(c) return (c.minSoil or 1) < 0.55 end,
      text = "Půda na tvém poli je vyčerpaná a dává méně. Rozvez na ni hnůj z hnojiště za stodolou (rozmetadlo od prodejce strojů) a střídej plodiny." },
    { id = "stall", cond = function(c) return (c.milk or 0) + (c.eggs or 0) >= 10 end,
      text = "Mléko a vejce se dráž prodají ve stánku „Z farmy“ u příjezdové cesty [E]. Z mléka uděláš sýr a máslo v mléčnici – plán koupíš ve výkupně (Stavebniny)." },
    { id = "fruit", cond = function(c) return (c.fruit or 0) >= 150 end,
      text = "Ovoce v sadu dozrálo. Očesej ho [E] mezi stromy, než opadá – v moštárně z jablek vylisuješ mošt a ze švestek uvaříš povidla." },
    { id = "money", cond = function(c) return c.day >= 3 and c.money < 40 end,
      text = "Dochází peníze? Prodej seno nebo zeleninu, vezmi si zakázku u sousedů, nebo úvěr v bance." },
}

function M.NewGame()
    M.seen, M.tip, M.welcome = {}, nil, true
end

function M.Serialize()
    local out = {}
    for id in pairs(M.seen) do out[#out + 1] = id end
    return { seen = out }
end

function M.Deserialize(d)
    M.seen, M.tip, M.welcome = {}, nil, false
    if type(d) == "table" and type(d.seen) == "table" then
        for _, id in ipairs(d.seen) do M.seen[id] = true end
    end
end

function M.IsOpen() return M.helpOpen or M.welcome end
function M.Close() M.helpOpen, M.welcome = false, false end
function M.Toggle() if M.welcome then M.welcome = false else M.helpOpen = not M.helpOpen end end

-- volá se každý snímek; tipy se kontrolují jednou za 2 s a nepřekrývají se
function M.Update(dt, c)
    if M.tip then
        M.tipT = M.tipT - dt
        if M.tipT <= 0 then M.tip = nil end
        return
    end
    M.checkT = M.checkT - dt
    if M.checkT > 0 or not c then return end
    M.checkT = 2.0
    for _, t in ipairs(TIPS) do
        if not M.seen[t.id] then
            local ok, res = pcall(t.cond, c)
            if ok and res then
                M.seen[t.id] = true
                M.tip, M.tipT = t.text, 12
                return
            end
        end
    end
end

-- přehled ovládání ve třech sloupcích
local function drawHelp(sw, sh)
    ui.fade(0.55, "#000000")
    local w, h = 1500, 660
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.font("h1"); ui.text(sw / 2, y + 22, "Ovládání", { align = "center", size = 38, color = ACCENT }); ui.pop_font()
    local colW = (w - 80) / 3
    for i, col in ipairs(KEYS) do
        local cx, cy = x + 40 + (i - 1) * colW, y + 92
        ui.text(cx, cy, col[1], { size = 26, color = GOOD })
        cy = cy + 42
        for _, k in ipairs(col[2]) do
            ui.rect(cx, cy - 2, 150, 32, "#26302a", 6)
            ui.text(cx + 75, cy + 2, k[1], { align = "center", size = 20, color = ACCENT })
            ui.text(cx + 164, cy + 2, k[2], { size = 20, color = TEXT })
            cy = cy + 42
        end
    end
    ui.text(sw / 2, y + h - 44, "F1 nebo Esc zavře nápovědu", { align = "center", size = 19, color = DIM })
end

-- uvítací karta: o co ve hře jde a první kroky
local FIRST = {
    "Po zavření tohoto okna si přečti dopis od notáře a dědy – deník otevřeš klávesou J.",
    "Nahoře uprostřed vidíš aktuální úkol příběhu.",
    "Peníze vyděláš senem: vezmi kosu (1), na louce drž levé tlačítko a seč.",
    "Seno nabereš vidlemi (2) a odvezeš na kolečku do stodoly nebo do obchodu.",
    "Hlídej hlad, žízeň a energii vlevo dole. Spát můžeš v domě.",
    "Hra se ukládá sama každé dvě herní hodiny a při spánku.",
}

local function drawWelcome(sw, sh, name)
    ui.fade(0.5, "#000000")
    local w, h = 820, 560
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.font("h1"); ui.text(sw / 2, y + 24, "Vítej na statku" .. (name and (", " .. name) or ""), { align = "center", size = 36, color = ACCENT }); ui.pop_font()
    ui.text(sw / 2, y + 78, "Děda ti odkázal starý statek. Oprav ho, obdělej pole a staň se hospodářem roku.",
        { align = "center", size = 21, color = TEXT })
    local cy = y + 132
    for i, line in ipairs(FIRST) do
        ui.rect(x + 50, cy, 36, 36, "#3d5a2a", 18)
        ui.text(x + 68, cy + 5, tostring(i), { align = "center", size = 21, color = TEXT })
        ui.text(x + 104, cy + 6, line, { size = 21, color = TEXT })
        cy = cy + 52
    end
    if ui.button_at(sw / 2 - 150, y + h - 84, 300, 54, "Začít hrát", { color = "#3d5a2a", hover = "#4f7436", rounding = 8, font = "h2", size = 26 }) then
        M.welcome = false
    end
    ui.text(sw / 2, y + h - 22, "Přehled všech kláves kdykoli pod F1", { align = "center", size = 18, color = DIM })
end

function M.Draw(name)
    local sw, sh = ui.screen()
    if M.welcome then drawWelcome(sw, sh, name); return end
    if M.helpOpen then drawHelp(sw, sh); return end
end

-- tip v pravém dolním rohu (mimo okna)
function M.DrawTip()
    if not M.tip then return end
    local sw, sh = ui.screen()
    local w, h = 520, 118
    local x, y = sw - w - 28, sh - h - 200
    ui.rect(x, y, w, h, "#0b0f0cd8", 10)
    ui.rect(x, y, 6, h, ACCENT, 3)
    ui.text(x + 22, y + 12, "Tip", { size = 20, color = ACCENT })
    ui.text(x + 22, y + 40, M.tip, { size = 19, color = TEXT, wrap = w - 44 })
end

return M
