-- Hráč: kapsle (fyzika enginu), fotorealistická postava, kamera z třetí i první osoby (V).
--   WASD pohyb, Shift běh, Ctrl pomalu, Space skok, myš rozhlížení (zamčený kurzor), kolečko + Shift = vzdálenost kamery.
--   Mokrá tráva po dešti klouže (pomalejší rozjezd i brzdění), bláto zpomaluje.
local world = require("lef.world")
local M = { cam = { yaw = 180, pitch = 12, distance = 4.2, fp = false }, facing = 180, speed = 0, vx = 0, vz = 0,
            walkSpeed = 1.6, runSpeed = 3.6, sprintSpeed = 6.2, inputEnabled = true, slow = 1.0 }
local sin, cos, rad, deg, sqrt, exp, max, min, atan = math.sin, math.cos, math.rad, math.deg, math.sqrt, math.exp, math.max, math.min, math.atan

M.Models = {
    m = { work = "Models/people/man_work.glb", casual = "Models/people/man_casual.glb", height = 1.8 },
    f = { work = "Models/people/woman_work.glb", casual = "Models/people/woman_casual.glb", height = 1.68 },
}

function M.ModelFor(a)
    local g = M.Models[a.gender] or M.Models.m
    return g[a.outfit] or g.work, g.height * (a.height or 1)
end

function M.Pos()
    local p = M.body and entity.get_position(M.body)
    if not p then return 0, 0, 0 end
    return p.x or p[1], p.y or p[2], p.z or p[3]
end

function M.Create(a, x, z, yaw)
    M.Destroy()
    M.appearance = a
    local y = world.Ground(x, z)
    M.body = _G.world.spawn("cylinder", x, y + 1.0, z, { visible = false, name = "Player", tag = "player",
        character = { radius = 0.3, height = 1.7, step = 0.32, slope = 48 } })
    local model, h = M.ModelFor(a)
    M.view = _G.world.spawn(model, x, y, z, { fit = h, name = a.name or "Hráč", yaw = yaw or 180 })
    M.camera = entity.find("Camera")
    M.facing = yaw or 180
    M.cam.yaw = yaw or 180
    M.cam.x = nil
    M.anim = nil
    M.footOffset = nil
    M.Play("Farm_Idle")
end

function M.Destroy()
    if M.view then entity.destroy(M.view) end
    if M.body then entity.destroy(M.body) end
    M.view, M.body = nil, nil
end

function M.Teleport(x, z, yaw, fromY)          -- fromY: paprsek z této výšky (pod střechou/přístřeškem)
    local y = world.Ground(x, z, fromY)
    entity.set_position(M.body, x, y + 1.0, z)
    entity.set_velocity(M.body, 0, 0, 0)
    M.vx, M.vz = 0, 0
    if yaw then M.facing = yaw; M.cam.yaw = yaw end
    M.cam.x = nil
end

function M.Play(clip, fade, loop)
    if M.anim == clip or not M.view then return end
    M.anim = clip
    anim.play(M.view, clip, fade or 0.18, loop ~= false)
end

-- jednorázová akce (sečení, nabírání, jídlo)
function M.Action(clip, dur, speed)
    M.actionT = game.time() + (dur or 1.0)
    M.anim = clip
    anim.play(M.view, clip, 0.12, false, true)
    anim.speed(M.view, speed or 1)
end

local function angleLerp(a, b, t)
    local d = (b - a + 540) % 360 - 180
    return a + d * t
end

-- povrch pod hráčem: bláto (vrstva 2 splat mapy se nedá číst z Lua – použijí se cesty a břeh řeky z layoutu)
function M.Surface()
    return M.surface or "grass"
end

function M.Update(dt, opts)
    if not M.body then return end
    opts = opts or {}
    local c = M.cam
    local fx, fz = sin(rad(c.yaw)), cos(rad(c.yaw))
    local rx, rz = -fz, fx
    local ix, iz = 0, 0
    if M.inputEnabled then
        if input.key("W") or input.key("Up") then iz = iz + 1 end
        if input.key("S") or input.key("Down") then iz = iz - 1 end
        if input.key("D") or input.key("Right") then ix = ix + 1 end
        if input.key("A") or input.key("Left") then ix = ix - 1 end
    end
    local mx, mz = fx * iz + rx * ix, fz * iz + rz * ix
    if M.autoMove then mx, mz = M.autoMove[1], M.autoMove[2] end   -- samotest: chůze daným směrem (svět x, z)
    local ml = sqrt(mx * mx + mz * mz)
    if ml > 1 then mx, mz, ml = mx / ml, mz / ml, 1 end
    local spd = M.runSpeed
    if M.inputEnabled and input.key("Shift") and ml > 0 and not opts.heavy then spd = M.sprintSpeed
    elseif (M.inputEnabled and input.key("Ctrl")) or opts.walk then spd = M.walkSpeed end
    if opts.heavy then spd = min(spd, 2.4) end
    if opts.barrow then spd = min(spd, 1.7) end            -- s kolečkem jen chůze (klip Farm_BarrowWalk)
    spd = spd * M.slow * (opts.speedScale or 1)
    -- přilnavost: mokrá tráva a bláto = pomalejší rozjezd i brzdění (klouže)
    local grip = opts.grip or 14
    local k = 1 - exp(-grip * dt)
    M.vx = M.vx + (mx * spd - M.vx) * k
    M.vz = M.vz + (mz * spd - M.vz) * k
    local jump = (M.inputEnabled and input.pressed("Space") and not opts.heavy) and 5.2 or 0
    local grounded = physics.move_character(M.body, M.vx, M.vz, jump)
    if jump > 0 then M.Action("Jump_Full_Short", 0.8) end
    M.speed = sqrt(M.vx * M.vx + M.vz * M.vz)
    if c.fp then
        M.facing = c.yaw   -- v první osobě se tělo točí s pohledem
    elseif ml > 0.05 then
        M.facing = angleLerp(M.facing, deg(atan(mx, mz)), 1 - exp(-10 * dt))
    elseif opts.faceCamera then
        M.facing = angleLerp(M.facing, c.yaw, 1 - exp(-8 * dt))
    end

    local px, py, pz = M.Pos()
    local th = world.Ground(px, pz, py + 0.4, M.body)
    if grounded then
        local measured = py - th
        if not M.footOffset then M.footOffset = measured
        elseif math.abs(measured - M.footOffset) < 0.3 then M.footOffset = M.footOffset + (measured - M.footOffset) * (1 - exp(-2 * dt)) end
    end
    local gy = py - (M.footOffset or 0.85)
    if grounded and math.abs(gy - th) < 0.3 then gy = th end
    if M.viewY and grounded and math.abs(gy - M.viewY) < 0.5 then gy = M.viewY + (gy - M.viewY) * (1 - exp(-20 * dt)) end
    M.viewY = gy
    entity.set_position(M.view, px, gy, pz)
    entity.set_rotation(M.view, 0, M.facing, 0)
    if M.actionT and game.time() < M.actionT then return end
    M.actionT = nil
    M.Locomotion(M.view, M.speed, opts.carry, M.hold, opts.barrow)
end

-- chůze/běh/stání podle rychlosti; klipy Farm_* jsou spočítané z kostry (tools/lef_people_anim.py)
-- a rychlost přehrávání odpovídá délce kroku, takže nohy neklouzou
M.NATURAL_WALK, M.NATURAL_RUN = 0.60, 1.63   -- m/s na metr výšky postavy
function M.LocoClip(speed, carry, hold, barrow)
    if barrow then
        -- obě ruce na rukojetích kolečka (lef/farm.lua staví kolečko do rukou podle lef/grips.lua barrow)
        if speed > 0.3 then return "Farm_BarrowWalk", M.NATURAL_WALK end
        return "Farm_Barrow", nil
    end
    if speed > 2.2 then return "Farm_Run", M.NATURAL_RUN end
    if speed > 0.3 then return carry and "Farm_Carry" or (hold and "Farm_HoldWalk" or "Farm_Walk"), M.NATURAL_WALK end
    return hold and "Farm_Hold" or "Farm_Idle", nil
end
function M.Locomotion(view, speed, carry, hold, barrow)
    local clip, nat = M.LocoClip(speed, carry, hold, barrow)
    local _, h = M.ModelFor(M.appearance or {})
    if view == M.view then M.Play(clip) end
    if nat then anim.speed(view, max(0.5, min(2.3, speed / (nat * h)))) else anim.speed(view, 1) end
end

-- výška očí (první osoba): z kosti hlavy, jinak z výšky postavy
function M.EyeY()
    local _, h = M.ModelFor(M.appearance or {})
    return (M.viewY or 0) + h * 0.93
end

function M.ToggleView()
    M.cam.fp = not M.cam.fp
    if M.view then entity.set_visible(M.view, not M.cam.fp) end
    M.cam.x = nil
end

function M.UpdateCamera(dt, look)
    if not M.camera or not M.body then return end
    local c = M.cam
    if look then
        local dx, dy = input.mouse_delta()
        local sens = (M.sensitivity or 1.0) * 0.12
        c.yaw = c.yaw - dx * sens
        c.pitch = max(-80, min(80, c.pitch + dy * sens * (M.invertY and -1 or 1)))
        -- Shift + kolečko mění vzdálenost kamery (bez Shiftu kolečko přepíná akční lištu)
        local w = input.wheel()
        if w ~= 0 and input.key("Shift") and not c.fp then c.distance = max(1.6, min(9, c.distance - w * 0.5)) end
    end
    local px, _, pz = M.Pos()
    local cp, sp = cos(rad(c.pitch)), sin(rad(c.pitch))
    local fx, fy, fz = sin(rad(c.yaw)) * cp, -sp, cos(rad(c.yaw)) * cp
    if c.fp then
        local ey = M.EyeY()
        local x, y, z = px + sin(rad(c.yaw)) * 0.12, ey, pz + cos(rad(c.yaw)) * 0.12
        -- opilost: jemné kymácení pohledu
        local sway = (M.drunk or 0)
        local t = game.time()
        entity.set_position(M.camera, x, y, z)
        entity.set_rotation(M.camera, -c.pitch + sin(t * 0.9) * sway * 4, c.yaw + 180 + sin(t * 0.6) * sway * 6, sin(t * 0.7) * sway * 5)
        c.x, c.y, c.z = x, y, z
        return
    end
    -- třetí osoba: přes rameno, kamera se nezanoří do zdi ani terénu
    local tx, ty, tz = px + cos(rad(c.yaw)) * 0.45, (M.viewY or 0) + 1.62, pz - sin(rad(c.yaw)) * 0.45
    local dist = c.distance
    local hit = physics.raycast(tx, ty, tz, -fx, -fy, -fz, dist + 0.3, M.body)
    if hit and hit.distance then dist = max(0.4, min(dist, hit.distance - 0.25)) end
    local wx, wy, wz = tx - fx * dist, ty - fy * dist, tz - fz * dist
    local ground = world.Height(wx, wz) + 0.3
    if wy < ground then wy = ground end
    local k = 1 - exp(-20 * dt)
    c.x = c.x and c.x + (wx - c.x) * k or wx
    c.y = c.y and c.y + (wy - c.y) * k or wy
    c.z = c.z and c.z + (wz - c.z) * k or wz
    local dx, dy, dz = tx + fx * 4 - c.x, ty + fy * 4 - c.y, tz + fz * 4 - c.z
    entity.set_position(M.camera, c.x, c.y, c.z)
    local sway = (M.drunk or 0)
    local t = game.time()
    entity.set_rotation(M.camera, deg(atan(dy, sqrt(dx * dx + dz * dz))) + sin(t * 0.9) * sway * 3,
        deg(atan(-dx, -dz)) + sin(t * 0.6) * sway * 4, sin(t * 0.7) * sway * 4)
end

-- směr pohledu (pro interakce před hráčem)
function M.Forward()
    local c = M.cam
    return sin(rad(c.yaw)), cos(rad(c.yaw))
end

return M
