--- tests/unit/gestures/engine/actions/dispatch/test_dispatch_boundaries.lua

--- ==============================================================================
--- MODULE: From a binding to its action
--- DESCRIPTION:
--- An action runs under the parent of its binding, once the held click is
--- released, and only while that parent admits it. A binding being changed runs
--- nothing, and a question answered too late runs nothing either.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local it, eq = Dispatch.it, helpers.assert_eq

local CLICK, AUX = "gestures.engine.actions_click", "gestures.engine.actions_aux_owner"

local function throws() error("owner exploded") end

--- Makes the pause action run `body`, so a scenario acts from inside an action.
local function from_inside(body)
	package.loaded["shortcuts.engine.script_control"] = { toggle = body }
end

--- The parent an action asked for now, outside any dispatch, would run under.
local function parent_now(world)
	eq(world.actions.trigger_lookup(), true)
	return world.calls.after[#world.calls.after].parent
end

helpers.describe("one action", function()
	it("runs under the parent of its binding, which ends with it", function(world)
		local inside = {}
		from_inside(function() inside[#inside + 1] = parent_now(world) end)
		for _, binding in ipairs({ "tap_3", "keyboard__primary_1", "tap_key__number_row_left" }) do
			eq(world.actions.execute_single("script_pause_toggle", binding), true)
			eq(parent_now(world), "gestures")
		end
		eq(inside, { "gestures", "shortcut_bindings", "shortcut_bindings" })
		eq(world.answers[1].label, "Gesture action 'script_pause_toggle'")
	end)

	it("releases a held click first, unless it is the held click itself", function(world)
		local released = {}
		package.loaded[CLICK].release_held_for_tap = function(name, parent)
			released[#released + 1] = name .. " " .. parent
			return true
		end
		for _, name in ipairs({ "left_click_toggle", "right_click_toggle", "vol_up" }) do
			eq(world.actions.execute_single(name, "keyboard__primary_1"), true)
		end
		eq(released, { "vol_up shortcut_bindings" })
	end)

	for _, case in ipairs({ { "refused", function() return false end, "false" }, { "raised", throws, "owner exploded" } }) do
		it("does not run when the release was " .. case[1], function(world)
			package.loaded[CLICK].release_held_for_tap = case[2]
			eq(world.actions.execute_single("open_config", "keyboard__primary_1"), false)
			eq(#world.calls.open, 0)
			eq(world.logged("error", "'open_config' refused", case[3]), 1)
			eq(world.logged("error"), 1)
			eq(parent_now(world), "gestures")
		end)
	end

	it("does not run when the release paused its parent", function(world)
		package.loaded[CLICK].release_held_for_tap = function(_, parent)
			package.loaded[AUX].pause(parent)
			return true
		end
		eq(world.actions.execute_single("open_config", "keyboard__primary_1"), false)
		eq(#world.answers, 0)
		eq(parent_now(world), "gestures")
	end)

	it("is not known when no driver code runs it", function(world)
		local released = 0
		package.loaded[CLICK].release_held_for_tap = function() released = released + 1; return true end
		eq(world.actions.execute_single("no_such_action", "tap_3"), false)
		eq(released, 0)
	end)

	it("runs without a catalogue entry", function(world)
		package.loaded["_generated.action_catalogue"].actions.open_config = nil
		eq(world.actions.execute_single("open_config", "tap_3"), true)
		eq(#world.calls.open, 1)
	end)

	it("reports a boundary that failed, and runs nothing twice", function(world)
		package.loaded["core.logger.engine.logger"].callback = throws
		eq(world.actions.execute_single("open_config", "keyboard__primary_1"), false)
		eq(world.logged("error", "dispatch boundary failed", "owner exploded"), 1)
		eq(world.actions.execute_axis("volume", true), false)
		eq(world.logged("error", "axis dispatch boundary failed", "owner exploded"), 1)
		eq(parent_now(world), "gestures")
	end)

	it("is not done when it paused its own parent, unless a script chord asked", function(world)
		from_inside(function() world.actions.force_cleanup("gestures") end)
		eq(world.actions.execute_single("script_pause_toggle", "tap_3"), false)
		eq(#world.answers, 1)
		eq(world.actions.execute_single("script_pause_toggle", "tap_3"), false)
		eq(#world.answers, 1, "a paused parent starts nothing")
		eq(world.actions.execute_single("script_pause_toggle", "script__script_altgr_enter"), true)
		eq(#world.answers, 2)
	end)
end)

helpers.describe("a binding being changed", function()
	local function reserve(world)
		local log = {}
		package.loaded[CLICK].capture_binding = function(parent, binding, previous)
			log[#log + 1] = table.concat({ parent, binding, previous }, " ")
			return { captured = previous }
		end
		package.loaded[CLICK].retire_binding = function(click)
			log[#log + 1] = "retire " .. click.captured
			return world.retires ~= false
		end
		return world.actions.begin_click_binding_change("tap_3", "left_click"), log
	end

	it("runs nothing until the change is published", function(world)
		local receipt, log = reserve(world)
		eq(log, { "gestures tap_3 left_click" })
		eq(world.actions.begin_click_binding_change("tap_3", "left_click"), nil, "one change at a time")
		eq(world.actions.execute_single("open_config", "tap_3"), false)
		eq(world.actions.execute_single("open_config", "tap_4"), true)
		eq(world.actions.execute_single("open_config"), true)
		for _, foreign in ipairs({ false, "tap_3", { binding = "tap_3" }, { binding = "tap_4" } }) do
			eq(world.actions.finish_click_binding_change(foreign or nil, true), false)
		end
		eq(world.actions.execute_single("open_config", "tap_3"), false, "another receipt opens nothing")
		eq(world.actions.finish_click_binding_change(receipt, true), true)
		eq(log[2], "retire left_click")
		eq(world.actions.execute_single("open_config", "tap_3"), true)
		eq(world.actions.finish_click_binding_change(receipt, true), false, "a receipt serves once")
	end)

	it("keeps its click when the change was not published", function(world)
		local receipt, log = reserve(world)
		eq(world.actions.finish_click_binding_change(receipt, false), true)
		eq(#log, 1)
		eq(world.actions.execute_single("open_config", "tap_3"), true)
	end)

	it("opens again even when its click could not be retired", function(world)
		local receipt = reserve(world)
		world.retires = false
		eq(world.actions.finish_click_binding_change(receipt, true), false)
		eq(world.actions.execute_single("open_config", "tap_3"), true)
	end)

	it("has nothing to retire when no click was held", function(world)
		reserve(world)
		package.loaded[CLICK].capture_binding = function() end
		local receipt = world.actions.begin_click_binding_change("tap_4", "none")
		eq(world.actions.finish_click_binding_change(receipt, true), true)
		eq(world.actions.begin_click_binding_change(nil, "none"), nil)
		eq(world.actions.begin_click_binding_change(4, "none"), nil)
	end)
end)

helpers.describe("an action that asks first", function()
	--- Records the question; the scenario answers it when it wants.
	local function questions(world, answer)
		world.done = {}
		package.loaded["gestures.engine.action_confirm"] = { ask = function(label, on_confirmed)
			world.question, world.confirm = label, on_confirmed
			return answer
		end }
		package.loaded["gestures.engine.system_actions"] = { empty_trash = function(parent, acted_from)
			world.done[#world.done + 1] = { parent, acted_from }
			return true
		end }
	end

	it("runs from the answer, for the application it was asked from", function(world)
		questions(world, false)
		eq(world.actions.execute_single("empty_trash", "keyboard__primary_1"), true,
			"it owns the gesture even when the question is not shown")
		eq(world.question, world.actions.get_label("empty_trash"))
		eq(#world.done, 0)
		world.confirm("editor")
		eq(world.done, { { "shortcut_bindings", "editor" } })
	end)

	for _, case in ipairs({
		{ "while its parent is paused", function(world) package.loaded[AUX].pause("gestures") end },
		{ "after its parent was closed", function(world) world.actions.force_cleanup("gestures") end },
		{ "after its parent was closed and opened", function(world)
			eq(world.actions.resume_after_cleanup("gestures"), true)
		end },
	}) do
		it("runs nothing when answered " .. case[1], function(world)
			questions(world, true)
			eq(world.actions.execute_single("empty_trash", "tap_3"), true)
			case[2](world)
			world.confirm("editor")
			eq(#world.done, 0)
			eq(world.logged("info", "'empty_trash' was confirmed after its scope was paused"), 1)
		end)
	end

	for _, case in ipairs({ { "cannot be loaded" }, { "is not a table", "broken owner" }, { "is a number", 42 },
		{ "cannot ask", {} } }) do
		it("does not run when the confirmation " .. case[1], function(world)
			questions(world, true)
			local name = "gestures.engine.action_confirm"
			package.loaded[name] = case[2]
			package.preload[name] = function() error("missing confirmation") end
			local ran = world.actions.execute_single("empty_trash", "tap_3")
			package.preload[name] = nil
			eq(ran, false)
			eq(#world.done, 0)
			eq(world.logged("error", "'empty_trash' needs a confirmation",
				case[2] == nil and "missing confirmation" or tostring(case[2])), 1)
		end)
	end
end)

helpers.describe("one axis", function()
	it("steps each way, under the gestures, and gives the parent back", function(world)
		local after
		from_inside(function()
			eq(world.actions.execute_axis("lines", true), true)
			eq(world.actions.execute_axis("lines", false), true)
			after = parent_now(world)
		end)
		eq(world.actions.execute_single("script_pause_toggle", "keyboard__primary_1"), true)
		eq(after, "shortcut_bindings")
		eq({ world.calls.after[1].label, world.calls.after[1].parent }, { "line down", "gestures" })
		eq({ world.calls.after[2].label, world.calls.after[2].parent }, { "line up", "gestures" })
		eq(world.answers[1].label, "Gesture axis action 'lines'")
	end)

	it("is done unless it refused, raised or paused the gestures", function(world)
		eq(world.actions.execute_axis("unknown", true), false)
		eq(world.actions.execute_axis("words", true), true, "a step that answers nothing is done")
		world.calls.controls.prepare_mode = "false"
		eq(world.actions.execute_axis("lines", true), false)
		world.calls.controls.prepare_mode = nil
		package.loaded[AUX].after = throws
		eq(world.actions.execute_axis("lines", true), false)
		world.calls.controls.pause_on_key = true
		eq(world.actions.execute_axis("words", true), false)
		local steps = #world.calls.keys
		world.calls.controls.pause_on_key = nil
		eq(world.actions.execute_axis("words", true), false, "paused gestures step nowhere")
		eq(#world.calls.keys, steps)
	end)
end)
