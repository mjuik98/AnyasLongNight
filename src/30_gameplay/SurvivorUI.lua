-- Map-lifetime frames using stock Blizzard templates and background textures.
-- Screen effects (SurvivorScreenEffects), native HUD visibility (SurvivorNativeHUD),
-- the damage multiboard (SurvivorDamageBoard), subtitles/notices (SurvivorSpeech) and
-- story scenes with the combat preparation step (SurvivorNarrativeUI), the growth/gear
-- choice cards (SurvivorChoiceUI) and the result screen's pages, journal and actions
-- (SurvivorResultUI) live in their own modules. This module owns the modal panel they
-- share, the combat HUD and the speech timer.
SurvivorUI = {}
do
    local Board, NativeHUD, Speech, Narrative = SurvivorDamageBoard, SurvivorNativeHUD, SurvivorSpeech, SurvivorNarrativeUI
    local Result, Choice = SurvivorResultUI, SurvivorChoiceUI
    local StopIntro = Narrative.Stop
    local StopTimer = SurvivorScreenEffects.StopTimer
    local initialized = false
    local panel, shade, resultBackdrop
    local triggers = {}
    local parentName
    local restVisible = false
    local nativeInventoryVisible = false
    local expeditionRoot, expeditionText
    local essentialRoot, bossName, bossTrack, bossFill, riskAccept
    local wardText, wardTextCache, essentialLayout
    local bossSnapshot
    local speechTimer, speechTimerPaused
    local frameCache = {}
    -- The panels that load after this module (loot controls, setup screen, native loadout),
    -- late-bound in this one place. The bound UI modules reach them only through Bind.
    local later = {
        RefreshLoot = function() if SurvivorLootUI then SurvivorLootUI.Refresh() end end,
        LootExpanded = function() return SurvivorLootUI ~= nil and SurvivorLootUI.IsExpanded() end,
        HideSetup = function() if SurvivorSetupUI then SurvivorSetupUI.Hide() end end,
        -- available, granted, pending talent points; nil before the loadout module exists.
        TalentStatus = function()
            if SurvivorNativeLoadout and SurvivorNativeLoadout.TalentStatus then return SurvivorNativeLoadout.TalentStatus() end
        end,
    }
    -- Redraw the loot controls after a modal opened or closed.
    SurvivorUI.RefreshLoot = later.RefreshLoot
    SurvivorUI.SetTimeStopFilter = SurvivorScreenEffects.SetTimeStopFilter
    SurvivorUI.HitFlash = SurvivorScreenEffects.HitFlash
    SurvivorUI.ResetScreenEffects = SurvivorScreenEffects.Reset
    SurvivorUI.Say, SurvivorUI.Notify, SurvivorUI.Alert = Speech.Say, Speech.Notify, Speech.Alert
    local function FrameState(frame)
        local state = frameCache[frame]
        if not state then state = {}; frameCache[frame] = state end
        return state
    end
    local function SetVisible(frame, visible)
        local state = FrameState(frame)
        if state.visible ~= visible then BlzFrameSetVisible(frame, visible); state.visible = visible end
    end
    local function SetText(frame, text)
        local state = FrameState(frame)
        if state.text ~= text then BlzFrameSetText(frame, text); state.text = text end
    end
    local function SetSize(frame, width, height)
        local state = FrameState(frame)
        if state.width ~= width or state.height ~= height then
            BlzFrameSetSize(frame, width, height); state.width, state.height = width, height
        end
    end
    local function SetAbsPoint(frame, point, x, y)
        local state = FrameState(frame)
        if state.point ~= point or state.x ~= x or state.y ~= y then
            BlzFrameClearAllPoints(frame)
            BlzFrameSetAbsPoint(frame, point, x, y); state.point, state.x, state.y = point, x, y
        end
    end
    function SurvivorUI.ClearSpeech()
        Board.RestoreMinimize()
        Speech.Clear()
        if expeditionRoot then SetVisible(expeditionRoot, false); SetVisible(expeditionText, false) end
    end
    function SurvivorUI.Cue(kind)
        -- Borrow initialized Blizzard GUI sounds; do not create per-hit sound handles.
        local sound = kind == "elite" and bj_questWarningSound or kind == "escape" and bj_questHintSound
            or kind == "evolution" and bj_questCompletedSound or kind == "clue" and bj_questItemAcquiredSound
        if sound then StartSound(sound) end
    end
    local ValidNativeFrame = SurvivorUtil.ValidFrame
    -- The setup screen hides the whole console like an intro; it only lifts its own mode.
    function SurvivorUI.SetSetupCinematic(active)
        if active then SurvivorUI.SetTimeStopFilter(false, true) end
        if active then NativeHUD.Apply("setup")
        elseif NativeHUD.Mode() == "setup" then NativeHUD.Restore() end
    end
    function SurvivorUI.UpdateExpedition()
        if not expeditionText then return end
        local visible = RunSession.IsRunning() and not Choice.IsChoosing() and not restVisible
            and not nativeInventoryVisible and not SurvivorUI.IsNarrativeVisible()
            and not later.LootExpanded()
            and (not Speech.IsSpeaking() or SurvivorExpedition.HasRiskNotice())
        local text = visible and SurvivorExpedition.Status(Speech.IsSpeaking()) or ""
        visible = visible and text ~= ""
        local top = Speech.BelowNotice()
        local cached = FrameState(expeditionText)
        if cached.wrapText ~= text then
            cached.wrapText = text
            cached.wrapHeight = math.min(0.128, math.max(0.041, Speech.WrappedLines(text) * 0.0125 + 0.006))
        end
        local height = cached.wrapHeight
        SetAbsPoint(expeditionRoot, FRAMEPOINT_TOPLEFT, 0.025, top)
        SetSize(expeditionRoot, 0.29, height + 0.028)
        SetSize(expeditionText, 0.254, height)
        SetVisible(expeditionRoot, visible)
        SetVisible(expeditionText, visible)
        if visible then SetText(expeditionText, text) end
        if riskAccept then
            SetAbsPoint(riskAccept, FRAMEPOINT_TOP, 0.072, top - height - 0.028 - 0.010)
            SetVisible(riskAccept, visible and not Choice.IsChoosing() and not SurvivorUI.IsNarrativeVisible()
                and SurvivorExpedition.RiskOffer() ~= nil)
        end
    end

    function SurvivorUI.ClearDamageBoard()
        Board.Clear()
        bossSnapshot = nil
        wardTextCache = nil
        essentialLayout = nil
        if essentialRoot then SetVisible(essentialRoot, false) end
    end
    local function CombatHUDVisible()
        return RunSession.IsRunning() and not nativeInventoryVisible and not Choice.IsChoosing() and not SurvivorUI.IsNarrativeVisible()
            and not later.LootExpanded()
    end
    local function SpeechClockRunning()
        return RunSession.IsRunning() and not Choice.IsChoosing() and not SurvivorUI.IsNarrativeVisible()
    end
    -- The boss HUD and the multiboard show only with the combat HUD.
    local function DisplayDamageBoard(visible, quiet)
        local shown = visible and CombatHUDVisible()
        if essentialRoot and not shown then SetVisible(essentialRoot, false) end
        Board.Display(shown, quiet)
    end
    local function UpdateBossHUD(active)
        if not essentialRoot then return end
        bossSnapshot = SurvivorCombat.BossStatus()
        if not active then SetVisible(essentialRoot, false); return end
        local hasBoss = bossSnapshot ~= nil
        local ward, wardRemaining = SurvivorCombat.WardStatus()
        local hasWard = ward > 0 and wardRemaining > 0
        SetVisible(essentialRoot, hasBoss or hasWard)
        SetVisible(bossName, hasBoss)
        SetVisible(bossTrack, hasBoss)
        SetVisible(bossFill, hasBoss and bossSnapshot.current > 0)
        if hasBoss then
            local ratio = math.max(0, math.min(1, bossSnapshot.current / math.max(1, bossSnapshot.max)))
            SetText(bossName, string.format("%s · %.0f%% %s", bossSnapshot.name, ratio * 100,
                bossSnapshot.enraged and "|cffff8060광폭화|r" or ""))
            SetSize(bossFill, math.max(0.0001, 0.234 * ratio), 0.006)
        end
        local shield = hasWard and string.format("|cff70e6cc수색 보호막 %.0f · %d초|r", ward, math.ceil(wardRemaining)) or ""
        if wardTextCache ~= shield then BlzFrameSetText(wardText, shield); wardTextCache = shield end
        SetVisible(wardText, hasWard)
        local layout = (hasBoss and 2 or 0) + (hasWard and 1 or 0)
        if essentialLayout ~= layout then
            essentialLayout = layout
            local top = hasBoss and -0.041 or -0.009
            BlzFrameClearAllPoints(wardText)
            BlzFrameSetPoint(wardText, FRAMEPOINT_TOP, essentialRoot, FRAMEPOINT_TOP, 0, top)
            -- Reserve only the active boss/ward rows in the existing narrow HUD.
            SetSize(essentialRoot, 0.26, hasBoss and (hasWard and 0.064 or 0.042) or 0.032)
        end
    end
    function SurvivorUI.IsChoiceVisible() return Choice.IsVisible() end
    -- redrawOnly: called from the local native-panel observer, so it must not
    -- advance the shared reading clock or queues; it only redraws them.
    function SurvivorUI.UpdateSpeech(redrawOnly)
        NativeHUD.Refresh()
        if not redrawOnly then Speech.Advance(SpeechClockRunning()) end
        local active = CombatHUDVisible()
        local visible, quiet = Speech.Visibility(active)
        DisplayDamageBoard(active, quiet)
        Speech.Render(active, visible)
        UpdateBossHUD(active)
        SurvivorUI.UpdateExpedition()
        Board.RefreshExpansion()
    end
    function SurvivorUI.UpdateDamageBoard(build, stage, stageElapsed, rerolls, difficultyId)
        local remaining = math.max(0, SurvivorConfig.StageTiming(stage).duration - stageElapsed)
        local difficulty = SurvivorConfig.difficulties[difficultyId or "normal"]
        local title = string.format("%s S%d/%d · %d:%02d · 리롤 %d/%d", difficulty.name, stage, SurvivorConfig.stages,
            math.floor(remaining / 60), math.floor(remaining % 60), rerolls, SurvivorConfig.rerollCapacity)
        Board.Update(build, title, function() DisplayDamageBoard(true) end)
        UpdateBossHUD(CombatHUDVisible())
        Board.RefreshExpansion(true)
    end

    local Text, ReleaseFocus = SurvivorUtil.TextFrame, SurvivorUtil.ReleaseFocus
    local Backdrop, FramedPanel = SurvivorUtil.Backdrop, SurvivorUtil.FramedPanel
    local function Bind(frame, event, callback)
        SurvivorUtil.BindFrameEvent(triggers, frame, event, callback, function(message) RunSession.Fail(message) end)
    end
    SurvivorUI.NavigateJournal = Result.NavigateJournal
    local function SpeechTick()
        local ok, message = pcall(SurvivorUI.UpdateSpeech)
        if not ok then
            PauseTimer(speechTimer)
            speechTimerPaused = true
            local cleared, failure = pcall(SurvivorUI.ClearSpeech)
            if not cleared then message = tostring(message) .. "\nUI cleanup: " .. tostring(failure) end
            RunSession.Fail(message)
        end
    end
    function SurvivorUI.BeginRun()
        -- Screen effects are local presentation; a failed reset is reported, not fatal to the run.
        local ok, message = pcall(SurvivorUI.ResetScreenEffects)
        if not ok then print("[AnyasLongNight cleanup] " .. tostring(message)) end
        if not initialized then return end
        -- Reuse the one map-lifetime handle after a failed run; never duplicate it.
        if speechTimer == nil then speechTimer = CreateTimer(); speechTimerPaused = true end
        if speechTimerPaused then
            frameCache = {}
            TimerStart(speechTimer, 0.1, true, SpeechTick)
            speechTimerPaused = false
        end
    end
    Speech.Bind({SetVisible = SetVisible, SetText = SetText, SetSize = SetSize, SetAbsPoint = SetAbsPoint,
        Text = Text, FramedPanel = FramedPanel})
    -- The hub operations a bound module asks for stay late-bound: they are defined below,
    -- and fixtures may replace them.
    local function HidePanel() return SurvivorUI.HidePanel() end
    local function ClearSpeech() return SurvivorUI.ClearSpeech() end
    local function UpdateSpeech() return SurvivorUI.UpdateSpeech() end
    local function SetTimeStopFilter(...) return SurvivorUI.SetTimeStopFilter(...) end
    Narrative.Bind({SetVisible = SetVisible, SetText = SetText, Text = Text, FramedPanel = FramedPanel,
        Bind = Bind, ReleaseFocus = ReleaseFocus, StopTimer = StopTimer, DisplayDamageBoard = DisplayDamageBoard,
        HidePanel = HidePanel, ClearSpeech = ClearSpeech, SetTimeStopFilter = SetTimeStopFilter,
        RefreshLoot = later.RefreshLoot, TalentStatus = later.TalentStatus,
        InventoryVisible = function() return nativeInventoryVisible end,
        HideCombatOverlays = function()
            if essentialRoot then SetVisible(essentialRoot, false) end
            if riskAccept then SetVisible(riskAccept, false) end
        end})
    Result.Bind({Bind = Bind})
    Choice.Bind({Bind = Bind, SetVisible = SetVisible, DisplayDamageBoard = DisplayDamageBoard,
        HidePanel = HidePanel, UpdateSpeech = UpdateSpeech, RefreshLoot = later.RefreshLoot,
        InventoryVisible = function() return nativeInventoryVisible end,
        HideExpedition = function()
            if expeditionRoot then SetVisible(expeditionRoot, false); SetVisible(expeditionText, false) end
        end,
        SetRestVisible = function(visible) restVisible = visible end})
    SurvivorUI.ShowChoices, SurvivorUI.ShowGearRewards = Choice.ShowChoices, Choice.ShowGearRewards
    SurvivorUI.IsNarrativeVisible, SurvivorUI.IsCombatPreparationVisible = Narrative.IsNarrativeVisible, Narrative.IsCombatPreparationVisible
    SurvivorUI.InterruptCombatPreparation, SurvivorUI.BeginPreparedCombat = Narrative.InterruptCombatPreparation, Narrative.BeginPreparedCombat
    SurvivorUI.AdvanceNarrative, SurvivorUI.SkipConversation = Narrative.AdvanceNarrative, Narrative.SkipConversation
    SurvivorUI.ShowNarrative, SurvivorUI.ShowConversation = Narrative.ShowNarrative, Narrative.ShowConversation
    SurvivorUI.ShowStageIntro, SurvivorUI.ShowCombatPreparation = Narrative.ShowStageIntro, Narrative.ShowCombatPreparation
    -- Expedition status, subtitles, notices, the boss/ward HUD and the risk button.
    local function BuildCombatHUD(parent)
        expeditionRoot = FramedPanel(parent, "HSExpedition", 715, 0.29, 0.069)
        BlzFrameSetAbsPoint(expeditionRoot, FRAMEPOINT_TOPLEFT, 0.025, 0.515)
        BlzFrameSetLevel(expeditionRoot, 15)
        expeditionText = Text(expeditionRoot, "AnyasLongNightExpedition", 0.254, 0.041, 0, -0.014)
        BlzFrameSetLevel(expeditionText, 3)
        BlzFrameSetTextAlignment(expeditionText, TEXT_JUSTIFY_TOP, TEXT_JUSTIFY_LEFT)
        BlzFrameSetEnable(expeditionText, false)
        BlzFrameSetVisible(expeditionText, false)
        BlzFrameSetVisible(expeditionRoot, false)
        Speech.Build(parent)
        -- Reserve the menu/resource strip and the Undead time-of-day ornament.
        -- Keep a separate column from notifications so both remain readable.
        essentialRoot = FramedPanel(parent, "HSEssentialHUD", 713, 0.26, 0.042)
        BlzFrameSetAbsPoint(essentialRoot, FRAMEPOINT_TOP, 0.455, 0.535)
        BlzFrameSetLevel(essentialRoot, 16)
        bossName = Text(essentialRoot, "HSBossName", 0.234, 0.015, 0, -0.008)
        BlzFrameSetLevel(bossName, 3)
        bossTrack = BlzCreateFrameByType("BACKDROP", "HSBossTrack", essentialRoot, "", 0)
        BlzFrameSetPoint(bossTrack, FRAMEPOINT_TOPLEFT, essentialRoot, FRAMEPOINT_TOPLEFT, 0.013, -0.027)
        BlzFrameSetSize(bossTrack, 0.234, 0.006)
        BlzFrameSetTexture(bossTrack, "UI\\Widgets\\ToolTips\\Human\\human-tooltip-background.blp", 0, true)
        bossFill = BlzCreateFrameByType("BACKDROP", "HSBossFill", essentialRoot, "", 0)
        BlzFrameSetPoint(bossFill, FRAMEPOINT_TOPLEFT, bossTrack, FRAMEPOINT_TOPLEFT, 0, 0)
        BlzFrameSetSize(bossFill, 0.234, 0.006)
        BlzFrameSetTexture(bossFill, "ReplaceableTextures\\TeamColor\\TeamColor00.blp", 0, true)
        BlzFrameSetLevel(bossTrack, 2)
        BlzFrameSetLevel(bossFill, 3)
        BlzFrameSetEnable(bossTrack, false)
        BlzFrameSetEnable(bossFill, false)
        wardText = Text(essentialRoot, "HSWardState", 0.234, 0.014, 0, -0.009)
        BlzFrameSetLevel(wardText, 3)
        SetVisible(wardText, false)
        SetVisible(essentialRoot, false)
        riskAccept = BlzCreateFrame("ScriptDialogButton", parent, 0, 715)
        BlzFrameSetAbsPoint(riskAccept, FRAMEPOINT_TOP, 0.072, 0.272)
        BlzFrameSetSize(riskAccept, 0.094, 0.030)
        BlzFrameSetLevel(riskAccept, 17)
        BlzFrameSetText(riskAccept, "조사 수락")
        Bind(riskAccept, FRAMEEVENT_CONTROL_CLICK, function()
            ReleaseFocus(riskAccept)
            SurvivorExpedition.AcceptRisk()
            SurvivorUI.UpdateSpeech()
        end)
        SetVisible(riskAccept, false)
        SurvivorUI.ClearSpeech()
    end
    -- The modal shade and panel, and the result backdrop with its pages (SurvivorResultUI).
    local function BuildResultPanel(parent)
        shade = BlzCreateFrameByType("BACKDROP", "AnyasLongNightShade", parent, "", 0)
        BlzFrameSetAbsPoint(shade, FRAMEPOINT_CENTER, 0.4, 0.3)
        BlzFrameSetSize(shade, 1.6, 0.6)
        BlzFrameSetTexture(shade, "UI\\Widgets\\ToolTips\\Human\\human-tooltip-background.blp", 0, true)
        BlzFrameSetEnable(shade, false)
        BlzFrameSetLevel(shade, 9)
        -- Transparent layout root: each choice has its own separate card background.
        panel = BlzCreateFrameByType("BACKDROP", "AnyasLongNightChoiceRoot", parent, "", 0)
        BlzFrameSetTexture(panel, "AnyasLongNightUI\\Transparent.tga", 0, true)
        BlzFrameSetAbsPoint(panel, FRAMEPOINT_CENTER, 0.4, 0.35)
        BlzFrameSetSize(panel, 0.74, 0.50)
        BlzFrameSetLevel(panel, 10)
        resultBackdrop = Backdrop(panel, "CustomTooltipBackgroundTemplate", 0, 0.60, 0.35)
        BlzFrameSetPoint(resultBackdrop, FRAMEPOINT_CENTER, panel, FRAMEPOINT_CENTER, 0, 0)
        BlzFrameSetLevel(resultBackdrop, 1)
        SetVisible(resultBackdrop, false)
        Result.Build(resultBackdrop)
    end
    -- actions: what the run owner answers. choose(slot), reroll(slot) and exclude(slot) for
    -- the growth cards; restart(), nextStage(), retrySame() and canRetrySame() for the result screen.
    function SurvivorUI.Init(actions)
        if initialized then return end
        for _, key in ipairs({"choose", "reroll", "exclude", "restart", "nextStage", "retrySame", "canRetrySame"}) do
            assert(type(actions[key]) == "function", "SurvivorUI.Init needs the " .. key .. " action")
        end
        local resultActions = {restart = actions.restart, next = actions.nextStage,
            retry = actions.retrySame, canRetry = actions.canRetrySame}
        assert(BlzLoadTOCFile("CustomTooltip.toc"), "Missing tooltip panel templates")
        NativeHUD.CacheDecorations()
        -- ConsoleUIBackdrop is above world HP bars; GameUI children can be below them.
        local parent = BlzGetFrameByName("ConsoleUIBackdrop", 0)
        parentName = "ConsoleUIBackdrop"
        if not ValidNativeFrame(parent) then
            parent = BlzGetOriginFrame(ORIGIN_FRAME_GAME_UI, 0)
            parentName = "GameUI"
        end
        NativeHUD.CacheContainers(parent)
        SurvivorScreenEffects.Init(parent)
        -- Creation order is draw order within a level; keep these in sequence.
        BuildCombatHUD(parent)
        BuildResultPanel(parent)
        Choice.Build(parent, {panel = panel, shade = shade, resultBackdrop = resultBackdrop}, actions)
        Result.BuildActions(resultActions)
        BlzFrameSetVisible(panel, false)
        BlzFrameSetVisible(shade, false)
        Narrative.Build(parent)
        StopIntro()
        initialized = true
        -- One map-lifetime UI timer. Reading duration follows the paused run clock.
        SurvivorUI.BeginRun()
    end
    function SurvivorUI.HidePanel()
        -- Release the modal state first: a failed native step must not leave the
        -- choice reported as visible, which hides the HUD and blocks loot controls.
        Choice.Release()
        restVisible = false
        local failures = {}
        local function Attempt(action, ...)
            local ok, message = pcall(action, ...)
            if not ok then failures[#failures + 1] = tostring(message) end
        end
        Attempt(Choice.ResetFeedback)
        if expeditionRoot then Attempt(function() SetVisible(expeditionRoot, false); SetVisible(expeditionText, false) end) end
        Attempt(later.HideSetup)
        Attempt(StopIntro)
        if initialized then
            Attempt(BlzFrameSetVisible, panel, false)
            Attempt(BlzFrameSetVisible, shade, false)
        end
        Attempt(DisplayDamageBoard, true)
        if #failures > 0 then error(table.concat(failures, "\n"), 0) end
    end
    function SurvivorUI.SetRestInventoryVisible(open)
        local changed = nativeInventoryVisible ~= (open == true)
        nativeInventoryVisible = open == true
        -- Let the native close/tab controls own input until the panel is closed.
        -- Keep the queued choice intact and restore its buttons afterwards.
        if changed and Choice.IsVisible() then
            Choice.ResetFeedback()
            BlzFrameSetVisible(panel, not nativeInventoryVisible)
            BlzFrameSetVisible(shade, not nativeInventoryVisible)
        end
        Narrative.RefreshPreparation()
        -- Hide local HUD immediately even while the synchronized pause is still in flight.
        if nativeInventoryVisible and essentialRoot then SetVisible(essentialRoot, false) end
        -- Local observer: redraw only; the speech queue advances on the synchronized timer.
        if changed and initialized then SurvivorUI.UpdateSpeech(true) end
        if not restVisible then return end
        -- Only presentation follows local native panel visibility; the rest pause stays synchronized.
        SetVisible(resultBackdrop, not open)
    end
    function SurvivorUI.ShowResult(reason, elapsed, kills, stage, bossTime, report, details)
        SurvivorUI.SetTimeStopFilter(false, true)
        Choice.ResetFeedback()
        StopIntro()
        SurvivorUI.ClearSpeech()
        Choice.Release()
        restVisible = reason == "stage_clear"
        DisplayDamageBoard(true)
        Choice.HideForResult()
        Result.Show(reason, elapsed, kills, stage, bossTime, report, details, restVisible)
        SetVisible(resultBackdrop, true)
        BlzFrameSetVisible(shade, not restVisible)
        BlzFrameSetAlpha(shade, 185)
        BlzFrameSetVisible(panel, true)
    end
    function SurvivorUI.DebugStatus()
        if not initialized or not SurvivorUtil.IsLocalPlayer() then return end
        print(string.format("[AnyasLongNight UI difficulty-v7] parent=%s visible=%s choosing=%s",
            parentName, tostring(BlzFrameIsVisible(panel)), tostring(Choice.IsChoosing())))
        Choice.DebugCards()
    end
end
