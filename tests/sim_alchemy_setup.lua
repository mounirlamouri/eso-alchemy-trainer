-- Fake alchemy mechanics, loaded before AlchemyTrainer's files.

FAKE.levelPassiveId = { [CRAFTING_TYPE_ALCHEMY] = 1000 }
FAKE.solventPassive = FAKE.Passive(1000, "Solvent Proficiency", { 1, 10, 20, 30, 40, 44, 47, 50 }, NON_COMBAT_BONUS_ALCHEMY_LEVEL)
FAKE.points = 10

local function solventTier(id)
    for tier, ids in ipairs(AlchemyTrainer.Data.SOLVENTS) do
        if ids[1] == id or ids[2] == id then return tier end
    end
end
-- What the client reported for a real character (AlchemyAscent's saved variables): rank 1
-- unlocks the first two tiers, so nine tiers sit behind eight ranks.
local RANK_BY_TIER = { 1, 1, 2, 3, 4, 5, 6, 7, 8 }
function GetItemLinkRequiredCraftingSkillRank(link)
    local tier = solventTier(FAKE.idOf(link))
    return tier and RANK_BY_TIER[tier] or 0
end
-- The researched base XP per solvent tier, times the character's inspiration bonus.
local BASE_XP = { 1500, 5000, 8000, 12000, 16000, 20000, 20000, 20000, 20000 }
FAKE.BASE_XP = BASE_XP
local function xpFor(tier) return math.floor(BASE_XP[tier] * FAKE.Multiplier() + 0.5) end

-- Trait knowledge: FAKE.knownTraits[reagent][trait]. A trait shared by two reagents of a mix (and
-- not cancelled by its opposite) takes effect and is learned by every reagent of the mix with it.
-- A discovery gives a flat FAKE.DISCOVERY_XP per trait learned (times the bonus), as in the game,
-- reported as separate trait progress, not in the craft's inspiration. 180, not the game's 150, so
-- the tests can tell a measurement from the built-in value.
FAKE.knownTraits, FAKE.DISCOVERY_XP = {}, 180
function FAKE.KnowAllTraits()
    for id, list in pairs(AlchemyTrainer.Data.REAGENTS) do
        FAKE.knownTraits[id] = {}
        for _, t in ipairs(list) do FAKE.knownTraits[id][t] = true end
    end
end
local function active(mix)
    local count, has = {}, {}
    for _, id in ipairs(mix) do
        for _, t in ipairs(AlchemyTrainer.Data.REAGENTS[id] or {}) do count[t] = (count[t] or 0) + 1 has[t] = true end
    end
    local out = {}
    for t, n in pairs(count) do
        local opp = AlchemyTrainer.Data.OPPOSITES[t]
        if n >= 2 and not (opp and has[opp]) then out[#out + 1] = t end
    end
    return out
end
local function learns(mix)
    local out = {}
    for _, t in ipairs(active(mix)) do
        for _, id in ipairs(mix) do
            for _, x in ipairs(AlchemyTrainer.Data.REAGENTS[id]) do
                if x == t and not (FAKE.knownTraits[id] and FAKE.knownTraits[id][t]) then out[#out + 1] = { id = id, trait = t } end
            end
        end
    end
    return out
end
local function mixOf(a, b, c) return c and { a, b, c } or { a, b } end
FAKE.Learns = function(a, b, c) return learns(mixOf(a, b, c)) end

function GetItemLinkReagentTraitInfo(link, i)
    local id = FAKE.idOf(link)
    local t = AlchemyTrainer.Data.REAGENTS[id] and AlchemyTrainer.Data.REAGENTS[id][i]
    if not t then return nil end
    return (FAKE.knownTraits[id] and FAKE.knownTraits[id][t]) or false, (t:gsub("(%l)(%u)", "%1 %2"))
end

-- Every item is in the craft bag, so slot == item id.
function GetAlchemyResultingItemLink(_, s, _, a, _, b, _, c)
    local mix = mixOf(a, b, c)
    if #active(mix) == 0 then return "", PROSPECTIVE_ALCHEMY_RESULT_UNCRAFTABLE end
    return "", #learns(mix) > 0 and PROSPECTIVE_ALCHEMY_RESULT_UNKNOWN or PROSPECTIVE_ALCHEMY_RESULT_KNOWN
end
function GetAlchemyResultInspiration(_, s, _, a, _, b, _, c)
    if FAKE.noPredictor then return 0 end
    local base = xpFor(solventTier(s))
    return base + math.floor(#learns(mixOf(a, b, c)) * FAKE.DISCOVERY_XP * FAKE.Multiplier() + 0.5)
end
function GetMaxIterationsPossibleForAlchemyItem(_, s, _, a, _, b, _, c)
    local n = math.min(FAKE.inventory[s] or 0, FAKE.inventory[a] or 0, FAKE.inventory[b] or 0, 100)
    if c then n = math.min(n, FAKE.inventory[c] or 0) end
    return n
end
function GetNumLastCraftingResultLearnedTraits() return FAKE.lastLearned or 0 end
function CraftAlchemyItem(_, s, _, a, _, b, _, c, n)
    local tier = solventTier(s)
    local mix = mixOf(a, b, c)
    assert(GetNonCombatBonus(NON_COMBAT_BONUS_ALCHEMY_LEVEL) >= RANK_BY_TIER[tier], "crafted with a solvent above the passive level")
    assert(#active(mix) > 0, "crafted an inert mix")
    assert(not c or GetNonCombatBonus(NON_COMBAT_BONUS_ALCHEMY_THIRD_SLOT) > 0, "third reagent without Laboratory Use")
    assert(n >= 1 and n <= 100, "bad iteration count " .. tostring(n))
    local taught = learns(mix)
    assert(#taught == 0 or n == 1, "several crafts of a mix that teaches a trait")
    FAKE.Use(s, n) FAKE.Use(a, n) FAKE.Use(b, n)
    if c then FAKE.Use(c, n) end
    FAKE.lastLearned = #taught
    FAKE.discoveries = (FAKE.discoveries or 0) + #taught
    for _, l in ipairs(taught) do
        FAKE.knownTraits[l.id] = FAKE.knownTraits[l.id] or {}
        FAKE.knownTraits[l.id][l.trait] = true
    end
    local base = FAKE.zeroXp and 0 or xpFor(tier)
    local traitXp = FAKE.zeroXp and 0 or math.floor(#taught * FAKE.DISCOVERY_XP * FAKE.Multiplier() + 0.5)
    if traitXp > 0 and FAKE.traitXpInInspiration then
        return FAKE.GainXp(base + traitXp, n) -- n is 1 for a discovery
    end
    if traitXp > 0 then
        local before = FAKE.xp
        FAKE.xp = FAKE.xp + traitXp
        FAKE.Fire(EVENT_SKILL_XP_UPDATE, SKILL_TYPE_TRADESKILL, 1, PROGRESS_REASON_TRADESKILL_TRAIT, FAKE.Rank(), before, FAKE.xp)
    end
    FAKE.GainXp(base, n)
end

-- Prices: waters dearer than oils at low tiers; reagents spread out.
FAKE.prices = {}
FAKE.SetupPrices = function()
    for tier, ids in ipairs(AlchemyTrainer.Data.SOLVENTS) do
        FAKE.prices[ids[1]] = 5 * tier
        FAKE.prices[ids[2]] = 4 * tier + 3
    end
    local i = 0
    local ids = {}
    for id in pairs(AlchemyTrainer.Data.REAGENTS) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        i = i + 1
        FAKE.prices[id] = 20 + (i * 37) % 300
    end
end

FAKE.SolventXp = function(id) return xpFor(solventTier(id)) end
