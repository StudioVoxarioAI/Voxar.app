-- Inventář: 27 míst, prvních 9 = akční lišta (klávesy 1–9, kolečko myši). Kliknutím vybereš místo,
-- druhým kliknutím předměty prohodíš (I / Tab otevře inventář).
local items = require("lef.items")
local M = { slots = {}, size = 27, selected = 1, open = false, pick = nil }

function M.Reset(start)
    M.slots = {}
    for i = 1, M.size do M.slots[i] = false end
    for i, s in ipairs(start or {}) do M.slots[i] = { id = s[1], n = s[2] } end
    M.selected = 1
end

function M.Count(id)
    local n = 0
    for _, s in ipairs(M.slots) do if s and s.id == id then n = n + s.n end end
    return n
end

-- přidá množství (kg u plodin, kusy jinak); vrací, kolik se nevešlo
function M.Add(id, n)
    local d = items.Defs[id]
    local stack = d and d.stack or 1
    for _, s in ipairs(M.slots) do
        if n <= 0 then break end
        if s and s.id == id and s.n < stack then
            local k = math.min(n, stack - s.n)
            s.n = s.n + k
            n = n - k
        end
    end
    for i = 1, M.size do
        if n <= 0 then break end
        if not M.slots[i] then
            local k = math.min(n, stack)
            M.slots[i] = { id = id, n = k }
            n = n - k
        end
    end
    return n
end

function M.Remove(id, n)
    for i = M.size, 1, -1 do
        local s = M.slots[i]
        if n <= 0 then break end
        if s and s.id == id then
            local k = math.min(n, s.n)
            s.n = s.n - k
            n = n - k
            if s.n <= 1e-6 then M.slots[i] = false end
        end
    end
    return n <= 1e-6
end

function M.Selected()
    local s = M.slots[M.selected]
    return s and s.id or nil, s
end

function M.HandleKeys()
    for k = 1, 9 do if input.pressed(tostring(k)) then M.selected = k end end
    local w = input.wheel()
    if w ~= 0 and not input.key("Shift") then M.selected = ((M.selected - 1 - (w > 0 and 1 or -1)) % 9) + 1 end
end

function M.Toggle() M.open = not M.open; M.pick = nil end

local function fmtCount(s)
    local d = items.Defs[s.id]
    if d and d.unit then return string.format("%.1f %s", s.n, d.unit) end
    if s.n > 1 then return tostring(math.floor(s.n)) end
    return ""
end
M.FmtCount = fmtCount

-- jedno políčko (akční lišta i inventář); vrací kliknuto
function M.DrawSlot(i, x, y, size, hot)
    local s = M.slots[i]
    local hover = false
    local mx, my = ui.mouse()
    if mx >= x and mx <= x + size and my >= y and my <= y + size then hover = true end
    ui.rect(x, y, size, size, hot and "#e9c46acc" or "#0b0f0ccc", 6)
    ui.rect(x + 2, y + 2, size - 4, size - 4, hover and "#2b3a2fee" or "#171e19ee", 6)
    if s then
        local d = items.Defs[s.id] or {}
        local icon = "UI/icons/" .. s.id .. ".png"
        if fs.exists(icon) then ui.draw_image(icon, x + 6, y + 6, size - 12, size - 12)
        else ui.text(x + size / 2, y + size / 2 - 12, d.name or s.id, { align = "center", size = 15, color = "#f1ede2", wrap = size - 8 }) end
        local c = fmtCount(s)
        if c ~= "" then ui.text(x + size - 6, y + size - 22, c, { align = "right", size = 15, color = "#ffffff", shadow = true }) end
    end
    if i <= 9 then ui.text(x + 5, y + 3, tostring(i), { size = 14, color = "#c9c2b0", shadow = true }) end
    if hover and s then ui.tooltip((items.Defs[s.id] or {}).name .. "\n" .. ((items.Defs[s.id] or {}).desc or "")) end
    return hover and input.pressed("Mouse1")
end

function M.DrawBar()
    local sw, sh = ui.screen()
    local size, gap = 74, 8
    local w = 9 * size + 8 * gap
    local x0, y0 = sw / 2 - w / 2, sh - size - 26
    for i = 1, 9 do
        if M.DrawSlot(i, x0 + (i - 1) * (size + gap), y0, size, i == M.selected) and not M.open then M.selected = i end
    end
    local id = M.Selected()
    if id then
        ui.text(sw / 2, y0 - 34, items.Name(id), { align = "center", size = 22, color = "#f4ecd8", shadow = true })
    end
end

function M.Draw()
    if not M.open then return end
    local sw, sh = ui.screen()
    local size, gap = 74, 8
    local w = 9 * size + 8 * gap + 40
    local h = 3 * size + 2 * gap + 120
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2 - 60
    ui.rect(x, y, w, h, "#101511ee", 6)
    ui.rect(x, y, w, 52, "#1d2a20ff", 6)
    ui.text(x + 20, y + 12, "Inventář", { size = 26, color = "#f4ecd8" })
    ui.text(x + w - 20, y + 16, "klikni na předmět a pak na jiné místo = přesun", { size = 16, color = "#a9b3a3", align = "right" })
    for i = 1, M.size do
        local col, row = (i - 1) % 9, math.floor((i - 1) / 9)
        -- akční lišta (1–9) dole jako v liště, batoh nad ní
        local ry = row == 0 and 2 or row - 1
        local sx, sy = x + 20 + col * (size + gap), y + 70 + ry * (size + gap)
        if M.DrawSlot(i, sx, sy, size, M.pick == i) then
            if M.pick and M.pick ~= i then
                M.slots[M.pick], M.slots[i] = M.slots[i], M.slots[M.pick]
                M.pick = nil
            elseif M.pick == i then M.pick = nil
            elseif M.slots[i] then M.pick = i end
        end
    end
    ui.text(x + 20, y + h - 36, "Horní dvě řady = batoh, spodní řada = akční lišta (1–9)", { size = 16, color = "#a9b3a3" })
end

function M.Serialize()
    local out = {}
    for i, s in ipairs(M.slots) do if s then out[#out + 1] = { i, s.id, s.n } end end
    return { slots = out, selected = M.selected }
end

function M.Deserialize(d)
    M.Reset()
    for _, e in ipairs((d or {}).slots or {}) do
        if items.Defs[e[2]] and e[1] >= 1 and e[1] <= M.size then M.slots[e[1]] = { id = e[2], n = tonumber(e[3]) or 1 } end
    end
    M.selected = math.max(1, math.min(9, tonumber((d or {}).selected) or 1))
end

return M
