-- Hero survival: damage taken by the hero (risk, set guard, search ward), the shadow
-- escape that replaces one lethal hit per stage, and the recent damage log shown on
-- defeat. SurvivorCombat binds its primitives once and attaches each run table.
SurvivorCombatHero = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local CleanupCall = RunSession.Attempt
    local texts = SurvivorConfig.survivalTexts
    local Enemy, UnitTimeStopped, CreateObject, ZoneLifetime, HeroYaw, MeleeGuard, Outside
    function SurvivorCombatHero.Bind(combat)
        Enemy, UnitTimeStopped = combat.Enemy, combat.UnitTimeStopped
        CreateObject, ZoneLifetime, HeroYaw, MeleeGuard = combat.CreateObject, combat.ZoneLifetime, combat.HeroYaw, combat.MeleeGuard
        Outside = combat.Outside -- Presentation and expedition state (SurvivorCombat's outside port).
    end
    -- The run table owned by SurvivorCombat (hero, units, bounds, escape/ward/damage log fields).
    -- run.survival: shadow escape (ready, active until, uses, effect, owned invulnerability),
    -- the search ward, the damage context and the recent damage log with escapes per stage.
    function SurvivorCombatHero.NewState()
        return {escapeReady = true, escapeUntil = 0, escapeUses = 0, escapeEffect = nil, escapeOwnsInvulnerability = false,
            ward = 0, wardUntil = 0, damageContext = nil, recentDamage = {}, stageEscapeUses = {}}
    end
    function SurvivorCombatHero.Attach(state) run = state end
    -- A stage recharges the shadow escape and clears the hit log; the ward and escape counts carry over.
    function SurvivorCombatHero.BeginStage()
        run.survival.escapeReady = true
        run.survival.recentDamage = {}
    end

    -- Enemy hazards name the damage they deal; the damage event reads it for the log.
    function SurvivorCombatHero.HurtHero(source, amount, name, hint)
        local previous = run.survival.damageContext
        run.survival.damageContext = {name = name, hint = hint}
        local ok, message = pcall(UnitDamageTarget, source, run.hero, amount, false, false, ATTACK_TYPE_NORMAL, DAMAGE_TYPE_NORMAL, WEAPON_TYPE_WHOKNOWS)
        run.survival.damageContext = previous
        if not ok then error(message) end
    end
    function SurvivorCombatHero.WardStatus()
        return RunSession.GetElapsed() < run.survival.wardUntil and run.survival.ward or 0, math.max(0, run.survival.wardUntil - RunSession.GetElapsed())
    end
    function SurvivorCombatHero.GrantSearchRecovery()
        local config = SurvivorConfig.searchRecovery
        local maximum, before = BlzGetUnitMaxHP(run.hero), GetWidgetLife(run.hero)
        local heal = math.min(maximum * config.fraction, math.max(0, maximum - before))
        SetWidgetLife(run.hero, before + heal)
        run.survival.ward = maximum * config.fraction - heal
        run.survival.wardUntil = run.survival.ward > 0 and RunSession.GetElapsed() + config.wardDuration or 0
        return string.format(texts.recovery, heal)
            .. (run.survival.ward > 0 and string.format(texts.ward, run.survival.ward, config.wardDuration) or "")
    end
    -- Drops the search ward (stage end) without touching the escape.
    function SurvivorCombatHero.ClearWard() run.survival.ward, run.survival.wardUntil = 0, 0 end
    function SurvivorCombatHero.StageEscapeUses(index) return run.survival.stageEscapeUses[index] or 0 end
    function SurvivorCombatHero.DamageHistory()
        local lines, now = {}, RunSession.GetElapsed()
        for _, entry in ipairs(run.survival.recentDamage) do
            if now - entry.time <= SurvivorConfig.damageHistory.window then
                lines[#lines + 1] = string.format(texts.history, now - entry.time, entry.name,
                    entry.escaped and texts.escaped or string.format(texts.damage, entry.damage))
            end
        end
        local last = run.survival.recentDamage[#run.survival.recentDamage]
        return table.concat(lines, "\n"), last and last.hint or texts.hint
    end
    function SurvivorCombatHero.EscapeStatus()
        return run.survival.escapeReady, math.max(0, run.survival.escapeUntil - RunSession.GetElapsed()), run.survival.escapeUses
    end
    function SurvivorCombatHero.ClearEscape()
        local effect, release = run.survival.escapeEffect, run.survival.escapeOwnsInvulnerability
        run.survival.escapeEffect, run.survival.escapeOwnsInvulnerability = nil, false
        run.survival.escapeUntil = 0
        local errors = {}
        if release and SurvivorUtil.UnitExists(run.hero) then
            CleanupCall(errors, "escape invulnerability", function() SetUnitInvulnerable(run.hero, false) end)
        end
        if effect then CleanupCall(errors, "escape effect", function() DestroyEffect(effect) end) end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    -- Status upkeep: the ward and the shadow escape expire on the run clock.
    function SurvivorCombatHero.Update(now)
        if run.survival.ward > 0 and now >= run.survival.wardUntil then SurvivorCombatHero.ClearWard() end
        if run.survival.escapeUntil > 0 and now >= run.survival.escapeUntil then SurvivorCombatHero.ClearEscape() end
    end
    local function EscapeLanding(source)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local hasSource = source ~= run.hero and SurvivorUtil.UnitExists(source)
        local angle = hasSource and Atan2(y - GetUnitY(source), x - GetUnitX(source))
            or HeroYaw()
        local enemies = {}
        for u in pairs(run.units) do
            if Enemy(u) then enemies[#enemies + 1] = {GetUnitX(u), GetUnitY(u)} end
        end
        local bounds = run.bounds
        local function Walkable(px, py)
            if px < bounds.minX + 32 or px > bounds.maxX - 32
                or py < bounds.minY + 32 or py > bounds.maxY - 32 then return false end
            -- Check the hero's footprint, not just an empty center pixel.
            for ox = -32, 32, 32 do
                for oy = -32, 32, 32 do
                    if IsTerrainPathable(px + ox, py + oy, PATHING_TYPE_WALKABILITY) then return false end
                end
            end
            return true
        end
        local bestX, bestY, bestScore = x, y, -math.huge
        for _, distance in ipairs(SurvivorConfig.escape.distances) do
            for _, offset in ipairs({0, 1, -1, 2, -2, 3, -3, 4}) do
                local direction = angle + offset * math.pi / 4
                local tx, ty = x + math.cos(direction) * distance, y + math.sin(direction) * distance
                local clear = Walkable(tx, ty) and SurvivorStage.LineClear(x, y, tx, ty)
                -- Do not cross cliffs, trees or narrow gaps into an isolated pocket.
                local steps = math.ceil(distance / 32)
                for step = 1, steps - 1 do
                    if not clear then break end
                    clear = Walkable(x + (tx - x) * step / steps, y + (ty - y) * step / steps)
                end
                if clear then
                    local score = distance - math.abs(offset) * 20
                    for _, enemy in ipairs(enemies) do
                        local separation = math.sqrt((tx - enemy[1])^2 + (ty - enemy[2])^2)
                        score = score - math.max(0, 320 - separation) * 3 - math.max(0, 96 - separation) * 10
                    end
                    if score > bestScore then bestX, bestY, bestScore = tx, ty, score end
                end
            end
        end
        return bestX, bestY
    end
    local function EscapeBlink(source)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local tx, ty = EscapeLanding(source)
        CreateObject({identifier = "hsEscapeDeparture", x = x, y = y, z = Height(x, y), life = 0.7,
            isStationary = true, isAnonymous = true, selfInteractions = ZoneLifetime}, SurvivorConfig.escape.departureModel, 1.5)
        SetUnitX(run.hero, tx)
        SetUnitY(run.hero, ty)
        CreateObject({identifier = "hsEscapeArrival", x = tx, y = ty, z = Height(tx, ty), life = 0.9,
            isStationary = true, isAnonymous = true, selfInteractions = ZoneLifetime}, SurvivorConfig.escape.arrivalModel, 1.8)
        return (tx - x)^2 + (ty - y)^2 > 1
    end
    -- Replaces one lethal hit per stage: keeps the hero alive, blinks away and grants
    -- brief invulnerability. Called inside the damage event, before HP subtraction.
    local function Escape(source, now, entry)
        local hero = run.hero
        run.survival.escapeReady, run.survival.escapeUntil, run.survival.escapeUses = false, now + SurvivorConfig.escape.duration, run.survival.escapeUses + 1
        BlzSetEventDamage(0)
        SetWidgetLife(hero, math.max(GetWidgetLife(hero), BlzGetUnitMaxHP(hero) * SurvivorConfig.escape.lifeFloor))
        run.survival.escapeOwnsInvulnerability = not BlzIsUnitInvulnerable(hero)
        if run.survival.escapeOwnsInvulnerability then SetUnitInvulnerable(hero, true) end
        local moved = EscapeBlink(source)
        run.survival.escapeEffect = AddSpecialEffectTarget([[Abilities\Spells\Undead\AntiMagicShell\AntiMagicShell.mdl]], hero, "origin")
        BlzSetSpecialEffectScale(run.survival.escapeEffect, 1.2)
        BlzSetSpecialEffectColor(run.survival.escapeEffect, 185, 135, 255)
        run.survival.stageEscapeUses[run.stage] = (run.survival.stageEscapeUses[run.stage] or 0) + 1
        entry.escaped, entry.damage = true, 0
        -- The escape is already applied; its cue, notice and line are presentation only.
        SurvivorUtil.Present("escape cue", Outside.Cue, "escape")
        SurvivorUtil.Present("escape alert", Outside.Alert, 6,
            string.format(texts.escape, moved and texts.escapeMoved or texts.escapeHeld,
                math.floor(SurvivorConfig.escape.lifeFloor * 100 + 0.5), SurvivorConfig.escape.duration), 50, "escape")
        -- The playing hero speaks its own escape line for this stage (SurvivorConfig.heroes[id].lines).
        local _, profile = SurvivorUtil.HeroOf(hero)
        local lines = profile.lines.escape
        SurvivorUtil.Present("escape line", Outside.Say, profile.name, lines[run.stage] or lines[1])
    end
    -- The hero's damage event: post-mitigation, before HP subtraction; catches native melee too.
    function SurvivorCombatHero.OnDamaged(damage)
        -- The damage source and the session clock stay fixed for the whole event.
        local hero, source, now = run.hero, GetEventDamageSource(), RunSession.GetElapsed()
        if not RunSession.IsRunning() or now < run.survival.escapeUntil then BlzSetEventDamage(0); return end
        if UnitTimeStopped(source) then BlzSetEventDamage(0); return end
        if Outside.RiskActive() and Enemy(source) then damage = damage * SurvivorConfig.riskChallenge.enemyDamage end
        damage = damage * MeleeGuard(now) -- Bulwark set (1 while inactive).
        if run.survival.ward > 0 and now < run.survival.wardUntil then
            local absorbed = math.min(run.survival.ward, damage)
            run.survival.ward, damage = run.survival.ward - absorbed, damage - absorbed
        end
        local sourceName = source ~= hero and SurvivorUtil.UnitExists(source) and GetUnitName(source) or texts.environment
        local context = run.survival.damageContext or texts.melee
        local entry = {time = now, damage = math.min(damage, GetWidgetLife(hero)),
            name = string.format(texts.source, sourceName, context.name or texts.melee.name),
            hint = context.hint or texts.melee.hint}
        if run.survival.escapeReady and damage >= GetWidgetLife(hero) - 0.405 then Escape(source, now, entry)
        else BlzSetEventDamage(damage) end
        if damage > 0 then
            if #run.survival.recentDamage >= SurvivorConfig.damageHistory.entries then table.remove(run.survival.recentDamage, 1) end
            run.survival.recentDamage[#run.survival.recentDamage + 1] = entry
            if not entry.escaped then
                SurvivorUtil.Present("hit vignette", Outside.HitFlash, damage / BlzGetUnitMaxHP(hero))
            end
        end
    end
end
