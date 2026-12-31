--- tests/unit/metrics/ui/wpm/test_widget_orders_while_drawn.lua

--- ==============================================================================
--- MODULE: WPM Widget, Orders That Come While It Is Drawn
--- DESCRIPTION:
--- The widget can be stopped, started or changed from inside one of its own
--- steps. The run that ended must leave nothing behind in the one that goes on.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")
local Probe = require("tests.support.metrics.ui.window_probe")

local PLACE = "WPM widget default place: %s (%s) at %.0f,%.0f, %.0f x %.0f, %s mode%s."

--- Runs an order once, from inside the first line or native step that carries this name.
local function once(state, name, order)
	state.on_phase = function(phase)
		if phase ~= name then return end
		state.on_phase = nil
		order()
	end
end

local function errors_in(state)
	local out = {}
	for _, line in ipairs(state.logs) do if line.level == "error" then out[#out + 1] = line.message end end
	return out
end

--- The points of the curve the last window shows.
local function points(state)
	for _, element in ipairs(state.canvases[#state.canvases].elements) do
		if element.type == "segments" and element.action == "stroke" then return #element.coordinates end
	end
	return 0
end

helpers.describe("WPM widget: an order given while it is drawn", function()
	helpers.it("keeps the size of the new run when the place is being logged", function()
		with_widget(function(widget, state)
			once(state, PLACE, function()
				helpers.assert_eq(widget.stop(), true)
				helpers.assert_eq(widget.start(true), true)
			end)
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(#state.canvases, 1)
			helpers.assert_eq(state.canvases[1].current_frame.w, 216, "the graph keeps its own window size")
		end)
	end)

	helpers.it("records no sample for a run that ended while its unit was read", function()
		with_widget(function(widget, state)
			local asked = false
			package.loaded["metrics.ui.wpm.shared"].unit_label = function()
				if not asked then
					asked = true
					widget.stop()
					widget.start(true)
				end
				return "WPM"
			end
			helpers.assert_eq(widget.start(true), false)
			state.timers[#state.timers].run()
			helpers.assert_eq(points(state), 2, "one sample for each refresh of the new run")
		end)
	end)

	helpers.it("reports no missing screen for a run that ended", function()
		with_widget(function(widget, state)
			hs.screen.mainScreen = function() widget.stop(); return nil end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(errors_in(state), {})
		end)
	end)
end)

helpers.describe("WPM widget: a restore after a pause", function()
	helpers.it("is still owed when both the graph and the first drawing failed", function()
		with_widget(function(widget, state)
			state.canvas_failure = "zero"
			once(state, PLACE, function() helpers.assert_eq(widget.start(true), false) end)
			helpers.assert_eq(widget.resume_after_pause(), false)
			helpers.assert_eq(widget.is_running(), true, "the restore is still owed")
		end)
	end)

	helpers.it("is settled once the graph was drawn", function()
		with_widget(function(widget, state)
			once(state, PLACE, function()
				helpers.assert_eq(widget.start(true), true)
				once(state, "replaceElements", function() error("the drawing is refused") end)
			end)
			helpers.assert_eq(widget.resume_after_pause(), false)
			helpers.assert_eq(widget.is_running(), false, "nothing is owed any more")
		end)
	end)
end)

helpers.describe("WPM widget: a refused start", function()
	helpers.it("leaves the run its own error line had started alone", function()
		with_widget(function(widget, state)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local every, refused = scheduler.every, {}
			scheduler.every = function()
				scheduler.every = every
				-- The real scheduler logs its failure before it answers.
				once(state, "every(): hs.timer.new failed", function()
					helpers.assert_eq(widget.start(false), true)
				end)
				package.loaded["core.logger.engine.logger"].error("scheduler", "every(): hs.timer.new failed")
				return refused, false
			end
			local cancel = scheduler.cancel
			scheduler.cancel = function(handle)
				if handle ~= refused then return cancel(handle) end
				refused.returned = (refused.returned or 0) + 1
				return true
			end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq({ widget.is_running(), refused.returned }, { true, 1 })
			state.now = 4
			state.timers[1].run()
			helpers.assert_eq(state.canvases[1].hidden, true, "the run that goes on still follows the time")
			helpers.assert_eq(widget.stop(), true)
			helpers.assert_eq(state.timers[1].active, false, "its own timer is still the one it stops")
		end)
	end)
end)

helpers.describe("WPM widget: a press macOS does not finish", function()
	helpers.it("never moves the window from the place of an earlier drag", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas, pointer = state.canvases[1], Probe.pointer_at(500, 500)
			local frame = canvas.frame
			local function send(event) return pcall(canvas.mouse_callback, canvas, event, "_canvas_", 5, 5) end
			send("mouseDown")
			pointer.x = 520
			send("mouseMove")
			send("mouseUp")
			canvas.frame = function() error("the window is gone") end
			helpers.assert_eq(send("mouseDown"), false)
			canvas.frame = frame
			local before = Probe.box(canvas)
			pointer.x = 560
			send("mouseMove")
			helpers.assert_eq(Probe.box(canvas), before)
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300" })
	end)
end)
