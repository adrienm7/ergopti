--- tests/unit/metrics/ui/wpm/test_widget_edit_mode.lua

--- ==============================================================================
--- MODULE: Regression — placing the WPM widget by hand (maintainer, 2026-12-19)
--- DESCRIPTION:
--- The widget used to hide at the first pointer move, so the only way to see it
--- was to type, and the menu could only reset its place. The Metrics menu's
--- edit row now keeps it up over a simulated speed, draggable and resizable,
--- with a done button on the widget itself; the reset sub-row restores the
--- default place and size. These cases fail on the former widget, which had no
--- edit state, no size and no done button.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_widget = require("tests.support.metrics.wpm_widget_fixture")

--- The text elements a canvas last drew.
--- @param canvas table Fixture canvas.
--- @return table texts Array of strings.
local function texts(canvas)
	local out = {}
	for _, element in ipairs(canvas.elements or {}) do
		if element.type == "text" then out[#out + 1] = element.text end
	end
	return out
end

local function has(list, wanted)
	for _, value in ipairs(list) do if value == wanted then return true end end
	return false
end

helpers.describe("WPM widget: edit position and size", function()
	helpers.it("stays shown after a pointer move while editing, over a simulated speed", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			helpers.assert_true(widget.start(false))
			local canvas = state.canvases[1]
			state.now = 2
			state.taps[1].run()
			state.timers[1].run()
			helpers.assert_eq(canvas.hidden, true, "outside an edit a pointer move hides the widget")

			helpers.assert_true(widget.set_editing(true))
			helpers.assert_true(widget.is_editing())
			state.now = 3
			state.taps[1].run()
			state.timers[1].run()
			helpers.assert_eq(canvas.hidden, false, "while editing no pointer move hides it")
			local shown = texts(canvas)
			helpers.assert_true(has(shown, tostring(Model.simulated_wpm(canon, 3))),
				"the readout shows the simulated speed, not the real 42")
			helpers.assert_true(not has(shown, "42"), "the real speed is not shown while editing")
			helpers.assert_true(has(shown, "Done"), "the done button is drawn on the widget")

			helpers.assert_true(widget.set_editing(false))
			state.now = 4
			state.taps[1].run()
			state.timers[1].run()
			helpers.assert_eq(canvas.hidden, true, "after the edit the pointer rule applies again")
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("the simulated speed moves and stays inside its swing", function()
		with_widget(function(widget)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			local seen, low, high = {}, math.huge, -math.huge
			for step = 0, 200 do
				local wpm = Model.simulated_wpm(canon, step * 0.2)
				seen[wpm] = true
				low, high = math.min(low, wpm), math.max(high, wpm)
			end
			local distinct = 0
			for _ in pairs(seen) do distinct = distinct + 1 end
			helpers.assert_true(distinct > 10, "the simulated speed drifts instead of standing still")
			helpers.assert_true(low >= canon.edit.simulation_center_wpm - canon.edit.simulation_swing_wpm, "lower bound")
			helpers.assert_true(high <= canon.edit.simulation_center_wpm + canon.edit.simulation_swing_wpm, "upper bound")
		end)
	end)

	helpers.it("the done button drawn on the widget ends the edit", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas = state.canvases[1]
			local frame = canvas.current_frame
			helpers.assert_eq(frame.h, select(2, Model.pill_size(canon)) + canon.edit.bar_height,
				"the edit surface adds the done bar above the pill")
			local layout = Model.edit_layout(canon, { width = Model.pill_size(canon), height = frame.h - canon.edit.bar_height })
			canvas.mouse_callback(canvas, "mouseDown", "_canvas_", layout.button.x + 2, layout.button.y + 2)
			helpers.assert_eq(widget.is_editing(), false, "a press on the done button ends the edit")
			helpers.assert_true(widget.stop())
		end)
	end)

	helpers.it("the corner grip resizes and the new size and place persist", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			local pill_w, pill_h = Model.pill_size(canon)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas = state.canvases[1]
			local before = canvas.current_frame
			local pointer = { x = 500, y = 500 }
			hs.mouse = hs.mouse or {}
			hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
			local layout = Model.edit_layout(canon, { width = pill_w, height = pill_h })
			canvas.mouse_callback(canvas, "mouseDown", "_canvas_", layout.grip.x + 1, layout.grip.y + 1)
			pointer = { x = 500 + pill_w, y = 500 + pill_h }
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
			local after = canvas.current_frame
			helpers.assert_eq(after.w, pill_w * 2, "dragging the grip by one pill doubles the width")
			helpers.assert_eq(after.h - canon.edit.bar_height, pill_h * 2, "and the height")
			helpers.assert_eq(after.x, before.x, "the pill's top-left stays where it was")
			helpers.assert_eq(after.y + canon.edit.bar_height, before.y + canon.edit.bar_height)
			helpers.assert_eq(before.x, 400, "the saved place was used")
			helpers.assert_eq(state.stored[canon.position.storage_scale], 2, "the size is saved")
			helpers.assert_type(state.stored[canon.position.storage_x], "number", "the place is saved")
			helpers.assert_type(state.stored[canon.position.storage_y], "number")

			widget.reset_position()
			helpers.assert_true(state.deleted[canon.position.storage_scale], "reset clears the saved size")
			helpers.assert_true(state.deleted[canon.position.storage_x], "and the saved place")
			helpers.assert_eq(canvas.current_frame.w, pill_w, "reset returns to the default size at once")
			helpers.assert_true(widget.stop())
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300" })
	end)

	helpers.it("a size the settings refuse leaves the saved place as it was", function()
		with_widget(function(widget, state)
			local Model = require("metrics.engine.wpm_widget_model")
			local canon = widget._load_shared_const().canon
			local pill_w, pill_h = Model.pill_size(canon)
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			local canvas = state.canvases[1]
			local pointer = { x = 500, y = 500 }
			hs.mouse = hs.mouse or {}
			hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
			state.refuse_set = function(key) return key == canon.position.storage_scale end
			local layout = Model.edit_layout(canon, { width = pill_w, height = pill_h })
			canvas.mouse_callback(canvas, "mouseDown", "_canvas_", layout.grip.x + 1, layout.grip.y + 1)
			pointer = { x = 500 + pill_w, y = 500 + pill_h }
			canvas.mouse_callback(canvas, "mouseMove", "_canvas_", 0, 0)
			canvas.mouse_callback(canvas, "mouseUp", "_canvas_", 0, 0)
			helpers.assert_eq(state.stored[canon.position.storage_x], "400", "the old place is put back")
			helpers.assert_eq(state.stored[canon.position.storage_y], "300")
			helpers.assert_nil(state.stored[canon.position.storage_scale])
			local errors, placed = 0, false
			for _, line in ipairs(state.logs) do
				if line.level == "error" and line.message:find("could not be saved", 1, true) then errors = errors + 1 end
				if line.message:find("Widget placed", 1, true) then placed = true end
			end
			helpers.assert_eq(errors, 1, "the refusal is reported")
			helpers.assert_true(not placed, "no success is logged for a refused save")
			helpers.assert_true(widget.stop())
		end, { ["wpm_widget.pos_x"] = "400", ["wpm_widget.pos_y"] = "300" })
	end)

	helpers.it("a saved size is read back and an out-of-range one refused", function()
		with_widget(function(widget, state)
			helpers.assert_true(widget.start(false))
			local pill_w = require("metrics.engine.wpm_widget_model").pill_size(widget._load_shared_const().canon)
			helpers.assert_eq(state.canvases[1].current_frame.w, pill_w * 1.5)
			helpers.assert_true(widget.stop())
		end, { ["wpm_widget.scale"] = "1.5" })
		with_widget(function(widget, state)
			local canon = widget._load_shared_const().canon
			helpers.assert_true(widget.start(false))
			local pill_w = require("metrics.engine.wpm_widget_model").pill_size(canon)
			helpers.assert_eq(state.canvases[1].current_frame.w, pill_w * canon.edit.max_scale,
				"a size past the bound is brought inside it")
			helpers.assert_true(widget.stop())
		end, { ["wpm_widget.scale"] = "1000" })
	end)

	helpers.it("stopping the widget ends the edit, and an edit needs a running widget", function()
		with_widget(function(widget)
			helpers.assert_eq(widget.set_editing(true), false, "nothing to place while the widget is off")
			helpers.assert_true(widget.start(false))
			helpers.assert_true(widget.set_editing(true))
			helpers.assert_true(widget.stop())
			helpers.assert_eq(widget.is_editing(), false)
		end)
	end)

	helpers.it("the menu row's tick reads the widget's edit state", function()
		local src = helpers.read_driver_source("local function cmd_reset_wpm_position")
		helpers.assert_true(src:find("wpm_widget_editing", 1, true) ~= nil, "the state getter is declared")
		helpers.assert_true(src:find("toggle_editing = cmd_edit_wpm_widget", 1, true) ~= nil,
			"the widget port's editing toggle is the edit command")
		local wired = false
		for _, wire in ipairs(require("metrics.engine.view.menu_commands").WIRING) do
			if wire.id == "edit_wpm_widget" then
				wired = wire.group == "wpm_widget" and wire.port == "toggle_editing"
			end
		end
		helpers.assert_true(wired, "the edit row has its command")
	end)
end)
