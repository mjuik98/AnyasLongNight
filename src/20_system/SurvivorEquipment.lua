-- Real expanded-bag items and native equipment slots are the source of truth.
-- The catalog literals live in SurvivorEquipmentData and SurvivorEquipmentCatalog completes
-- and describes them; this module owns the run's gear: pickups, the bag, tooltips and cleanup.
-- Equipment Type (iequ) verified against A1P4K4's WC3 3.0 example map:
-- https://www.hiveworkshop.com/threads/reforged-3-0-new-equipment-stats-and-talent-system.374193/
SurvivorEquipment = {}
do
    local Catalog = SurvivorEquipmentCatalog
    local catalog, sets, texts = Catalog.Catalog(), SurvivorEquipmentData.sets, SurvivorEquipmentData.texts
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
    local pickupModes = SurvivorEquipmentData.pickupModes
    local rarityRank = {common = 1, rare = 2, epic = 3}
    -- Copies of one catalog item worth carrying: two rings fill both ring slots.
    local copyLimits = {Ring = 2}
    local function CopyLimit(entry) return copyLimits[entry.slot] or 1 end
    local function TouchUI() uiRevision = uiRevision + 1 end

    function SurvivorEquipment.PickupMode() return pickupModes[run.pickupMode].name end
    function SurvivorEquipment.CyclePickup()
        if run.hero then run.pickupMode = run.pickupMode % #pickupModes + 1; TouchUI() end
    end
    -- An owned item's record (run.owned[item]) and its transitions. Fields:
    --   expires       when an item lying on the floor is removed
    --   carried       the hero held it at the last observation
    --   pendingReward a chosen reward not yet received: protected from expiry and the ground limit
    --   reward        a chosen reward: bypasses the auto-pickup filters
    --   restPickup    collected by the next rest (PrepareRest/CollectRest)
    --   noAuto        the player dropped it: never auto-picked again
    --   retry         earliest time of the next pickup attempt
    -- Only the functions below change these fields, so every transition stays in one place.
    local function NewRecord(pendingReward)
        return {expires = RunSession.GetElapsed() + SurvivorConfig.equipmentGroundLifetime, carried = false,
            pendingReward = pendingReward, reward = pendingReward, restPickup = pendingReward}
    end
    -- The hero holds it now (bag, slot or inventory): a pending reward is received.
    local function Received(item, record)
        if record.pendingReward then run.tooltipDirty[item] = true; TouchUI() end
        record.carried, record.restPickup, record.pendingReward = true, false, false
    end
    -- The player dropped it: an ordinary floor item that is never auto-picked.
    local function Dropped(record)
        record.noAuto, record.restPickup, record.reward, record.pendingReward = true, false, false, false
    end
    -- A carried item was found back on the floor: it expires like a fresh drop and waits
    -- before any pickup, so an intentional drop stays put.
    local function LeftHero(record, elapsed)
        Dropped(record)
        record.carried = false
        record.expires = elapsed + SurvivorConfig.equipmentGroundLifetime
        record.retry = elapsed + 3
    end
    -- Moved under the hero for the next stage: a fresh floor lifetime and the same wait.
    local function Relocated(record, elapsed)
        record.expires = elapsed + SurvivorConfig.equipmentGroundLifetime
        record.carried, record.restPickup, record.retry = false, false, elapsed + 3
    end
    -- The pickup fields before a native insertion, restored if the engine rejects it.
    local function PickupSnapshot(record)
        return {carried = record.carried, restPickup = record.restPickup, pendingReward = record.pendingReward,
            noAuto = record.noAuto, reward = record.reward}
    end
    local function RestorePickup(record, snapshot)
        record.carried, record.restPickup, record.pendingReward = snapshot.carried, snapshot.restPickup, snapshot.pendingReward
        record.noAuto, record.reward = snapshot.noAuto, snapshot.reward
    end
    -- Drop every record of an item that left the run (removed, consumed or gone).
    local function Forget(item)
        run.owned[item], run.locked[item], run.tooltipDirty[item], run.tooltipCache[item] = nil, nil, nil, nil
    end
    -- An existing item that lies on the floor: neither bagged nor equipped.
    local function OnGround(item)
        return SurvivorUtil.ItemExists(item) and not UnitHasItemBagged(run.hero, item) and not UnitHasItemEquipped(run.hero, item)
    end

    -- The catalog questions answered by SurvivorEquipmentCatalog, under this module's names.
    SurvivorEquipment.Catalog, SurvivorEquipment.Get, SurvivorEquipment.Name = Catalog.Catalog, Catalog.Get, Catalog.Name
    function SurvivorEquipment.SetStage(index) run.currentStage = index end
    -- The card summary for this run's hero, marking the weapons it owns.
    function SurvivorEquipment.Summary(id) return Catalog.Summary(id, run.build) end
    -- Drop rarity, offer weights and boss/risk rewards live in SurvivorEquipmentRewards.
    local function Entry(item)
        return item ~= nil and Catalog.ByType(GetItemTypeId(item)) or nil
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
    -- Not a plain getter: reads the native bag and pending rewards, marks changed bag items'
    -- tooltips dirty and bumps the revision on any change, then returns the revision the
    -- loot and inventory views compare against. Call it only where shared state may change.
    function SurvivorEquipment.ObserveBagRevision()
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
    -- Shared by runtime tooltips and the object-data description (SurvivorEquipmentCatalog).
    SurvivorEquipment.Describe = Catalog.Describe
    local function RefreshTooltip(item, equipped)
        local entry = Entry(item)
        if not entry then return end
        local text = run.descriptionCache[entry.id]
        if not text then text = SurvivorEquipment.Describe(entry.id, equipped); run.descriptionCache[entry.id] = text end
        if run.owned[item] and run.owned[item].pendingReward then
            text = texts.pendingBanner .. text
        end
        if run.locked[item] then text = texts.lockedBanner .. text end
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
    -- What SurvivorEquipmentRewards reads of this run: the build, the stage and the equipped catalog ids.
    function SurvivorEquipment.RewardState() return run.build, run.currentStage, run.equippedIds end
    -- The reward view of the hero's gear: catalog ids held (equipped, bagged, carried or a pending
    -- reward) and the catalog entries in the equipment slots.
    function SurvivorEquipment.HeldGear()
        local held, entries = {}, {}
        for _, item in ipairs(HeldItems()) do held[Entry(item).id] = true end
        for item, record in pairs(run.owned) do
            if record.pendingReward and Entry(item) then held[Entry(item).id] = true end
        end
        for _, item in pairs(ReadSlots()) do
            local entry = Entry(item)
            if entry then entries[#entries + 1] = entry end
        end
        return held, entries
    end
    function SurvivorEquipment.PendingRewardCount()
        local count = 0
        if not run.hero then return count end
        for item, record in pairs(run.owned) do
            if record.pendingReward and OnGround(item) then count = count + 1 end
        end
        return count
    end
    local function TryPickup(item, record, inventory)
        local snapshot = PickupSnapshot(record)
        if not UnitAddItem(run.hero, item) then
            -- Pickup events may fire before a rejected native insertion finishes.
            RestorePickup(record, snapshot)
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
        local entry, rank = Entry(item), pickupModes[run.pickupMode].rank
        if not entry or not rank or rarityRank[entry.rarity] < rank then return false end
        return (inventory.copies[entry.id] or 0) < CopyLimit(entry)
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
        families[#families + 1] = SurvivorEquipmentData.texts.sharedFamily
        return families
    end
    SurvivorEquipment.FamilyLabel, SurvivorEquipment.Family = Catalog.FamilyLabel, Catalog.Family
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
            local item, entry = row.item, Catalog.Get(row.id)
            if not run.locked[item] and not UnitHasItemEquipped(run.hero, item) then
                local id, remove = GetItemTypeId(item), kind == "common" and entry.rarity == "common"
                if kind == "duplicate" then
                    kept[id] = (kept[id] or 0) + 1
                    remove = kept[id] > CopyLimit(entry)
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
                allowed[item] = nil
                Forget(item)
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
                        Dropped(run.owned[item])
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
            if not record.pendingReward and OnGround(item) then
                ground = ground + 1
                if record.expires < oldestTime then oldest, oldestTime = item, record.expires end
            end
        end
        if not pendingReward and ground >= SurvivorConfig.equipmentGroundLimit and oldest then
            Forget(oldest); RemoveItem(oldest)
        end
        local entry = catalog[catalogIndex or SurvivorEquipmentRewards.RollDrop(false)]
        assert(entry ~= nil, "Unknown equipment catalog index")
        local item = CreateItem(FourCC(entry.id), x, y)
        assert(item ~= nil and GetItemTypeId(item) == FourCC(entry.id), "Missing equipment objects: import assets/war3map.w3t")
        run.owned[item] = NewRecord(pendingReward == true)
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
        if not run.hero or not Catalog.Get(id) then return false end
        local index
        for i, entry in ipairs(catalog) do if entry.id == id then index = i; break end end
        local item = SurvivorEquipment.DropAt(GetUnitX(run.hero), GetUnitY(run.hero), index, true)
        SurvivorEquipment.CollectRest()
        run.notify(
            (source or texts.rewardSource) .. ": " .. SurvivorEquipment.Name(id)
                .. (run.owned[item].pendingReward and texts.rewardHeld or texts.rewardBagged))
        return true
    end
    function SurvivorEquipment.OnKill(dead, elite)
        run.dryKills = run.dryKills + 1
        if elite or run.dryKills >= SurvivorConfig.equipmentPityKills or GetRandomReal(0, 1) < SurvivorConfig.equipmentDropChance then
            SurvivorEquipment.DropAt(GetUnitX(dead), GetUnitY(dead), SurvivorEquipmentRewards.RollDrop(elite))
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
                Forget(item)
            elseif inventory.bagged[item] or inventory.equipped[item] then Received(item, record)
            elseif not record.pendingReward then
                if record.carried then LeftHero(record, elapsed) end
                if elapsed >= record.expires then
                    Forget(item); RemoveItem(item)
                elseif elapsed >= (record.retry or 0) then
                    local dx, dy = GetItemX(item) - x, GetItemY(item) - y
                    if dx * dx + dy * dy <= radius * radius and CanAutoPick(item, record, inventory) then
                        record.retry = elapsed + 0.5
                        if inventory.count < inventory.capacity and TryPickup(item, record, inventory) then
                            run.notify(string.format(texts.pickup, SurvivorEquipment.Name(Entry(item).id)))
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
                Forget(item)
            elseif not record.pendingReward and OnGround(item) then
                Forget(item)
                RemoveItem(item)
            end
        end
    end
    function SurvivorEquipment.PrepareRest()
        if not run.hero then return end
        for item, record in pairs(run.owned) do
            if OnGround(item) then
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
                Forget(item)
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
            if OnGround(item) then
                SetItemPosition(item, GetUnitX(run.hero), GetUnitY(run.hero))
                Relocated(record, RunSession.GetElapsed())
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
