-- Combat damage ledger: per weapon, the damage dealt this run, this stage and to bosses,
-- the seconds its slow was the strongest on an enemy and when the weapon was owned. The
-- damage board reads Rows, the result screen Report. SurvivorCombat attaches each run
-- table; the ledger lives in run.damageTotals and survives stages.
SurvivorCombatLedger = {}
do
    local run = nil
    -- run.damageTotals: weapon id -> {damage, stageDamage, bossDamage, slowSeconds, ownedAt}.
    function SurvivorCombatLedger.NewState() return {} end
    function SurvivorCombatLedger.Attach(state) run = state end
    -- A stage restarts each weapon's stage damage; the run totals carry over.
    function SurvivorCombatLedger.BeginStage()
        for _, data in pairs(run.damageTotals) do data.stageDamage = 0 end
    end
    -- Opens a row for every newly owned weapon; owned weapons keep theirs.
    function SurvivorCombatLedger.Track(ids)
        for _, id in ipairs(ids) do
            if not run.damageTotals[id] then
                run.damageTotals[id] = {damage = 0, stageDamage = 0, bossDamage = 0, slowSeconds = 0,
                    ownedAt = RunSession.GetElapsed()}
            end
        end
    end
    -- Damage a weapon actually dealt (life lost); untracked weapons record nothing.
    function SurvivorCombatLedger.Record(weapon, actual, isBoss)
        local data = weapon and run.damageTotals[weapon]
        if not data then return end
        data.damage, data.stageDamage = data.damage + actual, data.stageDamage + actual
        if isBoss then data.bossDamage = data.bossDamage + actual end
    end
    -- The weapon whose slow was the strongest on an enemy for dt seconds.
    function SurvivorCombatLedger.AddSlow(weapon, dt)
        local data = run.damageTotals[weapon]
        if data then data.slowSeconds = data.slowSeconds + dt end
    end
    function SurvivorCombatLedger.Rows(ids)
        local rows, now = {}, RunSession.GetElapsed()
        for _, id in ipairs(ids) do
            local data = run.damageTotals[id]
            if data then
                rows[#rows + 1] = {id = id, damage = data.damage, stageDamage = data.stageDamage,
                    bossDamage = data.bossDamage, slowSeconds = data.slowSeconds,
                    dps = data.damage / math.max(0.02, now - data.ownedAt)}
            end
        end
        return rows
    end
    function SurvivorCombatLedger.Report()
        local rows = {}
        for id, data in pairs(run.damageTotals) do rows[#rows + 1] = {id = id, damage = data.damage} end
        table.sort(rows, function(a, b) return a.damage > b.damage or a.damage == b.damage and a.id < b.id end)
        local lines = {}
        for i = 1, #rows do
            lines[#lines + 1] = SurvivorAugments.Get(rows[i].id).name .. string.format(" %.0f", rows[i].damage)
        end
        local text = SurvivorConfig.damageReport
        return #lines > 0 and text.title .. "\n" .. table.concat(lines, "\n") or text.empty
    end
end
