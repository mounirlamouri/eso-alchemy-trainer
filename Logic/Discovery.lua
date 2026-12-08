-- Which reagent traits are worth discovering, by gold. Pure Lua.
--
-- A craft whose reagents share a trait the character does not know yet teaches it (to every
-- reagent in the mix that has it) and gives extra XP. A discovery craft replaces one ordinary
-- craft of the plan, with the same solvent: it costs the difference in reagents, and its extra XP
-- shortens the end of the levelling, where each XP is worth the gold the last crafts cost.
--
--   value of a combination = traits learned x XP per trait x gold per XP of the last crafts
--   extra cost             = its reagents - the reagents of the ordinary craft it replaces
--
-- Combinations are taken greedily, best net saving first, re-counting what is left to learn after
-- each; one is planned only if it saves more than it costs.
--
-- XP per trait discovered: no published figure. Sunshine Daydream's discovery walkthrough
-- (athome360.com/craft-alchemy.html) gives three checkpoints: 19 Clear Water crafts reach rank 10,
-- 16 Pristine Water crafts then reach 15, and 8 more (three reagents) reach 18 or better. Counting
-- the traits those crafts teach with this addon's table (44, 23, 25) against UESP's XP per rank,
-- 10% of the solvent's ordinary XP per trait fits all three (5% or 15% do not). Measured on the
-- player's first discovery craft and used from then on.

local NS = TrainerCore_Target
NS.Discovery = NS.Discovery or {}
local Discovery = NS.Discovery

Discovery.DEFAULT_RATIO = 0.10 -- XP per trait learned, as a share of the solvent's ordinary XP

-- Traits that take effect in a mix (shared by two or more reagents, opposite absent).
local function activeTraits(combo, traits, opposites)
    local count, has = {}, {}
    for _, id in ipairs(combo) do
        for _, t in ipairs(traits[id] or {}) do
            count[t] = (count[t] or 0) + 1
            has[t] = true
        end
    end
    local active = {}
    for t, n in pairs(count) do
        if n >= 2 and not (opposites and opposites[t] and has[opposites[t]]) then active[#active + 1] = t end
    end
    table.sort(active)
    return active
end
Discovery.ActiveTraits = activeTraits

-- What a mix would teach: { { id, trait } } for every reagent with an active trait it does not
-- know. Empty when the mix makes nothing.
function Discovery.Learns(combo, traits, known, opposites)
    local out = {}
    for _, t in ipairs(activeTraits(combo, traits, opposites)) do
        for _, id in ipairs(combo) do
            local has = false
            for _, x in ipairs(traits[id] or {}) do if x == t then has = true end end
            if has and not (known[id] and known[id][t]) then out[#out + 1] = { id = id, trait = t } end
        end
    end
    return out
end

-- Every pair (and triple, when allowed) that makes something and teaches at least one trait.
-- A third reagent is kept only if it takes part in an active trait (otherwise it is waste).
local function combos(ids, traits, known, opposites, allowTriples)
    local list = {}
    local n = #ids
    for i = 1, n do
        for j = i + 1, n do
            local c = { ids[i], ids[j] }
            if #Discovery.Learns(c, traits, known, opposites) > 0 then list[#list + 1] = c end
            if allowTriples then
                for k = j + 1, n do
                    local t = { ids[i], ids[j], ids[k] }
                    local active = activeTraits(t, traits, opposites)
                    local useful = #active > 0
                    for _, id in ipairs(t) do
                        local takesPart = false
                        for _, a in ipairs(active) do
                            for _, x in ipairs(traits[id]) do if x == a then takesPart = true end end
                        end
                        if not takesPart then useful = false end
                    end
                    if useful and #Discovery.Learns(t, traits, known, opposites) > 0 then list[#list + 1] = t end
                end
            end
        end
    end
    return list
end

-- args = {
--   traits = { [id] = { trait x4 } }, known = { [id] = { [trait] = true } }, opposites,
--   unitCost = { [id] = gold },     -- what one reagent costs (market, or owned value); nil = unpriced
--   replacedCost,                   -- reagent gold of the ordinary craft a discovery replaces
--   xpPerTrait,                     -- XP one trait learned gives, at the solvent used
--   goldPerXp,                      -- what one XP costs at the end of the levelling
--   allowTriples, maxUnitCost,
-- }
-- Returns { chosen = { { reagents, learns, extra, value, net, xp } }, xp, value, extra,
--           rejected = number of mixes that teach something but cost more than they save,
--           bestRejected = the closest of those, remaining = traits still unknown afterwards }.
function Discovery.Plan(args)
    local traits, opposites = args.traits, args.opposites
    local known = {}
    for id, set in pairs(args.known or {}) do
        known[id] = {}
        for t, v in pairs(set) do known[id][t] = v end
    end
    local ids = {}
    for id in pairs(traits) do
        local cost = args.unitCost[id]
        if cost and (not args.maxUnitCost or cost <= args.maxUnitCost) then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local valuePerTrait = (args.xpPerTrait or 0) * (args.goldPerXp or 0)

    local function costOf(c)
        local g = 0
        for _, id in ipairs(c) do g = g + args.unitCost[id] end
        return g
    end
    local function evaluate(c)
        local learns = Discovery.Learns(c, traits, known, opposites)
        local extra = costOf(c) - (args.replacedCost or 0)
        local value = #learns * valuePerTrait
        return { reagents = c, learns = learns, extra = extra, value = value, net = value - extra,
                 xp = #learns * (args.xpPerTrait or 0) }
    end
    local function better(a, b)
        if not b then return true end
        if math.abs(a.net - b.net) > 1e-9 then return a.net > b.net end
        if #a.learns ~= #b.learns then return #a.learns > #b.learns end
        return table.concat(a.reagents, ",") < table.concat(b.reagents, ",")
    end

    local pool = combos(ids, traits, known, opposites, args.allowTriples)
    local result = { chosen = {}, xp = 0, value = 0, extra = 0, rejected = 0 }
    while true do
        local best, still = nil, {}
        for _, c in ipairs(pool) do
            local e = evaluate(c)
            if #e.learns > 0 then
                still[#still + 1] = c -- a mix that teaches nothing now never will again
                if better(e, best) then best = e end
            end
        end
        pool = still
        if not best or best.net <= 0 then break end
        result.chosen[#result.chosen + 1] = best
        result.xp, result.value, result.extra = result.xp + best.xp, result.value + best.value, result.extra + best.extra
        for _, l in ipairs(best.learns) do
            known[l.id] = known[l.id] or {}
            known[l.id][l.trait] = true
        end
    end
    -- What is left: mixes that would still teach something, none worth its cost.
    for _, c in ipairs(pool) do
        local e = evaluate(c)
        if #e.learns > 0 then
            result.rejected = result.rejected + 1
            if better(e, result.bestRejected) then result.bestRejected = e end
        end
    end
    local remaining = 0
    for id, list in pairs(traits) do
        for _, t in ipairs(list) do
            if not (known[id] and known[id][t]) then remaining = remaining + 1 end
        end
    end
    result.remaining = remaining
    return result
end
