--- tests/unit/metrics/ui/test_widget_editing.lua

--- ==============================================================================
--- MODULE: Placing The Speed Widget By Hand (Linux)
--- DESCRIPTION:
--- The edit of the floating widget: what it shows, what a press on it does, how
--- its grip resizes it, and what a restore of its state draws.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Readout = require("tests.support.metrics.readout_world")
local I18n = require("core.i18n.engine.i18n")

local typing = Readout.typing

local function editing(spec, body)
	spec.settings = spec.settings or {}
	spec.settings.widget_visible, spec.settings.widget_graph = true, spec.graph == true
	spec.keep_stopped = true
	Readout.widget(spec, function(W, widget, lines)
		assert(widget.restore())
		assert(widget.set_editing(true))
		W.frame = widget.tick(nil, 100)
		body(W, widget, lines)
	end)
end

H.describe("placing the speed widget", function()
	H.it("needs a running widget (widget-edit-stopped)", function()
		Readout.widget({ keep_stopped = true }, function(_, widget, lines)
			H.assert_eq(widget.set_editing(true), false)
			H.assert_eq(widget.is_editing(), false)
			H.assert_contains(World.said(lines, "error"), "not running")
			H.assert_eq(widget.set_editing(false), true)
		end)
	end)

	H.it("says when it starts and ends, once (widget-edit-log)", function()
		Readout.widget({}, function(_, widget, lines)
			H.assert_eq(widget.set_editing("yes"), true)
			H.assert_eq(widget.is_editing(), false, "only true edits")
			H.assert_eq(widget.set_editing(true), true)
			H.assert_eq(widget.set_editing(true), true)
			H.assert_eq(widget.set_editing(false), true)
			local _, starts = World.said(lines, "info"):gsub("edit started", "")
			local _, ends = World.said(lines, "info"):gsub("edit ended", "")
			H.assert_eq({ starts, ends }, { 1, 1 })
		end)
	end)

	H.it("shows a simulated speed under a bar holding the done button (widget-edit-frame)", function()
		editing({}, function(W, widget)
			local canon = require("metrics.engine.wpm.constants").load()
			local Model = require("metrics.engine.wpm_widget_model")
			H.assert_eq(W.frame.number, tostring(Model.simulated_wpm(canon, 100)))
			H.assert_eq(W.frame.edit.label, I18n.get("menu.metrics.wpm_widget_edit_done"))
			H.assert_eq(widget.edit_done_label(), W.frame.edit.label)
			H.assert_eq(W.frame.edit.style.outline_color, canon.colors.text_active)
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 915 - W.frame.edit.frame_x, 727 - 22 })
			W.moved(100, 200)
			H.assert_eq(W.stored, { ["wpm_widget.pos_x"] = 100 + W.frame.edit.frame_x, ["wpm_widget.pos_y"] = 222 })
		end)
	end)

	H.it("a press ends, resizes or moves (widget-edit-press)", function()
		editing({}, function(W, widget)
			local edit = W.frame.edit
			H.assert_eq(W.press(edit.width / 2, edit.frame_y + 5), "move")
			H.assert_eq(widget.is_editing(), true)
			H.assert_eq(W.press(edit.grip.x + 1, edit.grip.y + 1), "resize")
			H.assert_eq(widget.is_editing(), true)
			H.assert_eq(W.press(edit.button.x + 1, edit.button.y + 1), "done")
			H.assert_eq(widget.is_editing(), false)
			H.assert_eq(W.press(edit.button.x + 1, edit.button.y + 1), "move", "not editing")
		end)
		Readout.widget({}, function(_, widget)
			widget.set_editing(true)
			H.assert_eq(widget._on_edit_press(1, 1), "move", "nothing drawn yet")
		end)
		Readout.widget({}, function(W, widget)
			widget.tick(typing(40, 100), 100)
			widget.set_editing(true)
			H.assert_eq(widget._on_edit_press(1, 1), "move", "drawn before the edit")
			H.assert_eq(#W.drawn, 1)
		end)
	end)
end)

H.describe("placing the speed widget, continued", function()
	H.it("the grip grows the pill from its top-left and the release saves it (widget-resize)", function()
		editing({}, function(W, widget)
			local edit = W.frame.edit
			W.press(edit.grip.x + 1, edit.grip.y + 1)
			W.resize(80, 0, false)
			H.assert_eq(W.stored, {}, "nothing saved before the release")
			local frame = widget.tick(nil, 100)
			H.assert_eq(frame.width, 160)
			H.assert_eq({ W.drawn[2].x + frame.edit.frame_x, W.drawn[2].y + frame.edit.frame_y }, { 840, 664 },
				"clamped onto the screen")
			W.resize(40, 0, true)
			H.assert_eq(W.stored["wpm_widget.scale"], 1.5)
			W.resize(400, 400, true)
			H.assert_eq(W.stored["wpm_widget.scale"], 1.5, "the drag is over")
		end)
		editing({ place = { ["wpm_widget.pos_x"] = 100, ["wpm_widget.pos_y"] = 200 } }, function(W, widget)
			W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
			W.resize(0, 68, false)
			local frame = widget.tick(nil, 100)
			H.assert_eq({ frame.width, W.drawn[2].x + frame.edit.frame_x, W.drawn[2].y + frame.edit.frame_y },
				{ 160, 100, 200 })
			W.resize(0, 0, false)
			frame = widget.tick(nil, 101)
			H.assert_eq({ frame.width, W.drawn[3].x + frame.edit.frame_x, W.drawn[3].y + frame.edit.frame_y },
				{ 80, 100, 200 })
		end)
	end)

	H.it("the grip resizes the graph from the same top-left (widget-resize-graph)", function()
		editing({ graph = true, place = { ["wpm_widget.pos_x"] = 500, ["wpm_widget.pos_y"] = 400 } },
			function(W, widget)
				local left, top = W.drawn[1].x + W.frame.edit.frame_x, W.drawn[1].y + W.frame.edit.frame_y
				W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
				W.resize(40, 0, false)
				local frame = widget.tick(nil, 100)
				H.assert_eq(frame.width, 216 * 1.5)
				H.assert_eq({ W.drawn[2].x + frame.edit.frame_x, W.drawn[2].y + frame.edit.frame_y }, { left, top })
				W.resize(0, 0, true)
				H.assert_eq(W.stored["wpm_widget.scale"], 1)
			end)
	end)

	H.it("a size that cannot be saved is said (widget-resize-refused)", function()
		editing({}, function(W, _, lines)
			W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
			W.refuse_store = function() return false end
			W.resize(80, 0, true)
			H.assert_contains(World.said(lines, "error"), "new size could not be saved")
		end)
	end)

	H.it("a drag without a press or with no travel number does nothing (widget-resize-none)", function()
		editing({}, function(W, widget)
			W.resize(80, 80, true)
			H.assert_eq(W.stored, {})
			W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
			W.resize(0 / 0, 0 / 0, true)
			H.assert_eq(W.stored, {})
			H.assert_nil(widget.configuration_snapshot().scale)
		end)
	end)
end)

H.describe("restoring the speed widget", function()
	H.it("refuses a state that cannot be applied (widget-apply-shape)", function()
		editing({}, function(W, widget)
			local good = widget.configuration_snapshot()
			local bad = { "running", "shown", "graph", "use_source_colors", "history" }
			for _, key in ipairs(bad) do
				local state = widget.configuration_snapshot()
				state[key] = "x"
				H.assert_eq(widget.apply_configuration(state), false, key)
			end
			H.assert_eq(widget.apply_configuration("state"), false)
			for _, change in ipairs({ { "running", false }, { "last_frame", false }, { "anchor", false } }) do
				local state = widget.configuration_snapshot()
				state[change[1]] = change[2]
				H.assert_eq(widget.apply_configuration(state), false, change[1])
			end
			H.assert_eq(widget.configuration_snapshot(), good)
			H.assert_eq(#W.drawn, 1)
		end)
	end)

	H.it("draws the frame it was given where it was, and keeps a copy (widget-apply-draw)", function()
		editing({ graph = true }, function(W, widget)
			local state = widget.configuration_snapshot()
			state.anchor = { x = 300, y = 200 }
			H.assert_eq(widget.apply_configuration(state), true)
			H.assert_eq({ W.drawn[2].x, W.drawn[2].y }, { 300 + 80 - 216, 200 + 68 - 72 })
			state.history[99] = true
			H.assert_nil(widget.configuration_snapshot().history[99])
			for _, refusal in ipairs({ function() return false end, function() return 1 end,
				function() error("gtk") end }) do
				W.draw = refusal
				H.assert_eq(widget.apply_configuration(widget.configuration_snapshot()), false)
			end
		end)
		editing({}, function(W, widget)
			local state = widget.configuration_snapshot()
			local Constants = require("metrics.engine.wpm.constants")
			local load = Constants.load
			Constants.load = function() return nil end
			local ok = widget.apply_configuration(state)
			Constants.load = load
			H.assert_eq(ok, false)
			H.assert_eq(#W.drawn, 1)
		end)
	end)
end)

H.describe("placing a resized speed widget", function()
	local function small(graph)
		return { graph = graph, place = { ["wpm_widget.pos_x"] = 300, ["wpm_widget.pos_y"] = 200,
			["wpm_widget.scale"] = 0.5 } }
	end

	H.it("a small pill keeps its place under a bar wider than itself (widget-small-edit)", function()
		editing(small(), function(W)
			local edit = W.frame.edit
			H.assert_true(edit.frame_x > 0, "the bar is wider than the pill")
			H.assert_eq({ W.drawn[1].x, W.drawn[1].y }, { 300 - edit.frame_x, 200 - edit.frame_y })
			W.moved(100, 150)
			H.assert_eq({ W.stored["wpm_widget.pos_x"], W.stored["wpm_widget.pos_y"] },
				{ 100 + edit.frame_x, 150 + edit.frame_y })
		end)
	end)

	H.it("resizing a sized graph starts from the size it has (widget-resize-sized)", function()
		local spec = small(true)
		spec.place["wpm_widget.scale"] = 2
		editing(spec, function(W, widget)
			local left, top = W.drawn[1].x + W.frame.edit.frame_x, W.drawn[1].y + W.frame.edit.frame_y
			W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
			W.resize(-40, -34, false)
			local frame = widget.tick(nil, 100)
			H.assert_eq(frame.width, 216 * 1.5)
			H.assert_eq({ W.drawn[2].x + frame.edit.frame_x, W.drawn[2].y + frame.edit.frame_y }, { left, top })
		end)
	end)

	H.it("a press that moves starts no resize (widget-move-press)", function()
		editing({}, function(W)
			H.assert_eq(W.press(1, W.frame.edit.frame_y + 1), "move")
			W.resize(80, 80, true)
			H.assert_eq(W.stored, {})
		end)
	end)

	H.it("the grip of a widget whose place was reset waits for the next draw (widget-resize-reset)", function()
		editing({}, function(W, widget)
			widget.reset_position()
			W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
			W.resize(80, 0, true)
			H.assert_eq(W.stored, {})
		end)
	end)
end)

H.describe("restarting and restoring the speed widget", function()
	H.it("a restarted widget draws at once and forgets the old frame (widget-restart)", function()
		editing({}, function(W, widget)
			widget.stop()
			widget.start()
			W.moved(5, 6)
			H.assert_nil(W.stored["wpm_widget.pos_x"], "nothing is on screen to have moved")
			H.assert_true(widget.tick(typing(40, 100.01), 100.01) ~= nil)
		end)
	end)

	H.it("a restored frame settles a window that would not hide (widget-apply-settles)", function()
		editing({}, function(W, widget)
			local shown = widget.configuration_snapshot()
			widget.set_editing(false)
			W.hide = function() return false end
			widget.tick(nil, 200)
			H.assert_nil(widget.configuration_snapshot())
			H.assert_eq(widget.apply_configuration(shown), true)
			H.assert_true(widget.configuration_snapshot() ~= nil)
			H.assert_eq(widget.apply_configuration(3), false)
		end)
	end)

	H.it("a shown widget whose window cannot hide refuses to be hidden (widget-apply-hide)", function()
		editing({ without = { "hide" } }, function(_, widget)
			local state = widget.configuration_snapshot()
			state.shown = false
			H.assert_eq(widget.apply_configuration(state), false)
		end)
	end)
end)

H.describe("resizing a speed widget with no size of its own", function()
	H.it("starts from size one once dropped after a reset (widget-resize-dropped)", function()
		editing({}, function(W, widget)
			widget.reset_position()
			W.moved(300, 200)
			H.assert_eq(W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1), "resize")
			W.resize(40, 0, true)
			H.assert_eq(W.stored["wpm_widget.scale"], 1.5, "half the pill's width was added")
		end)
	end)

	H.it("a restored graph that does not say its size is at size one (widget-resize-unsized)", function()
		local saved = {}
		for index, sized in ipairs({ true, false }) do
			editing({ graph = true, place = { ["wpm_widget.pos_x"] = 500, ["wpm_widget.pos_y"] = 400 } },
				function(W, widget)
					local state = widget.configuration_snapshot()
					H.assert_eq(state.last_frame.scale, 1)
					if not sized then state.last_frame.scale = nil end
					H.assert_eq(widget.apply_configuration(state), true)
					W.press(W.frame.edit.grip.x + 1, W.frame.edit.grip.y + 1)
					W.resize(40, 0, true)
					saved[index] = W.stored
				end)
		end
		H.assert_eq(saved[1]["wpm_widget.scale"], 1.5)
		H.assert_eq(saved[2], saved[1])
	end)
end)
