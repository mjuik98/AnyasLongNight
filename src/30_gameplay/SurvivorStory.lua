-- Original side story leading to the campaign meeting, not a canonical retelling.
SurvivorStory = {
    title = "포세이큰: 안야의 긴 밤",
    premise = "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 목격됐다.\n안야가 길을 여는 동안, 퓨트리스는 그가 남긴 흔적을 살핀다.\n그가 왜 홀로 서쪽으로 걷는지는 아직 모른다.",
    notice = "공식 캠페인의 첫 만남 이전을 상상한 창작 외전",
    heroModel = [[Units\Forsaken\HeroAnya\HeroAnya.mdl]],
    -- Garek (Ugrk), the campaign's awakening Forsaken; the dialogue still never names him.
    figureModel = [[Units\Forsaken\Hero_ForsakenGarek\Hero_ForsakenGarek.mdl]],
    -- User-provided built-in Forsaken model; resolved from the game's own assets.
    putressModel = [[Units\Forsaken\Hero_Putress\Hero_Putress.mdl]],
    transportModel = [[Doodads\LordaeronSummer\Props\HayCart\HayCart.mdl]],
    supplyModel = [[Objects\InventoryItems\PotionGreen\PotionGreen.mdl]],
    -- Non-hero, non-commandable selection proxies; their native models own the portrait.
    portraitIds = {anya = FourCC("hsPA"), putress = FourCC("hsPP")},
    stages = {
        {clue = "스컬지 무리와 다른 방향으로 이어진 발자국.",
            nextGoal = "불타는 스트라솔름 시가지로 이어지는 발자국을 따라간다."},
        {clue = "불붙은 큰길을 피해 담장 가장자리로 돌아간 흔적.",
            nextGoal = "발자국이 이어진 스트라솔름 납골당을 살핀다."},
        {clue = "부서지지 않은 문과 안쪽에서 풀린 빗장. 발자국은 서쪽으로 향했다.",
            nextGoal = "로데론 수도 성문을 넘어 흔적의 주인을 계속 추적한다."},
        {clue = "같은 방향으로 이동한 스컬지 수색대의 흔적. 대상의 발자국은 배수로로 빠졌다.",
            nextGoal = "로데론 수도 하수구의 사슬 관문을 넘어 대상을 찾고, 퓨트리스와 함께 옮길 준비를 한다."},
        {clue = "하수구 봉쇄 너머에서 쓰러진 언데드를 발견했다. 지하 묘실로 옮겼지만, 이름은 아직 알지 못한다."},
    },
}
do
    -- The run's story record (journal clues and transcript). Reset swaps in a fresh
    -- NewRun(), so a new field needs no second reset list.
    local function NewRun()
        return {currentStage = 1, clues = {}, dialogue = {}, remembered = {}}
    end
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
    local run, scene = NewRun(), NewScene()
    -- Portrait units and speaker actors share red team colour, independent of the run owner.
    -- A function, not a root-level handle: natives are only called once the scene runs.
    local function PortraitRed() return Player(0) end
    -- Map-lifetime: the scene generation only grows, so a stale close hook never matches.
    local sceneGeneration = 0
    local StopMotion
    -- These preferences survive a retry; the current run's transcript does not.
    local summaryMode, seenScenes = false, {}
    local Attempt = RunSession.Attempt
    -- Everything the story asks of the layers above it: the expedition's findings and
    -- journal notes, and the conversation/speech UI. Those modules load after the story,
    -- so each call is late-bound (the same port shape as SurvivorCombat's outside).
    local outside = {
        Journal = function(index) return SurvivorExpedition.Journal(index) end,
        Finding = function(index) return SurvivorExpedition.GetFinding(index) end,
        -- A scene-specific reply when the expedition has one, otherwise its plain reply.
        Reply = function(index)
            return SurvivorExpedition.GetSceneReply and SurvivorExpedition.GetSceneReply(index)
                or SurvivorExpedition.GetReply(index)
        end,
        ClearSpeech = function() return SurvivorUI.ClearSpeech() end,
        ShowConversation = function(...) return SurvivorUI.ShowConversation(...) end,
    }
    local function StopAudio(release)
        local sounds = scene.sceneSounds
        -- Optional local cues must never stop a scene or its gameplay cleanup.
        for _, sound in ipairs(sounds) do pcall(StopSound, sound, release == true, false) end
    end
    local function SceneError(message)
        local ok, cleanup = pcall(SurvivorStory.Cleanup)
        if not ok then message = tostring(message) .. "\nStory cleanup: " .. tostring(cleanup) end
        return message
    end
    local function SceneTimerError(message)
        message = SceneError(message)
        if RunSession and RunSession.Fail then RunSession.Fail(message) else error(message) end
    end
    function SurvivorStory.SetSummaryMode(enabled) summaryMode = enabled == true end
    function SurvivorStory.SetStage(index) run.currentStage = index end
    function SurvivorStory.Remember(speaker, text)
        local key = run.currentStage .. ":" .. speaker .. ":" .. text
        if run.remembered[key] then return end
        run.remembered[key] = true
        run.dialogue[run.currentStage] = run.dialogue[run.currentStage] or {}
        run.dialogue[run.currentStage][#run.dialogue[run.currentStage] + 1] = {speaker = speaker, text = text}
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
    function SurvivorStory.Reset()
        -- Reset the run's story record even when scene cleanup fails, as Expedition.Reset does.
        local cleaned, cleanupError = pcall(SurvivorStory.Cleanup)
        run = NewRun()
        local cleared, clearError = pcall(outside.ClearSpeech)
        local errors = {}
        if not cleaned then errors[#errors + 1] = tostring(cleanupError) end
        if not cleared then errors[#errors + 1] = "speech: " .. tostring(clearError) end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    function SurvivorStory.Record(index)
        local entry = assert(SurvivorStory.stages[index], "Unknown story stage")
        run.clues[index] = {name = SurvivorStage.Get(index).name,
            text = entry.clue .. (entry.nextGoal and "\n다음 목표: " .. entry.nextGoal or "")}
    end
    function SurvivorStory.JournalChapters()
        local chapters = {}
        for i = 1, #SurvivorStory.stages do
            local clue, extra, pages = run.clues[i], outside.Journal(i), {}
            if clue or extra ~= "" then
                pages[#pages + 1] = (clue and clue.text or "주요 경로: 아직 확보하지 못함")
                    .. (extra ~= "" and "\n\n" .. extra or "")
            end
            for _, line in ipairs(run.dialogue[i] or {}) do
                pages[#pages + 1] = line.speaker .. "\n" .. line.text
            end
            if #pages > 0 then chapters[#chapters + 1] = {title = SurvivorStage.Get(i).name, pages = pages} end
        end
        return chapters
    end
    function SurvivorStory.Cleanup()
        sceneGeneration = sceneGeneration + 1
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
    local function BeginScene(hero)
        SurvivorStory.Cleanup()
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
    local function BeginPortraits(hero, createUnits)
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
        if ALICE_ExcludeTypes then ALICE_ExcludeTypes(SurvivorStory.portraitIds.anya, SurvivorStory.portraitIds.putress) end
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
        for i, entry in ipairs({{speaker = "안야", id = SurvivorStory.portraitIds.anya},
            {speaker = "퓨트리스", id = SurvivorStory.portraitIds.putress}}) do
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
    local function SelectSpeaker(speaker)
        if not scene.portraitHero or not SurvivorUtil.IsLocalPlayer() then return end
        ClearSelection()
        local unit = scene.portraitUnits[speaker]
        if SurvivorUtil.UnitExists(unit) then SelectUnit(unit, true) end
        -- "수색 기록" and summary pages deliberately have a neutral, unselected portrait.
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
    local function CreateScene(action)
        local ok, message = pcall(action)
        if not ok then error(SceneError(message), 0) end
    end
    local function Page(speaker, text) return {speaker = speaker, text = text} end
    local function RememberPages(pages)
        for _, page in ipairs(pages) do SurvivorStory.Remember(page.speaker, page.text) end
    end
    local function Conversation(key, title, pages, summary, onComplete, onPage, hero, finishLabel)
        -- Include the actual branch in the key: a newly discovered clue deserves its full scene.
        local parts = {key}
        for _, page in ipairs(pages) do parts[#parts + 1] = page.speaker .. ":" .. page.text end
        key = table.concat(parts, "\n")
        RememberPages(pages)
        local concise = summaryMode and seenScenes[key] == true
        local shown = concise and {Page("수색 기록", summary)} or pages
        local function RenderPage(page)
            local ok, message = pcall(function()
                SelectSpeaker(shown[page].speaker)
                if onPage then onPage(concise and #pages or page, concise) end
            end)
            if not ok then error(SceneError(message), 0) end
        end
        local ok, message = pcall(function()
            BeginPortraits(hero or scene.hiddenHero, not concise)
            local generation = sceneGeneration
            outside.ShowConversation(title .. (concise and " · 요약" or ""), shown, function()
                seenScenes[key] = true
                onComplete()
            end, RenderPage, function()
                -- A replaced UI can still hold an older close hook. It must not
                -- remove the actors or camera state of a newer story scene.
                if sceneGeneration == generation then SurvivorStory.Cleanup() end
            end, finishLabel)
        end)
        if not ok then error(SceneError(message), 0) end
    end
    function SurvivorStory.ShowBriefing(hero, onComplete)
        if type(hero) == "function" and onComplete == nil then onComplete, hero = hero, nil end
        SurvivorStory.Cleanup()
        local pages = {
            Page("퓨트리스", "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 있다더군. 여왕님께서 데려오라 하셨네."),
            Page("안야", "내가 길을 열게. 넌 흔적을 살피면서 따라와."),
            Page("퓨트리스", "리치왕의 목소리를 떨쳐 냈다면 꽤 흥미롭겠군. 연구소에서 살펴볼 만하겠어."),
            Page("안야", "연구 얘긴 만나고 나서 해. 무슨 일이 있었는지부터 들어 보자."),
        }
        CreateScene(function()
            local render
            if hero then
                local x, y = BeginScene(hero)
                local anya = Actor(SurvivorStory.heroModel, x - 160, y + 95, 1, PortraitRed())
                local putress = Actor(SurvivorStory.putressModel, x + 125, y + 165, 0.95, PortraitRed())
                Yaw(anya, Atan2(70, 285)); Yaw(putress, Atan2(100, 190))
                Animation(anya, ANIM_TYPE_STAND); Animation(putress, ANIM_TYPE_STAND)
                Scenery("briefing-grave", [[Doodads\Cityscape\Props\CityGrave\CityGrave0.mdl]], x - 285, y + 315, 0.6)
                for i = 1, 3 do
                    Scenery("briefing-footprint-" .. i, [[Objects\Spawnmodels\Other\IllidanFootprint\IllidanSpawnFootPrint0.mdl]],
                        x + 245 + i * 55, y + 270 + i * 24, 0.4, nil, {90, 95, 85})
                end
                render = function(page, concise)
                    if page == 1 then
                        Choreograph({Pose(putress, x + 125, y + 165, x - 160, y + 95)}, 0.36, concise)
                    elseif page == 2 then
                        Choreograph({Pose(anya, x - 70, y + 165, x + 340, y + 330)}, 0.54, concise, "steps")
                    elseif page == 3 then
                        Choreograph({Pose(putress, x + 125, y + 165, x + 355, y + 325,
                            {gesture = ANIM_TYPE_SPELL})}, 0.48, concise, "inspect")
                    else
                        Choreograph({Pose(anya, x + 80, y + 220, x + 500, y + 380),
                            Pose(putress, x + 125, y + 165, x + 80, y + 220)}, 0.66, concise, "steps")
                    end
                    if page == 1 or page == 4 then
                        FrameScene(x + (page == 4 and 110 or 20), y + (page == 4 and 210 or 160),
                            page == 4 and 1320 or 1280, concise and 0 or 0.48)
                    end
                end
            end
            Conversation("briefing", "수색을 시작하며", pages,
                "어둠의 여왕의 명으로 안야와 퓨트리스가 스트라솔름 폐허로 수색에 나섰다. 안야는 앞서 길을 열고, 퓨트리스는 흔적을 살피기로 했다.\n안야는 찾아낸 언데드에게 먼저 말을 걸어 볼 생각이었다.\n목격된 언데드는 무리와 떨어져 서쪽으로 움직이고 있었다.",
                onComplete, render, hero, "수색 준비")
        end)
    end
    local scenes = {
        {
            Page("퓨트리스", "여기서 무리와 갈라졌군. 다른 놈들은 폐허를 맴도는데, 혼자 묘지를 빠져나갔어."),
            Page("안야", "우리가 찾는 건 혼자 걸어간 쪽이겠네."),
            Page("퓨트리스", "그렇겠지. 정신까지 온전할지는 두고 봐야겠지만."),
            Page("안야", "일단 따라가 보자. 불타는 스트라솔름 시가지로 이어져."),
        },
        {
            Page("퓨트리스", "불붙은 큰길을 두고 담장 가장자리로 꺾였군. 불길을 피해 갔어."),
            Page("안야", "돌아가면 한참 멀 텐데. 급하게 도망친 건 아닌가 봐."),
            Page("퓨트리스", "불이 두려운 걸지도 모르지. 이 도시가 불타던 날을 기억한다면 말이야."),
            Page("안야", "발자국은 저 앞 스트라솔름 납골당으로 들어갔어."),
        },
        {
            Page("퓨트리스", "문은 부수지 않았네. 안쪽에서 빗장을 풀고 나갔어."),
            Page("안야", "문을 여는 법은 기억한 걸까?"),
            Page("퓨트리스", "머리보다 손이 먼저 움직인 걸지도 모르지. 문단속이 몸에 밴 자였나 보군."),
            Page("안야", "발자국은 서쪽, 로데론 수도로 가. 어디로 가는지 아는 거야."),
        },
        {
            Page("퓨트리스", "밤새 서쪽으로 걸어 여기까지 왔군. 검문소까지 세운 걸 보면, 스컬지 수색대도 같은 자를 쫓고 있어."),
            Page("안야", "서둘러야겠어. 저놈들이 먼저 찾게 둘 순 없어."),
            Page("퓨트리스", "발자국은 성문이 아니라 배수로로 빠졌네. 성 안 길을 아는 자야. 제 발로 따라오지 않을 수도 있으니, 수레는 내가 마련하지."),
            Page("안야", "좋아. 로데론 수도 하수구의 사슬 관문에서 만나. 내가 먼저 가 볼게."),
        },
    }
    local optionalObservations = {
        "자네가 본 발자국 말이야. 쓰러진 묘비를 돌아갔군. 다른 놈들은 그 위를 그냥 밟고 갔고.",
        "자네가 찾아낸 길로 계속 갔군. 재가 식은 담장 밑만 밟고 지나갔어.",
        "빗장에 손가락 자국이 남았군. 자네가 찾은 흔적이 이거였나.",
        "명령서엔 ‘이탈자 회수’라… 이름은 한 줄도 없군.",
    }
    -- Replaces a default reply only where it would no longer answer the changed second line.
    local optionalFollowUps = {[1] = "피할 줄 안다고 정신까지 온전하다는 뜻은 아니지만."}
    function SurvivorStory.ShowInterlude(index, hero, onComplete)
        run.currentStage = index
        local source = assert(scenes[index], "Unknown interlude")
        local pages = {}
        for i, page in ipairs(source) do pages[i] = Page(page.speaker, page.text) end
        -- Optional discoveries change what Anya knows, never invent a completed search.
        local finding = outside.Finding(index)
        local reply = finding and outside.Reply(index)
        if finding then pages[1] = Page("퓨트리스", optionalObservations[index]) end
        if reply then pages[2] = Page("안야", reply) end
        if finding and optionalFollowUps[index] then pages[3] = Page("퓨트리스", optionalFollowUps[index]) end
        -- Every discovery branch closes on the same concrete route and shared task.
        CreateScene(function()
            local x, y = BeginScene(hero)
            local anya = Actor(SurvivorStory.heroModel, x - 180, y + 80, 1, PortraitRed())
            local putress = Actor(SurvivorStory.putressModel, x + 150, y + 130, 0.95, PortraitRed())
            Yaw(anya, 0); Yaw(putress, math.pi)
            Animation(anya, ANIM_TYPE_STAND); Animation(putress, ANIM_TYPE_STAND)
            local gate, evidence, sample
            if index == 1 then
                for i = 1, 5 do
                    Scenery("interlude1-footprint-" .. i, [[Objects\Spawnmodels\Other\IllidanFootprint\IllidanSpawnFootPrint0.mdl]],
                        x + i * 55, y + 250 + i * 22, 0.4, nil, {90, 95, 85})
                end
                Scenery("interlude1-grave", [[Doodads\Cityscape\Props\CityGrave\CityGrave0.mdl]], x - 300, y + 280, 0.65)
            elseif index == 2 then
                Scenery("interlude2-rubble", [[Doodads\Ruins\Rocks\CliffRubble_Single\CliffRubble_Single0.mdl]], x + 350, y + 280, 0.65)
                Scenery("interlude2-crater", [[Doodads\Dungeon\Rocks\Cave_FieryCrator\Cave_FieryCrator.mdl]], x + 370, y + 330, 0.35)
                Scenery("interlude2-cart", SurvivorStory.transportModel, x + 380, y + 350, 0.55, nil, {95, 85, 75})
                sample = Actor(SurvivorStory.supplyModel, x + 260, y + 265, 0.45)
            elseif index == 3 then
                gate = Scenery("interlude3-gate", [[Doodads\LordaeronSummer\Terrain\Gate\Gate.mdl]],
                    x + 340, y + 300, 0.65, nil, {160, 190, 210})
            else
                for i = 1, 3 do
                    local patrol = Actor([[Units\Undead\Skeleton\Skeleton.mdl]], x + 350 + i * 75, y + 430, 0.8)
                    BlzSetSpecialEffectYaw(patrol, 0)
                end
                -- A recovered order is never shown when the courier search was not completed.
                if finding then
                    evidence = Actor([[Objects\InventoryItems\tomeBrown\tomeBrown.mdl]], x + 210, y + 230, 0.45)
                end
            end
            local summaries = {
                "스트라솔름 폐허에서 무리와 갈라진 발자국을 확인했다. 그가 왜 혼자 묘지를 빠져나갔는지는 아직 알 수 없다.",
                "불타는 시가지의 큰길 대신 담장 가장자리로 발자국이 이어졌다. 발자국은 스트라솔름 납골당으로 들어갔다.",
                "납골당의 문은 부서지지 않았고, 빗장은 안쪽에서 풀려 있었다. 발자국은 서쪽으로, 로데론 수도를 향해 이어졌다.",
                "스컬지 수색대도 같은 방향으로 그를 쫓고 있었다. 발자국은 배수로로 빠졌고, 퓨트리스는 수레를, 안야는 하수구의 마지막 봉쇄를 넘을 길을 맡기로 했다.",
            }
            local summary = (finding or summaries[index]) .. (reply and "\n안야: " .. reply or "")
                .. "\n다음 목표: " .. SurvivorStory.stages[index].nextGoal
            Conversation("interlude" .. index, SurvivorStage.Get(index).name, pages, summary, function()
                SurvivorStory.Record(index)
                onComplete()
            end, function(page, concise)
                local function Props()
                    if sample then BlzSetSpecialEffectAlpha(sample, page == 4 and 0 or 255) end
                    if evidence then BlzSetSpecialEffectAlpha(evidence, page >= 3 and 0 or 255) end
                    -- Inspection leaves the unlocked doorway intact.
                    if gate then BlzSetSpecialEffectColor(gate, page >= 2 and 185 or 160, 200, 220) end
                end
                if page == 1 then
                    Choreograph({Pose(putress, x + 235, y + 170, x + 320, y + 295)}, 0.54, concise, "steps", Props)
                elseif page == 2 then
                    Choreograph({Pose(anya, x - 70, y + 145, x + 320, y + 295)}, 0.54, concise, "steps", Props)
                elseif page == 3 then
                    local detailX, detailY = index == 2 and x + 260 or index == 4 and x + 210 or x + 340,
                        index == 2 and y + 265 or index == 4 and y + 230 or y + 300
                    Choreograph({Pose(putress, x + 235, y + 170, detailX, detailY,
                        {gesture = ANIM_TYPE_SPELL})}, 0.48, concise, "inspect", Props)
                else
                    Choreograph({Pose(anya, x + 10, y + 220, x + 520, y + 360),
                        Pose(putress, x + 170, y + 210, x + 10, y + 220)}, 0.66, concise, "steps", Props)
                end
                if page == 1 or page == 2 or page == 4 then
                    FrameScene(x + (page == 4 and 160 or page == 2 and 105 or 70),
                        y + (page == 4 and 230 or page == 2 and 210 or 160), page == 2 and 1120 or 1320,
                        concise and 0 or 0.48)
                end
            end, hero, "보상 선택")
        end)
    end
    -- Arrival scenes open stages 2-5 in the new place. They never repeat the previous
    -- scene's destination line; they set the mood and hint at the stage boss.
    local arrivals = {
        [2] = {
            Page("퓨트리스", "몇 해가 지났는데도 아직 타고 있군. 이 도시는 꺼질 줄을 몰라."),
            Page("안야", "열기 때문에 발자국이 금방 흐려지겠어. 서두르자."),
            Page("퓨트리스", "큰길은 피하게. 저 불길 속에서 뭔가 큰 게 움직이고 있어."),
        },
        [3] = {
            Page("안야", "방금까지 불바다였는데, 여긴 서리가 꼈어."),
            Page("퓨트리스", "냉기가 안쪽에서 새어 나오는군. 누군가 이 무덤에 파수꾼을 남겨 뒀어."),
            Page("안야", "발자국은 저 문까지 이어져. 막으면 치우고 가자."),
        },
        [4] = {
            Page("안야", "성문 앞에 검문소라니. 우리 집 앞마당인데."),
            Page("퓨트리스", "대담한 놈들이군. 저 깃발 아래 지휘하는 자가 있을 걸세."),
            Page("안야", "수색대보다 먼저야. 길은 내가 뚫을게."),
        },
        [5] = {
            Page("안야", "물소리뿐이야. 발자국은 저 사슬 너머로 이어져."),
            Page("퓨트리스", "늦진 않았군. 수레는 입구에 두고 왔네. 저 사슬엔 지켜보는 눈이 붙어 있어."),
            Page("안야", "그럼 그 눈부터 감겨 줘야겠네."),
        },
    }
    local arrivalSummaries = {
        [2] = "불타는 스트라솔름 시가지에 들어섰다. 큰길 쪽 불길 속에서 커다란 무언가가 움직이고 있었다.",
        [3] = "스트라솔름 납골당에는 서리가 끼어 있었다. 발자국이 이어진 문 앞을 파수꾼이 지키고 있었다.",
        [4] = "로데론 수도 성문 앞에 스컬지 수색대의 검문소가 서 있었다. 수색대를 지휘하는 자가 있었다.",
        [5] = "하수구에서 퓨트리스와 다시 만났다. 수레는 입구에 두었고, 발자국은 감시받는 사슬 너머로 이어졌다.",
    }
    function SurvivorStory.ShowArrival(index, hero, onComplete)
        local source = assert(arrivals[index], "Unknown arrival scene")
        run.currentStage = index
        SurvivorStory.Cleanup()
        local pages = {}
        for i, page in ipairs(source) do pages[i] = Page(page.speaker, page.text) end
        CreateScene(function()
            local render
            if hero then
                local x, y = BeginScene(hero)
                -- Both arrive together, except in the sewer where Putress already waits with the cart.
                local waiting = index == 5
                local anya = Actor(SurvivorStory.heroModel, x - 430, y - 60, 1, PortraitRed())
                local putress = Actor(SurvivorStory.putressModel, waiting and x + 150 or x - 330,
                    waiting and y + 175 or y - 120, 0.95, PortraitRed())
                Yaw(anya, Atan2(300, 520)); Yaw(putress, waiting and Atan2(-235, -580) or Atan2(380, 520))
                Animation(anya, ANIM_TYPE_STAND); Animation(putress, ANIM_TYPE_STAND)
                -- Scene-only props: the stage keeps its own landmarks once combat begins.
                if index == 2 then
                    Actor([[Doodads\Dungeon\Rocks\Cave_FieryCrator\Cave_FieryCrator.mdl]], x + 360, y + 330, 0.4)
                    Actor([[Doodads\Ruins\Rocks\CliffRubble_Single\CliffRubble_Single0.mdl]], x - 260, y + 300, 0.6)
                elseif index == 3 then
                    local frost = Actor([[Doodads\Cityscape\Props\CityGrave\CityGrave0.mdl]], x + 320, y + 320, 0.6)
                    BlzSetSpecialEffectColor(frost, 170, 200, 230)
                elseif index == 4 then
                    for i = 1, 3 do
                        local patrol = Actor([[Units\Undead\Skeleton\Skeleton.mdl]], x + 300 + i * 70, y + 420, 0.8)
                        Yaw(patrol, -math.pi / 2)
                    end
                else
                    Actor(SurvivorStory.transportModel, x + 300, y + 120, 0.6)
                end
                -- Page-one end marks; page two reads these instead of a possibly mid-walk position.
                local marks = {[anya] = {x = x - 150, y = y + 90},
                    [putress] = waiting and {x = x + 150, y = y + 175} or {x = x + 110, y = y + 150}}
                render = function(page, concise)
                    if page == 1 then
                        local targets = {Pose(anya, marks[anya].x, marks[anya].y, x + 300, y + 360)}
                        if not waiting then
                            targets[2] = Pose(putress, marks[putress].x, marks[putress].y, x + 300, y + 360)
                        end
                        Choreograph(targets, 0.66, concise, "steps")
                    elseif page == 2 then
                        local speaker = source[2].speaker == "안야" and anya or putress
                        local from, to = marks[speaker], marks[speaker == anya and putress or anya]
                        Choreograph({Pose(speaker, from.x, from.y, to.x, to.y,
                            {gesture = speaker == putress and ANIM_TYPE_SPELL or nil})}, 0.48, concise,
                            speaker == putress and "inspect" or nil)
                    else
                        Choreograph({Pose(anya, x - 30, y + 170, x + 400, y + 420),
                            Pose(putress, x + 120, y + 175, x + 400, y + 420)}, 0.66, concise, "steps")
                    end
                    if page == 1 or page == 3 then
                        FrameScene(x + (page == 3 and 90 or 0), y + (page == 3 and 200 or 150),
                            page == 3 and 1300 or 1350, concise and 0 or 0.48)
                    end
                end
            end
            Conversation("arrival" .. index, SurvivorStage.Get(index).name, pages,
                arrivalSummaries[index] .. "\n이번 목표: " .. SurvivorStage.Get(index).mission,
                onComplete, render, hero, "수색 준비")
        end)
    end
    function SurvivorStory.ShowEnding(hero, onComplete)
        run.currentStage = 5
        CreateScene(function()
            local x, y = BeginScene(hero)
            local anya = Actor(SurvivorStory.heroModel, x - 180, y + 80, 1, PortraitRed())
            local putress = Actor(SurvivorStory.putressModel, x + 190, y + 130, 0.95, PortraitRed())
            local figure = Actor(SurvivorStory.figureModel, x + 40, y + 280)
            local cart = Actor(SurvivorStory.transportModel, x - 230, y + 350, 0.75)
            BlzSetSpecialEffectAlpha(cart, 0)
            Scenery("ending-gate", [[Doodads\LordaeronSummer\Terrain\Gate\Gate.mdl]],
                x + 660, y + 670, 0.75, math.pi / 2, {125, 135, 150})
            -- Pale but recognizable; he must already lie still when the scene fades in.
            BlzSetSpecialEffectColor(figure, 150, 155, 150)
            BlzPlaySpecialEffect(figure, ANIM_TYPE_DEATH)
            BlzSetSpecialEffectTimeScale(figure, 4)
            Yaw(anya, 0.8); Yaw(putress, 2.4)
            Animation(anya, ANIM_TYPE_STAND); Animation(putress, ANIM_TYPE_STAND)
            local pages = {
                Page("안야", "여기 있어. 경비대 휘장을 달았고… 손엔 아직 열쇠 꾸러미를 쥐고 있어."),
                Page("퓨트리스", "수도 경비대였군. 그래서 하수구 길을 알았어. 집에 닿자 버티던 힘이 끊겼나 보군. 반응은 있지만, 언제 깨어날진 모르겠네."),
                Page("안야", "스트라솔름에서 여기까지 혼자 돌아온 거야. 이름은 깨어나면 물어보자."),
                -- Clearing the outer seals in the sewer is what opened the cart's way through the chains.
                Page("퓨트리스", outside.Finding(5) and "사슬을 풀어 둔 덕에 수레가 지나갈 길은 트였네. 자, 반대쪽을 잡게."
                    or "수레는 준비됐네. 자, 반대쪽을 잡게."),
                Page("수색 기록", "두 사람은 그를 하수구 아래 로데론 지하 묘실로 옮겼다.\n이름을 묻는 일은 그가 눈을 뜬 뒤로 미뤘다."),
            }
            Conversation("ending", "돌아갈 길", pages,
                "안야와 퓨트리스는 하수구에서 쓰러진 언데드를 로데론 지하 묘실로 옮겼다.\n그가 깨어나면 이름을 묻기로 했다.", function()
                SurvivorStory.Record(5)
                onComplete()
            end, function(page, concise)
                if page == 1 then
                    Choreograph({Pose(anya, x - 70, y + 170, x + 40, y + 280)}, 0.54, concise, "steps")
                elseif page == 2 then
                    Choreograph({Pose(putress, x + 120, y + 225, x + 40, y + 280)}, 0.54, concise, "steps")
                elseif page == 3 then
                    -- Anya speaks here; she steps closer while Putress keeps watching the figure.
                    Choreograph({Pose(anya, x - 20, y + 215, x + 40, y + 280)}, 0.48, concise, "steps")
                else
                    -- Loading and departure are separate actions reached only by a manual page click.
                    local tx, ty = x + (page == 5 and 400 or 20), y + (page == 5 and 505 or 290)
                    BlzSetSpecialEffectAlpha(cart, 255)
                    Choreograph({Pose(cart, tx, ty, x + 660, y + 670, {animated = false}),
                        Pose(figure, tx + 15, ty + 10, x + 660, y + 670, {height = 75, animated = false}),
                        Pose(anya, tx - 150, ty + 35, x + 660, y + 670),
                        Pose(putress, tx + 150, ty + 35, x + 660, y + 670)}, 0.66, concise, "steps")
                end
                if page == 1 or page == 2 or page == 5 then
                    FrameScene(x + (page == 5 and 320 or 20), y + (page == 5 and 420 or 180),
                        page == 5 and 1450 or page == 2 and 1120 or 1250, concise and 0 or 0.48)
                end
            end, hero, "결과 보기")
        end)
    end
end
