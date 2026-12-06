-- Test fyziky strojů bez enginu (náhradní funkce místo světa):  lua tests/vehicles_physics.lua  (z kořene hry)
-- Ověřuje: suchá jízda, prokluz na mokré louce, plazení na mokrém poli, uvíznutí v mokré hlíně,
-- vytažení lanem a jízdu s plným vlekem.
package.path = "Assets/Scripts/?.lua;" .. package.path
local ground = "g"
_G.world = { spawn = function() return 1 end }
entity = { set_position = function() end, set_rotation = function() end, set_scale = function() end, destroy = function() end,
           material_color = function() end, set_visible = function() end }
physics = { raycast = function() return nil end }
anim = { play = function() end }
package.loaded["lef.world"] = { Height = function() return 0 end, GroundType = function() return ground end,
                                MeadowAt = function() return nil end }
package.loaded["lef.player"] = { Pos = function() return 0, 0, 0 end }
package.loaded["lef.farm"] = { MowStrip = function() return 0 end, FlushMachine = function() end }
local V = require("lef.vehicles")

local function drive(g, wet, secs)
    ground = g; V.list = {}
    local t = V.Spawn("tractor", 0, 0, 0)
    for _ = 1, secs * 60 do V.Step(t, 1 / 60, { throttle = 1, steer = 0 }, wet) end
    return t
end

local fails = 0
local function check(ok, msg) print((ok and "OK   " or "CHYBA ") .. msg); if not ok then fails = fails + 1 end end

local t = drive("r", 0, 10)
check(t.v * 3.6 > 30 and t.sink == 0, string.format("silnice za sucha %.0f km/h", t.v * 3.6))
t = drive("g", 1, 10)
check(t.spin > 0.05 and t.z > 40, string.format("mokrá louka: prokluz %.2f, ujel %.0f m", t.spin, t.z))
t = drive("p", 1, 10)
check(t.z > 5 and t.z < 40 and t.sink > 0.05, string.format("mokré pole: ujel %.0f m, zabořen %.0f cm", t.z, t.sink * 100))
t = drive("b", 1, 10)
check(t.z < 1 and t.sink > 0.22, string.format("mokrá hlína: uvízl (%.1f m, %.0f cm)", t.z, t.sink * 100))

ground = "g"; V.list = {}
local stuck = V.Spawn("tractor", 0, -9, 0); stuck.sink = 0.22
local tow = V.Spawn("tractor", 0, 0, 0)
V.AttachRope(tow, stuck, true)
for _ = 1, 600 do V.Step(tow, 1 / 60, { throttle = 1, steer = 0 }, 1) end
check(stuck.z + 9 > 5 and stuck.sink < 0.05, string.format("lano vytáhlo stroj o %.0f m", stuck.z + 9))

ground = "r"; V.list = {}
local t2 = V.Spawn("tractor", 0, 0, 0)
local tr = V.Spawn("trailer", 0, -5.65, 0); tr.hay = 1500
t2.hitch, tr.towedBy = tr, t2
for _ = 1, 600 do V.Step(t2, 1 / 60, { throttle = 1, steer = 0.5 }, 0) end
local hx, hz = t2.x - math.sin(math.rad(t2.yaw)) * t2.k.rear, t2.z - math.cos(math.rad(t2.yaw)) * t2.k.rear
local bar = math.sqrt((hx - tr.x) ^ 2 + (hz - tr.z) ^ 2)
check(math.abs(bar - tr.k.drawbar) < 0.01, string.format("vlek drží délku oje (%.2f m) v zatáčce", bar))

if fails > 0 then print(fails .. " chyb"); os.exit(1) end
print("vše v pořádku")
