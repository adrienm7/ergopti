--- tests/unit/layouts/adapters/input_source/test_keyboard_layout_report.lua

--- ==============================================================================
--- MODULE: Keyboard Layout — what a field report can tell
--- DESCRIPTION:
--- A user whose keyboard types nothing sends a log. Every resolution opens a
--- line and closes it with a success or an error, and each doubt on the way
--- leaves one of its own. Only the levels are checked, never the wording.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.layouts.adapters.keyboard_layout_scripted_fixture")

--- Runs act(layout, state) and checks the levels it logged, in order.
--- @param label string
--- @param options table Session options.
--- @param expected table Levels.
--- @param act function
local function assert_levels(label, options, expected, act)
	Session.with_session(options, function(layout, state)
		state.levels = {}
		act(layout, state)
		helpers.assert_eq(state.levels, expected, label)
	end)
end

local function answers(...)
	local results = { ... }
	return function() return results[1], results[2], results[3] end
end

local KDE = { "wayland", "KDE" }
local WAYLAND_DUMP = { "dump-keymap-wayland", Session.TEXT }

helpers.describe("keyboard_layout: the levels of a resolution", function()
	helpers.it("closes every resolution with a success or an error", function()
		local function refresh(layout) layout.refresh() end
		for _, case in ipairs({
			{ "resolved", {}, { "start", "success" } },
			{ "resolved by a dump tool", { native = false, answers = { { "xkbcomp", Session.TEXT } } }, { "start", "debug", "success" } },
			{ "nothing compiles", { native = false, env = { XKB_DEFAULT_LAYOUT = "fr" } }, { "start", "debug", "warn", "error" } },
			{ "no active layout", { session = KDE, answers = { WAYLAND_DUMP } }, { "start", "warn", "success" } },
		}) do
			assert_levels(case[1], case[2], case[3], refresh)
		end
		for name, answer in pairs({
			load = answers(false, "bad"), inverse_table = answers(nil, "bad"), inverse_receipt_group = answers(nil, "bad"),
		}) do
			assert_levels(name, { answer = { [name] = answer } }, { "start", "error" }, refresh)
		end
		assert_levels("too few characters", { count = 59 }, { "start", "error" }, refresh)
		assert_levels("a group the keymap lacks", { session = KDE, tools = { gdbus = true },
			answers = { WAYLAND_DUMP, { "getLayout", "(uint32 4,)" } }, answer = { select_group = answers(false, "bad") } },
			{ "start", "error" }, refresh)
		assert_levels("an unreadable override", {}, { "start", "error" }, function(layout) layout.refresh("/absent") end)
	end)

	helpers.it("says when a layout is reused and when a table is published again", function()
		assert_levels("still current", {}, { "start", "success", "debug" }, function(layout)
			layout.refresh()
			layout.refresh_unless_current()
		end)
		assert_levels("already published", {}, { "start", "success", "debug" }, function(layout)
			layout.refresh()
			layout.publish_current_capture()
		end)
		assert_levels("published again", {}, { "start", "success", "success" }, function(layout, state)
			layout.refresh()
			state.live = nil
			layout.publish_current_capture()
		end)
		assert_levels("refused", { answer = { inverse_republish = answers(nil, "refused") } }, { "start", "success", "error" },
			function(layout, state)
				layout.refresh()
				state.live = nil
				layout.publish_current_capture()
			end)
	end)
end)

return true
