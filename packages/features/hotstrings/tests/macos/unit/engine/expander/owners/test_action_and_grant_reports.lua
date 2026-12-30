--- tests/unit/hotstrings/engine/expander/owners/test_action_and_grant_reports.lua

--- ==============================================================================
--- MODULE: Actions And The Access Grant, What They Report
--- DESCRIPTION:
--- A refused hotstring action says which and why, on the driver's own timer
--- and registry when the caller gives none.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "core.events.timer_scheduler", "gestures.engine.actions",
	"shortcuts.engine.workflows", "hotstrings.engine.matcher.action_entry", "hotstrings.engine.action_runner",
	"hotstrings.engine.access_grant", "hotstrings.engine.expander.utils", "layouts.engine.registry.emulation" }

local function with_ports(callback)
	local lines = {}
	helpers.with_fresh_modules(MODULES, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, format, ...) lines[#lines + 1] = { level, tag, format:format(...) } end
		end })
		package.loaded["core.events.timer_scheduler"] = { after = function(_, fn) fn() end }
		package.loaded["gestures.engine.actions"] = {}
		package.loaded["shortcuts.engine.workflows"] = {}
		callback(lines)
	end)
end

helpers.describe("hotstring actions and the access grant: reports", function()
	helpers.it("names a refused action and its reason", function()
		with_ports(function(lines)
			local answer = "no window"
			package.loaded["hotstrings.engine.matcher.action_entry"] = {
				dispatch = function() return false, answer end,
			}
			local Runner = require("hotstrings.engine.action_runner")
			Runner.run({ action = "lock" })
			answer = nil
			Runner.run({ action = "lock" })
			local tag = "hotstrings.engine.action_runner"
			helpers.assert_eq(lines, {
				{ "warn", tag, "Hotstring action 'lock' refused: no window." },
				{ "warn", tag, "Hotstring action 'lock' refused: refused." },
			})
		end)
	end)

	helpers.it("warns when ignored windows stay unwatched after the grant", function()
		with_ports(function(lines)
			package.loaded["hotstrings.engine.expander.utils"] = {
				prewarm_ignored_win_watchers = function() return false end,
			}
			package.loaded["layouts.engine.registry.emulation"] = { reset = function() end }
			require("hotstrings.engine.access_grant").resume({ processing_paused = true }, nil,
				function() end, function() error("a paused context was invalidated") end)
			helpers.assert_eq(lines, { { "warn", "keymap.access_grant",
				"Ignored-window tracking stays fail-closed after the Accessibility grant." } })
		end)
	end)
end)
