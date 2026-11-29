-- Original side story leading to the campaign meeting, not a canonical retelling.
-- This module decides which scene plays, what is said and what the run remembers;
-- SurvivorScene stages it (actors, portraits, camera, choreography).
SurvivorStory = {
    title = "포세이큰: 안야의 긴 밤",
    premise = "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 목격됐다.\n안야가 길을 여는 동안, 퓨트리스는 그가 남긴 흔적을 살핀다.\n그가 왜 홀로 서쪽으로 걷는지는 아직 모른다.",
    notice = "공식 캠페인의 첫 만남 이전을 상상한 창작 외전",
    heroModel = [[Units\Forsaken\HeroAnya\HeroAnya.mdl]],
    -- Garek (Ugrk), the campaign's awakening Forsaken; the dialogue still never names him.
    figureModel = [[Units\Forsaken\Hero_ForsakenGarek\Hero_ForsakenGarek.mdl]],
    -- User-provided built-in Forsaken model; resolved from the game's own assets.
    putressModel = [[Units\Forsaken\Hero_Putress\Hero_Putress.mdl]],
    transportModel = SurvivorStageData.models.transport,
    supplyModel = SurvivorStageData.models.supply,
    -- The portrait proxies of the speakers (SurvivorScene).
    portraitIds = SurvivorScene.portraitIds,
    -- Each stage's clue, next goal and scenes, with their direction, live in SurvivorStageData.
}
do
    local Scene = SurvivorScene
    -- Shared wording (SurvivorStageData.texts.story). A discovery's replacement lines are
    -- spoken by the pair the stage scenes always cast: Putress observes, Anya replies.
    local texts, finish = SurvivorStageData.texts.story, SurvivorStageData.texts.story.finish
    local observer, replier = SurvivorConfig.heroes.putress.name, SurvivorConfig.heroes.anya.name
    -- The model of each actor a scene direction names (SurvivorStageData direction casts).
    local actorModels = {anya = SurvivorStory.heroModel, putress = SurvivorStory.putressModel,
        figure = SurvivorStory.figureModel, cart = SurvivorStory.transportModel}
    -- The run's story record (journal clues and transcript). Reset swaps in a fresh
    -- NewRun(), so a new field needs no second reset list.
    local function NewRun()
        return {currentStage = 1, clues = {}, dialogue = {}, remembered = {}}
    end
    local run = NewRun()
    -- These preferences survive a retry; the current run's transcript does not.
    local summaryMode, seenScenes = false, {}
    -- Everything the story asks of the layers above it: the expedition's findings and
    -- journal notes, and the conversation/speech UI. Those modules load after the story,
    -- so each call is late-bound (the same port shape as SurvivorCombat's outside).
    local outside = {
        Journal = function(index) return SurvivorExpedition.Journal(index) end,
        Finding = function(index) return SurvivorExpedition.GetFinding(index) end,
        -- A scene-specific reply when the expedition has one, otherwise its plain reply.
        Reply = function(index)
            return SurvivorExpedition.GetSceneReply and SurvivorExpedition.GetSceneReply(index)
                or SurvivorExpedition.GetReply(index)
        end,
        ClearSpeech = function() return SurvivorUI.ClearSpeech() end,
        ShowConversation = function(...) return SurvivorUI.ShowConversation(...) end,
    }
    function SurvivorStory.SetSummaryMode(enabled) summaryMode = enabled == true end
    function SurvivorStory.SetStage(index) run.currentStage = index end
    function SurvivorStory.Remember(speaker, text)
        local key = run.currentStage .. ":" .. speaker .. ":" .. text
        if run.remembered[key] then return end
        run.remembered[key] = true
        run.dialogue[run.currentStage] = run.dialogue[run.currentStage] or {}
        run.dialogue[run.currentStage][#run.dialogue[run.currentStage] + 1] = {speaker = speaker, text = text}
    end
    -- The open scene's release (SurvivorScene): actors, portraits, camera and sounds.
    SurvivorStory.Cleanup = Scene.Cleanup
    function SurvivorStory.Reset()
        -- Reset the run's story record even when scene cleanup fails, as Expedition.Reset does.
        local cleaned, cleanupError = pcall(SurvivorStory.Cleanup)
        run = NewRun()
        local cleared, clearError = pcall(outside.ClearSpeech)
        local errors = {}
        if not cleaned then errors[#errors + 1] = tostring(cleanupError) end
        if not cleared then errors[#errors + 1] = "speech: " .. tostring(clearError) end
        if #errors > 0 then error(table.concat(errors, "\n"), 0) end
    end
    function SurvivorStory.Record(index)
        local entry = assert(SurvivorStageData.stages[index], "Unknown story stage").story
        run.clues[index] = {name = SurvivorStage.Get(index).name,
            text = entry.clue .. (entry.nextGoal and string.format(texts.nextGoal, entry.nextGoal) or "")}
    end
    function SurvivorStory.JournalChapters()
        local chapters = {}
        for i = 1, #SurvivorStageData.stages do
            local clue, extra, pages = run.clues[i], outside.Journal(i), {}
            if clue or extra ~= "" then
                pages[#pages + 1] = (clue and clue.text or texts.noRoute)
                    .. (extra ~= "" and "\n\n" .. extra or "")
            end
            for _, line in ipairs(run.dialogue[i] or {}) do
                pages[#pages + 1] = line.speaker .. "\n" .. line.text
            end
            if #pages > 0 then chapters[#chapters + 1] = {title = SurvivorStage.Get(i).name, pages = pages} end
        end
        return chapters
    end
    local function Page(speaker, text) return {speaker = speaker, text = text} end
    -- A scene's own copy of its pages (SurvivorStageData), which it may replace per page.
    local function CopyPages(source)
        local pages = {}
        for i, page in ipairs(source) do pages[i] = Page(page.speaker, page.text) end
        return pages
    end
    local function RememberPages(pages)
        for _, page in ipairs(pages) do SurvivorStory.Remember(page.speaker, page.text) end
    end
    local function Conversation(key, title, pages, summary, onComplete, onPage, hero, finishLabel)
        -- Include the actual branch in the key: a newly discovered clue deserves its full scene.
        local parts = {key}
        for _, page in ipairs(pages) do parts[#parts + 1] = page.speaker .. ":" .. page.text end
        key = table.concat(parts, "\n")
        RememberPages(pages)
        local concise = summaryMode and seenScenes[key] == true
        local shown = concise and {Page(texts.summarySpeaker, summary)} or pages
        local function RenderPage(page)
            local ok, message = pcall(function()
                Scene.SelectSpeaker(shown[page].speaker)
                if onPage then onPage(concise and #pages or page, concise) end
            end)
            if not ok then error(Scene.Error(message), 0) end
        end
        local ok, message = pcall(function()
            Scene.BeginPortraits(hero or Scene.HiddenHero(), not concise)
            outside.ShowConversation(concise and string.format(texts.summaryTitle, title) or title, shown, function()
                seenScenes[key] = true
                onComplete()
            end, RenderPage, Scene.CloseHook(), finishLabel)
        end)
        if not ok then error(Scene.Error(message), 0) end
    end
    -- Opens a staged scene: its cast and props around the stage's scene point. Returns the
    -- centre, the actors by name and the page-dependent props.
    local function Stage(hero, content, finding)
        local x, y = Scene.Begin(hero)
        local actors = Scene.Cast(content.direction.cast, actorModels, x, y)
        return x, y, actors, Scene.PlaceProps(content.props, x, y, finding)
    end
    -- The page renderer of a staged scene: its direction, then the page props once the moves end.
    local function Render(direction, actors, x, y, placed)
        return function(page, concise)
            Scene.Direct(direction, actors, x, y, page, concise, placed and #placed > 0
                and function() Scene.PageProps(placed, page) end or nil)
        end
    end
    function SurvivorStory.ShowBriefing(hero, onComplete)
        if type(hero) == "function" and onComplete == nil then onComplete, hero = hero, nil end
        SurvivorStory.Cleanup()
        local content = SurvivorStageData.briefing
        local pages = CopyPages(content.pages)
        Scene.Run(function()
            local render
            if hero then
                local x, y, actors = Stage(hero, content, true)
                render = Render(content.direction, actors, x, y)
            end
            Conversation("briefing", content.title, pages, content.summary, onComplete, render, hero, finish.prepare)
        end)
    end
    function SurvivorStory.ShowInterlude(index, hero, onComplete)
        run.currentStage = index
        local story = SurvivorStageData.stages[index].story
        local content = assert(story.interlude, "Unknown interlude")
        local pages = CopyPages(content.pages)
        -- Optional discoveries change what Anya knows, never invent a completed search.
        -- A finding replaces the first line, its reply the second, and a follow-up the third
        -- where the default line would no longer answer the changed reply.
        local finding = outside.Finding(index)
        local reply = finding and outside.Reply(index)
        if finding then pages[1] = Page(observer, content.observation) end
        if reply then pages[2] = Page(replier, reply) end
        if finding and content.followUp then pages[3] = Page(observer, content.followUp) end
        -- Every discovery branch closes on the same concrete route and shared task.
        Scene.Run(function()
            local x, y, actors, placed = Stage(hero, content, finding)
            local summary = (finding or content.summary) .. (reply and string.format(texts.replyLine, replier, reply) or "")
                .. string.format(texts.nextGoal, story.nextGoal)
            Conversation("interlude" .. index, SurvivorStage.Get(index).name, pages, summary, function()
                SurvivorStory.Record(index)
                onComplete()
            end, Render(content.direction, actors, x, y, placed), hero, finish.reward)
        end)
    end
    -- Arrival scenes open stages 2-5 in the new place. They never repeat the previous
    -- scene's destination line; they set the mood and hint at the stage boss.
    function SurvivorStory.ShowArrival(index, hero, onComplete)
        local content = assert(SurvivorStageData.stages[index].story.arrival, "Unknown arrival scene")
        run.currentStage = index
        SurvivorStory.Cleanup()
        local pages = CopyPages(content.pages)
        Scene.Run(function()
            local render
            if hero then
                -- Scene-only props: the stage keeps its own landmarks once combat begins.
                local x, y, actors = Stage(hero, content, true)
                render = Render(content.direction, actors, x, y)
            end
            Conversation("arrival" .. index, SurvivorStage.Get(index).name, pages,
                content.summary .. string.format(texts.currentGoal, SurvivorStage.Get(index).mission),
                onComplete, render, hero, finish.prepare)
        end)
    end
    function SurvivorStory.ShowEnding(hero, onComplete)
        local last = SurvivorConfig.stages
        local content = SurvivorStageData.stages[last].story.ending
        run.currentStage = last
        Scene.Run(function()
            local x, y, actors = Stage(hero, content, true)
            -- Pale but recognizable; he must already lie still when the scene fades in.
            local figure = actors.figure
            BlzSetSpecialEffectColor(figure, 150, 155, 150)
            BlzPlaySpecialEffect(figure, ANIM_TYPE_DEATH)
            BlzSetSpecialEffectTimeScale(figure, 4)
            local pages = CopyPages(content.pages)
            if outside.Finding(last) then
                for page, line in pairs(content.findingPages or {}) do pages[page] = Page(line.speaker, line.text) end
            end
            Conversation("ending", content.title, pages, content.summary, function()
                SurvivorStory.Record(last)
                onComplete()
            end, Render(content.direction, actors, x, y), hero, finish.result)
        end)
    end
end
