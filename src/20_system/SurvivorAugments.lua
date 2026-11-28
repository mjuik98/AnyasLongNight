-- Level-up weapons/trinkets are owned skills, separate from physical dropped gear.
-- Derived stats are rebuilt from levels and equipment bonuses, never incrementally stacked.
SurvivorAugments = {}
do
    -- Catalog tables live in SurvivorAugmentsData; load-time steps below complete and check them.
    local data = SurvivorAugmentsData
    local order, catalog, flavor = data.order, data.catalog, data.flavor
    for id, text in pairs(flavor) do catalog[id].flavor = text end
    for id, weapon in pairs(SurvivorConfig.weapons) do
        assert(catalog[id] and catalog[id].kind == "weapon", "Registered weapon missing from catalog " .. id)
        catalog[id].element, catalog[id].hero = weapon.element, weapon.hero
    end
    -- order is the growth-card order (offers, rerolls); it lists every weapon and trinket once.
    do
        local listed = {}
        for _, id in ipairs(order) do
            assert(catalog[id] and not listed[id], "Invalid or repeated growth order entry " .. id)
            listed[id] = true
        end
        for id, entry in pairs(catalog) do
            assert(listed[id] or entry.kind ~= "weapon" and entry.kind ~= "trinket", "Growth order misses " .. id)
        end
    end
    local multiCounts, multiDamage = {1, 1, 2, 2, 2, 3, 3}, {0.30, 0.45, 0.30, 0.40, 0.50, 0.35, 0.45}
    -- Each max-level weapon chooses one permanent branch (SurvivorAugmentsData.evolutions).
    local evolutions = data.evolutions
    local evolutionIds = {}
    for _, definition in ipairs(evolutions) do
        local weapon = definition.weapon
        local id = weapon .. "_" .. definition.key
        assert(catalog[weapon] and catalog[weapon].kind == "weapon" and not catalog[id], "Invalid evolution " .. id)
        catalog[id] = {kind = "evolution", weapon = weapon, name = definition.name, text = definition.text,
            icon = catalog[weapon].icon, element = catalog[weapon].element,
            multiply = definition.multiply or {}, add = definition.add or {}, set = definition.set or {},
            status = definition.status or {}, mode = definition.mode, modeValues = definition.modeValues}
        order[#order + 1] = id
        evolutionIds[weapon] = evolutionIds[weapon] or {}
        table.insert(evolutionIds[weapon], id)
    end
    for id in pairs(SurvivorConfig.weapons) do
        assert(evolutionIds[id] and #evolutionIds[id] == 2, "Every weapon needs two evolutions " .. id)
    end
    -- The weapon's two evolution ids in catalog order.
    function SurvivorAugments.Evolutions(weapon)
        local ids = assert(evolutionIds[weapon], "Unknown evolution weapon")
        return {ids[1], ids[2]}
    end
    -- Engine growth tables (SurvivorConfig.weaponEngines[engine].levels) cover levels 1..7;
    -- the seventh level unlocks evolution.
    local engines = SurvivorConfig.weaponEngines
    local bonusKeys = {
        -- A set's 4-piece flag exists for each combat set effect (SurvivorConfig.setEffects).
        set = {},
        all ={damagePct = true, speedPct = true, areaPct = true, moveSpeed = true, extraProjectiles = true, duration = true, maxLife = true,
            projectileSpeedPct = true, projectileSizePct = true, projectileRangePct = true, projectileDurationPct = true},
        firebolt = {damagePct = true, speedPct = true, areaPct = true, extraProjectiles = true},
        flamefield = {damagePct = true, speedPct = true, areaPct = true, duration = true},
        chainlightning = {damagePct = true, speedPct = true, areaPct = true},
        orbitblade = {damagePct = true, speedPct = true, areaPct = true},
        monsoon = {damagePct = true, speedPct = true, areaPct = true, extraStrikes = true},
        frontslash = {damagePct = true, speedPct = true, areaPct = true, angle = true},
        frostshard = {damagePct = true, speedPct = true, extraPierce = true, slowDuration = true},
    }
    for id in pairs(SurvivorConfig.setEffects) do bonusKeys.set[id] = true end
    for id in pairs(SurvivorConfig.weaponBases) do
        bonusKeys[id] = {damagePct = true, speedPct = true, areaPct = true, duration = true, extraProjectiles = true,
            extraStrikes = true, extraPierce = true, angle = true}
    end

    for id in pairs(SurvivorConfig.weaponProfiles) do
        bonusKeys[id] = {damagePct = true, speedPct = true, areaPct = true, duration = true, slowDuration = true}
    end
    -- Putress gear may also add poison stacks or reaction damage to one weapon.
    for id, weapon in pairs(SurvivorConfig.weapons) do
        if weapon.hero == "putress" then bonusKeys[id].poison, bonusKeys[id].reactionPct = true, true end
    end
    function SurvivorAugments.Get(id) return catalog[id] end
    -- The growth-card order (a copy): every weapon and trinket, then the evolutions.
    function SurvivorAugments.GrowthOrder() return {table.unpack(order)} end
    -- Coloured school tag, e.g. "[독]" in green. labelled: use the gear wording (냉기).
    function SurvivorAugments.ElementTag(element, labelled)
        local school = SurvivorConfig.elements[element]
        return "|cff" .. school.color .. "[" .. (labelled and school.label or element) .. "]|r"
    end
    function SurvivorAugments.AttackTag(tag)
        local color = assert(SurvivorConfig.weaponTagColors[tag], "Unknown weapon tag color")
        return "|cff" .. color .. "[" .. tag .. "]|r"
    end
    function SurvivorAugments.WeaponTags(id)
        local weapon = assert(SurvivorConfig.weapons[id], "Unknown weapon tags")
        local tags = {SurvivorAugments.ElementTag(weapon.element, true)}
        for _, tag in ipairs(weapon.tags) do
            tags[#tags + 1] = SurvivorAugments.AttackTag(tag)
        end
        return table.concat(tags, " ")
    end
    function SurvivorAugments.Description(id)
        local entry = catalog[id]
        return entry.kind == "weapon" and SurvivorAugments.WeaponTags(id) .. "\n" .. entry.text or entry.text
    end
    function SurvivorAugments.Level(build, id) return build.levels[id] or 0 end
    -- Trailing zeros are dropped so 30.0 reads as 30 and 2.40 as 2.4.
    local function StatNumber(value, decimals)
        local text = string.format("%." .. decimals .. "f", value)
        if decimals > 0 then text = (text:gsub("0+$", ""):gsub("%.$", "")) end
        return text
    end
    -- Rows are {label, value, decimals, suffix}; zero values are omitted rather than shown blank.
    local function StatLines(lines, rows)
        for _, row in ipairs(rows) do
            local value = row[2]
            if type(value) == "string" or value > 0 then
                if type(value) ~= "string" then value = StatNumber(value, row[3] or 0) .. (row[4] or "") end
                lines[#lines + 1] = "|cffffcc00" .. row[1] .. ":|r " .. value
            end
        end
    end
    -- Weapons list shared stats in a fixed order (count, damage, range, area, duration, cooldown),
    -- followed by weapon-specific stats and notes. engines[name].rows(w, hit, weapon, id)
    -- returns the engine's rows and notes; hit is the target-type suffix for damage.
    function engines.missile.rows(w, hit)
        return {{"투사체 수", w.count}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.hitRadius},
            {"지속 시간", w.lifetime, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"투사체 속도", w.speed}}
    end
    function engines.zone.rows(w, hit)
        return {{"피해", w.damage, 1, hit}, {"범위", w.radius},
            {"지속 시간", w.duration, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"타격 간격", w.pulse, 2, "초"}}
    end
    function engines.chain.rows(w, hit)
        return {{"최대 대상", w.targets}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"쿨다운", w.interval, 2, "초"},
            {"연쇄 거리", w.jumpRange}}, {"전이마다 피해 -15%"}
    end
    function engines.orbit.rows(w, hit, _, id)
        return {{"투사체 수", w.count}, {"피해", w.damage, 1, hit},
            {"범위", w.radius}, {"지속 시간", w.duration, 2, "초"},
            {"쿨다운", w.interval, 2, "초"}, {"타격 간격", w.hitInterval, 2, "초"}},
            {id == engines.orbit.weapon and "새 칼날은 기존 칼날과 중첩" or "새 망령은 기존 망령과 중첩"}
    end
    function engines.strike.rows(w, hit, weapon)
        return {{weapon.thrown and "약병 수" or "낙뢰 수", w.count}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.radius}, {"쿨다운", w.interval, 2, "초"}}
    end
    function engines.cone.rows(w, hit)
        return {{"피해", w.damage, 1, hit}, {"거리", w.range},
            {"지속 시간", w.duration, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"각도", w.angle, 0, "도"}}, {"대상별 1회 타격"}
    end
    function engines.pierce.rows(w, hit)
        local rows = {{"투사체 수", (w.count or 1) > 1 and w.count or 0},
            {"최대 관통", w.pierce}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.hitRadius},
            {"지속 시간", w.lifetime, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"투사체 속도", w.speed}}
        if w.slow > 0 then
            rows[#rows + 1] = {"둔화", string.format("-%.0f%% · %s초", w.slow * 100, StatNumber(w.slowDuration, 2))}
        end
        return rows
    end
    -- Profile engines share damage, range, area, duration (unless instant) and cooldown rows.
    local function ProfileRows(w, hit, instant)
        local rows = {{"피해", w.damage, 1, hit}, {"거리", w.range}, {"범위", w.radius}}
        if not instant then rows[#rows + 1] = {"지속 시간", w.duration, 2, "초"} end
        rows[#rows + 1] = {"쿨다운", w.interval, 2, "초"}
        return rows
    end
    function engines.nova.rows(w, hit) return ProfileRows(w, hit) end
    function engines.field.rows(w, hit) return ProfileRows(w, hit) end
    function engines.meteor.rows(w, hit) return ProfileRows(w, hit, true) end
    function engines.summon.rows(w, hit)
        local rows = ProfileRows(w, hit)
        rows[#rows + 1] = {"소환 수", math.min(w.cap, w.count)}
        rows[#rows + 1] = {"소환 상한", w.cap}
        rows[#rows + 1] = {"공격 간격", w.pulse, 2, "초"}
        return rows
    end
    function engines.orb.rows(w, hit)
        return ProfileRows(w, hit),
            {string.format("전이: 피해 %.0f%% · 주변 적 1명 · 간격 %.1f초 · 재전이 없음", w.chainFraction * 100, w.chainInterval)}
    end
    function engines.boomerang.rows(w, hit) return ProfileRows(w, hit), {"귀환 후 남은 시간 동안 재발사"} end
    local function WeaponRows(id, entry, stats)
        local kind, target = entry.text:match("^(.*) · (지상.*)$")
        assert(kind, "Weapon text must end with its target type")
        local weapon = SurvivorConfig.weapons[id]
        local rows, notes = engines[weapon.engine].rows(stats.weapons[id], " (" .. target .. ")", weapon, id)
        local status = stats.status and stats.status[id]
        if status then
            rows[#rows + 1] = {"중독", status.poison, 0, "스택/타격"}
            rows[#rows + 1] = {"저주", status.curse, 0, "스택/타격"}
            rows[#rows + 1] = {"반응 피해", status.reaction * 100, 0, "%"}
            rows[#rows + 1] = {"저주 대상 추가 피해", status.cursedBonus * 100, 0, "%"}
            rows[#rows + 1] = {"귀환 시 저주 대상 추가 피해", status.returnBonus * 100, 0, "%"}
            if status.reaction > 0 then
                notes = notes or {}
                notes[#notes + 1] = status.reactionAll and "반응: 중독 전부 소모" or "반응: 중독 절반 소모"
            end
        end
        if stats.multiCount > 0 then
            rows[#rows + 1] = {"추가 공격", string.format("%d회 (개별 피해 %.0f%%)", stats.multiCount, stats.multiDamage * 100)}
        end
        return rows, notes, kind
    end
    local function WeaponTooltip(id, entry, stats)
        local rows, notes, kind = WeaponRows(id, entry, stats)
        local lines = {SurvivorAugments.WeaponTags(id), kind}
        StatLines(lines, rows)
        for _, note in ipairs(notes or {}) do lines[#lines + 1] = "※ " .. note end
        return table.concat(lines, "\n")
    end
    function SurvivorAugments.OwnedTooltip(id, build)
        local entry, stats = catalog[id], build.stats
        local level = SurvivorAugments.Level(build, id)
        local description = entry.text
        if entry.kind == "weapon" then
            description = WeaponTooltip(id, entry, stats)
        elseif id == "multicast" then
            description = string.format("추가 공격 +%d회\n추가 공격 피해 %.0f%%",
                stats.multiCount, stats.multiDamage * 100)
        elseif id == "haste" then
            description = string.format("모든 무기 쿨다운 -%.1f%%", (1 - 1 / (1 + level * entry.amount)) * 100)
        elseif entry.kind == "trinket" then
            description = string.format("%s +%.0f%s", entry.statName,
                level * entry.amount * (entry.unit and 1 or 100), entry.unit or "%")
            if id == "velocity" and not SurvivorAugments.HasProjectileWeapon(build) then
                description = description .. "\n|cffffcc00현재 적용 무기 없음|r"
            end
        end
        local evolved = build.evolutions and build.evolutions[id]
        if evolved then description = description .. "\n|cffffcc00진화: " .. catalog[evolved].name .. "|r\n" .. catalog[evolved].text end
        return description
    end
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
        assert(engine.fields and engine.rows, "Weapon engine needs growth fields and tooltip rows " .. name)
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
        for set in pairs(bonusKeys.set) do result.sets[set] = Bonus(build, "set", set) >= 1 end
        for id, weapon in pairs(c.weapons) do
            local level = levels[id] or 0
            local fields = engines[weapon.engine].fields(g, id, level, bases[id] or c.weaponProfiles[id])
            fields.weaponId, fields.model, fields.thrown, fields.lightning = id, weapon.model, weapon.thrown, weapon.lightning
            fields.falling, fields.hitModel = weapon.falling, weapon.hitModel
            fields.throwModel, fields.throwScale = weapon.throwModel, weapon.throwScale
            if bases[id] then fields.throwSpeed = weapon.thrown and projectileSpeed or nil end
            result.weapons[id] = fields
        end
        -- Putress status per owned weapon; evolutions below may adjust it.
        result.status = {}
        result.poisonDamage = c.status.poisonDamage * math.max(0.1, 1 + power)
        for id, weapon in pairs(c.weapons) do
            local level = levels[id] or 0
            if level > 0 and weapon.hero == "putress" then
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
    function SurvivorAugments.ApplyHeroRegeneration(hero, stats)
        -- Combat suppresses regeneration for full unit pauses and teardown.
        -- Interactive panels retain this rate for ASde and freeze HP separately.
        local rate = stats.nativeRegenerationPaused and 0 or stats.regeneration
        assert(BlzSetUnitRealField(hero, UNIT_RF_HIT_POINTS_REGENERATION_RATE, rate),
            "Could not update native hero regeneration")
    end
    local function ApplyHeroStats(build, hero)
        if hero ~= nil then
            SetUnitMoveSpeed(hero, build.stats.moveSpeed)
            SurvivorAugments.ApplyHeroRegeneration(hero, build.stats)
            local previous = build.appliedHero == hero and (build.appliedEquipmentLife or 0) or 0
            local nextBonus = build.stats.equipmentLife
            if previous ~= nextBonus then
                -- Preserve the hero's current max HP and life when adjusting gear bonuses.
                local life = GetWidgetLife(hero)
                local maximum = math.max(1, BlzGetUnitMaxHP(hero) - previous + nextBonus)
                BlzSetUnitMaxHP(hero, maximum)
                SetWidgetLife(hero, math.min(life, maximum))
            end
            build.appliedEquipmentLife = nextBonus
            -- Native armor also mitigates scripted hits (normal damage type).
            local previousArmor = build.appliedHero == hero and (build.appliedArmor or 0) or 0
            if previousArmor ~= build.stats.armorBonus then
                BlzSetUnitArmor(hero, BlzGetUnitArmor(hero) - previousArmor + build.stats.armorBonus)
            end
            build.appliedArmor = build.stats.armorBonus
            build.appliedHero = hero
        end
    end
    -- SurvivorCombat owns these pause flags on the shared stats table; every
    -- other key is derived here and must disappear when Calculate omits it.
    local runtimeStatKeys = {nativeRegenerationPaused = true, combatPaused = true}
    function SurvivorAugments.Recalculate(build, hero)
        local derived = Calculate(build)
        -- Preserve this table's identity: combat holds the same stats reference.
        local stale = {}
        for key in pairs(build.stats) do
            if derived[key] == nil and not runtimeStatKeys[key] then stale[#stale + 1] = key end
        end
        for _, key in ipairs(stale) do build.stats[key] = nil end
        for key, value in pairs(derived) do build.stats[key] = value end
        build.revision = (build.revision or 0) + 1
        ApplyHeroStats(build, hero)
    end
    function SurvivorAugments.PreviewEquipment(build, sources)
        return Calculate({levels = build.levels, equipmentBonuses = sources, evolutions = build.evolutions, talentTotals = build.talentTotals})
    end
    function SurvivorAugments.SetTalents(build, choices, hero)
        local selected, totals, changed = {}, {all = {}}, false
        for tier, id in pairs(choices) do
            assert(type(tier) == "number" and tier % 1 == 0 and SurvivorConfig.talents.tiers[tier], "Invalid talent tier")
            local entry
            for _, candidate in ipairs(SurvivorConfig.talents.tiers[tier]) do if candidate.id == id then entry = candidate end end
            assert(entry, "Invalid talent choice")
            selected[tier] = id
            for key, value in pairs(entry.bonuses) do totals.all[key] = (totals.all[key] or 0) + value end
            if not build.talentChoices or build.talentChoices[tier] ~= id then changed = true end
        end
        for tier in pairs(build.talentChoices or {}) do if not selected[tier] then changed = true end end
        if not changed then return false end
        build.talentChoices, build.talentTotals = selected, totals
        SurvivorAugments.Recalculate(build, hero)
        return true
    end
    function SurvivorAugments.NewBuild(startingWeapon, startingTrinket, heroId)
        assert(SurvivorConfig.growthMaxLevel >= 1 and SurvivorConfig.growthMaxLevel <= #engines.chain.levels.targets, "Growth tables support levels 1..7")
        assert(SurvivorConfig.weaponSlots >= 1 and SurvivorConfig.weaponSlots <= 6
            and SurvivorConfig.trinketSlots >= 1 and SurvivorConfig.trinketSlots <= 6, "Growth UI supports 1..6 slots per category")
        local first, owner = startingWeapon or SurvivorConfig.startingWeapon, heroId or SurvivorConfig.defaultHero
        assert(catalog[first] and catalog[first].kind == "weapon", "Invalid starting weapon")
        assert(catalog[first].hero == owner, "Starting weapon belongs to another hero")
        local build = {hero = owner, levels = {[first] = 1}, weapons = {first}, trinkets = {}, stats = {}, equipmentBonuses = {},
            evolutions = {}, excluded = {}, excludesRemaining = SurvivorConfig.excludesPerRun}
        if startingTrinket then
            assert(catalog[startingTrinket] and catalog[startingTrinket].kind == "trinket", "Invalid starting trinket")
            build.levels[startingTrinket] = 1
            build.trinkets[1] = startingTrinket
        end
        SurvivorAugments.Recalculate(build)
        return build
    end
    function SurvivorAugments.HasProjectileWeapon(build)
        for _, id in ipairs(build.weapons) do
            if SurvivorConfig.weapons[id].projectile then return true end
        end
        return false
    end
    function SurvivorAugments.CanChoose(id, build)
        local entry = catalog[id]
        if not entry or entry.kind == "recovery" or build.excluded[id] then return false end
        local heroId = build.hero or SurvivorConfig.defaultHero
        if id == "velocity" and not SurvivorAugments.HasProjectileWeapon(build) then
            if #build.weapons >= SurvivorConfig.weaponSlots then return false end
            local future = false
            for weapon, profile in pairs(SurvivorConfig.weapons) do
                if profile.projectile and profile.hero == heroId and not build.excluded[weapon] then future = true end
            end
            if not future then return false end
        end
        -- Weapons and their evolutions belong to one hero; trinkets are shared.
        local owner = entry.kind == "evolution" and catalog[entry.weapon].hero or entry.hero
        if owner and owner ~= heroId then return false end
        if entry.kind == "evolution" then
            return SurvivorAugments.Level(build, entry.weapon) == SurvivorConfig.growthMaxLevel and not build.evolutions[entry.weapon]
        end
        local level = SurvivorAugments.Level(build, id)
        if level > 0 then return level < SurvivorConfig.growthMaxLevel end
        if entry.kind == "weapon" then return #build.weapons < SurvivorConfig.weaponSlots end
        return #build.trinkets < SurvivorConfig.trinketSlots
    end
    function SurvivorAugments.Roll(build)
        local pool, fresh, upgrades, result = {}, {}, {}, {}
        for _, id in ipairs(order) do
            if SurvivorAugments.CanChoose(id, build) then
                pool[#pool + 1] = id
                if catalog[id].kind ~= "evolution" then
                    if SurvivorAugments.Level(build, id) == 0 then fresh[#fresh + 1] = id
                    else upgrades[#upgrades + 1] = id end
                end
            end
        end
        build.evolutionOffer = false
        build.choiceKinds = {}
        -- Offer both surviving branches of the first eligible weapon before random growth.
        for _, weapon in ipairs(build.weapons) do
            for _, id in ipairs(pool) do
                if catalog[id].kind == "evolution" and catalog[id].weapon == weapon then
                    result[#result + 1] = id
                    build.evolutionOffer = true
                end
            end
            if build.evolutionOffer then break end
        end
        for i = #pool, 1, -1 do
            for _, id in ipairs(result) do if pool[i] == id then table.remove(pool, i); break end end
        end
        if #pool == 0 and #result == 0 then return {"recovery"} end
        if not build.evolutionOffer then
            local function Guaranteed(candidates, kind)
                if #candidates == 0 then return end
                local id = candidates[GetRandomInt(1, #candidates)]
                result[#result + 1] = id
                build.choiceKinds[#result] = kind
                for i, value in ipairs(pool) do if value == id then table.remove(pool, i); break end end
            end
            Guaranteed(upgrades, "upgrade")
            Guaranteed(fresh, "new")
        end
        while #result < 3 and #pool > 0 do result[#result + 1] = table.remove(pool, GetRandomInt(1, #pool)) end
        return result
    end
    local function RerollPool(build, offers, index)
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > 3
            or offers == nil or offers[index] == nil or offers[index] == "recovery" then return {} end
        local excluded, pool = {}, {}
        -- Keep the other cards, and never replace a card with itself.
        for _, id in ipairs(offers) do excluded[id] = true end
        for _, id in ipairs(order) do
            local kind = build.choiceKinds and build.choiceKinds[index]
            local level = SurvivorAugments.Level(build, id)
            if not excluded[id] and SurvivorAugments.CanChoose(id, build)
                and (not kind or catalog[id].kind ~= "evolution" and (kind == "new" and level == 0 or kind == "upgrade" and level > 0)) then
                pool[#pool + 1] = id
            end
        end
        return pool
    end
    function SurvivorAugments.CanReroll(build, offers, index)
        return #RerollPool(build, offers, index) > 0
    end
    function SurvivorAugments.Reroll(build, offers, index)
        local pool = RerollPool(build, offers, index)
        if #pool == 0 then return false end
        offers[index] = pool[GetRandomInt(1, #pool)]
        return true
    end
    function SurvivorAugments.CanExclude(build, offers, index)
        local id = offers and offers[index]
        return build.excludesRemaining > 0 and id ~= nil and id ~= "recovery"
            and (catalog[id].kind == "evolution" or SurvivorAugments.Level(build, id) == 0)
    end
    function SurvivorAugments.Exclude(build, offers, index)
        if not SurvivorAugments.CanExclude(build, offers, index) then return false end
        build.excluded[offers[index]] = true
        build.excludesRemaining = build.excludesRemaining - 1
        if not SurvivorAugments.Reroll(build, offers, index) then
            -- Fall back only when exclusion exhausts this card's category.
            if build.choiceKinds then build.choiceKinds[index] = nil end
            if not SurvivorAugments.Reroll(build, offers, index) then
                table.remove(offers, index)
                if build.choiceKinds then
                    for i = index, 3 do build.choiceKinds[i] = build.choiceKinds[i + 1] end
                end
            end
        end
        if #offers == 0 then offers[1] = "recovery" end
        return true
    end
    function SurvivorAugments.ChoiceLabel(id, build)
        local entry, level = catalog[id], SurvivorAugments.Level(build, id)
        if entry.kind == "recovery" then return "남은 성장 후보 없음" end
        if entry.kind == "evolution" then return "|cffffcc00" .. catalog[entry.weapon].name .. " 진화 · 택 1|r" end
        local kind = entry.kind == "weapon" and "무기" or "장신구"
        if level == 0 then return "|cff80ff80신규 " .. kind .. " · Lv.1|r" end
        return "|cffffdd7d" .. kind .. " 강화 · Lv." .. level .. " → " .. (level + 1) .. "|r"
    end
    local function Delta(label, before, after, decimals, suffix, relative)
        decimals, suffix = decimals or 0, suffix or ""
        -- Preserve small real changes instead of rounding both sides to the same value.
        while decimals < 4 and string.format("%." .. decimals .. "f", before) == string.format("%." .. decimals .. "f", after)
            and before ~= after do decimals = decimals + 1 end
        local change = relative and before > 0 and string.format(" (%+.1f%%)", (after / before - 1) * 100) or ""
        change = change:gsub("%.0%%", "%%")
        return label .. " " .. StatNumber(before, decimals) .. suffix .. " → |cff80ff80"
            .. StatNumber(after, decimals) .. suffix .. change .. "|r"
    end
    function SurvivorAugments.Preview(id, build)
        if id == "recovery" then return "생명력 30% 회복\n무기·장신구 슬롯을 사용하지 않습니다." end
        local entry = catalog[id]
        if entry.kind == "evolution" then return "진화 선택 후 변경 불가" end
        if id == "multicast" then
            local level, lines = SurvivorAugments.Level(build, id) + 1, {}
            if build.stats.multiCount ~= multiCounts[level] then
                lines[#lines + 1] = Delta("추가 공격", build.stats.multiCount, multiCounts[level], 0, "회")
            end
            if build.stats.multiDamage ~= multiDamage[level] then
                lines[#lines + 1] = Delta("추가 공격 피해", build.stats.multiDamage * 100, multiDamage[level] * 100, 0, "%")
            end
            return table.concat(lines, "\n")
        end
        if id == "haste" then
            local level = SurvivorAugments.Level(build, id)
            return Delta(entry.statName, (1 / (1 + level * entry.amount) - 1) * 100,
                (1 / (1 + (level + 1) * entry.amount) - 1) * 100, 1, "%")
        end
        if entry.kind == "trinket" then
            local amount = entry.amount * (entry.unit and 1 or 100)
            local before = SurvivorAugments.Level(build, id) * amount
            return Delta(entry.statName, before, before + amount, 0, entry.unit or "%")
                .. (id == "velocity" and not SurvivorAugments.HasProjectileWeapon(build)
                    and "\n|cffffcc00현재 적용 무기 없음|r" or "")
        end
        local preview = {levels = {}, equipmentBonuses = build.equipmentBonuses,
            talentTotals = build.talentTotals, evolutions = build.evolutions}
        for key, value in pairs(build.levels) do preview.levels[key] = value end
        local level = SurvivorAugments.Level(build, id)
        preview.levels[id] = level + 1
        local old, new = WeaponRows(id, entry, build.stats), WeaponRows(id, entry, Calculate(preview))
        local before, lines = {}, {}
        for _, row in ipairs(old) do before[row[1]] = row[2] end
        -- First acquisition shows core performance; existing weapons show only real differences.
        local core = { ["피해"] = true, ["투사체 수"] = true, ["최대 대상"] = true,
            ["최대 관통"] = true, ["약병 수"] = true, ["낙뢰 수"] = true, ["소환 수"] = true,
            ["쿨다운"] = true }
        for _, row in ipairs(new) do
            local label, value, decimals, suffix = row[1], row[2], row[3] or 0, row[4] or ""
            if label == "피해" then
                suffix = ""
                label = SurvivorConfig.weaponEngines[SurvivorConfig.weapons[id].engine].damageLabel or label
            end
            if level == 0 then
                if core[row[1]] and type(value) == "number" and value > 0 then
                    lines[#lines + 1] = label .. " " .. StatNumber(value, decimals) .. suffix
                end
            else
                local previous = before[row[1]]
                if type(value) == "number" then
                    previous = previous or 0
                    if math.abs(value - previous) > 0.0000001 then
                        lines[#lines + 1] = Delta(label, previous, value, decimals, suffix, row[1] == "피해")
                    end
                elseif value ~= previous then
                    lines[#lines + 1] = label .. " " .. tostring(previous or "없음") .. " → |cff80ff80" .. value .. "|r"
                end
            end
        end
        return #lines > 0 and table.concat(lines, "\n") or "현재 적용 수치 변화 없음"
    end
    function SurvivorAugments.Apply(id, build, hero)
        if id == "recovery" then
            for _, candidate in ipairs(order) do
                assert(not SurvivorAugments.CanChoose(candidate, build), "Recovery only after all available growth ends")
            end
            SetWidgetLife(hero, math.min(BlzGetUnitMaxHP(hero), GetWidgetLife(hero) + BlzGetUnitMaxHP(hero) * 0.30))
            return
        end
        assert(SurvivorAugments.CanChoose(id, build), "Unavailable growth choice")
        if catalog[id].kind == "evolution" then
            build.evolutions[catalog[id].weapon] = id
            SurvivorAugments.Recalculate(build, hero)
            return
        end
        if SurvivorAugments.Level(build, id) == 0 then
            local list = catalog[id].kind == "weapon" and build.weapons or build.trinkets
            list[#list + 1] = id
        end
        build.levels[id] = SurvivorAugments.Level(build, id) + 1
        SurvivorAugments.Recalculate(build, hero)
    end

    -- The drop/equipment system submits a COMPLETE snapshot keyed by stable source ID.
    -- Example: { ["slot:ring1"] = {all = {damagePct = 0.10}},
    --            ["set:fire:2"] = {firebolt = {extraProjectiles = 1}} }
    -- Set bonuses can target one skill without granting an unowned weapon.
    -- Replacing with {} removes all gear bonuses; repeating a snapshot never stacks it.
    function SurvivorAugments.SetEquipmentBonuses(build, sources, hero)
        local snapshot = {}
        for sourceId, source in pairs(sources) do
            assert(type(sourceId) == "string" and type(source) == "table", "Invalid equipment source")
            local copy = {}
            for scope, modifiers in pairs(source) do
                assert(bonusKeys[scope] ~= nil, "Unknown bonus scope")
                assert(type(modifiers) == "table", "Invalid modifier list")
                copy[scope] = {}
                for key, value in pairs(modifiers) do
                    assert(bonusKeys[scope][key] and type(value) == "number" and value == value and math.abs(value) < math.huge, "Invalid equipment modifier")
                    copy[scope][key] = value
                end
            end
            snapshot[sourceId] = copy
        end
        local totals = EquipmentTotals(snapshot)
        local previous = build.equipmentTotals or EquipmentTotals(build.equipmentBonuses)
        local function Equal(a, b)
            for scope, modifiers in pairs(a) do
                for key, value in pairs(modifiers) do
                    if math.abs(value - (b[scope] and b[scope][key] or 0)) > 0.000000000001 then return false end
                end
            end
            return true
        end
        build.equipmentBonuses = snapshot
        if Equal(totals, previous) and Equal(previous, totals) then
            build.equipmentTotals = previous
            if hero ~= nil and build.appliedHero ~= hero then ApplyHeroStats(build, hero) end
            return false
        end
        build.equipmentTotals = totals
        SurvivorAugments.Recalculate(build, hero)
        return true
    end
end
