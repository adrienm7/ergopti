--- tests/unit/ai/engine/settings/entries/test_profiles_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Profiles Log Outcomes
--- DESCRIPTION:
--- The module name the profile owner reports under: a field report is filtered
--- by it, so a line filed under another name is a line nobody finds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.profiles_world")

--- A logger keeping the module name beside each level.
local modules = {}
local logger = setmetatable({}, { __index = function(_, level)
	return function(module) modules[#modules + 1] = { level = level, module = module } end
end })

helpers.describe("profiles: what the log says", function()
	World.case("files a published initialization under its own name", { ["core.logger.engine.shim"] = logger },
		function(world)
			modules = {}
			world.open()
			helpers.assert_eq(modules, { { level = "info", module = World.NAME } })
		end)
end)
