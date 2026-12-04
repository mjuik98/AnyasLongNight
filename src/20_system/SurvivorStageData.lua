-- Every stage's content in one place: its presentation (SurvivorStage.Get), the optional
-- expedition chapter (SurvivorExpedition) and its story scenes (SurvivorStory) with their
-- direction (SurvivorScene: where the actors stand and what each page does). The rules
-- (spawns, search layout and mode, boss advantage, risk reward) stay in
-- SurvivorConfig.encounters. Text that states a rule's number names it as {key}; the
-- values below fill it from the rule at load, so a changed number never leaves stale text.
-- texts also holds the words the run lifecycle and every UI module show (texts.ui).
SurvivorStageData = {
    -- Stock models the stage scenes place (story props and their stage landmarks).
    models = {
        footprint = [[Objects\Spawnmodels\Other\IllidanFootprint\IllidanSpawnFootPrint0.mdl]],
        grave = [[Doodads\Cityscape\Props\CityGrave\CityGrave0.mdl]],
        rubble = [[Doodads\Ruins\Rocks\CliffRubble_Single\CliffRubble_Single0.mdl]],
        crater = [[Doodads\Dungeon\Rocks\Cave_FieryCrator\Cave_FieryCrator.mdl]],
        gate = [[Doodads\LordaeronSummer\Terrain\Gate\Gate.mdl]],
        skeleton = [[Units\Undead\Skeleton\Skeleton.mdl]],
        tome = [[Objects\InventoryItems\tomeBrown\tomeBrown.mdl]],
        transport = [[Doodads\LordaeronSummer\Props\HayCart\HayCart.mdl]],
        supply = [[Objects\InventoryItems\PotionGreen\PotionGreen.mdl]],
    },
    -- Wording shared by every stage. %-codes are string.format slots the module fills at run
    -- time; {riskSeconds} is the risk challenge's duration, filled at load.
    texts = {
        -- SurvivorExpedition: journal, markers, notices and the status panel.
        expedition = {
            risk = {none = "미참여", active = "도전 중", survived = "생존 성공 · 장비 회수",
                interrupted = "중단 · 보상 없음", claimed = "성공 · %s"},
            penalty = "적 피해 +%d%%%s출현량 +%d%%",
            offer = "%s\n{riskSeconds}초 생존: %s 장비 택 1\n%s\n장소를 벗어나도 도전은 유지됩니다.",
            journal = {finding = "추가 단서: %s", noFinding = "추가 수색: 미확인",
                advantage = "\n공략 정보: %s · %s", used = "활용", held = "확보", risk = "\n봉인 조사: %s"},
            directions = {east = "동쪽", west = "서쪽", north = "북쪽", south = "남쪽"},
            searchMarker = "수색 · %s", searchStepMarker = "수색 · %s %d/%d", riskMarker = "위험 · %s (접근 후 수락)",
            recordSpeaker = "수색 기록",
            searchDone = "|cff70e6cc수색 완료 · 리롤 보충|r\n%s", searchDeadline = "|cff70e6cc수색 종료까지 %d초|r",
            status = {search = "|cff70e6cc선택 수색: %s|r · %s", searchEnds = "보스 등장 시 수색 종료 · |cffffcc00남은 %d초|r",
                hold = " (%.1f/%.0f초)", points = " (%d/%d)", risk = "|cffeb82f5위험: %s|r · %s",
                riskAccept = "접근 후 ‘조사 수락’ · 종료 %d초 · %s 장비", riskPenalty = "수락 후 {riskSeconds}초: %s",
                riskKeeps = "장소를 벗어나도 도전은 유지됩니다.", riskActive = "|cffeb82f5봉인 경보 %d초|r · %s"},
            -- The risk reward's gear choice (AnyasLongNight ExpeditionReward).
            rewardSource = "봉인 조사 보상", rewardTitle = "봉인 경보 해제 · %s 장비 하나 선택",
            searchColor = {90, 230, 200}, riskColor = {235, 130, 245},
        },
        -- SurvivorStory: journal pages, the summary page and the conversation buttons.
        story = {
            nextGoal = "\n다음 목표: %s", currentGoal = "\n이번 목표: %s", noRoute = "주요 경로: 아직 확보하지 못함",
            summarySpeaker = "수색 기록", summaryTitle = "%s · 요약", replyLine = "\n%s: %s",
            finish = {prepare = "수색 준비", reward = "보상 선택", result = "결과 보기"},
        },
        -- AnyasLongNight: the notice when a later stage begins and the hero is healed.
        stageHealed = "%s · 생명력 회복",
        -- The interface's own words, one table per UI module.
        ui = {
            -- SurvivorResultUI: tabs, journal navigation, actions, titles and every page.
            result = {
                tabs = {summary = "요약", weapons = "무기", trinkets = "장신구", record = "기록", journal = "수색", hits = "피격"},
                journal = {previousChapter = "이전 장", previousPage = "이전 쪽", nextPage = "다음 쪽", nextChapter = "다음 장",
                    position = "%d/%d장 · %d/%d쪽", empty = "아직 확인한 단서가 없습니다.", emptyTitle = "수색 기록"},
                buttons = {settings = "설정 변경", retrySame = "같은 설정으로 재도전", nextStage = "다음 스테이지"},
                titles = {defeated = "흔적이 끊겼다 · 다시 도전해 보세요", boss_defeated = "수색 완료 · 이름 모를 언데드",
                    timeout = "시간 초과 · 흔적이 식어 버렸다", ["error"] = "실행 오류 · 게임 메시지를 확인하세요"},
                fallbackTitle = "플레이 종료", stageClearTitle = "경로 확보 · %s",
                summary = {heading = "|cffffcc00진행 기록|r", stage = "스테이지  %d / %d",
                    currentLevel = "현재 레벨 ", finalLevel = "종료 레벨 ", elapsed = "총 전투 시간  %d:%02d",
                    kills = "처치  %d", bossTime = "보스 전투  %.1f초",
                    rest = "|cffffcc00휴식 안내|r · 확장 인벤토리에서 장비를 정리하세요.\n남은 장비는 다음 시작 지점에 보존 · 리롤 +%d (최대 %d)"},
                weaponsHeading = "|cffffcc00무기·진화|r", trinketsHeading = "|cffffcc00장신구|r", none = "없음",
                record = {header = "단계 / 레벨 / 처치 / 시간 / 보스전 / 탈출 발동",
                    row = "%d%s · Lv.%d · %d처치 · %d:%02d · %s · %d회", cleared = " 완료", failed = " 실패",
                    bossTime = "%.1f초", noBoss = "미등장", firstEvolution = "첫 진화 %d:%02d · Lv.%d · %s",
                    noEvolution = "첫 진화: 없음", peaks = "최대 관측: 적 %d · 전투 효과 %d (0.5초 간격) · 정지 시간 제외",
                    escapes = "\n그림자 탈출 발동 %d회"},
                hits = {heading = "|cffffcc00최근 %d초 · 최대 %d회 피격|r\n", empty = "기록된 피해 없음"},
            },
            -- SurvivorChoiceUI: growth cards, their reroll/exclude actions and gear reward cards.
            choice = {
                rerollHover = "|cffffdc69이 후보를 다시 추첨|r\n리롤 기회 1회를 사용합니다.",
                excludeHover = "|cffffa54b이번 판에서 제외|r\n다시 등장하지 않습니다.",
                gearHeading = "경로 확보 %d/%d · 회수한 장비 중 하나 선택",
                gearNote = "보유 무기 연계·장비 교체 후보 우선 · 선택한 장비는 확장 인벤토리에서 장착",
                gearHint = "클릭하여 장비 획득",
                heading = "|cffffcc00레벨 %d · 무기 %d/%d · 장신구 %d/%d%s|r", weaponsFull = " · 신규 무기 획득 불가",
                note = "제외: 새 후보·진화만 · 이번 판 재등장 없음", remaining = " · 이후 선택 %d회",
                guaranteed = " · 강화·신규 후보 각 1장 보장", evolution = " · 최고 레벨 무기 진화",
                counter = "|cffffcc00리롤 %d/%d · 제외 %d/%d|r",
                exclude = "제외 (%d)", excludeUnavailable = "제외 불가",
                reroll = "리롤 (%d)", rerollsSpent = "횟수 소진", rerollUnavailable = "후보 없음",
                kinds = {evolution = "[무기 진화]", weapon = "[무기]", trinket = "[장신구]", recovery = "[회복]"},
                evolutionFinal = "진화 선택 후 변경 불가", hint = "클릭하여 선택",
            },
            -- SurvivorLootUI: pickup mode, bag management and cleanup confirmation.
            loot = {
                pickup = "줍기: %s", pickupAll = "줍기: 전체", manage = "가방 정리",
                help = "가방 장비 클릭: 보관 잠금 / 해제\n장착·잠금 장비는 삭제되지 않습니다.",
                previous = "이전", following = "다음", common = "일반 정리", duplicate = "중복 정리",
                keep = "보존", keepFamily = "보존: %s", others = "나머지 정리", cancel = "취소",
                pending = "|cffffcc00미수령 보상 %d개 · 자동 소멸 없음|r", status = "%d/%d쪽 · %d/%d칸",
                locked = "[잠금] ", stored = "[보관] ", confirm = "%s %d개 삭제",
                kinds = {family = "%s 외", common = "일반", duplicate = "중복"},
            },
            -- SurvivorSetupUI: categories, guides, card states and the start controls.
            setup = {
                labels = {HERO = "영웅", DIFFICULTY = "난이도", WEAPON = "무기", TRINKET = "장신구"},
                locked = "%s · 준비 중", choose = "%s 선택",
                difficultyGuide = "처치한 적만큼 경험치를 획득합니다.\n왼쪽 목록에서 난이도를 고르세요.",
                difficultyStats = "적 출현량 %.0f%%\n생명력 %.0f%% · 공격력 %.0f%%\n공격 속도 %.0f%% · 이동 속도 %.0f%%",
                experience = "\n\n처치한 적만큼 경험치를 획득합니다.",
                guide = "고른 %s를 Lv.1로 보유하고 시작합니다.\n왼쪽 목록에서 하나를 고르세요.",
                startsOwned = "\n\nLv.1로 보유하고 시작합니다.", unselected = "미선택",
                summaryOn = "이미 본 대화: 요약 보기", summaryOff = "이미 본 대화: 전체 보기",
                start = "게임 시작", ready = "준비 완료", incomplete = "무기·장신구·난이도를\n모두 선택하세요.",
                graphics = " · DE 그래픽 권장", reset = "초기화",
            },
            -- SurvivorNarrativeUI: story buttons and footers, and the combat preparation step.
            narrative = {
                talentPending = "|cffffcc00특성 포인트 전달 대기 · 가방 확인|r",
                talentAvailable = "|cffffcc00특성 %d포인트 · 장비·특성에서 선택|r",
                preparationInterrupted = "|cffffcc00준비 중단 · 가방을 닫아 주세요.|r\n그다음 ‘수색 시작’을 다시 눌러 주세요.",
                closeBagFirst = "|cffffcc00가방을 먼저 닫아 주세요.|r\n수색 시작 전까지 시간은 멈춥니다.",
                countdown = "|cffffcc00수색 시작까지\n%d|r",
                startFailed = "|cffffcc00수색을 시작하지 못했습니다.|r\n‘수색 시작’을 다시 눌러 주세요.",
                continue = "계속", nextLine = "다음 대사", skipScene = "장면 건너뛰기", start = "수색 시작",
                conversationFooter = "|cff969696대사는 직접 넘깁니다 · F10 메뉴|r",
                controls = "우클릭 이동 · 무기는 자동 공격 · F10 메뉴\n", showScene = "장면 보기",
                mission = "|cff9bdbc0이번 목표|r\n", hint = "|cffffcc00구역 안내|r\n",
            },
            -- SurvivorUI: the combat HUD (boss bar, search ward), damage board title and risk button.
            hud = {
                enraged = "|cffff8060광폭화|r", ward = "|cff70e6cc수색 보호막 %.0f · %d초|r",
                boardTitle = "%s S%d/%d · %d:%02d · 리롤 %d/%d", acceptRisk = "조사 수락",
            },
            -- SurvivorNativeLoadout: weapon titles, talent and shadow escape tooltips.
            loadout = {
                evolved = "%s · 진화", talentPending = "|n포인트 전달 대기: %d개",
                escape = "치명적인 피해를 받을 시 %d%%의 생명력으로 생존합니다.|n주변 적이 적은 방향으로 최대 %d 거리 순간 이동하고, %g초|n동안 무적 상태가 됩니다.",
                escapeTitle = "그림자 탈출 · %s", escapeActive = "보호 중 · %d초", escapeReady = "사용 가능",
                escapeSpent = "소진 · 다음 스테이지에서 재충전",
            },
        },
    },
}
do
    local models = SurvivorStageData.models
    local function Page(speaker, text) return {speaker = speaker, text = text} end
    -- Scene props, placed relative to the scene centre. kind "scenery" belongs to the stage
    -- (SurvivorStage.SceneProp, keyed); kind "actor" belongs to the scene. hideFrom hides the
    -- prop from that page on (picked up), recolor changes its tint from a page on (inspected),
    -- needsFinding shows it only after the stage's expedition search was completed.
    local function Scenery(key, model, x, y, scale, options)
        local prop = {kind = "scenery", key = key, model = model, x = x, y = y, scale = scale}
        for name, value in pairs(options or {}) do prop[name] = value end
        return prop
    end
    local function Actor(model, x, y, scale, options)
        local prop = {kind = "actor", model = model, x = x, y = y, scale = scale}
        for name, value in pairs(options or {}) do prop[name] = value end
        return prop
    end
    local trailTint = {90, 95, 85}
    -- Scene direction (SurvivorScene.Cast and Direct), relative to the scene centre.
    --   cast: the actors in creation order, {actor, x, y, scale, speaker (portrait red,
    --     idle), hidden (transparent until a page shows it), yaw or facing {dy, dx}}.
    --   pages[i]: {moves, duration, cue ("steps"/"inspect" sounds), frame {x, y, distance}
    --     camera shot, show (hidden actors this page reveals)}. A page past the list repeats
    --     the last entry; a summary page plays the last page's entry at once.
    -- Move(actor, x, y, faceX, faceY, options): walk to (x, y) and face the point; options
    -- gesture ("spell" while standing), height and animated (false: carried, no walk cycle).
    local function Move(actor, x, y, faceX, faceY, options)
        local move = {actor = actor, x = x, y = y, face = {faceX, faceY}}
        for name, value in pairs(options or {}) do move[name] = value end
        return move
    end
    local function Speaker(actor, x, y, scale, turn)
        local member = {actor = actor, x = x, y = y, scale = scale, speaker = true}
        if type(turn) == "table" then member.facing = turn else member.yaw = turn end
        return member
    end
    -- The interlude closing a stage: Putress reads the trail, Anya answers, Putress inspects
    -- the stage's own detail (a sample, the order, the gate), then both set off.
    local function InterludeDirection(detail)
        return {
            cast = {Speaker("anya", -180, 80, 1, 0), Speaker("putress", 150, 130, 0.95, math.pi)},
            pages = {
                {moves = {Move("putress", 235, 170, 320, 295)}, duration = 0.54, cue = "steps", frame = {70, 160, 1320}},
                {moves = {Move("anya", -70, 145, 320, 295)}, duration = 0.54, cue = "steps", frame = {105, 210, 1120}},
                {moves = {Move("putress", 235, 170, detail.x, detail.y, {gesture = "spell"})}, duration = 0.48, cue = "inspect"},
                {moves = {Move("anya", 10, 220, 520, 360), Move("putress", 170, 210, 10, 220)},
                    duration = 0.66, cue = "steps", frame = {160, 230, 1320}},
            },
        }
    end
    -- The arrival opening stages 2-5: both walk in together, unless Putress already waits
    -- on the spot; the second page's speaker turns to the other, then both look ahead.
    local function ArrivalDirection(arrival)
        local waiting = arrival.putressWaits == true
        local marks = {anya = {-150, 90}, putress = waiting and {150, 175} or {110, 150}}
        local first = {Move("anya", marks.anya[1], marks.anya[2], 300, 360)}
        if not waiting then first[2] = Move("putress", marks.putress[1], marks.putress[2], 300, 360) end
        local speaker = arrival.pages[2].speaker == "안야" and "anya" or "putress"
        local other = speaker == "anya" and "putress" or "anya"
        local inspects = speaker == "putress"
        return {
            cast = {Speaker("anya", -430, -60, 1, {300, 520}),
                waiting and Speaker("putress", 150, 175, 0.95, {-235, -580}) or Speaker("putress", -330, -120, 0.95, {380, 520})},
            pages = {
                {moves = first, duration = 0.66, cue = "steps", frame = {0, 150, 1350}},
                {moves = {Move(speaker, marks[speaker][1], marks[speaker][2], marks[other][1], marks[other][2],
                    {gesture = inspects and "spell" or nil})}, duration = 0.48, cue = inspects and "inspect" or nil},
                {moves = {Move("anya", -30, 170, 400, 420), Move("putress", 120, 175, 400, 420)},
                    duration = 0.66, cue = "steps", frame = {90, 200, 1300}},
            },
        }
    end
    -- The ending: both approach the fallen figure; loading the cart and the departure
    -- toward the gate are separate pages reached only by a manual click.
    local function Departure(cartX, cartY)
        return {Move("cart", cartX, cartY, 660, 670, {animated = false}),
            Move("figure", cartX + 15, cartY + 10, 660, 670, {height = 75, animated = false}),
            Move("anya", cartX - 150, cartY + 35, 660, 670), Move("putress", cartX + 150, cartY + 35, 660, 670)}
    end
    local endingDirection = {
        cast = {Speaker("anya", -180, 80, 1, 0.8), Speaker("putress", 190, 130, 0.95, 2.4),
            {actor = "figure", x = 40, y = 280}, {actor = "cart", x = -230, y = 350, scale = 0.75, hidden = true}},
        pages = {
            {moves = {Move("anya", -70, 170, 40, 280)}, duration = 0.54, cue = "steps", frame = {20, 180, 1250}},
            {moves = {Move("putress", 120, 225, 40, 280)}, duration = 0.54, cue = "steps", frame = {20, 180, 1120}},
            -- Anya speaks here; she steps closer while Putress keeps watching the figure.
            {moves = {Move("anya", -20, 215, 40, 280)}, duration = 0.48, cue = "steps"},
            {moves = Departure(20, 290), duration = 0.66, cue = "steps", show = {"cart"}},
            {moves = Departure(400, 505), duration = 0.66, cue = "steps", show = {"cart"}, frame = {320, 420, 1450}},
        },
    }
    -- Stock doodad families for the stage dressing, resolved through the player's graphics
    -- mode. No imported model overrides.
    local grave = [[Doodads\Cityscape\Props\CityGrave\CityGrave]]
    local column = [[Doodads\Cityscape\Structures\City_ColumnSingle]]
    local ice = [[Doodads\Northrend\Rocks\North_IceClaw\North_IceClaw]]
    local rock = [[Doodads\Northrend\Rocks\North_Rocks\North_Rocks]]
    local bone = [[Doodads\Northrend\Props\North_Bones\North_Bones]]
    local broken = [[Doodads\Ashenvale\Structures\AshenBrokenColumn\AshenBrokenColumn]]
    local rubble = [[Doodads\Ruins\Rocks\CliffRubble_Single\CliffRubble_Single]]
    local ruinedColumn1 = column .. "1_Ruined\\City_ColumnSingle1_Ruined.mdl"
    local ruinedColumn2 = column .. "2_Ruined\\City_ColumnSingle2_Ruined.mdl"
    local routeTint = {100, 110, 100}
    -- Stage dressing (SurvivorStage): every field the presentation reads per stage.
    --   tint: scenery colour; pool: decoration models (the last one is a loose detail that
    --     never decorates a wall unless solidLast); walls: blocked boxes around the clearing
    --     {x1, y1, x2, y2} before arena scaling, the first one holding the landmark.
    --   ground(x, y, patch, distance): background tile around the centre; border: a tile
    --     band of that width along the painted edge.
    --   path/verge: the connected route to each search point and its broken shoulder.
    --   landmark: model/scale on the first wall, flank props on both sides (offset: a fixed
    --     diagonal instead of 190 along the wall), extras beside it (alignWall turns them
    --     with the wall), the forecourt tile and the low detail along the wall.
    --   route: per search point footprints (angle), props (turn: angle per point index),
    --     pointTile under the point, and the clue patch tiles (clue centre, clueEdge rim).
    SurvivorStageData.stages = {
        {
            name = "스트라솔름 폐허", mission = "무너진 외곽 묘지에서 스컬지 무리를 벗어난 발자국을 찾으세요.", landmark = "무너진 외곽 묘지 입구",
            hint = "발자국 {countWord} 곳을 따라가면 첫 보스 공격을 더 일찍 알아챌 수 있습니다.\n{bossStart}에 보스 등장 · 제한 시간 {duration}",
            tiles = {"Ldro", "Ldrt", "Lgrd", "Lrok"}, blight = true, light = "Lordaeron", hour = 19,
            sound = [[Sound\Ambient\WindLoopStereo.wav]],
            color = {180, 220, 185}, warning = {255, 80, 40},
            melee = [[Units\Undead\Ghoul\Ghoul.mdl]], ranged = [[Units\Creeps\SkeletonArcher\SkeletonArcher.mdl]],
            boss = [[Units\Undead\Abomination\Abomination.mdl]],
            dressing = {
                tint = {175, 185, 150},
                pool = {grave .. "0.mdl", grave .. "1.mdl", grave .. "3.mdl", broken .. "1.mdl", bone .. "2.mdl"},
                walls = {{-900, -450, -700, -250}, {650, 250, 850, 450}, {-350, 850, -150, 1050}, {350, -1050, 550, -850}},
                ground = function(x, y, patch, distance)
                    if distance < 340 then return "Ldrt" end
                    if math.abs(distance - 440) < 65 then return patch > 0.6 and "Lrok" or "Ldro" end
                    return patch > 0.15 and "Lgrd" or patch < -1.1 and "Lrok" or "Ldro"
                end,
                path = "Ldrt", verge = "Ldro",
                landmark = {model = grave .. "0.mdl", scale = 0.85, flank = {model = broken .. "0.mdl", offset = {55, 35}},
                    forecourt = "Ldro", detail = bone .. "2.mdl"},
                route = {footprints = {angle = 0.65, tint = routeTint},
                    props = {{model = bone .. "2.mdl", x = 105, y = 80, scale = 0.20, turn = 0.65},
                        {model = bone .. "3.mdl", x = -135, y = 50, scale = 0.14, turn = 0.9}},
                    clue = "Ldro", clueEdge = "Lrok"},
            },
            expedition = {name = "묘비 뒤의 발자국", action = "발자국 {countWord} 곳을 차례로 통과",
                beats = {"여기선 걸음이 느려졌어.", "이쪽이네. 여기서 무리와 떨어졌어.", "묘비를 돌아갔네. 다른 놈들은 그냥 밟고 지나갔는데."},
                advantage = "{boss}의 첫 폭발 예고 +{blastDelay}초", insight = "터지겠어. 뒤로 빠져!",
                finding = "발자국은 쓰러진 묘비를 돌아갔지만, 무리는 그 위를 밟고 지나갔다.",
                reply = "피해 갈 줄은 알았네. 아무렇게나 걷는 건 아니야.",
                sceneReply = "그럼 피할 줄은 안다는 거네.",
                relic = "이름 없는 묘의 봉인", riskLine = "묘지가 깨어난다. 챙기고 버티자.", temptation = "묘비 아래에서 쇠붙이가 울린다. 봉인을 건드리면 묘지가 깨어날 것이다.",
                putress = {beats = {"보폭이 줄었군. 여기서 망설였어.", "여기서 무리와 갈라졌어. 리치왕의 부름을 뿌리친 건가.", "묘비를 피해 돌아갔군. 다른 시체들은 그냥 짓밟았는데."},
                    insight = "부패 가스가 찼군. 터지기 전에 물러나!", reply = "장애물을 보고 피했어. 판단력이 남아 있다는 뜻이지.",
                    riskLine = "봉인이 풀렸군. 시체들이 몰려오기 전에 챙겨 두지."}},
            story = {
                clue = "스컬지 무리와 다른 방향으로 이어진 발자국.",
                nextGoal = "불타는 스트라솔름 시가지로 이어지는 발자국을 따라간다.",
                interlude = {
                    pages = {
                        Page("퓨트리스", "여기서 무리와 갈라졌군. 다른 놈들은 폐허를 맴도는데, 혼자 묘지를 빠져나갔어."),
                        Page("안야", "우리가 찾는 건 혼자 걸어간 쪽이겠네."),
                        Page("퓨트리스", "그렇겠지. 정신까지 온전할지는 두고 봐야겠지만."),
                        Page("안야", "일단 따라가 보자. 불타는 스트라솔름 시가지로 이어져."),
                    },
                    summary = "스트라솔름 폐허에서 무리와 갈라진 발자국을 확인했다. 그가 왜 혼자 묘지를 빠져나갔는지는 아직 알 수 없다.",
                    -- A completed search replaces the first line and, where the second line changed, the reply to it.
                    observation = "자네가 본 발자국 말이야. 쓰러진 묘비를 돌아갔군. 다른 놈들은 그 위를 그냥 밟고 갔고.",
                    followUp = "피할 줄 안다고 정신까지 온전하다는 뜻은 아니지만.",
                    detail = {x = 340, y = 300},
                    props = {
                        Scenery("interlude1-footprint-1", models.footprint, 55, 272, 0.4, {tint = trailTint}),
                        Scenery("interlude1-footprint-2", models.footprint, 110, 294, 0.4, {tint = trailTint}),
                        Scenery("interlude1-footprint-3", models.footprint, 165, 316, 0.4, {tint = trailTint}),
                        Scenery("interlude1-footprint-4", models.footprint, 220, 338, 0.4, {tint = trailTint}),
                        Scenery("interlude1-footprint-5", models.footprint, 275, 360, 0.4, {tint = trailTint}),
                        Scenery("interlude1-grave", models.grave, -300, 280, 0.65),
                    },
                },
            },
        },
        {
            name = "불타는 스트라솔름", mission = "아직 불타는 시가지에서 식은 담장 가장자리를 따라 발자국을 쫓으세요.", landmark = "불탄 시가지의 잔해",
            hint = "가까운 양옆 통로에서 주기적으로 불길이 솟습니다. 위쪽 우회로의 흔적을 따라가 보세요.\n밝은 원은 공격 예고 · 장식용 불길은 피해 없음",
            tiles = {"Ddrt", "Ldrt", "Ddkr", "Dlvc"}, light = "Lordaeron", hour = 22,
            sound = [[Sound\Ambient\DoodadEffects\BlueFireBurstLoop.wav]],
            color = {255, 165, 100}, warning = {70, 230, 255},
            melee = [[Units\Undead\Ghoul\Ghoul.mdl]], ranged = [[Units\Undead\SkeletonMage\SkeletonMage.mdl]],
            boss = [[Units\Undead\Abomination\Abomination.mdl]], burningBoss = true,
            dressing = {
                tint = {125, 100, 90},
                pool = {rock .. "1.mdl", rock .. "4.mdl", rubble .. "0.mdl", rubble .. "2.mdl", bone .. "4.mdl"},
                walls = {{-1000, 350, -350, 510}, {350, 350, 1000, 510}, {-1000, -510, -350, -350}, {350, -510, 1000, -350}},
                -- Burnt road in Lordaeron, with isolated hot debris rather than a lava biome.
                ground = function(x, y, patch)
                    local edge = math.abs(y - math.sin(x / 550) * 80)
                    local detour = math.abs(y - 950 - math.sin(x / 700) * 90) < 190
                    if edge < 185 or detour then return "Ddrt" end
                    if edge < 315 then return "Ldrt" end
                    if math.abs(math.abs(x) - 780) < 160 and math.abs(math.abs(y) - 430) < 120 then return "Dlvc" end
                    return patch > -0.15 and "Ddkr" or patch < -1.15 and "Ldrt" or "Ddrt"
                end,
                path = "Ddrt", verge = "Ldrt",
                landmark = {model = models.transport, scale = 0.65, flank = {model = broken .. "0.mdl"},
                    extras = {{model = models.crater, x = 80, y = 0, scale = 0.30},
                        {model = models.supply, x = -40, y = -70, scale = 0.45, angle = 0, tint = {125, 145, 105}},
                        {model = models.rubble, x = 90, y = 40, scale = 0.40}},
                    forecourt = "Ddrt", detail = rubble .. "0.mdl"},
                route = {footprints = {angle = 0, tint = routeTint},
                    props = {{model = rubble .. "0.mdl", x = 115, y = 100, scale = 0.18, turn = 0.75},
                        {model = rubble .. "2.mdl", x = -150, y = 70, scale = 0.14, turn = 1.1, tint = {95, 85, 80}}},
                    clue = "Ldrt", clueEdge = "Ddkr"},
            },
            expedition = {name = "재 속의 우회로", action = "불길 바깥의 표식 {countWord} 곳을 통과",
                beats = {"이쪽은 식었어.", "가까운 길엔 아직 불이 남았네.", "좀 돌아가도 발자국은 이어져.", "불길 없는 길은 여기뿐이네."},
                advantage = "도살자의 첫 돌진 잔불 제거", insight = "불길 밖으로! 아까 본 길로 빠지자.",
                finding = "재가 얇게 쌓인 담장 가장자리로 발자국이 이어졌다. 불길 쪽으로 되돌아간 흔적은 없었다.",
                reply = "무작정 헤맨 것 같진 않아. 계속 한쪽으로 가고 있어.",
                sceneReply = "불길을 피해 돌아가면서도 방향은 잃지 않았어.",
                relic = "잿불 속의 봉인함", riskLine = "열기가 번진다. 빨리 챙기고 빠지자.", temptation = "불길 속에 남은 봉인함이 열기를 뿜는다. 여는 동안 추격자들이 냄새를 맡을 것이다.",
                putress = {beats = {"재가 식었군. 이쪽은 지나갈 만해.", "지름길은 아직 타고 있어. 저긴 피했겠지.", "멀리 돌았지만 발자국은 끊기지 않았군.", "불길 없는 길은 이것 하나. 우연은 아니야."},
                    insight = "불길 밖으로! 아까 확인한 길로 빠지지.", reply = "헤맨 게 아니야. 줄곧 한 방향을 고집하고 있어.",
                    riskLine = "열기가 번지는군. 시료가 타기 전에 챙기지."}},
            story = {
                clue = "불붙은 큰길을 피해 담장 가장자리로 돌아간 흔적.",
                nextGoal = "발자국이 이어진 스트라솔름 납골당을 살핀다.",
                interlude = {
                    pages = {
                        Page("퓨트리스", "불붙은 큰길을 두고 담장 가장자리로 꺾였군. 불길을 피해 갔어."),
                        Page("안야", "돌아가면 한참 멀 텐데. 급하게 도망친 건 아닌가 봐."),
                        Page("퓨트리스", "불이 두려운 걸지도 모르지. 이 도시가 불타던 날을 기억한다면 말이야."),
                        Page("안야", "발자국은 저 앞 스트라솔름 납골당으로 들어갔어."),
                    },
                    summary = "불타는 시가지의 큰길 대신 담장 가장자리로 발자국이 이어졌다. 발자국은 스트라솔름 납골당으로 들어갔다.",
                    observation = "자네가 찾아낸 길로 계속 갔군. 재가 식은 담장 밑만 밟고 지나갔어.",
                    detail = {x = 260, y = 265},
                    props = {
                        Scenery("interlude2-rubble", models.rubble, 350, 280, 0.65),
                        Scenery("interlude2-crater", models.crater, 370, 330, 0.35),
                        Scenery("interlude2-cart", models.transport, 380, 350, 0.55, {tint = {95, 85, 75}}),
                        -- Putress pockets the sample on the last page.
                        Actor(models.supply, 260, 265, 0.45, {hideFrom = 4}),
                    },
                },
                arrival = {
                    pages = {
                        Page("퓨트리스", "몇 해가 지났는데도 아직 타고 있군. 이 도시는 꺼질 줄을 몰라."),
                        Page("안야", "열기 때문에 발자국이 금방 흐려지겠어. 서두르자."),
                        Page("퓨트리스", "큰길은 피하게. 저 불길 속에서 뭔가 큰 게 움직이고 있어."),
                    },
                    summary = "불타는 스트라솔름 시가지에 들어섰다. 큰길 쪽 불길 속에서 커다란 무언가가 움직이고 있었다.",
                    props = {Actor(models.crater, 360, 330, 0.4), Actor(models.rubble, -260, 300, 0.6)},
                },
            },
        },
        {
            name = "스트라솔름 납골당", mission = "서리 낀 납골당에서 새어 나오는 냉기를 헤치고, 발자국이 멈춘 문의 빗장을 살피세요.", landmark = "얼어붙은 납골당 문",
            hint = "무너진 석관 뒤에서 원거리 사선을 끊으세요. 빗장 조사는 자리를 떠나도 진행도가 유지됩니다.\n첫 파동을 피할 틈을 확보하세요 · 공중 적 주의",
            tiles = {"Nsnw", "Nice", "Nsnr"}, light = "Lordaeron", hour = 0, weather = "SNls",
            sound = [[Sound\Ambient\BattleNetWindStereoLoop1.wav]],
            color = {145, 200, 255}, warning = {255, 80, 30},
            melee = [[Units\Creeps\Revenant\Revenant.mdl]], ranged = [[Units\Undead\Necromancer\Necromancer.mdl]],
            boss = [[Units\Creeps\Revenant\Revenant.mdl]],
            dressing = {
                -- Ice claws describe a solid wall too.
                tint = {190, 215, 245}, solidLast = true,
                pool = {ice .. "0.mdl", ice .. "3.mdl", rock .. "2.mdl", ruinedColumn2, ice .. "7.mdl"},
                walls = {{-1000, 500, -350, 660}, {350, 500, 1000, 660}, {-660, -1000, -500, -350}, {500, -1000, 660, -350}},
                -- Snow remains continuous across the playable district and its visible border.
                ground = function(x, y, patch, distance)
                    local frozenChannel = math.abs(x - math.sin(y / 760) * 390) < 160
                    return (frozenChannel or (distance > 400 and patch > 1.2)) and "Nice"
                        or patch < -0.45 and "Nsnr" or "Nsnw"
                end,
                -- Frosted rock forms a natural snowy border rather than revealing bare dirt.
                border = {tile = "Nsnr", width = 512},
                path = "Nice", verge = "Nsnr",
                landmark = {model = models.gate, scale = 0.65, flank = {model = ice .. "0.mdl"},
                    forecourt = "Nice", detail = ice .. "3.mdl"},
                route = {props = {{model = ice .. "0.mdl", x = 155, y = 110, scale = 0.24, angle = 0.8},
                        {model = models.footprint, x = 50, y = 30, scale = 0.25, angle = 0.7, tint = {135, 170, 200}},
                        {model = ice .. "3.mdl", x = -135, y = 80, scale = 0.18, angle = 2.4}},
                    clue = "Nice", clueEdge = "Nsnr"},
            },
            expedition = {name = "얼어붙은 빗장", action = "주변에서 누적 {seconds}초 조사 · 근처 적 처치 시 가속",
                beats = {"문 안쪽으로 피할 수 있겠어. 기억해 둬야겠네."},
                advantage = "파수꾼의 첫 냉기 파동 안전 각도 {gapScale}배", insight = "냉기가 온다. 아까 그 문 쪽으로!",
                finding = "빗장을 덮은 서리에 손가락 자국이 남아 있었다. 문을 부순 흔적은 없었다.",
                reply = "빗장을 잡을 줄은 알았네. 어디로 나가는지도 알았을까?",
                sceneReply = "빗장을 직접 풀었네. 나갈 곳이 정해져 있었던 걸까?",
                relic = "서리에 잠긴 성물", riskLine = "얼음이 깨졌어. 몰려오기 전에 버텨야 해.", temptation = "얼음 아래 성물이 희미하게 떨린다. 얼음을 깨면 납골당의 망령들이 몰려올 것이다.",
                putress = {beats = {"문 안쪽은 냉기가 덜 닿겠군. 기억해 두지."},
                    insight = "냉기 파동이다. 아까 그 문 안쪽으로!", reply = "손으로 빗장을 풀었군. 행선지까지 기억하고 있었을까.",
                    riskLine = "얼음이 깨졌군. 망령들이 몰려온다. 버텨."}},
            story = {
                clue = "부서지지 않은 문과 안쪽에서 풀린 빗장. 발자국은 서쪽으로 향했다.",
                nextGoal = "로데론 수도 성문을 넘어 흔적의 주인을 계속 추적한다.",
                interlude = {
                    pages = {
                        Page("퓨트리스", "문은 부수지 않았네. 안쪽에서 빗장을 풀고 나갔어."),
                        Page("안야", "문을 여는 법은 기억한 걸까?"),
                        Page("퓨트리스", "머리보다 손이 먼저 움직인 걸지도 모르지. 문단속이 몸에 밴 자였나 보군."),
                        Page("안야", "발자국은 서쪽, 로데론 수도로 가. 어디로 가는지 아는 거야."),
                    },
                    summary = "납골당의 문은 부서지지 않았고, 빗장은 안쪽에서 풀려 있었다. 발자국은 서쪽으로, 로데론 수도를 향해 이어졌다.",
                    observation = "빗장에 손가락 자국이 남았군. 자네가 찾은 흔적이 이거였나.",
                    detail = {x = 340, y = 300},
                    props = {
                        -- Inspection leaves the unlocked doorway intact.
                        Scenery("interlude3-gate", models.gate, 340, 300, 0.65,
                            {tint = {160, 190, 210}, recolor = {from = 2, before = {160, 200, 220}, after = {185, 200, 220}}}),
                    },
                },
                arrival = {
                    pages = {
                        Page("안야", "방금까지 불바다였는데, 여긴 서리가 꼈어."),
                        Page("퓨트리스", "냉기가 안쪽에서 새어 나오는군. 누군가 이 무덤에 파수꾼을 남겨 뒀어."),
                        Page("안야", "발자국은 저 문까지 이어져. 막으면 치우고 가자."),
                    },
                    summary = "스트라솔름 납골당에는 서리가 끼어 있었다. 발자국이 이어진 문 앞을 파수꾼이 지키고 있었다.",
                    props = {Actor(models.grave, 320, 320, 0.6, {tint = {170, 200, 230}})},
                },
            },
        },
        {
            name = "로데론 수도 성문", mission = "성문 앞 스컬지 수색대의 검문소를 돌파하고, 그들보다 먼저 흔적의 주인을 쫓으세요.", landmark = "성문 앞 수색대 검문소",
            hint = "연결된 길목으로 포위를 벗어나세요. 전령의 명령서를 회수하면 첫 지원 요청을 막을 수 있습니다.\n추적대장은 주기적으로 지원병을 부릅니다.",
            tiles = {"Ybtl", "Yrtl", "Ldrt", "Lrok"}, light = "Dalaran", hour = 2, weather = "RAlr",
            sound = [[Sound\Ambient\RainAmbience.wav]],
            color = {170, 190, 235}, warning = {255, 180, 40},
            melee = [[Units\Undead\Skeleton\Skeleton.mdl]], ranged = [[Units\Creeps\SkeletonArcher\SkeletonArcher.mdl]],
            flying = [[Units\Undead\Banshee\Banshee.mdl]],
            boss = [[Units\Creeps\RevenantOfTheWaves\RevenantOfTheWaves.mdl]],
            dressing = {
                tint = {155, 165, 185},
                pool = {ruinedColumn1, ruinedColumn2, rubble .. "1.mdl", broken .. "0.mdl", bone .. "3.mdl"},
                walls = {{-1100, 450, -450, 610}, {450, -610, 1100, -450}, {-610, -1100, -450, -450}, {450, 450, 610, 1100}},
                ground = function(x, y, patch, distance)
                    local street = math.abs(x - math.sin(y / 900) * 60) < 230 or math.abs(y + 180) < 160
                    if distance < 320 then return patch > 1.0 and "Yrtl" or "Ybtl" end
                    if street then return patch < -1.15 and "Ldrt" or patch > 0.2 and "Yrtl" or "Ybtl" end
                    return patch > 0.65 and "Lrok" or patch < -0.15 and "Ldrt" or "Yrtl"
                end,
                path = "Yrtl", verge = "Ybtl",
                -- The order itself belongs to the courier. The cart holds unexamined checkpoint supplies.
                landmark = {model = ruinedColumn1, scale = 0.65, flank = {model = broken .. "0.mdl"},
                    extras = {{model = models.transport, x = 70, y = 30, scale = 0.40, angle = 0.35}},
                    forecourt = "Yrtl", detail = rubble .. "1.mdl"},
                -- A worn street and low debris outline the courier's connected patrol route.
                route = {props = {{model = rubble .. "1.mdl", x = 130, y = 90, scale = 0.20, turn = 1},
                        {model = rubble .. "2.mdl", x = -150, y = 65, scale = 0.15, turn = 0.8}},
                    pointTile = "Yrtl", clue = "Ybtl", clueEdge = "Ldrt"},
            },
            expedition = {name = "수색대의 전령", action = "이동하는 전령을 추격해 처치",
                beats = {"지원 요청이었네. 이젠 전해질 일 없겠어."},
                advantage = "{boss}의 첫 지원병 호출 차단", insight = "헛수고야. 그 전령은 돌아오지 않아.",
                finding = "전령의 명령서에 ‘이탈자’와 ‘회수’라는 말이 남아 있었다. 이름은 없었다. 지원 요청은 전달되지 않았다.",
                reply = "저놈들 손에 넘어가게 둘 순 없지. 서둘러야겠어.",
                sceneReply = "이름도 모르면서 쫓는 거네. 저놈들보다 먼저 찾아야 해.",
                relic = "수색대의 압수품", riskLine = "경보가 울렸어. 챙기고 바로 빠지자.", temptation = "봉인된 압수품에 감시의 마력이 남아 있다. 손을 대면 경보가 울릴 것이다.",
                putress = {beats = {"지원 요청서군. 이제 받아 볼 자는 없겠지."},
                    insight = "헛수고다. 네 전령은 벌써 썩어 가고 있어.", reply = "스컬지에게 넘겨줄 순 없지. 그자는 여왕님께 데려간다.",
                    riskLine = "경보 마법이군. 챙기고 바로 빠지지."}},
            story = {
                clue = "같은 방향으로 이동한 스컬지 수색대의 흔적. 대상의 발자국은 배수로로 빠졌다.",
                nextGoal = "로데론 수도 하수구의 사슬 관문을 넘어 대상을 찾고, 퓨트리스와 함께 옮길 준비를 한다.",
                interlude = {
                    pages = {
                        Page("퓨트리스", "밤새 서쪽으로 걸어 여기까지 왔군. 검문소까지 세운 걸 보면, 스컬지 수색대도 같은 자를 쫓고 있어."),
                        Page("안야", "서둘러야겠어. 저놈들이 먼저 찾게 둘 순 없어."),
                        Page("퓨트리스", "발자국은 성문이 아니라 배수로로 빠졌네. 성 안 길을 아는 자야. 제 발로 따라오지 않을 수도 있으니, 수레는 내가 마련하지."),
                        Page("안야", "좋아. 로데론 수도 하수구의 사슬 관문에서 만나. 내가 먼저 가 볼게."),
                    },
                    summary = "스컬지 수색대도 같은 방향으로 그를 쫓고 있었다. 발자국은 배수로로 빠졌고, 퓨트리스는 수레를, 안야는 하수구의 마지막 봉쇄를 넘을 길을 맡기로 했다.",
                    observation = "명령서엔 ‘이탈자 회수’라… 이름은 한 줄도 없군.",
                    detail = {x = 210, y = 230},
                    props = {
                        Actor(models.skeleton, 425, 430, 0.8, {yaw = 0}),
                        Actor(models.skeleton, 500, 430, 0.8, {yaw = 0}),
                        Actor(models.skeleton, 575, 430, 0.8, {yaw = 0}),
                        -- A recovered order is never shown when the courier search was not completed.
                        Actor(models.tome, 210, 230, 0.45, {needsFinding = true, hideFrom = 3}),
                    },
                },
                arrival = {
                    pages = {
                        Page("안야", "성문 앞에 검문소라니. 우리 집 앞마당인데."),
                        Page("퓨트리스", "대담한 놈들이군. 저 깃발 아래 지휘하는 자가 있을 걸세."),
                        Page("안야", "수색대보다 먼저야. 길은 내가 뚫을게."),
                    },
                    summary = "로데론 수도 성문 앞에 스컬지 수색대의 검문소가 서 있었다. 수색대를 지휘하는 자가 있었다.",
                    props = {
                        Actor(models.skeleton, 370, 420, 0.8, {yaw = -math.pi / 2}),
                        Actor(models.skeleton, 440, 420, 0.8, {yaw = -math.pi / 2}),
                        Actor(models.skeleton, 510, 420, 0.8, {yaw = -math.pi / 2}),
                    },
                },
            },
        },
        {
            name = "로데론 수도 하수구", mission = "사슬의 감시자를 처치하고 퓨트리스와 하수구의 마지막 봉쇄를 넘으세요.", landmark = "사슬로 막힌 하수구 관문",
            hint = "외곽 봉인 {countWord} 곳을 풀면 첫 사슬 봉쇄의 중앙 줄이 사라집니다.\n중앙은 넓은 결전 공간 · 돌진·파동·사슬·십자 공격에 대비하세요.",
            tiles = {"Xbtl", "Ddkr", "Lrok", "Dlvc"}, blight = true, light = "Dalaran", hour = 4,
            sound = [[Sound\Ambient\DoodadEffects\CityScapeMagicRunesLoop1.wav]],
            color = {190, 165, 225}, warning = {255, 190, 60},
            melee = [[Units\Undead\Skeleton\Skeleton.mdl]], ranged = [[Units\Undead\Necromancer\Necromancer.mdl]],
            flying = [[Units\Undead\Banshee\Banshee.mdl]],
            boss = [[Units\Undead\HeroLich\HeroLich.mdl]],
            dressing = {
                tint = {160, 145, 175},
                pool = {broken .. "0.mdl", broken .. "1.mdl", rubble .. "2.mdl",
                    [[Doodads\Ashenvale\Props\AshenBrokenObilisk\AshenBrokenObilisk0.mdl]], bone .. "1.mdl"},
                walls = {{-1200, -500, -1040, 200}, {1040, -200, 1200, 500}, {-500, 1040, 200, 1200}, {-200, -1200, 500, -1040}},
                ground = function(x, y, patch, distance)
                    if distance < 330 then return "Xbtl" end
                    if math.abs(distance - 510) < 75 or math.abs(distance - 980) < 100 then
                        return patch < -0.7 and "Lrok" or "Xbtl"
                    end
                    return patch > 1.25 and distance > 1100 and "Dlvc" or patch < -0.45 and "Lrok" or "Ddkr"
                end,
                path = "Xbtl", verge = "Lrok",
                landmark = {model = models.gate, scale = 0.65, flank = {model = broken .. "0.mdl"},
                    extras = {{model = models.transport, x = 20, y = 60, scale = 0.45, alignWall = true}},
                    forecourt = "Xbtl", detail = bone .. "1.mdl"},
                route = {footprints = {angle = 0.65, tint = routeTint},
                    props = {{model = bone .. "1.mdl", x = 115, y = 85, scale = 0.20, turn = 1},
                        {model = rubble .. "2.mdl", x = -140, y = 60, scale = 0.16, turn = 1.25}},
                    pointTile = "Xbtl", clue = "Xbtl", clueEdge = "Lrok"},
            },
            expedition = {name = "끊어진 사슬", action = "봉인 {countWord} 곳에서 각각 누적 {seconds}초 해제",
                beats = {"하나 풀렸어. 아직 사슬이 팽팽하네.", "이것도 같은 사슬이네.", "가운데가 느슨해졌어. 저쪽으로 빠질 수 있겠네."},
                advantage = "감시자의 첫 사슬 봉쇄에서 중앙 줄 제거", insight = "가운데로! 풀어 둔 사슬 쪽이야.",
                finding = "풀린 사슬의 끝이 하수구 바닥에 놓여 있었다. 그 너머 물길을 따라 한 사람의 발자국만 이어졌다.",
                reply = "이쪽이야. 이제 얼마 안 남았어.",
                relic = "감시자의 예비 봉인", riskLine = "감시자들이 눈치챘어. 조금만 버티자.", temptation = "마지막 봉인이 길목을 감시한다. 부수면 힘을 얻겠지만, 감시자들을 자극할 것이다.",
                putress = {beats = {"하나 풀었군. 사슬은 아직 팽팽해.", "같은 주문으로 묶인 사슬이야.", "가운데가 느슨해졌어. 저리로 빠져나갈 수 있겠군."},
                    insight = "가운데로! 풀어 둔 사슬 쪽이다.", reply = "발자국이 하나뿐이군. 거의 다 따라잡았어.",
                    riskLine = "감시자들이 눈치챘군. 조금만 버티면 돼."}},
            story = {
                clue = "하수구 봉쇄 너머에서 쓰러진 언데드를 발견했다. 지하 묘실로 옮겼지만, 이름은 아직 알지 못한다.",
                -- The run's closing scene. findingPages replace a page once this stage's search
                -- was completed: clearing the outer seals opened the cart's way through the chains.
                ending = {
                    title = "돌아갈 길",
                    pages = {
                        Page("안야", "여기 있어. 경비대 휘장을 달았고… 손엔 아직 열쇠 꾸러미를 쥐고 있어."),
                        Page("퓨트리스", "수도 경비대였군. 그래서 하수구 길을 알았어. 집에 닿자 버티던 힘이 끊겼나 보군. 반응은 있지만, 언제 깨어날진 모르겠네."),
                        Page("안야", "스트라솔름에서 여기까지 혼자 돌아온 거야. 이름은 깨어나면 물어보자."),
                        Page("퓨트리스", "수레는 준비됐네. 자, 반대쪽을 잡게."),
                        Page("수색 기록", "두 사람은 그를 하수구 아래 로데론 지하 묘실로 옮겼다.\n이름을 묻는 일은 그가 눈을 뜬 뒤로 미뤘다."),
                    },
                    findingPages = {[4] = Page("퓨트리스", "사슬을 풀어 둔 덕에 수레가 지나갈 길은 트였네. 자, 반대쪽을 잡게.")},
                    props = {Scenery("ending-gate", models.gate, 660, 670, 0.75, {angle = math.pi / 2, tint = {125, 135, 150}})},
                    summary = "안야와 퓨트리스는 하수구에서 쓰러진 언데드를 로데론 지하 묘실로 옮겼다.\n그가 깨어나면 이름을 묻기로 했다.",
                },
                arrival = {
                    pages = {
                        Page("안야", "물소리뿐이야. 발자국은 저 사슬 너머로 이어져."),
                        Page("퓨트리스", "늦진 않았군. 수레는 입구에 두고 왔네. 저 사슬엔 지켜보는 눈이 붙어 있어."),
                        Page("안야", "그럼 그 눈부터 감겨 줘야겠네."),
                    },
                    summary = "하수구에서 퓨트리스와 다시 만났다. 수레는 입구에 두었고, 발자국은 감시받는 사슬 너머로 이어졌다.",
                    -- Both arrive together, except here where Putress already waits with the cart.
                    putressWaits = true,
                    props = {Actor(models.transport, 300, 120, 0.6)},
                },
            },
        },
    }
    -- The run's opening scene before the first stage (SurvivorStory.ShowBriefing).
    SurvivorStageData.briefing = {
        title = "수색을 시작하며",
        pages = {
            Page("퓨트리스", "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 있다더군. 여왕님께서 데려오라 하셨네."),
            Page("안야", "내가 길을 열게. 넌 흔적을 살피면서 따라와."),
            Page("퓨트리스", "리치왕의 목소리를 떨쳐 냈다면 꽤 흥미롭겠군. 연구소에서 살펴볼 만하겠어."),
            Page("안야", "연구 얘긴 만나고 나서 해. 무슨 일이 있었는지부터 들어 보자."),
        },
        -- Stage landmarks the briefing points at: a grave and the footprints leading off.
        props = {Scenery("briefing-grave", models.grave, -285, 315, 0.6),
            Scenery("briefing-footprint-1", models.footprint, 300, 294, 0.4, {tint = trailTint}),
            Scenery("briefing-footprint-2", models.footprint, 355, 318, 0.4, {tint = trailTint}),
            Scenery("briefing-footprint-3", models.footprint, 410, 342, 0.4, {tint = trailTint})},
        -- Putress turns to Anya, Anya studies the trail, Putress reads it, both set off.
        direction = {
            cast = {Speaker("anya", -160, 95, 1, {70, 285}), Speaker("putress", 125, 165, 0.95, {100, 190})},
            pages = {
                {moves = {Move("putress", 125, 165, -160, 95)}, duration = 0.36, frame = {20, 160, 1280}},
                {moves = {Move("anya", -70, 165, 340, 330)}, duration = 0.54, cue = "steps"},
                {moves = {Move("putress", 125, 165, 355, 325, {gesture = "spell"})}, duration = 0.48, cue = "inspect"},
                {moves = {Move("anya", 80, 220, 500, 380), Move("putress", 125, 165, 80, 220)},
                    duration = 0.66, cue = "steps", frame = {110, 210, 1320}},
            },
        },
        summary = "어둠의 여왕의 명으로 안야와 퓨트리스가 스트라솔름 폐허로 수색에 나섰다. 안야는 앞서 길을 열고, 퓨트리스는 흔적을 살피기로 했다.\n안야는 찾아낸 언데드에게 먼저 말을 걸어 볼 생각이었다.\n목격된 언데드는 무리와 떨어져 서쪽으로 움직이고 있었다.",
    }
    -- Rule values a stage's text may name. countWord reads the search count as a Korean
    -- counting word (세 곳); durations read as minutes (2분); other numbers drop trailing zeros.
    local countWords = {"한", "두", "세", "네", "다섯", "여섯"}
    local function Number(value) return value % 1 == 0 and string.format("%d", value) or string.format("%g", value) end
    local function Duration(seconds)
        local minutes, rest = math.floor(seconds / 60), seconds % 60
        return rest == 0 and minutes .. "분" or minutes > 0 and minutes .. "분 " .. Number(rest) .. "초" or Number(rest) .. "초"
    end
    local function Values(index)
        local encounter, timing = SurvivorConfig.encounters[index], SurvivorConfig.StageTiming(index)
        local search, advantage = encounter.search, encounter.advantage or {}
        return {
            countWord = countWords[search.count], seconds = search.seconds and Number(search.seconds),
            bossStart = Duration(timing.bossStart), duration = Duration(timing.duration), boss = encounter.bossName,
            blastDelay = advantage.blastDelay and Number(advantage.blastDelay),
            gapScale = advantage.gapWidth and Number(advantage.gapWidth / SurvivorConfig.bossSpecials.wave.gapWidth),
        }
    end
    local function Fill(text, values, label)
        return (text:gsub("{(%w+)}", function(key) return assert(values[key], "Missing " .. key .. " for " .. label) end))
    end
    do
        local expedition, values = SurvivorStageData.texts.expedition, {riskSeconds = Number(SurvivorConfig.riskChallenge.duration)}
        expedition.offer = Fill(expedition.offer, values, "expedition texts")
        expedition.status.riskPenalty = Fill(expedition.status.riskPenalty, values, "expedition texts")
    end
    -- Search modes whose every point speaks one beat; a courier or a study point speaks one.
    local pointModes = {trail = true, route = true, seals = true}
    assert(#SurvivorStageData.stages == SurvivorConfig.stages, "Every stage needs its content")
    for index, stage in ipairs(SurvivorStageData.stages) do
        local values, label = Values(index), "stage " .. index
        stage.hint = Fill(stage.hint, values, label)
        local chapter, search = stage.expedition, SurvivorConfig.encounters[index].search
        chapter.action = Fill(chapter.action, values, label)
        chapter.advantage = Fill(chapter.advantage, values, label)
        local beats = pointModes[search.mode] and search.count or 1
        assert(#chapter.beats == beats and #chapter.putress.beats == beats, "Expedition beats disagree with the search of " .. label)
        assert(index == 1 or stage.story.arrival, "Stages after the first open with an arrival scene")
        assert(index == SurvivorConfig.stages or stage.story.interlude and stage.story.nextGoal,
            "Stages before the last close with an interlude and the next goal")
        assert((index == SurvivorConfig.stages) == (stage.story.ending ~= nil), "Only the last stage closes with the ending")
        -- Each scene's direction: shared shapes, fitted to the stage's own detail and arrival.
        if stage.story.interlude then stage.story.interlude.direction = InterludeDirection(stage.story.interlude.detail) end
        if stage.story.arrival then stage.story.arrival.direction = ArrivalDirection(stage.story.arrival) end
        if stage.story.ending then stage.story.ending.direction = endingDirection end
        local dressing = assert(stage.dressing, "Missing dressing for " .. label)
        assert(dressing.tint and #dressing.pool > 1 and #dressing.walls > 0 and type(dressing.ground) == "function"
            and dressing.path and dressing.verge and dressing.landmark and dressing.landmark.model
            and dressing.landmark.flank and dressing.landmark.forecourt and dressing.landmark.detail
            and dressing.route and dressing.route.clue and dressing.route.clueEdge, "Incomplete dressing for " .. label)
    end
end
