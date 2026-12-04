-- Weapon engines: the cast guard, cooldown clocks, extra attacks and evolution modes, and
-- the hero-centred engines with their actors (missile, zone, chain, orbit, strike, cone,
-- pierce). The shared actors live in SurvivorCombatDelivery, the summon engine in
-- SurvivorCombatSummons and the target-profile engines (nova, field, meteor, orb,
-- boomerang) in SurvivorCombatProfiles. SurvivorCombat owns the run table, the object
-- registry and the hit pipeline; it binds those primitives once and attaches each run table.
-- Every engine registers cast(id, shot) in this module's casts table; the engine settings
-- in SurvivorConfig.weaponEngines stay data. shot is nil for the weapon's own cast (its
-- live stats), or a multicast extra attack {weapon = snapshot, index}.
SurvivorCombatWeapons = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local ActorStep = SurvivorUtil.ActorStep
    local Status, Sets = SurvivorCombatStatus, SurvivorCombatSets
    local engines = SurvivorConfig.weaponEngines
    local motion = SurvivorConfig.weaponMotion
    local Delivery = SurvivorCombatDelivery
    local MoveMissile, SpreadPoint, Throw = Delivery.MoveMissile, Delivery.SpreadPoint, Delivery.Throw
    local AreaHit, FallPayload = Delivery.AreaHit, Delivery.FallPayload
    local casts = {} -- engine name -> cast(id, shot)
    local Enemy, AttackTarget, GroundTarget, GroundEnemy, HeroYaw
    local Hit, Candidates, AreaCandidates, ReleaseCandidates, ImpactPoint, FaceMissile
    local CreateObject, OwnActor, StartActor, ZoneLifetime, SegmentDistanceSquared
    function SurvivorCombatWeapons.Bind(combat)
        Enemy, AttackTarget, GroundTarget, GroundEnemy = combat.Enemy, combat.AttackTarget, combat.GroundTarget, combat.GroundEnemy
        Hit, Candidates, AreaCandidates, ReleaseCandidates = combat.Hit, combat.Candidates, combat.AreaCandidates, combat.ReleaseCandidates
        ImpactPoint, FaceMissile, HeroYaw = combat.ImpactPoint, combat.FaceMissile, combat.HeroYaw
        CreateObject, OwnActor, StartActor, ZoneLifetime = combat.CreateObject, combat.OwnActor, combat.StartActor, combat.ZoneLifetime
        SegmentDistanceSquared = combat.SegmentDistanceSquared
    end
    -- The run table owned by SurvivorCombat (hero, stats, units, objects, bounds and run.casts).
    -- run.casts: clocks[id] (cooldown time since the last cast, reset each stage) and the
    -- shatter cooldown.
    function SurvivorCombatWeapons.NewState() return {clocks = {}, shatterReady = 0} end
    function SurvivorCombatWeapons.Attach(state) run = state end
    -- A stage restarts every weapon cooldown; the shatter cooldown carries over.
    function SurvivorCombatWeapons.BeginStage() run.casts.clocks = {} end
    local Shatter
    -- The combat object identifier of a weapon's blades or slashes: its own actor, else its engine's.
    local function ActorIdentifier(w, engine)
        return SurvivorConfig.weapons[w.weaponId].actor or engines[engine].actor
    end
    -- The one cast guard of every engine: deliver(id, w, shot) receives the weapon id, its
    -- live stats or the extra attack's snapshot, and the shot.
    local function Cast(deliver)
        return function(id, shot)
            local w = shot and shot.weapon or run.stats.weapons[id]
            if not w or not w.enabled or not RunSession.IsRunning() or not Alive(run.hero) then return end
            deliver(id, w, shot)
        end
    end
    -- Evolution modes: an evolution names one by mode (SurvivorAugments evolutions) and the
    -- weapon's stats carry it with its modeValues. Each mode names the engine that implements
    -- it and the hooks that engine calls; an engine without a hook keeps its plain behaviour.
    --   missile: impactDamage(values, target, damage) scales the hit, afterImpact(values,
    --            target, x, y, z, damage, weapon) follows it.
    --   orbit:   orbitRadius(blade, orbit), steer(blade, dt) replaces the ring's turn and
    --            castAngle(offset) places a new blade.
    --   pierce:  shardHit(shard, enemy) follows a primary shard hit.
    --   any:     enemyDeath(id, w, dead, record) follows an enemy's death (EnemyDeath).
    local modes = {
        focus = {engine = "missile", impactDamage = function(values, target, damage)
            local record, now = run.units[target], RunSession.GetElapsed()
            local stacks = now < (record.fireFocusUntil or 0) and (record.fireFocus or 0) or 0
            record.fireFocus, record.fireFocusUntil = math.min(values.stacks, stacks + 1), now + values.duration
            return damage * (1 + math.min(values.stacks, stacks) * values.damage)
        end},
        burst = {engine = "missile", afterImpact = function(values, target, x, y, z, damage, weapon)
            CreateObject({identifier = "hsFireBurst", x = x, y = y, z = z, life = 0.4,
                isAnonymous = true, selfInteractions = ZoneLifetime}, SurvivorConfig.fireBurstModel, 0.14)
            local victims, radius = {}, values.radius
            local candidates = Candidates(x, y, x, y, radius, weapon .. ".area")
            for _, u in ipairs(candidates) do
                if u ~= target and Enemy(u) and (GetUnitX(u) - x)^2 + (GetUnitY(u) - y)^2 <= radius^2 then victims[#victims + 1] = u end
            end
            ReleaseCandidates(candidates)
            table.sort(victims, function(a, b) return GetHandleId(a) < GetHandleId(b) end)
            for i = 1, math.min(values.targets, #victims) do Hit(victims[i], damage * values.damage, weapon, "secondary") end
        end},
        pulse = {engine = "orbit", orbitRadius = function(blade, orbit)
            local values = blade.modeValues
            return orbit * (1 + values.swell * (1 - math.cos(blade.age * 2 * math.pi / values.period)))
        end},
        guard = {engine = "orbit",
            steer = function(blade, dt)
                local values = blade.modeValues
                local desired = HeroYaw() + math.sin(blade.age * 2 * math.pi / blade.period) * values.sway + blade.offset
                local delta = Atan2(math.sin(desired - blade.angle), math.cos(desired - blade.angle))
                blade.angle = blade.angle + math.max(-dt * values.turnRate, math.min(dt * values.turnRate, delta))
            end,
            castAngle = function(offset) return HeroYaw() + offset end},
        lance = {engine = "pierce", shardHit = function(shard, u)
            local record, lance = run.units[u], shard.modeValues
            record.spearHits = math.min(lance.hits, (record.spearHits or 0) + 1)
            if record.spearHits >= lance.hits and Status.Freeze(u, lance.freeze) then record.spearHits = 0 end
        end},
        shatter = {engine = "pierce", enemyDeath = function(id, w, dead, record) Shatter(id, w, dead, record) end},
    }
    local function ZoneDamage(zone, enemy)
        local interval = zone.pulse
        if not RunSession.IsRunning() or zone.cleaned or zone.life <= 0 then return interval end
        if GroundTarget(enemy) then
            local dx, dy = GetUnitX(enemy) - zone.x, GetUnitY(enemy) - zone.y
            if dx * dx + dy * dy <= zone.radius * zone.radius then
                Hit(enemy, Sets.Modify("zone", zone, enemy, zone.damage), zone.weapon, nil, zone.statusScale)
            end
        end
        return interval
    end
    local function FireMissile(id, w, shot)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local primary = ALICE_GetClosestObject(x, y, "hsEnemy", w.range,
            function(u) return AttackTarget(u) and SurvivorStage.LineClear(x, y, GetUnitX(u), GetUnitY(u)) end)
        if primary == nil then return end
        local selected, yaw = {}, HeroYaw()
        local z = Height(x, y) + GetUnitFlyHeight(run.hero) + SurvivorConfig.missile.launchHeight
        local extra = shot and shot.index ~= nil
        for index = 1, w.count do
            -- Prefer different enemies; concentrate extra shots if fewer are nearby.
            local target = index == 1 and primary or ALICE_GetClosestObject(x, y, "hsEnemy", w.range,
                function(u) return AttackTarget(u) and not selected[u] and SurvivorStage.LineClear(x, y, GetUnitX(u), GetUnitY(u)) end) or primary
            selected[target] = true
            local offset = (index - (w.count + 1) / 2) * motion.missileSpread
            local missile = {identifier = "hsMissile", weapon = w.weaponId, statusScale = w.statusScale,
                x = x - math.sin(yaw) * offset, y = y + math.cos(yaw) * offset, z = z, yaw = yaw,
                owner = SurvivorUtil.Owner(), target = target, life = w.lifetime, damage = w.damage, tagExtra = extra,
                speed = w.speed, hitRadius = w.hitRadius, remaining = w.range, mode = w.mode, modeValues = w.modeValues,
                hook = modes[w.mode], selfInteractions = MoveMissile, isAnonymous = true}
            CreateObject(missile, w.model or SurvivorConfig.missileModel, w.scale)
            local tx, ty, tz = ImpactPoint(target)
            FaceMissile(missile, tx - missile.x, ty - missile.y, tz - missile.z)
        end
    end
    local function CreateZone(id, w, shot)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        x, y = SpreadPoint(x, y, w.radius * 0.8, shot)
        CreateObject({identifier = "hsZone", weapon = w.weaponId, statusScale = w.statusScale, x = x, y = y, z = Height(x, y),
            owner = SurvivorUtil.Owner(), radius = w.radius, isStationary = true,
            life = w.duration, damage = w.damage, pulse = w.pulse, tagExtra = shot and shot.index ~= nil,
            selfInteractions = ZoneLifetime, interactions = {hsEnemy = ZoneDamage}},
            w.model or SurvivorConfig.zoneModel, w.radius / 230)
    end
    local function CastChainLightning(id, w, shot)
        -- A primary chain reports its last living target to the sets (Sets.RelayEnd).
        local relayHits = not (shot and shot.index) and {} or nil
        local x, y, z = ImpactPoint(run.hero)
        local visited, damage, range = {}, w.damage, w.range
        local weapon = w.weaponId
        for jump = 1, w.targets do
            local target = ALICE_GetClosestObject(x, y, "hsEnemy", range,
                function(u) return AttackTarget(u) and not visited[u] end)
            if target == nil then break end
            visited[target] = true
            local tx, ty, tz = ImpactPoint(target)
            local bolt = {identifier = "hsLightning", x = x, y = y, z = z,
                life = 0.22, isStationary = true, isAnonymous = true,
                selfInteractions = ZoneLifetime}
            bolt.lightning = AddLightningEx(w.lightning or (jump == 1 and "CLPB" or "CLSB"), true, x, y, z, tx, ty, tz)
            OwnActor(bolt)
            StartActor(bolt)
            -- Unattached: an attached effect inherits each unit's model and SetUnitScale size.
            CreateObject({identifier = "hsChainHit", weapon = weapon, x = tx, y = ty, z = tz,
                life = SurvivorConfig.chainHitDuration,
                isStationary = true, isAnonymous = true, selfInteractions = ZoneLifetime},
                w.model or SurvivorConfig.chainHitModel, SurvivorConfig.chainHitScale)
            Hit(target, damage, weapon, nil, w.statusScale)
            if relayHits and Enemy(target) then relayHits[#relayHits + 1] = {unit = target, damage = damage} end
            x, y, z, range = tx, ty, tz, w.jumpRange
            damage = damage * SurvivorConfig.chainFalloff
        end
        for i = #(relayHits or {}), 1, -1 do
            local last = relayHits[i]
            if Enemy(last.unit) then Sets.RelayEnd(weapon, last.unit, last.damage); break end
        end
    end
    local MoveBlade = ActorStep(function(blade, dt)
        blade.life = blade.life - dt
        if blade.life <= 0 or not Alive(run.hero) then ALICE_Kill(blade); return dt end
        local oldX, oldY = blade.x, blade.y
        blade.age = blade.age + dt
        local orbit, hook = blade.orbit, modes[blade.mode]
        if hook and hook.orbitRadius then orbit = hook.orbitRadius(blade, orbit) end
        if hook and hook.steer then hook.steer(blade, dt)
        else blade.angle = (blade.angle + dt * 2 * math.pi / blade.period) % (2 * math.pi) end
        blade.x, blade.y = GetUnitX(run.hero) + math.cos(blade.angle) * orbit, GetUnitY(run.hero) + math.sin(blade.angle) * orbit
        blade.z = Height(blade.x, blade.y) + motion.bladeHeight
        BlzSetSpecialEffectPosition(blade.visual, blade.x, blade.y, blade.z)
        BlzSetSpecialEffectYaw(blade.visual, blade.angle + math.pi / 2)
        local now = RunSession.GetElapsed()
        for u, expiry in pairs(blade.hitTimes) do if expiry <= now or not AttackTarget(u) then blade.hitTimes[u] = nil end end
        local candidates = Candidates(oldX, oldY, blade.x, blade.y, blade.hitRadius, blade.weapon)
        for _, u in ipairs(candidates) do
            if blade.cleaned or not RunSession.IsRunning() then break end
            if GroundTarget(u) and not blade.hitTimes[u]
                and SegmentDistanceSquared(GetUnitX(u), GetUnitY(u), oldX, oldY, blade.x, blade.y) <= blade.hitRadius ^ 2 then
                blade.hitTimes[u] = now + blade.hitInterval
                Hit(u, blade.damage, blade.weapon)
            end
        end
        ReleaseCandidates(candidates)
        return dt
    end)
    local function CastBlades(id, w, shot)
        -- One activation is one evenly spaced ring, including multicast blades.
        -- Older rings keep their own lifetime, damage and per-enemy hit history.
        local count, phase = w.count + run.stats.multiCount, RunSession.GetElapsed()
        local centerX, centerY = GetUnitX(run.hero), GetUnitY(run.hero)
        local identifier = ActorIdentifier(w, "orbit")
        local hook = modes[w.mode]
        for i = 1, count do
            local angle = 2 * math.pi * (i - 1) / count + phase
            local offset = (i - (count + 1) / 2) / math.max(1, count - 1) * 0.8
            if hook and hook.castAngle then angle = hook.castAngle(offset) end
            local x, y = centerX + math.cos(angle) * w.radius, centerY + math.sin(angle) * w.radius
            local damage = w.damage * (i > w.count and run.stats.multiDamage or 1)
            CreateObject({identifier = identifier, weapon = w.weaponId, x = x, y = y, z = Height(x, y) + motion.bladeHeight,
                angle = angle, orbit = w.radius, period = w.period, damage = damage,
                age = 0, offset = offset, mode = w.mode, modeValues = w.modeValues,
                life = w.duration, hitRadius = w.hitRadius, hitInterval = w.hitInterval,
                hitTimes = {}, isAnonymous = true, selfInteractions = MoveBlade}, w.model or SurvivorConfig.bladeModel, w.scale)
        end
    end
    local StrikeMonsoon = ActorStep(function(strike, dt)
        strike.life = strike.life - dt
        if strike.life > 0 then return dt end
        local x, y, z, radius, damage = strike.x, strike.y, strike.z, strike.radius, strike.damage
        ALICE_Kill(strike)
        if not Alive(run.hero) then return dt end
        CreateObject({identifier = "hsMonsoonEffect", weapon = strike.weapon, x = x, y = y, z = z, life = 0.9,
            isAnonymous = true, selfInteractions = ZoneLifetime}, strike.model or SurvivorConfig.monsoonModel, radius / 150)
        -- A column of lightning hits ground and flying enemies at the locked point.
        local started, checked = SurvivorMetrics.Begin(), 0
        SurvivorMetrics.Count("monsoon.area.calls")
        local candidates = AreaCandidates(x, y, radius, strike.weapon)
        for _, u in ipairs(candidates) do
            if not RunSession.IsRunning() or not Alive(run.hero) then break end
            if AttackTarget(u) then
                checked = checked + 1
                local dx, dy = GetUnitX(u) - x, GetUnitY(u) - y
                if dx * dx + dy * dy <= radius * radius then Hit(u, damage, strike.weapon, nil, strike.statusScale) end
            end
        end
        ReleaseCandidates(candidates)
        SurvivorMetrics.Count("monsoon.area.distanceChecks", checked)
        SurvivorMetrics.End("monsoon.area", started)
        return dt
    end)
    local function CastMonsoon(id, w, shot)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local primary = ALICE_GetClosestObject(x, y, "hsEnemy", w.range, AttackTarget)
        if not primary then return end
        local selected = {}
        for i = 1, w.count do
            local target = ALICE_GetClosestObject(x, y, "hsEnemy", w.range,
                function(u) return AttackTarget(u) and not selected[u] end) or primary
            selected[target] = true
            local tx, ty, tz = ImpactPoint(target)
            tx, ty = SpreadPoint(tx, ty, w.radius * 0.7, shot)
            if i == 1 and not (shot and shot.index) and Enemy(target) then
                Sets.RecordFallingCast(w.weaponId, tx, ty, tz, w.damage, w.radius,
                    w.throwModel or SurvivorConfig.meteorModel, (w.throwScale or 1) * 0.6)
            end
            local life = w.delay + (i - 1) * w.spacing
            if w.falling then
                local id, damage, radius, scale = w.weaponId, w.damage, w.radius, w.statusScale
                FallPayload(id, tx, ty, tz, 0.55 + (i - 1) * w.spacing,
                    w.throwModel, w.throwScale or 1, function()
                        CreateObject({identifier = "hsVialImpact", weapon = id, x = tx, y = ty, z = tz, life = 0.45,
                            isAnonymous = true, selfInteractions = ZoneLifetime}, w.model, radius / 150)
                        AreaHit({x = tx, y = ty, z = tz, radius = radius, slow = 0, weapon = id, statusScale = scale}, damage)
                    end)
            else
                if w.thrown then
                    -- A vial lands exactly when its strike resolves; the strike owns the damage.
                    local hx, hy, hz = ImpactPoint(run.hero)
                    life = Throw(hx, hy, hz, tx, ty, tz, w.throwSpeed, (i - 1) * w.spacing, nil, w.throwScale, w.throwModel, w.weaponId)
                end
                local strike = {identifier = "hsMonsoon", weapon = w.weaponId, model = w.model,
                    statusScale = w.statusScale, x = tx, y = ty, z = tz,
                    life = life, radius = w.radius, damage = w.damage,
                    isAnonymous = true, isStationary = true, selfInteractions = StrikeMonsoon}
                StartActor(OwnActor(strike))
            end
        end
    end
    local SweepSlash = ActorStep(function(slash, dt)
        slash.life = slash.life - dt
        if slash.life <= 0 then ALICE_Kill(slash); return dt end
        slash.sweepElapsed = slash.sweepElapsed + dt
        local angle = slash.facing - slash.arc / 2 + slash.arc * math.min(1, slash.sweepElapsed / slash.sweepTime)
        slash.x, slash.y = slash.originX + math.cos(angle) * slash.radius, slash.originY + math.sin(angle) * slash.radius
        BlzSetSpecialEffectPosition(slash.visual, slash.x, slash.y, slash.z)
        BlzSetSpecialEffectYaw(slash.visual, angle + math.pi / 2)
        return dt
    end)
    local function HitSlash(area)
        local cosine = math.cos(area.arc / 2)
        local candidates = Candidates(area.x, area.y, area.x, area.y, area.radius, area.weapon)
        for _, u in ipairs(candidates) do
            if area.cleaned or not RunSession.IsRunning() or not Alive(run.hero) then break end
            if GroundTarget(u) and not area.hitTimes[u] then
                local dx, dy = GetUnitX(u) - area.x, GetUnitY(u) - area.y
                local distance = math.sqrt(dx * dx + dy * dy)
                if distance <= area.radius and (distance < 1
                    or (dx * math.cos(area.facing) + dy * math.sin(area.facing)) / distance >= cosine) then
                    area.hitTimes[u] = true
                    local tx, ty, tz = ImpactPoint(u)
                    CreateObject({identifier = "hsSlashHit", x = tx, y = ty, z = tz, life = 0.4,
                        isAnonymous = true, selfInteractions = ZoneLifetime}, area.hitModel or SurvivorConfig.slashModel, area.scale)
                    Hit(u, area.damage, area.weapon, nil, area.statusScale)
                end
            end
        end
        ReleaseCandidates(candidates)
    end
    local LingerSlash = ActorStep(function(area, dt)
        if not Alive(run.hero) then ALICE_Kill(area); return dt end
        area.life = area.life - dt
        if area.life <= 0 then ALICE_Kill(area); return dt end
        HitSlash(area)
        return dt
    end)
    local function CastFrontSlash(id, w, shot)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local facing, arc = HeroYaw(), w.angle * bj_DEGTORAD
        local radius = w.range
        local target = ALICE_GetClosestObject(x, y, "hsEnemy", radius, GroundEnemy)
        if target then
            local dx, dy = GetUnitX(target) - x, GetUnitY(target) - y
            if dx * dx + dy * dy >= 1 then facing = math.atan(dy, dx) end
        end
        local sweepRadius, startAngle = radius * 0.7, facing - arc / 2
        CreateObject({identifier = ActorIdentifier(w, "cone"), weapon = w.weaponId, originX = x, originY = y,
            x = x + math.cos(startAngle) * sweepRadius, y = y + math.sin(startAngle) * sweepRadius,
            z = Height(x, y) + motion.bladeHeight, facing = facing, arc = arc, radius = sweepRadius,
            life = math.max(w.sweepTime, w.duration), sweepTime = w.sweepTime, sweepElapsed = 0,
            isAnonymous = true, selfInteractions = SweepSlash}, w.model or SurvivorConfig.bladeModel, 1.3 * w.scale)
        -- Snapshot origin/facing/damage for the whole cast. A lingering cone hits each enemy once.
        local area = {identifier = "hsSlashArea", weapon = w.weaponId, statusScale = w.statusScale,
            hitModel = w.hitModel, x = x, y = y, z = Height(x, y),
            facing = facing, arc = arc, radius = radius, damage = w.damage, scale = w.scale,
            life = w.duration, hitTimes = {}, isAnonymous = true, isStationary = true,
            selfInteractions = LingerSlash}
        if area.life > 0 then StartActor(OwnActor(area)) end
        HitSlash(area)
    end
    local MoveFrost = ActorStep(function(shard, dt)
        if not Alive(run.hero) or shard.life <= 0 or shard.remaining <= 0 then ALICE_Kill(shard); return dt end
        local step = math.min(shard.speed * math.min(dt, shard.life), shard.remaining)
        local dx, dy, dz = shard.dx * step, shard.dy * step, shard.dz * step
        if not SurvivorStage.LineClear(shard.x, shard.y, shard.x + dx, shard.y + dy) then ALICE_Kill(shard); return dt end
        local length, hits = dx * dx + dy * dy + dz * dz, {}
        local candidates = Candidates(shard.x, shard.y, shard.x + dx, shard.y + dy, shard.hitRadius, shard.weapon)
        for _, u in ipairs(candidates) do
            if AttackTarget(u) and not shard.hitTimes[u] then
                local tx, ty, tz = ImpactPoint(u)
                local t = length > 0 and math.max(0, math.min(1,
                    ((tx - shard.x) * dx + (ty - shard.y) * dy + (tz - shard.z) * dz) / length)) or 0
                local rx, ry, rz = tx - shard.x - t * dx, ty - shard.y - t * dy, tz - shard.z - t * dz
                if rx * rx + ry * ry + rz * rz <= shard.hitRadius * shard.hitRadius then hits[#hits + 1] = {unit = u, t = t} end
            end
        end
        ReleaseCandidates(candidates)
        -- Consume limited pierces from nearest to farthest, not Lua table iteration order.
        table.sort(hits, function(a, b) return a.t < b.t or a.t == b.t and GetHandleId(a.unit) < GetHandleId(b.unit) end)
        for _, hit in ipairs(hits) do
            local u = hit.unit
            if AttackTarget(u) then
                shard.hitTimes[u] = true
                Hit(u, Sets.Modify("pierce", shard, u, shard.damage), shard.weapon, shard.secondary and "secondary" or nil, shard.statusScale)
                if shard.cleaned or not RunSession.IsRunning() then return dt end
                if shard.slow > 0 then Status.Slow(u, shard.slow, shard.slowDuration, shard.weapon) end
                local hook = modes[shard.mode]
                if hook and hook.shardHit and Enemy(u) and not shard.secondary then hook.shardHit(shard, u) end
                shard.pierces = shard.pierces - 1
                if shard.pierces <= 0 then ALICE_Kill(shard); return dt end
            end
        end
        shard.x, shard.y, shard.z = shard.x + dx, shard.y + dy, shard.z + dz
        shard.remaining, shard.life = shard.remaining - step, shard.life - dt
        BlzSetSpecialEffectPosition(shard.visual, shard.x, shard.y, shard.z)
        return dt
    end)
    local function FireFrostShard(id, w, shot)
        local x, y, z = ImpactPoint(run.hero)
        local target = ALICE_GetClosestObject(x, y, "hsEnemy", w.range,
            function(u) return AttackTarget(u) and SurvivorStage.LineClear(x, y, GetUnitX(u), GetUnitY(u)) end)
        if not target then return end
        local tx, ty, tz = ImpactPoint(target)
        local dx, dy, dz = tx - x, ty - y, tz - z
        local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
        if distance < 1 then local yaw = HeroYaw(); dx, dy, dz, distance = math.cos(yaw), math.sin(yaw), 0, 1 end
        dx, dy, dz = dx / distance, dy / distance, dz / distance
        local count = w.count or 1
        for k = 1, count do
            -- Extra shards fan out horizontally around the aimed direction.
            local turn = (k - (count + 1) / 2) * motion.shardFan
            local cos, sin = math.cos(turn), math.sin(turn)
            local sx, sy = dx * cos - dy * sin, dx * sin + dy * cos
            local shard = {identifier = "hsFrostShard", weapon = w.weaponId, statusScale = w.statusScale, x = x, y = y, z = z, yaw = 0,
                dx = sx, dy = sy, dz = dz, speed = w.speed,
                life = w.lifetime, remaining = w.range, hitRadius = w.hitRadius,
                damage = w.damage, pierces = w.pierce, hitTimes = {}, tagExtra = shot and shot.index ~= nil,
                slow = w.slow, slowDuration = w.slowDuration, mode = w.mode, modeValues = w.modeValues,
                isAnonymous = true, selfInteractions = MoveFrost}
            CreateObject(shard, w.model or SurvivorConfig.frostModel, w.scale)
            FaceMissile(shard, sx, sy, dz)
        end
    end
    -- A slowed enemy's death bursts into shards from the weapon id evolved into "shatter"
    -- (frost: its stats; modeValues give range, count, damage and shard shape); the shards
    -- are its damage. One shared cooldown bounds every shatter weapon.
    Shatter = function(id, frost, dead, record)
        if run.hitSecondary then return end
        local now = RunSession.GetElapsed()
        if now < run.casts.shatterReady then return end
        local slowed = false
        for _, slow in pairs(record.slows or {}) do if slow.expires > now then slowed = true end end
        if not slowed then return end
        local mode = frost.modeValues
        local range, count = mode.range, mode.targets
        run.casts.shatterReady = now + mode.cooldown -- Bound dense-wave secondary effects; secondary kills never repeat it.
        local x, y, z = ImpactPoint(dead)
        local candidates, nearest = Candidates(x, y, x, y, range, "shatter.area"), {}
        for _, u in ipairs(candidates) do
            local tx, ty = GetUnitX(u), GetUnitY(u)
            local distance = (tx - x)^2 + (ty - y)^2
            if Enemy(u) and distance <= range^2 and SurvivorStage.LineClear(x, y, tx, ty) then
                local handle, position = GetHandleId(u), 1
                while nearest[position] and (nearest[position].distance < distance
                    or nearest[position].distance == distance and nearest[position].handle < handle) do position = position + 1 end
                if position <= count then
                    table.insert(nearest, position, {unit = u, x = tx, y = ty, distance = distance, handle = handle})
                    nearest[count + 1] = nil
                end
            end
        end
        ReleaseCandidates(candidates)
        for _, target in ipairs(nearest) do
            -- ImpactPoint's height from the coordinates read during selection: no second native read.
            local offset = SurvivorConfig.missile.impactHeightByType[GetUnitTypeId(target.unit)] or SurvivorConfig.missile.impactHeight
            local tx, ty, tz = target.x, target.y, Height(target.x, target.y) + GetUnitFlyHeight(target.unit) + offset
            local dx, dy, dz = tx - x, ty - y, tz - z
            local length = math.max(1, math.sqrt(dx^2 + dy^2 + dz^2))
            local shard = {identifier = "hsFrostShard", weapon = id, x = x, y = y, z = z, yaw = 0,
                dx = dx/length, dy = dy/length, dz = dz/length, speed = frost.speed, life = mode.life, remaining = range,
                hitRadius = mode.hitRadius, damage = frost.damage * mode.damage, pierces = 1, hitTimes = {}, secondary = true,
                slow = frost.slow, slowDuration = mode.slowDuration, isAnonymous = true, selfInteractions = MoveFrost}
            CreateObject(shard, SurvivorConfig.frostModel, mode.scale)
            FaceMissile(shard, dx, dy, dz)
        end
    end
    casts.missile = Cast(FireMissile)
    casts.zone = Cast(CreateZone)
    casts.chain = Cast(CastChainLightning)
    casts.orbit = Cast(CastBlades)
    casts.strike = Cast(CastMonsoon)
    casts.cone = Cast(CastFrontSlash)
    casts.pierce = Cast(FireFrostShard)
    -- Profile engines (SurvivorCombatProfiles) and summons deliver from the hero's impact point.
    local function ProfileCast(deliver)
        return Cast(function(id, w, shot) deliver(id, w, shot, ImpactPoint(run.hero)) end)
    end
    for name, deliver in pairs(SurvivorCombatProfiles.delivers) do casts[name] = ProfileCast(deliver) end
    casts.summon = ProfileCast(SurvivorCombatSummons.Cast)
    for name in pairs(engines) do assert(casts[name], "Weapon engine needs a cast " .. name) end
    local function EngineOf(id)
        local weapon = SurvivorConfig.weapons[id]
        return weapon and engines[weapon.engine]
    end
    -- shot is nil for the weapon's own cast, or an extra attack's {weapon = snapshot, index}.
    local function DispatchWeapon(id, shot)
        casts[SurvivorConfig.weapons[id].engine](id, shot)
    end
    local ExtraAttack = ActorStep(function(pending, dt)
        pending.life = pending.life - dt
        if pending.life > 0 then return dt end
        local id, shot = pending.weapon, pending.shot
        ALICE_Kill(pending)
        if Alive(run.hero) then DispatchWeapon(id, shot) end -- Raw cast: never schedules more extra attacks.
        return dt
    end)
    function SurvivorCombatWeapons.CastWeapon(id)
        if not RunSession.IsRunning() or not Alive(run.hero) then return end
        local engine, w = EngineOf(id), run.stats.weapons[id]
        if not engine or not w or not w.enabled then return end
        DispatchWeapon(id)
        -- A volley spawns base and extra blades together; no delayed single-blade casts.
        if engine.volley or not RunSession.IsRunning() or not run.stats or run.stats.multiCount == 0 then return end
        -- Extra attacks fire from a snapshot: individual projectiles/strikes (single = 1),
        -- never copies of an entire volley, applying half the status stacks (at least one).
        local snapshot = {}
        for key, value in pairs(run.stats.weapons[id]) do snapshot[key] = value end
        snapshot.damage = snapshot.damage * run.stats.multiDamage
        if engine.single then snapshot[engine.single] = 1 end
        snapshot.statusScale = motion.extraStatus
        for i = 1, run.stats.multiCount do
            local pending = {identifier = "hsExtraAttack", x = GetUnitX(run.hero), y = GetUnitY(run.hero), z = 0,
                weapon = id, shot = {weapon = snapshot, index = i}, life = i * motion.extraDelay,
                isAnonymous = true, selfInteractions = ExtraAttack}
            StartActor(OwnActor(pending))
        end
    end
    -- Advance every weapon's cooldown clock by one lifecycle tick and return the weapons
    -- now due, in cast order, split by engine phase: early (fired before status upkeep)
    -- and late (fired after the tick's spawns). An unowned weapon has no cooldown
    -- accumulation and cannot fire; a carry engine keeps its overshoot.
    function SurvivorCombatWeapons.TickWeapons(dt)
        local early, late = {}, {}
        for _, id in ipairs(SurvivorConfig.weaponOrder) do
            local engine, weapon = EngineOf(id), run.stats.weapons[id]
            local enabled = weapon and weapon.enabled
            local clock = enabled and (run.casts.clocks[id] or 0) + dt or 0
            local interval = enabled and weapon.interval
            if enabled and clock >= interval then
                clock = engine.carry and clock - interval or 0
                local due = engine.phase == "early" and early or late
                due[#due + 1] = id
            end
            run.casts.clocks[id] = clock
        end
        return early, late
    end
    function SurvivorCombatWeapons.CastWeapons(ids)
        for _, id in ipairs(ids) do SurvivorCombatWeapons.CastWeapon(id) end
    end
    -- Every evolution mode must be implemented by its weapon's engine (modes above);
    -- a mode outside that table, or on another engine, would silently do nothing.
    for _, weapon in ipairs(SurvivorConfig.weaponOrder) do
        for _, id in ipairs(SurvivorAugments.Evolutions(weapon)) do
            local mode = SurvivorAugments.Get(id).mode
            assert(mode == nil or modes[mode] and modes[mode].engine == SurvivorConfig.weapons[weapon].engine,
                "Evolution mode has no combat behaviour on its engine " .. id)
        end
    end
    -- Raw engine cast by weapon id (shot as above); never schedules extra attacks.
    SurvivorCombatWeapons.Cast = DispatchWeapon
    -- An enemy died: every weapon whose evolution mode answers enemyDeath, in cast order.
    function SurvivorCombatWeapons.EnemyDeath(dead, record)
        for _, weapon in ipairs(SurvivorConfig.weaponOrder) do
            local w = run.stats.weapons[weapon]
            local hook = w and modes[w.mode]
            if hook and hook.enemyDeath then hook.enemyDeath(weapon, w, dead, record) end
        end
    end
end
