-- AlchemyTrainer's connection to the game: builds the planner input from the live state and turns
-- the plan's next step into a craft at the alchemy station.

local NS = AlchemyTrainer
local Game = {}
NS.Game = Game
local Core, Data, Candidates = NS.Core, NS.Data, NS.Candidates

local PASSIVE_KEY = "solvent"

-- Reagent traits: LibAlchemy's live table when it looks sane, else the embedded copy.
local traitsCache, pairsCache
local function reagentTraits()
    if traitsCache then return traitsCache end
    local fromLib
    if LibAlchemy and type(LibAlchemy.reagents) == "table" then
        fromLib = {}
        local n = 0
        for id, entry in pairs(LibAlchemy.reagents) do
            local traits = type(entry) == "table" and entry[3]
            if type(id) == "number" and type(traits) == "table" and #traits >= 3 then
                fromLib[id] = traits
                n = n + 1
            end
        end
        if n < 30 then fromLib = nil end
    end
    -- Keep embedded reagents LibAlchemy does not know (and vice versa).
    traitsCache = {}
    for id, traits in pairs(Data.REAGENTS) do traitsCache[id] = traits end
    for id, traits in pairs(fromLib or {}) do traitsCache[id] = traits end
    traitsCache.source = fromLib and "LibAlchemy" or "built-in table"
    return traitsCache
end

local function validPairs()
    if not pairsCache then
        local traits = {}
        for id, t in pairs(reagentTraits()) do
            if type(id) == "number" then traits[id] = t end
        end
        pairsCache = Candidates.ValidPairs(traits)
    end
    return pairsCache
end

local function reagentIds()
    local ids = {}
    for id in pairs(reagentTraits()) do
        if type(id) == "number" then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

function Game.Passive()
    local abilityId = GetTradeskillLevelPassiveAbilityId(CRAFTING_TYPE_ALCHEMY)
    local skillData = NS.Skill.SkillDataForAbility(abilityId)
    if not skillData then
        -- Fallback: Solvent Proficiency is the alchemy passive with the most ranks (eight).
        local line = NS.Skill.LineData()
        for i = 1, line and line:GetNumSkills() or 0 do
            local sd = line:GetSkillDataByIndex(i)
            if sd and sd:IsPassive() and (not skillData or sd:GetNumRanks() > skillData:GetNumRanks()) then
                skillData = sd
            end
        end
    end
    return NS.Skill.Passive(PASSIVE_KEY, skillData, NON_COMBAT_BONUS_ALCHEMY_LEVEL)
end

function Game.Solvents()
    local list = {}
    for tier, ids in ipairs(Data.SOLVENTS) do
        for i, id in ipairs(ids) do
            local required = GetItemLinkRequiredCraftingSkillRank(Core.ItemLink(id))
            list[#list + 1] = {
                id = id, tier = tier, kind = (i == 2) and "poison" or "potion",
                requiredLevel = (required and required > 0) and required or tier,
                name = Core.ItemName(id),
            }
        end
    end
    return list
end

local function xpKey(solventId) return "s:" .. tostring(solventId) end

-- Traits this character knows, { [reagentId] = { [trait] = true } }. Data.REAGENTS lists traits in
-- the game's order, so trait i is GetItemLinkReagentTraitInfo(link, i).
function Game.KnownTraits()
    local known = {}
    for id, list in pairs(Data.REAGENTS) do
        local link = Core.ItemLink(id)
        known[id] = {}
        for i, t in ipairs(list) do
            if GetItemLinkReagentTraitInfo(link, i) then known[id][t] = true end
        end
    end
    return known
end

local function traitName(t) return (t:gsub("(%l)(%u)", "%1 %2")) end

-- XP per trait discovered as a share of the solvent's ordinary XP: measured, else the estimate.
function Game.DiscoveryRatio()
    local d = NS.settings.discovery
    if d and d.n and d.n > 0 and d.ratio then return d.ratio, "measured over " .. d.n .. " discovery craft(s)" end
    return NS.Discovery.DEFAULT_RATIO, "estimated from a published discovery walkthrough"
end

local discoveryCache = {}

-- Discoveries worth doing for this plan: { segmentIndex, segment, step, solvent, xpPerTrait,
-- goldPerXp, replacedCost, allowTriples, result = Discovery.Plan(...) }, or nil.
local function planDiscoveries(plan, prices, owned)
    if not NS.settings.discover then return nil end
    -- The discoveries go where an ordinary craft gives the most XP (the bonus is a share of it).
    local bestIndex, bestStep
    for i, seg in ipairs(plan.segments) do
        for _, step in ipairs(seg.steps) do
            if not bestStep or step.candidate.xp > bestStep.candidate.xp then bestIndex, bestStep = i, step end
        end
    end
    if not bestStep then return nil end
    -- Gold per XP at the very end: that is where the bonus XP saves crafts.
    local lastSeg = plan.segments[#plan.segments]
    local lastStep = lastSeg and lastSeg.steps[#lastSeg.steps]
    if not lastStep or lastStep.xp <= 0 then return nil end
    local goldPerXp = (lastStep.gold + lastStep.value) / lastStep.xp

    local ownedValue = NS.settings.ownedValue or 1
    local unitCost = {}
    for id in pairs(Data.REAGENTS) do
        local p = prices[id]
        if p then unitCost[id] = ((owned[id] or 0) > 0) and p * ownedValue or p end
    end
    local replaced = 0
    for _, id in ipairs(bestStep.candidate.reagents) do replaced = replaced + (unitCost[id] or prices[id] or 0) end
    local ratio = Game.DiscoveryRatio()
    local xpPerTrait = ratio * bestStep.candidate.xp
    local allowTriples = (GetNonCombatBonus(NON_COMBAT_BONUS_ALCHEMY_THIRD_SLOT) or 0) > 0
    local known = Game.KnownTraits()
    local knownCount, costSum = 0, 0
    for _, set in pairs(known) do for _ in pairs(set) do knownCount = knownCount + 1 end end
    -- The plan's own crafts teach their pair's shared traits on the first craft, for free.
    local byPlan = 0
    for _, seg in ipairs(plan.segments) do
        for _, step in ipairs(seg.steps) do
            for _, l in ipairs(NS.Discovery.Learns(step.candidate.reagents, Data.REAGENTS, known, Data.OPPOSITES)) do
                known[l.id] = known[l.id] or {}
                if not known[l.id][l.trait] then known[l.id][l.trait] = true byPlan = byPlan + 1 end
            end
        end
    end
    for _, c in pairs(unitCost) do costSum = costSum + c end
    local key = table.concat({ knownCount, byPlan, bestStep.candidate.solvent, math.floor(xpPerTrait),
        math.floor(goldPerXp * 1e5), math.floor(replaced), tostring(allowTriples), math.floor(costSum),
        tostring(NS.settings.maxUnitPrice) }, ":")
    local result = discoveryCache[key]
    if not result then
        result = NS.Discovery.Plan({
            traits = Data.REAGENTS, known = known, opposites = Data.OPPOSITES, unitCost = unitCost,
            replacedCost = replaced, xpPerTrait = xpPerTrait, goldPerXp = goldPerXp,
            allowTriples = allowTriples, maxUnitCost = NS.settings.maxUnitPrice,
        })
        discoveryCache = { [key] = result } -- keep only the latest
    end
    return {
        segmentIndex = bestIndex, segment = plan.segments[bestIndex], step = bestStep,
        solvent = bestStep.candidate.solvent, xpPerTrait = xpPerTrait, goldPerXp = goldPerXp,
        replacedCost = replaced, allowTriples = allowTriples, known = knownCount, byPlan = byPlan, result = result,
    }
end

local function comboText(reagents)
    local out = {}
    for _, id in ipairs(reagents) do out[#out + 1] = Core.ItemName(id) end
    return table.concat(out, " + ")
end

-- Adds the chosen discoveries' reagents to the plan's shopping list and a note to its summary.
local function attachDiscoveries(plan, d, owned)
    plan.discovery = d
    plan.notes = plan.notes or {}
    if not d then return end
    local r = d.result
    if #r.chosen == 0 then
        if r.rejected > 0 then
            plan.notes[#plan.notes + 1] = string.format("No trait discovery pays for itself (%s info explains).", NS.slash)
        end
        return
    end
    local traits = 0
    local byId = {}
    for _, e in ipairs(plan.shoppingList or {}) do byId[e.id] = e end
    for _, c in ipairs(r.chosen) do
        traits = traits + #c.learns
        for _, id in ipairs(c.reagents) do
            local e = byId[id]
            if not e then
                e = { id = id, buy = 0, owned = 0, price = NS.Prices.Get(id) }
                byId[id] = e
                plan.shoppingList[#plan.shoppingList + 1] = e
            end
            if (owned[id] or 0) - e.owned > 0 then e.owned = e.owned + 1 else e.buy = e.buy + 1 end
        end
    end
    plan.notes[#plan.notes + 1] = string.format(
        "Trait discoveries: %d craft(s) at ranks %d-%d teach %d trait(s) for +%s XP, saving about %s for %s of other reagents (%s info lists them).",
        #r.chosen, d.segment.fromRank, d.segment.toRank, traits, Core.FormatNumber(math.floor(r.xp)),
        Core.FormatGold(math.floor(r.value)), Core.FormatGold(math.max(0, math.floor(r.extra))), NS.slash)
end

-- XP per craft for a solvent: measured, else the same-tier sibling's measurement, else a guess.
-- Guesses are anchored to measured tiers so a higher tier is never guessed below a measured lower
-- one: otherwise a newly unlocked solvent would never be bought, and so never measured.
local TIER_GROWTH = 1.3 -- assumed XP ratio between neighbouring tiers, used only for guesses

local function makeXpFor(progress, passive, solvents)
    local measuredByTier = {}
    for _, s in ipairs(solvents) do
        local xp = NS.xpModel:Get(xpKey(s.id))
        if xp then measuredByTier[s.tier] = math.max(measuredByTier[s.tier] or 0, xp) end
    end
    return function(s)
        local xp, record = NS.xpModel:Get(xpKey(s.id))
        if xp then return xp, NS.XpModel.SourceOf(record) end
        if measuredByTier[s.tier] then return measuredByTier[s.tier], "estimate" end

        local rankInfo = passive and passive.ranks[s.requiredLevel]
        local unlock = rankInfo and rankInfo.lineRank or 1
        local guess = Candidates.EstimateXp(progress.rankStartXP, unlock, progress.maxRank)
        -- Several tiers can share one rank (rank 1 opens the first two): the higher is worth more.
        local lowerTiersSameRank = 0
        for _, other in ipairs(solvents) do
            if other.kind == s.kind and other.requiredLevel == s.requiredLevel and other.tier < s.tier then
                lowerTiersSameRank = lowerTiersSameRank + 1
            end
        end
        if guess then guess = guess * TIER_GROWTH ^ lowerTiersSameRank end
        for tier, value in pairs(measuredByTier) do
            if tier < s.tier then
                guess = math.max(guess or 0, value * TIER_GROWTH ^ (s.tier - tier))
            end
        end
        for tier, value in pairs(measuredByTier) do
            if tier > s.tier and guess then
                guess = math.min(guess, value / TIER_GROWTH ^ (tier - s.tier))
            end
        end
        return guess and math.max(1, math.floor(guess)) or nil, "estimate"
    end
end

function Game.BuildPlan()
    local progress = NS.Skill.Progress()
    if not progress or progress.maxRank == 0 then return nil, "skill data is not loaded yet" end
    local passive = Game.Passive()
    if not passive then return nil, "could not find the Solvent Proficiency passive" end
    local solvents = Game.Solvents()

    local ids = reagentIds()
    for _, s in ipairs(solvents) do ids[#ids + 1] = s.id end
    local prices, owned = {}, {}
    for _, id in ipairs(ids) do
        prices[id] = NS.Prices.Get(id)
        owned[id] = NS.Inventory.Count(id)
    end

    local settings = NS.settings
    local candidates = Candidates.Build({
        solvents = solvents, pairs = validPairs(), prices = prices, owned = owned,
        xpFor = makeXpFor(progress, passive, solvents),
        maxReagentPrice = settings.maxUnitPrice,
        usePotions = settings.usePotions, usePoisons = settings.usePoisons,
        reagentName = Core.ItemName,
    })
    local plan = NS.Planner.Run({
        currentRank = progress.rank, currentXP = progress.xp, maxRank = Core.TargetRank(progress),
        rankStartXP = progress.rankStartXP, passives = { passive },
        pointsAvailable = GetAvailableSkillPoints(),
        candidates = candidates, prices = prices, owned = owned, ownedValue = settings.ownedValue,
    })
    attachDiscoveries(plan, planDiscoveries(plan, prices, owned), owned)
    return plan, progress, { passive = passive, solvents = solvents, prices = prices, owned = owned }
end

-- Bag/slot arguments for the preview, iteration and craft calls (c, the third reagent, optional).
local function slots(solvent, a, b, c)
    local index = NS.Inventory.Index()
    local sB, sS = NS.Inventory.FindSlot(solvent, index)
    local aB, aS = NS.Inventory.FindSlot(a, index)
    local bB, bS = NS.Inventory.FindSlot(b, index)
    local cB, cS
    if c then cB, cS = NS.Inventory.FindSlot(c, index) end
    local missing = (not sB and solvent) or (not aB and a) or (not bB and b) or (c and not cB and c)
    if missing then return nil, missing end
    return { sB, sS, aB, aS, bB, bS, cB, cS }
end

-- Trait XP the game reports for the craft in progress (EVENT_SKILL_XP_UPDATE), one counter per
-- craft so that a reading taken after the next craft has started is not reset.
local traitCounter = { xp = 0 }
function Game.BeginCraft() traitCounter = { xp = 0 } end

local skippedDiscoveries = {}
local function discoveryKey(c) return table.concat(c.reagents, ",") end

-- The next planned discovery that can be crafted now, as a craft action, or nil.
local function discoveryAction(plan)
    local d = plan.discovery
    if not d or d.segmentIndex ~= 1 then return nil end
    for _, c in ipairs(d.result.chosen) do
        local key = discoveryKey(c)
        if not skippedDiscoveries[key] then
            local r = c.reagents
            local s = slots(d.solvent, r[1], r[2], r[3])
            if s then
                local _, prospective = GetAlchemyResultingItemLink(s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8], LINK_STYLE_DEFAULT)
                if prospective == PROSPECTIVE_ALCHEMY_RESULT_UNKNOWN then
                    return {
                        kind = "craft", iterations = 1, xpKey = xpKey(d.solvent), discovering = true, discovery = c,
                        label = string.format("discovery: %s + %s (%d trait(s))", Core.ItemName(d.solvent), comboText(r), #c.learns),
                        Craft = function()
                            Game.BeginCraft()
                            CraftAlchemyItem(s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8], 1)
                        end,
                    }
                end
                skippedDiscoveries[key] = true -- the game says it teaches nothing: already known
            else
                skippedDiscoveries[key] = true
                Core.Print("Skipping the discovery %s: not in your bags (%s buy lists it).", comboText(r), NS.slash)
            end
        end
    end
    return nil
end

-- opts.dry: describe the step without side effects beyond recording XP the game predicts.
function Game.NextAction(opts)
    opts = opts or {}
    local depth = opts.depth or 0
    local plan, progress, ctx = Game.BuildPlan()
    if not plan then return nil, progress end
    if plan.complete and #plan.segments == 0 then
        local target = Core.TargetRank(progress)
        if target < progress.maxRank then
            return { kind = "done", message = string.format("Alchemy has reached rank %d, the target (%s start 50 to go on).", target, NS.slash) }
        end
        return { kind = "done", message = "Alchemy is at the maximum rank." }
    end
    local nextAction = NS.Planner.NextAction(plan)
    if nextAction and #nextAction.buys > 0 then
        local b = nextAction.buys[1]
        return { kind = "spend", skillData = ctx.passive.skillData, name = string.format("%s rank %d", ctx.passive.name, b.rank) }
    end
    local discovery = not opts.dry and discoveryAction(plan) or nil
    if discovery then return discovery end

    local step = nextAction and nextAction.step
    if not step then return nil, plan.warnings[1] or "no craft is possible" end
    local c = step.candidate

    local s, missing = slots(c.solvent, c.reagents[1], c.reagents[2])
    if not s then
        return nil, string.format("out of %s; buy it (%s buy shows the list) and start again", Core.ItemName(missing), NS.slash)
    end
    local sB, sS, aB, aS, bB, bS = s[1], s[2], s[3], s[4], s[5], s[6]

    local _, prospective = GetAlchemyResultingItemLink(sB, sS, aB, aS, bB, bS, nil, nil, LINK_STYLE_DEFAULT)
    if prospective == PROSPECTIVE_ALCHEMY_RESULT_UNCRAFTABLE then
        return nil, string.format("the game says %s makes nothing; not crafting it", c.label)
    end
    local discovering = prospective == PROSPECTIVE_ALCHEMY_RESULT_UNKNOWN

    -- The game predicts the XP of this exact craft: use it instead of any estimate. Only for a
    -- known result: a craft that discovers a trait is quoted with a once-only bonus.
    local predicted = (prospective == PROSPECTIVE_ALCHEMY_RESULT_KNOWN) and GetAlchemyResultInspiration(sB, sS, aB, aS, bB, bS, nil, nil)
    if predicted and predicted > 0 then
        local known = NS.xpModel:Get(xpKey(c.solvent))
        if not known or math.abs(known - predicted) > 0.5 then
            NS.xpModel:Record(xpKey(c.solvent), predicted, { predicted = true, rank = progress.rank })
            if depth == 0 and (c.xpSource ~= "measured" or math.abs(c.xp - predicted) / predicted > 0.05) then
                return Game.NextAction({ depth = 1, dry = opts.dry }) -- re-plan with the real number
            end
        end
    end

    local maxIterations = GetMaxIterationsPossibleForAlchemyItem(sB, sS, aB, aS, bB, bS, nil, nil) or 0
    local n = math.min(step.crafts, NS.settings.batchSize, maxIterations)
    if discovering then n = math.min(n, 1) end -- the game allows one craft while a result is unknown
    if NS.Inventory.FreeSlots() < NS.settings.minFreeSlots then
        return nil, string.format("fewer than %d free bag slots", NS.settings.minFreeSlots)
    end
    if n < 1 then return nil, "the game allows no craft with these ingredients right now" end

    return {
        kind = "craft", label = c.label, iterations = n, xpKey = xpKey(c.solvent), discovering = discovering,
        Craft = function(k) Game.BeginCraft() CraftAlchemyItem(sB, sS, aB, aS, bB, bS, nil, nil, k) end,
    }
end

-- After a craft that taught traits: XP per trait as a share of the solvent's ordinary XP. The trait
-- XP is what the game reports as trait progress (EVENT_SKILL_XP_UPDATE), else the craft's
-- inspiration above the ordinary value.
local function recordDiscovery(action, inspiration, learned, counter)
    local regular = NS.xpModel:Get(action.xpKey)
    if not regular or regular <= 0 or learned < 1 then return end
    local bonus = counter.xp > 0 and counter.xp or ((inspiration or 0) - regular)
    if bonus <= 0 then return end
    local ratio = bonus / learned / regular
    local d = NS.settings.discovery
    local n = math.min(d.n or 0, 20)
    d.ratio = ((d.ratio or 0) * n + ratio) / (n + 1)
    d.n = (d.n or 0) + 1
end

function Game.OnCraftCompleted(action, iterations, inspiration)
    if action.discovering then
        -- A craft that discovers traits gives extra XP for the discovery: learn the discovery
        -- ratio from it, not the solvent's ordinary XP.
        local learned, counter = GetNumLastCraftingResultLearnedTraits() or 0, traitCounter
        zo_callLater(function() recordDiscovery(action, inspiration, learned, counter) end, 1500)
        return
    end
    if not iterations or iterations < 1 or not inspiration or inspiration <= 0 then return end
    local progress = NS.Skill.Progress()
    NS.xpModel:Record(action.xpKey, inspiration / iterations, { rank = progress and progress.rank })
end

-- A known (non-discovering) pair of owned reagents for a solvent's slot, as bag/slot values.
local function knownPairFor(sB, sS, index)
    for _, p in ipairs(validPairs()) do
        local aB, aS = NS.Inventory.FindSlot(p.a, index)
        local bB, bS
        if aB then bB, bS = NS.Inventory.FindSlot(p.b, index) end
        if aB and bB then
            local _, prospective = GetAlchemyResultingItemLink(sB, sS, aB, aS, bB, bS, nil, nil, LINK_STYLE_DEFAULT)
            -- Known results only: a pair that would discover a trait is quoted with a bonus.
            if prospective == PROSPECTIVE_ALCHEMY_RESULT_KNOWN then return aB, aS, bB, bS, p end
        end
    end
    return nil
end

-- At the station: read the game's predicted XP for every solvent the player carries.
-- Returns { measured = { solvent }, noAnswer = { solvent }, noPair = { solvent }, notOwned = { solvent } }.
function Game.ProbeStation()
    local index = NS.Inventory.Index()
    local progress = NS.Skill.Progress()
    local result = { measured = {}, noAnswer = {}, noPair = {}, notOwned = {} }
    for _, s in ipairs(Game.Solvents()) do
        local sB, sS = NS.Inventory.FindSlot(s.id, index)
        if not sB then
            result.notOwned[#result.notOwned + 1] = s
        else
            local aB, aS, bB, bS = knownPairFor(sB, sS, index)
            if not aB then
                result.noPair[#result.noPair + 1] = s
            else
                local xp = GetAlchemyResultInspiration(sB, sS, aB, aS, bB, bS, nil, nil)
                if xp and xp > 0 then
                    NS.xpModel:Record(xpKey(s.id), xp, { predicted = true, rank = progress and progress.rank })
                    result.measured[#result.measured + 1] = s
                else
                    result.noAnswer[#result.noAnswer + 1] = s
                end
            end
        end
    end
    return result
end

function Game.OnStationOpen()
    Game.ProbeStation()
end

-- What a craft (by hand or by any addon) will be measured as. Same arguments as CraftAlchemyItem.
function Game.DescribeCraft(sB, sS, aB, aS, bB, bS, cB, cS, n)
    Game.BeginCraft()
    local solventId = (sB == BAG_VIRTUAL) and sS or GetItemId(sB, sS)
    if not solventId or solventId == 0 then return nil end
    local _, prospective = GetAlchemyResultingItemLink(sB, sS, aB, aS, bB, bS, cB, cS, LINK_STYLE_DEFAULT)
    return { xpKey = xpKey(solventId), iterations = n or 1, discovering = prospective ~= PROSPECTIVE_ALCHEMY_RESULT_KNOWN }
end

function Game.CheckLines(plan, progress, ctx)
    local lines = {}
    local p = ctx.passive
    lines[#lines + 1] = string.format("%s: rank %d bought, crafting at level %d.", p.name, p.purchased, p.level)
    lines[#lines + 1] = "Reagent traits from the " .. reagentTraits().source .. "."
    local unpriced = {}
    for _, s in ipairs(ctx.solvents) do
        if not ctx.prices[s.id] and s.requiredLevel <= p.level then unpriced[#unpriced + 1] = s.name end
    end
    if #unpriced > 0 then
        lines[#lines + 1] = "|cFF8040No price for:|r " .. table.concat(unpriced, ", ") .. " (set one with " .. NS.slash .. " price)."
    end
    if not NS.settings.spendPoints then
        lines[#lines + 1] = "Skill points are not spent automatically (" .. NS.slash .. " set spendPoints true)."
    end
    return lines
end

function Game.XpLines()
    local lines = NS.Commands.BonusLines()
    lines[#lines + 1] = "XP per craft by solvent:"
    for _, s in ipairs(Game.Solvents()) do
        local xp, info = NS.xpModel:Get(xpKey(s.id))
        if xp then
            local how = info.builtIn and "built-in" or (info.predicted and "game prediction" or string.format("%d crafts", info.n))
            lines[#lines + 1] = string.format("  %s: %s (%s%s)", s.name, Core.FormatNumber(xp), how,
                info.rank and string.format(", at rank %d", info.rank) or "")
        end
    end
    return lines
end

function Game.DiscoverLines()
    local plan, why = Game.BuildPlan()
    if not plan then return { "No plan: " .. tostring(why) } end
    local lines = {}
    local total = 0
    for _, list in pairs(Data.REAGENTS) do total = total + #list end
    local ratio, source = Game.DiscoveryRatio()
    local d = plan.discovery
    if not NS.settings.discover then
        return { "Trait discoveries are not planned (" .. NS.slash .. " set discover true)." }
    end
    if not d then return { "Nothing to plan discoveries against (no crafts left in the plan)." } end
    lines[#lines + 1] = string.format("Traits known: %d of %d, and the plan's own crafts teach %d more. XP per trait learned: %d%% of the solvent's XP (%s).",
        d.known, total, d.byPlan, math.floor(ratio * 100 + 0.5), source)
    lines[#lines + 1] = string.format("Best done with %s (ranks %d-%d, %s XP a craft): a trait gives %s XP, worth %s at the end of the levelling (%.4f gold per XP).",
        Core.ItemName(d.solvent), d.segment.fromRank, d.segment.toRank, Core.FormatNumber(d.step.candidate.xp),
        Core.FormatNumber(math.floor(d.xpPerTrait)), Core.FormatGold(d.xpPerTrait * d.goldPerXp), d.goldPerXp)
    lines[#lines + 1] = string.format("Each discovery replaces an ordinary craft whose reagents cost %s.", Core.FormatGold(d.replacedCost))
    if not d.allowTriples then lines[#lines + 1] = "Laboratory Use is not owned: two reagents per discovery only." end
    local r = d.result
    if #r.chosen == 0 then
        lines[#lines + 1] = "No discovery pays for itself."
    else
        lines[#lines + 1] = string.format("Worth doing (%d):", #r.chosen)
        for _, c in ipairs(r.chosen) do
            local names, seen = {}, {}
            for _, l in ipairs(c.learns) do
                if not seen[l.trait] then seen[l.trait] = true names[#names + 1] = traitName(l.trait) end
            end
            lines[#lines + 1] = string.format("  %s: %d trait(s) (%s), costs %s %s, saves %s",
                comboText(c.reagents), #c.learns, table.concat(names, ", "),
                Core.FormatGold(math.abs(c.extra)), c.extra >= 0 and "more" or "less",
                Core.FormatGold(c.value))
        end
    end
    if r.rejected > 0 then
        local b = r.bestRejected
        lines[#lines + 1] = string.format("%d other mix(es) would teach traits but cost more than they save; the closest, %s, teaches %d for %s more reagents and saves %s.",
            r.rejected, comboText(b.reagents), #b.learns, Core.FormatGold(b.extra), Core.FormatGold(b.value))
    end
    lines[#lines + 1] = string.format("Traits left unknown afterwards: %d.", r.remaining)
    return lines
end

-- On an English client, compare the game's trait names with Data.REAGENTS's order.
local function traitOrderCheck()
    if GetCVar("language.2") ~= "en" then return "trait order not checked (client not in English)" end
    local bad = {}
    local function norm(s) return (tostring(s or ""):gsub("[%s']", ""):lower()) end
    for id, list in pairs(Data.REAGENTS) do
        local link = Core.ItemLink(id)
        for i, t in ipairs(list) do
            local _, name = GetItemLinkReagentTraitInfo(link, i)
            if name and name ~= "" and norm(name) ~= norm(t) then bad[#bad + 1] = Core.ItemName(id) break end
        end
    end
    if #bad == 0 then return "trait order matches the game" end
    return "|cFF8040trait order differs from the game for: " .. table.concat(bad, ", ") .. "|r"
end

function Game.Init()
    EVENT_MANAGER:RegisterForEvent(NS.name .. "Traits", EVENT_SKILL_XP_UPDATE,
        function(_, skillType, _, reason, _, previousXP, currentXP)
            if skillType == SKILL_TYPE_TRADESKILL and reason == PROGRESS_REASON_TRADESKILL_TRAIT then
                traitCounter.xp = traitCounter.xp + math.max(0, (currentXP or 0) - (previousXP or 0))
            end
        end)
end

function Game.DumpLines()
    local lines = {}
    local progress = NS.Skill.Progress()
    if progress then
        lines[#lines + 1] = string.format("%s rank %d, XP %d, max rank %d, rank %d starts at %d XP.", progress.name, progress.rank,
            progress.xp, progress.maxRank, progress.maxRank, progress.rankStartXP[progress.maxRank] or -1)
    end
    local passive = Game.Passive()
    if passive then lines[#lines + 1] = NS.Skill.DescribePassive(passive) end
    for _, s in ipairs(Game.Solvents()) do
        local price, source = NS.Prices.Get(s.id)
        lines[#lines + 1] = string.format("  %s (%d): needs level %d, %s %s, own %d", s.name, s.id, s.requiredLevel,
            Core.FormatGold(price), tostring(source or ""), NS.Inventory.Count(s.id))
    end
    lines[#lines + 1] = string.format("%d reagents (%s), %d valid pairs, %s. Skill points available: %d.",
        #reagentIds(), reagentTraits().source, #validPairs(), traitOrderCheck(), GetAvailableSkillPoints())
    return lines
end
