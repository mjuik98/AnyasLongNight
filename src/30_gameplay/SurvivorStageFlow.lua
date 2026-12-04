-- Stage transitions, walked while the session is paused in STAGE_CLEAR:
--   boss clear:  clearing -> interlude -> reward -> result   (last stage: clearing -> ending)
--   stage start: intro -> preparing -> nil (combat resumes)  (run start and NextStage)
-- Every sequence gets a fresh ticket. A deferred callback (cleanup timer, story, intro,
-- countdown) acts only while its own ticket and phase are current, so callbacks of an
-- older run, stage or step stay inert; the lifecycle's cleanup and the countdown end it.
-- The run lifecycle owns the run table (AnyasLongNight's NewRun()) and attaches it here,
-- and binds the steps that stay its own (board refresh, entering a stage, stage clocks).
SurvivorStageFlow = {}
do
    local run = nil
    local lifecycle = nil
    local Attempt = RunSession.Attempt
    local Report = SurvivorRunReport
    -- The lifecycle's run table (hero, stage, stageStarted, stageStartKills, kills,
    -- bossEngagedAt, transition, transitionTicket, gearOffers).
    function SurvivorStageFlow.Attach(state) run = state end
    -- refreshBoard(), enterNextStage(index, started) and resetStageClocks(run).
    local LIFECYCLE_KEYS = {refreshBoard = true, enterNextStage = true, resetStageClocks = true}
    function SurvivorStageFlow.Bind(hooks)
        for key in pairs(LIFECYCLE_KEYS) do assert(type(hooks[key]) == "function", "Missing stage flow hook " .. key) end
        for key in pairs(hooks) do assert(LIFECYCLE_KEYS[key], "Unknown stage flow hook " .. tostring(key)) end
        lifecycle = hooks
    end
    function SurvivorStageFlow.Begin(phase)
        local ticket = {}
        run.transition, run.transitionTicket = phase, ticket
        return ticket
    end
    function SurvivorStageFlow.End() run.transition, run.transitionTicket = nil, nil end
    local Begin, End = SurvivorStageFlow.Begin, SurvivorStageFlow.End
    local function InPhase(ticket, phase)
        return run.transitionTicket == ticket and run.transition == phase and RunSession.CanAct("STAGE_CLEAR")
    end
    local function ChooseGear(index)
        if not RunSession.CanAct("STAGE_CLEAR") or run.transition ~= "reward"
            or not run.gearOffers or not run.gearOffers[index] then return false end
        local id = run.gearOffers[index]
        run.gearOffers = nil -- Consume before granting the item; duplicate clicks cannot grant twice.
        assert(SurvivorEquipment.ClaimReward(id), "Boss reward could not be granted")
        run.transition = "result" -- The result screen's next-stage action continues the sequence.
        SurvivorUI.HidePanel()
        SurvivorUI.ShowResult("stage_clear", Report.Record(SurvivorCombat.DamageReport(), Report.Details(true)))
        return true
    end
    -- The defeated boss pauses the session and starts the clear sequence.
    function SurvivorStageFlow.BeginStageClear()
        if run.transition or not RunSession.BeginStageClear() then return end
        local ticket = Begin("clearing")
        SurvivorExpedition.EndStage()
        SurvivorCombat.ClearBattlefieldAsync(function()
            if not InPhase(ticket, "clearing") then return end
            if run.stage == SurvivorConfig.stages then
                run.transition = "ending"
                -- Stop observing the bag for the ending. The lifecycle's cleanup still owns
                -- the teardown; an observer failure must not turn the victory into an error.
                local errors = {}
                Attempt(errors, "inventory observer", SurvivorInventoryPause.Cleanup)
                Attempt(errors, "inventory pause", function() RunSession.SetInventoryOpen(false) end)
                for _, message in ipairs(errors) do print("[AnyasLongNight cleanup] " .. message) end
                -- The ending's last click keeps running after this callback (loot UI,
                -- reveal fade), so request the finish; the paused-state watchdog owns it.
                SurvivorStory.ShowEnding(run.hero, function()
                    if InPhase(ticket, "ending") then RunSession.RequestFinish("boss_defeated") end
                end)
                return
            end
            run.transition = "interlude"
            SurvivorProgression.GrantRerolls(SurvivorConfig.rerollsPerStage)
            SurvivorEquipment.PrepareRest()
            lifecycle.refreshBoard()
            SurvivorStory.ShowInterlude(run.stage, run.hero, function()
                if not InPhase(ticket, "interlude") then return end
                run.transition = "reward"
                run.gearOffers = SurvivorEquipmentRewards.RollBossReward()
                SurvivorUI.ShowGearRewards(run.gearOffers, run.stage, ChooseGear)
            end)
        end)
    end
    -- The stage-start sequence (phase "intro" already begun): introduction, preparation,
    -- countdown, then combat resumes. startingWeapon is set only for the run's first stage.
    function SurvivorStageFlow.ShowIntroduction(ticket, startingWeapon)
        local hero, stage = run.hero, run.stage
        local function Current(phase) return InPhase(ticket, phase) and SurvivorUtil.UnitLive(hero) end
        local function CanStart() return Current("preparing") and not RunSession.IsInventoryOpen() end
        SurvivorUI.ShowStageIntro(stage, function()
            -- An old intro completion cannot replace a live preparation/countdown.
            if not Current("intro") then return end
            run.transition = "preparing"
            SurvivorNativeLoadout.GrantStageTalent(stage)
            SurvivorUI.ShowCombatPreparation(stage, function()
                    if not CanStart() then return false end
                    End() -- Consume once, only after the preparation countdown completes.
                    if not RunSession.EndStageClear() or not RunSession.IsRunning() then return false end
                    if startingWeapon then
                        for _ = 1, 3 do SurvivorCombat.Spawn() end
                        SurvivorCombat.CastWeapon(startingWeapon)
                        SurvivorUI.Notify(SurvivorStage.Get(stage).name)
                    else
                        SurvivorUI.Notify(string.format(SurvivorStageData.texts.stageHealed, SurvivorStage.Get(stage).name))
                    end
                    lifecycle.refreshBoard()
                    return true
                end, CanStart)
        end, hero)
    end
    -- The result screen's next-stage action: enter the next stage and introduce it.
    function SurvivorStageFlow.NextStage()
        if not RunSession.CanAct("STAGE_CLEAR") or run.transition ~= "result" or run.stage >= SurvivorConfig.stages then return false end
        local ticket = Begin("intro")
        run.bossEngagedAt = nil
        -- Commit the stage number only after every subsystem accepted it: a failure
        -- here reports the cleared stage, not an empty record for the next one.
        local nextStage, started = run.stage + 1, RunSession.GetElapsed()
        lifecycle.enterNextStage(nextStage, started)
        run.stage, run.stageStarted, run.stageStartKills = nextStage, started, run.kills
        lifecycle.resetStageClocks(run)
        SurvivorStageFlow.ShowIntroduction(ticket)
        return true
    end
end
