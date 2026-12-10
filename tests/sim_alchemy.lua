-- Runs AlchemyTrainer against the fake client from rank 1 to 50.
local NS = AlchemyTrainer
FAKE.SetupPrices()
-- ProvisioningTrainer loaded first (a stand-in): it created the shared registry.
local provHeard
TrainerSlash = { entries = { { name = "ProvisioningTrainer", words = { "prov", "provisioning" },
    craftingType = CRAFTING_TYPE_PROVISIONING, slash = "/provtrain", handle = function(t) provHeard = t end } } }
FAKE.Boot("AlchemyTrainer")
check(SLASH_COMMANDS["/alchtrain"] ~= nil, "slash command registered")

-- The shared command: /train, with both addons in it.
eq(TrainerSlash.command, "/train", "/train installed")
eq(#TrainerSlash.entries, 2, "both addons registered")
SLASH_COMMANDS["/train"]("prov buy 30")
eq(provHeard, "buy 30", "/train prov goes to provisioning")
FAKE.printed = {}
SLASH_COMMANDS["/train"]("plan")
check(FAKE.printed[1] and FAKE.printed[1]:find("Which craft?", 1, true), "away from a station it asks which craft")
FAKE.printed = {}
SLASH_COMMANDS["/train"]("alch buy")
check(FAKE.printed[1] and FAKE.printed[1]:find("To buy", 1, true), "/train alch buy shows the alchemy list")
FAKE.station = CRAFTING_TYPE_ALCHEMY
FAKE.printed = {}
SLASH_COMMANDS["/train"]("buy")
check(FAKE.printed[1] and FAKE.printed[1]:find("To buy", 1, true), "at an alchemy station, /train buy is alchemy's")
FAKE.station = 0
FAKE.printed = {}
SLASH_COMMANDS["/alchtrain"]("help")
check(FAKE.printed[1]:find("/alchtrain <command>, or /train alch <command>", 1, true), "help names both ways")
FAKE.Fire(EVENT_PLAYER_ACTIVATED)
check(not FAKE.printed[#FAKE.printed]:find("belongs to another addon", 1, true), "no notice when /train is ours")

-- Every command runs without an error away from the station.
for _, cmd in ipairs({ "plan", "buy", "info", "price", "set", "set ownedValue 1", "help", "start" }) do
    SLASH_COMMANDS["/alchtrain"](cmd)
end
for _, msg in ipairs(FAKE.printed) do
    check(not msg:find("Error"), "no error from a command: " .. msg)
end
-- The trimmed commands are gone: each shows the help instead.
for _, cmd in ipairs({ "cost", "check", "xp", "dump", "dry", "target", "stop", "discover", "measure", "spend" }) do
    FAKE.printed = {}
    SLASH_COMMANDS["/alchtrain"](cmd)
    check(FAKE.printed[1] and FAKE.printed[1]:find("Commands (", 1, true), cmd .. " is gone")
end
FAKE.printed = {}
SLASH_COMMANDS["/alchtrain"]("help")
eq(#FAKE.printed, 7, "help lists six commands under its title")

local plan = NS.Game.BuildPlan()
check(plan.complete, "a complete plan exists")
local firstTotal = plan.totals.gold
check(firstTotal > 0, "the plan costs something")
-- Tiers 6-9 all give 20,000 XP, so ranks 6 and 7 (Cloud Mist, Star Dew) unlock nothing better.
eq(plan.points.needed, 5, "five Solvent Proficiency ranks; the two that add no XP are kept")
check(plan.totals.crafts >= 250 and plan.totals.crafts <= 260, "about 255 potions, as eso-hub's route (" .. plan.totals.crafts .. ")")

local function buyShoppingList()
    local p = NS.Game.BuildPlan()
    for _, e in ipairs(p.shoppingList) do
        if e.buy > 0 then FAKE.inventory[e.id] = (FAKE.inventory[e.id] or 0) + e.buy end
    end
end

-- A new alchemist (no trait known): the plan counts the traits its own pairs will teach, 150 XP
-- each (built in), once per reagent trait.
plan = NS.Game.BuildPlan()
local bonusXp, bonusTraits = 0, 0
for _, seg in ipairs(plan.segments) do
    for _, step in ipairs(seg.steps) do
        if (step.bonusXp or 0) > 0 then
            bonusXp = bonusXp + step.bonusXp
            bonusTraits = bonusTraits + #step.candidate.bonuses
        end
    end
end
check(bonusTraits >= 2, "the first pair teaches traits (" .. bonusTraits .. ")")
eq(bonusXp, 150 * bonusTraits, "150 XP per trait, counted once each")
check(plan.segments[1].steps[1].bonusXp > 0, "earned on the first craft")
FAKE.KnowAllTraits()
local known = NS.Game.BuildPlan()
local withBonus, without = plan.totals.crafts, known.totals.crafts
check(withBonus <= without, "the bonus never adds crafts (" .. withBonus .. " vs " .. without .. ")")
for _, seg in ipairs(known.segments) do
    for _, step in ipairs(seg.steps) do eq(step.bonusXp, 0, "a character that knows every trait earns no bonus") end
end
FAKE.knownTraits = {}

FAKE.station = CRAFTING_TYPE_ALCHEMY
FAKE.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_ALCHEMY, false)
-- A target rank: "start 10" levels to 10 and stops there, spending no point that unlocks at 10.
FAKE.printed = {}
SLASH_COMMANDS["/alchtrain"]("plan 10")
local p10 = NS.Game.BuildPlan()
eq(p10.segments[#p10.segments].toRank, 10, "plan stops at the target")
local spentBefore = FAKE.spent or 0
for _ = 1, 5 do
    buyShoppingList()
    SLASH_COMMANDS["/alchtrain"]("start 10")
    FAKE.Drain()
    if FAKE.Rank() >= 10 then break end
end
check(FAKE.Rank() >= 10 and FAKE.Rank() < 12, "stopped at the target (rank " .. FAKE.Rank() .. ")")
local saidTarget = false
for _, m in ipairs(FAKE.printed) do if m:find("reached rank 10, the target", 1, true) then saidTarget = true end end
check(saidTarget, "says the target is reached")
eq(FAKE.spent or 0, spentBefore + 1, "only the rank-1 point; the one unlocking at 10 waits")
SLASH_COMMANDS["/alchtrain"]("start abc")
check(FAKE.printed[#FAKE.printed]:find("takes a target rank", 1, true), "a bad target is explained")
SLASH_COMMANDS["/alchtrain"]("plan 50")
check(NS.targetRank == nil, "plan 50 clears it")

-- Leaving the station mid-batch: the runner stops and says why, and the batch that completes after
-- the player left is still measured.
local function readings()
    local n = 0
    for _, sample in pairs(NS.settings.xp.samples) do n = n + sample.n end
    return n
end
buyShoppingList()
FAKE.station = CRAFTING_TYPE_ALCHEMY
local craftedBefore = FAKE.crafts
FAKE.printed = {}
SLASH_COMMANDS["/alchtrain"]("start 15")
local guard = 0
while FAKE.crafts == craftedBefore and guard < 50 do FAKE.Drain(1) guard = guard + 1 end
check(FAKE.crafts > craftedBefore, "a batch was sent")
FAKE.station = 0
local readingsWhenLeft = readings()
FAKE.Fire(EVENT_END_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_ALCHEMY)
local craftedWhenLeft = FAKE.crafts
FAKE.Drain()
eq(FAKE.crafts, craftedWhenLeft, "no batch after leaving")
local saidLeft = false
for _, m in ipairs(FAKE.printed) do if m:find("Stopped: left the station", 1, true) then saidLeft = true end end
check(saidLeft, "says it stopped because the player left")
eq(readings(), readingsWhenLeft + 1, "the batch that completed after leaving is measured")
FAKE.station = CRAFTING_TYPE_ALCHEMY
SLASH_COMMANDS["/alchtrain"]("plan 50")

-- The station's own Start/Stop levelling button, on the game's keybind strip.
check(FAKE.Button("UI_SHORTCUT_TERTIARY") == nil, "no button before the station shows")
FAKE.ShowScene("alchemy")
local button = FAKE.Button("UI_SHORTCUT_TERTIARY")
check(button ~= nil, "the station shows a button")
eq(button and button.name, "Start levelling", "button says start")
check(button and button.enabled, "the button is enabled below the top rank")
SLASH_COMMANDS["/alchtrain"]("plan 30")
eq(FAKE.Button("UI_SHORTCUT_TERTIARY").name, "Start levelling to rank 30", "button names the target")
SLASH_COMMANDS["/alchtrain"]("plan 50")
local craftedBeforeButton = FAKE.crafts
FAKE.Button("UI_SHORTCUT_TERTIARY").Press()
check(NS.Runner.IsRunning(), "the button starts levelling")
check(FAKE.crafts > craftedBeforeButton, "the button's start crafts")
eq(FAKE.Button("UI_SHORTCUT_TERTIARY").name, "Stop levelling", "button says stop while running")
FAKE.printed = {}
FAKE.Button("UI_SHORTCUT_TERTIARY").Press()
check(not NS.Runner.IsRunning(), "the button stops levelling")
check((FAKE.printed[#FAKE.printed] or ""):find("Stopped: stopped by you", 1, true), "says why it stopped")
FAKE.Drain()
FAKE.HideScene("alchemy")
check(FAKE.Button("UI_SHORTCUT_TERTIARY") == nil, "the button goes with the station")

local rounds = 0
while FAKE.Rank() < 50 and rounds < 40 do
    rounds = rounds + 1
    buyShoppingList()
    SLASH_COMMANDS["/alchtrain"]("start")
    FAKE.Drain()
end
eq(FAKE.Rank(), 50, "reached rank 50")
-- At the top rank the station's button is greyed out and its key does nothing.
FAKE.station = CRAFTING_TYPE_ALCHEMY
FAKE.ShowScene("alchemy")
local maxed = FAKE.Button("UI_SHORTCUT_TERTIARY")
check(maxed and not maxed.enabled, "the button is disabled at rank 50")
if maxed then maxed.Press() end
check(not NS.Runner.IsRunning(), "a disabled button starts nothing")
FAKE.HideScene("alchemy")
eq(FAKE.spent, 5, "spent the five useful points along the way")
check(rounds <= 12, "few restocking rounds needed (" .. rounds .. ")")
for _, msg in ipairs(FAKE.printed) do
    check(not msg:find("Error"), "no error while levelling: " .. msg)
end

-- Discoveries were crafted (once each, with the top solvent) and the XP per trait was measured
-- (the fake gives 12% of the solvent's XP; the addon's estimate is 10%).
check((FAKE.discoveries or 0) >= 2, "the plan's pairs taught traits (" .. tostring(FAKE.discoveries) .. ")")
check(NS.settings.discovery.n and NS.settings.discovery.n > 0, "discovery measured")
near(NS.settings.discovery.xp or 0, 180, 0.5, "XP per trait measured (the fake gives 180)")

-- The XP the game predicted was learned for the solvents used.
local measured = 0
for _ in pairs(NS.settings.xp.samples) do measured = measured + 1 end
check(measured >= 5, "XP learned for several solvents (" .. measured .. ")")
check(NS.settings.xp.samples["s:23267"] or NS.settings.xp.samples["s:75362"], "tier 6 solvent used after rank 5")
-- The last batch is cut short by the cap; it must not lower any value.
for key, s in pairs(NS.settings.xp.samples) do
    local id = tonumber(key:match("^s:(%d+)$"))
    eq(NS.xpModel:GetMeasured(key), FAKE.SolventXp(id), "sample " .. key .. " is the full value")
    check(not s.rank or s.rank < 50, "no sample from the batch that reached 50")
end

-- At the cap the runner says so and stops.
FAKE.printed = {}
SLASH_COMMANDS["/alchtrain"]("start")
FAKE.Drain()
local said = false
for _, msg in ipairs(FAKE.printed) do if msg:find("maximum rank") then said = true end end
check(said, "reports the cap")
