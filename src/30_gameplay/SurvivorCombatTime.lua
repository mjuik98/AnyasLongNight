-- Combat time: the pause reasons a unit sits in, each unit's own clock, the time-stop
-- rune (stopped enemies, the boss's shorter stop and the screen filter) and the time
-- scale of hostile combat objects. SurvivorCombat binds its primitives once and attaches
-- each run table; the time fields live in it (frozen, timeStopUntil, timeStopBossUntil,
-- timeStopUnits, hostileObjects).
SurvivorCombatTime = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Status = SurvivorCombatStatus
    local Enemy, ObjectStyle, Outside
    function SurvivorCombatTime.Bind(combat)
        Enemy, ObjectStyle, Outside = combat.Enemy, combat.ObjectStyle, combat.Outside
    end
    -- The run table owned by SurvivorCombat (units, frozen and the time-stop fields).
    function SurvivorCombatTime.Attach(state) run = state end
    local function UnitTimeStopped(u, now)
        local record = run.units[u]
        return record ~= nil and record.timeStopUntil ~= nil and record.timeStopUntil > (now or RunSession.GetElapsed())
    end
    -- Each combat pause source names its reason (menu, timeStop, freeze, special, prop);
    -- a unit stays paused while any holds. The native state from before the first
    -- reason is restored once the last one ends, so outside pauses survive.
    -- skipNative only records the reason (a dead unit keeps its last native state).
    local function SetUnitPause(u, record, reason, active, skipNative)
        local reasons = record.pauseReasons
        if active then
            if not reasons then
                reasons = {}
                record.pauseReasons = reasons
                record.nativePaused = SurvivorUtil.UnitExists(u) and IsUnitPaused(u)
            end
            reasons[reason] = true
        elseif reasons then
            reasons[reason] = nil
            if next(reasons) == nil then record.pauseReasons = nil end
        end
        if not skipNative and SurvivorUtil.UnitExists(u) then
            PauseUnit(u, record.pauseReasons ~= nil or record.nativePaused == true)
        end
    end
    -- A unit's own clock: run time minus the time stops it has sat through. Its attack,
    -- trait, support and rush deadlines are kept on this clock, so a stop never shifts them.
    local function UnitTime(record, now)
        return (now or RunSession.GetElapsed()) - (record.stoppedFor or 0)
    end
    local function HostileStopped(object)
        if not object.hostile then return false end
        -- Keep source-bound motion synchronized with the unit's pause state.
        if object.identifier == "hsBossSpecial" and not object.trail then return UnitTimeStopped(object.source) end
        return RunSession.GetElapsed() < run.timeStopUntil
    end
    local function ObjectTimeScale(object, stopped)
        local scale = stopped and 0 or 1
        if object.visual then BlzSetSpecialEffectTimeScale(object.visual, scale) end
        if object.markers then
            for _, effect in ipairs(object.markers) do BlzSetSpecialEffectTimeScale(effect, scale) end
        end
        object.timeStopVisualFrozen = stopped
    end
    -- Hostile objects (ObjectStyle) freeze with a time stop or a combat pause.
    local function TrackHostile(object)
        object.hostile = ObjectStyle(object).hostile == true
        if object.hostile then
            run.hostileObjects[object] = true
            ObjectTimeScale(object, run.frozen or HostileStopped(object))
        end
    end
    local function StopUnitTime(u, record, deadline)
        local now = RunSession.GetElapsed()
        if deadline <= now or not Enemy(u) then return end
        if not record.timeStopUntil then record.timeStopStarted = now end
        record.timeStopUntil = deadline
        run.timeStopUnits[u] = true
        SetUnitPause(u, record, "timeStop", true)
        SetUnitTimeScale(u, 0)
        Status.Color(u, record, true)
        if record.cosmetic then BlzSetSpecialEffectTimeScale(record.cosmetic, 0) end
    end
    local function ReleaseUnitTime(u, record, now)
        local duration = math.max(0, math.min(now, record.timeStopUntil) - record.timeStopStarted)
        record.stoppedFor = (record.stoppedFor or 0) + duration
        if SurvivorUtil.UnitExists(u) then Status.Color(u, record, false) end
        local alive = Alive(u)
        SetUnitPause(u, record, "timeStop", false, not alive)
        if alive then
            SetUnitTimeScale(u, run.frozen and 0 or 1)
            if record.cosmetic then BlzSetSpecialEffectTimeScale(record.cosmetic, run.frozen and 0 or 1) end
        end
        record.timeStopUntil, record.timeStopStarted = nil, nil
        run.timeStopUnits[u] = nil
    end
    local function RefreshTimeStopFilter(immediate)
        Outside.TimeStopFilter(not immediate and not run.frozen and RunSession.IsRunning()
            and RunSession.GetElapsed() < run.timeStopUntil, immediate)
    end
    local function UpdateTimeStop(now, force)
        if run.timeStopUntil == 0 and next(run.timeStopUnits) == nil and not force then return end
        for u in pairs(run.timeStopUnits) do
            local record = run.units[u]
            if not record or not record.alive then run.timeStopUnits[u] = nil
            elseif now >= record.timeStopUntil then ReleaseUnitTime(u, record, now) end
        end
        for object in pairs(run.hostileObjects) do
            local stopped = run.frozen or HostileStopped(object)
            if object.timeStopVisualFrozen ~= stopped then ObjectTimeScale(object, stopped) end
        end
        if now >= run.timeStopUntil and next(run.timeStopUnits) == nil then run.timeStopUntil, run.timeStopBossUntil = 0, 0 end
        RefreshTimeStopFilter()
    end
    local function ResetTimeStop()
        local now = RunSession.GetElapsed()
        for u in pairs(run.timeStopUnits) do
            if run.units[u] then ReleaseUnitTime(u, run.units[u], now) end
        end
        run.timeStopUntil, run.timeStopBossUntil = 0, 0
        RefreshTimeStopFilter(true)
        UpdateTimeStop(now, true)
    end
    function SurvivorCombatTime.StopTime()
        if not RunSession.IsRunning() or not Alive(run.hero) then return end
        local now, config = RunSession.GetElapsed(), SurvivorConfig.bonusProps
        run.timeStopUntil = math.max(run.timeStopUntil, now + config.timeStopDuration)
        run.timeStopBossUntil = math.max(run.timeStopBossUntil, now + config.timeStopBossDuration)
        for u, record in pairs(run.units) do
            if Enemy(u) then StopUnitTime(u, record, record.boss and run.timeStopBossUntil or run.timeStopUntil) end
        end
        UpdateTimeStop(now)
    end
    SurvivorCombatTime.UnitTimeStopped, SurvivorCombatTime.SetUnitPause = UnitTimeStopped, SetUnitPause
    SurvivorCombatTime.UnitTime, SurvivorCombatTime.HostileStopped = UnitTime, HostileStopped
    SurvivorCombatTime.ObjectTimeScale, SurvivorCombatTime.TrackHostile = ObjectTimeScale, TrackHostile
    SurvivorCombatTime.StopUnitTime, SurvivorCombatTime.RefreshFilter = StopUnitTime, RefreshTimeStopFilter
    SurvivorCombatTime.Update, SurvivorCombatTime.Reset = UpdateTimeStop, ResetTimeStop
end
