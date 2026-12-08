local NS = AlchemyTrainer
local C = NS.Candidates
local Data = NS.Data

-- Data sanity.
eq(#Data.SOLVENTS, 9, "nine solvent tiers")
local count = 0
for id, traits in pairs(Data.REAGENTS) do
    count = count + 1
    eq(#traits, 4, "reagent " .. id .. " has four traits")
end
eq(count, 38, "38 reagents")

-- Pair search over the real table: 703 pairs in total, 270 share a trait (cross-checked
-- independently against LibAlchemy's own combination rule during the analysis).
local pairsList = C.ValidPairs(Data.REAGENTS)
eq(#pairsList, 270, "valid pairs")
for _, p in ipairs(pairsList) do
    check(p.a < p.b and #p.shared > 0, "pair ordered and sharing")
end

-- Small synthetic case.
local tiny = { [1] = { "A", "B" }, [2] = { "B", "C" }, [3] = { "D", "E" } }
local tp = C.ValidPairs(tiny)
eq(#tp, 1, "only 1+2 share a trait")
eq(tp[1].shared[1], "B", "shared trait")

-- Build: cheapest pair per solvent, cap respected, poisons optional.
local solvents = {
    { id = 883, tier = 1, kind = "potion", requiredLevel = 1, name = "Water" },
    { id = 75357, tier = 1, kind = "poison", requiredLevel = 1, name = "Grease" },
}
local reagents = { [1] = { "A" }, [2] = { "A" }, [3] = { "A" }, [4] = { "A" } }
local prices = { [883] = 5, [75357] = 4, [1] = 100, [2] = 1, [3] = 2, [4] = 500 }
local list = C.Build({
    solvents = solvents, pairs = C.ValidPairs(reagents), prices = prices, owned = {},
    xpFor = function() return 10, "measured" end, maxReagentPrice = 200,
})
local hasFour = false
for _, c in ipairs(list) do
    for _, ing in ipairs(c.ingredients) do if ing.id == 4 then hasFour = true end end
end
check(not hasFour, "reagent over the cap is skipped")
eq(#list, 6, "3 affordable pairs x 2 solvents")

-- Planner on top: the poison solvent is cheaper, so it wins; reagents 2+3 are the cheapest pair.
local input = {
    currentRank = 1, currentXP = 0, maxRank = 3, rankStartXP = { 0, 50, 100 },
    passives = { { key = "solvent", purchased = 1, level = 1, ranks = {} } }, pointsAvailable = 0, candidates = list, prices = prices, owned = {}, ownedValue = 1,
}
local plan = NS.Planner.Run(input)
local step = plan.segments[1].steps[1]
eq(step.candidate.solvent, 75357, "cheaper poison solvent")
eq(step.candidate.reagents[1], 2, "cheapest pair a")
eq(step.candidate.reagents[2], 3, "cheapest pair b")
eq(step.crafts, 10, "100 XP / 10")

local noPoison = C.Build({
    solvents = solvents, pairs = C.ValidPairs(reagents), prices = prices, owned = {},
    xpFor = function() return 10, "measured" end, usePoisons = false,
})
for _, c in ipairs(noPoison) do check(c.solvent == 883, "only potions when poisons are off") end

-- Owned pairs are kept even when not among the cheapest.
local owned = { [1] = 40, [4] = 40 }
local withOwned = C.Build({
    solvents = { solvents[1] }, pairs = C.ValidPairs(reagents), prices = prices, owned = owned,
    xpFor = function() return 10, "measured" end,
})
local keptOwned = false
for _, c in ipairs(withOwned) do
    if c.reagents[1] == 1 and c.reagents[2] == 4 then keptOwned = true end
end
check(keptOwned, "well-stocked pair kept as an option")

-- Estimate.
eq(C.EstimateXp({ 0, 600, 1300 }, 1, 50), 100, "600 XP band / 6")
eq(C.EstimateXp({ 0 }, 5, 50), nil, "unknown band")

-- Trait discovery ----------------------------------------------------------------------------
local D = NS.Discovery
do
    local traits = {
        [1] = { "A", "B", "X1", "X2" },
        [2] = { "A", "C", "X3", "X4" },
        [3] = { "B", "C", "X5", "X6" },
        [4] = { "notA", "B", "X7", "X8" },
    }
    local opposites = { A = "notA", notA = "A" }
    local learns = D.Learns({ 1, 2 }, traits, {}, opposites)
    eq(#learns, 2, "a pair sharing one trait teaches it to both")
    eq(#D.Learns({ 1, 2 }, traits, { [1] = { A = true }, [2] = { A = true } }, opposites), 0, "nothing once known")
    eq(#D.Learns({ 1, 2, 4 }, traits, {}, opposites), 2, "A cancelled by its opposite; B shared by 1 and 4")
    eq(#D.Learns({ 1, 4 }, traits, {}, opposites), 2, "B still taught when A and notA meet")
    eq(#D.ActiveTraits({ 1, 4 }, traits, opposites), 1, "only B takes effect")

    -- Value: 100 XP per trait at 0.1 g/XP = 10g a trait. Replaced craft's reagents: 10g.
    local args = {
        traits = traits, known = {}, opposites = opposites,
        unitCost = { [1] = 5, [2] = 5, [3] = 40, [4] = 12 },
        replacedCost = 10, xpPerTrait = 100, goldPerXp = 0.1, allowTriples = false,
    }
    local r = D.Plan(args)
    eq(#r.chosen, 2, "two pairs pay")
    eq(r.chosen[1].reagents[1] .. "+" .. r.chosen[1].reagents[2], "1+2", "free pair first (20g saved, 0 extra)")
    eq(r.chosen[2].reagents[1] .. "+" .. r.chosen[2].reagents[2], "1+4", "then 1+4: 20g saved for 7g more")
    eq(r.xp, 400, "four traits")
    check(r.rejected > 0, "pairs with reagent 3 (40g) do not pay")
    eq(r.bestRejected.reagents[2], 3, "closest rejected uses reagent 3")
    args.goldPerXp = 0.5 -- dearer XP at the end: reagent 3 now pays (2 traits = 100g for 35g more)
    r = D.Plan(args)
    check(#r.chosen >= 3, "more discoveries pay when XP is dearer")
    args.goldPerXp, args.unitCost[2] = 0.1, nil
    r = D.Plan(args)
    for _, c in ipairs(r.chosen) do
        for _, id in ipairs(c.reagents) do check(id ~= 2, "unpriced reagent never planned") end
    end
end

-- The 10% figure: Sunshine Daydream's walkthrough (19 Clear Water pairs -> rank 10; 16 Pristine
-- Water pairs -> 15; 8 Pristine triples -> "18 or better") against UESP's XP per rank.
do
    local steps = {
        { { 30157, 30161 }, { 30157, 30162 }, { 30157, 30153 }, { 30148, 30160 }, { 30148, 30165 }, { 30148, 30154 },
          { 30160, 30164 }, { 30160, 30154 }, { 30164, 30163 }, { 30164, 30153 }, { 30164, 30159 }, { 30161, 30158 },
          { 30161, 30159 }, { 30162, 30149 }, { 30162, 30166 }, { 30151, 30165 }, { 30151, 30149 }, { 30151, 30152 },
          { 30151, 30166 } },
        { { 30156, 30155 }, { 30156, 30163 }, { 30156, 30165 }, { 30158, 30153 }, { 30158, 30152 }, { 30158, 30166 },
          { 30155, 30166 }, { 30155, 30159 }, { 30153, 30165 }, { 30166, 30159 }, { 30157, 77589 }, { 30160, 77591 },
          { 77585, 30165 }, { 77585, 30166 }, { 77587, 77590 }, { 77587, 77581 } },
        { { 77583, 77585, 30152 }, { 77583, 30160, 77591 }, { 77585, 77589, 77584 }, { 30151, 77587, 77589 },
          { 77591, 77590, 77584 }, { 77590, 30165, 77581 }, { 30155, 30165, 77584 }, { 30162, 77581, 30154 } },
    }
    local solventXp = { 5000, 8000, 8000 }
    local known, taught = {}, {}
    for i, list in ipairs(steps) do
        taught[i] = 0
        for _, mix in ipairs(list) do
            for _, l in ipairs(D.Learns(mix, NS.Data.REAGENTS, known, NS.Data.OPPOSITES)) do
                known[l.id] = known[l.id] or {}
                known[l.id][l.trait] = true
                taught[i] = taught[i] + 1
            end
        end
    end
    eq(taught[1] .. "/" .. taught[2] .. "/" .. taught[3], "44/23/25", "traits taught per step")
    local RANK = { [10] = 100255, [11] = 124655, [15] = 242155, [18] = 344755 }
    local function xpAfter(ratio, upTo)
        local xp = 0
        for i = 1, upTo do xp = xp + #steps[i] * solventXp[i] + taught[i] * ratio * solventXp[i] end
        return xp
    end
    local function fits(ratio)
        return xpAfter(ratio, 1) >= RANK[10] and xpAfter(ratio, 1) < RANK[11]
            and xpAfter(ratio, 2) >= RANK[15] and xpAfter(ratio, 3) >= RANK[18]
    end
    check(fits(D.DEFAULT_RATIO), "10% fits all three checkpoints")
    check(not fits(0.05), "5% does not reach rank 18")
    check(not fits(0.15), "15% overshoots rank 11 after the first step")
end
