-- The result screen inside SurvivorUI's result backdrop: heading, the summary columns,
-- six page tabs, the clue journal with its page/chapter controls, and the restart/next
-- and retry actions. SurvivorUI owns the modal shade, panel and backdrop, decides when
-- the screen opens, and binds its frame-event helper here once.
SurvivorResultUI = {}
do
    local Text, ReleaseFocus = SurvivorUtil.TextFrame, SurvivorUtil.ReleaseFocus
    local Bind
    local resultBackdrop, resultHeading, resultNote
    local resultSummaryInfo, resultSummaryDamage, resultSummaryRest
    local resultTabs, resultPages = {}, {}
    local journalPages, journalIndex, currentResultPage = {}, 1, 1
    local journalChapters, journalChapter = {}, 1
    local journalPrevious, journalNext, chapterPrevious, chapterNext, journalPosition
    local restartButton, retrySame
    local restartCallback, nextCallback, retryCallback, canRetryCallback
    -- The result pages in tab order; every page index is named here once.
    local tabs = {
        {key = "summary", label = "요약"}, {key = "weapons", label = "무기"}, {key = "trinkets", label = "장신구"},
        {key = "record", label = "기록"}, {key = "journal", label = "수색"}, {key = "hits", label = "피격"},
    }
    local PAGE = {}
    for index, tab in ipairs(tabs) do PAGE[tab.key] = index end
    function SurvivorResultUI.Bind(ui) Bind = ui.Bind end
    local function ResultVisible()
        local state = RunSession.GetState()
        return state == "FINISHED" or state == "STAGE_CLEAR"
    end
    local function RenderResultPage(index)
        if not resultPages[index] then return end
        if index == PAGE.journal and #journalChapters > 0 then
            journalPages = journalChapters[journalChapter].pages
            journalIndex = math.min(journalIndex, #journalPages)
            resultPages[PAGE.journal] = "|cffffcc00" .. journalChapters[journalChapter].title .. "|r\n\n" .. journalPages[journalIndex]
        end
        currentResultPage = index
        local summary = index == PAGE.summary
        BlzFrameSetVisible(resultNote, not summary)
        for _, frame in ipairs({resultSummaryInfo, resultSummaryDamage, resultSummaryRest}) do
            BlzFrameSetVisible(frame, summary)
        end
        BlzFrameSetTextAlignment(resultNote, TEXT_JUSTIFY_TOP, TEXT_JUSTIFY_LEFT)
        BlzFrameSetSize(resultNote, 0.55, index == PAGE.journal and 0.160 or 0.195)
        BlzFrameSetText(resultNote, resultPages[index])
        if journalPosition then
            local visible = index == PAGE.journal and #journalChapters > 0
            for _, frame in ipairs({journalPrevious, journalNext, chapterPrevious, chapterNext, journalPosition}) do
                BlzFrameSetVisible(frame, visible)
            end
            if visible then
                BlzFrameSetText(journalPosition, string.format("%d/%d장 · %d/%d쪽", journalChapter, #journalChapters, journalIndex, #journalPages))
                BlzFrameSetEnable(journalPrevious, journalIndex > 1)
                BlzFrameSetEnable(journalNext, journalIndex < #journalPages)
                BlzFrameSetEnable(chapterPrevious, journalChapter > 1)
                BlzFrameSetEnable(chapterNext, journalChapter < #journalChapters)
            end
        end
        for i, tab in ipairs(resultTabs) do
            BlzFrameSetText(tab.frame, (i == index and "|cffffcc00" or "|cffffffff") .. tab.label .. "|r")
        end
    end
    function SurvivorResultUI.NavigateJournal(pageDelta, chapterDelta)
        if currentResultPage ~= PAGE.journal or #journalChapters == 0 then return end
        if chapterDelta ~= 0 then
            journalChapter = math.max(1, math.min(#journalChapters, journalChapter + chapterDelta))
            journalIndex = 1
        else journalIndex = math.max(1, math.min(#journalChapters[journalChapter].pages, journalIndex + pageDelta)) end
        RenderResultPage(PAGE.journal)
    end
    -- Heading, summary columns, tabs and the journal controls inside the backdrop.
    function SurvivorResultUI.Build(backdrop)
        resultBackdrop = backdrop
        resultHeading = Text(resultBackdrop, "AnyasLongNightResultHeading", 0.55, 0.028, 0, -0.020)
        resultNote = Text(resultBackdrop, "AnyasLongNightResultNote", 0.55, 0.165, 0, -0.082)
        BlzFrameSetLevel(resultHeading, 3)
        BlzFrameSetLevel(resultNote, 3)
        resultSummaryInfo = Text(resultBackdrop, "HSResultSummaryInfo", 0.255, 0.145, -0.145, -0.092)
        resultSummaryDamage = Text(resultBackdrop, "HSResultSummaryDamage", 0.255, 0.145, 0.145, -0.092)
        resultSummaryRest = Text(resultBackdrop, "HSResultSummaryRest", 0.55, 0.040, 0, -0.242)
        for _, frame in ipairs({resultSummaryInfo, resultSummaryDamage, resultSummaryRest}) do
            BlzFrameSetTextAlignment(frame, TEXT_JUSTIFY_TOP, TEXT_JUSTIFY_LEFT)
            BlzFrameSetLevel(frame, 3)
        end
        for i, page in ipairs(tabs) do
            local index, label = i, page.label
            local tab = BlzCreateFrame("ScriptDialogButton", resultBackdrop, 0, 500 + i)
            BlzFrameSetSize(tab, 0.078, 0.027)
            BlzFrameSetPoint(tab, FRAMEPOINT_TOP, resultBackdrop, FRAMEPOINT_TOP, (i - (#tabs + 1) / 2) * 0.087, -0.050)
            BlzFrameSetLevel(tab, 3)
            resultTabs[i] = {frame = tab, label = label}
            Bind(tab, FRAMEEVENT_CONTROL_CLICK, function()
                if not ResultVisible() then return end
                ReleaseFocus(tab)
                RenderResultPage(index)
            end)
        end
        local function JournalButton(context, x, label, pageDelta, chapterDelta)
            local button = BlzCreateFrame("ScriptDialogButton", resultBackdrop, 0, context)
            BlzFrameSetPoint(button, FRAMEPOINT_TOP, resultBackdrop, FRAMEPOINT_TOP, x, -0.250)
            BlzFrameSetSize(button, 0.074, 0.027)
            BlzFrameSetLevel(button, 3)
            BlzFrameSetText(button, label)
            Bind(button, FRAMEEVENT_CONTROL_CLICK, function()
                if not ResultVisible() then return end
                ReleaseFocus(button)
                SurvivorResultUI.NavigateJournal(pageDelta, chapterDelta)
            end)
            BlzFrameSetVisible(button, false)
            return button
        end
        chapterPrevious = JournalButton(723, -0.226, "이전 장", 0, -1)
        journalPrevious = JournalButton(721, -0.140, "이전 쪽", -1, 0)
        journalNext = JournalButton(722, 0.140, "다음 쪽", 1, 0)
        chapterNext = JournalButton(724, 0.226, "다음 장", 0, 1)
        journalPosition = Text(resultBackdrop, "HSJournalPosition", 0.18, 0.022, 0, -0.253)
        BlzFrameSetLevel(journalPosition, 3)
    end
    -- The restart/next and retry buttons. SurvivorUI builds them after the choice cards;
    -- creation order is draw order within a level. actions = {restart, next, retry, canRetry}.
    function SurvivorResultUI.BuildActions(actions)
        restartCallback, nextCallback = actions.restart, actions.next
        retryCallback, canRetryCallback = actions.retry, actions.canRetry
        -- Keep the button inside its backdrop so the opaque result skin cannot cover it.
        restartButton = BlzCreateFrame("ScriptDialogButton", resultBackdrop, 0, 4)
        BlzFrameSetLevel(restartButton, 3)
        BlzFrameSetAlpha(restartButton, 255)
        BlzFrameSetSize(restartButton, 0.16, 0.036)
        BlzFrameSetPoint(restartButton, FRAMEPOINT_TOP, resultBackdrop, FRAMEPOINT_TOP, 0.14, -0.290)
        BlzFrameSetText(restartButton, "설정 변경")
        Bind(restartButton, FRAMEEVENT_CONTROL_CLICK, function()
            ReleaseFocus(restartButton)
            if RunSession.GetState() == "FINISHED" then restartCallback()
            elseif RunSession.GetState() == "STAGE_CLEAR" then nextCallback() end
        end)
        retrySame = BlzCreateFrame("ScriptDialogButton", resultBackdrop, 0, 720)
        BlzFrameSetSize(retrySame, 0.23, 0.036)
        BlzFrameSetPoint(retrySame, FRAMEPOINT_TOP, resultBackdrop, FRAMEPOINT_TOP, -0.08, -0.290)
        BlzFrameSetLevel(retrySame, 3)
        BlzFrameSetText(retrySame, "같은 설정으로 재도전")
        Bind(retrySame, FRAMEEVENT_CONTROL_CLICK, function()
            ReleaseFocus(retrySame)
            if RunSession.GetState() == "FINISHED" then retryCallback() end
        end)
        BlzFrameSetVisible(retrySame, false)
    end
    function SurvivorResultUI.HideActions() BlzFrameSetVisible(restartButton, false) end
    local titles = {defeated = "흔적이 끊겼다 · 다시 도전해 보세요", boss_defeated = "수색 완료 · 이름 모를 언데드",
        timeout = "시간 초과 · 흔적이 식어 버렸다", ["error"] = "실행 오류 · 게임 메시지를 확인하세요"}
    -- Fills every page from the run record (SurvivorUI.ShowResult) and opens the summary (or
    -- the hit log after a defeat). resting: a stage-clear rest screen, which keeps the run's
    -- level "current".
    function SurvivorResultUI.Show(reason, record, resting)
        local elapsed, kills, stage, bossTime = record.elapsed, record.kills, record.stage, record.bossTime
        local report, details = record.report, record.details
        journalPages, journalIndex, currentResultPage = {}, 1, 1
        journalChapters, journalChapter = {}, 1
        resultTabs[PAGE.journal].label = tabs[PAGE.journal].label
        local title = titles[reason] or "플레이 종료"
        if reason == "stage_clear" then title = "경로 확보 · " .. SurvivorStage.Get(stage).name end
        BlzFrameSetText(resultHeading, "|cffffcc00" .. title .. "|r")
        local summary = {"|cffffcc00진행 기록|r", string.format("스테이지  %d / %d", stage or 1, SurvivorConfig.stages)}
        if details then summary[#summary + 1] = details.difficulty .. " · " .. (resting and "현재 레벨 " or "종료 레벨 ") .. details.level end
        summary[#summary + 1] = string.format("총 전투 시간  %d:%02d", math.floor(elapsed / 60), math.floor(elapsed % 60))
        summary[#summary + 1] = string.format("처치  %d", kills)
        if bossTime then summary[#summary + 1] = string.format("보스 전투  %.1f초", bossTime) end
        local info = table.concat(summary, "\n\n  ")
        local title = SurvivorConfig.damageReport
        local damage = (report and report ~= "" and report or title.empty)
            :gsub("^" .. title.title, "|cffffcc00" .. title.title .. "|r"):gsub("\n", "\n\n  ")
        local rest = resting and "|cffffcc00휴식 안내|r · 확장 인벤토리에서 장비를 정리하세요.\n남은 장비는 다음 시작 지점에 보존 · 리롤 +" .. SurvivorConfig.rerollsPerStage .. " (최대 " .. SurvivorConfig.rerollCapacity .. ")" or ""
        BlzFrameSetText(resultSummaryInfo, info)
        BlzFrameSetText(resultSummaryDamage, damage)
        BlzFrameSetText(resultSummaryRest, rest)
        resultPages = {[PAGE.summary] = info .. "\n\n" .. damage .. (rest ~= "" and "\n\n" .. rest or "")}
        if details then
            local lines = {"|cffffcc00무기·진화|r"}
            for _, text in ipairs(details.weapons) do lines[#lines + 1] = text end
            resultPages[PAGE.weapons] = table.concat(lines, "\n")
            lines = {"|cffffcc00장신구|r"}
            if #details.trinkets == 0 then lines[#lines + 1] = "없음" end
            for _, text in ipairs(details.trinkets) do lines[#lines + 1] = text end
            resultPages[PAGE.trinkets] = table.concat(lines, "\n")
            lines = {"단계 / 레벨 / 처치 / 시간 / 보스전 / 탈출 발동"}
            for i, record in ipairs(details.stages) do
                lines[#lines + 1] = string.format("%d%s · Lv.%d · %d처치 · %d:%02d · %s · %d회", i, record.cleared and " 완료" or " 실패",
                    record.level, record.kills, math.floor(record.duration / 60), math.floor(record.duration % 60),
                    record.bossTime and string.format("%.1f초", record.bossTime) or "미등장", record.escapes or 0)
            end
            local first = details.firstEvolution
            lines[#lines + 1] = first and string.format("첫 진화 %d:%02d · Lv.%d · %s", math.floor(first.time / 60), math.floor(first.time % 60), first.level, first.name) or "첫 진화: 없음"
            lines[#lines + 1] = string.format("최대 관측: 적 %d · 전투 효과 %d (0.5초 간격) · 정지 시간 제외", details.peakEnemies or 0, details.peakVisuals or 0)
            resultPages[PAGE.record] = table.concat(lines, "\n")
            journalPages, journalIndex, currentResultPage = {}, 1, 1
            journalChapters = details.journalChapters or {}
            if #journalChapters == 0 then
                journalPages[1] = "아직 확인한 단서가 없습니다."
                journalChapters = {{title = "수색 기록", pages = journalPages}}
            end
            resultPages[PAGE.journal] = journalChapters[1].pages[1]
            resultPages[PAGE.record] = resultPages[PAGE.record] .. "\n그림자 탈출 발동 " .. (details.escapeUses or 0) .. "회"
            local history = SurvivorConfig.damageHistory
            resultPages[PAGE.hits] = string.format("|cffffcc00최근 %d초 · 최대 %d회 피격|r\n", history.window, history.entries) .. (details.damageHistory and details.damageHistory ~= "" and details.damageHistory or "기록된 피해 없음")
                .. "\n\n" .. (details.damageHint or "")
        end
        for i, tab in ipairs(resultTabs) do BlzFrameSetEnable(tab.frame, resultPages[i] ~= nil) end
        RenderResultPage(reason == "defeated" and resultPages[PAGE.hits] and PAGE.hits or PAGE.summary)
        BlzFrameClearAllPoints(restartButton)
        BlzFrameSetPoint(restartButton, FRAMEPOINT_TOP, resultBackdrop, FRAMEPOINT_TOP, reason == "stage_clear" and 0 or 0.14, -0.290)
        BlzFrameSetText(restartButton, reason == "stage_clear" and "다음 스테이지" or "설정 변경")
        BlzFrameSetVisible(retrySame, reason ~= "stage_clear" and canRetryCallback ~= nil and canRetryCallback())
        BlzFrameSetEnable(restartButton, true)
        BlzFrameSetAlpha(restartButton, 255)
        BlzFrameSetVisible(restartButton, true)
    end
end
