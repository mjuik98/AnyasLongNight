-- Prototype values, not final game balance. Uses stock Blizzard object IDs.
SurvivorConfig = {
    autoStart = true, debugCommands = ANYAS_LONG_NIGHT_PROFILE ~= "release", playerId = 0,
    talents = assert(ANYAS_LONG_NIGHT_TALENTS, "Missing native talent catalog"),
    stages = 5, heroLife = 300, moveSpeed = 300, heroRegeneration = 0,
    stageTimings = {
        {bossStart = 120, duration = 180},
        {bossStart = 180, duration = 240},
        {bossStart = 240, duration = 300},
        {bossStart = 240, duration = 300},
        {bossStart = 240, duration = 300},
    },
    -- Shadow escape: a lethal hit instead leaves at least lifeFloor of max HP for duration
    -- seconds, moving the hero to the first reachable distance.
    escape = {duration = 2.5, distances = {400, 240, 120}, lifeFloor = 0.30,
        departureModel = [[Abilities\Spells\NightElf\Blink\BlinkCaster.mdl]],
        arrivalModel = [[Abilities\Spells\NightElf\Blink\BlinkTarget.mdl]]},
    -- Search reward: heals this fraction of max HP; the overflow becomes a timed ward.
    searchRecovery = {fraction = 0.25, wardDuration = 12},
    -- The defeat page's hit log: the last `entries` hits, shown while within `window` seconds.
    damageHistory = {window = 8, entries = 5},
    -- Hero survival wording (SurvivorCombatHero): the search recovery, the hit log and its
    -- dodge hint, an unnamed hit (melee swing or environment) and the shadow escape notice.
    survivalTexts = {recovery = "생명력 %.0f 회복", ward = " / 초과분 보호막 %.0f (%d초)",
        history = "%.1f초 전 · %s · %s", escaped = "그림자 탈출", damage = "피해 %.0f",
        hint = "위험 표식 바깥으로 이동하고 장비·성장 구성을 점검하세요.",
        source = "%s / %s", environment = "환경",
        melee = {name = "일반 공격", hint = "근접 적에게 포위되지 않도록 넓은 쪽으로 이동하세요."},
        escape = "|cffbbaaff그림자 탈출 · %s|r\n생명력 최소 %d%% · %g초 무적\n다음 스테이지에서 재충전",
        escapeMoved = "순간 이동", escapeHeld = "제자리 보호"},
    -- Guardian elites shield nearby enemies; an active risk investigation hits harder and spawns more.
    eliteGuardian = {radius = 400, damageTaken = 0.70},
    -- Elites take these traits in turn (SurvivorCombatEnemies): name, tint and marker model.
    eliteTraits = {
        {id = "tracker", name = "추격자", color = {255, 145, 70}, model = [[Abilities\Spells\Orc\Bloodlust\BloodlustTarget.mdl]]},
        {id = "guardian", name = "결계지기", color = {90, 160, 255}, model = [[Abilities\Spells\Human\ManaShield\ManaShieldTarget.mdl]]},
        {id = "plague", name = "역병술사", color = {200, 100, 230}, model = [[Abilities\Spells\Undead\DiseaseCloud\DiseaseCloudTarget.mdl]]},
    },
    -- Spawned unit names (SurvivorCombatEnemies): stage boss, plain and trait elites, the courier.
    enemyNames = {boss = "%d단계 보스 · %s", elite = "정예 · %s", trait = "정예 %s · %s", courier = "수색 명령을 지닌 전령"},
    -- Risk investigation: accepted within acceptRadius of its marker, it lasts duration seconds.
    -- Its offer opens at opensBy seconds into the stage (earlier when the boss comes soon, so
    -- the offer stays open at least acceptWindow seconds) and closes by latestClose, always
    -- leaving a full challenge before the boss.
    riskChallenge = {enemyDamage = 1.25, spawnRate = 1.35, duration = 30, acceptRadius = 140,
        opensBy = 95, acceptWindow = 60, latestClose = 180},
    meleeEnemy = {life = 100, damage = 8, speed = 220},
    -- Spare slots that own enemies in rotation; see SurvivorCombat NextEnemyOwner.
    enemyPlayerIds = {18, 19, 20, 21, 22, 23}, enemyPlayerName = "적",
    -- Chasers re-aim in this many staggered groups, one group per enemy update.
    enemyOrderGroups = 4,
    maxEnemies = 225, stageEnemyCaps = {180, 203, 225, 225, 225}, spawnInterval = 1.0, spawnDistance = 1500,
    spawnRateMultiplier = 1.5,
    battlefieldCleanupBudget = 24, battlefieldCleanupInterval = 0.02,
    battlefieldAliceCleanupBudget = 24,
    difficultyOrder = {"easy", "normal", "hard"},
    difficulties = {
        easy = {name = "쉬움", spawn = 0.8, life = 0.75, damage = 0.60, attackSpeed = 0.85, moveSpeed = 0.90,
            text = "이동과 성장 선택을 익히기 좋은 난이도", icon = [[ReplaceableTextures\CommandButtons\BTNPotionGreenSmall.blp]]},
        normal = {name = "보통", spawn = 1, life = 1, damage = 1, attackSpeed = 1, moveSpeed = 1,
            text = "기본 전투 속도로 빌드를 완성하는 난이도", icon = [[ReplaceableTextures\CommandButtons\BTNFireBolt.blp]]},
        hard = {name = "어려움", spawn = 1.1, life = 1.60, damage = 1.60, attackSpeed = 1.25, moveSpeed = 1.10,
            text = "강인한 적과 빠른 공격을 상대하는 난이도", icon = [[ReplaceableTextures\CommandButtons\BTNInfernal.blp]]},
    },
    spawnTimeRates = {1, 1.60, 2.40, 3.40},
    -- Combat minutes only; each newly spawned enemy keeps its creation-time stats.
    enemyTimeLife = {1, 1.12, 1.28, 1.48}, enemyTimeDamage = {1, 1.08, 1.16, 1.25},
    enemyTimeAttackSpeed = {1, 1.03, 1.06, 1.10}, enemyTimeMoveSpeed = {1, 1.02, 1.04, 1.06},
    -- Actual hero XP uses the map's Gameplay Constants (curve and max level).
    -- assets/war3map.w3u sets Anya's base attributes and all native gains to 0.
    -- Lua weapon damage grows through augments and equipment.
    -- Native automatic kill XP is suspended; only AwardXP grants rewards.
    enemyExperience = 50, enemyExperienceByType = {},
    -- assets/war3mapMisc.txt sets native max level 70 and cumulative XP thresholds.
    -- Levels 2..5 keep the opening pace; each later step costs 200 XP more.
    -- The complete native table, including the late curve, lives in that asset.
    elite = {interval = 45.0, lifeMultiplier = 4, damageMultiplier = 2, experience = 150},
    rangedEnemy = {life = 85, damage = 12,
        speed = 190, range = 400, interval = 2.4, projectileSpeed = 420},
    flyingEnemy = {life = 75, damage = 10,
        speed = 245, range = 400, interval = 2.0, projectileSpeed = 380},
    -- 3.0 DE-only hidden models keep enemy shots distinct from the meteor weapon.
    enemyProjectileModel = [[abilities\spells\undead\cultistflame\cultistflamemissile.mdl]],
    -- The stage boss; blast is its regular ground attack and warning its ring's fade-in.
    boss = {life = 2400, damage = 25, moveSpeed = 210,
        impactModel = [[abilities\spells\undead\darkhorizon\darkhorizoncasterred.mdl]],
        blast = {interval = 5, delay = 1.25, radius = 240, damage = 75},
        warning = {alpha = 90, finalAlpha = 245, brightTime = 0.65}},
    -- Boss/hazard blasts show one ground ring; its scale is radius / warningRingRadius.
    warningRingModel = [[abilities\spells\other\spellmarker\spellmarkerred.mdl]], warningRingRadius = 100,
    specialMarkerModel = [[abilities\spells\other\spellmarker\spellmarkerred.mdl]],
    specialSafeMarkerModel = [[abilities\spells\other\spellmarker\spellmarkergreen.mdl]],
    -- Static 100x100 white plane, stretched to the exact lane or safe-boundary dimensions.
    warningPlaneModel = [[AnyasLongNightUI\WarningPlane.mdx]],
    warningColors = {danger = {255, 75, 65}, safe = {105, 255, 145}},
    -- Elite arrows use a fixed offset/spacing; larger boss arrows (bossScale) evenly cover the path to its endpoint.
    dashArrow = {model = [[abilities\spells\other\spellmarker\spellarrowred.mdl]], scale = 1.2, offset = 150,
        spacing = 150, bossScale = 1.6},
    -- A warned lane through the hero, then a block of chasers marches straight across it.
    -- Combat seconds per stage; no rush starts within bossMargin of the boss.
    swarmRush = {firstAt = 50, interval = 50, retry = 5, bossMargin = 15, warning = 2.5,
        rows = 3, columns = 6, spacing = 110, distance = 1500, minDistance = 1100,
        speed = 340, life = 12, hitRadius = 85, damage = 1.5,
        laneAlpha = 60, finalLaneAlpha = 120, edgeAlpha = 210, brightTime = 0.65, arrowSpacing = 300,
        alert = "|cffff7060무리 돌진|r · 붉은 통로 바깥으로 벗어나세요",
        name = "무리 돌진", hint = "붉은 통로가 표시되면 화살표와 수직으로 벗어나세요."},
    -- The combat damage report's title (SurvivorCombat.DamageReport; the result screen highlights it).
    damageReport = {title = "누적 유효 피해", empty = "누적 유효 피해: 없음"},
    -- Red screen-edge flash on hero damage; strength follows damage / max HP.
    -- Within the cooldown only a heavier hit relights it, so chip damage pulses instead of glowing.
    hitVignette = {texture = [[AnyasLongNightUI\HitVignette.tga]], minAlpha = 90, maxAlpha = 235,
        fullFraction = 0.12, cooldown = 0.6, fade = 0.5},
    -- One effect per role: weapon procs and set effects never share a model.
    fireBurstModel = [[abilities\spells\other\renault\firenova.mdl]],
    emberBurstModel = [[Abilities\Spells\Orc\WarStomp\WarStompCaster.mdl]],
    bladeProcModel = [[abilities\spells\orc\criticalstrike\criticalstriketarget.mdl]],
    reactionModel = [[doodads\underground\props\poisongas\poisonexplosion.mdl]], reactionScale = 0.08,
    residueModel = [[doodads\underground\props\poisongas\poisonrise.mdl]],
    jarExplosionModel = [[Objects\Spawnmodels\NightElf\NightElfLargeDeathExplode\NightElfLargeDeathExplode.mdl]],
    -- Shown above enemies while the plague jar residue keeps damaging them.
    jarMarkModel = [[Abilities\Spells\Undead\Curse\CurseTarget.mdl]],
    soulBurstModel = [[abilities\spells\undead\witheringfire\witheringfireimpact.mdl]],
    equipmentDropChance = 0.04, equipmentPityKills = 24,
    equipmentPickupRadius = 140, equipmentGroundLimit = 24, equipmentGroundLifetime = 60,
    -- Breakable supplies use combat time, separate from enemy kills and equipment drops.
    bonusProps = {firstSpawn = 20, intervalMin = 35, intervalMax = 50, retry = 5,
        limit = 2, lifetime = 60, distanceMin = 350, distanceMax = 650, hits = 2,
        healFraction = 0.20, experience = 250, pickupRadius = 140, itemLifetime = 60,
        unitId = FourCC("hsBC"), name = "낡은 보급 상자 · 파괴 시 무작위 보상", color = {220, 200, 150},
        purgeRadius = 700, purgeBossFraction = 0.10, timeStopDuration = 8, timeStopBossDuration = 8,
        timeStopBrightness = 0.45,
        timeStopFilter = {color = {145, 185, 225}, alpha = 13, fadeIn = 0.2, fadeOut = 0.3,
            texture = [[ReplaceableTextures\CameraMasks\White_mask.blp]]},
        drops = {{kind = "recovery", weight = 30}, {kind = "experienceProp", weight = 60},
            {kind = "purge", weight = 5}, {kind = "timeStop", weight = 5}},
        -- Each pickup's item and its notice (string.format: healed life, XP, purged enemies, stop seconds).
        recovery = {itemId = FourCC("hsHR"), notice = "|cff88ff99회복의 룬 · 생명력 +%d|r"},
        experienceProp = {itemId = FourCC("hsEX"), notice = "|cffbbaaff경험치의 서 · 경험치 +%d|r"},
        purge = {itemId = FourCC("hsPU"), notice = "|cffffcc88소멸의 룬 · 주변 적 %d 처치|r"},
        timeStop = {itemId = FourCC("hsTS"), notice = "|cff88ddff정지의 룬 · 적과 적 투사체 %g초 정지|r"}},
    weaponSlots = 6, trinketSlots = 6, growthMaxLevel = 7,
    rerollsPerRun = 3, rerollCapacity = 5, rerollsPerStage = 1,
    excludesPerRun = 3,
    startingTrinkets = {"power", "haste", "velocity", "magnitude", "reach", "longevity", "multicast", "vitality", "renewal", "stride", "armor"},
    -- Growth trinket -> native indicator item rawcode (SurvivorNativeLoadout and the build tools).
    trinketRawcodes = {power = "HsT1", haste = "HsT2", reach = "HsT3", velocity = "HsT4", magnitude = "HsT5", longevity = "HsT6",
        multicast = "HsT7", vitality = "HsT8", renewal = "HsT9", stride = "HsTA", armor = "HsTB"},
    -- Native abilities the loadout adds or rewrites (SurvivorNativeLoadout): the stat details
    -- panel, the equipment interface whose tooltip shows talent points, and the escape passive.
    loadoutRawcodes = {statDetails = "ASde", interface = "ASpc", escape = "HsAE"},
    startingWeapon = "firebolt",
    -- Playable heroes. A locked hero would be listed in setup but could not start a run.
    -- story fills the setup description panel; previewSkin is the setup preview model
    -- (the story's portrait proxies carry the HeroAnya/Putress models).
    defaultHero = "anya", heroOrder = {"anya", "putress"},
    heroes = {
        anya = {name = "안야", unitId = FourCC("Uany"), icon = [[ReplaceableTextures\CommandButtons\BTNAnya.blp]],
            previewSkin = FourCC("hsPA"), previewAnimation = "cinematic stand 1",
            startingWeapons = {"firebolt", "chainlightning", "orbitblade", "frostshard"},
            text = "화염·번개·칼날·얼음 무기로 몰려오는 적을 즉시 정리합니다.",
            story = "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 목격됐다.\n"
                .. "안야는 퓨트리스와 함께 그 흔적을 쫓아 불타는 시가지와 납골당, 로데론 수도의 하수구까지 긴 밤의 수색에 나선다.",
            lines = {riskDone = "챙겼어. 이제 빠지자.",
                escape = {"위험했네… 여기서 벗어나자.", "불길이 코앞이었어. 빠지자.", "냉기가 스며들기 전에 물러나자.",
                    "포위됐어. 길을 다시 열자.", "물길로 빠지자. 아직 끝나지 않았어."}}},
        putress = {name = "퓨트리스", unitId = FourCC("HsPu"), icon = [[ReplaceableTextures\CommandButtons\BTNPutress.blp]],
            previewSkin = FourCC("hsPP"), previewAnimation = "stand",
            text = "독·어둠·연금술 무기로 중독과 저주를 쌓아 반응으로 터뜨립니다.",
            story = "스트라솔름 폐허에서 스컬지 무리를 벗어난 언데드가 목격됐다.\n"
                .. "퓨트리스는 안야와 함께 그 흔적을 쫓아 불타는 시가지와 납골당, 로데론 수도의 하수구까지 긴 밤의 수색에 나선다.",
            startingWeapons = {"plaguedart", "plaguetrail", "deathcoil", "plaguejar"},
            -- Her weapons stack poison and curses into reactions (SurvivorStats status), and her
            -- gear may add poison stacks or reaction damage to one weapon.
            statusEffects = true,
            lines = {riskDone = "회수했다. 이제 물러나지.",
                escape = {"이미 썩은 몸이라도 여기서 끝날 순 없지.", "불길은 시약까지 태워 버려. 일단 물러나지.", "약병이 얼기 전에 자리를 옮기지.",
                    "포위라… 계산이 틀렸군. 다시 길을 내지.", "물길로 빠진다. 아직 데려갈 자가 남았어."}}},
    },
    -- Setup preview shot: the hero floats lift above the ground at x/y (map center when nil)
    -- and the camera looks north from distance, pitch degrees down, with this field of view.
    -- height is the model point that lands in the middle of the preview window. The far clip
    -- plane sits clip past the hero, short of the ground, so only the hero shows on black sky.
    -- screenScale corrects the field-of-view screen-to-world conversion; two in-game shots at
    -- distances 500 and 420 both measured about 1.12 at 16:9.
    setupPreview = {distance = 420, pitch = 0, fov = 70, height = 45, lift = 1500, clip = 600, screenScale = 1.12},
    -- Weapon id -> owning hero, native indicator rawcode (SurvivorNativeLoadout and the build
    -- tools read it here), firing engine and catalog traits. weaponOrder is the cast order.
    weaponOrder = {"frostnova", "blizzard", "meteor", "thunderorb", "returnblade", "orbitblade",
        "firebolt", "flamefield", "chainlightning", "monsoon", "frontslash", "frostshard",
        "plaguepool", "plaguejar", "catalyst", "boilingflask", "shadowscythe", "wraithguard",
        "deathcoil", "plaguetrail", "soulchain", "acidvials", "corrosion", "plaguedart", "banshee", "shadowarcher", "plaguezombie", "experiment"},
    weapons = {
        firebolt = {hero = "anya", rawcode = "HsW1", tags = {"유도"}, engine = "missile", element = "화염", projectile = true},
        flamefield = {hero = "anya", rawcode = "HsW2", tags = {"장판"}, engine = "zone", element = "화염"},
        meteor = {hero = "anya", rawcode = "HsWA", tags = {"낙하", "폭발"}, engine = "meteor", element = "화염"},
        chainlightning = {hero = "anya", rawcode = "HsW3", tags = {"연쇄"}, engine = "chain", element = "번개"},
        monsoon = {hero = "anya", rawcode = "HsW5", tags = {"낙하"}, engine = "strike", element = "번개"},
        thunderorb = {hero = "anya", rawcode = "HsWB", tags = {"유도", "연쇄"}, engine = "orb", element = "번개", projectile = true,
            lightning = "CLPB"},
        orbitblade = {hero = "anya", rawcode = "HsW4", tags = {"근접"}, engine = "orbit", element = "칼날"},
        frontslash = {hero = "anya", rawcode = "HsW6", tags = {"근접"}, engine = "cone", element = "칼날"},
        returnblade = {hero = "anya", rawcode = "HsWC", tags = {"관통"}, engine = "boomerang", element = "칼날", projectile = true},
        frostshard = {hero = "anya", rawcode = "HsW7", tags = {"관통"}, engine = "pierce", element = "얼음", projectile = true},
        frostnova = {hero = "anya", rawcode = "HsW8", tags = {"폭발"}, engine = "nova", element = "얼음"},
        blizzard = {hero = "anya", rawcode = "HsW9", tags = {"장판"}, engine = "field", element = "얼음",
            model = [[Abilities\Spells\Human\Blizzard\BlizzardTarget.mdl]], snowfall = true},
        -- Putress: per-level status tables (poison stacks, curse stacks, reaction multiplier).
        -- thrown = delivered by a Bezier arc that lands on the locked target point; throwModel/throwScale
        -- pick the flying model (default throw.model), model stays the landing/residue effect.
        -- modelScale enlarges a profile weapon's own model; opaque keeps it fully visible.
        -- tint overrides the school tint (a grey fog becomes a green poison pool); throwTint only the flying model.
        plaguedart = {hero = "putress", rawcode = "HsWD", tags = {"관통"}, engine = "pierce", element = "독", projectile = true,
            poison = {2, 2, 3, 3, 3, 4, 4}, model = [[Abilities\Weapons\ChimaeraAcidMissile\ChimaeraAcidMissile.mdl]]},
        plaguetrail = {hero = "putress", rawcode = "HsWE", tags = {"장판"}, engine = "zone", element = "독",
            poison = {1, 1, 1, 1, 1, 1, 1}, model = [[Units\Undead\PlagueCloud\PlagueCloud.mdl]]},
        corrosion = {hero = "putress", rawcode = "HsWF", tags = {"근접"}, engine = "cone", element = "독", actor = "hsBreath",
            poison = {3, 3, 4, 4, 4, 5, 5}, model = [[Abilities\Weapons\GreenDragonMissile\GreenDragonMissile.mdl]],
            hitModel = [[abilities\spells\undead\minddeath\mindcontroldeath.mdl]]},
        plaguepool = {hero = "putress", rawcode = "HsWG", tags = {"장판"}, engine = "field", element = "독", projectile = true, thrown = true,
            poison = {1, 1, 1, 1, 1, 1, 1}, model = [[Abilities\Spells\Other\CloudOfFog\CloudOfFog.mdl]], tint = {120, 255, 90},
            throwModel = [[abilities\weapons\blightweavermissile\blightweavermissile.mdl]], throwScale = 2.2},
        deathcoil = {hero = "putress", rawcode = "HsWH", tags = {"유도"}, engine = "missile", element = "어둠", projectile = true,
            curse = {1, 1, 1, 1, 1, 1, 1}, model = [[Abilities\Spells\Undead\DeathCoil\DeathCoilMissile.mdl]]},
        soulchain = {hero = "putress", rawcode = "HsWI", tags = {"연쇄"}, engine = "chain", element = "어둠",
            curse = {1, 1, 1, 1, 1, 1, 1}, lightning = "SPLK", model = [[Abilities\Spells\Undead\Curse\CurseTarget.mdl]]},
        wraithguard = {hero = "putress", rawcode = "HsWJ", tags = {"근접"}, engine = "orbit", element = "어둠", actor = "hsWraith",
            cursedBonus = {0.3, 0.3, 0.3, 0.3, 0.3, 0.3, 0.3}, model = [[Abilities\Weapons\AvengerMissile\AvengerMissile.mdl]]},
        shadowscythe = {hero = "putress", rawcode = "HsWK", tags = {"관통"}, engine = "boomerang", element = "어둠", projectile = true,
            curse = {1, 1, 1, 1, 1, 1, 1}, returnBonus = {0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5},
            model = [[Abilities\Spells\NightElf\shadowstrike\shadowstrike.mdl]], modelScale = 1.6, opaque = true},
        plaguejar = {hero = "putress", rawcode = "HsWL", tags = {"낙하", "폭발"}, engine = "meteor", element = "연금술", falling = true,
            poison = {1, 1, 1, 1, 1, 1, 1}, reaction = {1, 1, 1, 1, 1, 1, 1},
            throwModel = [[Abilities\Spells\Other\StrongDrink\BrewmasterMissile.mdl]], throwScale = 2.6, throwTint = {255, 0, 255}},
        catalyst = {hero = "putress", rawcode = "HsWM", tags = {"폭발"}, engine = "nova", element = "연금술",
            reaction = {1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5}, model = [[abilities\spells\undead\shadownova\shadownova.mdl]]},
        boilingflask = {hero = "putress", rawcode = "HsWN", tags = {"유도", "연쇄"}, engine = "orb", element = "연금술", projectile = true,
            reaction = {1, 1, 1, 1, 1, 1, 1}, model = [[Abilities\Weapons\RedDragonBreath\RedDragonMissile.mdl]], modelScale = 1.4},
        acidvials = {hero = "putress", rawcode = "HsWO", tags = {"낙하"}, engine = "strike", element = "연금술", falling = true,
            reaction = {1, 1, 1, 1, 1, 1, 1}, model = [[Abilities\Spells\Other\AcidBomb\BottleImpact.mdl]],
            throwModel = [[Abilities\Spells\Other\AcidBomb\BottleMissile.mdl]]},
        banshee = {hero = "anya", rawcode = "HsWP", tags = {"소환"}, engine = "summon", element = "얼음", summonKind = "banshee", opaque = true,
            model = [[Units\Undead\Banshee\Banshee.mdl]]},
        shadowarcher = {hero = "anya", rawcode = "HsWQ", tags = {"소환"}, engine = "summon", element = "칼날", summonKind = "archer", opaque = true,
            model = [[Units\Creeps\SkeletonArcher\SkeletonArcher.mdl]]},
        plaguezombie = {hero = "putress", rawcode = "HsWR", tags = {"소환"}, engine = "summon", element = "독", summonKind = "zombie", opaque = true,
            poison = {1, 1, 2, 2, 2, 3, 3}, model = [[Units\Undead\Ghoul\Ghoul.mdl]]},
        experiment = {hero = "putress", rawcode = "HsWS", tags = {"소환"}, engine = "summon", element = "연금술", summonKind = "brute", opaque = true,
            model = [[Units\Undead\Abomination\Abomination.mdl]]},
    },
    -- One colour per weapon school: UI tags use the hex colour; tint multiplies
    -- that school's effect models so poison (green), dark and alchemy stay apart.
    elements = {
        ["화염"] = {color = "ff8040"}, ["번개"] = {color = "80d0ff"}, ["칼날"] = {color = "d8d8e0"},
        ["얼음"] = {color = "6fa8ff", label = "냉기"}, ["독"] = {color = "80ff60"},
        ["어둠"] = {color = "b080ff", tint = {190, 130, 255}}, ["연금술"] = {color = "ffa040", tint = {255, 170, 70}},
    },
    -- Delivery tag text colours, shared by setup, growth cards and native tooltips.
    weaponTagColors = {
        ["유도"] = "ffb86b", ["관통"] = "64d8ff", ["근접"] = "ffa3b8", ["장판"] = "9cdb70",
        ["낙하"] = "b9b4ff", ["폭발"] = "ff786b", ["연쇄"] = "ffe66d", ["소환"] = "6ee7c7",
    },
    -- Status effects applied by Putress weapons (draft values).
    status = {poisonDamage = 6, poisonTick = 0.5, poisonMax = 12, poisonDuration = 4,
        curseAmp = 0.08, curseMax = 3, curseDuration = 4, reactionDamage = 18, reactionCooldown = 0.5},
    -- Equipment set effects resolved in combat, keyed by set id. element/tag is the set's
    -- school: its member weapons are the ones with that element or attack tag
    -- (SurvivorConfig.SetMember), and SurvivorEquipment derives each set's weapon list from
    -- the same school, so no weapon id list is repeated. hits/cooldown count primary hits per
    -- set (or per weapon), damage is the share of the triggering hit, radius is in world units.
    setEffects = {
        ember = {element = "화염", weapon = "flamefield", damage = 2},
        storm = {element = "번개", hits = 6, cooldown = 2, damage = 1, searchRange = 1000},
        frost = {element = "얼음", hits = 4, cooldown = 5, freeze = 1, bossDamage = 1,
            model = [[Abilities\Spells\Undead\FrostNova\FrostNovaTarget.mdl]]},
        blade = {element = "칼날", cooldown = 8, radius = 220, damage = 1.5},
        apothecary = {element = "독", poisonMax = 4, spreadAt = 8, radius = 300, targets = 3},
        gravewarden = {element = "어둠", cooldown = 1, radius = 200, damage = 1.5, curse = 1},
        apprentice = {element = "연금술", reaction = 1.6},
        commander = {tag = "소환", hits = 6, cooldown = 2, damage = 2},
        bombardier = {tag = "낙하", hits = 4, cooldown = 4, fall = 0.65, damage = 0.4, radius = 0.7},
        destroyer = {tag = "폭발", hits = 3, cooldown = 2, radius = 160, damage = 0.4},
        tracker = {tag = "관통", step = 0.20, steps = 3},
        pursuer = {tag = "유도", after = 0.5, damage = 1.4},
        bulwark = {tag = "근접", duration = 3, taken = 0.85},
        mire = {tag = "장판", step = 0.1, hits = 6},
        conductor = {tag = "연쇄", cooldown = 2, damage = 0.6},
    },
    -- Blend with each enemy's original RGB; slow/freeze takes priority over poison, then curse.
    statusColors = {strength = 0.6, slow = {100, 175, 255}, poison = {130, 230, 120}, curse = {190, 140, 240}},
    -- Bezier throws: control point height = distance * arc (clamped); flight time grows with distance.
    throw = {arc = 0.35, minHeight = 120, maxHeight = 320, minFlight = 0.55, maxFlight = 0.8, flightRange = 800,
        model = [[Abilities\Spells\Other\AcidBomb\BottleMissile.mdl]]},
    -- Weapon actor motion and layout shared by the engines (SurvivorCombatWeapons):
    --   dropHeight   meteors and falling payloads start this high above their landing point
    --   bladeHeight  blades, slashes and the blade set's cleave fly this high above the ground
    --   missileSpread side offset between missiles of one volley; shardFan the turn between shards
    --   catchRadius  a returning blade turns again once this close to the hero
    --   extraDelay   delay between a cast and each extra attack, which applies extraStatus of the stacks
    --   residue      the poison residue zone (radius, duration, pulse)
    --   summon       follow ring (slotTurn, follow, spawn), leash beyond range, retarget interval,
    --                stop distance, attack animation and the archer's arrow
    weaponMotion = {
        dropHeight = 750, bladeHeight = 65, missileSpread = 18, shardFan = 0.17, catchRadius = 25,
        extraDelay = 0.18, extraStatus = 0.5,
        residue = {radius = 150, duration = 2, pulse = 0.5},
        summon = {slotTurn = 0.65, follow = 100, spawn = 80, leash = 350, retarget = 0.25, stop = 16, animation = 0.35,
            arrow = {life = 3, speed = 850, extraRange = 300, hitRadius = 24, height = 55, scale = 0.65}},
    },
    -- Every weapon's derived stats live in stats.weapons[id] (SurvivorAugments.Calculate).
    -- One registry entry per firing engine. This table holds the engine's data; at load
    -- SurvivorAugments adds fields(g, id, level, base) (growth formula -> stats.weapons[id])
    -- and rows(w, hit, weapon, id) (owned-weapon tooltip rows), and SurvivorCombat adds
    -- cast(id, shot) (shot nil = the weapon's own cast, else a multicast snapshot).
    -- A core engine has its own growth formulas, a base and per-level growth tables
    -- (levels[name][weapon level 1..7]): its reference weapon (Anya's) uses the base as is
    -- and keeps the engine's default visuals; another weapon on that engine overrides some
    -- base keys in weaponBases. Profile engines grow every weapon from its weaponProfiles
    -- entry instead (radiusRange: radius also grows with weapon range; pulseHaste: the
    -- attack interval shortens with cooldown reduction).
    -- phase: "early" weapons fire before status upkeep, "late" ones after the tick's spawns.
    -- single = the count reduced to 1 for each multicast extra attack; volley casts base
    -- and extra blades together (no snapshot); carry keeps overshoot time so zones never drift.
    -- fixed: an evolution that sets this field keeps the level growth it removes
    -- (levels[fixed] at the weapon's level) as a damage multiplier.
    -- rewardFields: the stats a boss reward must improve for this engine ("-" = lower is better);
    -- see SurvivorEquipment HelpfulBossIndex. damageLabel renames 피해 on growth cards.
    -- actor: the combat object identifier of the engine's blades or slashes (presentation
    -- style in SurvivorCombat); a weapon names its own actor to replace it.
    weaponEngines = {
        missile = {weapon = "firebolt", phase = "late", single = "count", rewardFields = {"damage", "count", "range", "-interval"},
            base = {interval = 0.8, damage = 40, speed = 850, range = 1000, lifetime = 5, hitRadius = 32},
            levels = {power = {1, 1.25, 1.5, 1.875, 2.25, 2.6, 3}, count = {1, 1, 2, 2, 3, 3, 4}}},
        zone = {weapon = "flamefield", phase = "late", carry = true, rewardFields = {"damage", "radius", "duration", "-interval"},
            base = {interval = 4.0, duration = 3.0, radius = 230, damage = 12, pulse = 0.5},
            levels = {power = {1, 1.3, 1.6, 2, 2.5, 2.9, 3.4}, radius = {1, 1, 1.15, 1.15, 1.3, 1.3, 1.45}, duration = {0, 0, 0, 1, 1, 1, 1.5}}},
        chain = {weapon = "chainlightning", phase = "late", fixed = "targets", rewardFields = {"damage", "targets", "range", "jumpRange", "-interval"},
            base = {interval = 2.2, damage = 45, range = 750, jumpRange = 350},
            levels = {power = {1, 1.3, 1.6, 1.9, 2.3, 2.6, 3}, targets = {3, 4, 5, 6, 7, 8, 9}}},
        orbit = {weapon = "orbitblade", phase = "early", volley = true, actor = "hsBlade", rewardFields = {"damage", "count", "radius", "duration", "-interval"},
            base = {damage = 30, radius = 180, period = 2.4, hitRadius = 65, hitInterval = 0.45, interval = 5.0, duration = 3.0},
            levels = {power = {1, 1.3, 1.6, 2, 2.5, 2.9, 3.4}, count = {2, 2, 3, 3, 4, 4, 5}}},
        strike = {weapon = "monsoon", phase = "late", single = "count", fixed = "count", rewardFields = {"damage", "count", "range", "radius", "-interval"},
            base = {interval = 3.2, damage = 55, range = 800, radius = 150},
            levels = {power = {1, 1.3, 1.6, 1.9, 2.3, 2.6, 3}, count = {1, 1, 2, 2, 3, 3, 4}}},
        cone = {weapon = "frontslash", phase = "late", actor = "hsSlash", rewardFields = {"damage", "range", "angle", "duration", "-interval"},
            base = {interval = 1.8, damage = 65, range = 320, angle = 100},
            levels = {power = {1, 1.3, 1.6, 2, 2.5, 2.9, 3.4}}},
        pierce = {weapon = "frostshard", phase = "late", rewardFields = {"damage", "pierce", "slowDuration", "-interval"},
            base = {interval = 1.6, damage = 30, speed = 650, range = 900, lifetime = 2.0, hitRadius = 45, slow = 0.30, slowDuration = 2.0},
            levels = {power = {1, 1.3, 1.6, 2, 2.5, 2.9, 3.4}, pierce = {2, 3, 3, 4, 5, 5, 6}}},
        nova = {profile = true, phase = "early", radiusRange = true}, field = {profile = true, phase = "early"},
        meteor = {profile = true, phase = "early", rewardFields = {"damage", "radius", "range", "-interval"}, damageLabel = "충돌 피해"},
        summon = {profile = true, phase = "early", pulseHaste = true, damageLabel = "소환 피해"},
        orb = {profile = true, phase = "early"}, boomerang = {profile = true, phase = "early"},
    },
    -- Core-engine Putress weapons override their engine's base values.
    weaponBases = {
        plaguedart = {damage = 18, interval = 1.4, slow = 0, slowDuration = 0},
        plaguetrail = {damage = 6, interval = 4.0, radius = 200},
        corrosion = {damage = 30, interval = 2.0, range = 300},
        deathcoil = {damage = 34, interval = 1.0},
        soulchain = {damage = 36, interval = 2.4},
        wraithguard = {damage = 24},
        acidvials = {damage = 40, interval = 3.0, radius = 130},
    },
    -- World Z = terrain Z + current fly height + model-relative height.
    -- impactHeightByType: optional rawcode -> body aim height overrides for differently sized models.
    missile = {launchHeight = 70, impactHeight = 60, impactHeightByType = {}},
    warningModel = [[Abilities\Weapons\FireBallMissile\FireBallMissile.mdl]],
    meteorModel = [[Abilities\Weapons\FireBallMissile\FireBallMissile.mdl]],
    meteorImpactModel = [[Objects\Spawnmodels\Other\NeutralBuildingExplosion\NeutralBuildingExplosion.mdl]],
    missileModel = [[Abilities\Weapons\SearingArrow\SearingArrowMissile.mdl]],
    -- Default effects of the nova burst and the chasing orb when the weapon names no model.
    novaModel = [[Abilities\Spells\Undead\FrostNova\FrostNovaTarget.mdl]],
    orbModel = [[Abilities\Spells\Orc\LightningShield\LightningShieldTarget.mdl]],
    -- Summon behaviour per weapons[id].summonKind. reach: attack reach (rangeReach: the weapon's
    -- range); follow: how close it stands to its target (followRange: a fraction of the range);
    -- ground: only ground enemies; attack: "arrow" (a homing arrow), "bite" (one direct hit) or
    -- "slam" (an area hit at the target, impactModel default slashModel; groundOnly hits);
    -- scale: the model scale before the weapon size.
    summonKinds = {
        banshee = {reach = 210, follow = 180, attack = "slam", scale = 0.9,
            impactModel = [[Abilities\Spells\Undead\FrostNova\FrostNovaTarget.mdl]]},
        archer = {rangeReach = true, followRange = 0.8, attack = "arrow", scale = 0.9},
        zombie = {reach = 85, follow = 60, ground = true, attack = "bite", scale = 0.9},
        brute = {reach = 160, follow = 120, ground = true, attack = "slam", groundOnly = true, scale = 0.8},
    },
    zoneModel = "Abilities\\Spells\\Human\\FlameStrike\\FlameStrike1.mdl",
    chainFalloff = 0.85,
    chainHitModel = [[Abilities\Weapons\Bolt\BoltImpact.mdl]],
    chainHitScale = 0.8, chainHitDuration = 0.45,
    bladeModel = "Abilities\\Weapons\\GlaiveMissile\\GlaiveMissile.mdl",
    monsoonModel = "Abilities\\Spells\\Other\\Monsoon\\MonsoonBoltTarget.mdl",
    slashModel = "Abilities\\Spells\\Other\\Cleave\\CleaveDamageTarget.mdl",
    -- Per-stage multipliers are explicit so balancing does not change weapon rules.
    stageLife = {1, 2.6, 5.0, 8.5, 13.0}, stageDamage = {1, 1.25, 1.5, 1.8, 2.1},
    stageSpawnRates = {1, 1.35, 1.75, 2.2, 2.7}, stageXP = {1, 1.15, 1.3, 1.45, 1.6},
    stageAttackSpeed = {1, 1.04, 1.08, 1.12, 1.16}, stageMoveSpeed = {1, 1.025, 1.05, 1.075, 1.10},
    stageBossLife = {1, 2.5, 4.5, 7.5, 11.0},
    -- Compositions change encounter roles without introducing unverified rawcodes.
    -- Per-stage rules. Combat, hazards, expedition and stage layout read these fields
    -- instead of branching on stage numbers:
    --   search: expedition layout and mode. count points (angles/distance override the spiral);
    --     mode trail/route visit each point in turn, study holds one landmark point, seals hold
    --     each point, courier hunts a moving courier; seconds is a study/seal point's hold time.
    --     The stage's texts (SurvivorStageData) read count and seconds from here.
    --   pattern: the boss attack (a bossSpecials kind, "target"/"cross" blasts, or "cycle")
    --   advantage: the boss mechanic softened by the stage's expedition finding (consumed once)
    --   riskReward: risk-chest offers (epicChance % per card; 100 = epic only)
    --   lava (hazard timing and its burst points around the centre, scaled with the arena), meleeScale, enrage (boss life fraction, blast interval), bossSupport
    encounters = {
        {ranged = 15, flying = 0, rangedStart = 45, flyingStart = 90,
            meleeSpeed = 1, meleeLife = 1, meleeName = "폐허 배회자", rangedName = "썩은 활잡이", flyingName = "폐허 가고일", bossName = "시체 수집자", pattern = "target",
            search = {count = 3, mode = "trail"}, advantage = {pattern = "target", blastDelay = 1},
            riskReward = {label = "희귀 이상", epicChance = 20}},
        {ranged = 45, flying = 10, rangedStart = 15, flyingStart = 90,
            meleeSpeed = 1.15, meleeLife = 0.85, meleeName = "잿더미 구울", rangedName = "불씨 술사", flyingName = "잿빛 가고일", bossName = "불타는 도살자", pattern = "dash",
            search = {count = 4, angles = {2.95, 2.2, 0.95, 0.2}, distance = 1050, mode = "route"}, advantage = {special = "dash", noTrail = true},
            riskReward = {label = "희귀 이상", epicChance = 20}, lava = {first = 35, interval = 22, delay = 1.8,
                points = {{x = -780, y = 0, radius = 190}, {x = 780, y = 0, radius = 190}}}},
        {ranged = 15, flying = 45, rangedStart = 20, flyingStart = 10,
            meleeSpeed = 1, meleeLife = 1, meleeName = "서리 망령", rangedName = "냉기 강령술사", flyingName = "서리날개 가고일", bossName = "납골당 파수꾼", pattern = "wave",
            search = {count = 1, mode = "study", seconds = 8}, advantage = {special = "wave", gapWidth = math.pi},
            riskReward = {label = "영웅 등급", epicChance = 100}},
        {ranged = 30, flying = 20, rangedStart = 10, flyingStart = 30,
            meleeSpeed = 0.85, meleeLife = 1.6, meleeName = "해골 추적병", rangedName = "저주의 사수", flyingName = "비명 밴시", bossName = "추적대장", pattern = "cross",
            search = {count = 3, mode = "courier"}, advantage = {cancelsSupport = true}, meleeScale = 1.2,
            bossSupport = {every = 4, delay = 2, kinds = {"ranged", "ranged", "melee"}},
            riskReward = {label = "영웅 등급", epicChance = 100}},
        {ranged = 35, flying = 30, rangedStart = 0, flyingStart = 0,
            meleeSpeed = 1.1, meleeLife = 1.2, meleeName = "사슬 근위병", rangedName = "지배의 강령술사", flyingName = "하수구 망령", bossName = "사슬의 감시자", pattern = "cycle",
            search = {count = 3, mode = "seals", seconds = 2}, advantage = {special = "chains", openCenterLane = true}, enrage = {life = 0.5, blastInterval = 3.5},
            riskReward = {label = "영웅 등급", epicChance = 100}},
    },
    -- Boss and elite specials (SurvivorCombatHazards registers one start/step per kind):
    -- warning geometry, motion and the damage log's name and dodge hint. An elite (the
    -- tracker trait's dash) uses elite's damage, delay and width instead of the boss values.
    bossSpecials = {
        elite = {damage = 26, delay = 1.2, width = 75},
        -- Friendly effects stay dimmed this long after the special's warning ends.
        warningTail = 3,
        dash = {width = 100, speed = 900, minDistance = 200, maxDistance = 750, edge = 32,
            trailLife = 2, trailDamage = 0.5, trailMarks = 8, trailScale = 1.3,
            trailModel = [[Abilities\Spells\NightElf\Immolation\ImmolationTarget.mdl]],
            name = "돌진", trailName = "돌진 잔불", hint = "돌진 통로의 옆으로 피하고 잔불이 사라질 때까지 접근하지 마세요."},
        -- gapWidth is the safe wedge (radians); a stage advantage may widen it.
        wave = {width = 65, startRadius = 120, speed = 340, maxRadius = 900, gapWidth = math.pi / 2, markers = 18, markerHeight = 55,
            name = "냉기 파동", hint = "초록색 표식 사이의 안전한 틈으로 이동하세요."},
        chains = {width = 65, laneSpacing = 240, laneLength = 900, posts = 5, postLife = 0.55, postScale = 0.5,
            postModel = [[Doodads\Dungeon\Props\ChainPost\ChainPost.mdl]],
            name = "사슬 봉쇄", hint = "예고된 줄 사이로 이동하세요. 수색 완료 시 첫 봉쇄의 중앙 줄이 사라집니다."},
        -- Blast patterns: one ring on the hero, or a centre ring with four delayed arms.
        cross = {radius = 150, arms = 4, armDistance = 340, armDelay = 0.4},
        -- The stage pattern "cycle" walks these in order.
        cycle = {"dash", "wave", "chains", "cross"},
    },
    -- Other enemy attacks: ranged shots, boss/lava blasts and the plague trait's field.
    enemyHazards = {
        missile = {life = 4, hitRadius = 45, scale = 0.95, color = {255, 70, 180},
            name = "원거리 사격", hint = "발사 방향의 옆으로 이동하거나 지형 뒤에서 사선을 끊으세요."},
        blast = {lavaDamage = 35, impactLife = 0.6, name = "보스 폭발", lavaName = "지하 분출",
            hint = "폭발이 확정되기 전에 원 바깥으로 이동하세요."},
        plague = {delay = 1.2, life = 5, tick = 1, radius = 160, damage = 12, markers = 12, markerScale = 0.4,
            markerColor = {230, 70, 220}, scale = 1.5, model = [[Abilities\Spells\Undead\PlagueCloud\PlagueCloudtarget.mdl]],
            name = "역병 장판", hint = "보라색 원 밖으로 이동하거나 역병술사를 먼저 처치하세요."},
    },
    -- Profile-engine weapons: base values for the shared profile growth formulas.
    weaponProfiles = {
        banshee = {interval = 7.5, damage = 22, radius = 130, range = 600, duration = 6, speed = 300, pulse = 1.8, slow = 0.25, count = 1, cap = 3},
        shadowarcher = {interval = 7.5, damage = 30, radius = 24, range = 700, duration = 6, speed = 300, pulse = 1.1, slow = 0, count = 1, cap = 3},
        plaguezombie = {interval = 7.5, damage = 12, radius = 70, range = 550, duration = 6, speed = 280, pulse = 1.2, slow = 0, count = 2, cap = 4},
        experiment = {interval = 8, damage = 70, radius = 170, range = 550, duration = 6, speed = 240, pulse = 2.2, slow = 0, count = 1, countGrowth = 0, cap = 2},
        frostnova = {interval = 4, damage = 38, radius = 280, range = 280, duration = 2.5, speed = 1, pulse = 1, slow = 0.45},
        blizzard = {interval = 6, damage = 20, radius = 240, range = 750, duration = 3, speed = 1, pulse = 0.6, slow = 0.2},
        meteor = {interval = 5.5, damage = 110, radius = 220, range = 800, duration = 2, speed = 1, pulse = 0.5, slow = 0},
        thunderorb = {interval = 3, damage = 20, radius = 150, range = 850, duration = 2.5, speed = 400, pulse = 0.35, slow = 0, chainInterval = 0.8, chainRange = 260, chainFraction = 0.35},
        returnblade = {interval = 2.8, damage = 42, radius = 60, range = 650, duration = 3, speed = 650, pulse = 1, slow = 0},
        plaguepool = {interval = 5, damage = 8, radius = 220, range = 750, duration = 4, speed = 1, pulse = 0.5, slow = 0.15},
        plaguejar = {interval = 5, damage = 70, radius = 200, range = 800, duration = 2, speed = 1, pulse = 0.5, slow = 0},
        catalyst = {interval = 3.5, damage = 45, radius = 200, range = 650, duration = 0.5, speed = 1, pulse = 1, slow = 0},
        boilingflask = {interval = 3.5, damage = 14, radius = 140, range = 700, duration = 3, speed = 380, pulse = 0.4, slow = 0, chainInterval = 0.8, chainRange = 260, chainFraction = 0.35},
        shadowscythe = {interval = 3, damage = 38, radius = 60, range = 650, duration = 3, speed = 650, pulse = 1, slow = 0},
    },
    frostModel = "Abilities\\Spells\\Other\\FrostArrows\\NagaColdArrowMissile.mdl",
}

do
    local c, listed = SurvivorConfig, {}
    -- Profile engines share one boss-reward stat list unless they name their own.
    for name, engine in pairs(c.weaponEngines) do
        engine.rewardFields = engine.rewardFields
            or {"damage", "radius", "range", "duration", "slowDurationBonus", "-interval"}
        assert(engine.phase == "early" or engine.phase == "late", "Weapon engine needs a firing phase " .. name)
        assert(engine.profile or engine.base and engine.levels and engine.levels.power, "Core engine needs a base and level tables " .. name)
        for _, list in pairs(engine.levels or {}) do assert(#list == c.growthMaxLevel, "Engine level tables cover every level " .. name) end
        assert(not engine.fixed or engine.levels[engine.fixed], "A fixed evolution field needs its level table " .. name)
    end
    for _, id in ipairs(c.weaponOrder) do
        local weapon = assert(c.weapons[id], "Unregistered weapon " .. id)
        assert(c.heroes[weapon.hero] and c.weaponEngines[weapon.engine], "Invalid weapon registry entry " .. id)
        listed[id] = true
    end
    for id in pairs(c.weapons) do assert(listed[id], "Weapon missing from cast order " .. id) end
    local rawcodes = {}
    for id, weapon in pairs(c.weapons) do
        assert(type(weapon.rawcode) == "string" and weapon.rawcode:match("^HsW[1-9A-S]$") and not rawcodes[weapon.rawcode],
            "Weapon needs a unique indicator rawcode " .. id)
        rawcodes[weapon.rawcode] = true
    end
    for _, id in ipairs(c.startingTrinkets) do
        local code = c.trinketRawcodes[id]
        assert(code and code:match("^HsT[1-9AB]$") and not rawcodes[code], "Trinket needs a unique indicator rawcode " .. id)
        rawcodes[code] = true
    end
    for id in pairs(c.trinketRawcodes) do assert(rawcodes[c.trinketRawcodes[id]], "Rawcode for an unlisted trinket " .. id) end
    for id, weapon in pairs(c.weapons) do
        local engine = c.weaponEngines[weapon.engine]
        assert((engine.profile == true) == (c.weaponProfiles[id] ~= nil), "Profile engines need a weaponProfiles entry " .. id)
        assert(engine.profile or engine.weapon == id or c.weaponBases[id], "Core-engine weapon needs base overrides " .. id)
    end
    for id, overrides in pairs(c.weaponBases) do
        local engine = c.weaponEngines[c.weapons[id].engine]
        assert(not engine.profile and engine.weapon ~= id, "Base overrides belong to a secondary core-engine weapon " .. id)
        for key in pairs(overrides) do assert(engine.base[key] ~= nil, "Unknown base override " .. id .. "." .. key) end
    end
    for heroId, profile in pairs(c.heroes) do
        -- The hero's own voice outside the stage chapters: risk completion and one escape line per stage.
        assert(profile.lines and profile.lines.riskDone and #profile.lines.escape == c.stages, "Hero needs its lines " .. heroId)
        for _, id in ipairs(profile.startingWeapons) do
            assert(c.weapons[id] and c.heroes[c.weapons[id].hero] == profile, "Foreign starting weapon " .. id)
        end
    end
    for id, effect in pairs(c.setEffects) do
        assert((effect.element ~= nil) ~= (effect.tag ~= nil), "Set effect needs one element or tag " .. id)
        assert(effect.element == nil or c.elements[effect.element], "Unknown set effect element " .. id)
        assert(effect.tag == nil or c.weaponTagColors[effect.tag], "Unknown set effect tag " .. id)
    end
end

-- A set school ({element = ...} or {tag = ...}, a setEffects entry or an equipment set)
-- holds a weapon when the weapon has that element or attack tag. Summon weapons carry an
-- element for their colours but belong only to the summon tag set, never an element set.
function SurvivorConfig.SetMember(school, id)
    local weapon = SurvivorConfig.weapons[id]
    if not school or not weapon then return false end
    if school.element then return weapon.element == school.element and weapon.engine ~= "summon" end
    for _, tag in ipairs(weapon.tags) do if tag == school.tag then return true end end
    return false
end

function SurvivorConfig.EnemyScaling(stage, stageElapsed, isBoss)
    local c = SurvivorConfig
    assert(c.stageLife[stage], "Invalid enemy stage")
    -- Bosses use their own stage HP curve, without a second minute-based bonus.
    local minute = isBoss and 1 or math.min(#c.enemyTimeLife, math.max(1, math.floor(stageElapsed / 60) + 1))
    return {
        life = isBoss and c.stageBossLife[stage] or c.stageLife[stage] * c.enemyTimeLife[minute],
        damage = c.stageDamage[stage] * c.enemyTimeDamage[minute],
        attackSpeed = c.stageAttackSpeed[stage] * c.enemyTimeAttackSpeed[minute],
        moveSpeed = c.stageMoveSpeed[stage] * c.enemyTimeMoveSpeed[minute],
    }
end

function SurvivorConfig.StageTiming(stage)
    return assert(SurvivorConfig.stageTimings[stage], "Invalid stage timing")
end

function SurvivorConfig.SpawnRate(difficultyId, stage, stageElapsed)
    local difficulty = SurvivorConfig.difficulties[difficultyId]
    assert(difficulty and SurvivorConfig.stageSpawnRates[stage], "Invalid spawn profile")
    if stageElapsed >= SurvivorConfig.StageTiming(stage).bossStart then return 0 end
    local minute = math.min(#SurvivorConfig.spawnTimeRates, math.max(1, math.floor(stageElapsed / 60) + 1))
    return SurvivorConfig.spawnRateMultiplier * difficulty.spawn * SurvivorConfig.stageSpawnRates[stage]
        * SurvivorConfig.spawnTimeRates[minute] / SurvivorConfig.spawnInterval
end

-- Update the existing table before ALICE's final initializer runs.
-- Actor debug UI is disabled; the optional vendor FDF/TOC is not needed.
ALICE_Config.ENABLE_DEBUG_MODE = false
ALICE_Config.PROTECTED_MODE = true
ALICE_Config.STORE_TRACEBACK_ON_CALLBACKS = false
ALICE_Config.NO_DESTRUCTABLE_ACTOR = true
ALICE_Config.NO_ITEM_ACTOR = true
