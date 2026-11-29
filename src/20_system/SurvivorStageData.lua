-- Every stage's content in one place: its presentation (SurvivorStage.Get), the optional
-- expedition chapter (SurvivorExpedition) and its story scenes (SurvivorStory). The rules
-- (spawns, search layout and mode, boss advantage, risk reward) stay in
-- SurvivorConfig.encounters. Text that states a rule's number names it as {key}; the
-- values below fill it from the rule at load, so a changed number never leaves stale text.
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
    SurvivorStageData.stages = {
        {
            name = "스트라솔름 폐허", mission = "무너진 외곽 묘지에서 스컬지 무리를 벗어난 발자국을 찾으세요.", landmark = "무너진 외곽 묘지 입구",
            hint = "발자국 {countWord} 곳을 따라가면 첫 보스 공격을 더 일찍 알아챌 수 있습니다.\n{bossStart}에 보스 등장 · 제한 시간 {duration}",
            tiles = {"Ldro", "Ldrt", "Lgrd", "Lrok"}, blight = true, light = "Lordaeron", hour = 19,
            sound = [[Sound\Ambient\WindLoopStereo.wav]],
            color = {180, 220, 185}, warning = {255, 80, 40},
            melee = [[Units\Undead\Ghoul\Ghoul.mdl]], ranged = [[Units\Creeps\SkeletonArcher\SkeletonArcher.mdl]],
            boss = [[Units\Undead\Abomination\Abomination.mdl]],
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
    end
end
