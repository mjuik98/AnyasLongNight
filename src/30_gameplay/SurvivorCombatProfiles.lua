-- Profile engines: casts delivered from the hero's impact point at the closest target in
-- range. nova (a random enemy in range), field (a pulsing zone, thrown or placed), meteor
-- (a meteor or a splitting jar), orb (a 3D chaser that pulses and relays) and boomerang
-- (a flat blade out to range and back). SurvivorCombat binds its primitives once and
-- attaches each run table; SurvivorCombatWeapons registers each deliver(id, w, shot, x, y, z).
SurvivorCombatProfiles = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local ActorStep = SurvivorUtil.ActorStep
    local Status, Sets, Delivery = SurvivorCombatStatus, SurvivorCombatSets, SurvivorCombatDelivery
    local AreaHit, NewZone, Throw, FallPayload = Delivery.AreaHit, Delivery.NewZone, Delivery.Throw, Delivery.FallPayload
    local DropMeteor, SpreadPoint = Delivery.DropMeteor, Delivery.SpreadPoint
    local motion = SurvivorConfig.weaponMotion
    local delivers = {} -- engine name -> deliver(id, w, shot, x, y, z)
    local Enemy, AttackTarget, GroundTarget, Hit, Candidates, AreaCandidates, ReleaseCandidates
    local ImpactPoint, CreateObject, ZoneLifetime, HeroYaw, SegmentDistanceSquared
    function SurvivorCombatProfiles.Bind(combat)
        Enemy, AttackTarget, GroundTarget, Hit = combat.Enemy, combat.AttackTarget, combat.GroundTarget, combat.Hit
        Candidates, AreaCandidates, ReleaseCandidates = combat.Candidates, combat.AreaCandidates, combat.ReleaseCandidates
        ImpactPoint, CreateObject, ZoneLifetime = combat.ImpactPoint, combat.CreateObject, combat.ZoneLifetime
        HeroYaw, SegmentDistanceSquared = combat.HeroYaw, combat.SegmentDistanceSquared
    end
    -- The run table owned by SurvivorCombat (hero, stats and unit records).
    function SurvivorCombatProfiles.Attach(state) run = state end
    local MoveOrb = ActorStep(function(orb, dt)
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
                    if Enemy(target) then Sets.RelayEnd(orb.weapon, target, damage, orb)
                    else Sets.RelayEnd(orb.weapon, primary, Sets.Modify("homing", orb, nil, orb.damage), orb) end
                else
                    -- No relay target: the primary target ends the relay.
                    Sets.RelayEnd(orb.weapon, primary, Sets.Modify("homing", orb, nil, orb.damage), orb)
                end
            end
        end
        return dt
    end)
    local MoveReturnBlade = ActorStep(function(blade, dt)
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
        blade.z, blade.life = Height(blade.x, blade.y) + motion.bladeHeight, blade.life - dt
        BlzSetSpecialEffectPosition(blade.visual, blade.x, blade.y, blade.z)
        BlzSetSpecialEffectYaw(blade.visual, Atan2(dy, dx))
        local leg = blade.leg
        local candidates = Candidates(oldX, oldY, blade.x, blade.y, blade.radius, blade.weapon)
        if Sets.OrderedPierce() then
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
            if hx * hx + hy * hy <= motion.catchRadius ^ 2 then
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
    end)
    -- The closest target in range and its impact point; nil when none is in range.
    local function ProfileTarget(w, x, y, filter)
        local target = ALICE_GetClosestObject(x, y, "hsEnemy", w.range, filter)
        if not target then return nil end
        return target, ImpactPoint(target)
    end
    delivers.nova = function(id, w, _, x, y, z)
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
    end
    -- A field lands on the target (spread for an extra attack); thrown fields arc there first.
    delivers.field = function(id, w, shot, x, y, z)
        local target, tx, ty, tz = ProfileTarget(w, x, y, AttackTarget)
        if not target then return end
        tx, ty = SpreadPoint(tx, ty, w.radius * 0.8, shot)
        if w.thrown then
            Throw(x, y, z, tx, ty, tz, w.speed, 0, function() NewZone(id, tx, ty, w, w.damage) end,
                w.throwScale, w.throwModel, id)
            return
        end
        NewZone(id, tx, ty, w, w.damage)
    end
    -- A meteor (or a falling jar) drops on the target point and hits once on impact.
    delivers.meteor = function(id, w, shot, x, y, z)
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
        DropMeteor(w, tx, ty, tz)
    end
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
    delivers.orb = function(id, w, shot, x, y, z) LaunchProjectile(id, w, shot, x, y, z, AttackTarget, true) end
    delivers.boomerang = function(id, w, shot, x, y, z) LaunchProjectile(id, w, shot, x, y, z, GroundTarget, false) end
    SurvivorCombatProfiles.delivers = delivers
end
