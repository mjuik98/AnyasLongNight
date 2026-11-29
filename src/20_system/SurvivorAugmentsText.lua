-- Growth text: each weapon engine's tooltip rows (SurvivorConfig.weaponEngines[engine].rows),
-- owned weapon/trinket tooltips, growth-card labels and the before/after card previews.
-- Runtime tooltips and the native object descriptions (build/lib/catalog.mjs) share it.
SurvivorAugmentsText = {}
do
    local catalog = SurvivorAugmentsData.catalog -- Completed by SurvivorAugments at load.
    local engines = SurvivorConfig.weaponEngines
    -- Trailing zeros are dropped so 30.0 reads as 30 and 2.40 as 2.4.
    local function StatNumber(value, decimals)
        local text = string.format("%." .. decimals .. "f", value)
        if decimals > 0 then text = (text:gsub("0+$", ""):gsub("%.$", "")) end
        return text
    end
    -- Rows are {label, value, decimals, suffix}; zero values are omitted rather than shown blank.
    local function StatLines(lines, rows)
        for _, row in ipairs(rows) do
            local value = row[2]
            if type(value) == "string" or value > 0 then
                if type(value) ~= "string" then value = StatNumber(value, row[3] or 0) .. (row[4] or "") end
                lines[#lines + 1] = "|cffffcc00" .. row[1] .. ":|r " .. value
            end
        end
    end
    -- Weapons list shared stats in a fixed order (count, damage, range, area, duration, cooldown),
    -- followed by weapon-specific stats and notes. engines[name].rows(w, hit, weapon, id)
    -- returns the engine's rows and notes; hit is the target-type suffix for damage.
    function engines.missile.rows(w, hit)
        return {{"투사체 수", w.count}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.hitRadius},
            {"지속 시간", w.lifetime, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"투사체 속도", w.speed}}
    end
    function engines.zone.rows(w, hit)
        return {{"피해", w.damage, 1, hit}, {"범위", w.radius},
            {"지속 시간", w.duration, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"타격 간격", w.pulse, 2, "초"}}
    end
    function engines.chain.rows(w, hit)
        return {{"최대 대상", w.targets}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"쿨다운", w.interval, 2, "초"},
            {"연쇄 거리", w.jumpRange}}, {"전이마다 피해 -15%"}
    end
    function engines.orbit.rows(w, hit, _, id)
        return {{"투사체 수", w.count}, {"피해", w.damage, 1, hit},
            {"범위", w.radius}, {"지속 시간", w.duration, 2, "초"},
            {"쿨다운", w.interval, 2, "초"}, {"타격 간격", w.hitInterval, 2, "초"}},
            {id == engines.orbit.weapon and "새 칼날은 기존 칼날과 중첩" or "새 망령은 기존 망령과 중첩"}
    end
    function engines.strike.rows(w, hit, weapon)
        return {{weapon.thrown and "약병 수" or "낙뢰 수", w.count}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.radius}, {"쿨다운", w.interval, 2, "초"}}
    end
    function engines.cone.rows(w, hit)
        return {{"피해", w.damage, 1, hit}, {"거리", w.range},
            {"지속 시간", w.duration, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"각도", w.angle, 0, "도"}}, {"대상별 1회 타격"}
    end
    function engines.pierce.rows(w, hit)
        local rows = {{"투사체 수", (w.count or 1) > 1 and w.count or 0},
            {"최대 관통", w.pierce}, {"피해", w.damage, 1, hit},
            {"거리", w.range}, {"범위", w.hitRadius},
            {"지속 시간", w.lifetime, 2, "초"}, {"쿨다운", w.interval, 2, "초"},
            {"투사체 속도", w.speed}}
        if w.slow > 0 then
            rows[#rows + 1] = {"둔화", string.format("-%.0f%% · %s초", w.slow * 100, StatNumber(w.slowDuration, 2))}
        end
        return rows
    end
    -- Profile engines share damage, range, area, duration (unless instant) and cooldown rows.
    local function ProfileRows(w, hit, instant)
        local rows = {{"피해", w.damage, 1, hit}, {"거리", w.range}, {"범위", w.radius}}
        if not instant then rows[#rows + 1] = {"지속 시간", w.duration, 2, "초"} end
        rows[#rows + 1] = {"쿨다운", w.interval, 2, "초"}
        return rows
    end
    function engines.nova.rows(w, hit) return ProfileRows(w, hit) end
    function engines.field.rows(w, hit) return ProfileRows(w, hit) end
    function engines.meteor.rows(w, hit) return ProfileRows(w, hit, true) end
    function engines.summon.rows(w, hit)
        local rows = ProfileRows(w, hit)
        rows[#rows + 1] = {"소환 수", math.min(w.cap, w.count)}
        rows[#rows + 1] = {"소환 상한", w.cap}
        rows[#rows + 1] = {"공격 간격", w.pulse, 2, "초"}
        return rows
    end
    function engines.orb.rows(w, hit)
        return ProfileRows(w, hit),
            {string.format("전이: 피해 %.0f%% · 주변 적 1명 · 간격 %.1f초 · 재전이 없음", w.chainFraction * 100, w.chainInterval)}
    end
    function engines.boomerang.rows(w, hit) return ProfileRows(w, hit), {"귀환 후 남은 시간 동안 재발사"} end
    local function WeaponRows(id, entry, stats)
        local kind, target = entry.text:match("^(.*) · (지상.*)$")
        assert(kind, "Weapon text must end with its target type")
        local weapon = SurvivorConfig.weapons[id]
        local rows, notes = engines[weapon.engine].rows(stats.weapons[id], " (" .. target .. ")", weapon, id)
        local status = stats.status and stats.status[id]
        if status then
            rows[#rows + 1] = {"중독", status.poison, 0, "스택/타격"}
            rows[#rows + 1] = {"저주", status.curse, 0, "스택/타격"}
            rows[#rows + 1] = {"반응 피해", status.reaction * 100, 0, "%"}
            rows[#rows + 1] = {"저주 대상 추가 피해", status.cursedBonus * 100, 0, "%"}
            rows[#rows + 1] = {"귀환 시 저주 대상 추가 피해", status.returnBonus * 100, 0, "%"}
            if status.reaction > 0 then
                notes = notes or {}
                notes[#notes + 1] = status.reactionAll and "반응: 중독 전부 소모" or "반응: 중독 절반 소모"
            end
        end
        if stats.multiCount > 0 then
            rows[#rows + 1] = {"추가 공격", string.format("%d회 (개별 피해 %.0f%%)", stats.multiCount, stats.multiDamage * 100)}
        end
        return rows, notes, kind
    end
    local function WeaponTooltip(id, entry, stats)
        local rows, notes, kind = WeaponRows(id, entry, stats)
        local lines = {SurvivorAugments.WeaponTags(id), kind}
        StatLines(lines, rows)
        for _, note in ipairs(notes or {}) do lines[#lines + 1] = "※ " .. note end
        return table.concat(lines, "\n")
    end
    for name, engine in pairs(engines) do assert(engine.rows, "Weapon engine needs tooltip rows " .. name) end
    -- How each trinket states its effect, by entry.display (SurvivorAugmentsData; default
    -- "amount"): owned(entry, build, level) is the held tooltip, preview(entry, build, level)
    -- the growth card's before → after. Filled below once Delta exists.
    local trinketDisplays
    -- A projectile-only trinket says when no held weapon uses it yet.
    local function ProjectileNote(entry, build)
        return entry.projectileOnly and not SurvivorAugments.HasProjectileWeapon(build)
            and "\n|cffffcc00현재 적용 무기 없음|r" or ""
    end
    function SurvivorAugmentsText.OwnedTooltip(id, build)
        local entry, stats = catalog[id], build.stats
        local level = SurvivorAugments.Level(build, id)
        local description = entry.text
        if entry.kind == "weapon" then
            description = WeaponTooltip(id, entry, stats)
        elseif entry.kind == "trinket" then
            description = trinketDisplays[entry.display or "amount"].owned(entry, build, level) .. ProjectileNote(entry, build)
        end
        local evolved = build.evolutions and build.evolutions[id]
        if evolved then description = description .. "\n|cffffcc00진화: " .. catalog[evolved].name .. "|r\n" .. catalog[evolved].text end
        return description
    end
    function SurvivorAugmentsText.ChoiceLabel(id, build)
        local entry, level = catalog[id], SurvivorAugments.Level(build, id)
        if entry.kind == "recovery" then return "남은 성장 후보 없음" end
        if entry.kind == "evolution" then return "|cffffcc00" .. catalog[entry.weapon].name .. " 진화 · 택 1|r" end
        local kind = entry.kind == "weapon" and "무기" or "장신구"
        if level == 0 then return "|cff80ff80신규 " .. kind .. " · Lv.1|r" end
        return "|cffffdd7d" .. kind .. " 강화 · Lv." .. level .. " → " .. (level + 1) .. "|r"
    end
    local function Delta(label, before, after, decimals, suffix, relative)
        decimals, suffix = decimals or 0, suffix or ""
        -- Preserve small real changes instead of rounding both sides to the same value.
        while decimals < 4 and string.format("%." .. decimals .. "f", before) == string.format("%." .. decimals .. "f", after)
            and before ~= after do decimals = decimals + 1 end
        local change = relative and before > 0 and string.format(" (%+.1f%%)", (after / before - 1) * 100) or ""
        change = change:gsub("%.0%%", "%%")
        return label .. " " .. StatNumber(before, decimals) .. suffix .. " → |cff80ff80"
            .. StatNumber(after, decimals) .. suffix .. change .. "|r"
    end
    trinketDisplays = {
        -- statName +N per level (unit default "%").
        amount = {
            owned = function(entry, _, level)
                return string.format("%s +%.0f%s", entry.statName, level * entry.amount * (entry.unit and 1 or 100), entry.unit or "%")
            end,
            preview = function(entry, _, level)
                local amount = entry.amount * (entry.unit and 1 or 100)
                local before = level * amount
                return Delta(entry.statName, before, before + amount, 0, entry.unit or "%")
            end,
        },
        -- Cooldown speed bonus shown as the reduction it gives: 1 - 1 / (1 + bonus).
        cooldown = {
            owned = function(entry, _, level)
                return string.format("모든 무기 쿨다운 -%.1f%%", (1 - 1 / (1 + level * entry.amount)) * 100)
            end,
            preview = function(entry, _, level)
                return Delta(entry.statName, (1 / (1 + level * entry.amount) - 1) * 100,
                    (1 / (1 + (level + 1) * entry.amount) - 1) * 100, 1, "%")
            end,
        },
        -- Extra attacks and their damage share (SurvivorStats.Multicast).
        multicast = {
            owned = function(_, build)
                return string.format("추가 공격 +%d회\n추가 공격 피해 %.0f%%", build.stats.multiCount, build.stats.multiDamage * 100)
            end,
            preview = function(_, build, level)
                local count, share = SurvivorStats.Multicast(level + 1)
                local lines = {}
                if build.stats.multiCount ~= count then
                    lines[#lines + 1] = Delta("추가 공격", build.stats.multiCount, count, 0, "회")
                end
                if build.stats.multiDamage ~= share then
                    lines[#lines + 1] = Delta("추가 공격 피해", build.stats.multiDamage * 100, share * 100, 0, "%")
                end
                return table.concat(lines, "\n")
            end,
        },
    }
    for id, entry in pairs(catalog) do
        assert(entry.kind ~= "trinket" or trinketDisplays[entry.display or "amount"], "Unknown trinket display " .. id)
    end
    function SurvivorAugmentsText.Preview(id, build)
        local entry = catalog[id]
        if entry.kind == "recovery" then
            return string.format("생명력 %d%% 회복\n무기·장신구 슬롯을 사용하지 않습니다.", math.floor(entry.heal * 100 + 0.5))
        end
        if entry.kind == "evolution" then return "진화 선택 후 변경 불가" end
        if entry.kind == "trinket" then
            return trinketDisplays[entry.display or "amount"].preview(entry, build, SurvivorAugments.Level(build, id))
                .. ProjectileNote(entry, build)
        end
        local preview = {levels = {}, equipmentBonuses = build.equipmentBonuses,
            talentTotals = build.talentTotals, evolutions = build.evolutions}
        for key, value in pairs(build.levels) do preview.levels[key] = value end
        local level = SurvivorAugments.Level(build, id)
        preview.levels[id] = level + 1
        local old, new = WeaponRows(id, entry, build.stats), WeaponRows(id, entry, SurvivorStats.Calculate(preview))
        local before, lines = {}, {}
        for _, row in ipairs(old) do before[row[1]] = row[2] end
        -- First acquisition shows core performance; existing weapons show only real differences.
        local core = { ["피해"] = true, ["투사체 수"] = true, ["최대 대상"] = true,
            ["최대 관통"] = true, ["약병 수"] = true, ["낙뢰 수"] = true, ["소환 수"] = true,
            ["쿨다운"] = true }
        for _, row in ipairs(new) do
            local label, value, decimals, suffix = row[1], row[2], row[3] or 0, row[4] or ""
            if label == "피해" then
                suffix = ""
                label = SurvivorConfig.weaponEngines[SurvivorConfig.weapons[id].engine].damageLabel or label
            end
            if level == 0 then
                if core[row[1]] and type(value) == "number" and value > 0 then
                    lines[#lines + 1] = label .. " " .. StatNumber(value, decimals) .. suffix
                end
            else
                local previous = before[row[1]]
                if type(value) == "number" then
                    previous = previous or 0
                    if math.abs(value - previous) > 0.0000001 then
                        lines[#lines + 1] = Delta(label, previous, value, decimals, suffix, row[1] == "피해")
                    end
                elseif value ~= previous then
                    lines[#lines + 1] = label .. " " .. tostring(previous or "없음") .. " → |cff80ff80" .. value .. "|r"
                end
            end
        end
        return #lines > 0 and table.concat(lines, "\n") or "현재 적용 수치 변화 없음"
    end
end
