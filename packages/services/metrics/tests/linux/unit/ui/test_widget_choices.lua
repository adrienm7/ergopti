--- tests/unit/metrics/ui/test_widget_choices.lua

--- ==============================================================================
--- MODULE: Floating Speed Widget Choices (Linux)
--- DESCRIPTION:
--- What turning the widget on or off, its color and graph rows and a restart
--- keep, what a refused save leaves, and what the log says.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")

local widget_of, PATHS = Readout.widget, Readout.PATHS

H.describe("speed widget on and off", function()
	H.it("starting saves it as visible and listens to the window (widget-start)", function()
		widget_of({ keep_stopped = true }, function(W, widget, lines)
			H.assert_eq(widget.is_running(), false)
			H.assert_eq(widget.start(), true)
			H.assert_eq(widget.is_running(), true)
			H.assert_eq(W.settings[PATHS.widget_visible], true)
			H.assert_eq({ type(W.moved), type(W.press), type(W.resize) }, { "function", "function", "function" })
			H.assert_true(W.press == widget._on_edit_press and W.resize == widget._on_resize)
			H.assert_contains(World.said(lines, "info"), "started (graph)")
			W.settings[PATHS.widget_visible] = false
			H.assert_eq(widget.start(), true)
			H.assert_eq(W.settings[PATHS.widget_visible], false, "a running widget writes nothing")
		end)
		widget_of({ settings = { widget_graph = false }, keep_stopped = true }, function(_, widget, lines)
			widget.restore()
			widget.start()
			H.assert_contains(World.said(lines, "info"), "started (compact)")
		end)
	end)

	H.it("a window without listeners still starts (widget-start-bare)", function()
		widget_of({ without = { "on_moved", "on_edit_press", "on_resize" } }, function(_, widget)
			H.assert_eq(widget.is_running(), true)
		end)
	end)

	H.it("a refused save or held settings keep it off (widget-start-refused)", function()
		widget_of({ keep_stopped = true }, function(W, widget, lines)
			W.refuse_save = true
			H.assert_eq(widget.start(), false)
			H.assert_eq(widget.is_running(), false)
			H.assert_contains(World.said(lines, "error"), "could not be persisted")
			W.refuse_save, W.held = false, true
			H.assert_eq(widget.start(), false)
			H.assert_eq(widget.restore(), false)
			H.assert_eq(widget.is_running(), false)
		end)
	end)

	H.it("an unreadable design file keeps it off (widget-canon)", function()
		widget_of({ keep_stopped = true, doubles = { ["metrics.engine.wpm.constants"] = {
			load = function() return nil end } } }, function(W, widget, lines)
			H.assert_eq(widget.start(), false)
			H.assert_contains(World.said(lines, "error"), "canon could not be read")
			H.assert_eq(W.settings[PATHS.widget_visible], false)
			H.assert_eq(widget.restore(), false)
			H.assert_eq(widget.reset_position(), false)
		end)
	end)

	H.it("stopping hides it, ends an edit and saves it as hidden (widget-stop)", function()
		widget_of({}, function(W, widget, lines)
			widget.set_editing(true)
			H.assert_true(widget.tick(Readout.typing(40, 100), 100) ~= nil)
			H.assert_eq(widget.stop(), true)
			H.assert_eq(W.hides, 1)
			H.assert_eq(widget.is_running(), false)
			H.assert_eq(widget.is_editing(), false)
			H.assert_eq(W.settings[PATHS.widget_visible], false)
			H.assert_eq(widget.configuration_snapshot().shown, false)
			H.assert_contains(World.said(lines, "info"), "WPM widget stopped")
			H.assert_eq(widget.stop(), true, "stopping twice is fine")
			H.assert_eq(W.hides, 1)
		end)
	end)
end)

H.describe("speed widget on and off, continued", function()
	H.it("a refused stop puts the widget back (widget-stop-refused)", function()
		widget_of({}, function(W, widget, lines)
			widget.tick(Readout.typing(40, 100), 100)
			W.refuse_save = true
			local draws = #W.drawn
			H.assert_eq(widget.stop(), false)
			H.assert_eq(widget.is_running(), true)
			H.assert_eq(#W.drawn, draws + 1, "drawn again")
			H.assert_contains(World.said(lines, "error"), "stop was refused")
			W.refuse_save = false
			H.assert_eq(widget.stop(), true)
		end)
	end)

	H.it("a stop that cannot be undone yet blocks every change until it can (widget-debt)", function()
		widget_of({}, function(W, widget)
			widget.tick(Readout.typing(40, 100), 100)
			W.hide = function() return false end
			W.draw = function() return false end
			H.assert_eq(widget.stop(), false)
			H.assert_eq(widget.is_running(), true)
			H.assert_eq(widget.configuration_snapshot(), nil)
			H.assert_eq(widget.start(), false)
			H.assert_eq(widget.restore(), false)
			H.assert_eq(widget.stop(), false)
			H.assert_eq(widget.set_use_source_colors(false), false)
			H.assert_eq(widget.set_graph(false), false)
			H.assert_eq(widget.reset_position(), false)
			H.assert_eq(widget.set_editing(true), false)
			H.assert_nil(widget.tick(Readout.typing(40, 200), 200))
			local moved = #W.drawn
			W.moved(10, 10)
			H.assert_nil(W.stored["wpm_widget.pos_x"], "a drop is not saved meanwhile")
			H.assert_eq(widget.retry_configuration_restore(), false)
			H.assert_eq(#W.drawn, moved + 1)
			W.hide, W.draw = nil, nil
			H.assert_eq(widget.retry_configuration_restore(), true)
			H.assert_eq(widget.retry_configuration_restore(), true, "nothing left to restore")
			H.assert_eq(widget.set_graph(false), true)
		end)
	end)
end)

H.describe("speed widget options", function()
	H.it("color and graph choices are saved and used (widget-options)", function()
		widget_of({}, function(W, widget)
			H.assert_eq({ widget.uses_source_colors(), widget.uses_graph() }, { true, true })
			for _, value in ipairs({ false, true }) do
				H.assert_eq(widget.set_use_source_colors(value), true)
				H.assert_eq(widget.set_graph(value), true)
				H.assert_eq({ widget.uses_source_colors(), widget.uses_graph() }, { value, value })
				H.assert_eq({ W.settings[PATHS.widget_colors], W.settings[PATHS.widget_graph] }, { value, value })
			end
			H.assert_eq(widget.set_graph(nil), true)
			H.assert_eq(W.settings[PATHS.widget_graph], false)
			H.assert_eq(widget.set_use_source_colors(nil), true)
			H.assert_eq(W.settings[PATHS.widget_colors], false)
		end)
	end)

	H.it("a refused save changes nothing and says which (widget-options-refused)", function()
		widget_of({}, function(W, widget, lines)
			W.refuse_save = true
			H.assert_eq(widget.set_use_source_colors(false), false)
			H.assert_contains(World.said(lines, "error"), "state could not be persisted")
			H.assert_eq(widget.set_graph(false), false)
			H.assert_contains(World.said(lines, "error"), "graph state could not be persisted")
			H.assert_eq({ widget.uses_source_colors(), widget.uses_graph() }, { true, true })
			W.refuse_save, W.held = false, true
			H.assert_eq(widget.set_use_source_colors(false), false)
			H.assert_eq(widget.set_graph(false), false)
			H.assert_eq(widget.reset_position(), false)
			H.assert_eq(widget.set_editing(true), false)
			H.assert_eq(widget.stop(), false)
			H.assert_nil(widget.tick(Readout.typing(40, 100), 100))
		end)
	end)

	H.it("an option redraws on the next tick without waiting (widget-redraw)", function()
		widget_of({}, function(W, widget)
			for index, change in ipairs({ function() widget.set_graph(false) end,
				function() widget.set_use_source_colors(false) end, function() widget.reset_position() end,
				function() widget.set_editing(true) end, function() widget.set_editing(false) end }) do
				widget.tick(Readout.typing(40, 100), 100)
				local before = #W.drawn
				change()
				widget.tick(Readout.typing(40, 100), 100)
				H.assert_eq(#W.drawn, before + 1, "change " .. index)
			end
		end)
	end)

	H.it("a restart takes every saved choice back (widget-restore)", function()
		widget_of({ keep_stopped = true, settings = { widget_visible = true, widget_colors = false,
			widget_graph = false }, place = { ["wpm_widget.pos_x"] = "30", ["wpm_widget.pos_y"] = 40,
			["wpm_widget.scale"] = 2 } }, function(W, widget, lines)
			H.assert_eq(widget.restore(), true)
			H.assert_eq({ widget.uses_source_colors(), widget.uses_graph() }, { false, false })
			local frame = widget.tick(Readout.typing(40, 100), 100)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 30, 40 })
			H.assert_eq(frame.width, 160)
			H.assert_contains(World.said(lines, "info"), "Restored: visible=true, source colours=false, graph=false")
		end)
		widget_of({ keep_stopped = true, settings = { widget_visible = false } }, function(_, widget)
			H.assert_eq(widget.restore(), false)
			H.assert_eq(widget.is_running(), false)
		end)
	end)
end)

H.describe("speed widget options, continued", function()
	for _, case in ipairs({ { "x", "nan", 40 }, { "y", 30, "inf" }, { "both", nil, nil }, { "one", "-inf", 1 } }) do
		H.it("a saved place that is no number is the default place: " .. case[1] .. " (widget-bad-place)", function()
			widget_of({ keep_stopped = true, settings = { widget_visible = true },
				place = { ["wpm_widget.pos_x"] = case[2], ["wpm_widget.pos_y"] = case[3] } }, function(W, widget)
				widget.restore()
				widget.tick(Readout.typing(40, 100), 100)
				H.assert_nil(widget.configuration_snapshot().scale)
				H.assert_eq({ W.drawn[1].x + W.drawn[1].frame.width, W.drawn[1].y + W.drawn[1].frame.height },
					{ 995, 795 })
			end)
		end)
	end

	H.it("Reset forgets the saved place and size (widget-reset)", function()
		widget_of({ keep_stopped = true, settings = { widget_visible = true, widget_graph = false },
			place = { ["wpm_widget.pos_x"] = 30, ["wpm_widget.pos_y"] = 40, ["wpm_widget.scale"] = 2, other = 1 } },
			function(W, widget, lines)
				widget.restore()
				widget.tick(Readout.typing(40, 100), 100)
				H.assert_eq(widget.reset_position(), true)
				H.assert_eq(W.stored, { other = 1 })
				local state = widget.configuration_snapshot()
				H.assert_nil(state.anchor)
				H.assert_nil(state.scale)
				H.assert_nil(state.default_scale)
				widget.tick(Readout.typing(40, 101), 101)
				H.assert_eq({ W.drawn[2].x, W.drawn[2].y }, { 915, 727 })
				H.assert_contains(World.said(lines, "info"), "reset to the default")
			end)
	end)

	H.it("a place that cannot be cleared is said and kept (widget-reset-refused)", function()
		for _, refusal in ipairs({ function() return false end, function() return "soon" end,
			function() error("disk") end }) do
			widget_of({}, function(W, widget, lines)
				widget.tick(Readout.typing(40, 100), 100)
				W.refuse_store = refusal
				H.assert_eq(widget.reset_position(), false)
				H.assert_true(widget.configuration_snapshot().anchor ~= nil)
				H.assert_contains(World.said(lines, "error"), "could not be cleared")
			end)
		end
		for _, storage in ipairs({ {}, 5 }) do
			widget_of({ doubles = { ["core.fs.adapters.storage"] = storage } }, function(_, widget)
				H.assert_eq(widget.reset_position(), false)
			end)
		end
	end)

	H.it("the menu reads the shipped answers, on a copy (widget-defaults)", function()
		widget_of({}, function(_, widget)
			H.assert_eq(widget._defaults(), { visible = false, source_colors = true, graph = true })
			widget._defaults().graph = false
			H.assert_eq(widget._defaults().graph, true)
		end)
	end)

	H.it("a reset for tests forgets everything (widget-module-reset)", function()
		widget_of({ keep_stopped = true, settings = { widget_visible = true, widget_colors = false,
			widget_graph = false }, place = { ["wpm_widget.pos_x"] = 3, ["wpm_widget.pos_y"] = 4,
			["wpm_widget.scale"] = 2 } }, function(W, widget)
			widget.restore()
			widget.set_editing(true)
			widget.observe_pointer("press", nil, 50)
			widget.tick(Readout.typing(40, 100), 100)
			W.press(W.drawn[1].frame.edit.grip.x, W.drawn[1].frame.edit.grip.y)
			widget._reset()
			local state = widget.configuration_snapshot()
			H.assert_eq(state, { running = false, use_source_colors = true, graph = true, editing = false,
				history = {}, last_mouse_s = 0, shown = false })
		end)
	end)
end)
