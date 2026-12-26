--- tests/unit/metrics/ui/wpm/test_widget_showing_and_place.lua

--- ==============================================================================
--- MODULE: WPM Widget, When It Shows And Where It Is Kept
--- DESCRIPTION:
--- Covers the showing and hiding rules, what VoiceOver hears, what a drag
--- stores and which saved places the widget accepts.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

local X, Y, SCALE = "wpm_widget.pos_x", "wpm_widget.pos_y", "wpm_widget.scale"
local SAVED = { [X] = "400", [Y] = "300" }

local function pointer_at(x, y)
	local pointer = { x = x, y = y }
	hs.mouse = hs.mouse or {}
	hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
	return pointer
end

local function fire(canvas, event, x, y)
	canvas.mouse_callback(canvas, event, "_canvas_", x or 5, y or 30)
end

local function drag(canvas, dx, dy)
	local pointer = pointer_at(500, 500)
	fire(canvas, "mouseDown")
	pointer.x, pointer.y = 500 + dx, 500 + dy
	fire(canvas, "mouseMove")
	fire(canvas, "mouseUp")
end

local function box(canvas)
	local f = canvas.current_frame
	return { x = f.x, y = f.y, w = f.w, h = f.h }
end

local function tick(state)
	state.timers[#state.timers].run()
end

local function logged(state, level, part)
	local count = 0
	for _, line in ipairs(state.logs) do
		if line.level == level and line.message:find(part, 1, true) then count = count + 1 end
	end
	return count
end

helpers.describe("WPM widget: when it shows", function()
	helpers.it("hides after the idle delay, after a burst end, and stays up for a preview", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			state.now = 3.9
			tick(state)
			helpers.assert_eq(canvas.hidden, false)
			state.now = 4
			tick(state)
			helpers.assert_eq(canvas.hidden, true, "three seconds without a key")
			state.preview = true
			tick(state)
			helpers.assert_eq(canvas.hidden, false, "a preview keeps the widget up")
			state.preview = false
			package.loaded["metrics.engine"].get_live_stats = function()
				return { wpm = 42, last_input_time = 4, last_break_time = 4 }
			end
			tick(state)
			helpers.assert_eq(canvas.hidden, true, "the burst ended")
		end)
	end)

	helpers.it("is hidden by another process's pointer event, never by its own", function()
		with_widget(function(widget, state)
			local types
			local new = hs.eventtap.new
			hs.eventtap.new = function(wanted, run) types = wanted; return new(wanted, run) end
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(types, { 1, 5, 6, 7, 2, 3, 8, 4 }, "every move, drag, click and scroll")
			local canvas = state.canvases[1]
			local pid = 4242
			local event = { getProperty = function(_, key) assert(key == "pid"); return pid end }
			state.now = 2
			helpers.assert_eq(state.taps[1].run(event), false, "the event is never consumed")
			tick(state)
			helpers.assert_eq(canvas.hidden, false, "the driver's own move is no user input")
			pid = 77
			helpers.assert_eq(state.taps[1].run(event), false)
			tick(state)
			helpers.assert_eq(canvas.hidden, true)
		end)
	end)

	helpers.it("tells VoiceOver the last shown speed once, when the widget hides", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			state.wpm = 1
			tick(state)
			helpers.assert_eq(state.spoken, {})
			state.now = 10
			tick(state)
			tick(state)
			helpers.assert_eq(state.spoken, { "1 WPM" })
			state.wpm, state.last_input = 0.5, 10
			tick(state)
			state.now = 20
			tick(state)
			helpers.assert_eq(state.spoken, { "1 WPM" }, "no whole word per minute: nothing to say")
		end)
	end)

	helpers.it("says nothing for a speed a stop interrupted", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.stop())
			state.now = 10
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(state.spoken, {})
		end)
	end)
end)

helpers.describe("WPM widget: drag, screens and default place", function()
	helpers.it("keeps a dragged widget up and lets the drag own its place", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			local pointer = pointer_at(500, 500)
			fire(canvas, "mouseDown")
			pointer.x, pointer.y = 510, 530
			fire(canvas, "mouseMove")
			helpers.assert_eq(box(canvas), { x = 410, y = 330, w = 80, h = 68 })
			state.now = 10
			tick(state)
			helpers.assert_eq(canvas.hidden, false)
			helpers.assert_eq(box(canvas), { x = 410, y = 330, w = 80, h = 68 })
		end, SAVED)
	end)

	helpers.it("survives a missing screen and draws once one returns", function()
		with_widget(function(widget, state)
			local main = hs.screen.mainScreen
			hs.screen.mainScreen = function() return nil end
			helpers.assert_eq(widget.start(false), true)
			helpers.assert_eq(#state.canvases, 0)
			helpers.assert_eq(logged(state, "error", "returned nil"), 1)
			hs.screen.mainScreen = main
			tick(state)
			helpers.assert_eq(#state.canvases, 1)
		end)
	end)

	helpers.it("logs the default place once per run", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			tick(state)
			helpers.assert_eq(logged(state, "info", "default place"), 1)
			helpers.assert_true(widget.stop())
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(logged(state, "info", "default place"), 2)
		end)
	end)
end)

helpers.describe("WPM widget: what is stored", function()
	helpers.it("stores the pill's top-left of a dragged pill, never a size it was not given", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			drag(state.canvases[1], 10, 30)
			helpers.assert_eq(state.stored, { [X] = 410, [Y] = 330 })
		end, SAVED)
	end)

	helpers.it("stores the pill's place when the graph is dragged", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(true))
			drag(state.canvases[1], 10, 30)
			helpers.assert_eq(state.stored, { [X] = 410, [Y] = 330 })
		end, SAVED)
	end)

	helpers.it("stores nothing for a release without a press, or a move without a drag", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			pointer_at(900, 900)
			fire(canvas, "mouseMove")
			fire(canvas, "mouseUp")
			helpers.assert_eq(state.stored, {})
			helpers.assert_eq(canvas.current_frame.x, 400)
			fire(canvas, "mouseDown")
			helpers.assert_true(widget.set_editing(true))
			fire(canvas, "mouseUp")
			helpers.assert_eq(state.stored, {}, "an edit that starts drops the drag")
		end, SAVED)
	end)
end)

helpers.describe("WPM widget: refused and unreadable places", function()
	helpers.it("puts the first coordinate back when the second is refused", function()
		with_widget(function(widget, state)
			state.refuse_set = function(key) return key == Y end
			helpers.assert_true(widget.start(false))
			drag(state.canvases[1], 10, 30)
			helpers.assert_eq(state.stored, { [X] = "400" })
			helpers.assert_eq(logged(state, "error", "could not be saved"), 1)
		end, SAVED)
	end)

	helpers.it("removes a first coordinate that had no earlier value", function()
		with_widget(function(widget, state)
			state.refuse_set = function(key) return key == Y end
			helpers.assert_true(widget.start(false))
			drag(state.canvases[1], -10, -30)
			helpers.assert_true(state.deleted[X])
		end)
	end)

	helpers.it("stores no place a release reads as not finite", function()
		for _, frame in ipairs({ { x = 0 / 0, y = 1 }, { x = 1, y = math.huge } }) do
			with_widget(function(widget, state)
				helpers.assert_true(widget.start(false))
				local canvas = state.canvases[1]
				pointer_at(500, 500)
				fire(canvas, "mouseDown")
				canvas.current_frame = frame
				fire(canvas, "mouseUp")
				helpers.assert_eq(state.stored, {})
			end, SAVED)
		end
	end)

	helpers.it("writes nothing when the old value cannot be read", function()
		with_widget(function(widget, state)
			package.loaded["core.fs.adapters.storage"].read_exact = function() return false end
			helpers.assert_true(widget.start(false))
			drag(state.canvases[1], 10, 30)
			helpers.assert_eq(state.stored, {})
			helpers.assert_eq(logged(state, "error", "could not be saved"), 1)
		end, SAVED)
	end)

	helpers.it("forgets place and size on reset and takes the default at the next refresh", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			widget.reset_position()
			helpers.assert_eq(state.deleted, { [X] = true, [Y] = true, [SCALE] = true })
			helpers.assert_eq(canvas.shows, 1, "outside an edit nothing is redrawn at once")
			tick(state)
			helpers.assert_eq(box(canvas), { x = 1515, y = 927, w = 80, h = 68 })
		end, { [X] = "400", [Y] = "300", [SCALE] = "2" })
	end)

	helpers.it("ignores half a place or a place that is no number", function()
		for _, position in ipairs({ { [X] = "400" }, { [Y] = "300" }, { [X] = math.huge, [Y] = "300" },
			{ [X] = "400", [Y] = -math.huge }, { [X] = "left", [Y] = "300" } }) do
			with_widget(function(widget, state)
				helpers.assert_true(widget.start(false))
				local frame = state.canvases[1].current_frame
				helpers.assert_eq({ frame.x, frame.y }, { 1515, 927 })
			end, position)
		end
	end)

	helpers.it("keeps a place saved on a second display that is still there", function()
		with_widget(function(widget, state)
			state.screens = { { x = 1600, y = 0, w = 1000, h = 800 } }
			helpers.assert_true(widget.start(false))
			local frame = state.canvases[1].current_frame
			helpers.assert_eq({ frame.x, frame.y }, { 2000, 100 })
		end, { [X] = "2000", [Y] = "100" })
	end)
end)

helpers.describe("WPM widget: what its lifecycle answers", function()
	helpers.it("switches between pill and graph at once on a single timer", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.start(), true)
			helpers.assert_eq(widget.configuration_snapshot(), { running = true, colors = true, graph = false })
			helpers.assert_eq(widget.start(true), true)
			helpers.assert_eq(state.canvases[1].current_frame.w, 216)
			helpers.assert_eq(widget.start(true), true)
			helpers.assert_eq(#state.timers, 1)
			helpers.assert_eq(widget.configuration_snapshot().graph, true)
			helpers.assert_eq(widget.resume_after_pause(), true)
			helpers.assert_eq(widget.configuration_snapshot().graph, true, "the graph survives a resume")
		end)
	end)

	helpers.it("applies a captured configuration, running or not", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.apply_configuration({ running = true, colors = false, graph = true }), true)
			helpers.assert_eq(widget.configuration_snapshot(), { running = true, colors = false, graph = true })
			helpers.assert_eq(widget.apply_configuration({ running = false, colors = true, graph = false }), true)
			helpers.assert_eq(widget.configuration_snapshot(), { running = false, colors = true, graph = false })
			helpers.assert_eq(state.timers[1].active, false)
			for _, bad in ipairs({ { colors = true, graph = true }, { running = true, graph = true },
				{ running = true, colors = true } }) do
				helpers.assert_eq(pcall(widget.apply_configuration, bad), false)
			end
		end)
	end)

	helpers.it("forgets an owed pause restore once switched off", function()
		with_widget(function(widget, state)
			local every = package.loaded["core.events.timer_scheduler"].every
			package.loaded["core.events.timer_scheduler"].every = function() return nil, false end
			helpers.assert_eq(widget.resume_after_pause(), false)
			helpers.assert_eq(widget.is_running(), true, "the restore is still owed")
			package.loaded["core.events.timer_scheduler"].every = every
			helpers.assert_eq(widget.apply_configuration({ running = false, colors = true, graph = false }), true)
			helpers.assert_eq(widget.is_running(), false)
		end)
	end)

	helpers.it("drops the owed restore once a start commits", function()
		with_widget(function(widget)
			helpers.assert_eq(widget.resume_after_pause(), true)
			helpers.assert_eq(widget.stop(), true)
			helpers.assert_eq(widget.is_running(), false)
		end)
	end)

	helpers.it("answers edit requests truthfully", function()
		with_widget(function(widget, state)
			helpers.assert_eq(widget.set_editing(false), true)
			helpers.assert_true(widget.start(false))
			helpers.assert_eq(widget.set_editing("yes"), true)
			helpers.assert_eq(widget.is_editing(), false, "only true starts an edit")
			helpers.assert_eq(widget.set_editing(true), true)
			helpers.assert_eq(widget.set_editing(true), true)
			helpers.assert_eq(logged(state, "info", "edit started"), 1)
		end)
	end)
end)
