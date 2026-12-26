--- tests/unit/ai/engine/settings/entries/test_api_entries_receipt_outcomes.lua

--- ==============================================================================
--- MODULE: API Entries Receipt and Refusal Outcomes
--- DESCRIPTION:
--- What the entries owner keeps and reports around a change it does not make: a
--- source receipt nobody holds any more, a model choice on a file it may not
--- write, and the module name its log lines are filed under.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")

local case, row, unchanged = World.case, World.row, World.unchanged

--- Replaces the logger with one keeping the module name of each line.
--- @param world table
--- @return table lines Filled as the module logs.
local function named_lines(world)
	local lines = {}
	world.replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(module, message, ...)
			lines[#lines + 1] = { level = level, module = module, text = message:format(...) }
		end
	end }))
	return lines
end

helpers.describe("api_entries: a source receipt", function()
	case("is released once its holder drops it", function(world)
		world.store({ row("a") })
		local entries = world.open()
		local weak = setmetatable({ entries.capture_source() }, { __mode = "v" })
		helpers.assert_not_nil(weak[1])
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(weak[1])
	end)
end)

helpers.describe("api_entries: a model choice on a file that may not be written", function()
	case("is refused without attempting a save", function(world)
		world.store({ row("a") }, { active_id = 7 })
		local lines = named_lines(world)
		local entries = world.open()
		helpers.assert_eq(#entries.list(), 1)
		local before = #lines
		local changed = unchanged(world, entries, function() return entries.set_model("a", "model-other") end)
		helpers.assert_eq(changed, false)
		helpers.assert_eq(#lines, before, "a refused save would report the file")
	end)
end)

helpers.describe("api_entries: what the log says", function()
	case("files a removal under the module's name", function(world)
		world.store({ row("a") })
		local lines = named_lines(world)
		local entries = world.open()
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq(lines[#lines],
			{ level = "info", module = "ai.engine.settings.api_entries", text = "API entry 'a' removed." })
	end)
end)
