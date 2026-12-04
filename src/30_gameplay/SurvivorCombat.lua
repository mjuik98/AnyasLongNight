-- ALICE owns scheduling, missile actors, target enumeration and zone pairs.
-- The run owns every created unit/effect and removes them on finish/restart.
-- This module keeps the run table, objects, hit pipeline, pause and lifecycle.
-- The damage ledger (SurvivorCombatLedger), weapon engines (SurvivorCombatWeapons with
-- SurvivorCombatDelivery, SurvivorCombatSummons and SurvivorCombatProfiles), status effects (SurvivorCombatStatus), set/tag
-- effects (SurvivorCombatSets), enemy hazards (SurvivorCombatHazards), supply crates
-- (SurvivorCombatSupplies), hero survival (SurvivorCombatHero), enemy spawning/steering
-- (SurvivorCombatEnemies), unit pauses and time stop (SurvivorCombatTime) and stage-end
-- removal (SurvivorCombatBattlefield) are bound to these primitives at load and attached
-- to each run table.
SurvivorCombat = {}
do
    local Status, Sets, Hazards = SurvivorCombatStatus, SurvivorCombatSets, SurvivorCombatHazards
    local Supplies, Hero, Enemies = SurvivorCombatSupplies, SurvivorCombatHero, SurvivorCombatEnemies
    local Weapons, Time, Battlefield = SurvivorCombatWeapons, SurvivorCombatTime, SurvivorCombatBattlefield
    local Delivery, Summons, Profiles = SurvivorCombatDelivery, SurvivorCombatSummons, SurvivorCombatProfiles
    local Ledger = SurvivorCombatLedger
    -- The one list of extracted combat modules. Each entry is wired by what it defines:
    -- Attach(run) always; Bind(primitives) at load; NewState() fills run[state] in every
    -- NewRun; BeginStage(elapsed) resets that state per stage. Adding a module is one row.
    local modules = {
        {module = Ledger, state = "damageTotals"}, {module = Time, state = "timeStop"},
        {module = Battlefield}, {module = Delivery}, {module = Summons, state = "summons"},
        {module = Profiles}, {module = Weapons, state = "casts"}, {module = Status, state = "status"},
        {module = Sets, state = "sets"}, {module = Hazards}, {module = Supplies, state = "supplies"},
        {module = Hero, state = "survival"}, {module = Enemies},
    }
    for _, entry in ipairs(modules) do
        local module = entry.module
        assert(type(module) == "table" and type(module.Attach) == "function", "Combat module without Attach")
        assert((entry.state ~= nil) == (type(module.NewState) == "function"), "Combat module state key and NewState must match")
        assert(module.BeginStage == nil or entry.state ~= nil, "Combat module BeginStage needs run state")
    end
    local UnitTimeStopped, SetUnitPause, HostileStopped = Time.UnitTimeStopped, Time.SetUnitPause, Time.HostileStopped
    local ObjectTimeScale, TrackHostile = Time.ObjectTimeScale, Time.TrackHostile
    -- Everything combat asks of the layers above it: presentation (alerts, cues, lines and
    -- screen effects), the expedition's risk and advantage state, and the loadout's stat
    -- displays. Those modules load after combat, so each call is late-bound; the optional
    -- presentation hooks (time-stop filter, hit vignette, stat displays) are skipped when absent.
    local outside = SurvivorUtil.LatePorts({
        Alert = {"SurvivorUI", "Alert"}, Cue = {"SurvivorUI", "Cue"}, Say = {"SurvivorUI", "Say"},
        HitFlash = {"SurvivorUI", "HitFlash", optional = true},
        TimeStopFilter = {"SurvivorUI", "SetTimeStopFilter", optional = true},
        RefreshStatDisplays = {"SurvivorNativeLoadout", "RefreshStatDisplays", optional = true},
        RiskActive = {"SurvivorExpedition", "RiskActive"}, UseAdvantage = {"SurvivorExpedition", "UseAdvantage"},
    })
    -- Everything one run owns lives in this table: Init fills it, Cleanup drops it for a
    -- fresh NewRun(), and BeginStage resets its stage fields. The extracted combat modules
    -- attach to the same table and keep their own state in one sub-table each, made by
    -- that module's NewState(), so a new field needs no second reset list.
    local function NewRun()
        local state = {
            hero = nil, stats = nil, bounds = nil, difficulty = SurvivorConfig.difficulties.normal,
            onKill = nil, onDeath = nil, onBonus = nil, -- The run owner's hooks (Init).
            damageTrigger = nil, deathTrigger = nil, bonusPickupTrigger = nil, queryGroup = nil,
            units = {}, objects = {}, hostileObjects = {}, candidatePool = {},
            -- Stage progress and pause state.
            stage = 1, stageStarted = 0, enemyCount = 0, boss = nil, bossDefeated = false, eliteSerial = 0,
            frozen = false, inventoryFrozen = false, inventoryVitals = nil, warningUntil = 0, friendlyWarning = false,
            -- Hit pipeline flags for nested secondary/tag hits.
            hitSecondary = false, tagSecondary = false,
        }
        -- Each extracted module's own state (see modules): the damage ledger (damageTotals),
        -- weapon clocks and the shatter cooldown (casts), live summons per weapon (summons),
        -- breakable supplies (supplies), time stop (timeStop), shadow escape, ward and damage
        -- log (survival), set counters (sets) and status unit lists (status).
        for _, entry in ipairs(modules) do
            if entry.state then state[entry.state] = entry.module.NewState() end
        end
        return state
    end
    local run = NewRun()
    -- run.units[u]: one record per unit combat owns. Records have no constructor of their
    -- own; this list is the one place that names every field and the module that writes it.
    -- Other modules may read a field (the status fields above all), never write it.
    --   every record:  alive (death trigger), cosmetic (an attached effect: Enemies traits,
    --                  Supplies markers; whoever removes the unit destroys it).
    --   hero:          enemy = false (Init).
    --   enemy:         enemy, elite, boss, profile, damageScale, attackSpeed, nextShot,
    --                  nextBlast (Enemies.Spawn); baseColor, baseSpeed, orderGroup, waypoint,
    --                  moveY, nextTrait, shieldSource, releaseRush (Enemies); lastHit,
    --                  lastWeapon (Hit); removeAt (death trigger).
    --   time:          pauseReasons, nativePaused, timeStopUntil, timeStopStarted, stoppedFor (Time).
    --   status:        slows, slowAmount, freezeUntil, freezeImmuneUntil, poison, poisonBy,
    --                  poisonNext, poisonWeapon, poisonUntil, curse, curseUntil,
    --                  reactionReady, displayColor, frostHits (Status; Sets adds frost stacks).
    --   sets:          frostReady (Sets).
    --   hazards:       special, patternCount, rush, rushExpires, supportAt (Hazards; Enemies
    --                  schedules the first support wave and slows rushers via baseSpeed).
    --   weapons:       fireFocus, fireFocusUntil, spearHits (Weapons evolution modes);
    --                  dotMark (Delivery area marks).
    --   supply crate:  bonus, expiresAt, removeAt (Supplies; dropped items keep their own
    --                  records in run.supplies.items).

    local CleanupCall = RunSession.Attempt
    -- Damage, death and pickup events fire inside UnitDamageTarget hit loops, so
    -- RunSession.TriggerAction defers their failures to the session callback.
    local function HeroYaw() return GetUnitFacing(run.hero) * bj_DEGTORAD end


    local Alive = SurvivorUtil.UnitLive
    local function Enemy(u)
        local record = run.units[u]
        return record ~= nil and record.enemy and record.alive and Alive(u)
    end
    local function AttackTarget(u)
        local record = run.units[u]
        return record ~= nil and (record.enemy or record.bonus) and record.alive and Alive(u)
    end
    local function GroundTarget(u)
        return AttackTarget(u) and not IsUnitType(u, UNIT_TYPE_FLYING)
    end
    local function GroundEnemy(u)
        return Enemy(u) and not IsUnitType(u, UNIT_TYPE_FLYING)
    end
    -- Presentation and time-stop class per combat object identifier. Hostile objects are
    -- the enemy side: a time stop freezes them and they never dim. Friendly effects show
    -- alpha, dimmed to warningAlpha while an enemy warning is pending; color applies when
    -- the object has no weapon/element tint. Unlisted identifiers are plain friendly spells.
    local HOSTILE = {hostile = true}
    local ESCAPE = {alpha = 255, warningAlpha = 255, color = {185, 135, 255}}
    -- Solid metal needs more opacity than luminous spell particles at night.
    local BLADE = {alpha = 255, warningAlpha = 150, color = {235, 245, 255}}
    local OPAQUE = {alpha = 255, warningAlpha = 110}
    local SPELL = {alpha = 140, warningAlpha = 70}
    local objectStyles = {
        hsEnemyMissile = HOSTILE, hsEnemyPlague = HOSTILE, hsEnemyRushWarning = HOSTILE,
        hsBossChain = HOSTILE, hsBossImpact = HOSTILE, hsBossSpecial = HOSTILE, hsBossWarning = HOSTILE,
        hsEscapeDeparture = ESCAPE, hsEscapeArrival = ESCAPE, hsChainHit = OPAQUE,
        hsBlade = BLADE, hsSlash = BLADE, hsSlashHit = BLADE,
        hsReturnBlade = {alpha = 140, warningAlpha = 70, color = {190, 165, 225}},
    }
    local function ObjectStyle(object)
        local style = objectStyles[object.identifier]
        if style then return style end
        -- A new enemy-side identifier must be listed above, not silently treated as a spell.
        assert(not object.identifier:find("Enemy") and not object.identifier:find("Boss"),
            "Unlisted hostile combat object " .. object.identifier)
        return SPELL
    end
    -- Query the engine's current spatial index, then keep the original narrow-phase
    -- geometry. The enclosing circle also covers fast/diagonal/zero-length sweeps.
    -- Snapshot before dealing damage: nested death/set effects may enumerate again.
    local function Candidates(ax, ay, bx, by, radius, weapon)
        local started = SurvivorMetrics.Begin()
        local list = table.remove(run.candidatePool) or {}
        local dx, dy = bx - ax, by - ay
        GroupEnumUnitsInRange(run.queryGroup, (ax + bx) * 0.5, (ay + by) * 0.5,
            math.sqrt(dx * dx + dy * dy) * 0.5 + radius + 1, nil)
        for i = 0, BlzGroupGetSize(run.queryGroup) - 1 do
            local unit = BlzGroupUnitAt(run.queryGroup, i)
            if AttackTarget(unit) then list[#list + 1] = unit end
        end
        GroupClear(run.queryGroup)
        SurvivorMetrics.Count(weapon .. ".queries")
        SurvivorMetrics.Count(weapon .. ".fullScanEquivalent", run.enemyCount)
        SurvivorMetrics.Count(weapon .. ".candidates", #list)
        SurvivorMetrics.End("collision.query", started)
        return list
    end
    local function ReleaseCandidates(list)
        for i = #list, 1, -1 do list[i] = nil end
        run.candidatePool[#run.candidatePool + 1] = list
    end
    local function AreaCandidates(x, y, radius, weapon)
        local list = Candidates(x, y, x, y, radius, weapon .. ".area")
        local selected, scanned = {}, 0
        for _, u in ipairs(list) do selected[u] = true end
        for i = #list, 1, -1 do list[i] = nil end
        -- Retain the old table iteration order for set procs and secondary deaths.
        -- Snapshot before damage; nested queries/deaths cannot rewrite this cast.
        for u in pairs(run.units) do
            scanned = scanned + 1
            if selected[u] then list[#list + 1] = u end
        end
        SurvivorMetrics.Count(weapon .. ".area.orderScans", scanned)
        return list
    end
    local Height = SurvivorUtil.TerrainZ
    local ActorStep = SurvivorUtil.ActorStep
    local function WarningStrip(owner, ax, ay, bx, by, width, color, alpha, elevation)
        local x, y, dx, dy = (ax + bx) / 2, (ay + by) / 2, bx - ax, by - ay
        local effect = AddSpecialEffect(SurvivorConfig.warningPlaneModel, x, y)
        owner.markers[#owner.markers + 1] = effect
        BlzSetSpecialEffectYaw(effect, Atan2(dy, dx))
        BlzSetSpecialEffectMatrixScale(effect, math.sqrt(dx * dx + dy * dy) / 100, width / 100, 1)
        BlzSetSpecialEffectZ(effect, Height(x, y) + (elevation or 5))
        BlzSetSpecialEffectColor(effect, color[1], color[2], color[3])
        BlzSetSpecialEffectAlpha(effect, alpha)
        return effect
    end
    local function ImpactPoint(target)
        local x, y = GetUnitX(target), GetUnitY(target)
        local offset = SurvivorConfig.missile.impactHeightByType[GetUnitTypeId(target)]
            or SurvivorConfig.missile.impactHeight
        return x, y, Height(x, y) + GetUnitFlyHeight(target) + offset
    end
    local function FaceMissile(missile, dx, dy, dz)
        local planarDistance = math.sqrt(dx * dx + dy * dy)
        -- Retain facing for a target directly above/below the missile.
        if planarDistance > 0 then missile.yaw = Atan2(dy, dx) end
        if planarDistance > 0 or dz ~= 0 then
            BlzSetSpecialEffectOrientation(missile.visual, missile.yaw, -Atan2(dz, planarDistance), 0)
        end
    end
    local function DestroyObject(self)
        if self.cleaned then return end
        self.cleaned = true
        if self.summon then Summons.Gone(self.weapon) end
        run.objects[self] = nil
        run.hostileObjects[self] = nil
        local errors, visual, lightning, markers = {}, self.visual, self.lightning, self.markers
        self.visual, self.lightning, self.markers = nil, nil, nil
        if visual ~= nil then CleanupCall(errors, "effect", function() DestroyEffect(visual) end) end
        if lightning ~= nil then CleanupCall(errors, "lightning", function() DestroyLightning(lightning) end) end
        if markers then
            for _, effect in ipairs(markers) do CleanupCall(errors, "marker", function() DestroyEffect(effect) end) end
        end
        self.target, self.source, self.hitTimes, self.shot, self.land = nil, nil, nil, nil, nil
        -- Keep coordinates intact until ALICE_Kill completes actor destruction.
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    -- Every combat actor is owned by the run before anything else can fail, so Cleanup
    -- removes it, and started once complete: a hostile actor joins the time stop, then ALICE
    -- schedules it. CreateObject does both around its effect; an actor without its own effect
    -- (markers, lightning or a plain timer) calls OwnActor and StartActor itself.
    local function OwnActor(object)
        object.destroy = object.destroy or DestroyObject
        run.objects[object] = true
        return object
    end
    local function StartActor(object)
        TrackHostile(object)
        ALICE_Create(object)
    end
    local function FriendlyEffectAlpha(object, warning)
        -- A weapon can mark its own effect opaque (e.g. Putress models that keep their colours).
        local style = object.opaque and OPAQUE or ObjectStyle(object)
        return warning and style.warningAlpha or style.alpha
    end
    local function CreateObject(object, model, scale)
        object.visual = object.attachPoint and AddSpecialEffectTarget(model, object.target, object.attachPoint)
            or AddSpecialEffect(model, object.x, object.y)
        assert(object.visual ~= nil, "Could not create combat effect")
        object.destroy = DestroyObject
        OwnActor(object)
        BlzSetSpecialEffectScale(object.visual, scale)
        if not object.attachPoint then BlzSetSpecialEffectZ(object.visual, object.z) end
        local style = ObjectStyle(object)
        object.friendly = not style.hostile
        if object.friendly then
            object.alpha = FriendlyEffectAlpha(object, RunSession.GetElapsed() < run.warningUntil)
            BlzSetSpecialEffectAlpha(object.visual, object.alpha)
        end
        local weapon = object.weapon and SurvivorConfig.weapons[object.weapon]
        local tint = object.tint
        if tint == nil then tint = weapon and (weapon.tint or SurvivorConfig.elements[weapon.element].tint) end
        tint = tint or style.color
        if tint then BlzSetSpecialEffectColor(object.visual, tint[1], tint[2], tint[3]) end
        StartActor(object)
    end
    local ZoneLifetime = ActorStep(function(zone, dt)
        if HostileStopped(zone) then return dt end
        if zone.identifier ~= "hsZone" then
            if zone.lifeSteps == nil then
                -- Count the old subtraction boundary once, including fractional
                -- lifetimes such as 0.22 that previously needed twelve steps.
                local life, steps = zone.life, 0
                while life > 0 do life, steps = life - dt, steps + 1 end
                zone.lifeSteps, zone.scheduledSteps = steps, 1
            end
            -- Only completed pair schedule steps age the effect. ALICE can halt
            -- after advancing its public tick but before evaluating any pairs.
            zone.lifeSteps = zone.lifeSteps - zone.scheduledSteps
            zone.life = math.max(0, zone.lifeSteps * dt)
            if zone.lifeSteps <= 0 then ALICE_Kill(zone); return dt end
            local maximum = math.max(1, math.floor((ALICE_Config.MAX_INTERVAL or zone.life) / dt))
            zone.scheduledSteps = math.min(zone.lifeSteps, maximum)
            return zone.scheduledSteps * dt
        end
        -- The weapon zone (hsZone) ages by subtraction and hands its expiry to the ember set.
        zone.life = zone.life - dt
        if zone.life <= 0 then
            Sets.ExpireEmber(zone)
            ALICE_Kill(zone)
        end
        return dt
    end)
    local function SegmentDistanceSquared(px, py, ax, ay, bx, by)
        local dx, dy = bx - ax, by - ay
        local length = dx * dx + dy * dy
        local t = length > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / length)) or 0
        local x, y = px - ax - t * dx, py - ay - t * dy
        return x * x + y * y
    end
    -- kind: nil for a primary weapon hit, which alone fires set procs and applies the weapon's
    -- status; "secondary" for an extra hit (set procs, evolution splashes, status ticks); "tag"
    -- for an attack-tag set extra, which status-death procs also skip (TagSecondary).
    -- status = the weapon's live status entry; statusOverride replaces it (residues, ticks).
    local HIT_KINDS = {secondary = true, tag = true}
    local function Hit(target, amount, weapon, kind, statusScale, statusOverride)
        assert(kind == nil or HIT_KINDS[kind], "Unknown hit kind")
        -- Supplies take one point per hit, without weapon damage, status or set procs.
        if RunSession.IsRunning() and Alive(run.hero) and AttackTarget(target) and run.units[target].bonus then
            if amount > 0 then UnitDamageTarget(run.hero, target, 1, false, false, ATTACK_TYPE_NORMAL, DAMAGE_TYPE_MAGIC, WEAPON_TYPE_WHOKNOWS) end
            return
        end
        if RunSession.IsRunning() and Alive(run.hero) and Enemy(target) then
            local baseAmount = amount
            local status = statusOverride or run.stats.status and run.stats.status[weapon]
            local curse = Status.CurseStacks(run.units[target])
            if curse > 0 then
                amount = amount * (1 + SurvivorConfig.status.curseAmp * curse + (status and status.cursedBonus or 0)
                    + (status and curse >= SurvivorConfig.status.curseMax and status.maxCurseBonus or 0))
            end
            run.units[target].lastHit, run.units[target].lastWeapon = amount, weapon
            local before = math.max(0, GetWidgetLife(target))
            local isBoss = run.units[target].boss
            local previous, previousTag = run.hitSecondary, run.tagSecondary
            run.hitSecondary = kind ~= nil
            run.tagSecondary = kind == "tag"
            UnitDamageTarget(run.hero, target, amount, false, false, ATTACK_TYPE_NORMAL, DAMAGE_TYPE_MAGIC, WEAPON_TYPE_WHOKNOWS)
            run.hitSecondary, run.tagSecondary = previous, previousTag
            -- The damage/death events may have ended the run or released this unit.
            -- A pending teardown keeps combat owned, so the dealt damage still counts.
            if RunSession.GetState() ~= "RUNNING" or not run.units[target] then return end
            local after = Alive(target) and math.max(0, GetWidgetLife(target)) or 0
            local actual = math.max(0, before - after)
            Ledger.Record(weapon, actual, isBoss)
            if not RunSession.IsRunning() then return end -- No new procs once teardown is pending.
            if kind == nil and actual > 0 then Sets.SetHit(target, amount, weapon, baseAmount) end
            if status and kind == nil then Status.Apply(target, weapon, status, statusScale or 1) end
        end
    end
    function SurvivorCombat.UpdateStatus(dt)
        if not RunSession.IsRunning() or not Alive(run.hero) then return end
        Supplies.UpdateItems(RunSession.GetElapsed())
        Time.Update(RunSession.GetElapsed())
        local started, checked = SurvivorMetrics.Begin(), 0
        SurvivorMetrics.Count("status.calls")
        local now = RunSession.GetElapsed()
        Hero.Update(now)
        checked = Status.Update(now, dt)
        Sets.Update()
        -- Friendly effects switch to their warning alpha (ObjectStyle) while a warning is pending.
        local warning = now < run.warningUntil
        if run.friendlyWarning ~= warning then
            run.friendlyWarning = warning
            for object in pairs(run.objects) do
                if object.friendly and object.visual then
                    local targetAlpha = FriendlyEffectAlpha(object, warning)
                    if object.alpha ~= targetAlpha then
                        object.alpha = targetAlpha
                        BlzSetSpecialEffectAlpha(object.visual, targetAlpha)
                    end
                end
            end
        end
        SurvivorMetrics.Count("status.unitChecks", checked)
        SurvivorMetrics.End("status.update", started)
    end
    function SurvivorCombat.BossDefeated() return run.bossDefeated end
    function SurvivorCombat.BossStatus()
        if not Enemy(run.boss) then return nil end
        local current, maximum = math.max(0, GetWidgetLife(run.boss)), BlzGetUnitMaxHP(run.boss)
        local encounter = SurvivorConfig.encounters[run.stage]
        return {name = encounter.bossName, current = current, max = maximum,
            enraged = encounter.enrage ~= nil and current <= maximum * encounter.enrage.life}
    end
    function SurvivorCombat.UpdateEnemies(elapsed)
        if not RunSession.IsRunning() or not Alive(run.hero) then return end
        Supplies.Update(elapsed)
        Enemies.Update(elapsed)
    end
    function SurvivorCombat.MaintainInventoryPause()
        if not run.frozen or not run.inventoryVitals or not Alive(run.hero) then return end
        -- Leave the hero's inventory abilities enabled. Status.Freeze movement/vitals
        -- separately so native equip/unequip orders still work during the pause.
        run.inventoryVitals.life = math.min(run.inventoryVitals.life, GetWidgetLife(run.hero), BlzGetUnitMaxHP(run.hero))
        run.inventoryVitals.mana = math.min(run.inventoryVitals.mana, GetUnitState(run.hero, UNIT_STATE_MANA), GetUnitState(run.hero, UNIT_STATE_MAX_MANA))
        SetWidgetLife(run.hero, run.inventoryVitals.life)
        SetUnitState(run.hero, UNIT_STATE_MANA, run.inventoryVitals.mana)
        if run.inventoryFrozen then
            if GetUnitX(run.hero) ~= run.inventoryVitals.x then SetUnitX(run.hero, run.inventoryVitals.x) end
            if GetUnitY(run.hero) ~= run.inventoryVitals.y then SetUnitY(run.hero, run.inventoryVitals.y) end
        end
    end
    function SurvivorCombat.SetPaused(enable, reason)
        local interactiveHero = enable and (reason == "INVENTORY" or reason == "STAGE_CLEAR")
        local showRegeneration = interactiveHero or enable and RunSession.IsInventoryOpen and RunSession.IsInventoryOpen() == true
        local suppressRegeneration = enable == true and not showRegeneration
        if run.frozen == enable and run.inventoryFrozen == interactiveHero
            and run.stats.nativeRegenerationPaused == suppressRegeneration then return end
        -- Interactive panels show the real engine rate in ASde. The existing
        -- inventory timer and final close correction keep actual HP frozen.
        -- Choice screens suppress it only when no native stats panel is open.
        run.stats.nativeRegenerationPaused = suppressRegeneration
        -- Every pause reason, including interactive panels that keep regeneration visible.
        run.stats.combatPaused = enable == true
        SurvivorAugments.ApplyHeroRegeneration(run.hero, run.stats)
        if run.inventoryVitals then SurvivorCombat.MaintainInventoryPause() end
        -- ASde display passives are real engine modifiers: clear them before resuming.
        outside.RefreshStatDisplays()
        if run.inventoryFrozen then
            BlzUnitDisableAbility(run.hero, FourCC("Amov"), false, false)
        end
        for u, record in pairs(run.units) do
            if SurvivorUtil.UnitExists(u) then
                SetUnitPause(u, record, "menu", enable and not (interactiveHero and u == run.hero))
                local scale = (enable or UnitTimeStopped(u)) and 0 or 1
                SetUnitTimeScale(u, scale)
                if record.cosmetic then BlzSetSpecialEffectTimeScale(record.cosmetic, scale) end
            end
        end
        if showRegeneration then
            run.inventoryVitals = {life = GetWidgetLife(run.hero), mana = GetUnitState(run.hero, UNIT_STATE_MANA),
                x = GetUnitX(run.hero), y = GetUnitY(run.hero)}
        else run.inventoryVitals = nil end
        if interactiveHero then
            IssueImmediateOrder(run.hero, "stop")
            BlzUnitDisableAbility(run.hero, FourCC("Amov"), true, true)
        end
        run.frozen, run.inventoryFrozen = enable, interactiveHero
        Time.RefreshFilter(enable)
        for object in pairs(run.objects) do
            ObjectTimeScale(object, enable or HostileStopped(object))
        end
    end
    function SurvivorCombat.Counts()
        local count, visuals = 0, 0
        for object in pairs(run.objects) do
            count = count + 1
            if object.visual then visuals = visuals + 1 end
            if object.markers then visuals = visuals + #object.markers end
            if object.lightning then visuals = visuals + 1 end
        end
        for _, record in pairs(run.units) do if record.cosmetic then visuals = visuals + 1 end end
        return run.enemyCount, count, visuals
    end
    -- The extracted modules that keep stage-scoped state each reset their own sub-table.
    local function BeginModuleStages(elapsed)
        for _, entry in ipairs(modules) do
            if entry.module.BeginStage then entry.module.BeginStage(elapsed) end
        end
    end
    function SurvivorCombat.BeginStage(index, elapsed)
        assert(Alive(run.hero) and index >= 1 and index <= SurvivorConfig.stages, "Invalid stage transition")
        SurvivorCombat.ClearBattlefield()
        run.stage, run.stageStarted, run.enemyCount, run.boss, run.bossDefeated, run.warningUntil = index, elapsed, 0, nil, false, 0
        BeginModuleStages(elapsed)
        -- Keep the same hero/XP/inventory and the same damage ledger across stages.
        SetUnitX(run.hero, (run.bounds.minX + run.bounds.maxX) / 2)
        SetUnitY(run.hero, (run.bounds.minY + run.bounds.maxY) / 2)
        SetWidgetLife(run.hero, BlzGetUnitMaxHP(run.hero))
        -- A still-open inventory keeps the pause reason, so refresh its frozen snapshot too.
        if run.inventoryVitals then
            run.inventoryVitals.x, run.inventoryVitals.y, run.inventoryVitals.life = GetUnitX(run.hero), GetUnitY(run.hero), GetWidgetLife(run.hero)
        end
    end
    -- The extracted modules work on the current run table (records, objects, stats).
    local function AttachModules()
        for _, entry in ipairs(modules) do entry.module.Attach(run) end
    end
    function SurvivorCombat.Cleanup()
        local errors = {}
        CleanupCall(errors, "battlefield timer", Battlefield.Cancel)
        run.onKill, run.onDeath, run.onBonus = nil, nil, nil
        if run.stats then run.stats.nativeRegenerationPaused = true end
        if SurvivorUtil.UnitExists(run.hero) then
            CleanupCall(errors, "hero regeneration", function() SurvivorAugments.ApplyHeroRegeneration(run.hero, run.stats) end)
        end
        CleanupCall(errors, "escape", Hero.ClearEscape)
        local oldDamage, oldDeath, oldPickup = run.damageTrigger, run.deathTrigger, run.bonusPickupTrigger
        run.damageTrigger, run.deathTrigger, run.bonusPickupTrigger = nil, nil, nil
        RunSession.DestroyTrigger(errors, "damage trigger", oldDamage)
        RunSession.DestroyTrigger(errors, "death trigger", oldDeath)
        RunSession.DestroyTrigger(errors, "bonus pickup trigger", oldPickup)
        local old = run
        -- Detach the whole run before any actor or unit removal: destroy methods and
        -- late callbacks only ever see the fresh, empty run. Set and status state
        -- restarts with the run clock.
        run = NewRun()
        AttachModules()
        CleanupCall(errors, "time stop filter", function() Time.RefreshFilter(true) end)
        Supplies.ReleaseDetached(old, errors)
        for object in pairs(old.objects) do
            if not CleanupCall(errors, "actor", function() ALICE_Kill(object) end) then
                -- ALICE_Kill clears its actor only after the object's destroy method.
                -- An exception there must not leave a callback registered after reset.
                if type(object.destroy) == "function" then CleanupCall(errors, "actor effects", function() object:destroy() end) end
                if type(ALICE_Destroy) == "function" then CleanupCall(errors, "actor registration", function() ALICE_Destroy(object) end) end
            end
        end
        for u, record in pairs(old.units) do
            if record.cosmetic then
                local cosmetic = record.cosmetic
                record.cosmetic = nil
                CleanupCall(errors, "unit effect", function() DestroyEffect(cosmetic) end)
            end
            CleanupCall(errors, "unit", function() RemoveUnit(u) end)
        end
        local oldGroup = old.queryGroup
        if oldGroup ~= nil then CleanupCall(errors, "query group", function() DestroyGroup(oldGroup) end) end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    -- The run owner's settings and hooks, by name: difficulty (an id, "normal" when absent),
    -- onKill(dead, elite, boss), onDeath() for the hero and onBonus(kind) for a supply pickup.
    -- A hook may be absent; an unknown name stops here instead of being silently ignored.
    local OWNER_KEYS = {difficulty = true, onKill = true, onDeath = true, onBonus = true}
    function SurvivorCombat.Init(unit, buildStats, arena, owner)
        assert(run.hero == nil, "Combat must be cleaned before reinitializing")
        owner = owner or {}
        -- Own the hero before any validation can fail, so Cleanup removes it.
        run.hero, run.stats, run.bounds, run.onKill, run.onDeath = unit, buildStats, arena, owner.onKill, owner.onDeath
        run.units[run.hero] = {enemy = false, alive = true}
        for key in pairs(owner) do assert(OWNER_KEYS[key], "Unknown combat owner setting " .. tostring(key)) end
        run.difficulty = assert(SurvivorConfig.difficulties[owner.difficulty or "normal"], "Invalid combat difficulty")
        AttachModules()
        run.onBonus = owner.onBonus
        BeginModuleStages(RunSession.GetElapsed()) -- The run's first stage.
        run.stats.nativeRegenerationPaused, run.stats.combatPaused = false, false
        SurvivorAugments.ApplyHeroRegeneration(run.hero, run.stats)
        run.queryGroup = CreateGroup()
        run.bonusPickupTrigger = CreateTrigger()
        -- Only the hero collects bonus items, and the hero always belongs to the run owner.
        TriggerRegisterPlayerUnitEvent(run.bonusPickupTrigger, SurvivorUtil.Owner(), EVENT_PLAYER_UNIT_PICKUP_ITEM, nil)
        TriggerAddAction(run.bonusPickupTrigger, RunSession.TriggerAction(function()
            if GetTriggerUnit() ~= run.hero or not Alive(run.hero) then return end
            Supplies.OnPickup(GetManipulatedItem())
        end))
        run.damageTrigger = CreateTrigger()
        TriggerRegisterAnyUnitEventBJ(run.damageTrigger, EVENT_PLAYER_UNIT_DAMAGED)
        TriggerAddAction(run.damageTrigger, RunSession.TriggerAction(function()
            local target, damage = GetTriggerUnit(), GetEventDamage()
            if damage <= 0 then return end
            local record = run.units[target]
            if record and record.bonus then
                -- Supplies take one point per hero hit and nothing from anyone else.
                BlzSetEventDamage(RunSession.IsRunning() and record.alive and Alive(run.hero) and GetEventDamageSource() == run.hero and 1 or 0)
            elseif target == run.hero then
                Hero.OnDamaged(damage)
            elseif record and record.shieldSource and Enemy(record.shieldSource) then
                local shielded = Enemies.ShieldedDamage(target, record, damage)
                if shielded ~= damage then BlzSetEventDamage(shielded) end
            end
        end))
        run.deathTrigger = CreateTrigger()
        TriggerRegisterAnyUnitEventBJ(run.deathTrigger, EVENT_PLAYER_UNIT_DEATH)
        TriggerAddAction(run.deathTrigger, RunSession.TriggerAction(function()
            local dead = GetTriggerUnit()
            local record = run.units[dead]
            if not record or not record.alive then return end
            record.alive = false
            Time.Forget(dead, record)
            if record.enemy then Status.Color(dead, record, false) end
            Status.Forget(dead)
            if record.cosmetic then DestroyEffect(record.cosmetic); record.cosmetic = nil end
            if record.bonus then Supplies.OnBroken(dead, record)
            elseif record.enemy then
                run.enemyCount = run.enemyCount - 1
                record.removeAt = RunSession.GetElapsed() + 2.0
                ALICE_RemoveIdentifier(dead, "hsEnemy")
                if record.boss then run.bossDefeated = true end
                -- A failed death proc must not cancel this kill's reward; report it afterwards.
                local procOk, procError = true, nil
                if RunSession.IsRunning() and not Supplies.Purging() then
                    procOk, procError = pcall(function() Weapons.EnemyDeath(dead, record); Sets.StatusDeath(dead, record) end)
                end
                -- Finish is deferred to Step; never tear down combat during a Hit loop.
                -- Report kills while a teardown is pending too; the owner withholds rewards.
                if RunSession.GetState() == "RUNNING" and run.onKill then run.onKill(dead, record.elite, record.boss) end
                if not procOk then error(procError, 0) end
            elseif run.onDeath then
                -- The run owner defers this too while running (see AnyasLongNight Step).
                run.onDeath()
            end
        end))
    end
    -- Primitives the extracted modules call. Values that change during a run are getters.
    local primitives = {
        Enemy = Enemy, AttackTarget = AttackTarget, GroundTarget = GroundTarget, GroundEnemy = GroundEnemy,
        UnitTimeStopped = UnitTimeStopped, HostileStopped = HostileStopped,
        SetUnitPause = SetUnitPause, UnitTime = Time.UnitTime, JoinTimeStop = Time.JoinTimeStop, ObjectStyle = ObjectStyle,
        Hit = Hit, AreaHit = Delivery.AreaHit, HurtHero = Hero.HurtHero, Residue = Delivery.Residue, StopUnitTime = Time.StopUnitTime,
        Candidates = Candidates, AreaCandidates = AreaCandidates, ReleaseCandidates = ReleaseCandidates,
        ImpactPoint = ImpactPoint, FaceMissile = FaceMissile, ProcVisual = Delivery.ProcVisual, FallPayload = Delivery.FallPayload,
        CreateObject = CreateObject, DestroyObject = DestroyObject, OwnActor = OwnActor, StartActor = StartActor, ZoneLifetime = ZoneLifetime,
        WarningStrip = WarningStrip, SegmentDistanceSquared = SegmentDistanceSquared, MoveEnemy = Enemies.Move, SpawnEnemy = Enemies.Spawn,
        HeroYaw = HeroYaw, MeleeGuard = Sets.MeleeGuard, Outside = outside,
        ReactionScale = Sets.ReactionScale, ReactionKill = Sets.ReactionKill, PoisonCapBonus = Sets.PoisonCapBonus,
        TagSecondary = function() return run.tagSecondary end,
        Stage = function() return run.stage end, Boss = function() return run.boss end,
        BossDefeated = function() return run.bossDefeated end, Bounds = function() return run.bounds end,
        EnemyCount = function() return run.enemyCount end,
        -- Friendly effects dim while any warning is pending.
        ExtendWarning = function(untilTime) run.warningUntil = math.max(run.warningUntil, untilTime) end,
    }
    for _, entry in ipairs(modules) do
        if entry.module.Bind then entry.module.Bind(primitives) end
    end
    -- Attach the initial empty run at load: the first Start cleans up before any Init.
    AttachModules()
    -- Public combat API served by the extracted modules.
    SurvivorCombat.Spawn, SurvivorCombat.SpawnBoss, SurvivorCombat.SpawnCourier = Enemies.Spawn, Enemies.SpawnBoss, Enemies.SpawnCourier
    SurvivorCombat.ReleaseCourier, SurvivorCombat.PurgeNearby = Enemies.Release, Supplies.PurgeNearby
    SurvivorCombat.WardStatus, SurvivorCombat.GrantSearchRecovery = Hero.WardStatus, Hero.GrantSearchRecovery
    SurvivorCombat.StageEscapeUses, SurvivorCombat.DamageHistory, SurvivorCombat.EscapeStatus = Hero.StageEscapeUses, Hero.DamageHistory, Hero.EscapeStatus
    SurvivorCombat.WarnLava, SurvivorCombat.WarnRush = Hazards.WarnLava, Hazards.WarnRush
    SurvivorCombat.StopTime = Time.StopTime
    SurvivorCombat.IsClearing, SurvivorCombat.ClearBattlefieldAsync = Battlefield.IsClearing, Battlefield.ClearAsync
    SurvivorCombat.ClearBattlefield = Battlefield.Clear
    SurvivorCombat.CastWeapon, SurvivorCombat.TickWeapons, SurvivorCombat.CastWeapons = Weapons.CastWeapon, Weapons.TickWeapons, Weapons.CastWeapons
    SurvivorCombat.TrackWeapons, SurvivorCombat.DamageRows, SurvivorCombat.DamageReport = Ledger.Track, Ledger.Rows, Ledger.Report
end
