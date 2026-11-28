-- Map-lifetime setup choices: hero, difficulty, starting weapon and trinket, and the story
-- summary mode. They change only on the setup menu, outside a run; a run reads them.
SurvivorSetup = {}
do
    -- The menu's choices and phase ("MENU" while the menu owns them). They outlive a run, so
    -- a retry starts with the same choices; Reset clears the difficulty and loadout.
    local choice = {hero = SurvivorConfig.defaultHero, difficulty = nil, weapon = nil, trinket = nil, phase = nil}
    local storySummary = false
    local function Editable()
        local state = RunSession.GetState()
        return choice.phase == "MENU" and (state == "READY" or state == "FINISHED")
    end
    local function Allowed(list, id)
        for _, candidate in ipairs(list) do if candidate == id then return true end end
        return false
    end
    function SurvivorSetup.Hero() return choice.hero end
    function SurvivorSetup.Difficulty() return choice.difficulty end
    function SurvivorSetup.Complete()
        return choice.difficulty ~= nil and choice.weapon ~= nil and choice.trinket ~= nil
    end
    -- Opens the menu with the current choices.
    function SurvivorSetup.Show()
        choice.phase = "MENU"
        SurvivorSetupUI.ShowMenu(choice.difficulty, choice.weapon, choice.trinket, choice.hero)
    end
    -- Closes the menu without showing anything (a run, a restart or a retry takes over).
    function SurvivorSetup.Close() choice.phase = nil end
    -- Reopens the menu state for a retry with the same choices, without drawing the menu.
    function SurvivorSetup.Reopen() choice.phase = "MENU" end
    -- Consumes the menu once for a run start: the weapon and trinket, or nil while incomplete.
    function SurvivorSetup.Consume()
        if not Editable() or not SurvivorSetup.Complete() then return nil end
        choice.phase = nil
        return choice.weapon, choice.trinket
    end
    function SurvivorSetup.IsStorySummary() return storySummary end
    function SurvivorSetup.ToggleStorySummary()
        if not Editable() then return false end
        storySummary = not storySummary
        SurvivorStory.SetSummaryMode(storySummary)
        SurvivorSetup.Show()
        return true
    end
    -- The setup screen shows every panel at once; opening a kind only switches its option list.
    function SurvivorSetup.Open(kind)
        if not Editable() then return false end
        if kind ~= "HERO" and kind ~= "DIFFICULTY" and kind ~= "WEAPON" and kind ~= "TRINKET" then return false end
        local selections = {HERO = choice.hero, DIFFICULTY = choice.difficulty, WEAPON = choice.weapon, TRINKET = choice.trinket}
        SurvivorSetupUI.ShowOptions(kind, selections[kind], choice.hero)
        return true
    end
    function SurvivorSetup.Reset()
        if not Editable() then return false end
        choice.difficulty, choice.weapon, choice.trinket = nil, nil, nil
        SurvivorSetup.Show()
        return true
    end
    function SurvivorSetup.Select(kind, id)
        if not Editable() then return false end
        local profile = SurvivorConfig.heroes[id]
        if kind == "HERO" and profile and not profile.locked then
            -- Starting weapons are per hero; trinkets and difficulty are shared.
            if id ~= choice.hero then choice.weapon = nil end
            choice.hero = id
        elseif kind == "DIFFICULTY" and SurvivorConfig.difficulties[id] then choice.difficulty = id
        elseif kind == "WEAPON" and Allowed(SurvivorConfig.heroes[choice.hero].startingWeapons, id) then choice.weapon = id
        elseif kind == "TRINKET" and Allowed(SurvivorConfig.startingTrinkets, id) then choice.trinket = id
        else return false end
        SurvivorSetup.Show()
        return true
    end
end
