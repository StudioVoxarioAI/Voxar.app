-- Venkovská banka: spořicí účet (úrok denně), úvěr na stroje (úrok denně, splácení kdykoli), výpis pohybů.
-- Úroky se připisují s každým novým herním dnem (lef/main volá M.NewDay).
local items = require("lef.items")
local crops = require("lef.crops")
local M = { open = false, savings = 0, loan = 0, history = {}, tab = 1 }
local ACCENT, TEXT, DIM = "#e9c46a", "#f1ede2", "#a9b3a3"
M.LOAN_LIMIT = 50000       -- € nejvyšší úvěr
M.LOAN_RATE = 0.0015       -- denně (asi 0,15 % za herní den)
M.SAVE_RATE = 0.0002       -- denně

function M.Bind(getMoney, addMoney, log, day) M.getMoney, M.addMoney, M.log, M.day = getMoney, addMoney, log, day end

local function record(text, amount)
    table.insert(M.history, 1, { day = M.day and M.day() or 1, text = text, amount = amount })
    while #M.history > 40 do table.remove(M.history) end
end

function M.Reset() M.savings, M.loan, M.history = 0, 0, {} end

function M.Serialize() return { savings = M.savings, loan = M.loan, history = M.history } end

function M.Deserialize(d)
    M.Reset()
    if type(d) ~= "table" then return end
    M.savings, M.loan = tonumber(d.savings) or 0, tonumber(d.loan) or 0
    M.history = type(d.history) == "table" and d.history or {}
end

-- nový den: úrok z úvěru (přičte se k dluhu) a ze spoření
function M.NewDay(days)
    days = days or 1
    for _ = 1, days do
        if M.loan > 0.005 then
            local i = M.loan * M.LOAN_RATE
            M.loan = M.loan + i
            record("Úrok z úvěru", -i)
        end
        if M.savings > 0.005 then
            local i = M.savings * M.SAVE_RATE
            M.savings = M.savings + i
            record("Úrok ze spoření", i)
        end
    end
end

function M.Borrow(amount)
    amount = math.min(amount, M.LOAN_LIMIT - M.loan)
    if amount < 1 then M.log("Úvěrový limit je vyčerpaný (" .. items.Money(M.LOAN_LIMIT) .. ")."); return end
    M.loan = M.loan + amount
    M.transfer = true; M.addMoney(amount); M.transfer = false
    record("Čerpání úvěru", amount)
    M.log("Banka ti půjčila " .. items.Money(amount) .. ".", ACCENT)
end

function M.Repay(amount)
    amount = math.min(amount, M.loan, M.getMoney())
    if amount < 0.01 then M.log("Není co splácet nebo nemáš hotovost."); return end
    M.loan = M.loan - amount
    if M.loan < 0.005 then M.loan = 0 end
    M.transfer = true; M.addMoney(-amount); M.transfer = false
    record("Splátka úvěru", -amount)
    M.log("Splaceno " .. items.Money(amount) .. ". Dluh: " .. items.Money(M.loan), ACCENT)
end

function M.Deposit(amount)
    amount = math.min(amount, M.getMoney())
    if amount < 0.01 then return end
    M.savings = M.savings + amount
    M.transfer = true; M.addMoney(-amount); M.transfer = false
    record("Vklad na spoření", amount)
end

function M.Withdraw(amount)
    amount = math.min(amount, M.savings)
    if amount < 0.01 then return end
    M.savings = M.savings - amount
    M.transfer = true; M.addMoney(amount); M.transfer = false
    record("Výběr ze spoření", -amount)
end

local function amountButtons(prefix, fn, list)
    for i, a in ipairs(list) do
        if i > 1 then ui.same_line() end
        local label = a == "all" and "Vše" or items.Money(a)
        if ui.button(label .. "##" .. prefix .. i, 150, 42) then fn(a) end
    end
end

function M.Draw()
    if not M.open then return end
    local sw, sh = ui.screen()
    local w, h = 860, 700
    local x, y = sw / 2 - w / 2, sh / 2 - h / 2
    ui.fade(0.45, "#000000")
    ui.rect(x, y, w, h, "#0f1411f4", 12)
    ui.window("Banka##lef", x + 18, y + 14, w - 36, h - 28, { title = false, move = false, resize = false, background = false,
        font = "body", font_size = 24 }, function()
        ui.font("h1"); ui.label("Venkovská banka", ACCENT); ui.pop_font()
        ui.label(string.format("Hotovost: %s   ·   Spoření: %s   ·   Úvěr: %s", items.Money(M.getMoney()), items.Money(M.savings),
            items.Money(M.loan)), TEXT)
        if ui.begin_tabs("##bank") then
            if ui.tab("Úvěr") then
                ui.text_wrapped(string.format("Úvěr na stroje a provoz až do %s. Úrok %.2f %% denně se připisuje k dluhu s každým " ..
                    "novým dnem, splácet můžeš kdykoli a bez poplatků.", items.Money(M.LOAN_LIMIT), M.LOAN_RATE * 100), DIM)
                ui.spacing()
                ui.label("Půjčit si", TEXT)
                amountButtons("b", M.Borrow, { 1000, 3000, 8000, 20000 })
                ui.spacing()
                ui.label("Splatit", TEXT)
                amountButtons("r", function(a) M.Repay(a == "all" and M.loan or a) end, { 500, 1000, 5000, "all" })
                ui.end_tab()
            end
            if ui.tab("Spoření") then
                ui.text_wrapped(string.format("Spořicí účet: úrok %.2f %% denně. Peníze v bance ti nikdo neukradne.", M.SAVE_RATE * 100), DIM)
                ui.spacing()
                ui.label("Vložit", TEXT)
                amountButtons("d", function(a) M.Deposit(a == "all" and M.getMoney() or a) end, { 100, 500, 2000, "all" })
                ui.spacing()
                ui.label("Vybrat", TEXT)
                amountButtons("w", function(a) M.Withdraw(a == "all" and M.savings or a) end, { 100, 500, 2000, "all" })
                ui.end_tab()
            end
            if ui.tab("Pozemky", M.selTab == "land") then
                M.selTab = nil
                crops.DrawBankTab(type(M.day) == "function" and M.day() or 1)
                ui.end_tab()
            end
            if ui.tab("Výpis") then
                if ui.begin_list("##hist", -1, 440) then
                    if #M.history == 0 then ui.label("Zatím žádné pohyby.", DIM) end
                    for _, e in ipairs(M.history) do
                        ui.label(string.format("Den %d", e.day or 1), DIM)
                        ui.same_line()
                        ui.label(e.text, TEXT)
                        ui.same_line()
                        ui.label(items.Money(e.amount), e.amount >= 0 and "#8fd18a" or "#ff9a80")
                    end
                    ui.end_list()
                end
                ui.end_tab()
            end
            ui.end_tabs()
        end
        if ui.button("Zavřít (Esc)", 200, 44) then M.open = false end
    end)
end

return M
