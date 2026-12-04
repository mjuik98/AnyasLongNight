-- Combat delivery: the actors and helpers every weapon engine shares and the status, set
-- and hazard modules reach through SurvivorCombat's primitives. The homing missile (a
-- weapon missile or a summon's arrow; missile.hook carries the evolution mode's hooks),
-- area hits with their marks and slows, pulsing zones and residues, thrown arcs, falling
-- payloads and meteors, proc visuals and the extra-attack spread point. SurvivorCombat
-- binds its primitives once and attaches each run table.
SurvivorCombatDelivery = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local ActorStep = SurvivorUtil.ActorStep
    local Status, Sets = SurvivorCombatStatus, SurvivorCombatSets
    local motion = SurvivorConfig.weaponMotion
    local Enemy, AttackTarget, Hit, AreaCandidates, ReleaseCandidates
    local ImpactPoint, FaceMissile, CreateObject, ZoneLifetime, HeroYaw
    function SurvivorCombatDelivery.Bind(combat)
        Enemy, AttackTarget, Hit = combat.Enemy, combat.AttackTarget, combat.Hit
        AreaCandidates, ReleaseCandidates = combat.AreaCandidates, combat.ReleaseCandidates
        ImpactPoint, FaceMissile, HeroYaw = combat.ImpactPoint, combat.FaceMissile, combat.HeroYaw
        CreateObject, ZoneLifetime = combat.CreateObject, combat.ZoneLifetime
    end
    -- The run table owned by SurvivorCombat (hero and unit records).
    function SurvivorCombatDelivery.Attach(state) run = state end
    -- The hit kind of an area object: setProc "tag" marks an attack-tag set extra, any
    -- other setProc or secondary an extra hit, otherwise the weapon's primary hit.
    local function HitKind(object)
        if object.setProc == "tag" then return "tag" end
        return (object.setProc or object.secondary) and "secondary" or nil
    end
    local MoveMissile = ActorStep(function(missile, dt)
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
            local target, damage, hook = missile.target, Sets.Modify("homing", missile, nil, missile.damage), missile.hook
            local values, weapon = missile.modeValues, missile.weapon
            local x, y, z = ImpactPoint(target)
            ALICE_Kill(missile)
            if hook and hook.impactDamage then damage = hook.impactDamage(values, target, damage) end
            Hit(target, damage, weapon, nil, missile.statusScale)
            if hook and hook.afterImpact and RunSession.IsRunning() then hook.afterImpact(values, target, x, y, z, damage, weapon) end
            return dt
        end
        return dt
    end)
    -- An extra attack lands beside the hero's aim: shot.index 1 to the left, 2 to the right.
    local function SpreadPoint(x, y, distance, shot)
        if shot and shot.index then
            local angle = HeroYaw() + (shot.index == 1 and -1 or 1) * math.pi / 2
            return x + math.cos(angle) * distance, y + math.sin(angle) * distance
        end
        return x, y
    end
    local function ProcVisual(x, y, z, model, scale, weapon)
        CreateObject({identifier = "hsSetEffect", weapon = weapon, x = x, y = y, z = z, life = 0.7,
            isAnonymous = true, selfInteractions = ZoneLifetime}, model, scale)
    end
    -- Quadratic Bezier throw: P0 = launch, P2 = locked landing point, P1 = midpoint raised by height.
    local MoveThrow = ActorStep(function(throw, dt)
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
    end)
    -- Returns delay + flight time so callers can resolve damage on landing.
    local function Throw(x0, y0, z0, x1, y1, z1, speed, delay, onLand, scale, model, weapon)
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
    local MarkLifetime = ActorStep(function(mark, dt)
        mark.life = mark.life - dt
        if mark.life <= 0 or not Enemy(mark.unit) then ALICE_Kill(mark) end
        return dt
    end)
    local function MarkUnit(u, model, duration)
        local record = run.units[u]
        local mark = record.dotMark
        if mark and not mark.cleaned then mark.life = math.max(mark.life, duration); return end
        mark = {identifier = "hsDotMark", target = u, unit = u, attachPoint = "overhead", x = GetUnitX(u), y = GetUnitY(u), z = 0,
            life = duration, tint = false, isAnonymous = true, selfInteractions = MarkLifetime}
        record.dotMark = mark
        CreateObject(mark, model, 1)
    end
    local function AreaHit(object, amount)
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
    local ExtraZone = ActorStep(function(zone, dt)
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
    end)
    local function NewZone(id, x, y, w, damage, status)
        local model = w.model or SurvivorConfig.zoneModel
        CreateObject({identifier = "hsExtraZone", weapon = id, status = status, statusScale = w.statusScale,
            tint = w.tint, markModel = w.markModel, x = x, y = y, z = Height(x, y),
            radius = w.radius, damage = damage, life = w.duration, pulse = w.pulse, pulseClock = w.pulse,
            slow = w.slow, slowDuration = math.max(0.5, w.duration / 3) + (w.slowDurationBonus or 0), isStationary = true, isAnonymous = true,
            selfInteractions = ExtraZone}, model, math.min(2.5, w.radius / 230))
    end
    local function Residue(weapon, x, y)
        local residue = motion.residue
        NewZone(weapon, x, y, {radius = residue.radius, duration = residue.duration, pulse = residue.pulse, slow = 0,
            model = SurvivorConfig.residueModel}, 0, {poison = 1, curse = 0, reaction = 0})
    end
    local FallMeteor = ActorStep(function(meteor, dt)
        meteor.life = meteor.life - dt
        if not Alive(run.hero) then ALICE_Kill(meteor); return dt end
        meteor.z = meteor.groundZ + motion.dropHeight * math.max(0, meteor.life / meteor.delay)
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
    end)
    local function FallPayload(id, x, y, z, delay, model, scale, land, setProc)
        CreateObject({identifier = "hsFallingPayload", weapon = id, x = x, y = y, z = z + motion.dropHeight, groundZ = z,
            tint = SurvivorConfig.weapons[id].throwTint,
            life = delay, delay = delay, land = land, setProc = setProc, isAnonymous = true, selfInteractions = FallMeteor}, model, scale)
    end
    -- A meteor drops on the point and hits once on impact with the weapon profile w.
    local function DropMeteor(w, x, y, z)
        CreateObject({identifier = "hsMeteor", x = x, y = y, z = z + motion.dropHeight, groundZ = z,
            profile = w, life = w.delay, delay = w.delay, isAnonymous = true, selfInteractions = FallMeteor}, SurvivorConfig.meteorModel, 1.8 * w.size)
    end
    SurvivorCombatDelivery.MoveMissile, SurvivorCombatDelivery.SpreadPoint = MoveMissile, SpreadPoint
    SurvivorCombatDelivery.ProcVisual, SurvivorCombatDelivery.Throw, SurvivorCombatDelivery.AreaHit = ProcVisual, Throw, AreaHit
    SurvivorCombatDelivery.NewZone, SurvivorCombatDelivery.Residue = NewZone, Residue
    SurvivorCombatDelivery.FallPayload, SurvivorCombatDelivery.DropMeteor = FallPayload, DropMeteor
end
