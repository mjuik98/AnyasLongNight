-- Stage presentation owns reversible terrain/path patches, scenery, weather, sound and rectangle.
-- Tile IDs are also registered in the packaged war3map.w3e palette. The blocked walls, the
-- reachable grid and the point queries live in SurvivorStageGeometry; this module builds
-- and clears them with its presentation and answers the same queries for its callers.
SurvivorStage = {}
do
    local Geometry = SurvivorStageGeometry
    -- Stage content (names, texts, tiles, ambience, unit models) lives in SurvivorStageData.
    local themes = SurvivorStageData.stages
    for i, theme in ipairs(themes) do
        theme.ids = {melee = FourCC("sm0" .. i), ranged = FourCC("sr0" .. i), flying = FourCC("sf0" .. i), boss = FourCC("sb0" .. i)}
        theme.flying = theme.flying or [[Units\Undead\Gargoyle\Gargoyle.mdl]]
    end
    -- The arena this run plays in (Init) and who holds the ambience down. Cleanup swaps
    -- in a fresh NewRun() after detaching the rect, so a new field needs no second reset.
    local function NewRun()
        return {rect = nil, arena = nil, paintBounds = nil, dialogueAudioOwners = {}}
    end
    -- Everything the applied stage shows: scenery, weather and ambience and the terrain
    -- cells it repainted (its geometry: SurvivorStageGeometry). ClearPresentation swaps in a
    -- fresh NewPresentation() (the current view) before restoring any of them natively.
    local function NewPresentation()
        return {
            effects = {}, sceneProps = {}, currentTheme = nil, weather = nil, sound = nil, soundVolume = nil,
            painted = {}, paintedCells = {},
        }
    end
    local run, view = NewRun(), NewPresentation()
    local function RefreshAmbienceVolume()
        local volume = next(run.dialogueAudioOwners) and 8 or 18
        if view.sound and view.soundVolume ~= volume then
            -- This is our loop's gain, independent of the player's master sound setting.
            local ok = pcall(SetSoundVolume, view.sound, volume)
            if ok then view.soundVolume = volume end
        end
    end
    function SurvivorStage.SetDialogueAmbience(enabled, owner)
        owner = owner or "story"
        run.dialogueAudioOwners[owner] = enabled and true or nil
        RefreshAmbienceVolume()
    end
    -- Teardown attempts every native restore; a failed item is skipped, never replayed.
    local AttemptEach = RunSession.AttemptEach
    -- Every stage-specific model, tile and layout comes from SurvivorStageData.stages[index].dressing;
    -- the index itself only seeds the deterministic variation.
    local footprint = SurvivorStageData.models.footprint
    local function Dressing(index) return themes[index].dressing end
    local function Variation(seed, salt)
        -- Local deterministic variation never consumes combat/loot random numbers.
        local value = math.sin(seed * 12.9898 + salt * 78.233) * 43758.5453
        return value - math.floor(value)
    end
    local function Inside(x, y, margin)
        margin = margin or 128
        return run.arena and x >= run.arena.minX + margin and x <= run.arena.maxX - margin
            and y >= run.arena.minY + margin and y <= run.arena.maxY - margin
    end
    local function InClearing(x, y)
        local cx, cy = (run.arena.minX + run.arena.maxX) / 2, (run.arena.minY + run.arena.maxY) / 2
        return (x - cx)^2 + (y - cy)^2 < 420^2
    end
    local OnOwnedWall = Geometry.OnOwnedWall
    local function Terrain(index, x, y, tile, blighted, background)
        -- Own a single terrain cell, including its authored variation and blight.
        -- Background texture includes blocked ground; height, water, cliffs and pathing stay authored.
        x, y = math.floor(x / 128) * 128 + 64, math.floor(y / 128) * 128 + 64
        if background then
            if x < run.paintBounds.minX or x > run.paintBounds.maxX or y < run.paintBounds.minY or y > run.paintBounds.maxY then return end
        elseif not Inside(x, y) or (IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY) and not OnOwnedWall(x, y)) then
            return
        end
        local key = x .. ":" .. y
        if not view.paintedCells[key] then
            local cell = {x = x, y = y, tile = GetTerrainType(x, y),
                variation = GetTerrainVariance(x, y), blighted = IsPointBlighted(x, y)}
            view.painted[#view.painted + 1], view.paintedCells[key] = cell, cell
        end
        local variant = math.floor(Variation(math.floor(x / 128) * 31 + math.floor(y / 128) * 17, index) * 4)
        SetTerrainType(x, y, FourCC(tile), variant, 1, 1)
        if blighted ~= nil then SetBlightPoint(SurvivorUtil.Owner(), x, y, blighted) end
    end
    -- Restores the cells of a view that ClearPresentation already detached.
    local function RestoreTerrain(errors, restore)
        AttemptEach(errors, "stage terrain", restore, function(cell)
            SetTerrainType(cell.x, cell.y, cell.tile, cell.variation, 1, 1)
            SetBlightPoint(SurvivorUtil.Owner(), cell.x, cell.y, cell.blighted)
        end)
    end
    local function Ground(effect, x, y)
        BlzSetSpecialEffectZ(effect, SurvivorUtil.TerrainZ(x, y))
    end
    local function Scenery(model, x, y, scale, angle, color)
        local effect = AddSpecialEffect(model, x, y)
        if not effect then return end
        view.effects[#view.effects + 1] = effect
        Ground(effect, x, y)
        BlzSetSpecialEffectScale(effect, scale or 1)
        BlzSetSpecialEffectYaw(effect, angle or 0)
        BlzSetSpecialEffectColor(effect, color[1], color[2], color[3])
        -- Place persistent scenery in its idle sequence instead of a transient spawn sequence.
        BlzPlaySpecialEffect(effect, ANIM_TYPE_STAND)
        return effect
    end
    function SurvivorStage.SceneProp(key, model, x, y, scale, angle, tint)
        assert(view.currentTheme and run.rect, "Initialize stage presentation before scene scenery")
        if view.sceneProps[key] then return view.sceneProps[key] end
        if #view.effects >= 96 or not Inside(x, y, 32) then return end
        local effect = Scenery(model, x, y, scale, angle, tint or Dressing(view.currentTheme).tint)
        view.sceneProps[key] = effect
        return effect
    end
    local function Prop(index, model, x, y, scale, angle, tint)
        -- Reserve room for the same scenery viewed during the dialogue scene.
        if #view.effects >= 80 or x < run.arena.minX + 128 or x > run.arena.maxX - 128
            or y < run.arena.minY + 128 or y > run.arena.maxY - 128 or InClearing(x, y) then return end
        if IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY) and not OnOwnedWall(x, y) then return end
        return Scenery(model, x, y, scale, angle, tint or Dressing(index).tint)
    end
    local function Decorate(index, x, y, scale, seed, solid)
        if #view.effects >= 80 or x < run.arena.minX + 128 or x > run.arena.maxX - 128
            or y < run.arena.minY + 128 or y > run.arena.maxY - 128 or InClearing(x, y) then return end
        if not solid and IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY) then return end
        local dressing = Dressing(index)
        local models = dressing.pool
        local choice = 1 + math.floor(Variation(seed, 4) * #models)
        -- The pool's last model is a loose detail (bones) that does not describe a solid wall.
        if solid and not dressing.solidLast and choice == #models then choice = 1 end
        local model = models[choice]
        local color, shade = dressing.tint, 0.9 + Variation(seed, 7) * 0.1
        local effect = Scenery(model, x, y, scale, Variation(seed, 5) * math.pi * 2,
            {math.floor(color[1] * shade), math.floor(color[2] * shade), math.floor(color[3] * shade)})
        if effect then BlzSetSpecialEffectRoll(effect, (Variation(seed, 6) - 0.5) * (solid and 0.10 or 0.20)) end
    end
    local function TileAt(index, x, y)
        local patch = math.sin(x / 360 + index) + math.cos(y / 480 - index) + 0.35 * math.sin((x - y) / 190)
        return Dressing(index).ground(x, y, patch, math.sqrt(x * x + y * y))
    end
    local function PaintTerrain(index, cx, cy)
        -- Follow the real movement area, with a bounded sight buffer beyond it. A small
        -- central disc leaves the editor biome exposed as soon as the hero walks away.
        local border = Dressing(index).border
        local Ceil = SurvivorUtil.Ceil
        local minX, minY = Ceil((run.paintBounds.minX - 64) / 128) * 128 + 64,
            Ceil((run.paintBounds.minY - 64) / 128) * 128 + 64
        for x = minX, run.paintBounds.maxX, 128 do
            for y = minY, run.paintBounds.maxY, 128 do
                local dx, dy = x - cx, y - cy
                local edge = math.min(x - run.paintBounds.minX, run.paintBounds.maxX - x,
                    y - run.paintBounds.minY, run.paintBounds.maxY - y)
                local tile = border and edge < border.width and border.tile or TileAt(index, dx, dy)
                local blighted = themes[index].blight == true and dx * dx + dy * dy > 1000^2 and OnOwnedWall(x, y)
                Terrain(index, x, y, tile, blighted, true)
            end
        end
    end
    local function PaintConnectedPaths(index)
        local dressing = Dressing(index)
        local floor, verge = dressing.path, dressing.verge
        local targets = SurvivorStage.SearchPoints(index)
        local approach = SurvivorStage.LandmarkApproach()
        if approach then targets[#targets + 1] = approach end
        local visited = {}
        for _, point in ipairs(targets) do
            local node
            for _, candidate in ipairs(Geometry.Reachable()) do
                if candidate.x == point.x and candidate.y == point.y then node = candidate; break end
            end
            while node do
                local key = node.ix .. ":" .. node.iy
                if visited[key] then break end
                visited[key] = true
                Terrain(index, node.x, node.y, floor, false)
                if (node.ix + node.iy) % 3 == 0 then
                    Terrain(index, node.x + 128, node.y, verge, false)
                    Terrain(index, node.x, node.y - 128, verge, false)
                end
                node = node.parent
            end
        end
    end
    local function DressLandmark(index)
        -- The dominant silhouette occupies an already blocked wall. It cannot create
        -- invisible new obstacles or narrow the routes used by search objectives.
        local landmark = Dressing(index).landmark
        local wall = Geometry.Walls()[1]
        local x, y = (wall.x1 + wall.x2) / 2, (wall.y1 + wall.y2) / 2
        local function LandmarkProp(model, px, py, scale, angle, tint) return Prop(index, model, px, py, scale, angle, tint) end
        local vertical = wall.y2 - wall.y1 > wall.x2 - wall.x1
        local wallAngle = vertical and math.pi / 2 or 0
        LandmarkProp(landmark.model, x, y, landmark.scale, wallAngle)
        local flank = landmark.flank
        for _, direction in ipairs({-1, 1}) do
            local px, py = x + (vertical and 0 or direction * 190), y + (vertical and direction * 190 or 0)
            if flank.offset then px, py = x + direction * flank.offset[1], y + direction * flank.offset[2] end
            LandmarkProp(flank.model, px, py, 0.40, direction * 0.35)
        end
        for _, extra in ipairs(landmark.extras or {}) do
            LandmarkProp(extra.model, x + extra.x, y + extra.y, extra.scale,
                extra.alignWall and wallAngle or extra.angle, extra.tint)
        end
        -- A small forecourt and worn threshold tie the landmark to the surrounding ground.
        -- Terrain texture only: preserve editor height, water, cliffs and pathing.
        for a = -2, 2 do
            for b = 1, 3 do
                local px = x + (vertical and b * 128 or a * 128)
                local py = y + (vertical and a * 128 or -b * 128)
                if px > run.arena.minX + 128 and px < run.arena.maxX - 128 and py > run.arena.minY + 128 and py < run.arena.maxY - 128 then
                    Terrain(index, px, py, landmark.forecourt, false)
                end
            end
        end
        -- Low details stay beside the wall rather than hiding enemies in the clearing.
        for i = 1, 4 do
            LandmarkProp(landmark.detail, x + (vertical and 95 or (i - 2.5) * 85),
                y + (vertical and (i - 2.5) * 85 or -100), 0.16 + i * 0.025, i * 1.3)
        end
    end
    local function DressSearchRoute(index)
        -- Use the same reachable points as gameplay, rather than a competing decorative trail.
        -- Only low, nonblocking details occupy the open route; tall carts stay in existing walls.
        local route = Dressing(index).route
        for i, point in ipairs(SurvivorStage.SearchPoints(index)) do
            if route.footprints then
                for j = 1, 2 do
                    Prop(index, footprint, point.x - 40 + j * 36, point.y - 45 + j * 23,
                        0.28, route.footprints.angle, route.footprints.tint)
                end
            end
            for _, prop in ipairs(route.props or {}) do
                Prop(index, prop.model, point.x + prop.x, point.y + prop.y, prop.scale,
                    prop.angle or i * prop.turn, prop.tint)
            end
            if route.pointTile then Terrain(index, point.x, point.y, route.pointTile, false) end
            -- Broken patches around each real clue distinguish it from the connecting road.
            for a = -2, 2 do
                for b = -2, 2 do
                    if a * a + b * b <= 5 then
                        Terrain(index, point.x + a * 128, point.y + b * 128,
                            a * a + b * b <= 1 and route.clue or route.clueEdge, false)
                    end
                end
            end
        end
    end
    local function DressStage(index, cx, cy)
        -- Asymmetric clusters suggest burial plots, collapsed shelves and old courtyards.
        -- Tall silhouettes are restricted to blocked geometry and the outer scenery belt.
        local anchors = {{-1650, 780}, {1380, 1130}, {-1280, -1460}, {1720, -820}, {420, 1850}, {-620, -1920}}
        local scale = math.min(1, (run.arena.maxX - run.arena.minX - 512) / 4200, (run.arena.maxY - run.arena.minY - 512) / 4200)
        for group, point in ipairs(anchors) do
            local ax = cx + (point[1] + (Variation(index * 37 + group, 1) - 0.5) * 160) * scale
            local ay = cy + (point[2] + (Variation(index * 37 + group, 2) - 0.5) * 160) * scale
            if (ax - cx)^2 + (ay - cy)^2 > 1150^2 then
                local count = 2 + (group + index) % 2
                for i = 1, count do
                    local seed = index * 1000 + group * 20 + i
                    local angle, radius = Variation(seed, 8) * 2 * math.pi, math.sqrt(Variation(seed, 9)) * 200
                    Decorate(index, ax + math.cos(angle) * radius, ay + math.sin(angle) * radius,
                        i == 1 and 0.55 or 0.25 + Variation(seed, 3) * 0.25, seed, false)
                end
            end
        end
        -- The outer map already has the editor's town, trees and cliffs. Keep those silhouettes.
    end
    -- The geometry queries every gameplay module asks through this module.
    SurvivorStage.LineClear, SurvivorStage.FindPoint = Geometry.LineClear, Geometry.FindPoint
    SurvivorStage.LavaPoints, SurvivorStage.LandmarkApproach = Geometry.LavaPoints, Geometry.LandmarkApproach
    SurvivorStage.SearchPoints, SurvivorStage.ScenePoint = Geometry.SearchPoints, Geometry.ScenePoint
    -- Mixed silhouettes stay inside the blocked wall footprints; the landmark's own wall
    -- (the first) leaves its middle free for the landmark.
    local function DressWalls(index, walls)
        for wallIndex, wall in ipairs(walls) do
            local x1, y1, x2, y2 = wall.x1, wall.y1, wall.x2, wall.y2
            local length, vertical = math.max(x2 - x1, y2 - y1), y2 - y1 > x2 - x1
            local count = math.max(2, math.ceil(length / 150))
            for i = 1, count do
                local seed = index * 100 + wallIndex * 11 + i
                local x, y = (x1 + x2) / 2, (y1 + y2) / 2
                if vertical then y = y1 + (y2 - y1) * (i - 0.5) / count
                else x = x1 + (x2 - x1) * (i - 0.5) / count end
                if wallIndex ~= 1 or math.abs(i - (count + 1) / 2) > 1 then
                    Decorate(index, x + (Variation(seed, 1) - 0.5) * 28, y + (Variation(seed, 2) - 0.5) * 28,
                        0.65 + Variation(seed, 3) * 0.25, seed, true)
                end
            end
        end
    end
    function SurvivorStage.Get(index) return assert(themes[index], "Invalid stage theme") end
    -- Releases ownership before each native call and records failures in errors.
    local function ClearPresentation(errors)
        local old = view
        view = NewPresentation()
        Geometry.Clear(errors)
        RestoreTerrain(errors, old.painted)
        AttemptEach(errors, "stage effect", old.effects, DestroyEffect)
        local oldWeather, oldSound = old.weather, old.sound
        if oldWeather then
            RunSession.Attempt(errors, "weather disable", function() EnableWeatherEffect(oldWeather, false) end)
            RunSession.Attempt(errors, "weather", function() RemoveWeatherEffect(oldWeather) end)
        end
        if oldSound then RunSession.Attempt(errors, "ambience sound", function() StopSound(oldSound, true, false) end) end
    end
    local function Raise(errors)
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    function SurvivorStage.Cleanup()
        local errors = {}
        local oldRect = run.rect
        run = NewRun()
        Geometry.SetArena(nil)
        RunSession.Attempt(errors, "ambience volume", RefreshAmbienceVolume)
        ClearPresentation(errors)
        if oldRect then RunSession.Attempt(errors, "stage rect", function() RemoveRect(oldRect) end) end
        Raise(errors)
    end
    function SurvivorStage.Init(bounds)
        -- Presentation exists only with an arena rect, and Cleanup detaches the rect
        -- first. Re-cleaning a released stage would only repeat its ambience refresh.
        if run.rect ~= nil then SurvivorStage.Cleanup() end
        run.arena = bounds
        Geometry.SetArena(bounds)
        -- GetWorldBounds returns a new rectangle. Snapshot and release it immediately.
        local world = GetWorldBounds()
        run.paintBounds = {minX = math.max(bounds.minX - 1024, GetRectMinX(world) + 64),
            maxX = math.min(bounds.maxX + 1024, GetRectMaxX(world) - 64),
            minY = math.max(bounds.minY - 1024, GetRectMinY(world) + 64),
            maxY = math.min(bounds.maxY + 1024, GetRectMaxY(world) - 64)}
        RemoveRect(world)
        run.rect = Rect(bounds.minX, bounds.minY, bounds.maxX, bounds.maxY)
    end
    function SurvivorStage.Apply(index)
        assert(run.rect ~= nil, "Initialize stage arena first")
        local started, phase = SurvivorMetrics.Begin(), SurvivorMetrics.Begin()
        SurvivorMetrics.Count("stage.calls")
        local errors = {}
        ClearPresentation(errors)
        Raise(errors)
        SurvivorMetrics.End("stage.clear", phase)
        local theme = SurvivorStage.Get(index)
        view.currentTheme = index
        local cx, cy = (run.arena.minX + run.arena.maxX) / 2, (run.arena.minY + run.arena.maxY) / 2
        phase = SurvivorMetrics.Begin()
        DressWalls(index, Geometry.Build(index, Dressing(index).walls, cx, cy))
        SurvivorMetrics.End("stage.geometry", phase)
        phase = SurvivorMetrics.Begin()
        PaintTerrain(index, cx, cy)
        PaintConnectedPaths(index)
        SurvivorMetrics.End("stage.terrain", phase)
        phase = SurvivorMetrics.Begin()
        DressLandmark(index)
        DressSearchRoute(index)
        DressStage(index, cx, cy)
        SurvivorMetrics.Count("stage.terrain.cells", #view.painted)
        SurvivorMetrics.Count("stage.scenery.effects", #view.effects)
        SurvivorMetrics.End("stage.scenery", phase)
        local dnc = "Environment\\DNC\\DNC" .. theme.light .. "\\DNC" .. theme.light
        SetDayNightModels(dnc .. "Terrain\\DNC" .. theme.light .. "Terrain.mdl", dnc .. "Unit\\DNC" .. theme.light .. "Unit.mdl")
        SuspendTimeOfDay(true)
        SetFloatGameState(GAME_STATE_TIME_OF_DAY, theme.hour)
        FogMaskEnable(false)
        FogEnable(false)
        ResetTerrainFog()
        if theme.weather then view.weather = AddWeatherEffect(run.rect, FourCC(theme.weather)); EnableWeatherEffect(view.weather, true) end
        view.sound = CreateSound(theme.sound, true, false, false, 500, 500, "DefaultEAXON")
        if view.sound then RefreshAmbienceVolume(); StartSound(view.sound) end
        SurvivorMetrics.End("stage.apply", started)
    end
end
