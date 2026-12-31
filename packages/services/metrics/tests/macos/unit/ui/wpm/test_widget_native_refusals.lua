--- tests/unit/metrics/ui/wpm/test_widget_native_refusals.lua

--- ==============================================================================
--- MODULE: WPM Widget, What macOS Refuses
--- DESCRIPTION:
--- The widget holds a refresh timer, a watch on the pointer and a drawing. When
--- macOS refuses to give one or to take it back, the log has to name which one
--- and why, and a second start must not run over what is still held: two
--- watches would each wake on every move of the pointer.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

--- Collects the error lines as the log file would hold them.
local function errors_of()
	local lines = {}
	package.loaded["core.logger.engine.logger"].error = function(_, template, ...)
		lines[#lines + 1] = select("#", ...) > 0 and string.format(template, ...) or template
	end
	return lines
end

local function scheduler() return package.loaded["core.events.timer_scheduler"] end

local function broken() error("the run loop is gone") end

--- One line holding every given text.
local function assert_line(line, texts)
	for _, text in ipairs(texts) do helpers.assert_contains(line or "", text) end
end

helpers.describe("WPM widget: a stop macOS refuses", function()
	for _, case in ipairs({
		{ name = "the timer answers no", cancel = function() return false end, said = "retained: false." },
		{ name = "the timer answers nothing", cancel = function() return nil end, said = "retained: nil." },
		{ name = "stopping the timer raises", cancel = broken, said = "the run loop is gone" },
	}) do
		helpers.it("is named when " .. case.name, function()
			with_widget(function(widget, state)
				helpers.assert_true(widget.start(false))
				local errors, cancel = errors_of(), scheduler().cancel
				scheduler().cancel = case.cancel
				helpers.assert_eq(widget.stop(), false)
				helpers.assert_eq(#errors, 2)
				assert_line(errors[1], { "WPM widget timer cleanup failed; exact handle ", case.said })
				helpers.assert_eq(errors[2], "WPM widget stop incomplete: runtime cleanup remains pending.")
				helpers.assert_eq(state.taps[1].enabled, false, "the pointer is no longer watched")
				helpers.assert_eq(widget.start(false), false, "nothing starts over a timer still held")
				helpers.assert_eq(errors[4], "WPM widget start refused: prior cleanup remains pending.")
				helpers.assert_eq(#state.timers, 1)
				scheduler().cancel = cancel
				helpers.assert_eq(widget.stop(), true)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "stays enabled", change = function(tap) tap.isEnabled = function() return true end end,
			said = "retained: true." },
		{ name = "does not say", change = function(tap) tap.isEnabled = function() return nil end end,
			said = "retained: nil." },
		{ name = "cannot be stopped", change = function(tap) tap.stop = nil end,
			said = "mouse eventtap has no stop method" },
		{ name = "cannot be asked", change = function(tap) tap.isEnabled = nil end,
			said = "mouse eventtap has no state probe" },
	}) do
		helpers.it("is named when the pointer watch " .. case.name, function()
			with_widget(function(widget, state)
				helpers.assert_true(widget.start(false))
				local errors = errors_of()
				case.change(state.taps[1])
				helpers.assert_eq(widget.stop(), false)
				assert_line(errors[1], { "WPM widget mouse eventtap cleanup failed; exact handle ", case.said })
				helpers.assert_eq(state.timers[1].active, false, "the timer is stopped all the same")
			end)
		end)
	end

	helpers.it("is named when the drawing cannot be deleted, and is tried again", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local errors = errors_of()
			state.refuse_canvas_delete = true
			helpers.assert_eq(widget.stop(), false)
			helpers.assert_eq(errors, { "WPM widget canvas cleanup failed; exact canvas retained." })
			helpers.assert_eq(widget.start(false), false, "no second drawing over the first")
			helpers.assert_eq(#state.canvases, 1)
			state.refuse_canvas_delete = false
			helpers.assert_eq(widget.stop(), true)
			helpers.assert_eq(state.canvases[1].deleted, true)
		end)
	end)
end)

helpers.describe("WPM widget: a start macOS refuses", function()
	for _, case in ipairs({
		{ name = "raises", every = broken, said = "the run loop is gone" },
		{ name = "is not running", every = function() return { active = true }, false end, said = "failed: false." },
		{ name = "was never given", every = function() return nil, true end, said = "failed: true." },
	}) do
		helpers.it("names a timer that " .. case.name, function()
			with_widget(function(widget, state)
				local errors = errors_of()
				scheduler().every = case.every
				helpers.assert_eq(widget.start(false), false)
				helpers.assert_eq(#errors, 1)
				assert_line(errors[1], { "WPM widget timer acquisition failed: ", case.said })
				helpers.assert_eq(#state.taps, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "raises", new = broken, said = "the run loop is gone" },
		{ name = "answers no", new = function() return false end, said = "failed: false." },
		{ name = "answers nothing", new = function() return nil end, said = "failed: nil." },
	}) do
		helpers.it("names a pointer watch whose building " .. case.name, function()
			with_widget(function(widget, state)
				local errors = errors_of()
				package.loaded["keyboard.adapters.event_tap_gate"] = { new = case.new }
				local ok, started = pcall(widget.start, false)
				package.loaded["keyboard.adapters.event_tap_gate"] = nil
				helpers.assert_eq({ ok, started }, { true, false })
				helpers.assert_eq(#errors, 1)
				assert_line(errors[1], { "WPM widget mouse eventtap construction failed: ", case.said })
				helpers.assert_eq(state.timers[1].active, false)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "cannot be started", tap = { stop = function() end, isEnabled = function() return false end },
			said = "mouse eventtap has no start method" },
		{ name = "cannot be asked", tap = { start = function() end, stop = function() end },
			said = "mouse eventtap has no state probe" },
		{ name = "stays off", tap = { start = function() end, stop = function() end,
			isEnabled = function() return false end }, said = "failed: false." },
	}) do
		helpers.it("names a pointer watch that " .. case.name, function()
			with_widget(function(widget, state)
				local errors = errors_of()
				hs.eventtap.new = function() return case.tap end
				helpers.assert_eq(widget.start(false), false)
				assert_line(errors[#errors], { "WPM widget mouse eventtap start failed: ", case.said })
				helpers.assert_eq(state.timers[1].active, false)
				helpers.assert_eq(#state.canvases, 0)
			end)
		end)
	end
end)

helpers.describe("WPM widget: a drawing macOS refuses", function()
	helpers.it("names a drawing that could not be made, and stops everything", function()
		with_widget(function(widget, state)
			local errors = errors_of()
			state.canvas_failure = "zero"
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(errors, { "update_widget_body(): failed to allocate the widget canvas." })
			helpers.assert_eq({ state.timers[1].active, state.taps[1].enabled }, { false, false })
		end)
	end)

	helpers.it("ends in silence when it is stopped while macOS refuses the drawing", function()
		for _, answer in ipairs({ { 0 }, { nil } }) do
			with_widget(function(widget)
				local errors = errors_of()
				package.loaded["core.ui.adapters.graphics_renderer"].createWindow = function()
					widget.stop()
					return answer[1]
				end
				helpers.assert_eq(widget.start(false), false)
				helpers.assert_eq(errors, {})
				helpers.assert_eq(widget.is_running(), false)
			end)
		end
	end)

	helpers.it("names a refresh that crashed", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local errors = errors_of()
			package.loaded["metrics.engine"].get_live_stats = function() error("no figures") end
			state.timers[1].run()
			helpers.assert_eq(#errors, 1)
			assert_line(errors[1], { "Crash during widget update: ", "no figures" })
		end)
	end)
end)
