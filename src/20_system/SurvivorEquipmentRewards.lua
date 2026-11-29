-- Gear drops and reward offers: the stage's rarity roll, weights toward the current build
-- and unfinished sets, risk-chest offers, and the first boss card ranked by the real
-- derived stats it would change. The run's gear state stays in SurvivorEquipment, which
-- this module reads through RewardState and HeldGear; it never touches items itself.
SurvivorEquipmentRewards = {}
do
    -- The runtime catalog and sets, completed by SurvivorEquipment at load.
    local catalog, sets = SurvivorEquipmentData.catalog, SurvivorEquipmentData.sets
    local Get = SurvivorEquipment.Get
    local function Build() return (SurvivorEquipment.RewardState()) end
    local function RollRarity(elite, bossReward)
        local _, stage = SurvivorEquipment.RewardState()
        local roll = GetRandomInt(1, 100)
        if bossReward then return roll <= 25 + 10 * (stage - 1) and "epic" or "rare" end
        if elite then return roll <= 10 + 5 * (stage - 1) and "epic" or "rare" end
        if roll <= 2 + 2 * (stage - 1) then return "epic" end
        if roll <= 20 + 10 * (stage - 1) then return "rare" end
        return "common"
    end
    -- Drops and rewards come from shared gear plus the current hero's own gear.
    local function ForHero(entry)
        local build = Build()
        return entry.hero == nil or entry.hero == (build and build.hero or SurvivorConfig.defaultHero)
    end
    function SurvivorEquipmentRewards.ForHero(id) return Get(id) ~= nil and ForHero(Get(id)) end
    -- The gear supports a weapon the build owns (its own bonus or its set's school).
    function SurvivorEquipmentRewards.FitsBuild(id)
        local entry, build = Get(id), Build()
        if not entry or not build then return false end
        for _, weapon in ipairs(build.weapons) do
            if entry.bonuses[weapon] then return true end
            if entry.set then
                for _, member in ipairs(sets[entry.set].weapons) do if member == weapon then return true end end
            end
        end
        return false
    end
    local FitsBuild = SurvivorEquipmentRewards.FitsBuild
    -- Fitting gear weighs three times; a missing piece of a set already being worn twice more.
    local function WeightedChoice(pool)
        local _, _, equippedIds = SurvivorEquipment.RewardState()
        local total, weights = 0, {}
        for i, value in ipairs(pool) do
            local entry = type(value) == "number" and catalog[value] or Get(value)
            local weight = FitsBuild(entry.id) and 3 or 1
            if entry.set and not equippedIds[entry.id] then
                local count = 0
                for _, piece in ipairs(sets[entry.set].pieces) do if equippedIds[piece] then count = count + 1 end end
                local tiers = sets[entry.set].tiers
                if count > 0 and count < tiers[#tiers].count then weight = weight * 2 end
            end
            total, weights[i] = total + weight, weight
        end
        local roll = GetRandomInt(1, total)
        for i, weight in ipairs(weights) do
            roll = roll - weight
            if roll <= 0 then return pool[i] end
        end
    end
    local function RollIndex(elite, bossReward, excluded, relevant)
        local rarity, candidates = RollRarity(elite, bossReward), {}
        for i, entry in ipairs(catalog) do
            if entry.rarity == rarity and ForHero(entry) and not (excluded and excluded[entry.id])
                and (not relevant or FitsBuild(entry.id)) then candidates[#candidates + 1] = i end
        end
        -- A guaranteed related choice stays rare or better even if a tier has no match.
        if relevant and #candidates == 0 then
            for i, entry in ipairs(catalog) do
                if entry.rarity ~= "common" and ForHero(entry) and not (excluded and excluded[entry.id])
                    and FitsBuild(entry.id) then candidates[#candidates + 1] = i end
            end
        end
        assert(#candidates > 0, "Empty equipment rarity pool")
        return WeightedChoice(candidates)
    end
    -- A floor drop's catalog index (elites roll rare or better).
    function SurvivorEquipmentRewards.RollDrop(elite) return RollIndex(elite, false) end
    -- Pure previews never equip items or mutate the hero/build.
    local function PreviewBonuses(entries)
        local bonuses, counts, seen = {}, {}, {}
        local function Add(source)
            for scope, values in pairs(source) do
                bonuses[scope] = bonuses[scope] or {}
                for key, value in pairs(values) do bonuses[scope][key] = (bonuses[scope][key] or 0) + value end
            end
        end
        for _, entry in ipairs(entries) do
            Add(entry.bonuses)
            if entry.set and not seen[entry.id] then counts[entry.set] = (counts[entry.set] or 0) + 1 end
            seen[entry.id] = true
        end
        for id, set in pairs(sets) do
            for _, tier in ipairs(set.tiers) do if (counts[id] or 0) >= tier.count then Add(tier.bonuses) end end
        end
        return bonuses, counts
    end
    -- Rank only the first boss card, after the existing rarity roll. Compare pure
    -- derived stats so cooldown caps and evolution conversions match real combat.
    -- The stats a boss reward should improve: hero vitals, then each owned weapon's
    -- engine rewardFields (SurvivorConfig.weaponEngines); "-" marks a field where lower is better.
    local function RewardValues(stats)
        local values = {stats.equipmentLife, stats.moveSpeed, stats.regeneration}
        for _, weapon in ipairs(Build().weapons) do
            local source = stats.weapons[weapon]
            for _, field in ipairs(SurvivorConfig.weaponEngines[SurvivorConfig.weapons[weapon].engine].rewardFields) do
                local lower = field:sub(1, 1) == "-"
                local value = source[lower and field:sub(2) or field] or 0
                values[#values + 1] = lower and -value or value
            end
        end
        return values
    end
    local function HelpfulBossIndex()
        local build = Build()
        local rarity, pool = RollRarity(false, true), {}
        for index, entry in ipairs(catalog) do
            if entry.rarity == rarity and ForHero(entry) and FitsBuild(entry.id) then pool[#pool + 1] = index end
        end
        if #pool == 0 then
            for index, entry in ipairs(catalog) do
                if entry.rarity ~= "common" and ForHero(entry) and FitsBuild(entry.id) then pool[#pool + 1] = index end
            end
        end
        assert(#pool > 0, "Empty related boss reward pool")
        local held, entries = SurvivorEquipment.HeldGear()
        local beforeBonuses, beforeCounts = PreviewBonuses(entries)
        local before = RewardValues(SurvivorAugments.PreviewEquipment(build, {reward = beforeBonuses}))
        local best, choices = -1, {}
        for _, index in ipairs(pool) do
            local candidate, positions = catalog[index], {}
            for i, entry in ipairs(entries) do if entry.slot == candidate.slot then positions[#positions + 1] = i end end
            if #positions < (candidate.slot == "Ring" and 2 or 1) then positions[#positions + 1] = #entries + 1 end
            local priority = 0
            for _, position in ipairs(positions) do
                local afterEntries = {}
                for i, entry in ipairs(entries) do afterEntries[i] = entry end
                afterEntries[position] = candidate
                local afterBonuses, afterCounts = PreviewBonuses(afterEntries)
                local after = RewardValues(SurvivorAugments.PreviewEquipment(build, {reward = afterBonuses}))
                local improves, loses, activates, breaksSet = false, false, false, false
                for i, value in ipairs(after) do
                    if value > before[i] + 0.0001 then improves = true end
                    if value < before[i] - 0.0001 then loses = true end
                end
                for setId, set in pairs(sets) do
                    for _, tier in ipairs(set.tiers) do
                        local was, nextActive = (beforeCounts[setId] or 0) >= tier.count, (afterCounts[setId] or 0) >= tier.count
                        if was and not nextActive then breaksSet = true end
                        if not was and nextActive and setId == candidate.set then activates = true end
                    end
                end
                local tiers = candidate.set and sets[candidate.set].tiers
                local missing = tiers and (beforeCounts[candidate.set] or 0) > 0
                    and (beforeCounts[candidate.set] or 0) < tiers[#tiers].count
                    and (afterCounts[candidate.set] or 0) > (beforeCounts[candidate.set] or 0)
                local rank = 0
                if not breaksSet then
                    if activates and not loses then rank = 5
                    elseif improves and not loses then rank = missing and 4 or 3
                    elseif missing then rank = 2
                    elseif improves then rank = 1 end
                end
                priority = math.max(priority, rank)
            end
            -- Prefer a new useful item, then a useful second copy (e.g. a ring),
            -- before an unowned item that offers no improvement to this build.
            local score = priority > 0 and (held[candidate.id] and 10 or 20) + priority or (held[candidate.id] and 0 or 1)
            if score > best then best, choices = score, {index}
            elseif score == best then choices[#choices + 1] = index end
        end
        return choices[GetRandomInt(1, #choices)]
    end
    function SurvivorEquipmentRewards.RollBossReward()
        local offers, excluded = {}, {}
        for i = 1, 3 do
            local entry = catalog[i == 1 and Build() ~= nil and HelpfulBossIndex() or RollIndex(false, true, excluded)]
            offers[i], excluded[entry.id] = entry.id, true
        end
        return offers
    end
    function SurvivorEquipmentRewards.RollRiskReward()
        local _, stage = SurvivorEquipment.RewardState()
        local offers, used = {}, {}
        for slot = 1, 3 do
            local chance = SurvivorConfig.encounters[stage].riskReward.epicChance
            local tier = chance >= 100 and "epic" or (GetRandomInt(1, 100) <= chance and "epic" or "rare")
            local pool = {}
            for _, entry in ipairs(catalog) do
                if entry.rarity == tier and ForHero(entry) and not used[entry.id]
                    and (slot ~= 1 or FitsBuild(entry.id)) then pool[#pool + 1] = entry.id end
            end
            if #pool == 0 then
                for _, entry in ipairs(catalog) do
                    if entry.rarity == tier and ForHero(entry) and not used[entry.id] then pool[#pool + 1] = entry.id end
                end
            end
            assert(#pool > 0, "Missing risk reward candidates")
            local id = WeightedChoice(pool)
            offers[slot], used[id] = id, true
        end
        return offers
    end
end
