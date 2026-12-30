--- tests/support/metrics/opened_metrics_menu.lua

--- ==============================================================================
--- MODULE: Opened Metrics Menu
--- DESCRIPTION:
--- The Metrics menu as a user finds it: already built, with what the build did
--- forgotten, the activation warning accepted, and its error lines recorded.
--- ==============================================================================

local with_menu = require("tests.support.metrics.metrics_menu_fixture")

local M = {}

--- Records the lines of one log level from now on.
--- @param level string Logger method name.
--- @return table lines Filled as the menu logs.
function M.lines_of(level)
	local logger, seen = require("core.logger.engine.logger"), {}
	logger[level] = function(_, message, ...) seen[#seen + 1] = string.format(message, ...) end
	return seen
end

--- Opens the menu and hands over its world and the errors it logs.
--- @param options table The fixture's options.
--- @param body function Receives the world and the error lines.
function M.opened(options, body)
	with_menu(options, function(world)
		world.calls, world.saves, world.updates = {}, 0, 0
		world.alert_answer = "button.activate"
		body(world, M.lines_of("error"))
	end)
end

return M
