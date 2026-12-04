-- Observe WC3's own panels; create no inventory button or overlay.
-- These SIMPLEFRAME names occur in the installed 3.0.0.24268 client.
-- UI visibility is local, so only synchronized transitions change simulation state.
SurvivorInventoryPause = {}
do
    local frameNames = {"SimpleEquipmentInventoryPanel", "SimpleEquipmentPanel", "SimpleTalentsPanel", "SimpleStatDetailsPanel"}
    local frames = {}
    local timer, syncTrigger
    local generation, sentSequence, receivedSequence = 0, 0, 0
    local activeGeneration
    local lastSentOpen = false
    local prefix = "HSInventory"

    local ValidFrame = SurvivorUtil.ValidFrame
    local function ReadLocalPanels()
        local open, found, bagOpen, detailsOpen = false, 0, false, false
        for _, name in ipairs(frameNames) do
            -- Some client frames are created lazily on their first opening.
            local frame = frames[name]
            if not ValidFrame(frame) then
                frame = BlzGetFrameByName(name, 0)
                -- Never cache an unavailable frame: native panels may appear later.
                frames[name] = ValidFrame(frame) and frame or nil
            end
            if ValidFrame(frame) then
                found = found + 1
                if BlzFrameIsVisible(frame) then
                    open = true
                    if name == "SimpleStatDetailsPanel" or name == "SimpleTalentsPanel" then detailsOpen = true else bagOpen = true end
                end
            end
        end
        return open, found, bagOpen, detailsOpen
    end
    local function Tick()
        local state = RunSession.GetState()
        if state == "READY" or state == "FINISHED" then return end
        local revision
        -- This native timer keeps running while ALICE and the gameplay clock halt.
        if state == "INVENTORY" or state == "CHOOSING" or state == "STAGE_CLEAR" then
            SurvivorCombat.MaintainInventoryPause()
            -- A pending teardown keeps the paused state's name until the watchdog consumes
            -- it; do not pick up, reconcile or grant loadout items on that doomed run.
            if not SurvivorCombat.IsClearing() and not RunSession.IsPending() then
                local _
                if state == "STAGE_CLEAR" then _, revision = SurvivorEquipment.CollectRest()
                else _, revision = SurvivorEquipment.Reconcile() end
                -- Indicator recovery can remove an item displaced into the native bag.
                -- Only those transactions invalidate the already observed snapshot.
                if SurvivorNativeLoadout.Refresh() then revision = nil end
            end
        end
        -- Bag observation updates equipment metadata, so it runs on every client.
        -- The local renderer receives this revision instead of observing again.
        if revision == nil and SurvivorEquipment.ObserveBagRevision then revision = SurvivorEquipment.ObserveBagRevision() end
        if SurvivorUtil.IsLocalPlayer() then
            local open, _, bagOpen, detailsOpen = ReadLocalPanels()
            SurvivorUI.SetRestInventoryVisible(open)
            SurvivorLootUI.SetInventoryVisible(bagOpen and not detailsOpen, revision, detailsOpen)
            if open ~= lastSentOpen then
                sentSequence = sentSequence + 1
                if BlzSendSyncData(prefix, generation .. ":" .. sentSequence .. ":" .. (open and "1" or "0")) then
                    lastSentOpen = open
                end
            end
        end
    end
    function SurvivorInventoryPause.Init()
        assert(timer == nil and syncTrigger == nil, "Clean inventory observer before initialization")
        generation = generation + 1
        local runGeneration = generation
        activeGeneration = runGeneration
        SurvivorLootUI.Init()
        SurvivorLootUI.Reset()
        sentSequence, receivedSequence, lastSentOpen, frames = 0, 0, false, {}
        syncTrigger = CreateTrigger()
        -- Registered for the owner only, so every event is the owner's sync.
        BlzTriggerRegisterPlayerSyncEvent(syncTrigger, SurvivorUtil.Owner(), prefix, false)
        TriggerAddAction(syncTrigger, function()
            if activeGeneration ~= runGeneration then return end
            local state = RunSession.GetState()
            if state == "READY" or state == "FINISHED" then return end
            local data = BlzGetTriggerSyncData()
            if type(data) ~= "string" then return end
            local run, sequence, value = data:match("^(%d+):(%d+):([01])$")
            run, sequence = tonumber(run), tonumber(sequence)
            if run ~= runGeneration or not sequence or sequence <= receivedSequence then return end
            receivedSequence = sequence
            local ok, message = pcall(function()
                -- A pending teardown owns the doomed run, as in Tick: grant or reconcile nothing.
                if RunSession.IsPending() then return end
                -- Apply any last native gear transaction before resuming attacks.
                SurvivorEquipment.Reconcile()
                SurvivorNativeLoadout.Refresh() -- Apply the last native talent selection before resuming combat.
                -- A failed pause/resume hook already finished the run.
                RunSession.SetInventoryOpen(value == "1")
                local state = RunSession.GetState()
                if state == "READY" or state == "FINISHED" then return end
                -- Shared loot-management state collapses on the synchronized close.
                if SurvivorLootUI.SetInventoryOpen then SurvivorLootUI.SetInventoryOpen(value == "1") end
                -- Interrupt on the synchronized open event even if the bag closes
                -- again before the preparation countdown's next timer tick.
                if value == "1" and SurvivorUI.InterruptCombatPreparation then
                    SurvivorUI.InterruptCombatPreparation()
                end
            end)
            if not ok then RunSession.Fail(message) end
        end)
        -- Cleanup clears activeGeneration together with timer, so the generation alone
        -- rejects a callback from a cancelled timer.
        timer = CreateTimer()
        TimerStart(timer, 0.05, true, function()
            if activeGeneration ~= runGeneration then return end
            local ok, message = pcall(Tick)
            if not ok then RunSession.Fail(message) end
        end)
    end
    function SurvivorInventoryPause.DebugStatus()
        if not SurvivorUtil.IsLocalPlayer() then return end
        local open, found = ReadLocalPanels()
        print(string.format("[AnyasLongNight inventory] native panels=%d / visible=%s / state=%s",
            found, tostring(open), RunSession.GetState()))
    end
    function SurvivorInventoryPause.Cleanup()
        activeGeneration = nil -- Reject callbacks already queued before native teardown.
        -- Detach ownership first so a failed native call cannot block the next Init.
        local oldTimer, oldTrigger = timer, syncTrigger
        timer, syncTrigger = nil, nil
        frames, lastSentOpen = {}, false
        local errors = {}
        local function Attempt(label, action) RunSession.Attempt(errors, label, action) end
        RunSession.CancelTimer(errors, "observer timer", oldTimer)
        RunSession.DestroyTrigger(errors, "sync trigger", oldTrigger)
        Attempt("rest inventory", function()
            if SurvivorUtil.IsLocalPlayer() then SurvivorUI.SetRestInventoryVisible(false) end
        end)
        Attempt("loot UI", SurvivorLootUI.Reset)
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
end
