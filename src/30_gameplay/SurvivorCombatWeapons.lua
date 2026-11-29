-- Weapon engines: each firing engine's cast, its actors (missiles, zones, blades, strikes,
-- throws, summons, orbs, shards) and the shared delivery helpers (area hits, residues,
-- falling payloads, proc visuals). SurvivorCombat owns the run table, the object registry
-- and the hit pipeline; it binds those primitives once and attaches each run table.
-- Every engine registers cast(id, shot) in this module's casts table; the engine settings
-- in SurvivorConfig.weaponEngines stay data. shot is nil for the weapon's own cast (its
-- live stats), or a multicast extra attack {weapon = snapshot, index}.
SurvivorCombatWeapons = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local Status, Sets = SurvivorCombatStatus, SurvivorCombatSets
    local engines = SurvivorConfig.weaponEngines
    local casts = {} -- engine name -> cast(id, shot)
    local Enemy, AttackTarget, GroundTarget, GroundEnemy, HeroYaw
    local Hit, Candidates, AreaCandidates, ReleaseCandidates, ImpactPoint, FaceMissile
    local CreateObject, DestroyObject, ZoneLifetime, SegmentDistanceSquared
    function SurvivorCombatWeapons.Bind(combat)
        Enemy, AttackTarget, GroundTarget, GroundEnemy = combat.Enemy, combat.AttackTarget, combat.GroundTarget, combat.GroundEnemy
        Hit, Candidates, AreaCandidates, ReleaseCandidates = combat.Hit, combat.Candidates, combat.AreaCandidates, combat.ReleaseCandidates
        ImpactPoint, FaceMissile, HeroYaw = combat.ImpactPoint, combat.FaceMissile, combat.HeroYaw
        CreateObject, DestroyObject, ZoneLifetime = combat.CreateObject, combat.DestroyObject, combat.ZoneLifetime
        SegmentDistanceSquared = combat.SegmentDistanceSquared
    end
    -- The run table owned by SurvivorCombat (hero, stats, units, objects, bounds,
    -- summonCounts, weaponClocks, shatterReady).
    function SurvivorCombatWeapons.Attach(state) run = state end
    local Throw, AreaHit, Residue, FallPayload, Shatter
    -- The hit kind of an area object: setProc "tag" marks an attack-tag set extra, any
    -- other setProc or secondary an extra hit, otherwise the weapon's primary hit.
    local function HitKind(object)
        if object.setProc == "tag" then return "tag" end
        return (object.setProc or object.secondary) and "secondary" or nil
    end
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
    --   pierce:  shardHit(shard, enemy) follows a primary shard hit; shatter is found by
    --            Shatter below on a slowed enemy's death.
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
        shatter = {engine = "pierce"},
    }
    local function MoveMissile(missile)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or missile.cleaned then return dt end
        if missile.life <= 0 or missile.remaining <= 0 or not AttackTarget(missile.target) then
            ALICE_Kill(missile)
            return dt
        end
        -- Re-read terrain and fly height so climbing/flying targets remain tracked.
        local tx, ty, tz = ImpactPoint(missile.target)
        local dx, dy, dz = tx - missile.x, ty - missile.y, tz - missile.z
        local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
        local step = math.min(missile.speed * math.min(dt, missile.life), missile.remaining)
        missile.flightAge = (missile.flightAge or 0) + math.min(dt, missile.life)
        missile.life = missile.life - dt
        local hitRadius = missile.hitRadius
        FaceMissile(missile, dx, dy, dz)
        -- Move at constant 3D speed, stopping at the target's hit sphere.
        -- Check zero distance before normalization, including vertical-only shots.
        if distance > 0 then
            local fraction = math.min(step, math.max(0, distance - hitRadius)) / distance
            if not SurvivorStage.LineClear(missile.x, missile.y, missile.x + dx * fraction, missile.y + dy * fraction) then ALICE_Kill(missile); return dt end
            missile.remaining = missile.remaining - distance * fraction
            missile.x = missile.x + dx * fraction
            missile.y = missile.y + dy * fraction
            missile.z = missile.z + dz * fraction
        end
        BlzSetSpecialEffectPosition(missile.visual, missile.x, missile.y, missile.z)
        -- The swept step reaches the sphere: no XY-only hits on overhead targets.
        if distance <= step + hitRadius then
            local target, damage, hook = missile.target, Sets.Modify("homing", missile, nil, missile.damage), modes[missile.mode]
            local values, weapon = missile.modeValues, missile.weapon
            local x, y, z = ImpactPoint(target)
            ALICE_Kill(missile)
            if hook and hook.impactDamage then damage = hook.impactDamage(values, target, damage) end
            Hit(target, damage, weapon, nil, missile.statusScale)
            if hook and hook.afterImpact and RunSession.IsRunning() then hook.afterImpact(values, target, x, y, z, damage, weapon) end
            return dt
        end
        return dt
    end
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
        local z = Height(x, y) + GetUnitFlyHeight(run.hero) + SurvivorConfig.missileLaunchHeight
        local extra = shot and shot.index ~= nil
        for index = 1, w.count do
            -- Prefer different enemies; concentrate extra shots if fewer are nearby.
            local target = index == 1 and primary or ALICE_GetClosestObject(x, y, "hsEnemy", w.range,
                function(u) return AttackTarget(u) and not selected[u] and SurvivorStage.LineClear(x, y, GetUnitX(u), GetUnitY(u)) end) or primary
            selected[target] = true
            local offset = (index - (w.count + 1) / 2) * 18
            local missile = {identifier = "hsMissile", weapon = w.weaponId, statusScale = w.statusScale,
                x = x - math.sin(yaw) * offset, y = y + math.cos(yaw) * offset, z = z, yaw = yaw,
                owner = SurvivorUtil.Owner(), target = target, life = w.lifetime, damage = w.damage, tagExtra = extra,
                speed = w.speed, hitRadius = w.hitRadius, remaining = w.range, mode = w.mode, modeValues = w.modeValues,
                selfInteractions = MoveMissile, isAnonymous = true}
            CreateObject(missile, w.model or SurvivorConfig.missileModel, w.scale)
            local tx, ty, tz = ImpactPoint(target)
            FaceMissile(missile, tx - missile.x, ty - missile.y, tz - missile.z)
        end
    end
    local function SpreadPoint(x, y, distance, shot)
        if shot and shot.index then
            local angle = HeroYaw() + (shot.index == 1 and -1 or 1) * math.pi / 2
            return x + math.cos(angle) * distance, y + math.sin(angle) * distance
        end
        return x, y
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
        local relayHits = run.stats and run.stats.sets.conductor and not (shot and shot.index) and {} or nil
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
                selfInteractions = ZoneLifetime, destroy = DestroyObject}
            bolt.lightning = AddLightningEx(w.lightning or (jump == 1 and "CLPB" or "CLSB"), true, x, y, z, tx, ty, tz)
            run.objects[bolt] = true
            ALICE_Create(bolt)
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
    local function MoveBlade(blade)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or blade.cleaned then return dt end
        blade.life = blade.life - dt
        if blade.life <= 0 or not Alive(run.hero) then ALICE_Kill(blade); return dt end
        local oldX, oldY = blade.x, blade.y
        blade.age = blade.age + dt
        local orbit, hook = blade.orbit, modes[blade.mode]
        if hook and hook.orbitRadius then orbit = hook.orbitRadius(blade, orbit) end
        if hook and hook.steer then hook.steer(blade, dt)
        else blade.angle = (blade.angle + dt * 2 * math.pi / blade.period) % (2 * math.pi) end
        blade.x, blade.y = GetUnitX(run.hero) + math.cos(blade.angle) * orbit, GetUnitY(run.hero) + math.sin(blade.angle) * orbit
        blade.z = Height(blade.x, blade.y) + 65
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
    end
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
            CreateObject({identifier = identifier, weapon = w.weaponId, x = x, y = y, z = Height(x, y) + 65,
                angle = angle, orbit = w.radius, period = w.period, damage = damage,
                age = 0, offset = offset, mode = w.mode, modeValues = w.modeValues,
                life = w.duration, hitRadius = w.hitRadius, hitInterval = w.hitInterval,
                hitTimes = {}, isAnonymous = true, selfInteractions = MoveBlade}, w.model or SurvivorConfig.bladeModel, w.scale)
        end
    end
    local function StrikeMonsoon(strike)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or strike.cleaned then return dt end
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
    end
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
                    isAnonymous = true, isStationary = true, selfInteractions = StrikeMonsoon, destroy = DestroyObject}
                run.objects[strike] = true
                ALICE_Create(strike)
            end
        end
    end
    local function SweepSlash(slash)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or slash.cleaned then return dt end
        slash.life = slash.life - dt
        if slash.life <= 0 then ALICE_Kill(slash); return dt end
        slash.sweepElapsed = slash.sweepElapsed + dt
        local angle = slash.facing - slash.arc / 2 + slash.arc * math.min(1, slash.sweepElapsed / slash.sweepTime)
        slash.x, slash.y = slash.originX + math.cos(angle) * slash.radius, slash.originY + math.sin(angle) * slash.radius
        BlzSetSpecialEffectPosition(slash.visual, slash.x, slash.y, slash.z)
        BlzSetSpecialEffectYaw(slash.visual, angle + math.pi / 2)
        return dt
    end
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
    local function LingerSlash(area)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or area.cleaned then return dt end
        if not Alive(run.hero) then ALICE_Kill(area); return dt end
        area.life = area.life - dt
        if area.life <= 0 then ALICE_Kill(area); return dt end
        HitSlash(area)
        return dt
    end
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
            z = Height(x, y) + 65, facing = facing, arc = arc, radius = sweepRadius,
            life = math.max(w.sweepTime, w.duration), sweepTime = w.sweepTime, sweepElapsed = 0,
            isAnonymous = true, selfInteractions = SweepSlash}, w.model or SurvivorConfig.bladeModel, 1.3 * w.scale)
        -- Snapshot origin/facing/damage for the whole cast. A lingering cone hits each enemy once.
        local area = {identifier = "hsSlashArea", weapon = w.weaponId, statusScale = w.statusScale,
            hitModel = w.hitModel, x = x, y = y, z = Height(x, y),
            facing = facing, arc = arc, radius = radius, damage = w.damage, scale = w.scale,
            life = w.duration, hitTimes = {}, isAnonymous = true, isStationary = true,
            selfInteractions = LingerSlash, destroy = DestroyObject}
        if area.life > 0 then run.objects[area] = true; ALICE_Create(area) end
        HitSlash(area)
    end
    local function ProcVisual(x, y, z, model, scale, weapon)
        CreateObject({identifier = "hsSetEffect", weapon = weapon, x = x, y = y, z = z, life = 0.7,
            isAnonymous = true, selfInteractions = ZoneLifetime}, model, scale)
    end
    -- Quadratic Bezier throw: P0 = launch, P2 = locked landing point, P1 = midpoint raised by height.
    local function MoveThrow(throw)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or throw.cleaned then return dt end
        if not Alive(run.hero) then ALICE_Kill(throw); return dt end
        throw.age = throw.age + dt
        local t = math.max(0, math.min(1, throw.age / throw.flight))
        local u = 1 - t
        throw.x = u * u * throw.x0 + 2 * u * t * throw.cx + t * t * throw.x1
        throw.y = u * u * throw.y0 + 2 * u * t * throw.cy + t * t * throw.y1
        throw.z = u * u * throw.z0 + 2 * u * t * throw.cz + t * t * throw.z1
        BlzSetSpecialEffectPosition(throw.visual, throw.x, throw.y, throw.z)
        if t >= 1 then
            local land = throw.onLand
            ALICE_Kill(throw)
            if land and Alive(run.hero) then land() end
        end
        return dt
    end
    -- Returns delay + flight time so callers can resolve damage on landing.
    Throw = function(x0, y0, z0, x1, y1, z1, speed, delay, onLand, scale, model, weapon)
        local config = SurvivorConfig.throw
        local distance = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
        local height = math.min(config.maxHeight, math.max(config.minHeight, distance * config.arc))
        local flight = (config.minFlight + (config.maxFlight - config.minFlight) * math.min(1, distance / config.flightRange))
            / math.max(0.1, speed or 1)
        CreateObject({identifier = "hsThrow", weapon = weapon, tint = weapon and SurvivorConfig.weapons[weapon].throwTint,
            x = x0, y = y0, z = z0, x0 = x0, y0 = y0, z0 = z0, x1 = x1, y1 = y1, z1 = z1,
            cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, cz = (z0 + z1) / 2 + height, age = -(delay or 0), flight = flight,
            onLand = onLand, isAnonymous = true, selfInteractions = MoveThrow}, model or config.model, scale or 1)
        return (delay or 0) + flight
    end
    -- One mark per enemy stays attached while repeated hits keep refreshing it.
    local function MarkLifetime(mark)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or mark.cleaned then return dt end
        mark.life = mark.life - dt
        if mark.life <= 0 or not Enemy(mark.unit) then ALICE_Kill(mark) end
        return dt
    end
    local function MarkUnit(u, model, duration)
        local record = run.units[u]
        local mark = record.dotMark
        if mark and not mark.cleaned then mark.life = math.max(mark.life, duration); return end
        mark = {identifier = "hsDotMark", target = u, unit = u, attachPoint = "overhead", x = GetUnitX(u), y = GetUnitY(u), z = 0,
            life = duration, tint = false, isAnonymous = true, selfInteractions = MarkLifetime}
        record.dotMark = mark
        CreateObject(mark, model, 1)
    end
    AreaHit = function(object, amount)
        local weapon, checked = object.weapon, 0
        local started = SurvivorMetrics.Begin()
        SurvivorMetrics.Count(weapon .. ".area.calls")
        local candidates = AreaCandidates(object.x, object.y, object.radius, weapon)
        for _, u in ipairs(candidates) do
            if not RunSession.IsRunning() or not Alive(run.hero) then break end
            if AttackTarget(u) and (not object.enemiesOnly or Enemy(u))
                and not (object.groundOnly and IsUnitType(u, UNIT_TYPE_FLYING)) then
                checked = checked + 1
                local x, y, z = ImpactPoint(u)
                local dx, dy = x - object.x, y - object.y
                local dz = object.spherical and z - object.z or 0
                if dx * dx + dy * dy + dz * dz <= object.radius ^ 2 then
                    local damage = Sets.Modify("homing", object, u, Sets.Modify("zone", object, u, amount))
                    Hit(u, damage, object.weapon, HitKind(object), object.statusScale, object.status)
                    if object.markModel and Enemy(u) then MarkUnit(u, object.markModel, object.pulse + 0.15) end
                    if object.slow > 0 then Status.Slow(u, object.slow, object.slowDuration, object.weapon) end
                end
            end
        end
        ReleaseCandidates(candidates)
        SurvivorMetrics.Count(weapon .. ".area.distanceChecks", checked)
        SurvivorMetrics.End(weapon .. ".area", started)
    end
    local function ExtraZone(zone)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or zone.cleaned then return dt end
        zone.life = zone.life - dt
        if zone.life <= 0 or not Alive(run.hero) then ALICE_Kill(zone); return dt end
        zone.pulseClock = zone.pulseClock + dt
        if zone.pulseClock >= zone.pulse then
            zone.pulseClock = zone.pulseClock - zone.pulse
            -- A snowfall field (weapons[id].snowfall) drops two flakes of its own model per pulse.
            local profile = SurvivorConfig.weapons[zone.weapon]
            if profile.snowfall then
                zone.snowAngle = (zone.snowAngle or 0) + 0.7
                for i = 1, 2 do
                    local angle = zone.snowAngle + i * math.pi
                    local x, y = zone.x + math.cos(angle) * zone.radius * 0.55, zone.y + math.sin(angle) * zone.radius * 0.55
                    CreateObject({identifier = "hsSnow", x = x, y = y, z = Height(x, y), life = 0.7,
                        isAnonymous = true, selfInteractions = ZoneLifetime}, profile.model, 0.8)
                end
            end
            AreaHit(zone, zone.damage)
        end
        return dt
    end
    local function NewZone(id, x, y, w, damage, status)
        local model = w.model or SurvivorConfig.zoneModel
        CreateObject({identifier = "hsExtraZone", weapon = id, status = status, statusScale = w.statusScale,
            tint = w.tint, markModel = w.markModel, x = x, y = y, z = Height(x, y),
            radius = w.radius, damage = damage, life = w.duration, pulse = w.pulse, pulseClock = w.pulse,
            slow = w.slow, slowDuration = math.max(0.5, w.duration / 3) + (w.slowDurationBonus or 0), isStationary = true, isAnonymous = true,
            selfInteractions = ExtraZone}, model, math.min(2.5, w.radius / 230))
    end
    Residue = function(weapon, x, y)
        NewZone(weapon, x, y, {radius = 150, duration = 2, pulse = 0.5, slow = 0,
            model = SurvivorConfig.residueModel}, 0, {poison = 1, curse = 0, reaction = 0})
    end
    local function FallMeteor(meteor)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or meteor.cleaned then return dt end
        meteor.life = meteor.life - dt
        if not Alive(run.hero) then ALICE_Kill(meteor); return dt end
        meteor.z = meteor.groundZ + 750 * math.max(0, meteor.life / meteor.delay)
        BlzSetSpecialEffectPosition(meteor.visual, meteor.x, meteor.y, meteor.z)
        if meteor.life <= 0 then
            local w, x, y = meteor.profile, meteor.x, meteor.y
            local land = meteor.land
            ALICE_Kill(meteor)
            if land then land(); return dt end
            -- One impact only. The visual expires without a lingering damage callback.
            -- The impact and its damage belong to the weapon that cast the meteor.
            CreateObject({identifier = "hsMeteorImpact", weapon = w.weaponId, x = x, y = y, z = meteor.groundZ,
                life = 0.6, isAnonymous = true, selfInteractions = ZoneLifetime},
                SurvivorConfig.meteorImpactModel, math.min(2.5, w.radius / 230))
            AreaHit({x = x, y = y, z = meteor.groundZ, radius = w.radius, slow = 0, weapon = w.weaponId, statusScale = w.statusScale}, w.damage)
        end
        return dt
    end
    FallPayload = function(id, x, y, z, delay, model, scale, land, setProc)
        CreateObject({identifier = "hsFallingPayload", weapon = id, x = x, y = y, z = z + 750, groundZ = z,
            tint = SurvivorConfig.weapons[id].throwTint,
            life = delay, delay = delay, land = land, setProc = setProc, isAnonymous = true, selfInteractions = FallMeteor}, model, scale)
    end
    local function MoveOrb(orb)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or orb.cleaned then return dt end
        if not Alive(run.hero) or orb.life <= 0 then ALICE_Kill(orb); return dt end
        if not AttackTarget(orb.target) then
            orb.target = ALICE_GetClosestObject(orb.x, orb.y, "hsEnemy", orb.range, Enemy)
        end
        if orb.target then
            local tx, ty, tz = ImpactPoint(orb.target)
            local dx, dy, dz = tx - orb.x, ty - orb.y, tz - orb.z
            local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
            orb.remaining = distance
            if distance > 0 then orb.dx, orb.dy, orb.dz = dx / distance, dy / distance, dz / distance end
        end
        orb.flightAge = (orb.flightAge or 0) + math.min(dt, orb.life)
        local step = math.min(orb.speed * math.min(dt, orb.life), orb.remaining)
        if not SurvivorStage.LineClear(orb.x, orb.y, orb.x + orb.dx * step, orb.y + orb.dy * step) then step = 0 end
        orb.x, orb.y, orb.z = orb.x + orb.dx * step, orb.y + orb.dy * step, orb.z + orb.dz * step
        orb.life, orb.remaining, orb.pulseClock = orb.life - dt, orb.remaining - step, orb.pulseClock + dt
        BlzSetSpecialEffectPosition(orb.visual, orb.x, orb.y, orb.z)
        orb.chainClock = (orb.chainClock or 0) + dt
        if orb.pulseClock >= orb.pulse then
            orb.pulseClock = orb.pulseClock - orb.pulse
            local primary = ALICE_GetClosestObject(orb.x, orb.y, "hsEnemy", orb.radius, Enemy)
            local px, py, pz
            if primary then px, py, pz = ImpactPoint(primary) end
            AreaHit(orb, orb.damage)
            if primary and orb.chainClock >= orb.chainInterval and RunSession.IsRunning() and not orb.cleaned then
                local target = ALICE_GetClosestObject(px, py, "hsEnemy", orb.chainRange,
                    function(u) return u ~= primary and Enemy(u) and SurvivorStage.LineClear(px, py, GetUnitX(u), GetUnitY(u)) end)
                if target then
                    orb.chainClock = 0
                    local tx, ty, tz = ImpactPoint(target)
                    local bolt = {identifier = "hsOrbChain", weapon = orb.weapon, x = tx, y = ty, z = tz,
                        life = 0.2, isAnonymous = true, selfInteractions = ZoneLifetime,
                        lightning = AddLightningEx(SurvivorConfig.weapons[orb.weapon].lightning or "SPLK", true, px, py, pz, tx, ty, tz)}
                    CreateObject(bolt, SurvivorConfig.chainHitModel, 0.5)
                    local damage = Sets.Modify("homing", orb, nil, orb.damage) * orb.chainFraction
                    Hit(target, damage, orb.weapon, nil, orb.statusScale)
                    if Sets.PrimaryTagAttack(orb, "conductor") then
                        Sets.RelayEnd(orb.weapon, Enemy(target) and target or primary, Enemy(target) and damage or Sets.Modify("homing", orb, nil, orb.damage))
                    end
                elseif Sets.PrimaryTagAttack(orb, "conductor") then
                    Sets.RelayEnd(orb.weapon, primary, Sets.Modify("homing", orb, nil, orb.damage))
                end
            end
        end
        return dt
    end
    -- Each summon kind's reach, stand-off distance, targets and attack (SurvivorConfig.summonKinds).
    local summonKinds = SurvivorConfig.summonKinds
    for id, weapon in pairs(SurvivorConfig.weapons) do
        assert(weapon.engine ~= "summon" or summonKinds[weapon.summonKind], "Summon weapon needs a known summonKind " .. id)
    end
    local function SummonTarget(summon, w)
        local ground = summonKinds[w.summonKind].ground
        return ALICE_GetClosestObject(GetUnitX(run.hero), GetUnitY(run.hero), "hsEnemy", w.range,
            function(u) return (ground and GroundEnemy(u) or not ground and Enemy(u))
                and SurvivorStage.LineClear(summon.x, summon.y, GetUnitX(u), GetUnitY(u)) end)
    end
    local function SummonAttack(summon, w, damage, scale)
        local target = SummonTarget(summon, w)
        if not target then return false end
        local tx, ty, tz = ImpactPoint(target)
        local kind = summonKinds[w.summonKind]
        local reach = kind.rangeReach and w.range or kind.reach
        if (tx - summon.x)^2 + (ty - summon.y)^2 > reach^2 then return false end
        damage = Sets.Modify("summon", summon.weapon, scale, damage)
        BlzSetSpecialEffectYaw(summon.visual, Atan2(ty - summon.y, tx - summon.x))
        if BlzPlaySpecialEffect then BlzPlaySpecialEffect(summon.visual, ANIM_TYPE_ATTACK) end
        summon.motion = "attack"
        summon.animationTime = 0.35
        if kind.attack == "arrow" then
            CreateObject({identifier = "hsSummonArrow", weapon = summon.weapon, x = summon.x, y = summon.y, z = summon.z + 55,
                target = target, life = 3, remaining = w.range + 300, speed = 850, hitRadius = 24 * w.size,
                damage = damage, statusScale = scale, isAnonymous = true, selfInteractions = MoveMissile}, SurvivorConfig.missileModel, 0.65 * w.size)
        elseif kind.attack == "bite" then
            Hit(target, damage, summon.weapon, nil, scale)
        else
            CreateObject({identifier = "hsSummonImpact", weapon = summon.weapon, x = tx, y = ty, z = tz, life = 0.4,
                isAnonymous = true, selfInteractions = ZoneLifetime}, kind.impactModel or SurvivorConfig.slashModel, w.radius / 150)
            AreaHit({x = tx, y = ty, z = tz, radius = w.radius, slow = w.slow,
                slowDuration = 1.2, groundOnly = kind.groundOnly == true, weapon = summon.weapon, statusScale = scale}, damage)
        end
        return true
    end
    local function UpdateSummon(summon)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or summon.cleaned then return dt end
        if not Alive(run.hero) or summon.life <= 0 then ALICE_Kill(summon); return dt end
        local w = run.stats.weapons[summon.weapon]
        if not w or not w.enabled then ALICE_Kill(summon); return dt end
        summon.life, summon.attackClock, summon.aiClock = summon.life - dt, summon.attackClock + dt, summon.aiClock - dt
        summon.animationTime = math.max(0, (summon.animationTime or 0) - dt)
        if summon.aiClock <= 0 then
            summon.aiClock = 0.25
            summon.target = SummonTarget(summon, w)
        end
        local hx, hy = GetUnitX(run.hero), GetUnitY(run.hero)
        local angle = HeroYaw() + math.pi + (summon.slot - 1) * 0.65
        local tx, ty = hx + math.cos(angle) * 100, hy + math.sin(angle) * 100
        local kind = summonKinds[w.summonKind]
        local reach = kind.followRange and w.range * kind.followRange or kind.follow
        local moving = true
        if Enemy(summon.target) then
            tx, ty = GetUnitX(summon.target), GetUnitY(summon.target)
            if (tx - summon.x)^2 + (ty - summon.y)^2 <= reach^2 then moving = false end
        end
        if (hx - summon.x)^2 + (hy - summon.y)^2 > (w.range + 350)^2 then
            summon.x, summon.y, summon.target = hx + math.cos(angle) * 80, hy + math.sin(angle) * 80, nil
        elseif moving then
            local dx, dy = tx - summon.x, ty - summon.y
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance > 16 then
                local step = math.min(w.speed * dt, distance)
                local nx, ny = summon.x + dx / distance * step, summon.y + dy / distance * step
                if nx > run.bounds.minX and nx < run.bounds.maxX and ny > run.bounds.minY and ny < run.bounds.maxY
                    and SurvivorStage.LineClear(summon.x, summon.y, nx, ny) then
                    summon.x, summon.y = nx, ny
                    BlzSetSpecialEffectYaw(summon.visual, Atan2(dy, dx))
                end
            else moving = false end
        end
        summon.z = Height(summon.x, summon.y)
        BlzSetSpecialEffectPosition(summon.visual, summon.x, summon.y, summon.z)
        if summon.attackClock >= w.pulse and SummonAttack(summon, w, w.damage, 1) then
            summon.attackClock = 0
        elseif summon.animationTime <= 0 and summon.motion ~= (moving and "walk" or "stand") then
            summon.motion = moving and "walk" or "stand"
            if BlzPlaySpecialEffect then BlzPlaySpecialEffect(summon.visual, moving and ANIM_TYPE_WALK or ANIM_TYPE_STAND) end
        end
        return dt
    end
    local function CastSummon(id, w, shot)
        local count = math.min(w.cap, w.count)
        if shot then
            -- Multicast is one extra helper attack, never an unbounded extra army.
            for actor in pairs(run.objects) do
                if actor.summon and actor.weapon == id and not actor.cleaned and actor.life > 0
                    and SummonAttack(actor, w, w.damage, w.statusScale or 0.5) then break end
            end
            return
        end
        for actor in pairs(run.objects) do
            if actor.summon and actor.weapon == id and not actor.cleaned then actor.life = w.duration end
        end
        while (run.summonCounts[id] or 0) < count do
            local slot = (run.summonCounts[id] or 0) + 1
            local angle = HeroYaw() + math.pi + (slot - 1) * 0.65
            local x, y = GetUnitX(run.hero) + math.cos(angle) * 80, GetUnitY(run.hero) + math.sin(angle) * 80
            x = math.max(run.bounds.minX + 32, math.min(run.bounds.maxX - 32, x))
            y = math.max(run.bounds.minY + 32, math.min(run.bounds.maxY - 32, y))
            CreateObject({identifier = "hsSummon", weapon = id, summon = true, slot = slot, opaque = true,
                x = x, y = y, z = Height(x, y), life = w.duration, attackClock = w.pulse, aiClock = 0,
                isAnonymous = true, selfInteractions = UpdateSummon}, w.model, summonKinds[w.summonKind].scale * w.size)
            run.summonCounts[id] = slot
        end
    end
    local function MoveReturnBlade(blade)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or blade.cleaned then return dt end
        if not Alive(run.hero) or blade.life <= 0 then ALICE_Kill(blade); return dt end
        local oldX, oldY, dx, dy = blade.x, blade.y, blade.dx, blade.dy
        local step = blade.speed * math.min(dt, blade.life)
        if blade.returning then
            dx, dy = GetUnitX(run.hero) - blade.x, GetUnitY(run.hero) - blade.y
            local distance = math.sqrt(dx * dx + dy * dy)
            step = math.min(step, distance)
            if distance > 0 then dx, dy = dx / distance, dy / distance else dx, dy = 0, 0 end
        else step = math.min(step, blade.remaining) end
        blade.x, blade.y = blade.x + dx * step, blade.y + dy * step
        blade.z, blade.life = Height(blade.x, blade.y) + 65, blade.life - dt
        BlzSetSpecialEffectPosition(blade.visual, blade.x, blade.y, blade.z)
        BlzSetSpecialEffectYaw(blade.visual, Atan2(dy, dx))
        local leg = blade.leg
        local candidates = Candidates(oldX, oldY, blade.x, blade.y, blade.radius, blade.weapon)
        if run.stats.sets.tracker then
            local sx, sy = blade.x - oldX, blade.y - oldY
            table.sort(candidates, function(a, b)
                local ta = (GetUnitX(a) - oldX) * sx + (GetUnitY(a) - oldY) * sy
                local tb = (GetUnitX(b) - oldX) * sx + (GetUnitY(b) - oldY) * sy
                return ta < tb or ta == tb and GetHandleId(a) < GetHandleId(b)
            end)
        end
        for _, u in ipairs(candidates) do
            if blade.cleaned or not RunSession.IsRunning() then break end
            if GroundTarget(u) and blade.hitTimes[u] ~= leg
                and SegmentDistanceSquared(GetUnitX(u), GetUnitY(u), oldX, oldY, blade.x, blade.y) <= blade.radius ^ 2 then
                blade.hitTimes[u] = leg
                -- Putress scythes curse on the way out and punish cursed enemies on the way back.
                local status, damage = run.stats.status and run.stats.status[blade.weapon], blade.damage
                if status and blade.returning then
                    if Status.CurseStacks(run.units[u]) > 0 then damage = damage * (1 + status.returnBonus) end
                    status = {cursedBonus = status.cursedBonus, maxCurseBonus = status.maxCurseBonus, poison = 0, curse = 0, reaction = 0}
                end
                Hit(u, Sets.Modify("pierce", blade, u, damage), blade.weapon, nil, blade.statusScale, status)
            end
        end
        ReleaseCandidates(candidates)
        if blade.cleaned or not RunSession.IsRunning() then return dt end
        if blade.returning then
            local hx, hy = GetUnitX(run.hero) - blade.x, GetUnitY(run.hero) - blade.y
            if hx * hx + hy * hy <= 25 ^ 2 then
                -- Longevity buys additional travel/hits instead of unused maximum lifetime.
                local target = ALICE_GetClosestObject(blade.x, blade.y, "hsEnemy", blade.range, GroundTarget)
                local angle = HeroYaw()
                if target then angle = Atan2(GetUnitY(target) - blade.y, GetUnitX(target) - blade.x) end
                blade.dx, blade.dy = math.cos(angle), math.sin(angle)
                blade.remaining, blade.returning, blade.leg, blade.hitTimes = blade.range, false, leg + 1, {}
            end
        else
            blade.remaining = blade.remaining - step
            if blade.remaining <= 0 then blade.returning, blade.leg, blade.hitTimes = true, leg + 1, {} end
        end
        return dt
    end
    -- Profile engines deliver from the hero's impact point: deliver(id, w, shot, x, y, z).
    local function ProfileCast(deliver)
        return Cast(function(id, w, shot) deliver(id, w, shot, ImpactPoint(run.hero)) end)
    end
    -- The closest target in range and its impact point; nil when none is in range.
    local function ProfileTarget(w, x, y, filter)
        local target = ALICE_GetClosestObject(x, y, "hsEnemy", w.range, filter)
        if not target then return nil end
        return target, ImpactPoint(target)
    end
    casts.summon = ProfileCast(CastSummon)
    casts.nova = ProfileCast(function(id, w, _, x, y, z)
        -- Reservoir sampling gives every living enemy in range the same chance.
        local target, count = nil, 0
        local candidates = AreaCandidates(x, y, w.range, "frostnovaSelection")
        for _, u in ipairs(candidates) do
            if AttackTarget(u) then
                local dx, dy = GetUnitX(u) - x, GetUnitY(u) - y
                if dx * dx + dy * dy <= w.range * w.range then
                    count = count + 1
                    if GetRandomInt(1, count) == 1 then target = u end
                end
            end
        end
        ReleaseCandidates(candidates)
        if not target then return end
        x, y, z = ImpactPoint(target)
        CreateObject({identifier = "hsNova", weapon = id, x = x, y = y, z = Height(x, y) + GetUnitFlyHeight(target), life = 0.6,
            isAnonymous = true, selfInteractions = ZoneLifetime}, w.model or SurvivorConfig.novaModel, w.radius / 150)
        AreaHit({x = x, y = y, z = z, radius = w.radius, slow = w.slow, statusScale = w.statusScale,
            slowDuration = w.duration + (w.slowDurationBonus or 0), weapon = id}, w.damage)
    end)
    -- A field lands on the target (spread for an extra attack); thrown fields arc there first.
    casts.field = ProfileCast(function(id, w, shot, x, y, z)
        local target, tx, ty, tz = ProfileTarget(w, x, y, AttackTarget)
        if not target then return end
        tx, ty = SpreadPoint(tx, ty, w.radius * 0.8, shot)
        if w.thrown then
            Throw(x, y, z, tx, ty, tz, w.speed, 0, function() NewZone(id, tx, ty, w, w.damage) end,
                w.throwScale, w.throwModel, id)
            return
        end
        NewZone(id, tx, ty, w, w.damage)
    end)
    -- A meteor (or a falling jar) drops on the target point and hits once on impact.
    casts.meteor = ProfileCast(function(id, w, shot, x, y, z)
        local target, tx, ty, tz = ProfileTarget(w, x, y, AttackTarget)
        if not target then return end
        tx, ty = SpreadPoint(tx, ty, w.radius * 0.8, shot)
        if not (shot and shot.index) and Enemy(target) then
            Sets.RecordFallingCast(id, tx, ty, tz, w.damage, w.radius, w.throwModel or SurvivorConfig.meteorModel,
                w.falling and (w.throwScale or 1) * 0.6 or 0.7 * w.size)
        end
        if w.falling then
            -- Only the weapon's own cast splits jars; an extra attack's jar lands whole.
            local status = not shot and run.stats.status and run.stats.status[id]
            local function Land(lx, ly, lz, scale, split)
                CreateObject({identifier = "hsJarImpact", weapon = id, tint = false, x = lx, y = ly, z = lz, life = 0.5,
                    isAnonymous = true, selfInteractions = ZoneLifetime}, SurvivorConfig.jarExplosionModel, w.radius / 150)
                AreaHit({x = lx, y = ly, z = lz, radius = w.radius, slow = 0, weapon = id, statusScale = w.statusScale}, w.damage * scale)
                for k = 1, split and status and status.splitJars or 0 do
                    local angle = k * 2 * math.pi / status.splitJars
                    local sx, sy = lx + math.cos(angle) * 150, ly + math.sin(angle) * 150
                    FallPayload(id, sx, sy, Height(sx, sy), 0.45, w.throwModel, (w.throwScale or 1) * 0.6,
                        function() Land(sx, sy, Height(sx, sy), 0.4, false) end)
                end
            end
            FallPayload(id, tx, ty, tz, w.delay, w.throwModel, w.throwScale or 1, function() Land(tx, ty, tz, 1, true) end)
            return
        end
        CreateObject({identifier = "hsMeteor", x = tx, y = ty, z = tz + 750, groundZ = tz,
            profile = w, life = w.delay, delay = w.delay, isAnonymous = true, selfInteractions = FallMeteor}, SurvivorConfig.meteorModel, 1.8 * w.size)
    end)
    -- Orbs chase their target in 3D; returning blades fly flat to range and back.
    local function LaunchProjectile(id, w, shot, x, y, z, filter, orb)
        local target, tx, ty, tz = ProfileTarget(w, x, y, filter)
        if not target then return end
        local dx, dy, dz = tx - x, ty - y, orb and tz - z or 0
        local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
        if distance < 1 then local yaw = HeroYaw(); dx, dy, dz, distance = math.cos(yaw), math.sin(yaw), 0, 1 end
        -- Putress models keep their own colours; only Anya's glaive is tinted.
        local object = {identifier = orb and "hsOrb" or w.model and "hsScythe" or "hsReturnBlade", weapon = id, opaque = w.opaque,
            x = x, y = y, z = z, dx = dx / distance, dy = dy / distance, dz = dz / distance,
            life = w.duration, remaining = w.range, range = w.range, leg = 1, speed = w.speed, radius = w.radius, damage = w.damage,
            pulse = w.pulse, pulseClock = 0, spherical = true, slow = 0, hitTimes = {}, target = orb and target or nil,
            chainClock = 0, chainInterval = w.chainInterval, chainRange = w.chainRange, chainFraction = w.chainFraction,
            tagExtra = shot and shot.index ~= nil, isAnonymous = true, selfInteractions = orb and MoveOrb or MoveReturnBlade}
        object.statusScale = w.statusScale
        CreateObject(object, w.model or (orb and SurvivorConfig.orbModel or SurvivorConfig.bladeModel),
            w.size * (w.modelScale or 1))
    end
    casts.orb = ProfileCast(function(id, w, shot, x, y, z) LaunchProjectile(id, w, shot, x, y, z, AttackTarget, true) end)
    casts.boomerang = ProfileCast(function(id, w, shot, x, y, z) LaunchProjectile(id, w, shot, x, y, z, GroundTarget, false) end)
    local function MoveFrost(shard)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or shard.cleaned then return dt end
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
    end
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
            local turn = (k - (count + 1) / 2) * 0.17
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
    -- A slowed enemy's death bursts into shards from the weapon evolved into "shatter"
    -- (its modeValues give range, count, damage and shard shape); the shards are its damage.
    Shatter = function(dead, record)
        if run.hitSecondary then return end
        local id, frost
        for _, weapon in ipairs(SurvivorConfig.weaponOrder) do
            local w = run.stats.weapons[weapon]
            if w and w.mode == "shatter" then id, frost = weapon, w; break end
        end
        local now = RunSession.GetElapsed()
        if not frost or now < run.shatterReady then return end
        local slowed = false
        for _, slow in pairs(record.slows or {}) do if slow.expires > now then slowed = true end end
        if not slowed then return end
        local mode = frost.modeValues
        local range, count = mode.range, mode.targets
        run.shatterReady = now + mode.cooldown -- Bound dense-wave secondary effects; secondary kills never repeat it.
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
            local offset = SurvivorConfig.missileImpactHeightByType[GetUnitTypeId(target.unit)] or SurvivorConfig.missileImpactHeight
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
    for name in pairs(engines) do assert(casts[name], "Weapon engine needs a cast " .. name) end
    local function EngineOf(id)
        local weapon = SurvivorConfig.weapons[id]
        return weapon and engines[weapon.engine]
    end
    -- shot is nil for the weapon's own cast, or an extra attack's {weapon = snapshot, index}.
    local function DispatchWeapon(id, shot)
        casts[SurvivorConfig.weapons[id].engine](id, shot)
    end
    local function ExtraAttack(pending)
        local dt = ALICE_Config.MIN_INTERVAL
        if not RunSession.IsRunning() or pending.cleaned then return dt end
        pending.life = pending.life - dt
        if pending.life > 0 then return dt end
        local id, shot = pending.weapon, pending.shot
        ALICE_Kill(pending)
        if Alive(run.hero) then DispatchWeapon(id, shot) end -- Raw cast: never schedules more extra attacks.
        return dt
    end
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
        snapshot.statusScale = 0.5
        for i = 1, run.stats.multiCount do
            local pending = {identifier = "hsExtraAttack", x = GetUnitX(run.hero), y = GetUnitY(run.hero), z = 0,
                weapon = id, shot = {weapon = snapshot, index = i}, life = i * 0.18,
                isAnonymous = true, selfInteractions = ExtraAttack, destroy = DestroyObject}
            run.objects[pending] = true
            ALICE_Create(pending)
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
            local clock = enabled and (run.weaponClocks[id] or 0) + dt or 0
            local interval = enabled and weapon.interval
            if enabled and clock >= interval then
                clock = engine.carry and clock - interval or 0
                local due = engine.phase == "early" and early or late
                due[#due + 1] = id
            end
            run.weaponClocks[id] = clock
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
    -- Delivery helpers the status, set and hazard modules use through SurvivorCombat.
    SurvivorCombatWeapons.AreaHit, SurvivorCombatWeapons.Residue = AreaHit, Residue
    SurvivorCombatWeapons.FallPayload, SurvivorCombatWeapons.ProcVisual = FallPayload, ProcVisual
    SurvivorCombatWeapons.Shatter = Shatter
end
