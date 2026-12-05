-- Stage geometry: the walls a stage blocks (and the pathing they replaced), the reachable
-- route grid from the starting clearing, the lava burst points and the point queries the
-- gameplay modules use (line of sight, route points, the landmark approach). SurvivorStage
-- sets the arena, builds the geometry on Apply and clears it with its presentation; the
-- terrain paint, scenery, weather and sound stay there. Callers keep using the same
-- queries through SurvivorStage.
SurvivorStageGeometry = {}
do
    -- The arena this run plays in (SetArena; nil once the stage is cleaned up).
    local arena = nil
    -- Everything the applied stage blocked and derived: original pathing per blocked cell,
    -- the wall boxes, the reachable grid nodes and the scaled lava points. Clear swaps in
    -- a fresh NewLayout() before restoring any cell natively.
    local function NewLayout() return {cells = {}, walls = {}, reachable = {}, lava = {}} end
    local layout = NewLayout()
    function SurvivorStageGeometry.SetArena(bounds) arena = bounds end
    local function Centre() return (arena.minX + arena.maxX) / 2, (arena.minY + arena.maxY) / 2 end
    -- The wall boxes of the applied stage, first wall first (the landmark's wall).
    function SurvivorStageGeometry.Walls() return layout.walls end
    -- The reachable grid nodes; each node keeps its parent on the path to the clearing.
    function SurvivorStageGeometry.Reachable() return layout.reachable end
    function SurvivorStageGeometry.OnOwnedWall(x, y)
        for _, wall in ipairs(layout.walls) do
            if x >= wall.x1 and x <= wall.x2 and y >= wall.y1 and y <= wall.y2 then return true end
        end
        return false
    end
    function SurvivorStageGeometry.LineClear(ax, ay, bx, by)
        for _, wall in ipairs(layout.walls) do
            local low, high = 0, 1
            for axis = 1, 2 do
                local origin, delta = axis == 1 and ax or ay, axis == 1 and bx - ax or by - ay
                local lo, hi = axis == 1 and wall.x1 or wall.y1, axis == 1 and wall.x2 or wall.y2
                if math.abs(delta) < 0.001 then
                    if origin < lo or origin > hi then low = 2; break end
                else
                    local a, b = (lo - origin) / delta, (hi - origin) / delta
                    if a > b then a, b = b, a end
                    low, high = math.max(low, a), math.min(high, b)
                end
            end
            if low <= high then return false end
        end
        return true
    end
    local function BuildReachable(cx, cy)
        local queue, visited, head = {{x = cx, y = cy, ix = 0, iy = 0}}, {["0:0"] = true}, 1
        -- Geometry is fixed throughout this synchronous flood. Share overlapping
        -- margin/edge reads only within this build, before any later pathing edits.
        local pathing, reads = {}, 0
        local offsets = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
        local margins = {{0, 0}, {32, 0}, {-32, 0}, {0, 32}, {0, -32}}
        local function Blocked(x, y)
            local column = pathing[x]
            if not column then column = {}; pathing[x] = column end
            if column[y] == nil then
                column[y] = IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY)
                reads = reads + 1
            end
            return column[y]
        end
        while head <= #queue do
            local p = queue[head]; head = head + 1
            layout.reachable[#layout.reachable + 1] = p
            for _, offset in ipairs(offsets) do
                local ix, iy = p.ix + offset[1], p.iy + offset[2]
                local key, x, y = ix .. ":" .. iy, cx + ix * 128, cy + iy * 128
                if not visited[key] and math.abs(ix) <= 12 and math.abs(iy) <= 12 then
                    local valid = x > arena.minX + 96 and x < arena.maxX - 96 and y > arena.minY + 96 and y < arena.maxY - 96
                    -- A hero-sized margin at the node plus a continuous walkable edge.
                    for _, d in ipairs(margins) do
                        if not valid then break end
                        if Blocked(x + d[1], y + d[2]) then valid = false end
                    end
                    for i = 1, 4 do
                        if not valid then break end
                        if Blocked(p.x + (x - p.x) * i / 4, p.y + (y - p.y) * i / 4) then valid = false end
                    end
                    if valid then visited[key] = true; queue[#queue + 1] = {x = x, y = y, ix = ix, iy = iy, parent = p} end
                end
            end
        end
        SurvivorMetrics.Count("stage.reachability.pathingReads", reads)
        SurvivorMetrics.Count("stage.reachability.nodes", #layout.reachable)
    end
    function SurvivorStageGeometry.FindPoint(angle, distance, avoid)
        if not arena then return nil end
        local cx, cy = Centre()
        local tx, ty, best, score = cx + math.cos(angle) * distance, cy + math.sin(angle) * distance, nil, math.huge
        for _, p in ipairs(layout.reachable) do
            local valid = (p.x - cx)^2 + (p.y - cy)^2 >= 400^2
            for _, q in ipairs(avoid or {}) do if (p.x - q.x)^2 + (p.y - q.y)^2 < 320^2 then valid = false end end
            local value = (p.x - tx)^2 + (p.y - ty)^2
            if valid and value < score then best, score = p, value end
        end
        return best and {x = best.x, y = best.y} or nil
    end
    function SurvivorStageGeometry.LavaPoints() return layout.lava end
    function SurvivorStageGeometry.LandmarkApproach(avoid)
        if not arena or not layout.walls[1] then return nil end
        local wall = layout.walls[1]
        local cx, cy = Centre()
        local vertical = wall.y2 - wall.y1 > wall.x2 - wall.x1
        local x = vertical and wall.x2 + 192 or (wall.x1 + wall.x2) / 2
        local y = vertical and (wall.y1 + wall.y2) / 2 or wall.y1 - 192
        return SurvivorStageGeometry.FindPoint(Atan2(y - cy, x - cx), math.sqrt((x - cx)^2 + (y - cy)^2), avoid)
    end
    -- The one expedition route layout (encounters[index].search); the expedition and
    -- the stage paths both read it. Without explicit angles/distance, points spiral
    -- outward from the stage's own quadrant.
    function SurvivorStageGeometry.SearchPoints(index)
        local points, encounter = {}, SurvivorConfig.encounters[index]
        local search = encounter and encounter.search
        if not search then return points end
        for i = 1, search.count do
            local angle = search.angles and search.angles[i]
                or math.pi / 4 + (index - 1) * math.pi / 2 + (i - 1) * 0.85
            local point = search.mode == "study" and SurvivorStageGeometry.LandmarkApproach(points)
                or SurvivorStageGeometry.FindPoint(angle, search.distance or 650 + (i - 1) * 200, points)
            if point then points[#points + 1] = point end
        end
        return points
    end
    function SurvivorStageGeometry.ScenePoint()
        local point = SurvivorStageGeometry.LandmarkApproach()
        if not point or not arena then return nil end
        -- Leave space for the two actors and the final departure shot, even on a small arena.
        local margin = math.min(900, (arena.maxX - arena.minX) / 3, (arena.maxY - arena.minY) / 3)
        return {x = math.max(arena.minX + margin, math.min(arena.maxX - margin, point.x)),
            y = math.max(arena.minY + margin, math.min(arena.maxY - margin, point.y))}
    end
    -- Blocks the stage's wall boxes (dressing walls, scaled to the arena around cx, cy),
    -- places its lava points and floods the reachable grid. Returns the wall boxes.
    function SurvivorStageGeometry.Build(index, boxes, cx, cy)
        local scale = math.min(1, (arena.maxX - arena.minX - 384) / 2600, (arena.maxY - arena.minY - 384) / 2600)
        local seen = {}
        for _, box in ipairs(boxes) do
            local x1, y1 = math.floor((cx + box[1] * scale) / 32) * 32, math.floor((cy + box[2] * scale) / 32) * 32
            local x2, y2 = SurvivorUtil.Ceil((cx + box[3] * scale) / 32) * 32, SurvivorUtil.Ceil((cy + box[4] * scale) / 32) * 32
            layout.walls[#layout.walls + 1] = {x1 = x1, y1 = y1, x2 = x2, y2 = y2}
            for x = x1 + 16, x2 - 16, 32 do
                for y = y1 + 16, y2 - 16, 32 do
                    local key = x .. ":" .. y
                    if not seen[key] then
                        seen[key] = true
                        layout.cells[#layout.cells + 1] = {x = x, y = y, walkable = not IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY)}
                        SetTerrainPathable(x, y, PATHING_TYPE_WALKABILITY, false)
                    end
                end
            end
        end
        -- The stage's lava bursts (encounters[index].lava) scale with the arena like its walls.
        local lava = SurvivorConfig.encounters[index].lava
        for _, point in ipairs(lava and lava.points or {}) do
            layout.lava[#layout.lava + 1] = {x = cx + point.x * scale, y = cy + point.y * scale, radius = point.radius * scale}
        end
        BuildReachable(cx, cy)
        assert(#layout.reachable >= 40, "Stage paths must connect to the starting clearing")
        SurvivorMetrics.Count("stage.geometry.cells", #layout.cells)
        return layout.walls
    end
    -- Detaches the layout, then restores each blocked cell's original pathing. Only cells
    -- owned by this stage change; a failed cell is recorded in errors and skipped.
    function SurvivorStageGeometry.Clear(errors)
        local old = layout
        layout = NewLayout()
        RunSession.AttemptEach(errors, "stage pathing", old.cells, function(cell)
            SetTerrainPathable(cell.x, cell.y, PATHING_TYPE_WALKABILITY, cell.walkable)
        end)
    end
end
