--- tests/unit/metrics/ui/wpm/test_widget_given_back_once.lua

--- ==============================================================================
--- MODULE: WPM Widget, What It Holds Is Given Back Once
--- DESCRIPTION:
--- The menu switches the widget off and on each time it is built. What a stopped
--- run held must be forgotten: stopping it again would touch the timer or the
--- window of nobody, and fill the log with stops that did not happen.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local function count(state, text)
	local found = 0
	for _, line in ipairs(state.logs) do if line.message == text then found = found + 1 end end
	return found
end

helpers.describe("WPM widget: switched off and on", function()
	helpers.it("stops each timer, pointer watch and window once", function()
		with_widget(function(widget, state)
			local stops, most = {}, 0
			local function note(owner)
				stops[owner] = (stops[owner] or 0) + 1
				most = math.max(most, stops[owner])
			end
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				note(handle)
				return cancel(handle)
			end
			for run = 1, 3 do
				helpers.assert_eq(widget.start(false), true)
				local tap, canvas = state.taps[run], state.canvases[run]
				local stop, delete = tap.stop, canvas.delete
				tap.stop = function(self) note(tap); return stop(self) end
				canvas.delete = function(self) note(canvas); return delete(self) end
				for _ = 1, 3 do helpers.assert_eq(widget.stop(), true) end
				helpers.assert_eq({ stops[state.timers[run]], stops[tap], stops[canvas] }, { 1, 1, 1 })
			end
			helpers.assert_eq(most, 1)
			helpers.assert_eq(count(state, "Starting floating WPM widget…"), 3)
			helpers.assert_eq(count(state, "Stopping floating WPM widget…"), 3)
			helpers.assert_eq(count(state, "Floating WPM widget stopped."), 3)
		end)
	end)
end)
