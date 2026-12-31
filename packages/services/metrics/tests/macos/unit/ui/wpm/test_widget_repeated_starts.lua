--- tests/unit/metrics/ui/wpm/test_widget_repeated_starts.lua

--- ==============================================================================
--- MODULE: WPM Widget, Started Again And Again
--- DESCRIPTION:
--- Each build of the menu starts the widget again, and a pause resumes it. A
--- repeated start must cost nothing, and a pause that was answered must not be
--- answered a second time after the user switched the widget off.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

helpers.describe("WPM widget: a start while it runs", function()
	helpers.it("draws nothing more in the same mode", function()
		with_widget(function(widget, state)
			for _ = 1, 4 do helpers.assert_eq(widget.start(false), true) end
			helpers.assert_eq({ #state.canvases, state.canvases[1].shows, #state.timers }, { 1, 1, 1 })
		end)
	end)

	for label, again in pairs({
		["a resume"] = function(widget) return widget.resume_after_pause() end,
		["a change of mode"] = function(widget) return widget.start(true) end,
	}) do
		helpers.it("leaves it off once it is switched off after " .. label, function()
			with_widget(function(widget)
				helpers.assert_eq(widget.start(false), true)
				helpers.assert_eq(again(widget), true)
				helpers.assert_eq(widget.stop(), true)
				helpers.assert_eq(widget.is_running(), false, "nothing is left to resume")
			end)
		end)
	end

	helpers.it("answers no when the change of mode cannot be drawn", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			package.loaded["metrics.engine"].get_live_stats = function() error("no figures") end
			helpers.assert_eq(widget.start(true), false)
			helpers.assert_eq(state.canvases[1].shows, 1)
		end)
	end)
end)

helpers.describe("WPM widget: a start after a stop", function()
	helpers.it("takes its place from the Dock as it is now", function()
		with_widget(function(widget, state)
			state.visible_frame = { x = 0, y = 25, w = 1600, h = 895 }
			state.dock_frame = { x = 500, y = 920, w = 600, h = 80 }
			helpers.assert_eq(widget.start(false), true)
			helpers.assert_eq(state.canvases[1].current_frame.h, 80)
			helpers.assert_eq(widget.stop(), true)
			state.dock_frame = { x = 500, y = 940, w = 600, h = 60 }
			helpers.assert_eq(widget.start(false), true)
			helpers.assert_eq(state.canvases[2].current_frame.h, 60)
		end)
	end)

	helpers.it("gives way to a stop asked while the old window is deleted", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			state.refuse_canvas_delete = true
			helpers.assert_eq(widget.stop(), false)
			state.refuse_canvas_delete = false
			local asked = false
			state.on_phase = function(phase)
				if phase ~= "delete" or asked then return end
				asked = true
				widget.stop()
			end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq({ asked, #state.canvases, #state.timers }, { true, 1, 1 })
		end)
	end)
end)

helpers.describe("WPM widget: after a start macOS refused", function()
	for label, refuse in pairs({
		["the timer"] = function()
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local every = scheduler.every
			scheduler.every = function(...) return (every(...)), false end
			return function() scheduler.every = every end
		end,
		["the pointer watch"] = function()
			local gate = package.loaded["keyboard.adapters.event_tap_gate"]
			package.loaded["keyboard.adapters.event_tap_gate"] = { new = function() return nil end }
			return function() package.loaded["keyboard.adapters.event_tap_gate"] = gate end
		end,
		["to enable the pointer watch"] = function()
			local new = hs.eventtap.new
			hs.eventtap.new = function(...)
				local tap = new(...)
				tap.isEnabled = function() return false end
				return tap
			end
			return function() hs.eventtap.new = new end
		end,
	}) do
		helpers.it("keeps no timer of a start refused for " .. label .. ", nor lets it act later", function()
			with_widget(function(widget, state)
				local restore = refuse()
				local ok, started = pcall(widget.start, false)
				restore()
				helpers.assert_eq({ ok, started }, { true, false })
				helpers.assert_eq({ #state.timers, state.timers[1].active }, { 1, false })
				helpers.assert_eq(widget.start(false), true)
				local polls = 0
				state.on_phase = function(phase) if phase == "stats" then polls = polls + 1 end end
				state.timers[1].run()
				helpers.assert_eq(polls, 0)
				state.timers[2].run()
				helpers.assert_eq(polls, 1)
			end)
		end)
	end
end)

helpers.describe("WPM widget: whose pointer it was", function()
	--- Moves the pointer two seconds after the last key; answers whether the widget hid.
	local function hides_after(event, prepare)
		local hidden
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(false), true)
			if prepare then prepare() end
			state.now = 2
			helpers.assert_eq(state.taps[1].run(event), false, "the event always goes on to the user's window")
			state.timers[1].run()
			hidden = state.canvases[1].hidden
		end)
		return hidden
	end

	local function from(pid)
		return { getProperty = function() return pid end }
	end

	for _, case in ipairs({
		{ name = "the user's when another program sent it", event = from(77), hides = true },
		{ name = "its own when this program sent it", event = from(4242), hides = false },
		{ name = "the user's when macOS does not say who sent it", event = from(nil), hides = true },
		{ name = "the user's when macOS gives no event", event = nil, hides = true },
		{ name = "the user's when it cannot be read", event = {}, hides = true },
		{ name = "the user's when macOS has no name for the sender", event = from(4242), hides = true,
			prepare = function() hs.eventtap.event.properties = {} end },
		{ name = "the user's when macOS has no names at all", event = from(4242), hides = true,
			prepare = function() hs.eventtap.event.properties = nil end },
		{ name = "the user's when this program does not know itself", event = from(77), hides = true,
			prepare = function() hs.processInfo = nil end },
	}) do
		helpers.it("is " .. case.name, function()
			helpers.assert_eq(hides_after(case.event, case.prepare), case.hides)
		end)
	end

	helpers.it("ends the burst at the smallest move after a key, even weeks after the computer started", function()
		with_widget(function(widget, state)
			local three_weeks = 21 * 24 * 3600
			state.now, state.last_input = three_weeks, three_weeks
			helpers.assert_eq(widget.start(false), true)
			state.now = three_weeks + 0.001
			state.taps[1].run()
			state.timers[1].run()
			helpers.assert_eq(state.canvases[1].hidden, true)
		end)
	end)
end)
