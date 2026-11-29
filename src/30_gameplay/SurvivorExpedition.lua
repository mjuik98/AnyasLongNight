-- Optional discoveries share the run clock. They never gate the main story.
SurvivorExpedition = {}
do
    -- Each stage's chapter texts live in SurvivorStageData; its rules (point count, mode and
    -- hold seconds) in SurvivorConfig.encounters[stage].search.
    local chapters, searches = {}, {}
    for index, stage in ipairs(SurvivorStageData.stages) do
        chapters[index], searches[index] = stage.expedition, SurvivorConfig.encounters[index].search
    end
    -- Shared wording (SurvivorStageData.texts.expedition) and the risk rule it states.
    local texts, challenge = SurvivorStageData.texts.expedition, SurvivorConfig.riskChallenge
    local searchColor, riskColor = texts.searchColor, texts.riskColor
    -- Risk challenge text, e.g. "적 피해 +25% · 출현량 +35%" (SurvivorConfig.riskChallenge).
    local function RiskPenalty(separator)
        local function Percent(multiplier) return math.floor((multiplier - 1) * 100 + 0.5) end
        return string.format(texts.penalty, Percent(challenge.enemyDamage), separator, Percent(challenge.spawnRate))
    end
    -- combat is the run owner's port {grantRecovery, spawnCourier, releaseCourier};
    -- this module never reaches into SurvivorCombat, which already queries it.
    -- Everything one run owns: the journal records per stage, then the current stage's
    -- hero, clock, ports and markers. Reset swaps in a fresh NewRun(); EndStage swaps in
    -- one that carries only the journal and stage index forward (RecordReward and the
    -- journal still read them), so a new field needs no second reset list.
    local function NewRun(records, stage)
        return {
            records = records or {}, stage = stage,
            hero = nil, started = nil, rewardCallback = nil, combat = nil,
            objective = nil, risk = nil, pulse = 0,
        }
    end
    local run = NewRun()
    -- Presentation the expedition asks of the UI, which loads later: late-bound, so a
    -- missing or failing UI stays inside SurvivorUtil.Present.
    local outside = {
        Notify = function(...) return SurvivorUI.Notify(...) end,
        Say = function(...) return SurvivorUI.Say(...) end,
        Cue = function(...) return SurvivorUI.Cue(...) end,
    }
    local function Near(unit, point, radius)
        return (GetUnitX(unit) - point.x)^2 + (GetUnitY(unit) - point.y)^2 <= radius^2
    end
    local function RemoveMarker(point)
        if not point then return end
        if point.effect then DestroyEffect(point.effect); point.effect = nil end
        if point.tag then DestroyTextTag(point.tag); point.tag = nil end
    end
    local function Marker(point, text, color)
        local red, green, blue = color[1], color[2], color[3]
        point.effect = point.courier and AddSpecialEffectTarget([[Abilities\Spells\Other\TalkToMe\TalkToMe.mdl]], point.courier, "overhead")
            or AddSpecialEffect([[Abilities\Spells\Other\GeneralAuraTarget\GeneralAuraTarget.mdl]], point.x, point.y)
        BlzSetSpecialEffectScale(point.effect, 1.5)
        BlzSetSpecialEffectColor(point.effect, red, green, blue)
        point.tag = CreateTextTag()
        SetTextTagText(point.tag, text, 0.022)
        SetTextTagPos(point.tag, point.x, point.y, 90)
        SetTextTagColor(point.tag, red, green, blue, 255)
        SetTextTagPermanent(point.tag, true)
    end
    local function Place(angle)
        return SurvivorStage.FindPoint(angle, 1000, run.objective and run.objective.points or {})
    end
    local function Say(text)
        -- Presentation: also reached from kill callbacks inside weapon hit loops.
        SurvivorUtil.Present("expedition notice", outside.Notify, text)
    end
    -- The playing hero speaks its own line. A chapter is written in the default hero's voice
    -- and chapter[heroId] overrides it; lines outside a chapter come from the hero profile
    -- (SurvivorConfig.heroes[id].lines). records[stage].reply keeps the default text because
    -- story scenes reuse it.
    local function Speak(chapter, key, index)
        local id, profile = SurvivorUtil.HeroOf(run.hero)
        local lines = profile.lines
        if chapter then lines = chapter[id] end
        local text = lines and lines[key]
        if index then text = text and text[index] end
        if text == nil then
            text = (chapter or SurvivorConfig.heroes[SurvivorConfig.defaultHero].lines)[key]
            if index then text = text[index] end
        end
        SurvivorUtil.Present("expedition line", outside.Say, profile.name, text)
    end
    local function Locate(point)
        local dx, dy = point.x - GetUnitX(run.hero), point.y - GetUnitY(run.hero)
        local direction = math.abs(dx) > math.abs(dy) and (dx > 0 and texts.directions.east or texts.directions.west)
            or (dy > 0 and texts.directions.north or texts.directions.south)
        return direction .. " " .. math.floor(math.sqrt(dx * dx + dy * dy))
    end
    function SurvivorExpedition.RiskActive() return run.risk ~= nil and run.risk.state == "active" end
    function SurvivorExpedition.HasRiskNotice() return run.risk ~= nil and (run.risk.state == "offered" or run.risk.state == "active") end
    local function RiskWindow()
        -- Keep a full challenge before the boss, with time to accept it.
        local closes = math.min(challenge.latestClose, SurvivorConfig.StageTiming(run.stage).bossStart - challenge.duration)
        return math.min(challenge.opensBy, closes - challenge.acceptWindow), closes
    end
    function SurvivorExpedition.RiskOffer()
        if not SurvivorUtil.UnitLive(run.hero) or not RunSession.IsRunning()
            or not run.risk or run.risk.state ~= "offered" then return nil end
        local age = RunSession.GetElapsed() - run.started
        local opens, closes = RiskWindow()
        if age < opens or age >= closes or not Near(run.hero, run.risk, challenge.acceptRadius) then return nil end
        local chapter = chapters[run.stage]
        local reward = SurvivorConfig.encounters[run.stage].riskReward.label
        return {name = chapter.relic, remaining = math.ceil(closes - age), seconds = challenge.duration,
            text = string.format(texts.offer, chapter.relic, reward, RiskPenalty(" · "))}
    end
    function SurvivorExpedition.AcceptRisk()
        if not SurvivorExpedition.RiskOffer() then return false end
        -- Recheck live offer, position and run state when the explicit action arrives.
        run.risk.state, run.risk.untilTime = "active", RunSession.GetElapsed() + challenge.duration
        run.records[run.stage].risk = texts.risk.active
        RemoveMarker(run.risk)
        Speak(chapters[run.stage], "riskLine")
        return true
    end
    function SurvivorExpedition.SearchRemaining()
        if not run.hero or not run.objective or run.objective.state ~= "search" then return nil end
        return math.max(0, SurvivorConfig.StageTiming(run.stage).bossStart - (RunSession.GetElapsed() - run.started))
    end
    function SurvivorExpedition.GetFinding(index) return run.records[index] and run.records[index].finding end
    function SurvivorExpedition.GetReply(index) return run.records[index] and run.records[index].reply end
    -- The interlude answers the finding again; it must not repeat the combat subtitle word for word.
    function SurvivorExpedition.GetSceneReply(index)
        return run.records[index] and run.records[index].reply and chapters[index].sceneReply or nil
    end
    function SurvivorExpedition.HasAdvantage(index) return run.records[index] ~= nil and run.records[index].finding ~= nil end
    function SurvivorExpedition.UseAdvantage(index)
        if not SurvivorExpedition.HasAdvantage(index) or run.records[index].used then return false end
        run.records[index].used = true
        Speak(chapters[index], "insight")
        return true
    end
    function SurvivorExpedition.RecordReward(id)
        if run.records[run.stage] then run.records[run.stage].risk = string.format(texts.risk.claimed, SurvivorEquipment.Name(id)) end
    end
    function SurvivorExpedition.Journal(index)
        local record = run.records[index]
        if not record then return "" end
        local journal = texts.journal
        return (record.finding and string.format(journal.finding, record.finding) or journal.noFinding)
            .. (record.finding and string.format(journal.advantage, chapters[index].advantage, record.used and journal.used or journal.held) or "")
            .. string.format(journal.risk, record.risk or texts.risk.none)
    end
    function SurvivorExpedition.BeginStage(unit, index, elapsed, callback, combatPort)
        -- EndStage leaves a run with only the journal, so every stage field starts fresh.
        SurvivorExpedition.EndStage()
        assert(type(combatPort) == "table", "Expedition needs the combat port")
        run.hero, run.stage, run.started, run.rewardCallback, run.combat = unit, index, elapsed, callback, combatPort
        run.records[run.stage] = {risk = texts.risk.none}
        local points = SurvivorStage.SearchPoints(run.stage)
        run.objective = #points == searches[run.stage].count and {points = points, index = 1, x = points[1].x, y = points[1].y} or nil
        run.risk = Place(math.pi * 1.25 + (run.stage - 1) * math.pi / 2)
        if run.objective then run.objective.progress, run.objective.state = 0, "waiting" end
        if run.risk then run.risk.state = "waiting" end
    end
    local function CompleteSearch()
        run.objective.state = "complete"
        RemoveMarker(run.objective)
        local chapter = chapters[run.stage]
        run.records[run.stage].finding, run.records[run.stage].reply = chapter.finding, chapter.reply
        local healthReward = run.combat.grantRecovery()
        run.rewardCallback("search")
        SurvivorUtil.Present("clue cue", outside.Cue, "clue")
        Say(string.format(texts.searchDone, healthReward))
        Speak(chapter, "reply")
    end
    local function AdvanceSearch()
        local chapter = chapters[run.stage]
        Speak(chapter, "beats", run.objective.index)
        RemoveMarker(run.objective)
        if run.objective.index == #run.objective.points then CompleteSearch(); return end
        run.objective.index, run.objective.progress = run.objective.index + 1, 0
        local point = run.objective.points[run.objective.index]
        run.objective.x, run.objective.y = point.x, point.y
        Marker(run.objective, string.format(texts.searchStepMarker, chapter.name, run.objective.index, #run.objective.points), searchColor)
        PingMinimapEx(point.x, point.y, 4, searchColor[1], searchColor[2], searchColor[3], false)
    end
    function SurvivorExpedition.OnKill(dead, isBoss)
        if isBoss or not run.hero or not run.objective or run.objective.state ~= "search" then return end
        local chapter, search = chapters[run.stage], searches[run.stage]
        if search.mode == "courier" and dead == run.objective.courier then
            run.objective.courier = nil
            Speak(chapter, "beats", 1)
            CompleteSearch()
        elseif search.mode == "study" and Near(run.hero, run.objective, 320) and Near(dead, run.objective, 450) then
            run.objective.progress = run.objective.progress + 0.6
            if run.objective.progress >= search.seconds then AdvanceSearch() end
        end
    end
    function SurvivorExpedition.Step(dt, elapsed)
        if not run.hero or not RunSession.IsRunning() then return end
        local age, chapter, search = elapsed - run.started, chapters[run.stage], searches[run.stage]
        if age >= SurvivorConfig.StageTiming(run.stage).bossStart then
            if run.objective and run.objective.state ~= "complete" then
                run.objective.state = "closed"; RemoveMarker(run.objective)
                if run.objective.courier then run.combat.releaseCourier(run.objective.courier); run.objective.courier = nil end
            end
            if run.risk and run.risk.state ~= "complete" then run.risk.state = "closed"; RemoveMarker(run.risk) end
            return
        end
        run.pulse = run.pulse + dt
        if run.objective and run.objective.state == "waiting" and age >= 20 and elapsed >= (run.objective.retry or 0) then
            if search.mode == "courier" then
                run.objective.courier = run.combat.spawnCourier(run.objective.points)
                run.objective.retry = elapsed + 0.5
            end
            if search.mode ~= "courier" or run.objective.courier then
                run.objective.state = "search"
                Marker(run.objective, string.format(texts.searchMarker, chapter.name), searchColor)
                PingMinimapEx(run.objective.x, run.objective.y, 4, searchColor[1], searchColor[2], searchColor[3], false)
            end
        end
        if run.objective and run.objective.state == "search" then
            local remaining = SurvivorExpedition.SearchRemaining()
            if remaining <= 30 and not run.objective.deadlineWarned then
                run.objective.deadlineWarned = true
                Say(string.format(texts.searchDeadline, math.ceil(remaining)))
            end
            if search.mode == "courier" and run.objective.courier then
                run.objective.x, run.objective.y = GetUnitX(run.objective.courier), GetUnitY(run.objective.courier)
                SetTextTagPos(run.objective.tag, run.objective.x, run.objective.y, 90)
            elseif search.seconds then
                if Near(run.hero, run.objective, search.mode == "study" and 260 or 180) then run.objective.progress = run.objective.progress + dt end
                if run.objective.progress >= search.seconds then AdvanceSearch() end
            elseif Near(run.hero, run.objective, 180) then AdvanceSearch() end
        end
        local riskOpens, riskCloses = RiskWindow()
        if run.risk and run.risk.state == "waiting" and age >= riskOpens then
            run.risk.state = "offered"
            Marker(run.risk, string.format(texts.riskMarker, chapter.relic), riskColor)
            PingMinimapEx(run.risk.x, run.risk.y, 4, riskColor[1], riskColor[2], riskColor[3], false)
            SurvivorUtil.Present("risk line", outside.Say, texts.recordSpeaker, chapter.temptation)
        end
        if run.risk and run.risk.state == "offered" then
            if age >= riskCloses then run.risk.state = "closed"; RemoveMarker(run.risk) end
        elseif run.risk and run.risk.state == "active" and elapsed >= run.risk.untilTime then
            run.risk.state = "complete" -- Consume before a modal callback; no duplicate rewards.
            run.records[run.stage].risk = texts.risk.survived
            Speak(nil, "riskDone")
            run.rewardCallback("risk")
        end
        if run.pulse >= 15 then
            run.pulse = 0
            local point = run.objective and run.objective.state == "search" and run.objective or run.risk and run.risk.state == "offered" and run.risk
            if point then PingMinimapEx(point.x, point.y, 2, point == run.objective and searchColor[1] or riskColor[1], 180, 220, false) end
        end
    end
    function SurvivorExpedition.Status(riskOnly)
        if not run.hero then return "" end
        local chapter, search, lines, status = chapters[run.stage], searches[run.stage], {}, texts.status
        if not riskOnly and run.objective and run.objective.state == "search" then
            lines[#lines + 1] = string.format(status.search, chapter.name, Locate(run.objective))
            lines[#lines + 1] = string.format(status.searchEnds, math.ceil(SurvivorExpedition.SearchRemaining()))
            lines[#lines + 1] = chapter.action .. (search.seconds and string.format(status.hold, math.min(run.objective.progress, search.seconds), search.seconds)
                or search.mode ~= "courier" and string.format(status.points, run.objective.index - 1, #run.objective.points) or "")
        end
        if run.risk and run.risk.state == "offered" then
            local _, closes = RiskWindow()
            lines[#lines + 1] = string.format(status.risk, chapter.relic, Locate(run.risk))
            lines[#lines + 1] = string.format(status.riskAccept, math.ceil(math.max(0, closes - (RunSession.GetElapsed() - run.started))),
                SurvivorConfig.encounters[run.stage].riskReward.label)
            lines[#lines + 1] = string.format(status.riskPenalty, RiskPenalty(" · "))
            lines[#lines + 1] = status.riskKeeps
        elseif SurvivorExpedition.RiskActive() then
            lines[#lines + 1] = string.format(status.riskActive, math.ceil(math.max(0, run.risk.untilTime - RunSession.GetElapsed())),
                RiskPenalty(" / "))
        end
        return table.concat(lines, "\n")
    end
    function SurvivorExpedition.SetPaused(paused)
        for _, point in ipairs({run.objective or false, run.risk or false}) do
            if point and point.effect then BlzSetSpecialEffectTimeScale(point.effect, paused and 0 or 1) end
        end
    end
    function SurvivorExpedition.EndStage()
        if run.risk and run.risk.state == "active" and run.records[run.stage] then run.records[run.stage].risk = texts.risk.interrupted end
        -- Detach ownership before native calls; a failed removal must not keep
        -- the old markers or block the next BeginStage/Reset.
        local old = run
        run = NewRun(old.records, old.stage)
        local oldObjective, oldRisk, oldCombat = old.objective, old.risk, old.combat
        local errors = {}
        local function Release(label, point)
            if not point then return end
            local effect, tag = point.effect, point.tag
            point.effect, point.tag = nil, nil
            if effect then RunSession.Attempt(errors, label .. " effect", function() DestroyEffect(effect) end) end
            if tag then RunSession.Attempt(errors, label .. " text", function() DestroyTextTag(tag) end) end
        end
        Release("objective", oldObjective)
        Release("risk", oldRisk)
        local courier = oldObjective and oldObjective.courier
        if courier and oldCombat then
            oldObjective.courier = nil
            RunSession.Attempt(errors, "courier", function() oldCombat.releaseCourier(courier) end)
        end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    function SurvivorExpedition.Reset()
        local ok, message = pcall(SurvivorExpedition.EndStage)
        run = NewRun()
        if not ok then error(message, 0) end
    end
end
