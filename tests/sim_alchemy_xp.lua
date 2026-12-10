-- XP recording (station predictions, crafts made by hand, discoveries), inspiration bonuses and
-- prices, against the fake client.
local NS = AlchemyTrainer
FAKE.SetupPrices()
local theirs = function() end
SLASH_COMMANDS["/train"] = theirs -- another addon owns /train
FAKE.Boot("AlchemyTrainer")
check(SLASH_COMMANDS["/train"] == theirs, "the other addon keeps /train")
eq(TrainerSlash.command, "/trainer", "ours is /trainer")
FAKE.Fire(EVENT_PLAYER_ACTIVATED)
check(FAKE.printed[#FAKE.printed]:find("/train belongs to another addon; use /trainer", 1, true), "the player is told")
local told = #FAKE.printed
FAKE.Fire(EVENT_PLAYER_ACTIVATED)
eq(#FAKE.printed, told, "told once")
FAKE.printed = {}
SLASH_COMMANDS["/trainer"]("price")
check(FAKE.printed[1]:find("No price overrides", 1, true), "/trainer works, without naming the craft when alone")
local function say(cmd) SLASH_COMMANDS["/alchtrain"](cmd) end
local function printed(text)
    for _, m in ipairs(FAKE.printed) do if m:find(text, 1, true) then return true end end
    return false
end
local function close(a, b, msg) check(a and math.abs(a - b) < 0.01, msg .. " (" .. tostring(a) .. " vs " .. b .. ")") end

-- One of each solvent (three of each) and one valid reagent pair, all traits already known.
for _, ids in ipairs(NS.Data.SOLVENTS) do FAKE.inventory[ids[1]] = 3 FAKE.inventory[ids[2]] = 3 end
local pair = NS.Candidates.ValidPairs(NS.Data.REAGENTS)[1]
FAKE.inventory[pair.a], FAKE.inventory[pair.b] = 20, 20
FAKE.KnowAllTraits()
FAKE.solventPassive.purchased, FAKE.solventPassive.rank = true, 3
FAKE.bonus[NON_COMBAT_BONUS_ALCHEMY_LEVEL] = 3

-- The built-in table holds the published values.
eq(NS.XP_DEFAULTS["s:883"], 1500, "Natural Water")
eq(NS.XP_DEFAULTS["s:23265"], 12000, "Cleansed Water")
eq(NS.XP_DEFAULTS["s:75365"], 20000, "Alkahest")

-- 1. Opening a station records the game's prediction for every carried solvent, without crafting.
local before = FAKE.crafts
FAKE.station = CRAFTING_TYPE_ALCHEMY
FAKE.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_ALCHEMY, false)
FAKE.Drain()
eq(FAKE.crafts, before, "nothing crafted")
for _, ids in ipairs(NS.Data.SOLVENTS) do
    for _, id in ipairs(ids) do
        eq(NS.xpModel:GetMeasured("s:" .. id), FAKE.SolventXp(id), "predicted XP for " .. id)
    end
end
close(NS.xpModel:Calibration(), 1, "predictions match the tables")
FAKE.printed = {}
say("measure")
check(printed("Commands ("), "measure is gone: the help is shown")
check(not printed("  measure"), "and does not list it")

-- 2. Bonuses are read from the game: ESO Plus + Orc + 45 champion points = +50%, before any craft.
NS.xpModel:Forget()
FAKE.SetBonus(true, 3, 45)
close(NS.xpModel:Boost(), 1.5, "bonus detected")
local xp, info = NS.xpModel:Get("s:23265")
eq(xp, 18000, "Cleansed Water: 12,000 x 1.5")
check(info.builtIn, "still a built-in value")
FAKE.printed = {}
say("info")
check(printed("ESO Plus +10%"), "info names ESO Plus")
check(printed("Orc Craftsman +10%"), "info names the racial")
check(printed("Inspiration Boost (3 of 3 stages) +30%"), "info names the champion star")
FAKE.SetBonus(false, 1, 20)
check(NS.Bonus.Describe():find("1 of 3 stages", 1, true), "20 points is one stage")

-- 3. Samples are stored without the bonus, and shared with characters that have another bonus.
NS.xpModel:Forget()
FAKE.SetBonus(true, 3, 45)
CraftAlchemyItem(BAG_VIRTUAL, 4570, BAG_VIRTUAL, pair.a, BAG_VIRTUAL, pair.b, nil, nil, 1)
FAKE.Drain()
eq(NS.xpModel:GetMeasured("s:4570"), FAKE.SolventXp(4570), "measured for this character")
close(NS.settings.xp.samples["s:4570"].xp, 8000, "stored as base XP")
FAKE.SetBonus(false, 1, 0)
eq(NS.xpModel:Get("s:4570"), 8000, "another character without the bonus sees the base value")

-- 4. A craft made by hand (through the game's own craft function) is measured per iteration. During
--    an event the game does not expose (+10%), measurements come out above the table and xp says so.
NS.xpModel:Forget()
FAKE.SetBonus(true, 1, 0, 10)
CraftAlchemyItem(BAG_VIRTUAL, 1187, BAG_VIRTUAL, pair.a, BAG_VIRTUAL, pair.b, nil, nil, 2)
FAKE.Drain()
eq(NS.xpModel:GetMeasured("s:1187"), FAKE.SolventXp(1187), "manual craft measured per iteration")
close(NS.xpModel:Calibration(), 1.2 / 1.1, "measured above the table by the event's share")
FAKE.printed = {}
say("info")
check(printed("an event bonus"), "info points at an unexposed bonus")
FAKE.SetBonus(false, 1, 0, 0)

-- 5. A character at the cap gets no XP: nothing is recorded from such a craft.
NS.xpModel:Forget()
FAKE.zeroXp = true
CraftAlchemyItem(BAG_VIRTUAL, 1187, BAG_VIRTUAL, pair.a, BAG_VIRTUAL, pair.b, nil, nil, 1)
FAKE.Drain()
eq(NS.xpModel:GetMeasured("s:1187"), nil, "zero XP is not a measurement")
FAKE.zeroXp = false

-- 6. Built-in values count as known XP in the plan (not estimates); a measurement beats them.
NS.xpModel:Forget()
local savedDefault = NS.xpModel.defaults["s:883"]
NS.xpModel.defaults["s:883"] = 77
xp, info = NS.xpModel:Get("s:883")
eq(xp, 77, "built-in used")
check(info.builtIn, "flagged built-in")
local plan = NS.Game.BuildPlan()
check(plan ~= nil, "plan builds with built-in values")
for _, seg in ipairs(plan.segments) do
    for _, step in ipairs(seg.steps) do
        if step.candidate.solvent == 883 then eq(step.candidate.xpSource, "built-in", "built-in XP is not an estimate") end
    end
end
eq(plan.estimated, 0, "no segment rests on a guess")
NS.xpModel.defaults["s:883"] = savedDefault

-- 7. A discovery made by hand teaches the XP per trait, whether the game reports the trait XP
--    separately or inside the craft's inspiration.
NS.xpModel:Forget()
FAKE.inventory[1187] = 10
for _, inInspiration in ipairs({ false, true }) do
    FAKE.traitXpInInspiration = inInspiration
    NS.settings.discovery = {}
    FAKE.knownTraits[pair.a], FAKE.knownTraits[pair.b] = {}, {}
    check(#FAKE.Learns(pair.a, pair.b) >= 2, "the pair teaches again")
    CraftAlchemyItem(BAG_VIRTUAL, 1187, BAG_VIRTUAL, pair.a, BAG_VIRTUAL, pair.b, nil, nil, 1)
    FAKE.Drain()
    eq(NS.settings.discovery.n, 1, "one discovery measured")
    near(NS.settings.discovery.xp, 180, 0.5, "180 XP per trait, stored without the bonus")
    eq(NS.xpModel:GetMeasured("s:1187"), nil, "a discovery is not taken as the solvent's ordinary XP")
end
FAKE.traitXpInInspiration = false

-- 8. Prices: TTC first, then ATT, then MM, although LibPrice itself always tries MM first;
-- or MM, ATT, TTC with priceOrder mm.
NS.Prices.ClearCache()
FAKE.sourcePrices = { mm = { [30148] = 999, [30149] = 70 }, ttc = { [30148] = 40 }, att = { [30149] = 55 } }
local price, source = NS.Prices.Get(30148)
eq(price, 40, "TTC's price used over MM's")
eq(source, "ttc", "labelled TTC")
price, source = NS.Prices.Get(30149)
eq(price, 55, "no TTC price: ATT next")
eq(source, "att", "labelled ATT")
FAKE.sourcePrices.att = {}
NS.Prices.ClearCache()
price, source = NS.Prices.Get(30149)
eq(price .. source, "70mm", "MM last")
-- priceOrder "mm": LibPrice's own order, MM, then ATT, then TTC.
FAKE.sourcePrices = { mm = { [30148] = 999 }, ttc = { [30148] = 40, [30149] = 60 }, att = { [30149] = 55 } }
say("set priceOrder mm")
eq(NS.settings.priceOrder, "mm", "priceOrder set")
price, source = NS.Prices.Get(30148)
eq(price .. source, "999mm", "MM first")
price, source = NS.Prices.Get(30149)
eq(price .. source, "55att", "no MM price: ATT next")
MasterMerchant, TamrielTradeCentre = {}, {}
eq(NS.Prices.SourcesText(), "prices from Master Merchant, then Tamriel Trade Centre", "the plan names MM first")
MasterMerchant, TamrielTradeCentre = nil, nil
say("set priceOrder ebay")
eq(NS.settings.priceOrder, "mm", "an unknown order is refused")
say("set priceOrder ttc")
price, source = NS.Prices.Get(30148)
eq(price .. source, "40ttc", "back to TTC first")
FAKE.sourcePrices = nil
NS.Prices.ClearCache()

-- 9. Price overrides: set, list, clear one, clear all.
FAKE.printed = {}
say("price")
check(printed("No price overrides"), "nothing to list yet")
say("price 30148 25")
say("price 30149 33")
eq(NS.Prices.Get(30148), 25, "override used")
FAKE.printed = {}
say("price")
check(printed("Price overrides (2)"), "lists both")
say("price 30148 clear")
eq(NS.settings.priceOverrides[30148], nil, "one cleared")
eq(NS.settings.priceOverrides[30149], 33, "the other kept")
FAKE.printed = {}
say("price clear")
check(printed("Cleared 1 price override"), "clear all reports how many")
eq(next(NS.settings.priceOverrides), nil, "none left")
check(NS.Prices.Get(30149) ~= 33, "market price again")

-- 10. Settings: spendPoints is on/off (older saves held "auto" / "confirm" / "never"); no debug.
for _, case in ipairs({ { "auto", true }, { "confirm", false }, { "never", false } }) do
    NS.settings.spendPoints, NS.settings.debug = case[1], true
    NS.SettingsCore.Init(NS.savedVariables, {}, {})
    eq(NS.settings.spendPoints, case[2], "spendPoints " .. case[1] .. " converted")
    eq(NS.settings.debug, nil, "debug removed")
end
FAKE.printed = {}
say("set")
check(printed("spendPoints = false"), "set lists spendPoints as on/off")
check(not printed("debug"), "set no longer lists debug")
say("set spendPoints true")
eq(NS.settings.spendPoints, true, "set spendPoints true")

-- 11. Output also goes to LibDebugLogger (when installed), colour codes stripped, "%" kept as is.
FAKE.logged = {}
FAKE.SetBonus(true, 1, 0)
say("info")
local function logged(text)
    for _, e in ipairs(FAKE.logged) do if e.text:find(text, 1, true) then return e end end
end
local bonusEntry = logged("ESO Plus +10%")
check(bonusEntry ~= nil, "the bonus line is logged, with its % sign")
eq(bonusEntry and bonusEntry.tag, "AlchemyTrainer", "under the addon's name")
check(logged("Trait discoveries:") ~= nil, "the info window is logged too")
check(not logged("|c"), "colour codes stripped")
FAKE.SetBonus(false, 1, 0)

-- 12. The settings panel (LibAddonMenu): one per addon, the shared groups plus "Solvents".
do
    eq(FAKE.lam.name, "AlchemyTrainerPanel", "panel registered")
    eq(FAKE.lam.panel.data.name, "Alchemy Trainer", "under the addon's title")
    eq(FAKE.lam.panel.data.author, "test author", "author as the game reports it from the manifest")
    local order = {}
    local function find(name, list)
        for _, c in ipairs(list or FAKE.lam.controls) do
            if c.name == name or c.title == name then return c end
            if c.controls then local f = find(name, c.controls) if f then return f end end
        end
    end
    for _, c in ipairs(FAKE.lam.controls) do order[#order + 1] = c.name or c.title or c.type end
    local joined = table.concat(order, "|")
    check(joined:find("Levelling|", 1, true) and joined:find("Cost|", 1, true), "Levelling and Cost groups")
    check(joined:find("Cost|First price source|", 1, true), "the price order opens the Cost group")
    check(joined:find("Solvents|Use potion solvents (waters)|Use poison solvents (oils)|Advanced", 1, true), "Solvents before Advanced")
    check(FAKE.lam.controls[1].text():find("Inspiration bonus on this character", 1, true), "the bonus line comes first")

    local spend = find("Spend skill points automatically")
    eq(spend.default, true, "spend points: on by default")
    spend.setFunc(false) eq(NS.settings.spendPoints, false, "turned off") spend.setFunc(true)
    eq(find("Start when I open an alchemy station").default, false, "auto start: off by default")

    local owned = find("Value of items I own")
    eq(owned.getFunc(), 100, "owned items: 100% by default")
    owned.setFunc(25) near(NS.settings.ownedValue, 0.25, 1e-9, "25% stored as 0.25") owned.setFunc(100)
    local maxPrice = find("Never use an ingredient more expensive than")
    eq(maxPrice.getFunc(), "2000", "price limit: 2,000 by default")
    maxPrice.setFunc("1500") eq(NS.settings.maxUnitPrice, 1500, "price limit changed")
    maxPrice.setFunc("abc") eq(NS.settings.maxUnitPrice, 1500, "not a number: ignored") maxPrice.setFunc("2000")
    find("Use poison solvents (oils)").setFunc(false) eq(NS.settings.usePoisons, false, "poisons off") find("Use poison solvents (oils)").setFunc(true)
    eq(find("Crafts per batch").getFunc(), 50, "batch: 50 by default")
    eq(find("Stop below this many free bag slots").getFunc(), 3, "free slots: 3 by default")

    -- Price overrides: listed with the market price, removed one by one or all at once.
    NS.settings.priceOverrides = {}
    local overridesText = find("Price overrides")
    check(overridesText.text():find("None set", 1, true), "none set")
    check(find("Remove").disabled(), "remove greyed out without overrides")
    say("price 30148 25") say("price 30149 33")
    CALLBACK_MANAGER:FireCallbacks("LAM-PanelOpened", FAKE.lam.panel)
    local dropdown = _G["AlchemyTrainerPanelOverrides"]
    eq(#dropdown.choices, 2, "dropdown lists both overrides")
    check(overridesText.text():find("(market ", 1, true), "listed with the market price")
    check(not find("Remove").disabled(), "remove usable")
    find("Override").setFunc(30148)
    find("Remove").func()
    eq(NS.settings.priceOverrides[30148], nil, "removed")
    eq(NS.settings.priceOverrides[30149], 33, "the other kept")
    eq(#dropdown.choices, 1, "dropdown updated")
    find("Clear all overrides").func()
    eq(next(NS.settings.priceOverrides), nil, "all cleared")
end

for _, m in ipairs(FAKE.printed) do check(not m:find("Error"), "no error: " .. m) end
