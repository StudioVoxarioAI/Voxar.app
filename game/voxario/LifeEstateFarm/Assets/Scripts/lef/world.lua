-- Svět Life Estate Farm: krajina 4 x 4 km kolem statku podle Terrain/layout.json (tools/lef_terrain.py).
-- Fotorealistický terén z fotoskenů (tools/lef_textures.py), hustá tráva, kterou jde posekat (world.grass_cut,
-- engine ≥ 1.42), řeka, silnice, stavby ve skutečné velikosti s interiérem (tools/lef_farm.py) a remízky.
local M = { built = false, lights = {} }
local W = _G.world

local function readLayout()
    local text = fs.read("Terrain/layout.json")
    local data = text and json.decode(text)
    assert(data, "Terrain/layout.json chybí – spusťte tools/lef_terrain.py")
    return data
end

M.Layout = readLayout()
local L = M.Layout

function M.Height(x, z)
    local h = W.height(x, z)
    if type(h) == "table" then return h[1] or h.y or 0 end
    return h or 0
end

-- nejvyšší povrch (podlaha, schod, terén) pod bodem
function M.Ground(x, z, from, ignore)
    local y = M.Height(x, z)
    local top = from or (y + 30)
    local hit = physics.raycast(x, top, z, 0, -1, 0, top - y + 2, ignore)
    if hit and hit.point and hit.point.y > y - 0.05 then return hit.point.y end
    return y
end

local function surface(name, color, tile)
    return { texture = "Textures/terrain/" .. name .. "_albedo.jpg", surface = "Textures/terrain/" .. name .. "_surface.png",
             color = color, scale = tile }
end

function M.BuildTerrain()
    local half = L.size / 2
    M.terrain = W.terrain({ size = { L.size, L.size }, cell = 2, origin = { -half, -half },
        heightmap = "Terrain/farm_height.png", base_height = L.base, height_scale = L.range,
        detail = 0.25, detail_scale = 0.2, splatmap = "Terrain/farm_splat.png", tiling = 4,
        layers = { surface("louka", { 0.36, 0.45, 0.2 }, 0.8),
                   surface("blato", { 0.3, 0.24, 0.18 }, 0.9),
                   surface("sterk", { 0.5, 0.47, 0.42 }, 0.8),
                   surface("pole", { 0.32, 0.25, 0.18 }, 1.2) } })
    -- řeka a tůně: jedna hladina přes celou mapu, viditelná jen tam, kde je terén pod ní (koryto)
    M.water = W.water(0, L.water_y, 0, L.size, L.size, { style = "realistic", wave = 0.12, wavelength = 6,
        color = { 0.16, 0.22, 0.2 }, shallow = { 0.35, 0.42, 0.33 }, foam = 0.2 })
end

function M.BuildRoads()
    local tex = "Textures/build/asfalt"
    W.road({ points = L.road, width = 6.5, tile = 4, texture = tex .. "_basecolor.jpg", normal = tex .. "_normal.jpg",
             orm = tex .. "_orm.jpg", distance = 1500, taper = 0 })
end

-- obdélník -> body obvodu po krocích (plot)
local function perimeter(r, step, gap)
    local pts = {}
    local x0, z0, x1, z1 = r[1], r[2], r[3], r[4]
    local sides = { { x0, z0, x1, z0 }, { x1, z0, x1, z1 }, { x1, z1, x0, z1 }, { x0, z1, x0, z0 } }
    for si, s in ipairs(sides) do
        local dx, dz = s[3] - s[1], s[4] - s[2]
        local len = math.sqrt(dx * dx + dz * dz)
        local n = math.floor(len / step)
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local x, z = s[1] + dx * t, s[2] + dz * t
            -- vrata uprostřed strany k dvoru (průchod pro hráče a kolečko)
            local mid = math.abs(t - 0.5) * len < (gap or 0) and si == 4
            if not mid then pts[#pts + 1] = { x, M.Height(x, z), z, math.deg(math.atan(dx, dz)) + 90, 1 } end
        end
    end
    return pts
end

-- plot: souvislá neviditelná stěna kapslí podél dílů plotu (kolize sloupků po 3 m nestačí – mezi nimi se dalo projít)
-- pts = díly plotu {x, y, z, yaw, s}, len = délka dílu (m); kreslí se jen viditelné díly, stěna jen koliduje
function M.FenceWall(pts, len, r, h)
    local out = {}
    local n = math.max(1, math.floor(len / 0.45 + 0.5))
    for _, p in ipairs(pts) do
        local a = math.rad(p[4] - 90)
        local dx, dz = math.sin(a), math.cos(a)
        for i = 0, n do
            local s = (i / n - 0.5) * len
            local x, z = p[1] + dx * s, p[3] + dz * s
            out[#out + 1] = { x, M.Height(x, z), z, 0, 1 }
        end
    end
    local id = W.instances("Models/farm/fence.glb", out, { distance = 1, shadow = false, collider = "capsule", radius = r or 0.15, height = h or 1.3 })
    entity.set_visible(id, false)
    return id
end

function M.BuildFarm()
    M.buildings = {}
    for _, b in ipairs(L.buildings) do
        local y = M.Height(b.x, b.z)
        local id = W.spawn(b.model, b.x, y, b.z, { yaw = b.yaw, name = b.name, collider = "mesh" })
        M.buildings[b.id] = { id = id, x = b.x, y = y, z = b.z, yaw = b.yaw, def = b }
    end
    -- ploty kolem luk (vrata na straně k dvoru)
    local fences = {}
    for _, m in ipairs(L.meadows) do
        for _, p in ipairs(perimeter(m.rect, 3.0, 3.0)) do fences[#fences + 1] = p end
    end
    W.instances("Models/farm/fence.glb", fences, { distance = 400, collider = "capsule", radius = 0.12, height = 1.4 })
    M.FenceWall(fences, 3.0)
    -- světla v domě (svítí večer a v noci) – teplé žárovky v místnostech
    local h = M.buildings.farmhouse
    local function lamp(lx, ly, lz, r)
        M.lights[#M.lights + 1] = W.spawn("light", h.x + lx, h.y + ly, h.z + lz,
            { light = { color = { 1.0, 0.82, 0.62 }, intensity = 10, range = r or 7 } })
    end
    lamp(-4.5, 2.6, 0.5); lamp(4.4, 2.6, 0.0); lamp(0.0, 2.6, 3.5); lamp(-3.5, 7.4, 0.0, 6); lamp(3.5, 7.4, 0.0, 6)
    local s = M.buildings.shop
    for _, p in ipairs({ { -4.0, 0.0 }, { 5.0, 0.0 } }) do
        local a = math.rad(s.yaw)
        local x, z = s.x + p[1] * math.cos(a) + p[2] * math.sin(a), s.z - p[1] * math.sin(a) + p[2] * math.cos(a)
        M.lights[#M.lights + 1] = W.spawn("light", x, s.y + 3.0, z, { light = { color = { 0.95, 0.97, 1.0 }, intensity = 12, range = 9 } })
    end
    -- lampa na dvoře
    M.lights[#M.lights + 1] = W.spawn("light", 6, M.Height(6, 8) + 4.2, 8,
        { light = { color = { 1.0, 0.78, 0.5 }, intensity = 14, range = 16, night_only = true } })
end

function M.BuildTrees()
    local groups = {}
    for _, t in ipairs(L.trees) do
        local list = groups[t[1]]
        if not list then list = {}; groups[t[1]] = list end
        list[#list + 1] = { t[2], M.Height(t[2], t[3]) - 0.1, t[3], t[4], t[5] }
    end
    for kind, list in pairs(groups) do
        W.instances("Models/nature/" .. kind .. ".glb", list, { distance = 650, collider = "capsule", radius = 0.35, height = 6,
            wind = 0.3 })
        W.instances("Models/nature/" .. kind .. "_far.glb", list, { distance = 2400, min_distance = 570, shadow = false })
    end
end

-- tráva roste na vrstvě louky; ne v budovách, na dvoře, na cestách
function M.BuildGrass(density)
    local exclude = {}
    for _, b in ipairs(L.buildings) do exclude[#exclude + 1] = { b.x, b.z, b.r + 1.5 } end
    M.grass = W.grass({ models = { "Models/nature/grass_clump_0.glb", "Models/nature/grass_clump_1.glb",
                                   "Models/nature/grass_clump_2.glb" },
        layers = { 1 }, avoid_layers = { 3, 4 }, threshold = 0.35, density = density or 8.0, radius = 75,
        min_scale = 0.85, max_scale = 1.45, max_slope = 40, min_height = L.water_y + 0.3, wind = 0.14, tint = 0.22,
        exclude = exclude })
end

function M.Build()
    if M.built then return end
    M.BuildTerrain()
    M.BuildRoads()
    M.BuildFarm()
    M.BuildTrees()
    M.BuildGrass()
    M.built = true
end

-- povrch pod bodem (mapa po 4 m z generátoru): "g" louka, "b" hlína / bláto, "s" štěrk, "p" pole, "r" silnice
function M.GroundType(x, z)
    local road = L.road
    if road then
        for i = 1, #road - 1 do
            local ax, az, bx, bz = road[i][1], road[i][2], road[i + 1][1], road[i + 1][2]
            if x >= math.min(ax, bx) - 6 and x <= math.max(ax, bx) + 6 then
                local vx, vz = bx - ax, bz - az
                local t = math.max(0, math.min(1, ((x - ax) * vx + (z - az) * vz) / (vx * vx + vz * vz)))
                local dx, dz = x - (ax + vx * t), z - (az + vz * t)
                if dx * dx + dz * dz < 3.6 * 3.6 then return "r" end
            end
        end
    end
    local g = L.ground
    if not g then return "g" end
    local col = math.floor((x - g.origin[1]) / g.cell)
    local row = math.floor((z - g.origin[2]) / g.cell)
    local r = g.rows[row + 1]
    if not r or col < 0 or col >= #r then return "g" end
    return r:sub(col + 1, col + 1)
end

-- louka, ve které bod leží
function M.MeadowAt(x, z)
    for _, m in ipairs(L.meadows) do
        local r = m.rect
        if x > r[1] and x < r[3] and z > r[2] and z < r[4] then return m end
    end
end

-- budova, ve které bod leží (místní souřadnice modelu)
function M.Local(id, x, z)
    local b = M.buildings[id]
    local a = math.rad(b.yaw)
    local dx, dz = x - b.x, z - b.z
    return dx * math.cos(a) - dz * math.sin(a), dx * math.sin(a) + dz * math.cos(a), b
end

function M.ToWorld(id, lx, lz)
    local b = M.buildings[id]
    local a = math.rad(b.yaw)
    return b.x + lx * math.cos(a) + lz * math.sin(a), b.z - lx * math.sin(a) + lz * math.cos(a), b
end

return M
