--- tests/unit/metrics/ui/wpm/test_widget_acquisition_and_drop.lua

--- ==============================================================================
--- MODULE: WPM Widget, Refused Capabilities and Dropped Pill
--- DESCRIPTION:
--- What the floating widget answers, logs and draws when the host grants only
--- part of what it asks for, when an older run's callbacks arrive late, and
--- where a resized pill is kept after a drag.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

--- The logged lines of one level.
local function lines(state, level)
	local out = {}
	for _, line in ipairs(state.logs) do
		if line.level == level then out[#out + 1] = line.message end
	end
	return out
end

helpers.describe("WPM widget: a capability the host only half grants", function()
	helpers.it("has no graph before anyone asked for one", function()
		with_widget(function(widget)
			helpers.assert_eq(widget.configuration_snapshot().graph, false)
		end)
	end)

	helpers.it("says when it started", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local said = 0
			for _, message in ipairs(lines(state, "info")) do
				if message:find("started successfully", 1, true) then said = said + 1 end
			end
			helpers.assert_eq(said, 1)
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("reports a pointer watch macOS does not enable", function()
		with_widget(function(widget, state)
			hs.eventtap.new = function()
				return { start = function() end, stop = function() end, isEnabled = function() return false end }
			end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(#lines(state, "error"), 1, "the user's log names the failure")
			helpers.assert_eq(#state.canvases, 0, "nothing is drawn")
			helpers.assert_eq(state.timers[1].active, false, "and nothing keeps polling")
		end)
	end)

	for _, case in ipairs({
		{ name = "a refresh timer that is not running", handle = {}, committed = false },
		{ name = "a refresh timer with no handle", handle = nil, committed = true },
	}) do
		helpers.it("refuses to start over " .. case.name, function()
			with_widget(function(widget, state)
				local Scheduler = require("core.events.timer_scheduler")
				Scheduler.every = function() return case.handle, case.committed end
				helpers.assert_eq(widget.start(false), false)
				helpers.assert_eq(#state.canvases, 0)
				helpers.assert_eq(#state.taps, 0)
				helpers.assert_eq(widget.is_running(), false)
			end)
		end)
	end
end)

helpers.describe("WPM widget: late deliveries", function()
	helpers.it("arms no pointer tracking on a canvas stopped while it was being set up", function()
		with_widget(function(widget, state)
			local armed = 0
			state.on_phase = function(phase)
				if phase ~= "create" then return end
				local canvas = state.canvases[1]
				canvas.canvasMouseEvents = function(self) armed = armed + 1; return self end
				canvas.mouseCallback = function(self)
					state.refuse_canvas_delete = true
					widget.stop()
					return self
				end
			end
			helpers.assert_eq(widget.start(false), false)
			helpers.assert_eq(armed, 0, "a canvas the widget could not delete stays deaf to the pointer")
			helpers.assert_eq(state.canvases[1].shows, 0)
		end)
	end)

	helpers.it("ignores the first run's refresh after repeated menu rebuilds and a new run", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local stale = state.timers[1].run
			for _ = 1, 3 do helpers.assert_true(widget.stop()) end
			helpers.assert_true(widget.start(false))
			local polls = 0
			state.on_phase = function(phase) if phase == "stats" then polls = polls + 1 end end
			stale()
			helpers.assert_eq(polls, 0, "a queued callback of a stopped run draws nothing")
			state.timers[2].run()
			helpers.assert_eq(polls, 1)
			helpers.assert_true(widget.stop())
		end)
	end)
end)

helpers.describe("WPM widget: where a resized pill is dropped", function()
	for _, graph in ipairs({ false, true }) do
		helpers.it("keeps the pill where it was dragged" .. (graph and " with its graph" or ""), function()
			with_widget(function(widget, state)
				local Model = require("metrics.engine.wpm_widget_model")
				local canon = widget._load_shared_const().canon
				local pill_w, pill_h = Model.pill_size(canon)
				local pointer = { x = 500, y = 500 }
				hs.mouse = hs.mouse or {}
				hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
				helpers.assert_true(widget.start(graph))
				local canvas = state.canvases[1]
				local before = canvas.current_frame
				canvas.mouse_callback(canvas, "mouseDown", "_canvas_", 1, 1)
				pointer = { x = 430, y = 460 }
				canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
				local dropped = canvas.current_frame
				helpers.assert_eq(dropped.x, before.x - 70)
				canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
				-- The pill shares the bottom-right corner of whatever is drawn.
				helpers.assert_eq(state.stored[canon.position.storage_x], dropped.x + dropped.w - pill_w * 1.5)
				helpers.assert_eq(state.stored[canon.position.storage_y], dropped.y + dropped.h - pill_h * 1.5)
				helpers.assert_true(widget.stop())
			end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300", ["wpm_widget.scale"] = "1.5" })
		end)
	end
end)
