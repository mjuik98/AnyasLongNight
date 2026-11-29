-- Equipment set and attack-tag effects layered on weapon hits: damage modifiers
-- (pursuer, mire, tracker, commander), on-hit procs (bulwark, destroyer, storm, frost,
-- blade), chain endings (conductor), falling extras (bombardier), the ember burst,
-- Putress status-death procs and the status rules sets change (reaction, poison cap).
-- Set extras never re-trigger other sets or statuses.
-- Each effect's school (member weapons) and numbers come from SurvivorConfig.setEffects.
-- Every set is one entry in the registry below; the weapon engines, the status rules and
-- the hit pipeline call the hook points at the end of this file, which ask every equipped
-- entry that answers them. No other module names a set.
-- SurvivorCombat binds the hit pipeline once and attaches each run table.
SurvivorCombatSets = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local Status = SurvivorCombatStatus
    local effects = SurvivorConfig.setEffects
    local Enemy, GroundTarget, Hit, AreaHit, Candidates, AreaCandidates, ReleaseCandidates
    local ImpactPoint, ProcVisual, FallPayload, Residue, TagSecondary
    function SurvivorCombatSets.Bind(combat)
        Enemy, GroundTarget, Hit, AreaHit = combat.Enemy, combat.GroundTarget, combat.Hit, combat.AreaHit
        Candidates, AreaCandidates, ReleaseCandidates = combat.Candidates, combat.AreaCandidates, combat.ReleaseCandidates
        ImpactPoint, ProcVisual, FallPayload, TagSecondary = combat.ImpactPoint, combat.ProcVisual, combat.FallPayload, combat.TagSecondary
        Residue = combat.Residue
    end
    -- run.sets, created by SurvivorCombat's NewRun: stage[set] holds a set's counters and
    -- cooldowns for the current stage (BeginStage drops them), runState[set] what lasts the
    -- whole run (cooldowns on the run clock), inStatusProc the status-death reentry guard.
    function SurvivorCombatSets.NewState() return {stage = {}, runState = {}, inStatusProc = false} end
    -- The current run table (SurvivorCombat's NewRun): hero, unit records, stats and run.sets.
    function SurvivorCombatSets.Attach(state) run = state end
    function SurvivorCombatSets.BeginStage() run.sets.stage = {} end
    local function StageState(set)
        local state = run.sets.stage[set]
        if not state then state = {}; run.sets.stage[set] = state end
        return state
    end
    local function RunState(set)
        local state = run.sets.runState[set]
        if not state then state = {}; run.sets.runState[set] = state end
        return state
    end
    -- A per-weapon {hits, ready} counter inside the set's stage state.
    local function WeaponCounter(set, weapon)
        local state = StageState(set)
        local counter = state[weapon] or {hits = 0, ready = 0}
        state[weapon] = counter
        return counter
    end
    -- The set's 4-piece effect is equipped (SurvivorAugments derives run.stats.sets).
    local function Equipped(set) return run.stats ~= nil and run.stats.sets[set] and true or false end
    -- The weapon belongs to the set's school.
    local function Member(set, weapon) return SurvivorConfig.SetMember(effects[set], weapon) end
    -- A full-strength primary attack (no set/secondary/extra hit) of one of the set's weapons.
    local function PrimaryTagAttack(object, set)
        return not object.setProc and not object.secondary and not object.tagExtra
            and (not object.statusScale or object.statusScale >= 1) and Member(set, object.weapon)
    end
    local function Running() return RunSession.IsRunning() and Alive(run.hero) end
    -- The registry, in hook order. An entry answers any of these hooks, which the hook
    -- points call only while the entry's set is equipped (always = true: also unequipped,
    -- the entry checks Equipped itself):
    --   modify[delivery](object, target, damage) -> damage    homing, zone, pierce or summon damage
    --   hit(target, amount, weapon, baseAmount, now)           a primary weapon hit that dealt damage
    --   chainEnd(weapon, target, damage, source)               a chain's last target or an orb's relay
    --                                                          (source: the relaying orb, nil for a chain)
    --   fallingCast(id, x, y, z, damage, radius, model, scale) a primary falling cast
    --   zoneExpire(zone)                                       a zone reaching the end of its life
    --   statusDeath(dead, record, area)                        a statused enemy's death (area: x, y, z, now, Nearby)
    --   guard(now) -> factor                                   the hero's damage-taken factor
    --   reaction() -> factor                                   a poison reaction's damage factor
    --   reactionKill(weapon, x, y)                             a poison reaction killed its target
    --   poisonCap() -> stacks                                  extra poison stacks above the cap
    --   orderedPierce = true                                   returning blades hit in sweep order
    --   idle()                                                 every status tick while unequipped
    --   drop(state)                                            the set was unequipped: reset its stage
    --                                                          state (default: forget it; keep = true skips)
    -- Each hook checks its own school, so a new set adds one entry and its setEffects row.
    local registry = {}
    local function Define(set, entry)
        assert(effects[set], "Set effect without a setEffects row " .. set)
        entry.id = set
        registry[#registry + 1] = entry
    end
    -- Pursuer: homing attacks that flew long enough hit harder.
    Define("pursuer", {modify = {homing = function(object, _, damage)
        local effect = effects.pursuer
        if PrimaryTagAttack(object, "pursuer") and (object.flightAge or 0) + 0.0000001 >= effect.after then
            return damage * effect.damage
        end
        return damage
    end}})
    -- Mire: each zone ramps its damage on the same enemy. Unequipped, a zone forgets its ramp.
    Define("mire", {always = true, modify = {zone = function(zone, target, damage)
        if not Equipped("mire") then zone.rampHits = nil; return damage end
        if damage <= 0 or zone.status or not PrimaryTagAttack(zone, "mire") or not Enemy(target) then return damage end
        local effect = effects.mire
        zone.rampHits = zone.rampHits or {}
        local count = math.min(effect.hits, (zone.rampHits[target] or 0) + 1)
        zone.rampHits[target] = count
        return damage * (1 + (count - 1) * effect.step)
    end}})
    -- Tracker: each further enemy a piercing shot passes through takes more; returning
    -- blades meet the enemies along their sweep in order, so the count follows the path.
    Define("tracker", {orderedPierce = true, modify = {pierce = function(object, target, damage)
        if not Member("tracker", object.weapon) or object.secondary or object.tagExtra
            or object.statusScale and object.statusScale < 1 or not Enemy(target) then return damage end
        local effect = effects.tracker
        object.pierceTargets = object.pierceTargets or {}
        local count = object.pierceCount or 0
        if not object.pierceTargets[target] then
            count = count + 1
            object.pierceTargets[target], object.pierceCount = true, count
        end
        return damage * (1 + math.min(effect.steps, math.max(0, count - 1)) * effect.step)
    end}})
    -- Commander: every sixth real summon attack (not a multicast helper attack) hits double.
    -- object is the summon's weapon id; target is the attack's status scale.
    Define("commander", {modify = {summon = function(weapon, scale, damage)
        if scale ~= 1 then return damage end
        local effect = effects.commander
        local counter = WeaponCounter("commander", weapon)
        counter.hits = math.min(effect.hits, counter.hits + 1)
        local now = RunSession.GetElapsed()
        if counter.hits >= effect.hits and now >= counter.ready then
            counter.hits, counter.ready = 0, now + effect.cooldown
            return damage * effect.damage
        end
        return damage
    end}})
    -- Bulwark: hero damage taken is scaled down for a few seconds after a melee hit.
    Define("bulwark", {
        hit = function(_, _, weapon, _, now)
            if Member("bulwark", weapon) then StageState("bulwark").untilTime = now + effects.bulwark.duration end
        end,
        guard = function(now)
            return now < (StageState("bulwark").untilTime or 0) and effects.bulwark.taken or 1
        end,
    })
    -- Destroyer: every few explosive hits burst around the target.
    Define("destroyer", {hit = function(target, amount, weapon, baseAmount, now)
        if not Member("destroyer", weapon) then return end
        local effect, state = effects.destroyer, StageState("destroyer")
        state.hits = math.min(effect.hits, (state.hits or 0) + 1)
        if state.hits >= effect.hits and now >= (state.ready or 0) then
            state.hits, state.ready = 0, now + effect.cooldown
            local x, y, z = ImpactPoint(target)
            ProcVisual(x, y, z, SurvivorConfig.emberBurstModel, 0.5, weapon)
            AreaHit({x = x, y = y, z = z, radius = effect.radius, slow = 0, weapon = weapon,
                setProc = "tag", enemiesOnly = true}, (baseAmount or amount) * effect.damage)
        end
    end})
    -- The element sets below are exclusive: a weapon has one element.
    -- Storm: every few lightning hits call a bolt on the target (or the nearest enemy).
    Define("storm", {
        hit = function(target, amount, weapon, _, now)
            if not Member("storm", weapon) then return end
            local effect, state = effects.storm, StageState("storm")
            state.hits = math.min(effect.hits, (state.hits or 0) + 1)
            if state.hits >= effect.hits and now >= (state.ready or 0) then
                state.hits, state.ready = 0, now + effect.cooldown
                local victim = Enemy(target) and target
                    or ALICE_GetClosestObject(GetUnitX(run.hero), GetUnitY(run.hero), "hsEnemy", effect.searchRange, Enemy)
                if victim then
                    local x, y, z = ImpactPoint(victim)
                    ProcVisual(x, y, z, SurvivorConfig.monsoonModel, 1)
                    Hit(victim, amount * effect.damage, weapon, "secondary")
                end
            end
        end,
        -- Unequipping drops the hit count; the cooldown keeps running.
        drop = function(state) state.hits = 0 end,
    })
    -- Frost: every few hits on a slowed enemy freeze it (bosses take damage instead).
    -- Unequipped, every enemy's stacks reset.
    Define("frost", {
        hit = function(target, amount, weapon, _, now)
            if not Member("frost", weapon) or not Enemy(target) then return end
            local effect = effects.frost
            local record, slowed = run.units[target], false
            for _, slow in pairs(record.slows or {}) do if slow.expires > now then slowed = true end end
            if not slowed then record.frostHits = 0; Status.TrackFrostStacks(target, false); return end
            if now < (record.frostReady or 0) then return end
            record.frostHits = (record.frostHits or 0) + 1
            Status.TrackFrostStacks(target, true)
            if record.frostHits >= effect.hits then
                record.frostHits, record.frostReady = 0, now + effect.cooldown
                Status.TrackFrostStacks(target, false)
                local x, y, z = ImpactPoint(target)
                ProcVisual(x, y, z, effect.model, 0.8)
                if record.boss then Hit(target, amount * effect.bossDamage, weapon, "secondary")
                else Status.Freeze(target, effect.freeze) end
            end
        end,
        idle = function() Status.ClearFrostStacks() end,
    })
    -- Blade: a blade hit cleaves the ground around its target.
    Define("blade", {
        hit = function(target, amount, weapon, _, now)
            local state = StageState("blade")
            if not Member("blade", weapon) or now < (state.ready or 0) then return end
            local effect = effects.blade
            state.ready = now + effect.cooldown
            local x, y = GetUnitX(target), GetUnitY(target)
            ProcVisual(x, y, Height(x, y) + SurvivorConfig.weaponMotion.bladeHeight, SurvivorConfig.bladeProcModel, 1.5)
            local candidates = AreaCandidates(x, y, effect.radius, "bladeSet")
            for _, u in ipairs(candidates) do
                if GroundTarget(u) then
                    local dx, dy = GetUnitX(u) - x, GetUnitY(u) - y
                    if dx * dx + dy * dy <= effect.radius ^ 2 then Hit(u, amount * effect.damage, weapon, "secondary") end
                end
            end
            ReleaseCandidates(candidates)
        end,
        keep = true,
    })
    -- Conductor: a chain's end (or a primary orb's relay) strikes once more, per weapon cooldown.
    Define("conductor", {chainEnd = function(weapon, target, damage, source)
        if source and not PrimaryTagAttack(source, "conductor") then return end
        if not Member("conductor", weapon) or not Enemy(target) or not Running() then return end
        local now, effect, state = RunSession.GetElapsed(), effects.conductor, StageState("conductor")
        if now < (state[weapon] or 0) then return end
        state[weapon] = now + effect.cooldown
        local x, y, z = ImpactPoint(target)
        ProcVisual(x, y, z, SurvivorConfig.chainHitModel, 0.6, weapon)
        Hit(target, damage * effect.damage, weapon, "tag")
    end})
    -- Bombardier: every fourth primary falling cast drops a small extra payload.
    Define("bombardier", {fallingCast = function(id, x, y, z, damage, radius, model, scale)
        if not Member("bombardier", id) then return end
        local effect = effects.bombardier
        local counter = WeaponCounter("bombardier", id)
        counter.hits = math.min(effect.hits, counter.hits + 1)
        local now = RunSession.GetElapsed()
        if counter.hits < effect.hits or now < counter.ready then return end
        counter.hits, counter.ready = 0, now + effect.cooldown
        FallPayload(id, x, y, z, effect.fall, model, scale, function()
            -- Still equipped when the payload lands.
            if not Equipped("bombardier") or not Running() then return end
            ProcVisual(x, y, z, SurvivorConfig.meteorImpactModel, 0.45, id)
            AreaHit({x = x, y = y, z = z, radius = radius * effect.radius, slow = 0, weapon = id,
                setProc = "tag", enemiesOnly = true}, damage * effect.damage)
        end, true)
    end})
    -- Ember: the ember trail's zones burst when they expire.
    Define("ember", {zoneExpire = function(zone)
        local effect = effects.ember
        if zone.weapon ~= effect.weapon or not Alive(run.hero) then return end
        ProcVisual(zone.x, zone.y, zone.z, SurvivorConfig.emberBurstModel, zone.radius / 240)
        local candidates = AreaCandidates(zone.x, zone.y, zone.radius, "ember")
        for _, u in ipairs(candidates) do
            if GroundTarget(u) then
                local dx, dy = GetUnitX(u) - zone.x, GetUnitY(u) - zone.y
                if dx * dx + dy * dy <= zone.radius ^ 2 then Hit(u, zone.damage * effect.damage, effect.weapon, "secondary") end
            end
        end
        ReleaseCandidates(candidates)
    end})
    -- Apothecary: the poison cap rises, and a heavily poisoned enemy's death spreads half
    -- its poison to the nearest enemies.
    Define("apothecary", {
        poisonCap = function() return effects.apothecary.poisonMax end,
        statusDeath = function(_, record, area)
            local spread = effects.apothecary
            if (record.poison or 0) >= spread.spreadAt and area.now < (record.poisonUntil or 0) then
                for _, target in ipairs(area.Nearby(spread.radius, spread.targets)) do
                    Status.Apply(target.unit, record.poisonWeapon, {poison = math.floor(record.poison / 2)}, 1)
                end
            end
        end,
    })
    -- Gravewarden: a fully cursed enemy's death bursts and curses its neighbours (run-clock cooldown).
    Define("gravewarden", {statusDeath = function(_, record, area)
        local soul, state = effects.gravewarden, RunState("gravewarden")
        if Status.CurseStacks(record) >= SurvivorConfig.status.curseMax and area.now >= (state.ready or 0) then
            state.ready = area.now + soul.cooldown
            ProcVisual(area.x, area.y, area.z, SurvivorConfig.soulBurstModel, 1.2, record.lastWeapon)
            for _, target in ipairs(area.Nearby(soul.radius)) do
                Hit(target.unit, (record.lastHit or 0) * soul.damage, record.lastWeapon, "secondary")
                if Enemy(target.unit) then Status.Apply(target.unit, record.lastWeapon, {curse = soul.curse}, 1) end
            end
        end
    end})
    -- Apprentice: reactions hit harder, and a reaction kill leaves a short poison residue.
    Define("apprentice", {
        reaction = function() return effects.apprentice.reaction end,
        reactionKill = function(weapon, x, y) Residue(weapon, x, y) end,
    })
    for set in pairs(effects) do
        local defined = false
        for _, entry in ipairs(registry) do defined = defined or entry.id == set end
        assert(defined, "Set effect without a combat entry " .. set)
    end

    -- Hook points. Each asks the equipped entries (and the always entries) in registry order.
    local function Asked(entry) return entry.always or Equipped(entry.id) end
    -- Unequipped sets run their idle hook and drop their stage counters.
    function SurvivorCombatSets.Update()
        local stage = run.sets.stage
        for _, entry in ipairs(registry) do
            if not Equipped(entry.id) then
                if entry.idle then entry.idle() end
                local state = stage[entry.id]
                if state and not entry.keep then
                    if entry.drop then entry.drop(state) else stage[entry.id] = nil end
                end
            end
        end
    end
    -- delivery: "homing", "zone", "pierce" or "summon" (object = weapon id, target = status scale).
    function SurvivorCombatSets.Modify(delivery, object, target, damage)
        for _, entry in ipairs(registry) do
            local modify = entry.modify and entry.modify[delivery]
            if modify and Asked(entry) then damage = modify(object, target, damage) end
        end
        return damage
    end
    -- The hero's damage-taken factor from every guarding set (1 when none applies).
    function SurvivorCombatSets.MeleeGuard(now)
        local factor = 1
        for _, entry in ipairs(registry) do if entry.guard and Asked(entry) then factor = factor * entry.guard(now) end end
        return factor
    end
    -- A poison reaction's damage factor (1 when no set changes it).
    function SurvivorCombatSets.ReactionScale()
        local factor = 1
        for _, entry in ipairs(registry) do if entry.reaction and Asked(entry) then factor = factor * entry.reaction() end end
        return factor
    end
    -- A poison reaction killed its target at (x, y).
    function SurvivorCombatSets.ReactionKill(weapon, x, y)
        for _, entry in ipairs(registry) do
            if entry.reactionKill and Asked(entry) then entry.reactionKill(weapon, x, y) end
        end
    end
    -- Poison stacks the equipped sets allow above the status cap.
    function SurvivorCombatSets.PoisonCapBonus()
        local bonus = 0
        for _, entry in ipairs(registry) do if entry.poisonCap and Asked(entry) then bonus = bonus + entry.poisonCap() end end
        return bonus
    end
    -- Returning blades hit the enemies along each sweep in order (a set counts their order).
    function SurvivorCombatSets.OrderedPierce()
        for _, entry in ipairs(registry) do if entry.orderedPierce and Asked(entry) then return true end end
        return false
    end
    -- A primary weapon hit that dealt damage. A proc may end the run or kill the hero; later sets then skip.
    function SurvivorCombatSets.SetHit(target, amount, weapon, baseAmount)
        if not run.stats or not Running() then return end
        local now = RunSession.GetElapsed()
        for _, entry in ipairs(registry) do
            if entry.hit and Asked(entry) then
                entry.hit(target, amount, weapon, baseAmount, now)
                if not Running() then return end
            end
        end
    end
    -- A chain ended on target (source nil), or a relaying orb (source) reached its relay target.
    function SurvivorCombatSets.RelayEnd(weapon, target, damage, source)
        if not run.stats then return end
        for _, entry in ipairs(registry) do
            if entry.chainEnd and Asked(entry) then entry.chainEnd(weapon, target, damage, source) end
        end
    end
    function SurvivorCombatSets.RecordFallingCast(id, x, y, z, damage, radius, model, scale)
        for _, entry in ipairs(registry) do
            if entry.fallingCast and Asked(entry) then entry.fallingCast(id, x, y, z, damage, radius, model, scale) end
        end
    end
    function SurvivorCombatSets.ExpireEmber(zone)
        if not run.stats then return end
        for _, entry in ipairs(registry) do if entry.zoneExpire and Asked(entry) then entry.zoneExpire(zone) end end
    end
    -- Putress 4-piece set effects that trigger when a statused enemy dies.
    function SurvivorCombatSets.StatusDeath(dead, record)
        if not run.stats or run.sets.inStatusProc or TagSecondary() or not Alive(run.hero) then return end
        local x, y, z = ImpactPoint(dead)
        local area = {x = x, y = y, z = z, now = RunSession.GetElapsed()}
        -- The enemies nearest the dead one within radius, nearest first, at most limit.
        function area.Nearby(radius, limit)
            local list, chosen = Candidates(x, y, x, y, radius, "statusDeath"), {}
            for _, u in ipairs(list) do
                local distance = (GetUnitX(u) - x) ^ 2 + (GetUnitY(u) - y) ^ 2
                if u ~= dead and Enemy(u) and distance <= radius * radius then chosen[#chosen + 1] = {unit = u, distance = distance} end
            end
            ReleaseCandidates(list)
            table.sort(chosen, function(a, b) return a.distance < b.distance
                or a.distance == b.distance and GetHandleId(a.unit) < GetHandleId(b.unit) end)
            for i = #chosen, (limit or #chosen) + 1, -1 do chosen[i] = nil end
            return chosen
        end
        local sets = run.sets
        sets.inStatusProc = true
        -- Release the reentry guard even when a nested proc fails; a stuck guard
        -- would silently disable every later status-death set effect.
        local ok, message = pcall(function()
            for _, entry in ipairs(registry) do
                if entry.statusDeath and Asked(entry) then entry.statusDeath(dead, record, area) end
            end
        end)
        sets.inStatusProc = false
        if not ok then error(message, 0) end
    end
end
