-- Real expanded-bag items and native equipment slots are the source of truth.
-- The catalog literals live in SurvivorEquipmentData; this module completes and owns them.
-- Equipment Type (iequ) verified against A1P4K4's WC3 3.0 example map:
-- https://www.hiveworkshop.com/threads/reforged-3-0-new-equipment-stats-and-talent-system.374193/
SurvivorEquipment = {}
do
    local data = SurvivorEquipmentData
    local catalog, rarities, setOrder, sets, parts = data.catalog, data.rarities, data.setOrder, data.sets, data.parts
    -- A set's school (element or attack tag) decides its weapons. A set with a combat effect
    -- takes the school from SurvivorConfig.setEffects, the one source combat also reads.
    -- Element sets list their weapons in growth-card order, tag sets in cast order.
    for id, set in pairs(sets) do
        local effect = SurvivorConfig.setEffects[id]
        if effect then
            assert(not set.element and not set.tag, "Set " .. id .. " takes its school from SurvivorConfig.setEffects")
            set.element, set.tag = effect.element, effect.tag
        end
        assert((set.element ~= nil) ~= (set.tag ~= nil), "Set " .. id .. " needs one element or tag")
        set.weapons = {}
        for _, weapon in ipairs(set.tag and SurvivorConfig.weaponOrder or SurvivorAugments.GrowthOrder()) do
            if SurvivorConfig.SetMember(set, weapon) then set.weapons[#set.weapons + 1] = weapon end
        end
        assert(#set.weapons > 0, "Set " .. id .. " has no weapons")
    end
    -- Single gear names its hero (none = shared) and rarity (default common). A set that
    -- lists an entry in its existing pieces takes it over below: name, set, rarity, hero, flavor.
    local existingById = {}
    for _, entry in ipairs(catalog) do
        entry.rarity = entry.rarity or "common"
        existingById[entry.id] = entry
    end
    for _, id in ipairs(setOrder) do
        local set = sets[id]
        set.pieces = {}
        for _, weapon in ipairs(set.weapons) do
            set.tiers[1].bonuses[weapon] = assert(set.firstBonus, "Set " .. id .. " needs a tier-1 firstBonus")
        end
        for i, part in ipairs(parts) do
            local entry = existingById[set.existing[part.key]]
            if not entry then
                local bonuses = {}
                if part.specialized then
                    for _, weapon in ipairs(set.weapons) do bonuses[weapon] = {[part.stat] = part.value} end
                    if part.slot == "Trinket" then bonuses.all = {maxLife = 100} end
                else bonuses.all = {[part.stat] = part.value} end
                entry = {id = set.code .. string.format("%02d", i), base = part.base, slot = part.slot,
                    name = set.prefix .. " " .. part.name, icon = "ReplaceableTextures\\CommandButtons\\" .. part.icon,
                    description = set.tag and part.text:gsub("소속 세트 계열", "소속 세트 태그") or part.text, bonuses = bonuses}
                catalog[#catalog + 1] = entry
            end
            entry.name, entry.flavor = set.prefix .. " " .. part.name, set.flavor
            entry.set, entry.rarity, entry.hero = id, part.rarity, set.hero or (not set.shared and "anya" or nil)
            set.pieces[#set.pieces + 1] = entry.id
        end
    end
    -- Keyed by each set's first weapon; set tier texts already use these element words.
    -- Set cards tag the school of the set's first weapon (SurvivorConfig.elements).
    local function ElementTag(weapon) return SurvivorAugments.ElementTag(SurvivorConfig.weapons[weapon].element, true) end
    local slotNames = {Head = "머리", Chest = "가슴", Gloves = "장갑", Boots = "신발",
        Trinket = "장신구", Ring = "반지", Primary = "무기", Offhand = "보조 무기"}
    local byType, byId = {}, {}
    for _, entry in ipairs(catalog) do byType[FourCC(entry.id)], byId[entry.id] = entry, entry end
    -- Everything one run owns lives in this table: Init fills a fresh NewRun() and
    -- Cleanup swaps in another before any native removal, so a new field needs no
    -- second reset list.
    local function NewRun()
        return {
            hero = nil, build = nil, eventTrigger = nil,
            -- Injected by the run owner so this system layer never calls up into the UI.
            notify = function() end,
            -- Item handle -> ground/reward record, and the last observed native snapshot.
            owned = {}, lastSlots = {}, lastBag = {}, lastBagCapacity = nil, lastPendingCount = nil,
            dryKills = 0, bonusesDirty = true, allTooltipsDirty = true,
            -- Equipped catalog ids, set descriptions for them, and tooltip writes per item.
            equippedIds = {}, descriptionCache = {}, tooltipDirty = {}, tooltipCache = setmetatable({}, {__mode = "k"}),
            currentStage = 1, pickupMode = 1, locked = {},
        }
    end
    local run = NewRun()
    -- Map-lifetime: the UI revision only grows, so a cached render never matches a new run.
    local uiRevision = 0
    local HelpfulBossIndex
    local pickupNames = {"전체", "희귀 이상", "영웅만", "끔"}
    local rarityRank = {common = 1, rare = 2, epic = 3}
    local function TouchUI() uiRevision = uiRevision + 1 end

    function SurvivorEquipment.PickupMode() return pickupNames[run.pickupMode] end
    function SurvivorEquipment.CyclePickup()
        if run.hero then run.pickupMode = run.pickupMode % #pickupNames + 1; TouchUI() end
    end

    -- Regression fixtures enumerate the runtime catalog through this API.
    function SurvivorEquipment.Catalog() return catalog end
    function SurvivorEquipment.Get(id) return byId[id] end
    function SurvivorEquipment.Name(id)
        local entry = assert(byId[id], "Unknown gear")
        return rarities[entry.rarity].color .. entry.name .. "|r"
    end
    function SurvivorEquipment.SetStage(index) run.currentStage = index end
    function SurvivorEquipment.Summary(id)
        local entry = assert(byId[id], "Unknown gear")
        local rarity = rarities[entry.rarity]
        local set = sets[entry.set]
        local thresholds, linked = {}, {}
        if set then
            for _, tier in ipairs(set.tiers) do thresholds[#thresholds + 1] = tier.count .. "개" end
            -- Name the set's element and weapons so a new player can see what it supports.
            for _, weapon in ipairs(set.weapons) do
                if not run.build or SurvivorConfig.weapons[weapon].hero == run.build.hero then
                    local name = SurvivorAugments.Get(weapon).name
                    linked[#linked + 1] = run.build and SurvivorAugments.Level(run.build, weapon) > 0 and "|cff80ff80" .. name .. "|r" or name
                end
            end
        end
        return rarity.color .. rarity.name .. "|r · " .. slotNames[entry.slot],
            set and ((set.tag and SurvivorAugments.AttackTag(set.tag) or ElementTag(set.weapons[1])) .. " " .. set.name .. "\n" .. table.concat(thresholds, "·") .. " 세트 효과\n"
                .. "연계: " .. table.concat(linked, "·")) or "단품 장비 · 세트 없음"
    end
    local function RollRarity(elite, bossReward)
        local roll = GetRandomInt(1, 100)
        if bossReward then return roll <= 25 + 10 * (run.currentStage - 1) and "epic" or "rare" end
        if elite then return roll <= 10 + 5 * (run.currentStage - 1) and "epic" or "rare" end
        if roll <= 2 + 2 * (run.currentStage - 1) then return "epic" end
        if roll <= 20 + 10 * (run.currentStage - 1) then return "rare" end
        return "common"
    end
    -- Drops and rewards come from shared gear plus the current hero's own gear.
    local function ForHero(entry)
        return entry.hero == nil or entry.hero == (run.build and run.build.hero or SurvivorConfig.defaultHero)
    end
    SurvivorEquipment.ForHero = function(id) return byId[id] ~= nil and ForHero(byId[id]) end
    function SurvivorEquipment.FitsBuild(id)
        local entry = byId[id]
        if not entry or not run.build then return false end
        for _, weapon in ipairs(run.build.weapons) do
            if entry.bonuses[weapon] then return true end
            if entry.set then
                for _, member in ipairs(sets[entry.set].weapons) do if member == weapon then return true end end
            end
        end
        return false
    end
    local function WeightedChoice(pool)
        local total, weights = 0, {}
        for i, value in ipairs(pool) do
            local entry = type(value) == "number" and catalog[value] or byId[value]
            local weight = SurvivorEquipment.FitsBuild(entry.id) and 3 or 1
            if entry.set and not run.equippedIds[entry.id] then
                local count = 0
                for _, piece in ipairs(sets[entry.set].pieces) do if run.equippedIds[piece] then count = count + 1 end end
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
                and (not relevant or SurvivorEquipment.FitsBuild(entry.id)) then candidates[#candidates + 1] = i end
        end
        -- A guaranteed related choice stays rare or better even if a tier has no match.
        if relevant and #candidates == 0 then
            for i, entry in ipairs(catalog) do
                if entry.rarity ~= "common" and ForHero(entry) and not (excluded and excluded[entry.id])
                    and SurvivorEquipment.FitsBuild(entry.id) then candidates[#candidates + 1] = i end
            end
        end
        assert(#candidates > 0, "Empty equipment rarity pool")
        return WeightedChoice(candidates)
    end
    function SurvivorEquipment.RollBossReward()
        local offers, excluded = {}, {}
        for i = 1, 3 do
            local entry = catalog[i == 1 and run.build ~= nil and HelpfulBossIndex() or RollIndex(false, true, excluded)]
            offers[i], excluded[entry.id] = entry.id, true
        end
        return offers
    end
    function SurvivorEquipment.RollRiskReward()
        local offers, used = {}, {}
        for slot = 1, 3 do
            local chance = SurvivorConfig.encounters[run.currentStage].riskReward.epicChance
            local tier = chance >= 100 and "epic" or (GetRandomInt(1, 100) <= chance and "epic" or "rare")
            local pool = {}
            for _, entry in ipairs(catalog) do
                if entry.rarity == tier and ForHero(entry) and not used[entry.id]
                    and (slot ~= 1 or SurvivorEquipment.FitsBuild(entry.id)) then pool[#pool + 1] = entry.id end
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

    local function Entry(item)
        return item ~= nil and byType[GetItemTypeId(item)] or nil
    end
    local function ReadSlots()
        local slots = {}
        for i = 0, 8 do slots[i + 1] = UnitItemInEquipmentSlot(run.hero, ConvertLoadoutSlot(i)) end
        return slots
    end
    local function ReadBag()
        local bag, count, capacity = {}, 0, UnitExtendedInventorySize(run.hero)
        for i = 0, capacity - 1 do
            local item = UnitItemInBagSlot(run.hero, i)
            bag[i + 1] = item
            if item ~= nil then count = count + 1 end
        end
        return bag, count, capacity
    end
    local function ObserveBag(bag, capacity)
        local changed = capacity ~= run.lastBagCapacity
        for i = 1, math.max(capacity, run.lastBagCapacity or 0) do
            if bag[i] ~= run.lastBag[i] then
                changed = true
                if bag[i] ~= nil then run.tooltipDirty[bag[i]] = true end
            end
        end
        run.lastBag, run.lastBagCapacity = bag, capacity
        if changed then TouchUI() end
        return changed
    end
    local function ObservePendingRewards(bag, capacity, slots)
        local bagged, equipped, pending = nil, nil, 0
        for item, record in pairs(run.owned) do
            if record.pendingReward and SurvivorUtil.ItemExists(item) then
                if not bagged then
                    bagged = {}
                    for i = 1, capacity do if bag[i] then bagged[bag[i]] = true end end
                end
                if not bagged[item] then
                    if not equipped then
                        equipped = {}
                        slots = slots or ReadSlots()
                        for i = 1, 9 do if slots[i] then equipped[slots[i]] = true end end
                    end
                    if not equipped[item] then pending = pending + 1 end
                end
            end
        end
        if pending ~= run.lastPendingCount then run.lastPendingCount = pending; TouchUI(); return true end
        return false
    end
    function SurvivorEquipment.UIRevision()
        if run.hero then
            local bag, _, capacity = ReadBag()
            ObserveBag(bag, capacity)
            ObservePendingRewards(bag, capacity)
        end
        return uiRevision
    end
    local function ReadInventory()
        local bag, count, capacity = ReadBag()
        local inventory = {slots = ReadSlots(), bag = bag, count = count, capacity = capacity,
            bagged = {}, equipped = {}, copies = {}}
        local seen = {}
        local function Add(item)
            if not item or seen[item] then return end
            seen[item] = true
            local entry = Entry(item)
            if entry then inventory.copies[entry.id] = (inventory.copies[entry.id] or 0) + 1 end
        end
        for i = 1, 9 do local item = inventory.slots[i]; if item then inventory.equipped[item] = true; Add(item) end end
        for i = 1, capacity do local item = bag[i]; if item then inventory.bagged[item] = true; Add(item) end end
        for i = 0, UnitInventorySize(run.hero) - 1 do Add(UnitItemInSlot(run.hero, i)) end
        return inventory
    end
    local function Sources(slots)
        local sources, equipped, seen = {}, {}, {}
        for i = 1, 9 do
            local item = slots[i]
            local entry = Entry(item)
            if entry and not seen[item] then
                seen[item] = true
                sources["slot:" .. i] = entry.bonuses
                equipped[entry.id] = true
            end
        end
        for id, set in pairs(sets) do
            local count = 0
            for _, piece in ipairs(set.pieces) do if equipped[piece] then count = count + 1 end end
            for _, tier in ipairs(set.tiers) do
                if count >= tier.count then sources["set:" .. id .. ":" .. tier.count] = tier.bonuses end
            end
        end
        return sources, equipped
    end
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
    -- Shared by runtime tooltips and the object-data description. Only equipped gear counts.
    function SurvivorEquipment.Describe(id, equipped)
        local entry = byId[id]
        assert(entry ~= nil, "Unknown equipment description: " .. tostring(id))
        equipped = equipped or {}
        local rarity = rarities[entry.rarity]
        local lines = {rarity.color .. rarity.name .. " 장비|r", "|cffffcc00장착 부위: " .. slotNames[entry.slot] .. "|r", entry.description}
        local set = sets[entry.set]
        if set then
            local count = 0
            for _, piece in ipairs(set.pieces) do if equipped[piece] then count = count + 1 end end
            lines[#lines + 1] = ""
            lines[#lines + 1] = string.format("|cffffcc00<%s> %d/%d 장착|r", set.name, count, #set.pieces)
            for _, piece in ipairs(set.pieces) do
                lines[#lines + 1] = (equipped[piece] and "|cff80ff80[장착] " or "|cff888888[미장착] ") .. byId[piece].name .. "|r"
            end
            for _, tier in ipairs(set.tiers) do
                local active = count >= tier.count
                lines[#lines + 1] = (active and "|cff80ff80" or "|cff888888")
                    .. string.format("(%d) %s · %s|r", tier.count, tier.text, active and "활성" or "비활성")
            end
        end
        if entry.flavor then lines[#lines + 1] = "|cffaaaaaa" .. entry.flavor .. "|r" end
        return table.concat(lines, "|n")
    end
    local function RefreshTooltip(item, equipped)
        local entry = Entry(item)
        if not entry then return end
        local text = run.descriptionCache[entry.id]
        if not text then text = SurvivorEquipment.Describe(entry.id, equipped); run.descriptionCache[entry.id] = text end
        if run.owned[item] and run.owned[item].pendingReward then
            text = "|cffffcc00미수령 보상 · 이번 도전 중 자동 소멸 없음|r|n" .. text
        end
        if run.locked[item] then text = "|cffffcc00[보관 잠금] 일괄 정리 제외|r|n" .. text end
        if run.tooltipCache[item] == text then return end
        local name = SurvivorEquipment.Name(entry.id)
        BlzSetItemName(item, name)
        BlzSetItemTooltip(item, name)
        BlzSetItemDescription(item, text)
        BlzSetItemExtendedTooltip(item, text)
        run.tooltipCache[item] = text
        SurvivorMetrics.Count("equipment.tooltipWrites")
    end
    local function BagCount()
        local _, count, capacity = ReadBag()
        return count, capacity
    end
    function SurvivorEquipment.BagCount() if not run.hero then return 0, 0 end; return BagCount() end
    local function HeldItems()
        local list, seen = {}, {}
        local function Add(item)
            if item and not seen[item] and Entry(item) then list[#list + 1], seen[item] = item, true end
        end
        for i = 0, 8 do Add(UnitItemInEquipmentSlot(run.hero, ConvertLoadoutSlot(i))) end
        for i = 0, UnitExtendedInventorySize(run.hero) - 1 do Add(UnitItemInBagSlot(run.hero, i)) end
        for i = 0, UnitInventorySize(run.hero) - 1 do Add(UnitItemInSlot(run.hero, i)) end
        return list
    end
    -- Rank only the first boss card, after the existing rarity roll. Compare pure
    -- derived stats so cooldown caps and evolution conversions match real combat.
    -- Compared fields per engine; "-" marks a field where lower is better.
    -- The stats a boss reward should improve: hero vitals, then each owned weapon's
    -- engine rewardFields (SurvivorConfig.weaponEngines).
    local function RewardValues(stats)
        local values = {stats.equipmentLife, stats.moveSpeed, stats.regeneration}
        for _, weapon in ipairs(run.build.weapons) do
            local source = stats.weapons[weapon]
            for _, field in ipairs(SurvivorConfig.weaponEngines[SurvivorConfig.weapons[weapon].engine].rewardFields) do
                local lower = field:sub(1, 1) == "-"
                local value = source[lower and field:sub(2) or field] or 0
                values[#values + 1] = lower and -value or value
            end
        end
        return values
    end
    HelpfulBossIndex = function()
        local rarity, pool = RollRarity(false, true), {}
        for index, entry in ipairs(catalog) do
            if entry.rarity == rarity and ForHero(entry) and SurvivorEquipment.FitsBuild(entry.id) then pool[#pool + 1] = index end
        end
        if #pool == 0 then
            for index, entry in ipairs(catalog) do
                if entry.rarity ~= "common" and ForHero(entry) and SurvivorEquipment.FitsBuild(entry.id) then pool[#pool + 1] = index end
            end
        end
        assert(#pool > 0, "Empty related boss reward pool")
        local held, entries = {}, {}
        for _, item in ipairs(HeldItems()) do held[Entry(item).id] = true end
        for item, record in pairs(run.owned) do
            if record.pendingReward and Entry(item) then held[Entry(item).id] = true end
        end
        for _, item in pairs(ReadSlots()) do
            local entry = Entry(item)
            if entry then entries[#entries + 1] = entry end
        end
        local beforeBonuses, beforeCounts = PreviewBonuses(entries)
        local before = RewardValues(SurvivorAugments.PreviewEquipment(run.build, {reward = beforeBonuses}))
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
                local after = RewardValues(SurvivorAugments.PreviewEquipment(run.build, {reward = afterBonuses}))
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
    function SurvivorEquipment.PendingRewardCount()
        local count = 0
        if not run.hero then return count end
        for item, record in pairs(run.owned) do
            if record.pendingReward and SurvivorUtil.ItemExists(item)
                and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item) then count = count + 1 end
        end
        return count
    end
    local function Received(item, record)
        if record.pendingReward then run.tooltipDirty[item] = true; TouchUI() end
        record.carried, record.restPickup, record.pendingReward = true, false, false
    end
    local function TryPickup(item, record, inventory)
        local carried, restPickup, pending, noAuto, reward = record.carried, record.restPickup,
            record.pendingReward, record.noAuto, record.reward
        if not UnitAddItem(run.hero, item) then
            -- Pickup events may fire before a rejected native insertion finishes.
            record.carried, record.restPickup, record.pendingReward, record.noAuto, record.reward =
                carried, restPickup, pending, noAuto, reward
            run.tooltipDirty[item] = true
            return false
        end
        Received(item, record)
        inventory.count = inventory.count + 1
        inventory.bagged[item], inventory.changed = true, true
        local entry = Entry(item)
        if entry then inventory.copies[entry.id] = (inventory.copies[entry.id] or 0) + 1 end
        return true
    end
    local function CollectPendingRewards(nearOnly, elapsed, inventory)
        if not run.hero then return end
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        for item, record in pairs(run.owned) do
            if record.pendingReward and SurvivorUtil.ItemExists(item) then
                if inventory.bagged[item] or inventory.equipped[item] then Received(item, record)
                elseif inventory.count < inventory.capacity and (not nearOnly or elapsed >= (record.retry or 0)) then
                    local dx, dy = GetItemX(item) - x, GetItemY(item) - y
                    if not nearOnly or dx * dx + dy * dy <= SurvivorConfig.equipmentPickupRadius ^ 2 then
                        record.retry = elapsed + 0.5
                        TryPickup(item, record, inventory)
                    end
                end
            end
        end
    end
    local function CanAutoPick(item, record, inventory)
        if record.noAuto then return false end
        -- A reward explicitly chosen by the player bypasses all auto-loot filters.
        if record.reward then return true end
        local entry = Entry(item)
        if not entry or run.pickupMode == 4 or rarityRank[entry.rarity] < run.pickupMode then return false end
        local copies = inventory.copies[entry.id] or 0
        return copies < (entry.slot == "Ring" and 2 or 1)
    end
    -- Read-only bag rows. Local renderers use this: ObserveBag changes shared
    -- revision/tooltip state, so it must run identically on every client.
    local function ListBag(observe)
        local list = {}
        if not run.hero then return list, 0, 0 end
        local bag, count, capacity = ReadBag()
        if observe then ObserveBag(bag, capacity) end
        for i = 1, capacity do
            local item = bag[i]
            local entry = Entry(item)
            if entry then list[#list + 1] = {item = item, id = entry.id, locked = run.locked[item] == true} end
        end
        return list, count, capacity
    end
    function SurvivorEquipment.BagEntries() return ListBag(true) end
    function SurvivorEquipment.ReadBagEntries() return ListBag(false) end
    function SurvivorEquipment.ToggleLock(item)
        if not run.hero or not Entry(item) or not UnitHasItemBagged(run.hero, item) then return false end
        run.locked[item] = not run.locked[item] or nil
        run.tooltipDirty[item] = true
        TouchUI()
        SurvivorEquipment.Reconcile()
        return true
    end
    -- Keep-family choices: the current hero's weapon elements in weapon order, then 공용.
    function SurvivorEquipment.CleanupFamilies()
        local heroId, families, seen = run.build and run.build.hero or SurvivorConfig.defaultHero, {}, {}
        for _, weapon in ipairs(SurvivorConfig.weaponOrder) do
            local profile = SurvivorConfig.weapons[weapon]
            if profile.hero == heroId and not seen[profile.element] then
                seen[profile.element] = true
                families[#families + 1] = profile.element
            end
        end
        families[#families + 1] = "공용"
        return families
    end
    -- Gear wording for a family (얼음 reads 냉기 on equipment).
    function SurvivorEquipment.FamilyLabel(family)
        local school = SurvivorConfig.elements[family]
        return school and school.label or family
    end
    function SurvivorEquipment.Family(id)
        local entry = assert(byId[id], "Unknown equipment family")
        -- Attack-tag sets serve both heroes' tagged weapons, whatever their element.
        if entry.set and sets[entry.set].shared then return "공용" end
        if entry.set then return SurvivorAugments.Get(sets[entry.set].weapons[1]).element end
        for scope in pairs(entry.bonuses) do
            if scope ~= "all" and scope ~= "set" then return SurvivorAugments.Get(scope).element end
        end
        return "공용"
    end
    function SurvivorEquipment.PreviewCleanup(kind, keepFamily)
        local result = {kind = kind, keepFamily = keepFamily, items = {}}
        local validFamily = false
        for _, name in ipairs(SurvivorEquipment.CleanupFamilies()) do if keepFamily == name then validFamily = true end end
        if not run.hero or (kind ~= "common" and kind ~= "duplicate" and kind ~= "family")
            or (kind == "family" and not validFamily) then return result end
        local kept = {}
        -- Protected copies count first, regardless of bag order.
        for _, item in ipairs(HeldItems()) do
            if run.locked[item] or not UnitHasItemBagged(run.hero, item) or UnitHasItemEquipped(run.hero, item) then
                local id = GetItemTypeId(item)
                kept[id] = (kept[id] or 0) + 1
            end
        end
        for _, row in ipairs(SurvivorEquipment.BagEntries()) do
            local item, entry = row.item, byId[row.id]
            if not run.locked[item] and not UnitHasItemEquipped(run.hero, item) then
                local id, remove = GetItemTypeId(item), kind == "common" and entry.rarity == "common"
                if kind == "duplicate" then
                    kept[id] = (kept[id] or 0) + 1
                    remove = kept[id] > (entry.slot == "Ring" and 2 or 1)
                end
                if kind == "family" then remove = SurvivorEquipment.Family(entry.id) ~= keepFamily end
                if remove then result.items[#result.items + 1] = item end
            end
        end
        return result
    end
    function SurvivorEquipment.ConfirmCleanup(preview)
        local state = RunSession.GetState()
        if not run.hero or not preview or RunSession.IsPending() or (state ~= "INVENTORY" and state ~= "STAGE_CLEAR") then return 0 end
        local allowed, removed = {}, 0
        for _, item in ipairs(SurvivorEquipment.PreviewCleanup(preview.kind, preview.keepFamily).items) do allowed[item] = true end
        -- Never delete newly arrived items or items equipped/locked since the preview.
        for _, item in ipairs(preview.items) do
            if allowed[item] and SurvivorUtil.ItemExists(item) then
                allowed[item], run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil, nil
                RemoveItem(item)
                -- Removing a carried item can raise a drop event that re-records the dead handle.
                run.owned[item], run.tooltipDirty[item] = nil, nil
                removed = removed + 1
            end
        end
        if removed > 0 then TouchUI() end
        SurvivorEquipment.Reconcile()
        return removed
    end
    function SurvivorEquipment.Reconcile(inventory)
        if run.hero == nil then return end
        local slots = inventory and inventory.slots or ReadSlots()
        local bag, _, capacity
        if inventory then bag, capacity = inventory.bag, inventory.capacity else bag, _, capacity = ReadBag() end
        local changed = ObserveBag(bag, capacity)
        for i = 1, 9 do
            if slots[i] ~= run.lastSlots[i] then
                run.bonusesDirty, changed = true, true
                if slots[i] ~= nil then run.tooltipDirty[slots[i]] = true end
            end
        end
        if run.bonusesDirty then
            local sources, equipped = Sources(slots)
            SurvivorAugments.SetEquipmentBonuses(run.build, sources, run.hero)
            local same = true
            for id in pairs(equipped) do if not run.equippedIds[id] then same = false end end
            for id in pairs(run.equippedIds) do if not equipped[id] then same = false end end
            if not same then
                run.equippedIds, run.descriptionCache, run.allTooltipsDirty = equipped, {}, true
            end
            run.lastSlots, run.bonusesDirty = slots, false
            TouchUI()
        end
        local seen = {}
        local function Refresh(item)
            if item and not seen[item] then
                seen[item] = true
                if SurvivorUtil.ItemExists(item) then RefreshTooltip(item, run.equippedIds) end
                run.tooltipDirty[item] = nil
            end
        end
        if run.allTooltipsDirty then
            for item in pairs(run.owned) do Refresh(item) end
            -- Gear granted by the editor or another system is observed without item events.
            for i = 1, 9 do Refresh(slots[i]) end
            for i = 1, capacity do Refresh(bag[i]) end
            run.allTooltipsDirty, changed = false, true
        else
            for item in pairs(run.tooltipDirty) do Refresh(item); run.tooltipDirty[item] = nil; changed = true end
        end
        if ObservePendingRewards(bag, capacity, slots) then changed = true end
        -- The observer can reuse the revision from this exact native snapshot.
        return changed, uiRevision
    end
    function SurvivorEquipment.Init(unit, runBuild, onNotify)
        assert(run.hero == nil, "Equipment must be cleaned before initialization")
        assert(type(UnitEquipItem) == "function" and type(UnitUnequipItem) == "function"
            and type(UnitItemInEquipmentSlot) == "function" and type(UnitItemInBagSlot) == "function"
            and type(UnitExtendedInventorySize) == "function" and type(UnitHasItemBagged) == "function"
            and type(UnitHasItemEquipped) == "function" and type(ConvertLoadoutSlot) == "function"
            and EVENT_PLAYER_UNIT_EQUIP_ITEM ~= nil and EVENT_PLAYER_UNIT_UNEQUIP_ITEM ~= nil,
            "장비 시스템은 Warcraft III 3.0 이상이 필요합니다.")
        run = NewRun()
        run.hero, run.build = unit, runBuild
        -- The run owner passes the UI notifier; this system never reaches into gameplay UI.
        assert(type(onNotify) == "function", "Equipment needs a notifier")
        -- Notices also run inside Step's item loop and pickup events: report, never end the run.
        run.notify = function(text) SurvivorUtil.Present("equipment notice", onNotify, text) end
        -- AInv holds level-up trinket indicators; AIni/AEqu hold physical dropped gear.
        for _, code in ipairs({"AInv", "AIni", "AEqu"}) do
            local id = FourCC(code)
            if GetUnitAbilityLevel(run.hero, id) == 0 then assert(UnitAddAbility(run.hero, id), "Missing inventory ability: " .. code) end
            UnitMakeAbilityPermanent(run.hero, true, id)
        end
        assert(UnitExtendedInventorySize(run.hero) > 0, "확장 인벤토리가 활성화되지 않았습니다.")
        run.eventTrigger = CreateTrigger()
        for _, event in ipairs({EVENT_PLAYER_UNIT_EQUIP_ITEM, EVENT_PLAYER_UNIT_UNEQUIP_ITEM,
            EVENT_PLAYER_UNIT_PICKUP_ITEM, EVENT_PLAYER_UNIT_DROP_ITEM}) do
            TriggerRegisterPlayerUnitEvent(run.eventTrigger, SurvivorUtil.Owner(), event, nil)
        end
        local function OnItemEvent()
            -- Event timing may precede native slot mutation. Read slots after the transaction.
            if GetTriggerUnit() == run.hero then
                TouchUI()
                local item = GetManipulatedItem()
                if Entry(item) then
                    run.tooltipDirty[item] = true
                    run.owned[item] = run.owned[item] or {expires = RunSession.GetElapsed() + SurvivorConfig.equipmentGroundLifetime}
                    local kind = GetTriggerEventId()
                    if kind == EVENT_PLAYER_UNIT_DROP_ITEM then
                        run.owned[item].noAuto, run.owned[item].restPickup, run.owned[item].reward = true, false, false
                        run.owned[item].pendingReward = false
                    elseif kind == EVENT_PLAYER_UNIT_PICKUP_ITEM then
                        run.owned[item].noAuto = false
                        Received(item, run.owned[item])
                    end
                end
            end
        end
        -- Pickups also fire inside Step's equipment scan, so teardown is deferred.
        TriggerAddAction(run.eventTrigger, RunSession.TriggerAction(OnItemEvent))
        SurvivorEquipment.Reconcile()
    end
    function SurvivorEquipment.DropAt(x, y, catalogIndex, pendingReward)
        if run.hero == nil then return nil end
        local ground, oldest, oldestTime = 0, nil, math.huge
        for item, record in pairs(run.owned) do
            if SurvivorUtil.ItemExists(item) and not record.pendingReward
                and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item) then
                ground = ground + 1
                if record.expires < oldestTime then oldest, oldestTime = item, record.expires end
            end
        end
        if not pendingReward and ground >= SurvivorConfig.equipmentGroundLimit and oldest then
            run.owned[oldest], run.locked[oldest], run.tooltipDirty[oldest], run.tooltipCache[oldest] = nil, nil, nil, nil; RemoveItem(oldest)
        end
        local entry = catalog[catalogIndex or RollIndex(false, false)]
        assert(entry ~= nil, "Unknown equipment catalog index")
        local item = CreateItem(FourCC(entry.id), x, y)
        assert(item ~= nil and GetItemTypeId(item) == FourCC(entry.id), "Missing equipment objects: import assets/war3map.w3t")
        run.owned[item] = {expires = RunSession.GetElapsed() + SurvivorConfig.equipmentGroundLifetime, carried = false,
            pendingReward = pendingReward == true, reward = pendingReward == true, restPickup = pendingReward == true}
        -- An ordinary floor drop changes no slot, bag or pending reward; the next
        -- Step/observer tick reconciles. Only protected rewards need it now.
        if pendingReward then
            TouchUI()
            SurvivorEquipment.Reconcile()
        end
        RefreshTooltip(item, run.equippedIds)
        return item
    end
    function SurvivorEquipment.ClaimReward(id, source)
        if not run.hero or not byId[id] then return false end
        local index
        for i, entry in ipairs(catalog) do if entry.id == id then index = i; break end end
        local item = SurvivorEquipment.DropAt(GetUnitX(run.hero), GetUnitY(run.hero), index, true)
        SurvivorEquipment.CollectRest()
        run.notify(
            (source or "보스 보상") .. ": " .. SurvivorEquipment.Name(id)
                .. (run.owned[item].pendingReward and "\n발밑에 보관 · 수령 전 자동 소멸 없음"
                    or " · 가방에 수령했습니다."))
        return true
    end
    function SurvivorEquipment.OnKill(dead, elite)
        run.dryKills = run.dryKills + 1
        if elite or run.dryKills >= SurvivorConfig.equipmentPityKills or GetRandomReal(0, 1) < SurvivorConfig.equipmentDropChance then
            SurvivorEquipment.DropAt(GetUnitX(dead), GetUnitY(dead), RollIndex(elite, false))
            run.dryKills = 0
        end
    end
    function SurvivorEquipment.Step(elapsed)
        if run.hero == nil or not RunSession.IsRunning() then return end
        local inventory = ReadInventory()
        CollectPendingRewards(true, elapsed, inventory)
        local x, y = GetUnitX(run.hero), GetUnitY(run.hero)
        local radius = SurvivorConfig.equipmentPickupRadius
        for item, record in pairs(run.owned) do
            if not SurvivorUtil.ItemExists(item) then
                if record.pendingReward then TouchUI() end
                run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil
            elseif inventory.bagged[item] or inventory.equipped[item] then Received(item, record)
            elseif not record.pendingReward then
                if record.carried then
                    record.carried = false
                    record.noAuto, record.restPickup, record.reward = true, false, false
                    record.expires = elapsed + SurvivorConfig.equipmentGroundLifetime
                    record.retry = elapsed + 3 -- Allow intentionally dropped items to remain on the floor.
                end
                if elapsed >= record.expires then
                    run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil; RemoveItem(item)
                elseif elapsed >= (record.retry or 0) then
                    local dx, dy = GetItemX(item) - x, GetItemY(item) - y
                    if dx * dx + dy * dy <= radius * radius and CanAutoPick(item, record, inventory) then
                        record.retry = elapsed + 0.5
                        if inventory.count < inventory.capacity and TryPickup(item, record, inventory) then
                            run.notify("장비 획득: " .. SurvivorEquipment.Name(Entry(item).id) .. "\n확장 인벤토리에서 장착하세요.")
                        end
                    end
                end
            end
        end
        SurvivorEquipment.Reconcile(inventory.changed and ReadInventory() or inventory)
    end
    function SurvivorEquipment.DebugDrops()
        for i = 1, #catalog do SurvivorEquipment.DropAt(GetUnitX(run.hero) + (i - 3) * 45, GetUnitY(run.hero) + 60, i) end
    end
    -- Regression fixtures exercise ordinary-floor cleanup and protected rewards.
    function SurvivorEquipment.ClearGround()
        for item, record in pairs(run.owned) do
            if not SurvivorUtil.ItemExists(item) then
                if record.pendingReward then TouchUI() end
                run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil
            elseif not record.pendingReward and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item) then
                run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil
                RemoveItem(item)
            end
        end
    end
    function SurvivorEquipment.PrepareRest()
        if not run.hero then return end
        for item, record in pairs(run.owned) do
            if SurvivorUtil.ItemExists(item) and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item) then
                record.restPickup = not record.noAuto
                SetItemPosition(item, GetUnitX(run.hero), GetUnitY(run.hero))
            end
        end
        SurvivorEquipment.CollectRest()
    end
    function SurvivorEquipment.CollectRest()
        if not run.hero then return end
        local inventory = ReadInventory()
        CollectPendingRewards(false, RunSession.GetElapsed(), inventory)
        for item, record in pairs(run.owned) do
            if not SurvivorUtil.ItemExists(item) then
                if record.pendingReward then TouchUI() end
                run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil
            elseif inventory.bagged[item] or inventory.equipped[item] then
                Received(item, record)
            elseif record.restPickup and inventory.count < inventory.capacity and CanAutoPick(item, record, inventory) then
                TryPickup(item, record, inventory)
            end
        end
        return SurvivorEquipment.Reconcile(inventory.changed and ReadInventory() or inventory)
    end
    function SurvivorEquipment.CarryGroundToStage()
        for item, record in pairs(run.owned) do
            if SurvivorUtil.ItemExists(item) and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item) then
                SetItemPosition(item, GetUnitX(run.hero), GetUnitY(run.hero))
                record.expires = RunSession.GetElapsed() + SurvivorConfig.equipmentGroundLifetime
                record.carried, record.restPickup, record.retry = false, false, RunSession.GetElapsed() + 3
            end
        end
    end
    function SurvivorEquipment.Cleanup()
        -- Detach the whole run before native calls: item events and late callbacks only
        -- see the fresh, empty run, and Init asserts on a leftover hero.
        local old = run
        run = NewRun()
        local errors = {}
        local function Attempt(label, action) RunSession.Attempt(errors, label, action) end
        RunSession.DestroyTrigger(errors, "equipment trigger", old.eventTrigger)
        for item in pairs(old.owned) do
            Attempt("equipment item", function() SurvivorUtil.RemoveItemIfPresent(item) end)
        end
        Attempt("equipment UI revision", TouchUI)
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
end
