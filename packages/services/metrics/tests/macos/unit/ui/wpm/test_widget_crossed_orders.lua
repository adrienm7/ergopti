--- tests/unit/metrics/ui/wpm/test_widget_crossed_orders.lua

--- ==============================================================================
--- MODULE: WPM Widget, An Order Given During Another
--- DESCRIPTION:
--- The menu, a pause and the shortcuts all switch the widget. When one order
--- arrives while another is being carried out, the last one wins: nothing the
--- new run holds is thrown away by the old one, and a widget switched off
--- swallows none of the user's pointer events.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local function errors_in(state)
	local out = {}
	for _, line in ipairs(state.logs) do if line.level == "error" then out[#out + 1] = line.message end end
	return out
end

--- Runs `order` once, from inside the next call of `owner[name]`.
local function during(owner, name, order)
	local real, done = owner[name], false
	owner[name] = function(...)
		if not done then
			done = true
			order()
		end
		return real(...)
	end
end

helpers.describe("WPM widget: switched on while it is switched off", function()
	for _, case in ipairs({
		{ name = "the timer is stopped", hook = function(_, order)
			during(package.loaded["core.events.timer_scheduler"], "cancel", order)
		end },
		{ name = "the pointer watch is stopped", hook = function(state, order) during(state.taps[1], "stop", order) end },
	}) do
		helpers.it("runs, and can still be switched off, when it happens while " .. case.name, function()
			with_widget(function(widget, state)
				helpers.assert_eq(widget.start(false), true)
				local restarted
				case.hook(state, function() restarted = widget.start(false) end)
				helpers.assert_eq(widget.stop(), false, "the stop did not have the last word")
				helpers.assert_eq({ restarted, widget.is_running() }, { true, true })
				helpers.assert_eq({ #state.timers, #state.taps, #state.canvases }, { 2, 2, 2 })
				helpers.assert_eq({ state.timers[2].active, state.taps[2].enabled, state.canvases[2].deleted },
					{ true, true, false })
				helpers.assert_eq(widget.stop(), true)
				helpers.assert_eq({ state.timers[2].active, state.taps[2].enabled, state.canvases[2].deleted },
					{ false, false, true })
				helpers.assert_eq(errors_in(state), {})
			end)
		end)
	end
end)

helpers.describe("WPM widget: switched off while it is switched on", function()
	helpers.it("stays off when it still held the timer of the last run", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			state.refuse_timer_once = true
			helpers.assert_eq(widget.stop(), false)
			local asked = false
			state.on_phase = function(phase)
				if phase ~= "Starting floating WPM widget…" or asked then return end
				asked = true
				widget.stop()
			end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq({ asked, #state.timers, widget.is_running() }, { true, 1, false })
		end)
	end)

	helpers.it("says that it was refused when the order comes while the old timer is given back", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			state.refuse_timer_once = true
			helpers.assert_eq(widget.stop(), false)
			local before = #errors_in(state)
			during(package.loaded["core.events.timer_scheduler"], "cancel", function() widget.stop() end)
			helpers.assert_eq(widget.start(false), false)
			local errors = errors_in(state)
			helpers.assert_eq(#errors, before + 1)
			helpers.assert_eq(errors[#errors], "WPM widget start refused: prior cleanup remains pending.")
		end)
	end)
end)

helpers.describe("WPM widget: switched off twice at once", function()
	local STOPPING, STOPPED = "Stopping floating WPM widget…", "Floating WPM widget stopped."

	for _, case in ipairs({
		{ moment = "delete", said = {} },
		{ moment = STOPPING, said = { STOPPING } },
		{ moment = STOPPED, said = { STOPPING, STOPPED } },
	}) do
		helpers.it("leaves the last word to the second order, given at « " .. case.moment .. " »", function()
			with_widget(function(widget, state)
				helpers.assert_eq(widget.start(false), true)
				local first, asked = #state.logs + 1, false
				state.on_phase = function(phase)
					if phase ~= case.moment or asked then return end
					asked = true
					widget.stop()
				end
				helpers.assert_eq(widget.stop(), false, "the first order was overtaken")
				local said = {}
				for index = first, #state.logs do said[#said + 1] = state.logs[index].message end
				helpers.assert_eq(said, case.said)
				helpers.assert_eq(widget.is_running(), false)
				helpers.assert_eq({ state.timers[1].active, state.taps[1].enabled, state.canvases[1].deleted },
					{ false, false, true })
				helpers.assert_eq(widget.stop(), true)
			end)
		end)
	end
end)

helpers.describe("WPM widget: switched off", function()
	helpers.it("lets every late pointer event through to the user's windows", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			helpers.assert_eq(widget.stop(), true)
			helpers.assert_eq(state.taps[1].run({}), false)
			helpers.assert_eq(widget.start(false), true)
			state.now = 2
			helpers.assert_eq(state.taps[1].run({}), false)
			state.timers[2].run()
			helpers.assert_true(state.canvases[2].hidden ~= true, "a move told to the old run ends no burst of the new one")
		end)
	end)
end)
