-- Shared runtime helpers for every module: the run owner and local-player guard, handle
-- existence checks, terrain height, non-fatal presentation calls, owner-only frame events
-- and the frame builders every UI module shares. Configuration data and its derived rules
-- stay in SurvivorConfig.
SurvivorUtil = {}
do
    -- The playing hero's id and profile, read from its unit type (default hero otherwise).
    function SurvivorUtil.HeroOf(unit)
        local typeId = unit and GetUnitTypeId(unit)
        for _, id in ipairs(SurvivorConfig.heroOrder) do
            if SurvivorConfig.heroes[id].unitId == typeId then return id, SurvivorConfig.heroes[id] end
        end
        return SurvivorConfig.defaultHero, SurvivorConfig.heroes[SurvivorConfig.defaultHero]
    end
    -- The single human player who owns the run.
    function SurvivorUtil.Owner()
        return Player(SurvivorConfig.playerId)
    end
    -- Guards local-only presentation; reads GetLocalPlayer on every call rather than caching it.
    function SurvivorUtil.IsLocalPlayer()
        return GetLocalPlayer() == SurvivorUtil.Owner()
    end
    -- The one way a module calls a module that loads after it (or that a test replaces):
    -- each port resolves Module.Function at call time. spec maps a port name to
    -- {"Module", "Function"}; optional = true makes an absent module or function a no-op
    -- returning nil instead of an error; a function value is kept as written (a composite).
    function SurvivorUtil.LatePorts(spec)
        local ports = {}
        for name, target in pairs(spec) do
            if type(target) == "function" then
                ports[name] = target
            else
                local moduleName, functionName, optional = target[1], target[2], target.optional == true
                assert(type(moduleName) == "string" and type(functionName) == "string", "Invalid late port " .. tostring(name))
                ports[name] = function(...)
                    local module = _G[moduleName]
                    local call = module and module[functionName]
                    if call == nil then
                        if optional then return nil end
                        error("Missing late-bound " .. moduleName .. "." .. functionName, 2)
                    end
                    return call(...)
                end
            end
        end
        return ports
    end
    -- Frame lookups can return nil, 0 or a released handle.
    function SurvivorUtil.ValidFrame(frame)
        return frame ~= nil and frame ~= 0 and GetHandleId(frame) ~= 0
    end
    -- Rounds up. Warcraft's math.ceil returns 1 for a float zero (0.0, -0.0), and "/"
    -- always yields a float, so math.ceil(0 / 32) is 1 in the game but 0 in tests.
    function SurvivorUtil.Ceil(value)
        return -math.floor(-value)
    end
    -- A unit handle that still refers to a unit. RemoveUnit reports type 0 only from the
    -- next frame; until then the removed unit keeps its type and stays alive, so code that
    -- removes a unit forgets its own record in the same step instead of relying on this.
    function SurvivorUtil.UnitExists(unit)
        return unit ~= nil and GetUnitTypeId(unit) ~= 0
    end
    function SurvivorUtil.UnitLive(unit)
        return SurvivorUtil.UnitExists(unit) and UnitAlive(unit)
    end
    -- An item handle that still refers to an item (removed items report type 0).
    function SurvivorUtil.ItemExists(item)
        return item ~= nil and GetItemTypeId(item) ~= 0
    end
    -- Callers that collect cleanup errors keep their own existence check outside or inside the attempt.
    function SurvivorUtil.RemoveItemIfPresent(item)
        if SurvivorUtil.ItemExists(item) then RemoveItem(item) end
    end
    -- Terrain height at a point. One map-lifetime probe serves every module; never remove it.
    local terrainProbe = nil
    function SurvivorUtil.TerrainZ(x, y)
        if terrainProbe == nil then terrainProbe = Location(x, y) else MoveLocation(terrainProbe, x, y) end
        return GetLocationZ(terrainProbe)
    end
    -- Presentation (cues, notices, speech, screen flashes) called from hit, death or
    -- pickup loops. Like the screen-effect reset in SurvivorUI.BeginRun, a failure is
    -- reported but never ends the run; gameplay state changes stay outside this call.
    function SurvivorUtil.Present(label, action, ...)
        local ok, message = pcall(action, ...)
        if not ok then print("[AnyasLongNight presentation] " .. label .. ": " .. tostring(message)) end
        return ok
    end
    -- A combat actor's ALICE step. step(actor, dt) runs only while the run is live and the
    -- actor is not yet cleaned, and returns the actor's next interval; otherwise the actor
    -- idles for one minimum interval. Every combat module builds its actors on this guard.
    function SurvivorUtil.ActorStep(step)
        return function(actor)
            local dt = ALICE_Config.MIN_INTERVAL
            if not RunSession.IsRunning() or actor.cleaned then return dt end
            return step(actor, dt)
        end
    end
    -- Owner-only frame event. Bootstrap loads before the run owner, so the caller
    -- passes the failure handler (gameplay modules pass RunSession.Fail).
    function SurvivorUtil.BindFrameEvent(triggers, frame, event, callback, onError)
        assert(type(onError) == "function", "Frame events need a failure handler")
        local trigger = CreateTrigger()
        triggers[#triggers + 1] = trigger
        BlzTriggerRegisterFrameEvent(trigger, frame, event)
        TriggerAddAction(trigger, function()
            if GetTriggerPlayer() ~= SurvivorUtil.Owner() then return end
            local ok, message = pcall(callback)
            if not ok then onError(message) end
        end)
    end
    -- Frame builders shared by every UI module. A display-only text, anchored by point
    -- (FRAMEPOINT_TOP by default) to the same point of its parent; disabled so decorative
    -- children never intercept their parent's input.
    function SurvivorUtil.TextFrame(parent, name, width, height, x, y, point)
        point = point or FRAMEPOINT_TOP
        local frame = BlzCreateFrameByType("TEXT", name, parent, "", 0)
        BlzFrameSetSize(frame, width, height)
        BlzFrameSetPoint(frame, point, parent, point, x, y)
        BlzFrameSetTextAlignment(frame, TEXT_JUSTIFY_MIDDLE, TEXT_JUSTIFY_CENTER)
        BlzFrameSetEnable(frame, false)
        return frame
    end
    -- Frame setters that skip the native call while the frame already shows the value. Each
    -- UI module keeps its own cache: Reset() forgets every value (after the frames changed
    -- elsewhere, e.g. a new run), Forget(frame, key) one of them (visible, text, enabled,
    -- size or point).
    function SurvivorUtil.FrameCache()
        local states, cache = {}, {}
        local function State(frame)
            local state = states[frame]
            if not state then state = {}; states[frame] = state end
            return state
        end
        function cache.SetVisible(frame, visible)
            local state = State(frame)
            if state.visible ~= visible then BlzFrameSetVisible(frame, visible); state.visible = visible end
        end
        function cache.SetText(frame, text)
            local state = State(frame)
            if state.text ~= text then BlzFrameSetText(frame, text); state.text = text end
        end
        function cache.SetEnable(frame, enabled)
            local state = State(frame)
            if state.enabled ~= enabled then BlzFrameSetEnable(frame, enabled); state.enabled = enabled end
        end
        function cache.SetSize(frame, width, height)
            local state = State(frame)
            if state.width ~= width or state.height ~= height then
                BlzFrameSetSize(frame, width, height); state.width, state.height = width, height
            end
        end
        function cache.SetAbsPoint(frame, point, x, y)
            local state = State(frame)
            if state.point ~= point or state.x ~= x or state.y ~= y then
                BlzFrameClearAllPoints(frame)
                BlzFrameSetAbsPoint(frame, point, x, y); state.point, state.x, state.y = point, x, y
            end
        end
        function cache.Forget(frame, key)
            local state = states[frame]
            if not state then return end
            if key == "size" then state.width, state.height = nil, nil
            elseif key == "point" then state.point, state.x, state.y = nil, nil, nil
            else state[key] = nil end
        end
        function cache.Reset() states = {} end
        -- The frame's remembered values, for a module's own derived values (reset with them).
        cache.State = State
        return cache
    end
    -- A clicked button keeps focus, and hovering another one then flickers between the
    -- two highlights; toggling enable drops that focus.
    function SurvivorUtil.ReleaseFocus(frame)
        BlzFrameSetEnable(frame, false)
        BlzFrameSetEnable(frame, true)
    end
    -- A template backdrop that owns its geometry and the clickable content above it.
    -- Do not put it under a BUTTON at frame level 0.
    function SurvivorUtil.Backdrop(parent, template, context, width, height)
        local skin = BlzCreateFrame(template, parent, 0, context)
        assert(SurvivorUtil.ValidFrame(skin), "Missing UI backdrop: " .. template)
        BlzFrameSetSize(skin, width, height)
        BlzFrameSetAlpha(skin, 255)
        BlzFrameSetLevel(skin, 2)
        BlzFrameSetVisible(skin, true)
        return skin
    end
    -- A counter that tells a delayed callback (timer tick, close hook) from a newer one.
    -- Next() starts a new generation, which retires every callback that captured an older
    -- one; Current() is the generation to capture; Is(captured) holds until the next Next().
    -- Map lifetime: it only grows, so a stale callback never matches a later run either.
    function SurvivorUtil.Generation()
        local current = 0
        return {
            Next = function() current = current + 1; return current end,
            Current = function() return current end,
            Is = function(captured) return captured == current end,
        }
    end
    -- A fully transparent BACKDROP groups a tooltip-skinned panel without a mouse surface.
    function SurvivorUtil.FramedPanel(parent, name, context, width, height)
        local frame = BlzCreateFrameByType("BACKDROP", name, parent, "", 0)
        BlzFrameSetTexture(frame, "AnyasLongNightUI\\Transparent.tga", 0, true)
        BlzFrameSetSize(frame, width, height)
        BlzFrameSetEnable(frame, false)
        local skin = SurvivorUtil.Backdrop(frame, "CustomTooltipBackgroundTemplate", context, width, height)
        BlzFrameSetAllPoints(skin, frame)
        BlzFrameSetLevel(skin, 1)
        BlzFrameSetEnable(skin, false)
        return frame
    end
end
