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
do
    local traits = {
        [1] = { "A", "B", "X1", "X2" },
        [2] = { "A", "C", "X3", "X4" },
        [3] = { "B", "C", "X5", "X6" },
        [4] = { "notA", "B", "X7", "X8" },
    }
    local opposites = { A = "notA", notA = "A" }
    eq(#C.Learns({ 1, 2 }, traits, {}, opposites), 2, "a pair sharing one trait teaches it to both")
    eq(#C.Learns({ 1, 2 }, traits, { [1] = { A = true }, [2] = { A = true } }, opposites), 0, "nothing once known")
    eq(#C.Learns({ 1, 2 }, traits, { [1] = { A = true } }, opposites), 1, "only the reagent that does not know it")
    eq(#C.Learns({ 1, 2, 4 }, traits, {}, opposites), 2, "A cancelled by its opposite; B shared by 1 and 4")
    eq(#C.ActiveTraits({ 1, 4 }, traits, opposites), 1, "only B takes effect when A and notA meet")

    -- Build gives each kept pair its bonuses: one per (reagent, trait) it would teach this character.
    local list = C.Build({
        solvents = { { id = 900, tier = 1, kind = "potion", requiredLevel = 1, name = "S" } },
        pairs = C.ValidPairs(traits), prices = { [1] = 1, [2] = 1, [3] = 50, [4] = 50, [900] = 1 }, owned = {},
        xpFor = function() return 1000, "built-in" end,
        discovery = { traits = traits, known = { [1] = { A = true } }, opposites = opposites, xpPerTrait = 165 },
    })
    local pair12
    for _, c in ipairs(list) do
        if c.reagents[1] == 1 and c.reagents[2] == 2 then pair12 = c end
    end
    check(pair12 ~= nil, "the cheap pair is a candidate")
    eq(#pair12.bonuses, 1, "reagent 1 knows A already: only reagent 2 learns it")
    eq(pair12.bonuses[1].key, "2:A", "keyed by reagent and trait")
    eq(pair12.bonuses[1].xp, 165, "XP per trait as given")
    eq(C.DISCOVERY_XP, 150, "built-in: 150 base XP per trait (measured in game)")
end

-- The planner counts each reagent trait once across pairs (two pairs teaching reagent 2 trait A).
do
    local bonuses = { { key = "2:A", xp = 165 } }
    local input = {
        currentRank = 1, currentXP = 0, maxRank = 3, rankStartXP = { 0, 1000, 2000 },
        passives = {}, pointsAvailable = 0, prices = { [1] = 1, [2] = 1, [3] = 1 }, owned = {}, ownedValue = 1,
        candidates = {
            { key = "p12", xp = 100, ingredients = { { id = 1, qty = 1 }, { id = 2, qty = 1 } }, bonuses = bonuses },
            { key = "p23", xp = 100, ingredients = { { id = 2, qty = 1 }, { id = 3, qty = 1 } }, bonuses = bonuses },
        },
    }
    local plan = NS.Planner.Run(input)
    local total = 0
    for _, seg in ipairs(plan.segments) do for _, st in ipairs(seg.steps) do total = total + (st.bonusXp or 0) end end
    eq(total, 165, "earned once")
end
