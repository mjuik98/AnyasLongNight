-- Summon engine: helpers that follow the hero, pick their own targets and attack by kind
-- (arrow, bite or area; SurvivorConfig.summonKinds). Live summons per weapon are counted in
-- run.summons, which survives stages. SurvivorCombat binds its primitives once and attaches
-- each run table; SurvivorCombatWeapons registers Cast for the summon engine.
SurvivorCombatSummons = {}
do
    local run = nil
    local Alive = SurvivorUtil.UnitLive
    local Height = SurvivorUtil.TerrainZ
    local ActorStep = SurvivorUtil.ActorStep
    local Sets = SurvivorCombatSets
    local MoveMissile, AreaHit = SurvivorCombatDelivery.MoveMissile, SurvivorCombatDelivery.AreaHit
    local summonMotion = SurvivorConfig.weaponMotion.summon
    local Enemy, GroundEnemy, Hit, ImpactPoint, CreateObject, ZoneLifetime, HeroYaw
    function SurvivorCombatSummons.Bind(combat)
        Enemy, GroundEnemy, Hit, ImpactPoint = combat.Enemy, combat.GroundEnemy, combat.Hit, combat.ImpactPoint
        CreateObject, ZoneLifetime, HeroYaw = combat.CreateObject, combat.ZoneLifetime, combat.HeroYaw
    end
    -- The run table owned by SurvivorCombat (hero, stats, objects, bounds and run.summons).
    function SurvivorCombatSummons.NewState() return {} end
    function SurvivorCombatSummons.Attach(state) run = state end
    -- A summon actor was destroyed: its weapon may summon another.
    function SurvivorCombatSummons.Gone(weapon)
        run.summons[weapon] = math.max(0, (run.summons[weapon] or 0) - 1)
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
        summon.animationTime = summonMotion.animation
        if kind.attack == "arrow" then
            local arrow = summonMotion.arrow
            CreateObject({identifier = "hsSummonArrow", weapon = summon.weapon, x = summon.x, y = summon.y, z = summon.z + arrow.height,
                target = target, life = arrow.life, remaining = w.range + arrow.extraRange, speed = arrow.speed, hitRadius = arrow.hitRadius * w.size,
                damage = damage, statusScale = scale, isAnonymous = true, selfInteractions = MoveMissile}, SurvivorConfig.missileModel, arrow.scale * w.size)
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
    local UpdateSummon = ActorStep(function(summon, dt)
        if not Alive(run.hero) or summon.life <= 0 then ALICE_Kill(summon); return dt end
        local w = run.stats.weapons[summon.weapon]
        if not w or not w.enabled then ALICE_Kill(summon); return dt end
        summon.life, summon.attackClock, summon.aiClock = summon.life - dt, summon.attackClock + dt, summon.aiClock - dt
        summon.animationTime = math.max(0, (summon.animationTime or 0) - dt)
        if summon.aiClock <= 0 then
            summon.aiClock = summonMotion.retarget
            summon.target = SummonTarget(summon, w)
        end
        local hx, hy = GetUnitX(run.hero), GetUnitY(run.hero)
        local angle = HeroYaw() + math.pi + (summon.slot - 1) * summonMotion.slotTurn
        local tx, ty = hx + math.cos(angle) * summonMotion.follow, hy + math.sin(angle) * summonMotion.follow
        local kind = summonKinds[w.summonKind]
        local reach = kind.followRange and w.range * kind.followRange or kind.follow
        local moving = true
        if Enemy(summon.target) then
            tx, ty = GetUnitX(summon.target), GetUnitY(summon.target)
            if (tx - summon.x)^2 + (ty - summon.y)^2 <= reach^2 then moving = false end
        end
        if (hx - summon.x)^2 + (hy - summon.y)^2 > (w.range + summonMotion.leash)^2 then
            summon.x, summon.y, summon.target = hx + math.cos(angle) * summonMotion.spawn, hy + math.sin(angle) * summonMotion.spawn, nil
        elseif moving then
            local dx, dy = tx - summon.x, ty - summon.y
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance > summonMotion.stop then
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
    end)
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
        while (run.summons[id] or 0) < count do
            local slot = (run.summons[id] or 0) + 1
            local angle = HeroYaw() + math.pi + (slot - 1) * summonMotion.slotTurn
            local x, y = GetUnitX(run.hero) + math.cos(angle) * summonMotion.spawn, GetUnitY(run.hero) + math.sin(angle) * summonMotion.spawn
            x = math.max(run.bounds.minX + 32, math.min(run.bounds.maxX - 32, x))
            y = math.max(run.bounds.minY + 32, math.min(run.bounds.maxY - 32, y))
            CreateObject({identifier = "hsSummon", weapon = id, summon = true, slot = slot, opaque = true,
                x = x, y = y, z = Height(x, y), life = w.duration, attackClock = w.pulse, aiClock = 0,
                isAnonymous = true, selfInteractions = UpdateSummon}, w.model, summonKinds[w.summonKind].scale * w.size)
            run.summons[id] = slot
        end
    end
    -- cast(id, w, shot): the weapon's own cast refreshes and refills its summons; an extra
    -- attack makes one live summon attack.
    SurvivorCombatSummons.Cast = CastSummon
end
