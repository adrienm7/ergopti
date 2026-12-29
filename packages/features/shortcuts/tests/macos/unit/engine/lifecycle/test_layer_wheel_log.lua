--- tests/unit/shortcuts/engine/lifecycle/test_layer_wheel_log.lua

--- ==============================================================================
--- MODULE: Navigation Layer Wheel Log
--- DESCRIPTION:
--- The log is where a user's report shows whether the scroll wheel was taken:
--- each start, stop, acquisition and release leaves its line.
--- ==============================================================================

local helpers = require("tests.helpers")

local VOLUME_UP = { code = "WheelUp", strokes = { { system = "SOUND_UP" } } }

--- Runs a scenario over a fresh wheel owner whose log lines are recorded.
--- @param scenario function Receives (wheel, ctx, said).
local function with_wheel(scenario)
	local ctx = { layer = { wheel = { vertical = { [1] = VOLUME_UP }, horizontal = {} } } }
	helpers.with_stub_scope({
		"shortcuts.engine.layer_wheel",
		"shortcuts.engine.actions.system",
		"keyboard.engine.layers.nav_layer",
		"core.logger.engine.logger",
	}, function()
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "start", "success" }) do
			logger[level] = function(_, message, ...)
				lines[#lines + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["keyboard.engine.layers.nav_layer"] = { load = function() return ctx.layer end }
		package.loaded["shortcuts.engine.actions.system"] = {
			bind_layer_wheel = function() return { delete = function() return true end } end,
		}
		package.loaded["shortcuts.engine.layer_wheel"] = nil
		local function said(...)
			helpers.assert_eq(table.concat(lines, "\n"), table.concat({ ... }, "\n"))
			lines = {}
		end
		scenario(require("shortcuts.engine.layer_wheel"), ctx, said)
	end)
end

local STARTING = "start: Starting the navigation layer's wheel…"

helpers.describe("navigation layer wheel: what the log records", function()
	helpers.it("records a start that takes the wheel, its repeat and the stop", function()
		with_wheel(function(wheel, _, said)
			wheel.start()
			said(STARTING, "debug: The navigation layer's wheel took the scroll wheel.",
				"success: The navigation layer's wheel started (bound).")
			wheel.start()
			said("debug: M.start() already active — ignoring duplicate start.")
			wheel.stop()
			said("start: Stopping the navigation layer's wheel…",
				"debug: The navigation layer's wheel released the scroll wheel.",
				"success: The navigation layer's wheel stopped.")
		end)
	end)

	helpers.it("records a start over a layer that binds no direction", function()
		with_wheel(function(wheel, ctx, said)
			ctx.layer = { wheel = { vertical = {}, horizontal = {} } }
			wheel.start()
			said(STARTING, "success: The navigation layer's wheel started (unbound).")
		end)
	end)

	helpers.it("records a start held back by the script pause", function()
		with_wheel(function(wheel, _, said)
			wheel.pause()
			wheel.start()
			said(STARTING, "success: The navigation layer's wheel started behind the script pause.")
		end)
	end)
end)
