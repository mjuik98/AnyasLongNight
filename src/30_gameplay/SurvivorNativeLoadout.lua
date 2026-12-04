-- Weapons/trinkets are passive indicators. Native talents grant hidden marker
-- abilities; SurvivorAugments computes their effects from a complete snapshot.
-- Matching object definitions live in assets/war3map.w3a and assets/war3map.w3t.
-- Indicator item objects have iprn=0/idrp=0: excluded from random loot and death drops.
SurvivorNativeLoadout = {}
do
    -- Indicator rawcodes come from SurvivorConfig (weapons[id].rawcode, trinketRawcodes).
    local weapons, trinkets = {}, SurvivorConfig.trinketRawcodes
    for id, weapon in pairs(SurvivorConfig.weapons) do weapons[id] = weapon.rawcode end
    -- The native ability codes this loadout adds or rewrites (SurvivorConfig.loadoutRawcodes).
    local codes = SurvivorConfig.loadoutRawcodes
    -- The shadow escape rule (SurvivorCombatHero) states its own numbers.
    local T = SurvivorStageData.texts.ui.loadout
    local escapeText = string.format(T.escape,
        math.floor(SurvivorConfig.escape.lifeFloor * 100 + 0.5), SurvivorConfig.escape.distances[1], SurvivorConfig.escape.duration)
    local weaponPositions = {{0, 2}, {1, 2}, {2, 2}, {3, 2}, {2, 1}, {3, 1}}
    -- Hidden item-stat passives feed the renamed ASde rows (build/build.mjs).
    -- Only HsCD stays live: automatic weapon clocks never read native cooldowns.
    -- The others are real engine modifiers (amplification, vampirism, resolve,
    -- crits), so they carry a value only while combat is paused and nothing fights.
    local statDisplays = {
        {code = "HsCD", field = "Icr1", stat = "commonCooldownReduction", live = true},
        {code = "HsDM", field = "Isa1", stat = "commonDamageBonus"},
        {code = "HsAR", field = "Ilv1", stat = "commonAreaBonus"},
        {code = "HsSZ", field = "Isv1", stat = "commonSizeBonus"},
        {code = "HsRG", field = "Ivam", stat = "commonRangeBonus"},
        {code = "HsDU", field = "Ocr1", stat = "commonDurationBonus", scale = 100},
        {code = "HsPS", field = "Ocr1", stat = "commonProjectileSpeedBonus", scale = 100},
    }
    -- Everything one run's loadout owns: the hero and build, the abilities it added (and
    -- the campaign talent level it removed), the indicator items, the text caches and the
    -- talent point ledger. Cleanup swaps in a fresh NewRun() before any native call.
    local function NewRun()
        return {
            hero = nil, build = nil, ownsStatDetails = false, ownsTalentController = false, campaignTalentLevel = 0,
            ownedDisplays = {}, displayValues = {}, originalInterfaceText = nil,
            items = {}, textCache = {}, descriptions = {}, titles = {}, descriptionRevision = nil,
            -- earned: points the stages awarded; granted: delivered as point items; spent: chosen tiers.
            talentEarned = 0, talentGranted = 0, talentSpent = 0, refreshSerial = 0, talentRetry = 0,
            talentChoices = {}, pointItems = {}, deliveringTalent = false,
        }
    end
    local run = NewRun()

    function SurvivorNativeLoadout.TalentStatus()
        return run.talentGranted - run.talentSpent, run.talentEarned, run.talentEarned - run.talentGranted
    end
    local function DeliverTalentPoint()
        for item in pairs(run.pointItems) do if not SurvivorUtil.ItemExists(item) then run.pointItems[item] = nil end end
        if run.deliveringTalent or run.talentGranted >= run.talentEarned or run.refreshSerial < run.talentRetry or IsUnitPaused(run.hero) then return end
        run.talentRetry = run.refreshSerial + 20 -- Retry rejected pickups without a new timer or a busy item loop.
        local item = CreateItem(FourCC(SurvivorConfig.talents.pointItem), GetUnitX(run.hero), GetUnitY(run.hero))
        if item == nil then return end
        run.pointItems[item] = true -- Own the handle before native pickup callbacks can fail.
        local owner = run.hero
        run.deliveringTalent = true
        local ok, accepted = pcall(UnitAddItem, run.hero, item)
        run.deliveringTalent = false
        if not ok then error(accepted) end
        if run.hero ~= owner then return end
        if accepted then
            run.talentGranted = run.talentGranted + 1
            if not SurvivorUtil.ItemExists(item) then run.pointItems[item] = nil end
        else run.pointItems[item] = nil; RemoveItem(item) end
    end
    local function ReconcileTalents()
        local changed = false
        for tier = 1, run.talentGranted do
            if run.talentChoices[tier] == nil then
                local selected
                for _, entry in ipairs(SurvivorConfig.talents.tiers[tier]) do
                    if GetUnitAbilityLevel(run.hero, FourCC(entry.id)) > 0 then
                        assert(selected == nil, "Multiple native talents selected in one tier")
                        selected = entry.id
                    end
                end
                if selected then
                    run.talentChoices[tier], run.talentSpent, changed = selected, run.talentSpent + 1, true
                    UnitMakeAbilityPermanent(run.hero, true, FourCC(selected))
                end
            end
        end
        if changed then SurvivorAugments.SetTalents(run.build, run.talentChoices, run.hero) end
        return changed
    end
    function SurvivorNativeLoadout.GrantStageTalent(index)
        assert(SurvivorUtil.UnitExists(run.hero), "Talent points need a live loadout")
        if index <= run.talentEarned then return false end
        assert(index == run.talentEarned + 1 and index <= #SurvivorConfig.talents.tiers, "Invalid talent point stage")
        run.talentEarned, run.talentRetry = index, 0
        SurvivorNativeLoadout.Refresh()
        return true
    end

    local function Description(id)
        if run.descriptions[id] == nil then
            run.descriptions[id] = SurvivorAugmentsText.OwnedTooltip(id, run.build):gsub("\n", "|n")
            SurvivorMetrics.Count("loadout.descriptions")
        end
        return run.descriptions[id]
    end
    local function Title(id, level)
        if run.titles[id] == nil then
            run.titles[id] = SurvivorAugments.Get(id).name .. " · "
                .. (level == SurvivorConfig.growthMaxLevel and "MAX" or "Lv." .. level)
            if run.build.evolutions[id] then run.titles[id] = string.format(T.evolved, SurvivorAugments.Get(run.build.evolutions[id]).name) end
        end
        return run.titles[id]
    end
    local function UpdateTrinketText(item, id)
        local level = SurvivorAugments.Level(run.build, id)
        local title, description = Title(id, level), Description(id)
        if run.textCache[id] == title .. description then return end
        BlzSetItemName(item, title)
        BlzSetItemTooltip(item, title)
        BlzSetItemExtendedTooltip(item, description)
        BlzSetItemDescription(item, description)
        SetItemCharges(item, level)
        run.textCache[id] = title .. description
    end

    local function ReadMainSlots(main)
        main = main or {}
        main.items, main.positions, main.size = {}, {}, math.min(6, UnitInventorySize(run.hero))
        for slot = 0, main.size - 1 do
            local item = UnitItemInSlot(run.hero, slot)
            main.items[slot] = item
            if item ~= nil then main.positions[item] = slot end
        end
        return main
    end
    local function RemoveIndicator(item, main)
        local slot = main.positions[item]
        if slot ~= nil then main.items[slot], main.positions[item] = nil, nil end
        RemoveItem(item)
    end
    local function EnsureTrinket(id, main)
        local item = run.items[id]
        if SurvivorUtil.ItemExists(item) and main.positions[item] ~= nil then return item, false end
        -- The native inventory can reject additions while the hero is paused for
        -- a level-up choice. Keep the learned level and create its indicator later.
        if IsUnitPaused(run.hero) or not SurvivorUtil.UnitLive(run.hero) then return nil, false end
        -- A native UI move into the expanded bag must not hide a learned trinket
        -- forever or alter its bonuses. Restore only our indicator, never other gear.
        local empty
        for slot = 0, main.size - 1 do
            if main.items[slot] == nil then empty = slot; break end
        end
        if empty == nil then
            -- A displaced indicator is never loot; remove it even if all slots are full.
            if item ~= nil then RemoveIndicator(item, main); run.items[id] = nil; return nil, true end
            return nil, false
        end
        if item ~= nil then RemoveIndicator(item, main); run.items[id] = nil end
        local typeId = FourCC(trinkets[id])
        -- UnitAddItemToSlotById hides the created handle when insertion fails.
        -- Own the handle before insertion so a failed attempt cannot leak ground loot.
        item = CreateItem(typeId, GetUnitX(run.hero), GetUnitY(run.hero))
        assert(item ~= nil and GetItemTypeId(item) == typeId, "Missing native trinket object: " .. trinkets[id])
        run.items[id], run.textCache[id] = item, nil
        SetItemDroppable(item, false)
        SetItemPawnable(item, false)
        SetItemDropOnDeath(item, false)
        -- Native pickup/UI observers must see the concise current-level text.
        UpdateTrinketText(item, id)
        local added = UnitAddItem(run.hero, item)
        -- Native insertion can choose another slot or reject the main inventory.
        -- Refresh only after a transaction; unchanged indicators share the first scan.
        ReadMainSlots(main)
        if not added or main.positions[item] == nil then
            run.items[id] = nil
            RemoveIndicator(item, main)
            return nil, true
        end
        return item, true
    end
    local function RefreshStatDisplay(display, paused)
        local id = FourCC(display.code)
        local level = GetUnitAbilityLevel(run.hero, id)
        if level == 0 then
            assert(UnitAddAbility(run.hero, id), "Missing native stat display " .. display.code)
            run.ownedDisplays[display.code], run.displayValues[display.code] = true, nil
            UnitMakeAbilityPermanent(run.hero, true, id)
            -- Keep the passive active for ASde, without taking a command-card slot.
            BlzUnitDisableAbility(run.hero, id, false, true)
            level = 1
        end
        local value = (display.live or paused) and run.build.stats[display.stat] * (display.scale or 1) or 0
        if run.displayValues[display.code] == value then return end
        -- Suspend the old modifier, populate the inactive rank, then reactivate.
        -- Updating an ability field alone can leave a cached passive bonus intact.
        local nextLevel = level == 1 and 2 or 1
        BlzUnitDisableAbility(run.hero, id, true, true)
        local ability = assert(BlzGetUnitAbility(run.hero, id), "Missing stat display handle " .. display.code)
        assert(BlzSetAbilityRealLevelField(ability, ConvertAbilityRealLevelField(FourCC(display.field)), nextLevel - 1, value),
            "Could not update native stat display " .. display.code)
        SetUnitAbilityLevel(run.hero, id, nextLevel)
        assert(GetUnitAbilityLevel(run.hero, id) == nextLevel, "Could not refresh native stat display " .. display.code)
        BlzUnitDisableAbility(run.hero, id, false, true)
        run.displayValues[display.code] = value
    end
    -- Combat calls this on every pause transition, before units resume.
    function SurvivorNativeLoadout.RefreshStatDisplays()
        if not SurvivorUtil.UnitExists(run.hero) then return end
        -- Combat sets this for every pause reason (see SurvivorCombat.SetPaused); the
        -- regeneration flag is not used here because interactive panels keep it false.
        local paused = run.build.stats.combatPaused == true
        for _, display in ipairs(statDisplays) do RefreshStatDisplay(display, paused) end
    end
    function SurvivorNativeLoadout.Refresh()
        if not SurvivorUtil.UnitExists(run.hero) then return end
        SurvivorMetrics.Count("loadout.refreshes")
        run.refreshSerial = run.refreshSerial + 1
        DeliverTalentPoint()
        local talentsChanged = ReconcileTalents()
        SurvivorNativeLoadout.RefreshStatDisplays()
        if run.descriptionRevision ~= run.build.revision then
            run.descriptions, run.titles, run.descriptionRevision = {}, {}, run.build.revision
        end
        local available, earned, pending = SurvivorNativeLoadout.TalentStatus()
        local interfaceState = available .. ":" .. earned .. ":" .. pending
        if run.textCache.interface ~= interfaceState then
            run.textCache.interface = interfaceState
            local entry = FourCC(codes.interface)
            local presentation = SurvivorConfig.talents.interface
            BlzSetAbilityTooltip(entry, presentation.title, 0)
            BlzSetAbilityExtendedTooltip(entry, string.format(
                presentation.format,
                available, earned, pending > 0 and string.format(T.talentPending, pending) or ""), 0)
        end
        local passive = FourCC(codes.escape)
        if GetUnitAbilityLevel(run.hero, passive) == 0 then
            assert(UnitAddAbility(run.hero, passive), "Missing escape passive " .. codes.escape)
            UnitMakeAbilityPermanent(run.hero, true, passive)
            run.textCache.escapeReady = nil
        end
        local ready, remaining = SurvivorCombat.EscapeStatus()
        if run.textCache.escapeReady ~= ready then
            BlzUnitDisableAbility(run.hero, passive, not ready, false)
            run.textCache.escapeReady = ready
        end
        local state = remaining > 0 and string.format(T.escapeActive, math.ceil(remaining)) or ready and T.escapeReady or T.escapeSpent
        if run.textCache.escape ~= state then
            run.textCache.escape = state
            BlzSetAbilityTooltip(passive, string.format(T.escapeTitle, state), 0)
            BlzSetAbilityExtendedTooltip(passive, escapeText, 0)
        end
        for slot, id in ipairs(run.build.weapons) do
            local code = weapons[id]
            assert(code ~= nil, "Missing native weapon presentation: " .. id)
            local abilityId, level = FourCC(code), SurvivorAugments.Level(run.build, id)
            if GetUnitAbilityLevel(run.hero, abilityId) == 0 then
                -- Reserve (1, 1) for escape; weapons fill the bottom row then (2, 1)/(3, 1).
                -- Keep movement and patrol commands in their existing positions.
                BlzSetAbilityPosX(abilityId, weaponPositions[slot][1])
                BlzSetAbilityPosY(abilityId, weaponPositions[slot][2])
                assert(UnitAddAbility(run.hero, abilityId), "Missing passive weapon object: " .. code)
                UnitMakeAbilityPermanent(run.hero, true, abilityId)
                run.textCache[id] = nil
            end
            if GetUnitAbilityLevel(run.hero, abilityId) ~= level then SetUnitAbilityLevel(run.hero, abilityId, level) end
            local title = Title(id, level)
            local description = Description(id)
            local signature = title .. description
            if run.textCache[id] ~= signature then
                BlzSetAbilityTooltip(abilityId, title, level - 1)
                BlzSetAbilityExtendedTooltip(abilityId, description, level - 1)
                run.textCache[id] = signature
            end
        end
        local main, inventoryChanged = #run.build.trinkets > 0 and ReadMainSlots() or nil, false
        for _, id in ipairs(run.build.trinkets) do
            assert(trinkets[id] ~= nil, "Missing native trinket presentation: " .. id)
            local item, changed = EnsureTrinket(id, main)
            inventoryChanged = inventoryChanged or changed
            if item then UpdateTrinketText(item, id) end
        end
        return inventoryChanged or talentsChanged
    end
    function SurvivorNativeLoadout.Init(unit, runBuild)
        assert(run.hero == nil, "Clean native loadout before initialization")
        run.hero, run.build = unit, runBuild
        for _, display in ipairs(statDisplays) do
            assert(GetUnitAbilityLevel(run.hero, FourCC(display.code)) == 0, "Stat display ID is already in use: " .. display.code)
        end
        assert(UnitInventorySize(run.hero) >= SurvivorConfig.trinketSlots, "Trinkets need the classic hero inventory")
        -- ASde joins the existing ASpc equipment interface; no extra command slot
        -- or custom input surface. build/build.mjs limits its native stat list.
        local details = FourCC(codes.statDetails)
        run.originalInterfaceText = {BlzGetAbilityTooltip(FourCC(codes.interface), 0) or "",
            BlzGetAbilityExtendedTooltip(FourCC(codes.interface), 0) or ""}
        run.ownsStatDetails = GetUnitAbilityLevel(run.hero, details) == 0
        if run.ownsStatDetails then assert(UnitAddAbility(run.hero, details), "Missing native stat details " .. codes.statDetails) end
        UnitMakeAbilityPermanent(run.hero, true, details)
        local talents = SurvivorConfig.talents
        for level = 1, #talents.tiers do
            BlzSetAbilityExtendedTooltip(FourCC(talents.controller), talents.controllerText, level - 1)
        end
        -- Initialize the native tooltip cache before the talent panel can read it.
        -- Use only the catalog effect; never restore an older description/footer.
        for _, tier in ipairs(talents.tiers) do
            for _, entry in ipairs(tier) do BlzSetAbilityExtendedTooltip(FourCC(entry.id), entry.text, 0) end
        end
        run.campaignTalentLevel = GetUnitAbilityLevel(run.hero, FourCC(talents.base))
        if run.campaignTalentLevel > 0 then UnitRemoveAbility(run.hero, FourCC(talents.base)) end
        run.ownsTalentController = GetUnitAbilityLevel(run.hero, FourCC(talents.controller)) == 0
        if run.ownsTalentController then assert(UnitAddAbility(run.hero, FourCC(talents.controller)), "Missing native talent controller") end
        UnitMakeAbilityPermanent(run.hero, true, FourCC(talents.controller))
        SurvivorNativeLoadout.Refresh()
    end
    function SurvivorNativeLoadout.Cleanup()
        -- Detach the whole run before any native call, so a failure cannot leave the
        -- hero set and block the next Init's cleanliness assertion.
        local old = run
        run = NewRun()
        local errors = {}
        local function Attempt(label, action) RunSession.Attempt(errors, label, action) end
        for item in pairs(old.pointItems) do
            Attempt("talent point item", function() SurvivorUtil.RemoveItemIfPresent(item) end)
        end
        for _, item in pairs(old.items) do
            Attempt("indicator item", function() SurvivorUtil.RemoveItemIfPresent(item) end)
        end
        local oldHero = old.hero
        if SurvivorUtil.UnitExists(oldHero) then
            local talents = SurvivorConfig.talents
            local function Remove(code) Attempt("ability " .. code, function() UnitRemoveAbility(oldHero, FourCC(code)) end) end
            if old.ownsTalentController then Remove(talents.controller) end
            for _, tier in ipairs(talents.tiers) do
                for _, entry in ipairs(tier) do Remove(entry.id) end
            end
            if old.campaignTalentLevel > 0 then
                Attempt("campaign talent", function()
                    UnitAddAbility(oldHero, FourCC(talents.base))
                    SetUnitAbilityLevel(oldHero, FourCC(talents.base), old.campaignTalentLevel)
                end)
            end
            if old.ownsStatDetails then Remove(codes.statDetails) end
            for code in pairs(old.ownedDisplays) do Remove(code) end
            Remove(codes.escape)
            for _, code in pairs(weapons) do Remove(code) end
        end
        local previous = old.originalInterfaceText
        if previous then
            Attempt("interface title", function() BlzSetAbilityTooltip(FourCC(codes.interface), previous[1], 0) end)
            Attempt("interface text", function() BlzSetAbilityExtendedTooltip(FourCC(codes.interface), previous[2], 0) end)
        end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
end
