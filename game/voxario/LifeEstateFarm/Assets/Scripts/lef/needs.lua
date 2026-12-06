-- Potřeby postavy: hlad, žízeň, energie (únava), stres; alkohol v krvi.
--   Hodnoty 0..100 (100 = sytý / napitý / odpočatý). Prázdný hlad nebo žízeň = pomalejší chůze a méně síly.
local items = require("lef.items")
local M = { hunger = 85, thirst = 85, energy = 90, stress = 10, alcohol = 0, smoking = 0 }

-- úbytek za herní hodinu (den má 24 herních hodin)
local RATE = { hunger = 3.2, thirst = 5.0, energy = 3.0 }

function M.Reset()
    M.hunger, M.thirst, M.energy, M.stress, M.alcohol = 85, 85, 90, 10, 0
end

function M.Update(gameHours, working)
    local k = working and 1.8 or 1.0
    M.hunger = math.max(0, M.hunger - RATE.hunger * gameHours * k)
    M.thirst = math.max(0, M.thirst - RATE.thirst * gameHours * k)
    M.energy = math.max(0, M.energy - RATE.energy * gameHours * k)
    M.alcohol = math.max(0, M.alcohol - 0.15 * gameHours)
    if M.hunger < 15 or M.thirst < 15 then M.stress = math.min(100, M.stress + 4 * gameHours) end
    M.stress = math.max(0, M.stress - 1 * gameHours)
end

-- násobek rychlosti a síly (hlad, žízeň, únava, opilost)
function M.Fitness()
    local f = 1.0
    if M.hunger < 10 then f = f * 0.75 end
    if M.thirst < 10 then f = f * 0.7 end
    if M.energy < 10 then f = f * 0.75 end
    if M.alcohol > 0.5 then f = f * 0.85 end
    return f
end

-- sníst / vypít / zapálit; vrací text pro oznámení nebo nil
function M.Consume(id)
    local d = items.Defs[id]
    if not d then return nil end
    if d.kind == "food" or d.kind == "drink" then
        M.hunger = math.min(100, M.hunger + (d.hunger or 0))
        M.thirst = math.min(100, math.max(0, M.thirst + (d.thirst or 0)))
        M.energy = math.min(100, M.energy + (d.energy or 0))
        M.alcohol = math.min(2, M.alcohol + (d.alcohol or 0))
        return (d.kind == "food" and "Snědl jsi: " or "Vypil jsi: ") .. d.name
    elseif d.kind == "smoke" then
        M.stress = math.max(0, M.stress + (d.stress or 0))
        M.smoking = game.time() + 8
        return "Zapálil sis cigaretu."
    end
end

function M.Sleep(hours)
    M.energy = math.min(100, M.energy + hours * 12)
    M.hunger = math.max(0, M.hunger - hours * 1.2)
    M.thirst = math.max(0, M.thirst - hours * 1.8)
    M.alcohol = 0
    M.stress = math.max(0, M.stress - hours * 4)
end

function M.Serialize()
    return { M.hunger, M.thirst, M.energy, M.stress, M.alcohol }
end

function M.Deserialize(d)
    M.Reset()
    if type(d) == "table" then
        M.hunger, M.thirst, M.energy = tonumber(d[1]) or 85, tonumber(d[2]) or 85, tonumber(d[3]) or 90
        M.stress, M.alcohol = tonumber(d[4]) or 10, tonumber(d[5]) or 0
    end
end

return M
