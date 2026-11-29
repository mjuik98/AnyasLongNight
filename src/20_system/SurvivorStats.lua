-- Derived build stats: every weapon's stats.weapons[id] and the hero's shared stats,
-- rebuilt from growth levels, evolutions, equipment and talent bonuses (never stacked).
-- Each weapon engine registers its growth formula as SurvivorConfig.weaponEngines[engine].fields;
-- SurvivorAugments owns the build and recalculates through Calculate.
SurvivorStats = {}
do
    -- The growth catalog (trinket amounts, evolution changes); SurvivorAugments completes the
    -- evolution entries at load, before any build is calculated.
    local catalog = SurvivorAugmentsData.catalog
    local engines = SurvivorConfig.weaponEngines
    -- Extra attacks per multicast level and their damage share.
    local multiCounts, multiDamage = {1, 1, 2, 2, 2, 3, 3}, {0.30, 0.45, 0.30, 0.40, 0.50, 0.35, 0.45}
    function SurvivorStats.Multicast(level) return multiCounts[level] or 0, multiDamage[level] or 0 end
    local function EquipmentTotals(sources)
        local totals, ids = {}, {}
        for id in pairs(sources) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            for scope, modifiers in pairs(sources[id]) do
                totals[scope] = totals[scope] or {}
                for key, value in pairs(modifiers) do
                    totals[scope][key] = (totals[scope][key] or 0) + value
                end
            end
        end
        return totals
    end
    SurvivorStats.EquipmentTotals = EquipmentTotals
    local function Bonus(build, scope, key)
        local values = build.equipmentTotals[scope]
        local talents = build.talentTotals and build.talentTotals[scope]
        return (values and values[key] or 0) + (talents and talents[key] or 0)
    end
    -- Core-engine weapon bases: the engine base with any secondary weapon's overrides.
    local bases = {}
    for id, weapon in pairs(SurvivorConfig.weapons) do
        local engine = SurvivorConfig.weaponEngines[weapon.engine]
        if not engine.profile then
            local base = {}
            for key, value in pairs(engine.base) do base[key] = value end
            for key, value in pairs(SurvivorConfig.weaponBases[id] or {}) do base[key] = value end
            bases[id] = base
        end
    end
    -- Engine growth: engines[name].fields(g, id, level, base) builds stats.weapons[id] from
    -- the weapon's base (core) or weaponProfiles entry (profile). g is one Calculate call's
    -- growth context: the build plus its shared multipliers.
    -- Core engines also scale damage, cooldown and area by the weapon's own bonuses.
    local function CoreScales(g, id)
        return math.max(0.1, 1 + g.power + Bonus(g.build, id, "damagePct")),
            math.max(0.1, 1 + g.speed + Bonus(g.build, id, "speedPct")),
            math.max(0.1, 1 + g.area + Bonus(g.build, id, "areaPct"))
    end
    function engines.missile.fields(g, id, level, b)
        local on, grow = level > 0, engines.missile.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            speed = math.min(4000, b.speed * g.projectileSpeed),
            scale = 0.8 * g.projectileSize, hitRadius = b.hitRadius * g.projectileSize,
            lifetime = math.min(20, b.lifetime * g.projectileLife),
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            interval = math.max(0.15, b.interval / haste),
            count = on and math.min(12, math.max(1, grow.count[level]
                + math.floor(Bonus(g.build, "all", "extraProjectiles") + Bonus(g.build, id, "extraProjectiles")))) or 0,
            range = math.min(2500, b.range * g.projectileRange * areaBonus)}
    end
    function engines.zone.fields(g, id, level, b)
        local on, grow = level > 0, engines.zone.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            interval = math.max(0.5, b.interval / haste),
            pulse = math.max(0.1, b.pulse),
            radius = math.min(900, b.radius * g.weaponSize * g.weaponRange * (on and grow.radius[level] or 1) * areaBonus),
            duration = math.max(0.5, (b.duration + (on and grow.duration[level] or 0)
                + Bonus(g.build, "all", "duration") + Bonus(g.build, id, "duration")) * g.weaponLife)}
    end
    function engines.chain.fields(g, id, level, b)
        local on, grow = level > 0, engines.chain.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            targets = on and math.min(20, math.ceil(grow.targets[level] * g.weaponLife)) or 0,
            interval = math.max(0.4, b.interval / haste),
            range = math.min(2500, b.range * g.weaponRange * areaBonus),
            jumpRange = math.min(1200, b.jumpRange * g.weaponSize * g.weaponRange * areaBonus)}
    end
    function engines.orbit.fields(g, id, level, b)
        local on, grow = level > 0, engines.orbit.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            count = on and grow.count[level] or 0,
            hitRadius = b.hitRadius * g.weaponSize, scale = 0.85 * g.weaponSize,
            hitInterval = b.hitInterval,
            interval = math.max(1, b.interval / haste),
            duration = b.duration * g.weaponLife,
            radius = math.min(450, b.radius * g.weaponRange * areaBonus),
            period = math.max(0.6, b.period)}
    end
    function engines.strike.fields(g, id, level, b)
        local on, grow = level > 0, engines.strike.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            count = on and math.min(8, math.max(1, math.ceil((grow.count[level]
                + math.floor(Bonus(g.build, id, "extraStrikes"))) * g.weaponLife))) or 0,
            interval = math.max(0.5, b.interval / haste),
            delay = 0.12, spacing = 0.18,
            range = math.min(2500, b.range * g.weaponRange * areaBonus),
            radius = math.min(600, b.radius * g.weaponSize * areaBonus)}
    end
    function engines.cone.fields(g, id, level, b)
        local on, grow = level > 0, engines.cone.levels
        local damageScale, haste, areaBonus = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            interval = math.max(0.3, b.interval / haste),
            scale = g.weaponSize, sweepTime = 0.24,
            duration = math.max(0, 0.6 * (g.weaponLife - 1)),
            range = math.min(750, b.range * g.weaponSize * g.weaponRange * areaBonus),
            angle = math.min(180, math.max(20, b.angle + math.max(0, level - 1) * 10 + Bonus(g.build, id, "angle")))}
    end
    function engines.pierce.fields(g, id, level, b)
        local on, grow = level > 0, engines.pierce.levels
        local damageScale, haste = CoreScales(g, id)
        return {enabled = on,
            damage = on and b.damage * grow.power[level] * damageScale or 0,
            pierce = on and math.min(12, math.max(1, grow.pierce[level] + math.floor(Bonus(g.build, id, "extraPierce")))) or 0,
            interval = math.max(0.25, b.interval / haste),
            speed = math.min(4000, b.speed * g.projectileSpeed), scale = g.projectileSize,
            range = math.min(2500, b.range * g.projectileRange), hitRadius = b.hitRadius * g.projectileSize,
            lifetime = math.min(20, b.lifetime * g.projectileLife), slow = b.slow, count = 1,
            slowDuration = math.max(0.1, (b.slowDuration + Bonus(g.build, id, "slowDuration")) * g.weaponLife)}
    end
    -- Profile engines: shared growth from each weapon's weaponProfiles entry.
    local function ProfileFields(g, id, level, profile)
        local weapon = SurvivorConfig.weapons[id]
        local engine = engines[weapon.engine]
        local size = math.max(0.1, g.weaponSize * (1 + g.area + Bonus(g.build, id, "areaPct")))
        return {
            enabled = level > 0,
            damage = level > 0 and profile.damage * (1 + 0.35 * (level - 1)) * math.max(0.1, 1 + g.power + Bonus(g.build, id, "damagePct")) or 0,
            interval = math.max(0.5, profile.interval / math.max(0.1, 1 + g.speed + Bonus(g.build, id, "speedPct"))),
            radius = math.min(900, profile.radius * size * (engine.radiusRange and g.weaponRange or 1)),
            range = math.min(2500, profile.range * g.weaponRange), size = g.weaponSize,
            duration = math.min(20, math.max(0.1, profile.duration + Bonus(g.build, "all", "duration") + Bonus(g.build, id, "duration")) * g.weaponLife),
            speed = profile.speed * (weapon.projectile and g.projectileSpeed or 1),
            summonKind = weapon.summonKind,
            count = profile.count and math.min(profile.cap, profile.count + (profile.countGrowth or 1) * math.floor(math.max(0, level - 1) / 6)) or 0,
            cap = profile.cap or 0,
            chainInterval = profile.chainInterval, chainRange = profile.chainRange, chainFraction = profile.chainFraction,
            modelScale = weapon.modelScale, opaque = weapon.opaque,
            pulse = math.max(0.1, profile.pulse / (engine.pulseHaste and math.max(0.1, 1 + g.speed + Bonus(g.build, id, "speedPct")) or 1)),
            slow = profile.slow, delay = 0.8,
            slowDurationBonus = Bonus(g.build, id, "slowDuration"),
        }
    end
    for name, engine in pairs(engines) do
        if engine.profile then engine.fields = ProfileFields end
        assert(engine.fields, "Weapon engine needs growth fields " .. name)
    end
    local function Calculate(build)
        if not build.equipmentTotals then
            build = {levels = build.levels, evolutions = build.evolutions,
                equipmentTotals = EquipmentTotals(build.equipmentBonuses), talentTotals = build.talentTotals}
        end
        local c, levels = SurvivorConfig, build.levels
        local power = (levels.power or 0) * catalog.power.amount + Bonus(build, "all", "damagePct")
        local speed = (levels.haste or 0) * catalog.haste.amount + Bonus(build, "all", "speedPct")
        local area = Bonus(build, "all", "areaPct")
        -- Cooldown affects every weapon; projectile speed changes flight only.
        local weaponSize = math.min(3, math.max(0.1, 1 + (levels.magnitude or 0) * catalog.magnitude.amount + Bonus(build, "all", "sizePct")))
        local weaponRange = math.max(0.1, 1 + (levels.reach or 0) * catalog.reach.amount + Bonus(build, "all", "rangePct"))
        local weaponLife = math.max(0.1, 1 + (levels.longevity or 0) * catalog.longevity.amount + Bonus(build, "all", "durationPct"))
        local projectileSpeed = math.max(0.1, 1 + (levels.velocity or 0) * catalog.velocity.amount + Bonus(build, "all", "projectileSpeedPct"))
        local projectileSize = math.min(3, math.max(0.1, 1 + (levels.magnitude or 0) * catalog.magnitude.amount + Bonus(build, "all", "projectileSizePct") + Bonus(build, "all", "sizePct")))
        local projectileRange = math.max(0.1, 1 + (levels.reach or 0) * catalog.reach.amount + Bonus(build, "all", "projectileRangePct") + Bonus(build, "all", "rangePct"))
        local projectileLife = math.max(0.1, 1 + (levels.longevity or 0) * catalog.longevity.amount + Bonus(build, "all", "projectileDurationPct") + Bonus(build, "all", "durationPct"))
        local g = {build = build, power = power, speed = speed, area = area,
            weaponSize = weaponSize, weaponRange = weaponRange, weaponLife = weaponLife,
            projectileSpeed = projectileSpeed, projectileSize = projectileSize,
            projectileRange = projectileRange, projectileLife = projectileLife}
        local result = {
            multiCount = multiCounts[levels.multicast or 0] or 0, multiDamage = multiDamage[levels.multicast or 0] or 0,
            moveSpeed = math.min(500, math.max(100, c.moveSpeed + Bonus(build, "all", "moveSpeed") + (levels.stride or 0) * catalog.stride.amount)),
            equipmentLife = math.floor(Bonus(build, "all", "maxLife") + (levels.vitality or 0) * catalog.vitality.amount),
            regeneration = c.heroRegeneration + (levels.renewal or 0) * catalog.renewal.amount + Bonus(build, "all", "regeneration"),
            armorBonus = (levels.armor or 0) * catalog.armor.amount,
            commonCooldownReduction = 1 - 1 / math.max(0.1, 1 + speed),
            -- ASde rows: only bonuses every weapon (or every projectile) receives.
            commonDamageBonus = power, commonAreaBonus = area,
            commonSizeBonus = weaponSize - 1, commonRangeBonus = weaponRange - 1,
            commonDurationBonus = weaponLife - 1, commonProjectileSpeedBonus = projectileSpeed - 1,
            sets = {}, weapons = {},
        }
        for set in pairs(SurvivorConfig.setEffects) do result.sets[set] = Bonus(build, "set", set) >= 1 end
        for id, weapon in pairs(c.weapons) do
            local level = levels[id] or 0
            local fields = engines[weapon.engine].fields(g, id, level, bases[id] or c.weaponProfiles[id])
            fields.weaponId, fields.model, fields.thrown, fields.lightning = id, weapon.model, weapon.thrown, weapon.lightning
            fields.falling, fields.hitModel = weapon.falling, weapon.hitModel
            fields.throwModel, fields.throwScale = weapon.throwModel, weapon.throwScale
            if bases[id] then fields.throwSpeed = weapon.thrown and projectileSpeed or nil end
            result.weapons[id] = fields
        end
        -- Status per owned weapon of a status hero (heroes[id].statusEffects); evolutions below may adjust it.
        result.status = {}
        result.poisonDamage = c.status.poisonDamage * math.max(0.1, 1 + power)
        for id, weapon in pairs(c.weapons) do
            local level = levels[id] or 0
            if level > 0 and c.heroes[weapon.hero].statusEffects then
                local function At(list) return list and list[level] or 0 end
                local poison = At(weapon.poison)
                if poison > 0 then poison = poison + math.floor(Bonus(build, id, "poison")) end
                -- tickPower: poison ticks scale with this weapon's own damage bonuses.
                result.status[id] = {poison = poison, curse = At(weapon.curse),
                    reaction = At(weapon.reaction) * math.max(0.1, 1 + Bonus(build, id, "reactionPct")),
                    cursedBonus = At(weapon.cursedBonus), returnBonus = At(weapon.returnBonus),
                    residuePoison = weapon.residuePoison or 0, maxCurseBonus = 0,
                    tickPower = math.max(0.1, 1 + power + Bonus(build, id, "damagePct"))}
            end
        end
        for weapon, id in pairs(build.evolutions or {}) do
            local entry, target, engine = catalog[id], result.weapons[weapon], engines[c.weapons[weapon].engine]
            for key, value in pairs(entry.multiply) do target[key] = target[key] * value end
            for key, value in pairs(entry.add) do target[key] = target[key] + value end
            -- Fixed-count branches retain the value of duration/count bonuses as damage.
            local fixed = engine.fixed
            if fixed and entry.set[fixed] then target.damage = target.damage * target[fixed] / engine.levels[fixed][levels[weapon]] end
            for key, value in pairs(entry.set) do target[key] = value end
            if target.cap and target.cap > 0 then target.count = math.min(target.cap, target.count) end
            -- mode names the combat behaviour; modeValues holds its numbers.
            target.evolution, target.modeValues = entry.mode, entry.modeValues
            local status = result.status[weapon]
            for key, value in pairs(entry.status) do
                if key == "poison" or key == "curse" then status[key] = status[key] + value
                elseif key == "reactionMul" then status.reaction = status.reaction * value
                else status[key] = value end
            end
        end
        return result
    end
    SurvivorStats.Calculate = Calculate
end
