-- Entry point: settings, slash command, keybind, events.

local NS = AlchemyTrainer
TrainerCore_Target = nil -- the core has bound its copy; nothing else may use the pointer

local ADDON_DEFAULTS = {
    usePotions = true,
    usePoisons = true,
    discover = true,     -- plan trait discoveries that save more gold than they cost
    discovery = {},      -- measured XP per trait discovered: { ratio, n }
}
local ADDON_SPECS = {
    usePotions = { type = "boolean", help = "plan with potion solvents (waters)" },
    usePoisons = { type = "boolean", help = "plan with poison solvents (oils)" },
    discover = { type = "boolean", help = "plan trait discoveries that save more than they cost" },
}

NS.extraCommands = {}

local function onLoaded(_, name)
    if name ~= NS.name then return end
    EVENT_MANAGER:UnregisterForEvent(NS.name, EVENT_ADD_ON_LOADED)
    NS.SettingsCore.Init(NS.savedVariables, ADDON_DEFAULTS, ADDON_SPECS)
    NS.Commands.Init()
    NS.Runner.Init()
    NS.Game.Init()
end

ZO_CreateStringId("SI_BINDING_NAME_ALCHEMYTRAINER_TOGGLE", "Start / stop levelling")

-- Keybind entry point (bindings.xml).
function AlchemyTrainer_Toggle()
    NS.Runner.Toggle()
end

EVENT_MANAGER:RegisterForEvent(NS.name, EVENT_ADD_ON_LOADED, onLoaded)
