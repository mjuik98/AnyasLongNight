-- What the result screen shows of a run: per-stage records, the build's weapons and
-- trinkets, the journal, escapes, recent damage and the run's peaks. The run lifecycle
-- owns the run table (AnyasLongNight's NewRun()) and attaches it here; this module only
-- reads it, except for the stage record it writes once per stage and the peak samples.
SurvivorRunReport = {}
do
    local run = nil
    -- The lifecycle's run table (hero, build, stage, stageStarted, kills, stageStartKills,
    -- bossEngagedAt, stageRecords, firstEvolution, peakEnemies, peakVisuals).
    function SurvivorRunReport.Attach(state) run = state end
    -- Track the largest live enemy and visual counts (sampled with the damage board).
    function SurvivorRunReport.SamplePeaks()
        local enemies, _, visuals = SurvivorCombat.Counts()
        run.peakEnemies, run.peakVisuals = math.max(run.peakEnemies, enemies), math.max(run.peakVisuals, visuals)
    end
    -- The result screen's details; records the current stage once. nil without a hero.
    function SurvivorRunReport.Details(cleared)
        if not SurvivorUtil.UnitExists(run.hero) or not run.build then return nil end
        local elapsed, level = RunSession.GetElapsed(), GetHeroLevel(run.hero)
        if not run.stageRecords[run.stage] then
            run.stageRecords[run.stage] = {level = level, duration = elapsed - run.stageStarted,
                kills = run.kills - run.stageStartKills, bossTime = run.bossEngagedAt and elapsed - run.bossEngagedAt or nil,
                cleared = cleared, escapes = SurvivorCombat.StageEscapeUses(run.stage)}
        end
        -- Copy display values before finish removes the hero/build.
        local details = {difficulty = SurvivorConfig.difficulties[SurvivorSetup.Difficulty()].name, level = level,
            stages = {}, weapons = {}, trinkets = {},
            journalChapters = SurvivorStory.JournalChapters(),
            firstEvolution = run.firstEvolution, peakEnemies = run.peakEnemies, peakVisuals = run.peakVisuals}
        local _, _, escapeUses = SurvivorCombat.EscapeStatus()
        details.escapeUses = escapeUses
        details.damageHistory, details.damageHint = SurvivorCombat.DamageHistory()
        for i, record in ipairs(run.stageRecords) do
            details.stages[i] = {level = record.level, duration = record.duration, kills = record.kills,
                bossTime = record.bossTime, cleared = record.cleared, escapes = record.escapes}
        end
        for _, id in ipairs(run.build.weapons) do
            local text = SurvivorAugments.Get(id).name .. " Lv." .. SurvivorAugments.Level(run.build, id)
            local evolution = run.build.evolutions[id]
            if evolution then text = text .. " → " .. SurvivorAugments.Get(evolution).name end
            details.weapons[#details.weapons + 1] = text
        end
        for _, id in ipairs(run.build.trinkets) do
            details.trinkets[#details.trinkets + 1] = SurvivorAugments.Get(id).name .. " Lv." .. SurvivorAugments.Level(run.build, id)
        end
        return details
    end
    -- The result record (SurvivorUI.ShowResult): time, kills, stage, boss fight, the damage
    -- report and the details (Details; nil without a hero).
    function SurvivorRunReport.Record(report, details)
        local elapsed = RunSession.GetElapsed()
        return {elapsed = elapsed, kills = run.kills, stage = run.stage,
            bossTime = run.bossEngagedAt and elapsed - run.bossEngagedAt or nil, report = report, details = details}
    end
end
