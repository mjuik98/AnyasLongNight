-- Stage-end battlefield removal: the stage's hero and time effects end first, then the
-- run's actors and enemy/supply units are removed, either at once or in budgeted native
-- timer batches while the stage-clear pause holds. SurvivorCombat attaches each run table.
SurvivorCombatBattlefield = {}
do
    local run = nil
    local Status, Hero, Supplies, Time = SurvivorCombatStatus, SurvivorCombatHero, SurvivorCombatSupplies, SurvivorCombatTime
    -- Map lifetime: a cancelled batch timer's late tick sees a newer generation.
    local clearTimer, clearGeneration, clearing = nil, SurvivorUtil.Generation(), false
    -- The run table owned by SurvivorCombat (units, objects, enemyCount, boss, ward).
    function SurvivorCombatBattlefield.Attach(state) run = state end
    local function Cancel()
        clearGeneration.Next()
        clearing = false
        local timer = clearTimer
        clearTimer = nil
        if timer then
            local errors = {}
            RunSession.CancelTimer(errors, "cleanup timer", timer)
            if #errors > 0 then error(table.concat(errors, "\n"), 0) end
        end
    end
    local function RemoveEnemy(u)
        local record = run.units[u]
        if not record or not record.enemy then return end
        if SurvivorUtil.UnitExists(u) then Status.Color(u, record, false, true) end
        Status.Forget(u)
        if record.cosmetic then DestroyEffect(record.cosmetic); record.cosmetic = nil end
        if record.alive then run.enemyCount = math.max(0, run.enemyCount - 1) end
        run.units[u] = nil
        ALICE_RemoveIdentifier(u, "hsEnemy")
        RemoveUnit(u)
    end
    -- Ends the stage's hero and time effects before its units and actors are removed.
    local function EndStageEffects()
        Cancel()
        Hero.ClearEscape()
        Supplies.ClearItems()
        Time.Reset()
        run.survival.ward, run.survival.wardUntil = 0, 0
    end
    function SurvivorCombatBattlefield.IsClearing() return clearing end
    function SurvivorCombatBattlefield.ClearAsync(onComplete)
        assert(RunSession.GetState() == "STAGE_CLEAR" and not clearing, "Clear only once while combat is paused")
        assert(type(onComplete) == "function", "Missing battlefield completion callback")
        EndStageEffects()
        local pending, head = {}, 1
        for u, record in pairs(run.units) do if record.enemy or record.bonus then pending[#pending + 1] = u end end
        local generation = clearGeneration.Current()
        local budget = math.max(1, math.floor(SurvivorConfig.battlefieldCleanupBudget))
        local aliceBudget = math.max(1, math.floor(SurvivorConfig.battlefieldAliceCleanupBudget))
        clearing, clearTimer = true, CreateTimer()
        -- ALICE is halted during stage clear. This native timer only removes owned
        -- handles; it never advances combat time, XP, drops, or weapon lifetimes.
        TimerStart(clearTimer, SurvivorConfig.battlefieldCleanupInterval, true, function()
            if not clearGeneration.Is(generation) then return end
            if RunSession.GetState() ~= "STAGE_CLEAR" then
                -- Debug.try would only print a failed cancel (release builds not even that).
                local cancelled, failure = pcall(Cancel)
                if not cancelled then RunSession.Fail(failure) end
                return
            end
            local started = SurvivorMetrics.Begin()
            local ok, message = pcall(function()
                local remainingActors = 0
                if type(ALICE_DrainDestroyed) == "function" then
                    local work, actors, pairs, remaining = ALICE_DrainDestroyed(aliceBudget)
                    remainingActors = remaining
                    SurvivorMetrics.Count("cleanup.aliceWork", work)
                    SurvivorMetrics.Count("cleanup.aliceActors", actors)
                    SurvivorMetrics.Count("cleanup.alicePairs", pairs)
                end
                -- Start the story on a separate tick after the final removal batch.
                if next(run.objects) == nil and head > #pending and remainingActors == 0 then
                    Cancel()
                    run.enemyCount, run.boss = 0, nil
                    onComplete()
                    return
                end
                local work = 0
                while work < budget do
                    local object = next(run.objects)
                    if object then
                        local cost = 1 + (object.markers and #object.markers or 0) + (object.lightning and 1 or 0)
                        -- A single actor is indivisible; never combine a large actor
                        -- with other removals when it exceeds this tick's budget.
                        if work > 0 and work + cost > budget then break end
                        run.objects[object] = nil
                        ALICE_Kill(object)
                        work = work + cost
                        SurvivorMetrics.Count("cleanup.objects")
                    elseif head <= #pending then
                        local unit = pending[head]
                        local cost = run.units[unit] and run.units[unit].cosmetic and 2 or 1
                        if work > 0 and work + cost > budget then break end
                        head = head + 1
                        if run.units[unit] and run.units[unit].bonus then Supplies.Remove(unit, run.units[unit]) else RemoveEnemy(unit) end
                        work = work + cost
                        SurvivorMetrics.Count("cleanup.units")
                    else break end
                end
                SurvivorMetrics.Count("cleanup.batches")
                SurvivorMetrics.Count("cleanup.work", work)
            end)
            SurvivorMetrics.End("cleanup.tick", started)
            if not ok then Cancel(); RunSession.Fail(message) end
        end)
    end
    function SurvivorCombatBattlefield.Clear()
        EndStageEffects()
        while next(run.objects) ~= nil do local object = next(run.objects); run.objects[object] = nil; ALICE_Kill(object) end
        for u, record in pairs(run.units) do
            if record.bonus then Supplies.Remove(u, record)
            elseif record.enemy then
                RemoveEnemy(u)
            end
        end
        run.enemyCount, run.boss = 0, nil
    end
    SurvivorCombatBattlefield.Cancel = Cancel
end
