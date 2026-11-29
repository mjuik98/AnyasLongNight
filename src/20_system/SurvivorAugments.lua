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
    -- A status hero's gear (SurvivorConfig.heroes[id].statusEffects) may also add poison
    -- stacks or reaction damage to one weapon.
    for id, weapon in pairs(SurvivorConfig.weapons) do
        if SurvivorConfig.heroes[weapon.hero].statusEffects then bonusKeys[id].poison, bonusKeys[id].reactionPct = true, true end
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
        local derived = SurvivorStats.Calculate(build)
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
        return SurvivorStats.Calculate({levels = build.levels, equipmentBonuses = sources, evolutions = build.evolutions, talentTotals = build.talentTotals})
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
        -- A projectile-only trinket needs a projectile weapon now or one this build can still take.
        if entry.projectileOnly and not SurvivorAugments.HasProjectileWeapon(build) then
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
    function SurvivorAugments.Apply(id, build, hero)
        local entry = catalog[id]
        if entry and entry.kind == "recovery" then
            for _, candidate in ipairs(order) do
                assert(not SurvivorAugments.CanChoose(candidate, build), "Recovery only after all available growth ends")
            end
            SetWidgetLife(hero, math.min(BlzGetUnitMaxHP(hero), GetWidgetLife(hero) + BlzGetUnitMaxHP(hero) * entry.heal))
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
        local totals = SurvivorStats.EquipmentTotals(snapshot)
        local previous = build.equipmentTotals or SurvivorStats.EquipmentTotals(build.equipmentBonuses)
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
