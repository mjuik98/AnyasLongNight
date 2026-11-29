-- Growth and gear choice cards: three cards with their reroll/exclude buttons, the
-- heading, note and reroll counter, and the local hover feedback. SurvivorUI owns the
-- modal panel and shade these cards live on and binds them once (Bind); the run owner
-- receives a choice through the actions SurvivorUI.Init was given.
SurvivorChoiceUI = {}
do
    local cards = {}
    local choosing, gearCallback = false, nil
    local heading, note, rerollCounter, rerollPips = nil, nil, nil, {}
    local actionFeedback, actionTooltip, actionTooltipText = {}, nil, nil
    local actions -- choose(slot), reroll(slot), exclude(slot) from the run owner
    -- The modal SurvivorUI shares with these cards (Build) and what the cards ask of it (Bind):
    -- frame events, cached visibility, the damage board, the native inventory state, the
    -- expedition panel, the rest-result flag, and the panel/speech/loot redraws.
    local panel, shade, resultBackdrop
    local ui
    function SurvivorChoiceUI.Bind(port) ui = port end
    local function Bind(...) return ui.Bind(...) end
    local function SetVisible(...) return ui.SetVisible(...) end
    local function DisplayDamageBoard(...) return ui.DisplayDamageBoard(...) end
    -- Redraw the HUD and loot controls after the cards opened in this event.
    local function RefreshAround()
        ui.UpdateSpeech()
        ui.RefreshLoot()
    end
    -- Leave room for the tall Reforged console decorations below the choice controls.
    local cardTop, cardHeight = -0.045, 0.29
    function SurvivorChoiceUI.IsChoosing() return choosing end
    function SurvivorChoiceUI.HasGearChoice() return gearCallback ~= nil end
    function SurvivorChoiceUI.IsVisible() return choosing or gearCallback ~= nil end
    -- Drops a pending choice before the panel hides (SurvivorUI.HidePanel and ShowResult).
    function SurvivorChoiceUI.Release() choosing, gearCallback = false, nil end
    local function ChoiceButton(parent, name)
        -- Invisible mouse hit area; keep decorative children display-only.
        local button = BlzCreateFrameByType("GLUEBUTTON", name, parent, "", 0)
        BlzFrameSetLevel(button, 3)
        return button
    end
    local function ActionAvailable(control)
        if control.key == "available" then return (choosing or gearCallback ~= nil) and control.card.available end
        return choosing and control.card.available and control.card[control.key]
    end
    local function RenderActionFeedback(control)
        local amount = control.pressed and 1 or control.amount
        local color = control.color
        BlzFrameSetAlpha(control.glow, math.floor(amount * (control.pressed and 110 or 230)))
        if control.background then
            BlzFrameSetVertexColor(control.background, BlzConvertColor(255,
                control.pressed and 165 or 255, control.pressed and 165 or 255, control.pressed and 165 or 255))
        end
        if control.label then
            BlzFrameSetTextColor(control.label, BlzConvertColor(255,
                math.floor(255 + (color[1] - 255) * amount),
                math.floor(255 + (color[2] - 255) * amount),
                math.floor(255 + (color[3] - 255) * amount)))
        end
    end
    local function ResetActionFeedback()
        -- Mouse events only restyle local frames and never touch gameplay state.
        for _, control in ipairs(actionFeedback) do
            control.hovered, control.pressed, control.amount = false, false, 0
            RenderActionFeedback(control)
        end
        if actionTooltip then BlzFrameSetVisible(actionTooltip, false) end
    end
    local function AnimateActionFeedback()
        for _, control in ipairs(actionFeedback) do
            local target = control.hovered and ActionAvailable(control) and 1 or 0
            if not ActionAvailable(control) then control.hovered, control.pressed = false, false end
            if control.amount ~= target then
                control.amount = target
                RenderActionFeedback(control)
            end
        end
    end
    -- Hover feedback switches once per enter/leave. A 0.02-second fade rewrote the
    -- frames under the cursor 50 times a second and made the cursor flicker to the
    -- screen's top-right corner while it rested on a card.
    local function StartActionAnimation()
        local ok, message = pcall(AnimateActionFeedback)
        if not ok then
            pcall(ResetActionFeedback)
            print("[AnyasLongNight] Button feedback: " .. tostring(message))
        end
    end
    local function BindActionFeedback(card, key, button, background, label, name, color, tooltip)
        -- A transparent FRAME still has a mouse surface over its parent button.
        -- BACKDROP keeps the border's shared geometry/alpha without an input surface.
        local glow = BlzCreateFrameByType("BACKDROP", name, button, "", 0)
        BlzFrameSetTexture(glow, "AnyasLongNightUI\\Transparent.tga", 0, true)
        BlzFrameSetAllPoints(glow, button)
        BlzFrameSetLevel(glow, 1)
        BlzFrameSetEnable(glow, false)
        BlzFrameSetAlpha(glow, 0)
        -- Existing UI textures are solid swatches, so draw a hollow border from
        -- four strips instead of placing a filled rectangle over the button.
        local isCard = key == "available"
        local width = isCard and 0.212 or key == "rerollAvailable" and 0.108 or 0.09
        local height, inset, thickness = isCard and cardHeight or 0.03, isCard and 0.008 or 0.002,
            isCard and 0.0025 or 0.0015
        for _, edge in ipairs({{"Top", FRAMEPOINT_TOPLEFT, inset, -inset, width - 2 * inset, thickness},
            {"Bottom", FRAMEPOINT_BOTTOMLEFT, inset, inset, width - 2 * inset, thickness},
            {"Left", FRAMEPOINT_TOPLEFT, inset, -inset, thickness, height - 2 * inset},
            {"Right", FRAMEPOINT_TOPRIGHT, -inset, -inset, thickness, height - 2 * inset}}) do
            local strip = BlzCreateFrameByType("BACKDROP", name .. edge[1], glow, "", 0)
            BlzFrameSetPoint(strip, edge[2], glow, edge[2], edge[3], edge[4])
            BlzFrameSetSize(strip, edge[5], edge[6])
            BlzFrameSetTexture(strip, "AnyasLongNightUI\\Ready.tga", 0, true)
            BlzFrameSetVertexColor(strip, BlzConvertColor(255, 255,
                key == "excludeAvailable" and 190 or 255, key == "excludeAvailable" and 120 or 255))
            BlzFrameSetEnable(strip, false)
        end
        if label then BlzFrameSetLevel(label, 2) end
        local control = {card = card, key = key, button = button, background = background, label = label,
            glow = glow, color = color, amount = 0, hovered = false, pressed = false}
        actionFeedback[#actionFeedback + 1] = control
        local function LocalEvent(event, action)
            Bind(button, event, function()
                if SurvivorUtil.IsLocalPlayer() then action() end
            end)
        end
        LocalEvent(FRAMEEVENT_MOUSE_ENTER, function()
            if not ActionAvailable(control) then return end
            -- A direct move between siblings must not retain the old pressed state.
            for _, other in ipairs(actionFeedback) do
                local wasPressed = other.pressed
                other.hovered, other.pressed = false, false
                if wasPressed then RenderActionFeedback(other) end
            end
            control.hovered = true
            if tooltip then
                BlzFrameClearAllPoints(actionTooltip)
                BlzFrameSetPoint(actionTooltip, FRAMEPOINT_BOTTOM, button, FRAMEPOINT_TOP, 0, 0.008)
                BlzFrameSetText(actionTooltipText, tooltip)
            end
            BlzFrameSetVisible(actionTooltip, tooltip ~= nil)
            StartActionAnimation()
        end)
        LocalEvent(FRAMEEVENT_MOUSE_LEAVE, function()
            local wasHovered = control.hovered
            control.hovered, control.pressed = false, false
            RenderActionFeedback(control)
            if wasHovered then BlzFrameSetVisible(actionTooltip, false) end
            StartActionAnimation()
        end)
        LocalEvent(FRAMEEVENT_MOUSE_DOWN, function()
            if not ActionAvailable(control) then return end
            control.pressed = true; RenderActionFeedback(control)
        end)
        LocalEvent(FRAMEEVENT_MOUSE_UP, function()
            control.pressed = false; RenderActionFeedback(control)
        end)
    end
    SurvivorChoiceUI.ResetFeedback = ResetActionFeedback
    -- The three cards with their reroll/exclude buttons, built on SurvivorUI's modal panel.
    function SurvivorChoiceUI.Build(parent, frames, owner)
        actions = owner
        panel, shade, resultBackdrop = frames.panel, frames.shade, frames.resultBackdrop
        local Text, Backdrop, FramedPanel, ReleaseFocus = SurvivorUtil.TextFrame, SurvivorUtil.Backdrop, SurvivorUtil.FramedPanel, SurvivorUtil.ReleaseFocus
        heading = Text(panel, "AnyasLongNightHeading", 0.68, 0.04, 0, -0.005)
        note = Text(panel, "AnyasLongNightNote", 0.70, 0.016, 0, -0.405)
        rerollCounter = Text(panel, "AnyasLongNightRerollCount", 0.26, 0.021, -0.065, -0.378)
        BlzFrameSetLevel(rerollCounter, 5)
        for i = 1, SurvivorConfig.rerollCapacity do
            local pip = BlzCreateFrameByType("BACKDROP", "AnyasLongNightRerollPip" .. i, panel, "", 0)
            BlzFrameSetSize(pip, 0.011, 0.011)
            BlzFrameSetPoint(pip, FRAMEPOINT_TOP, panel, FRAMEPOINT_TOP, 0.08 + (i - 1) * 0.016, -0.382)
            BlzFrameSetTexture(pip, "ReplaceableTextures\\CommandButtons\\BTNReplay-Loop.blp", 0, true)
            BlzFrameSetEnable(pip, false)
            BlzFrameSetLevel(pip, 5)
            rerollPips[i] = pip
        end
        BlzFrameSetLevel(heading, 5)
        BlzFrameSetLevel(note, 5)
        actionTooltip = FramedPanel(parent, "HSChoiceActionTooltip", 716, 0.23, 0.060)
        BlzFrameSetLevel(actionTooltip, 30)
        actionTooltipText = Text(actionTooltip, "HSChoiceActionTooltipText", 0.194, 0.032, 0, -0.014)
        BlzFrameSetLevel(actionTooltipText, 3)
        BlzFrameSetVisible(actionTooltip, false)
        for i = 1, 3 do
            local slot = i
            local frame = Backdrop(panel, "EscMenuBackdrop", 100 + i, 0.212, cardHeight)
            BlzFrameSetPoint(frame, FRAMEPOINT_TOP, panel, FRAMEPOINT_TOP, (i - 2) * 0.23, cardTop)
            local button = ChoiceButton(frame, "AnyasLongNightCard" .. i)
            BlzFrameSetSize(button, 0.212, cardHeight)
            BlzFrameSetPoint(button, FRAMEPOINT_CENTER, frame, FRAMEPOINT_CENTER, 0, 0)
            -- A shared local feedback control supplies the card's mouse-over border.
            local icon = BlzCreateFrameByType("BACKDROP", "AnyasLongNightIcon" .. i, button, "", 0)
            BlzFrameSetSize(icon, 0.06, 0.06)
            BlzFrameSetPoint(icon, FRAMEPOINT_TOP, button, FRAMEPOINT_TOP, 0, -0.018)
            BlzFrameSetEnable(icon, false)
            -- Sibling buttons stay outside the card's selection hit area.
            local rerollFrame = Backdrop(panel, "QuestButtonBaseTemplate", 200 + i, 0.108, 0.03)
            BlzFrameSetPoint(rerollFrame, FRAMEPOINT_TOP, frame, FRAMEPOINT_BOTTOM, -0.052, -0.01)
            local reroll = ChoiceButton(rerollFrame, "AnyasLongNightReroll" .. i)
            BlzFrameSetSize(reroll, 0.108, 0.03)
            BlzFrameSetPoint(reroll, FRAMEPOINT_CENTER, rerollFrame, FRAMEPOINT_CENTER, 0, 0)
            local excludeFrame = Backdrop(panel, "QuestButtonBaseTemplate", 400 + i, 0.09, 0.03)
            BlzFrameSetPoint(excludeFrame, FRAMEPOINT_TOP, frame, FRAMEPOINT_BOTTOM, 0.059, -0.01)
            local exclude = ChoiceButton(excludeFrame, "AnyasLongNightExclude" .. i)
            BlzFrameSetAllPoints(exclude, excludeFrame)
            cards[i] = {frame = frame, button = button, icon = icon, rerollFrame = rerollFrame,
                excludeFrame = excludeFrame, exclude = exclude,
                excludeText = Text(exclude, "AnyasLongNightExcludeText" .. i, 0.082, 0.03, 0, 0),
                title = Text(button, "AnyasLongNightTitle" .. i, 0.185, 0.041, 0, -0.083),
                description = Text(button, "AnyasLongNightDescription" .. i, 0.178, 0.075, 0, -0.132),
                preview = Text(button, "AnyasLongNightPreview" .. i, 0.18, 0.032, 0, -0.209),
                hint = Text(button, "AnyasLongNightHint" .. i, 0.18, 0.015, 0, -0.249),
                reroll = reroll,
                rerollText = Text(reroll, "AnyasLongNightRerollText" .. i, 0.10, 0.03, 0, 0)}
            BindActionFeedback(cards[i], "available", button, nil, nil,
                "HSCardHover" .. i, {255, 220, 105}, nil)
            BindActionFeedback(cards[i], "rerollAvailable", reroll, rerollFrame, cards[i].rerollText,
                "HSRerollHover" .. i, {255, 220, 105}, "|cffffdc69이 후보를 다시 추첨|r\n리롤 기회 1회를 사용합니다.")
            BindActionFeedback(cards[i], "excludeAvailable", exclude, excludeFrame, cards[i].excludeText,
                "HSExcludeHover" .. i, {255, 165, 75}, "|cffffa54b이번 판에서 제외|r\n다시 등장하지 않습니다.")
            Bind(button, FRAMEEVENT_CONTROL_CLICK, function()
                if gearCallback and cards[slot].available then
                    ResetActionFeedback()
                    local callback = gearCallback
                    gearCallback = nil
                    ReleaseFocus(button)
                    -- A rejected click leaves the run modal open; keep its cards usable.
                    if callback(slot) == false and gearCallback == nil then gearCallback = callback end
                    return
                end
                if not choosing or not cards[slot].available then return end
                choosing = false
                ResetActionFeedback()
                ReleaseFocus(button)
                if actions.choose(slot) == false then choosing = true end
            end)
            Bind(reroll, FRAMEEVENT_CONTROL_CLICK, function()
                if not choosing or not cards[slot].rerollAvailable then return end
                ResetActionFeedback()
                ReleaseFocus(reroll)
                actions.reroll(slot)
            end)
            Bind(exclude, FRAMEEVENT_CONTROL_CLICK, function()
                if not choosing or not cards[slot].excludeAvailable then return end
                ResetActionFeedback()
                ReleaseFocus(exclude)
                actions.exclude(slot)
            end)
        end
    end
    local function SetRerollsVisible(visible)
        BlzFrameSetVisible(rerollCounter, visible)
        for _, pip in ipairs(rerollPips) do BlzFrameSetVisible(pip, visible) end
    end
    -- Gear cards show three set lines (element/name, thresholds, linked weapons).
    local function LayoutCardText(card, evolution, gear, upgrade)
        BlzFrameSetSize(card.description, 0.178, evolution and 0.085 or gear and 0.069 or upgrade and 0.03 or 0.047)
        BlzFrameClearAllPoints(card.preview)
        BlzFrameSetSize(card.preview, 0.18, evolution and 0.022 or gear and 0.044 or upgrade and 0.077 or 0.06)
        BlzFrameSetPoint(card.preview, FRAMEPOINT_TOP, card.button, FRAMEPOINT_TOP, 0, evolution and -0.219 or gear and -0.203 or upgrade and -0.168 or -0.184)
    end
    function SurvivorChoiceUI.ShowGearRewards(offers, stage, callback, title)
        ui.HidePanel()
        DisplayDamageBoard(false)
        SetVisible(resultBackdrop, false)
        SetRerollsVisible(false)
        BlzFrameSetVisible(heading, true)
        BlzFrameSetVisible(note, true)
        BlzFrameSetText(heading, "|cffffcc00" .. (title or string.format("경로 확보 %d/%d · 회수한 장비 중 하나 선택", stage, SurvivorConfig.stages)) .. "|r")
        BlzFrameSetText(note, "보유 무기 연계·장비 교체 후보 우선 · 선택한 장비는 확장 인벤토리에서 장착")
        for i = 1, 3 do
            local card, entry = cards[i], SurvivorEquipment.Get(offers[i])
            card.available, card.rerollAvailable, card.excludeAvailable = entry ~= nil, false, false
            BlzFrameSetVisible(card.frame, entry ~= nil)
            BlzFrameSetVisible(card.rerollFrame, false)
            BlzFrameSetVisible(card.excludeFrame, false)
            if entry then
                LayoutCardText(card, false, true)
                local summary, setSummary = SurvivorEquipment.Summary(entry.id)
                BlzFrameClearAllPoints(card.frame)
                BlzFrameSetPoint(card.frame, FRAMEPOINT_TOP, panel, FRAMEPOINT_TOP, (i - 2) * 0.23, cardTop)
                BlzFrameSetTexture(card.icon, entry.icon, 0, true)
                BlzFrameSetText(card.title, SurvivorEquipment.Name(entry.id))
                BlzFrameSetText(card.description, summary .. "\n" .. entry.description)
                BlzFrameSetText(card.preview, setSummary)
                BlzFrameSetText(card.hint, "클릭하여 장비 획득")
            end
        end
        gearCallback = callback
        BlzFrameSetVisible(panel, not ui.InventoryVisible())
        BlzFrameSetVisible(shade, not ui.InventoryVisible())
        BlzFrameSetAlpha(shade, 185)
        RefreshAround()
    end
    function SurvivorChoiceUI.ShowChoices(offers, rewardLevel, build, remaining, rerollsRemaining)
        ResetActionFeedback()
        ui.HideExpedition()
        gearCallback = nil
        ui.SetRestVisible(false)
        DisplayDamageBoard(false)
        BlzFrameSetVisible(heading, true)
        BlzFrameSetVisible(note, true)
        local full = #build.weapons >= SurvivorConfig.weaponSlots and " · 신규 무기 획득 불가" or ""
        BlzFrameSetText(heading, string.format("|cffffcc00레벨 %d · 무기 %d/%d · 장신구 %d/%d%s|r",
            rewardLevel, #build.weapons, SurvivorConfig.weaponSlots, #build.trinkets, SurvivorConfig.trinketSlots, full))
        local extra = remaining > 0 and (" · 이후 선택 " .. remaining .. "회") or ""
        if not build.evolutionOffer then extra = extra .. " · 강화·신규 후보 각 1장 보장" end
        if build.evolutionOffer then extra = extra .. " · 최고 레벨 무기 진화" end
        BlzFrameSetText(note, "제외: 새 후보·진화만 · 이번 판 재등장 없음" .. extra)
        SetRerollsVisible(true)
        BlzFrameSetText(rerollCounter, string.format("|cffffcc00리롤 %d/%d · 제외 %d/%d|r", rerollsRemaining, SurvivorConfig.rerollCapacity, build.excludesRemaining, SurvivorConfig.excludesPerRun))
        for i, pip in ipairs(rerollPips) do
            BlzFrameSetAlpha(pip, i <= rerollsRemaining and 255 or 45)
        end
        SetVisible(resultBackdrop, false)
        SurvivorResultUI.HideActions()
        for i = 1, 3 do
            local id, card = offers[i], cards[i]
            card.available = id ~= nil
            card.rerollAvailable = id ~= nil and rerollsRemaining > 0 and SurvivorAugments.CanReroll(build, offers, i)
            card.excludeAvailable = SurvivorAugments.CanExclude(build, offers, i)
            BlzFrameSetVisible(card.frame, id ~= nil)
            BlzFrameSetVisible(card.rerollFrame, id ~= nil)
            BlzFrameSetVisible(card.excludeFrame, id ~= nil)
            BlzFrameSetEnable(card.exclude, card.excludeAvailable)
            BlzFrameSetAlpha(card.excludeFrame, card.excludeAvailable and 255 or 100)
            BlzFrameSetText(card.excludeText, card.excludeAvailable and ("제외 (" .. build.excludesRemaining .. ")") or "제외 불가")
            BlzFrameSetEnable(card.reroll, card.rerollAvailable)
            BlzFrameSetAlpha(card.rerollFrame, card.rerollAvailable and 255 or 120)
            BlzFrameSetText(card.rerollText, card.rerollAvailable and ("리롤 (" .. rerollsRemaining .. ")") or rerollsRemaining <= 0 and "횟수 소진" or "후보 없음")
            if id ~= nil then
                local augment = SurvivorAugments.Get(id)
                BlzFrameClearAllPoints(card.frame)
                BlzFrameSetPoint(card.frame, FRAMEPOINT_TOP, panel, FRAMEPOINT_TOP, (i - (#offers + 1) / 2) * 0.23, cardTop)
                local weapon = augment.kind == "weapon" or augment.kind == "evolution"
                local upgrade = augment.kind == "weapon" and SurvivorAugments.Level(build, id) > 0
                LayoutCardText(card, augment.kind == "evolution", false, upgrade)
                BlzFrameSetTexture(card.icon, augment.icon, 0, true)
                local kind = weapon and (augment.kind == "evolution" and "[무기 진화]" or "[무기]")
                    or augment.kind == "trinket" and "[장신구]" or "[회복]"
                local color = weapon and "|cffffd77d" or "|cff8adbe8"
                BlzFrameSetText(card.title, color .. kind .. "|r\n"
                    .. (augment.element and (SurvivorAugments.ElementTag(augment.element) .. " ") or "") .. color .. augment.name .. "|r")
                BlzFrameSetText(card.description, SurvivorAugmentsText.ChoiceLabel(id, build) .. "\n"
                    .. (upgrade and SurvivorAugments.WeaponTags(id) or SurvivorAugments.Description(id)))
                BlzFrameSetText(card.preview, augment.kind == "evolution" and "진화 선택 후 변경 불가" or SurvivorAugmentsText.Preview(id, build))
                BlzFrameSetText(card.hint, "클릭하여 선택")
            end
        end
        choosing = true
        BlzFrameSetVisible(shade, not ui.InventoryVisible())
        BlzFrameSetAlpha(shade, 185)
        BlzFrameSetVisible(panel, not ui.InventoryVisible())
        -- Hide the previous HUD in this event, before either native UI observer
        -- ticks. Its higher-level loot/speech frames can overlap a card's edge.
        RefreshAround()
    end
    -- The result screen replaces the cards: no card stays clickable behind it.
    function SurvivorChoiceUI.HideForResult()
        SetRerollsVisible(false)
        BlzFrameSetVisible(heading, false)
        BlzFrameSetVisible(note, false)
        for i = 1, 3 do
            cards[i].available, cards[i].rerollAvailable = false, false
            BlzFrameSetVisible(cards[i].frame, false)
            BlzFrameSetVisible(cards[i].rerollFrame, false)
            BlzFrameSetVisible(cards[i].excludeFrame, false)
        end
    end
    function SurvivorChoiceUI.DebugCards()
        for i, card in ipairs(cards) do
            print(string.format("[card %d] visible=%s size=%.3fx%.3f alpha=%d",
                i, tostring(BlzFrameIsVisible(card.frame)), BlzFrameGetWidth(card.frame),
                BlzFrameGetHeight(card.frame), BlzFrameGetAlpha(card.frame)))
        end
    end
end
