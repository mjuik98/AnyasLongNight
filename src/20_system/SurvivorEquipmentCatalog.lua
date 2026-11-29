-- The completed equipment catalog and its wording. The literals live in
-- SurvivorEquipmentData; this module completes the sets (school, weapons, pieces) once at
-- load and answers every run-independent question about an entry: lookup, name, card
-- summary, tooltip description and cleanup family. It reads no run state and calls no
-- gameplay natives, so the build tools evaluate it on its own for object descriptions.
SurvivorEquipmentCatalog = {}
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
            -- A set belongs to one hero (set.hero) or is shared by both; there is no implicit owner.
            assert((set.hero ~= nil) ~= (set.shared == true) and (set.shared or SurvivorConfig.heroes[set.hero]),
                "A set names its hero or is shared: " .. id)
            entry.set, entry.rarity, entry.hero = id, part.rarity, set.hero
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

    -- Regression fixtures enumerate the completed catalog through this API.
    function SurvivorEquipmentCatalog.Catalog() return catalog end
    function SurvivorEquipmentCatalog.Get(id) return byId[id] end
    -- The catalog entry of a native item type id, or nil for any other item.
    function SurvivorEquipmentCatalog.ByType(typeId) return byType[typeId] end
    function SurvivorEquipmentCatalog.Name(id)
        local entry = assert(byId[id], "Unknown gear")
        return rarities[entry.rarity].color .. entry.name .. "|r"
    end
    -- A reward card's rarity/slot line and its set lines. build (optional) limits the linked
    -- weapons to its hero and marks the ones it owns.
    function SurvivorEquipmentCatalog.Summary(id, build)
        local entry = assert(byId[id], "Unknown gear")
        local rarity = rarities[entry.rarity]
        local set = sets[entry.set]
        local thresholds, linked = {}, {}
        if set then
            for _, tier in ipairs(set.tiers) do thresholds[#thresholds + 1] = tier.count .. "개" end
            -- Name the set's element and weapons so a new player can see what it supports.
            for _, weapon in ipairs(set.weapons) do
                if not build or SurvivorConfig.weapons[weapon].hero == build.hero then
                    local name = SurvivorAugments.Get(weapon).name
                    linked[#linked + 1] = build and SurvivorAugments.Level(build, weapon) > 0 and "|cff80ff80" .. name .. "|r" or name
                end
            end
        end
        return rarity.color .. rarity.name .. "|r · " .. slotNames[entry.slot],
            set and ((set.tag and SurvivorAugments.AttackTag(set.tag) or ElementTag(set.weapons[1])) .. " " .. set.name .. "\n" .. table.concat(thresholds, "·") .. " 세트 효과\n"
                .. "연계: " .. table.concat(linked, "·")) or "단품 장비 · 세트 없음"
    end
    -- Shared by runtime tooltips and the object-data description. Only equipped gear counts.
    function SurvivorEquipmentCatalog.Describe(id, equipped)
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
    -- Gear wording for a family (얼음 reads 냉기 on equipment).
    function SurvivorEquipmentCatalog.FamilyLabel(family)
        local school = SurvivorConfig.elements[family]
        return school and school.label or family
    end
    -- The cleanup family of an entry: its set's first weapon element, its specialized
    -- weapon's element, or 공용 for shared sets and general gear.
    function SurvivorEquipmentCatalog.Family(id)
        local entry = assert(byId[id], "Unknown equipment family")
        -- Attack-tag sets serve both heroes' tagged weapons, whatever their element.
        if entry.set and sets[entry.set].shared then return data.texts.sharedFamily end
        if entry.set then return SurvivorAugments.Get(sets[entry.set].weapons[1]).element end
        for scope in pairs(entry.bonuses) do
            if scope ~= "all" and scope ~= "set" then return SurvivorAugments.Get(scope).element end
        end
        return data.texts.sharedFamily
    end
end
