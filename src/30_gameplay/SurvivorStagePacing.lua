-- Stage pacing: when the stage's encounters happen on the stage clock. Lava and swarm
-- rush warnings, the regular waves, the elites and the boss's entry follow SurvivorConfig
-- (encounters[stage].lava, swarmRush, SpawnRate, elite.interval, StageTiming). The run
-- lifecycle owns the run table with these schedules (ResetStageClocks) and the tick order;
-- it attaches the table and calls each step in its place of AnyasLongNight's Step.
SurvivorStagePacing = {}
do
    local run = nil
    -- The lifecycle's run table (stage, bossStarted, bossEngagedAt, nextHazard, nextRush,
    -- nextElite, spawnBudget).
    function SurvivorStagePacing.Attach(state) run = state end
    -- Lava and swarm rush warnings before the boss enters.
    function SurvivorStagePacing.Warn(stageElapsed, timing)
        local lava = SurvivorConfig.encounters[run.stage].lava
        if lava and not run.bossStarted and stageElapsed < timing.bossStart and stageElapsed >= (run.nextHazard or lava.first) then
            run.nextHazard = stageElapsed + lava.interval
            SurvivorCombat.WarnLava()
        end
        if not run.bossStarted and stageElapsed >= run.nextRush then
            local rush = SurvivorConfig.swarmRush
            -- A blocked rush (crowded field, wall behind the hero) retries shortly instead of skipping its turn.
            local warned = stageElapsed < timing.bossStart - rush.bossMargin and SurvivorCombat.WarnRush()
            run.nextRush = stageElapsed + (warned and rush.interval or rush.retry)
        end
    end
    -- The boss enters now (the stage's boss time, or a debug command).
    function SurvivorStagePacing.StartBoss(elapsed)
        run.bossStarted = SurvivorCombat.SpawnBoss()
        if run.bossStarted then run.bossEngagedAt = elapsed end
    end
    function SurvivorStagePacing.BossDue(elapsed, stageElapsed, timing)
        if not run.bossStarted and stageElapsed >= timing.bossStart then SurvivorStagePacing.StartBoss(elapsed) end
    end
    -- The regular wave: the stage's spawn rate accumulates into whole enemies, at most four a tick.
    function SurvivorStagePacing.SpawnWave(dt, stageElapsed)
        local rate = SurvivorConfig.SpawnRate(SurvivorSetup.Difficulty(), run.stage, stageElapsed)
        if SurvivorExpedition.RiskActive() then rate = rate * SurvivorConfig.riskChallenge.spawnRate end
        if run.bossStarted or rate == 0 then run.spawnBudget = 0; return end
        run.spawnBudget = run.spawnBudget + rate * dt
        local whole = math.floor(run.spawnBudget)
        run.spawnBudget = run.spawnBudget - whole
        -- Never retain failed spawns, or release an accumulated wave after the actor cap clears.
        for _ = 1, math.min(4, whole) do
            if not SurvivorCombat.Spawn() then run.spawnBudget = 0; break end
        end
    end
    -- One elite per elite interval until the boss time.
    function SurvivorStagePacing.SpawnElite(stageElapsed, timing)
        if not run.bossStarted and stageElapsed < timing.bossStart and stageElapsed >= run.nextElite then
            run.nextElite = (math.floor(stageElapsed / SurvivorConfig.elite.interval) + 1) * SurvivorConfig.elite.interval
            SurvivorCombat.Spawn(true)
        end
    end
end
