-- The story scene engine: the open scene's actors, portrait proxies, camera shots, timed
-- choreography and cue sounds, and the one cleanup that releases them. SurvivorStory
-- decides which scene plays and what is said; the scene direction (cast and per-page
-- moves) lives in SurvivorStageData and plays through Cast and Direct.
SurvivorScene = {
    -- Non-hero, non-commandable selection proxies; their native models own the portrait.
    portraitIds = {anya = FourCC("hsPA"), putress = FourCC("hsPP")},
}
do
    -- Everything the open scene owns. Cleanup stops its timers and sounds, then swaps in
    -- a fresh NewScene() before any native call, so late callbacks only see the empty scene.
    local function NewScene()
        return {
            -- The hidden gameplay hero, the portrait owner and the proxy portrait units.
            hiddenHero = nil, portraitHero = nil, portraitUnits = {},
            -- Actor effects with their last pose, and the scene centre.
            sceneEffects = {}, actorStates = {}, sceneX = nil, sceneY = nil,
            -- Camera to restore, its bounds/focus, and the camera transition timer.
            camera = nil, cameraBounds = nil, cameraFocus = nil, cameraGuardTimer = nil,
            motion = nil, sceneSounds = {}, sceneSoundCache = {},
        }
    end
    local scene = NewScene()
    -- Portrait units and speaker actors share red team colour, independent of the run owner.
    -- A function, not a root-level handle: natives are only called once the scene runs.
    local function PortraitRed() return Player(0) end
    -- Map-lifetime: the scene generation only grows, so a stale close hook never matches.
    local sceneGeneration = SurvivorUtil.Generation()
    local StopMotion
    local Attempt = RunSession.Attempt
    local function StopAudio(release)
        local sounds = scene.sceneSounds
        -- Optional local cues must never stop a scene or its gameplay cleanup.
        for _, sound in ipairs(sounds) do pcall(StopSound, sound, release == true, false) end
    end
    local function SceneError(message)
        local ok, cleanup = pcall(SurvivorScene.Cleanup)
        if not ok then message = tostring(message) .. "\nStory cleanup: " .. tostring(cleanup) end
        return message
    end
    local function SceneTimerError(message)
        message = SceneError(message)
        if RunSession and RunSession.Fail then RunSession.Fail(message) else error(message) end
    end
    local function SetBounds(minX, minY, maxX, maxY)
        -- Same native corner order as Blizzard.j's SetCameraBoundsToRect.
        SetCameraBounds(minX, minY, minX, maxY, maxX, maxY, maxX, minY)
    end
    local function StopCameraTransition(errors)
        if not scene.cameraGuardTimer then return end
        local timer = scene.cameraGuardTimer
        scene.cameraGuardTimer = nil
        local ownErrors = errors == nil
        errors = errors or {}
        RunSession.CancelTimer(errors, "story camera timer", timer)
        if ownErrors and #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    local function GuardCamera(x, y, duration)
        StopCameraTransition()
        if SurvivorUtil.IsLocalPlayer() and scene.cameraBounds then
            -- Read the in-flight target too, so rapid page clicks do not cut an unfinished pan.
            local previous = duration > 0 and {x = GetCameraTargetPositionX(), y = GetCameraTargetPositionY()} or nil
            -- Keep the old and new targets available for the existing smooth pan.
            SetBounds(math.min(x, previous and previous.x or x) - 64,
                math.min(y, previous and previous.y or y) - 64,
                math.max(x, previous and previous.x or x) + 64,
                math.max(y, previous and previous.y or y) + 64)
            scene.cameraFocus = {x = x, y = y}
        end
        if duration <= 0 then return end
        -- One synchronized timer per transition; it never advances dialogue.
        local timer = CreateTimer()
        scene.cameraGuardTimer = timer
        TimerStart(timer, duration, false, function()
            if scene.cameraGuardTimer ~= timer then return end -- A new page/cleanup cancelled this shot.
            local ok, message = pcall(function()
                StopCameraTransition()
                if SurvivorUtil.IsLocalPlayer() and scene.cameraBounds then
                    SetBounds(x - 64, y - 64, x + 64, y + 64)
                end
            end)
            if not ok then SceneTimerError(message) end
        end)
    end
    local function FrameScene(x, y, distance, duration)
        -- Warcraft's 315 degrees looks down at 45 degrees; +45 looks up from underground.
        -- Aim slightly in front of the actors so they sit above the dialogue panel.
        GuardCamera(x, y - 220, duration)
        if not SurvivorUtil.IsLocalPlayer() then return end
        if duration == 0 then SetCameraPosition(x, y - 220)
        else PanCameraToTimed(x, y - 220, duration) end
        SetCameraField(CAMERA_FIELD_TARGET_DISTANCE, distance, duration)
        SetCameraField(CAMERA_FIELD_ANGLE_OF_ATTACK, 315, duration)
        SetCameraField(CAMERA_FIELD_ROTATION, 90, duration)
        SetCameraField(CAMERA_FIELD_ZOFFSET, 60, duration)
        SetCameraField(CAMERA_FIELD_ROLL, 0, duration)
    end
    local function CaptureCamera()
        if not SurvivorUtil.IsLocalPlayer() then return end
        scene.camera = {}
        -- Native bounds already exclude camera margins; do not add those margins again.
        scene.cameraBounds = {minX = GetCameraBoundMinX(), minY = GetCameraBoundMinY(),
            maxX = GetCameraBoundMaxX(), maxY = GetCameraBoundMaxY()}
        scene.cameraFocus = {x = GetCameraTargetPositionX(), y = GetCameraTargetPositionY()}
        for _, field in ipairs({CAMERA_FIELD_TARGET_DISTANCE, CAMERA_FIELD_ANGLE_OF_ATTACK, CAMERA_FIELD_ROTATION,
            CAMERA_FIELD_ZOFFSET, CAMERA_FIELD_ROLL}) do
            scene.camera[field] = GetCameraField(field)
            if field == CAMERA_FIELD_ANGLE_OF_ATTACK or field == CAMERA_FIELD_ROTATION or field == CAMERA_FIELD_ROLL then
                scene.camera[field] = scene.camera[field] * bj_RADTODEG
            end
        end
    end
    -- Releases the open scene in the fixed order: selected hero shown and selected, then
    -- portrait units removed, then actors hidden and destroyed, then the camera restored.
    function SurvivorScene.Cleanup()
        sceneGeneration.Next()
        local errors = {}
        -- Invalidate every visual callback before destroying the objects it can reach.
        if StopMotion then StopMotion(false, errors) end
        StopCameraTransition(errors)
        StopAudio(true)
        if SurvivorStage.SetDialogueAmbience then pcall(SurvivorStage.SetDialogueAmbience, false) end
        -- Detach the whole scene before any native call; the released sounds go with it.
        local old = scene
        scene = NewScene()
        local hero, restoreHero = old.hiddenHero, old.hiddenHero or old.portraitHero
        local units, effects, states = old.portraitUnits, old.sceneEffects, old.actorStates
        local restoreCamera, restoreBounds, hadPortrait = old.camera, old.cameraBounds, old.portraitHero ~= nil
        if hadPortrait then Attempt(errors, "portrait selection", function()
            if SurvivorUtil.IsLocalPlayer() then ClearSelection() end
        end) end
        if hero then Attempt(errors, "hero visibility", function()
            if SurvivorUtil.UnitExists(hero) then ShowUnit(hero, true) end
        end) end
        if restoreHero then Attempt(errors, "hero selection", function()
            if SurvivorUtil.UnitLive(restoreHero)
                and SurvivorUtil.IsLocalPlayer() then
                ClearSelection()
                SelectUnit(restoreHero, true)
            end
        end) end
        -- Detach the native portrait from the proxy before removing that unit.
        -- SurvivorUI restores its HUD containers only after this cleanup returns.
        for _, unit in pairs(units) do
            Attempt(errors, "portrait visibility", function()
                if SurvivorUtil.UnitExists(unit) then ShowUnit(unit, false) end
            end)
            Attempt(errors, "portrait unit", function()
                if SurvivorUtil.UnitExists(unit) then RemoveUnit(unit) end
            end)
        end
        for _, effect in ipairs(effects) do
            -- DestroyEffect can leave the model's death animation on screen.
            -- Hide geometry and move any lingering emitters below the terrain first.
            Attempt(errors, "story effect visibility", function() BlzSetSpecialEffectAlpha(effect, 0) end)
            local state = states[effect]
            if state then Attempt(errors, "story effect position", function()
                BlzSetSpecialEffectPosition(effect, state.x, state.y, -10000)
            end) end
            -- Each operation is independent: a failed hide must not prevent removal.
            Attempt(errors, "story effect", function() DestroyEffect(effect) end)
        end
        if restoreCamera and SurvivorUtil.IsLocalPlayer() then
            if restoreBounds then Attempt(errors, "camera bounds", function()
                SetBounds(restoreBounds.minX, restoreBounds.minY, restoreBounds.maxX, restoreBounds.maxY)
            end) end
            Attempt(errors, "game camera", function() ResetToGameCamera(0) end)
            for field, value in pairs(restoreCamera) do Attempt(errors, "camera field", function()
                SetCameraField(field, value, 0)
            end) end
            Attempt(errors, "hero camera", function()
                if SurvivorUtil.UnitLive(restoreHero) then
                    SetCameraPosition(GetUnitX(restoreHero), GetUnitY(restoreHero))
                    SetCameraTargetController(restoreHero, 0, 0, false)
                end
            end)
        end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    -- Opens a staged scene around the stage's scene point: hides the gameplay hero and
    -- frames the opening shot. Returns the scene centre.
    function SurvivorScene.Begin(hero)
        SurvivorScene.Cleanup()
        assert(SurvivorUtil.UnitLive(hero), "Story scene needs the live gameplay hero")
        scene.hiddenHero = hero
        ShowUnit(hero, false)
        if SurvivorStage.SetDialogueAmbience then pcall(SurvivorStage.SetDialogueAmbience, true) end
        local bounds = bj_mapInitialPlayableArea
        local point = SurvivorStage.ScenePoint and SurvivorStage.ScenePoint()
        local x, y = point and point.x or GetRectCenterX(bounds),
            point and point.y or GetRectCenterY(bounds)
        scene.sceneX, scene.sceneY = x, y
        CaptureCamera()
        if SurvivorUtil.IsLocalPlayer() then ResetToGameCamera(0) end
        FrameScene(x, y, 1350, 0)
        return x, y
    end
    function SurvivorScene.BeginPortraits(hero, createUnits)
        if not hero then return end -- Compatibility for old text-only briefing callers.
        assert(SurvivorUtil.UnitLive(hero), "Story portraits need the live gameplay hero")
        scene.portraitHero = hero
        if not scene.camera then CaptureCamera() end
        -- Text-only compatibility callers retain their current shot.
        if not scene.sceneX then
            GuardCamera(scene.cameraFocus and scene.cameraFocus.x or GetUnitX(hero), scene.cameraFocus and scene.cameraFocus.y or GetUnitY(hero), 0)
        end
        if not createUnits then return end
        -- ALICE hooks CreateUnit itself; exclude these types before its automatic registration.
        if ALICE_ExcludeTypes then ALICE_ExcludeTypes(SurvivorScene.portraitIds.anya, SurvivorScene.portraitIds.putress) end
        local bounds = bj_mapInitialPlayableArea
        local focusX, focusY = scene.sceneX or GetUnitX(hero), scene.sceneY or GetUnitY(hero)
        local minX, maxX, minY, maxY = GetRectMinX(bounds) + 128, GetRectMaxX(bounds) - 128,
            GetRectMinY(bounds) + 128, GetRectMaxY(bounds) - 128
        local corner, distance = nil, -1
        for _, point in ipairs({{x = minX, y = minY, inward = 1}, {x = minX, y = maxY, inward = 1},
            {x = maxX, y = minY, inward = -1}, {x = maxX, y = maxY, inward = -1}}) do
            local score = (point.x - focusX)^2 + (point.y - focusY)^2
            if score > distance then corner, distance = point, score end
        end
        for i, entry in ipairs({{speaker = "안야", id = SurvivorScene.portraitIds.anya},
            {speaker = "퓨트리스", id = SurvivorScene.portraitIds.putress}}) do
            -- Kept visible at a far map corner: hiding/scaling the proxy can also hide its portrait.
            -- Red player ownership matches the actors; pause and stripped abilities prevent orders.
            local x, y = corner.x + (i - 1) * 64 * corner.inward, corner.y
            local unit = CreateUnit(PortraitRed(), entry.id, x, y, 270)
            if unit then scene.portraitUnits[entry.speaker] = unit end
            assert(unit and GetUnitTypeId(unit) == entry.id, "Missing story portrait unit " .. entry.speaker)
            SetUnitColor(unit, PLAYER_COLOR_RED)
            SetUnitInvulnerable(unit, true)
            -- The selected portrait shows its HP bar; mirror the player hero's current and maximum HP.
            BlzSetUnitMaxHP(unit, BlzGetUnitMaxHP(hero))
            SetWidgetLife(unit, GetWidgetLife(hero))
            SetUnitPathing(unit, false)
            -- Correct any engine spawn adjustment on a blocked editor corner after removing pathing.
            SetUnitX(unit, x); SetUnitY(unit, y)
            for _, ability in ipairs({"Amov", "Aatk", "AInv"}) do UnitRemoveAbility(unit, FourCC(ability)) end
            PauseUnit(unit, true)
        end
    end
    function SurvivorScene.SelectSpeaker(speaker)
        if not scene.portraitHero or not SurvivorUtil.IsLocalPlayer() then return end
        ClearSelection()
        local unit = scene.portraitUnits[speaker]
        if SurvivorUtil.UnitExists(unit) then SelectUnit(unit, true) end
        -- "수색 기록" and summary pages deliberately have a neutral, unselected portrait.
    end
    -- The gameplay hero a staged scene hid, or nil for a text-only scene.
    function SurvivorScene.HiddenHero() return scene.hiddenHero end
    -- A conversation close hook for the current scene. A replaced UI can still hold an
    -- older hook; it must not remove the actors or camera state of a newer scene.
    function SurvivorScene.CloseHook()
        local generation = sceneGeneration.Current()
        return function()
            if sceneGeneration.Is(generation) then SurvivorScene.Cleanup() end
        end
    end
    local function Actor(model, x, y, scale, colorPlayer)
        local effect = AddSpecialEffect(model, x, y)
        assert(effect, "Could not create story actor")
        scene.sceneEffects[#scene.sceneEffects + 1] = effect
        scene.actorStates[effect] = {x = x, y = y, height = 0, yaw = 0}
        BlzSetSpecialEffectScale(effect, scale or 1)
        if colorPlayer then BlzSetSpecialEffectColorByPlayer(effect, colorPlayer) end
        return effect
    end
    local function Scenery(key, model, x, y, scale, angle, tint)
        -- Landmarks belong to the stage; scene cleanup only removes actors and picked-up props.
        -- Text-only/presentation callers can omit the optional stage scenery API.
        if SurvivorStage.SceneProp then return SurvivorStage.SceneProp(key, model, x, y, scale, angle, tint) end
    end
    local function Move(effect, x, y, height)
        local state = assert(scene.actorStates[effect], "Missing story actor state")
        BlzSetSpecialEffectPosition(effect, x, y, SurvivorUtil.TerrainZ(x, y) + (height or 0))
        state.x, state.y, state.height = x, y, height or 0
    end
    local function Yaw(effect, angle)
        BlzSetSpecialEffectYaw(effect, angle)
        assert(scene.actorStates[effect], "Missing story actor state").yaw = angle
    end
    local function Animation(effect, animation)
        -- Native call failures fall back to idle; the engine must confirm each model's actual sequences.
        if animation and animation ~= ANIM_TYPE_STAND then
            if pcall(BlzPlaySpecialEffect, effect, animation) then return end
        end
        BlzPlaySpecialEffect(effect, ANIM_TYPE_STAND)
    end
    -- Built-in path evidence: https://gist.github.com/Frotty/a622509439dbf29c609a0292a3ccd893
    local cuePaths = {
        step1 = [[Sound\Units\Footsteps\HeroStep1.wav]],
        step2 = [[Sound\Units\Footsteps\HeroStep2.wav]],
        inspect = [[Sound\Interface\PickUpItem.wav]],
    }
    local function Cue(kind)
        if not SurvivorUtil.IsLocalPlayer() or type(CreateSound) ~= "function" then return end
        local sound = scene.sceneSoundCache[kind]
        local ok = pcall(function()
            if not sound then
                sound = CreateSound(cuePaths[kind], false, false, false, 0, 0, "DefaultEAXON")
                if not sound or sound == 0 then return end
                scene.sceneSoundCache[kind] = sound
                scene.sceneSounds[#scene.sceneSounds + 1] = sound
            else
                StopSound(sound, false, false)
            end
            SetSoundVolume(sound, kind == "inspect" and 14 or 18)
            StartSound(sound)
        end)
        if not ok and sound then pcall(StopSound, sound, false, false) end
    end
    local function Pose(effect, x, y, targetX, targetY, options)
        options = options or {}
        return {effect = effect, x = x, y = y, height = options.height or 0,
            yaw = Atan2(targetY - y, targetX - x), gesture = options.gesture,
            animated = options.animated ~= false}
    end
    StopMotion = function(snap, errors)
        local previous = scene.motion
        scene.motion = nil -- A saved callback cannot reach either the old or the next page.
        StopAudio()
        if not previous then return end
        local ownErrors = errors == nil
        errors = errors or {}
        RunSession.CancelTimer(errors, "story motion timer", previous.timer)
        if snap then Attempt(errors, "story final pose", previous.finish) end
        if ownErrors and #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    local function Choreograph(targets, duration, instant, cue, after)
        StopMotion(true)
        local function Finish()
            for _, target in ipairs(targets) do
                Move(target.effect, target.x, target.y, target.height)
                Yaw(target.effect, target.yaw)
                if target.animated then Animation(target.effect, ANIM_TYPE_STAND) end
            end
            if after then after() end
        end
        if instant then Finish(); return end
        local transitions, walking = {}, false
        for _, target in ipairs(targets) do
            local state = assert(scene.actorStates[target.effect], "Missing story actor state")
            local moving = (target.x - state.x)^2 + (target.y - state.y)^2 > 1
            transitions[#transitions + 1] = {target = target, x = state.x, y = state.y, height = state.height,
                yaw = state.yaw, turn = (target.yaw - state.yaw + math.pi) % (2 * math.pi) - math.pi}
            if target.animated then
                Animation(target.effect, moving and ANIM_TYPE_WALK or target.gesture or ANIM_TYPE_STAND)
                walking = walking or moving
            end
        end
        local cues = cue == "steps" and walking
            and {{at = duration * 0.22, kind = "step1"}, {at = duration * 0.65, kind = "step2"}}
            or cue == "inspect" and {{at = duration * 0.25, kind = "inspect"}} or {}
        local timer = CreateTimer()
        local current = {timer = timer, finish = Finish, elapsed = 0}
        scene.motion = current
        -- Native visual time runs while the session/ALICE clocks remain paused. It never advances a page.
        TimerStart(timer, 0.03, true, function()
            if scene.motion ~= current then return end
            local ok, message = pcall(function()
                current.elapsed = math.min(duration, current.elapsed + 0.03)
                local progress = current.elapsed / duration
                local eased = progress * progress * (3 - 2 * progress)
                for _, entry in ipairs(transitions) do
                    local target = entry.target
                    Move(target.effect, entry.x + (target.x - entry.x) * eased,
                        entry.y + (target.y - entry.y) * eased, entry.height + (target.height - entry.height) * eased)
                    Yaw(target.effect, entry.yaw + entry.turn * eased)
                end
                for _, pending in ipairs(cues) do
                    if not pending.played and current.elapsed >= pending.at then
                        pending.played = true
                        Cue(pending.kind)
                    end
                end
                if current.elapsed >= duration then
                    scene.motion = nil
                    local errors = {}
                    RunSession.CancelTimer(errors, "story motion timer", timer)
                    Finish()
                    if #errors > 0 then error(table.concat(errors, "\n"), 0) end
                end
            end)
            if not ok then SceneTimerError(message) end
        end)
    end
    -- Runs a scene's setup; a failure releases the scene and reports both errors.
    function SurvivorScene.Run(action)
        local ok, message = pcall(action)
        if not ok then error(SceneError(message), 0) end
    end
    SurvivorScene.Error = SceneError
    -- A stage scene's props (SurvivorStageData): scenery belongs to the stage, actors to the
    -- scene. Props that depend on the page (picked up, inspected) are returned for PageProps.
    function SurvivorScene.PlaceProps(props, x, y, finding)
        local placed = {}
        for _, prop in ipairs(props or {}) do
            if finding or not prop.needsFinding then
                local effect
                if prop.kind == "scenery" then
                    effect = Scenery(prop.key, prop.model, x + prop.x, y + prop.y, prop.scale, prop.angle, prop.tint)
                else
                    effect = Actor(prop.model, x + prop.x, y + prop.y, prop.scale)
                    if prop.tint then BlzSetSpecialEffectColor(effect, prop.tint[1], prop.tint[2], prop.tint[3]) end
                    if prop.yaw then Yaw(effect, prop.yaw) end
                end
                if effect and (prop.hideFrom or prop.recolor) then placed[#placed + 1] = {prop = prop, effect = effect} end
            end
        end
        return placed
    end
    function SurvivorScene.PageProps(placed, page)
        for _, entry in ipairs(placed) do
            local prop, effect = entry.prop, entry.effect
            if prop.hideFrom then BlzSetSpecialEffectAlpha(effect, page >= prop.hideFrom and 0 or 255) end
            if prop.recolor then
                local color = page >= prop.recolor.from and prop.recolor.after or prop.recolor.before
                BlzSetSpecialEffectColor(effect, color[1], color[2], color[3])
            end
        end
    end
    -- Places a scene's cast (direction.cast, in order) around the centre (x, y). models[name]
    -- is each actor's model; speakers wear the portrait red and stand idle, hidden actors
    -- start transparent. Returns the actor effects by name.
    function SurvivorScene.Cast(cast, models, x, y)
        local actors = {}
        for _, member in ipairs(cast) do
            actors[member.actor] = Actor(assert(models[member.actor], "Unknown scene actor " .. member.actor),
                x + member.x, y + member.y, member.scale, member.speaker and PortraitRed() or nil)
        end
        for _, member in ipairs(cast) do
            if member.hidden then BlzSetSpecialEffectAlpha(actors[member.actor], 0) end
        end
        for _, member in ipairs(cast) do
            local yaw = member.yaw or member.facing and Atan2(member.facing[1], member.facing[2])
            if yaw then Yaw(actors[member.actor], yaw) end
        end
        for _, member in ipairs(cast) do
            if member.speaker then Animation(actors[member.actor], ANIM_TYPE_STAND) end
        end
        return actors
    end
    -- Gestures a direction names; looked up when played, after the natives exist.
    local function Gesture(name)
        if name == nil then return nil end
        assert(name == "spell", "Unknown scene gesture " .. tostring(name))
        return ANIM_TYPE_SPELL
    end
    -- Plays one page of a scene's direction on the actors Cast placed around (x, y): the
    -- page's moves over its duration (at once in a summary), its shown actors and its camera
    -- shot. A page past the list repeats the last entry. after runs once the moves end.
    function SurvivorScene.Direct(direction, actors, x, y, page, concise, after)
        local entry = direction.pages[math.min(page, #direction.pages)]
        local targets = {}
        for i, move in ipairs(entry.moves) do
            local effect = assert(actors[move.actor], "Unknown scene actor " .. tostring(move.actor))
            targets[i] = Pose(effect, x + move.x, y + move.y, x + move.face[1], y + move.face[2],
                {height = move.height, animated = move.animated, gesture = Gesture(move.gesture)})
        end
        for _, name in ipairs(entry.show or {}) do BlzSetSpecialEffectAlpha(actors[name], 255) end
        Choreograph(targets, entry.duration, concise, entry.cue, after)
        if entry.frame then
            FrameScene(x + entry.frame[1], y + entry.frame[2], entry.frame[3], concise and 0 or 0.48)
        end
    end
end
