--- tests/unit/menu/ui/metrics/test_delayed_start_notice.lua

--- ==============================================================================
--- MODULE: Metrics Switched On But Not Started Yet
--- DESCRIPTION:
--- The first start waits for the identifier of the machine. Metrics is ticked
--- meanwhile and counts nothing, so the log has to say why: without that line a
--- user who reports missing figures sends a log in which Metrics looks started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("tests.support.metrics.opened_metrics_menu")

helpers.describe("Metrics switch: the log of a start that waits", function()
	for _, case in ipairs({
		{ name = "says the start waits for the machine's identifier", ready = false, lines = 1 },
		{ name = "says nothing when the start does not wait", ready = true, lines = 0 },
	}) do
		helpers.it(case.name, function()
			Menu.opened({ state = { keystats_enabled = false } }, function(world)
				world.engine.prepare_start = function() return case.ready end
				local said, tags = Menu.lines_of("info"), {}
				local logger = require("core.logger.engine.logger")
				local info = logger.info
				logger.info = function(tag, ...)
					tags[#tags + 1] = tag
					return info(tag, ...)
				end
				helpers.assert_eq(world.commands.metrics_toggle(), true)
				local waiting = 0
				for _, line in ipairs(said) do
					if line:find("hardware UUID", 1, true) then waiting = waiting + 1 end
				end
				helpers.assert_eq(waiting, case.lines, table.concat(said, " | "))
				for _, tag in ipairs(tags) do helpers.assert_eq(tag, "menu_metrics", "the line names who waits") end
			end)
		end)
	end
end)
