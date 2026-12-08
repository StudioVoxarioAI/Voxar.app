-- Hlavní menu a tvorba postavy: jméno, muž / žena, oblečení, výška, startovní město. Postavy se ukládají
-- (settings "lef.characters") a dají se znovu použít – každá má vlastní uloženou hru (lef.save).
local player = require("lef.player")
local M = { screen = "main", sel = 1, a = nil, preview = nil, rot = 180, msg = nil }

-- tlačítko volby: vybraná možnost zvýrazněná barvou
local function choice(label, selected, w)
    if selected then ui.style({ button = "#4f7436", button_hover = "#5d8540" }) end
    local hit = ui.button(label, w, 40)
    if selected then ui.style({ button = "#2c3a2f", button_hover = "#3d5a2a" }) end
    return hit
end
local KEY = "lef.characters"
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"

-- startovní města (skutečná poloha; statek leží na venkově za městem – mapa Evropy přijde v dalších etapách)
M.Cities = {
    { id = "praha", name = "Praha", country = "Česko", lat = 50.08, lon = 14.42, km = 24, dir = "na jihovýchod" },
    { id = "brno", name = "Brno", country = "Česko", lat = 49.19, lon = 16.61, km = 18, dir = "na jih" },
    { id = "bratislava", name = "Bratislava", country = "Slovensko", lat = 48.15, lon = 17.11, km = 20, dir = "na sever" },
    { id = "wien", name = "Vídeň", country = "Rakousko", lat = 48.21, lon = 16.37, km = 26, dir = "na západ" },
    { id = "berlin", name = "Berlín", country = "Německo", lat = 52.52, lon = 13.40, km = 30, dir = "na jih" },
    { id = "munchen", name = "Mnichov", country = "Německo", lat = 48.14, lon = 11.58, km = 28, dir = "na jih" },
    { id = "amsterdam", name = "Amsterdam", country = "Nizozemsko", lat = 52.37, lon = 4.90, km = 22, dir = "na sever" },
    { id = "paris", name = "Paříž", country = "Francie", lat = 48.86, lon = 2.35, km = 35, dir = "na západ" },
    { id = "warszawa", name = "Varšava", country = "Polsko", lat = 52.23, lon = 21.01, km = 27, dir = "na východ" },
    { id = "budapest", name = "Budapešť", country = "Maďarsko", lat = 47.50, lon = 19.04, km = 25, dir = "na sever" },
}

M.Outfits = { { "work", "Pracovní (flanel, džíny, boty)" }, { "casual", "Volnočasové (mikina / svetr, tenisky)" } }

function M.CityById(id)
    for _, c in ipairs(M.Cities) do if c.id == id then return c end end
    return M.Cities[1]
end

function M.LoadList()
    local list = settings and settings.get and settings.get(KEY)
    M.list = type(list) == "table" and list or {}
    return M.list
end

function M.SaveList() if settings and settings.set then settings.set(KEY, M.list) end end

function M.New()
    return { name = "", gender = "m", outfit = "work", height = 1.0, city = "praha", created = os and os.time and os.time() or 0 }
end

-- náhled postavy v menu (stojí před statkem, kamera zblízka)
function M.ShowPreview(a, x, z)
    if M.preview then entity.destroy(M.preview) end
    local model, h = player.ModelFor(a)
    local world = require("lef.world")
    M.px, M.pz = x or M.px or 4, z or M.pz or 16
    M.preview = _G.world.spawn(model, M.px, world.Height(M.px, M.pz), M.pz, { fit = h, yaw = M.rot, name = "Náhled" })
    anim.play(M.preview, "Farm_Idle", 0, true)
    M.previewKey = model .. h
end

function M.HidePreview()
    if M.preview then entity.destroy(M.preview); M.preview = nil end
end

function M.Update(dt)
    if not M.preview then return end
    entity.set_rotation(M.preview, 0, M.rot, 0)
    if M.screen == "create" and input.key("Mouse1") and not ui.wants_mouse() then
        local dx = input.mouse_delta()
        M.rot = M.rot - dx * 0.4
    end
end

local function title(sw)
    ui.font("title")
    ui.text(120, 110, "Life Estate Farm", { size = 76, color = "#f6efdd", shadow = true })
    ui.pop_font()
    ui.font("body")
    ui.text(124, 200, "Začni s kosou, vidlemi a kolečkem. Zbytek si vydři.", { size = 24, color = "#d8d2c2", shadow = true })
    ui.pop_font()
end

local function button(x, y, w, h, label, primary)
    return ui.button_at(x, y, w, h, label, { color = primary and "#3d5a2a" or "#1b231dcc", hover = primary and "#4f7436" or "#2c3a2f",
        text_color = "#f6efdd", rounding = 8, font = "h2", size = 26 })
end

-- akce: "continue", "new_game", "options", "quit" (vrací tabulku {action, char})
M.Button = function(...) return button(...) end

function M.Draw()
    local sw, sh = ui.screen()
    ui.vignette(0.45)
    if M.screen == "main" then
        title(sw)
        local y = 330
        local list = M.list or M.LoadList()
        if #list > 0 then
            local last = list[1]
            if button(120, y, 420, 64, "Pokračovat – " .. (last.name ~= "" and last.name or "farmář"), true) then
                return { action = "play", char = last }
            end
            y = y + 80
        end
        if button(120, y, 420, 56, "Nová postava") then M.a = M.New(); M.screen = "create"; M.ShowPreview(M.a) end
        y = y + 70
        if #list > 0 then
            if button(120, y, 420, 56, "Moje postavy (" .. #list .. ")") then M.screen = "list" end
            y = y + 70
        end
        if button(120, y, 420, 56, "Hrát s přítelem (LAN)") then return { action = "coop" } end
        y = y + 70
        if button(120, y, 420, 56, "Nastavení") then return { action = "options" } end
        y = y + 70
        if button(120, y, 420, 56, "Ukončit hru") then return { action = "quit" } end
        ui.text(120, sh - 60, "Hra pro jednoho hráče nebo s přítelem – hostuje tvůj počítač, žádný server", { size = 18, color = DIM })
        return nil
    end
    if M.screen == "list" then
        title(sw)
        local list = M.list
        local y = 300
        for i, c in ipairs(list) do
            local city = M.CityById(c.city)
            local label = string.format("%s  ·  %s  ·  %s", c.name, c.gender == "f" and "žena" or "muž", city.name)
            if button(120, y, 560, 56, label, i == M.sel) then M.sel = i end
            y = y + 66
            if y > sh - 220 then break end
        end
        local c = list[M.sel]
        if c then
            if button(720, 300, 260, 56, "Hrát", true) then
                table.remove(list, M.sel); table.insert(list, 1, c); M.SaveList()
                return { action = "play", char = c }
            end
            if button(720, 370, 260, 56, "Upravit vzhled") then
                M.a = {}; for k, v in pairs(c) do M.a[k] = v end
                M.editing = M.sel
                M.screen = "create"; M.ShowPreview(M.a)
            end
            if button(720, 440, 260, 56, M.confirmDelete == M.sel and "Opravdu smazat?" or "Smazat postavu") then
                if M.confirmDelete == M.sel then
                    if settings and settings.set then settings.set("lef.save." .. c.id, nil) end
                    table.remove(list, M.sel); M.SaveList(); M.sel = 1; M.confirmDelete = nil
                else M.confirmDelete = M.sel end
            end
        end
        if button(120, sh - 120, 260, 52, "Zpět") then M.screen = "main"; M.confirmDelete = nil end
        return nil
    end
    -- tvorba postavy
    local a = M.a
    local px, pw = 80, 560
    ui.rect(px, 80, pw, sh - 160, "#0f1411e8", 12)
    local result
    ui.window("Tvorba postavy##lef", px + 24, 96, pw - 48, sh - 200, { title = false, move = false, resize = false,
        background = false, font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label(M.editing and "Úprava postavy" or "Nová postava", ACCENT); ui.pop_font()
        ui.spacing()
        ui.label("Jméno", DIM)
        ui.item_width(-1)
        local name = ui.input("##name", a.name, { hint = "např. Jan Novák", max = 24 })
        a.name = name
        ui.spacing()
        ui.label("Pohlaví", DIM)
        -- dvě tlačítka vedle sebe (ui.selectable zabírá celou šířku řádku, druhá volba by byla mimo okno)
        if choice("Muž##g", a.gender == "m", 150) then a.gender = "m"; M.ShowPreview(a) end
        ui.same_line()
        if choice("Žena##g", a.gender == "f", 150) then a.gender = "f"; M.ShowPreview(a) end
        ui.spacing()
        ui.label("Oblečení", DIM)
        local desc
        for i, o in ipairs(M.Outfits) do
            if i > 1 then ui.same_line() end
            local short = o[2]:match("^(.-)%s*%(") or o[2]
            if choice(short .. "##o" .. o[1], a.outfit == o[1], 200) then a.outfit = o[1]; M.ShowPreview(a) end
            if a.outfit == o[1] then desc = o[2]:match("%((.-)%)") end
        end
        if desc then ui.label(desc, DIM) end
        ui.spacing()
        ui.label("Výška postavy", DIM)
        ui.item_width(-1)
        local hgt, hch = ui.slider("##height", a.height or 1.0, 0.92, 1.08, "%.2f")
        if hch then a.height = hgt; M.ShowPreview(a) end
        local _, mh = player.ModelFor(a)
        ui.label(string.format("%.0f cm", mh * 100), DIM)
        ui.spacing()
        ui.label("Startovní město (statek na venkově za městem)", DIM)
        ui.item_width(-1)
        local names, cur = {}, 1
        for i, c in ipairs(M.Cities) do
            names[i] = c.name .. " (" .. c.country .. ")"
            if c.id == a.city then cur = i end
        end
        local ci, cch = ui.combo("##city", cur, names)
        if cch then a.city = M.Cities[ci].id end
        local city = M.CityById(a.city)
        ui.text_wrapped(string.format("Statek leží %d km %s od města %s. Začínáš s %s, kosou, vidlemi a kolečkem.",
            city.km, city.dir, city.name, require("lef.items").Money(250)), TEXT)
        ui.spacing()
        if M.msg then ui.label(M.msg, "#ff9a80") end
        if ui.button("Uložit a hrát", 240, 50) then
            if a.name:gsub("%s", "") == "" then M.msg = "Zadej jméno postavy."
            else
                M.msg = nil
                local list = M.list or M.LoadList()
                if M.editing then
                    list[M.editing] = a
                    table.remove(list, M.editing); table.insert(list, 1, a)
                else
                    a.id = string.format("c%d_%d", math.floor(game.time() * 1000) % 1000000, math.random(1000, 9999))
                    table.insert(list, 1, a)
                end
                M.SaveList()
                M.editing = nil
                result = { action = "play", char = a, new = true }
            end
        end
        ui.same_line()
        if ui.button("Zpět", 140, 50) then M.screen = "main"; M.editing = nil; M.msg = nil end
    end)
    ui.text(sw - 60, sh - 70, "Táhni myší = otočit postavu", { align = "right", size = 18, color = DIM, shadow = true })
    return result
end

return M
