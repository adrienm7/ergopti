--- tests/unit/metrics/ui/wpm/test_widget_without_preview_module.lua

--- ==============================================================================
--- MODULE: WPM Widget, When What It Asks Has No Answer
--- DESCRIPTION:
--- The widget asks the preview whether it is on screen, and the engine for the
--- speed. Without an answer it must behave as if there were no preview and no
--- speed: a widget that never hides again covers the user's work.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local PREVIEW = "core.ui.ui.tooltip"

local function errors_in(state)
	local out = {}
	for _, line in ipairs(state.logs) do if line.level == "error" then out[#out + 1] = line.message end end
	return out
end

helpers.describe("WPM widget: no word from the preview", function()
	for label, install in pairs({
		["cannot be loaded"] = function()
			package.loaded[PREVIEW] = nil
			package.preload[PREVIEW] = function() error("damaged") end
		end,
		["is no module"] = function() package.loaded[PREVIEW] = true end,
		["does not say"] = function() package.loaded[PREVIEW] = {} end,
	}) do
		helpers.it("shows while typing and hides afterwards when the preview " .. label, function()
			with_widget(function(widget, state)
				local preload = package.preload[PREVIEW]
				install()
				local ok, err = xpcall(function()
					helpers.assert_eq(widget.start(false), true)
					local canvas = state.canvases[1]
					helpers.assert_eq(canvas.shows, 1)
					state.now = 10
					state.timers[1].run()
					helpers.assert_eq(canvas.hidden, true)
					helpers.assert_eq(errors_in(state), {})
				end, debug.traceback)
				package.preload[PREVIEW] = preload
				if not ok then error(err, 0) end
			end)
		end)
	end
end)

helpers.describe("WPM widget: no speed from the engine", function()
	helpers.it("announces nothing when it hides", function()
		with_widget(function(widget, state)
			state.wpm = nil
			helpers.assert_eq(widget.start(false), true)
			state.now = 10
			state.timers[1].run()
			helpers.assert_eq(state.canvases[1].hidden, true)
			helpers.assert_eq(state.spoken, {})
		end)
	end)

	helpers.it("says nothing to VoiceOver while it stays hidden", function()
		with_widget(function(widget, state)
			local asked = 0
			package.loaded["core.ui.adapters.system_accessibility"].announce_event = function() asked = asked + 1 end
			helpers.assert_eq(widget.start(false), true)
			state.now = 10
			state.timers[1].run()
			helpers.assert_eq(asked, 1, "the last speed, once")
			for _ = 1, 3 do state.timers[1].run() end
			helpers.assert_eq(asked, 1)
		end)
	end)
end)
