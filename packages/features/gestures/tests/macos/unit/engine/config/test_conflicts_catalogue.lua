--- tests/unit/gestures/engine/config/test_conflicts_catalogue.lua

--- ==============================================================================
--- MODULE: System Gesture Conflict Catalogue
--- DESCRIPTION:
--- Each macOS gesture group names its description, hint, settings pane and every
--- slot it takes, and the warning text a user reads is built from them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_conflicts_fixture")

local URL = "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"

local GROUPS = {
	{ key = "tap_2_conflict", desc = "tap_2", hint = "tap_2", slots = { "tap_2" } },
	{ key = "swipe_2_conflict", desc = "swipe_2", hint = "swipe_2_scroll", slots = {
		"swipe_2_left", "swipe_2_right", "swipe_2_up", "swipe_2_down", "swipe_2_left_up",
		"swipe_2_right_up", "swipe_2_left_down", "swipe_2_right_down" } },
	{ key = "tap_3_conflict", desc = "tap_3", hint = "tap_3", slots = { "tap_3" } },
	{ key = "swipe_3_horiz_conflict", desc = "swipe_3_horiz", hint = "swipe_3_horiz",
		slots = { "swipe_3_horiz", "swipe_3_left", "swipe_3_right" } },
	{ key = "swipe_3_vert_conflict", desc = "swipe_3_vert", hint = "swipe_3_vert", slots = {
		"swipe_3_up", "swipe_3_down", "swipe_3_left_up", "swipe_3_right_up",
		"swipe_3_left_down", "swipe_3_right_down" } },
	{ key = "swipe_4_horiz_conflict", desc = "swipe_4_horiz", hint = "swipe_4_horiz", slots = {
		"swipe_4_horiz", "swipe_5_horiz", "swipe_4_left", "swipe_4_right", "swipe_5_left", "swipe_5_right" } },
	{ key = "swipe_4_up_conflict", desc = "swipe_4_vert", hint = "swipe_4_vert", slots = {
		"swipe_4_up", "swipe_5_up", "swipe_4_left_up", "swipe_4_right_up",
		"swipe_5_left_up", "swipe_5_right_up" } },
	{ key = "swipe_4_down_conflict", desc = "swipe_4_vert", hint = "swipe_4_vert", slots = {
		"swipe_4_down", "swipe_5_down", "swipe_4_left_down", "swipe_4_right_down",
		"swipe_5_left_down", "swipe_5_right_down" } },
}

local function description(group) return "<gestures.conflict_desc_" .. group.desc .. ">" end

local function message(group)
	local rule = string.rep("─", 26)
	return rule .. "\n<gestures.conflict_dialog_line1>\n« " .. description(group) .. " »\n\n"
		.. "<gestures.conflict_dialog_line2>\n<gestures.conflict_dialog_line3>\n\n"
		.. "<gestures.conflict_dialog_line4>\n<gestures.conflict_hint_" .. group.hint .. ">\n" .. rule
end

helpers.describe("system gesture conflict catalogue", function()
	helpers.it("warns for every slot of every group with its own text and settings pane", function()
		Fixture.with(function(env)
			for _, group in ipairs(GROUPS) do
				for _, slot in ipairs(group.slots) do
					local warning = env.subject.on_action_changed(slot, "lookup")
					helpers.assert_eq(warning, { key = group.key, msg = message(group), url = URL }, slot)
					helpers.assert_eq(env.subject.slot_system_gesture(slot), description(group), slot)
				end
			end
		end)
	end)

	helpers.it("knows nothing about a slot no macOS gesture covers", function()
		Fixture.with(function(env)
			for _, slot in ipairs({ "tap_4", "tap_5", "pinch", "swipe_5_tap" }) do
				helpers.assert_nil(env.subject.on_action_changed(slot, "lookup"), slot)
				helpers.assert_nil(env.subject.slot_system_gesture(slot), slot)
				helpers.assert_eq(env.subject.slot_system_state(slot), "free", slot)
				helpers.assert_eq(env.subject.slot_held_by_system(slot), false, slot)
			end
		end)
	end)

	helpers.it("treats only a non-blank action name as an assignment", function()
		Fixture.with(function(env)
			for _, action in ipairs({ "none", "", "   ", "\t\n" }) do
				helpers.assert_nil(env.subject.on_action_changed("tap_3", action), string.format("%q", action))
			end
			for _, action in ipairs({ true, 7, {} }) do
				helpers.assert_nil(env.subject.on_action_changed("tap_3", action), type(action))
			end
			helpers.assert_nil(env.subject.on_action_changed("tap_3", nil))
			helpers.assert_type(env.subject.on_action_changed("tap_3", " none"), "table")
			helpers.assert_eq(#env.texts("info"), 1, "only the last one reached the policy")
		end)
	end)
end)

helpers.describe("system gesture conflict reporting", function()
	helpers.it("lists one labeled warning per bound group, in catalogue order", function()
		Fixture.with(function(env)
			local actions = { swipe_5_right_down = "a", swipe_3_right = "b", swipe_3_left = "none", tap_2 = "c" }
			local warnings = env.subject.active_conflicts(actions)
			local seen = {}
			for index, warning in ipairs(warnings) do seen[index] = warning.key .. "|" .. warning.label end
			helpers.assert_eq(seen, {
				"tap_2_conflict|" .. description(GROUPS[1]),
				"swipe_3_horiz_conflict|" .. description(GROUPS[4]),
				"swipe_4_down_conflict|" .. description(GROUPS[8]),
			})
			helpers.assert_eq(#env.subject.active_conflicts({ tap_4 = "a" }), 0)
		end)
	end)

	helpers.it("names the first bound slot of a group, once", function()
		Fixture.with(function(env)
			local warnings = env.subject.active_conflicts({ swipe_3_left = "a", swipe_3_right = "b" })
			helpers.assert_eq(#warnings, 1)
			helpers.assert_eq(env.texts("info"), {
				"Native macOS gesture 'swipe_3_horiz_conflict' is enabled and overlaps slot swipe_3_left.",
			})
		end)
	end)

	helpers.it("logs a posture only when it changes, under its own module name", function()
		Fixture.with(function(env)
			local off, on = "TrackpadThreeFingerTapGesture = 0;", "TrackpadThreeFingerTapGesture = 2;"
			env.read(off)
			env.logs = {}
			env.subject.on_action_changed("tap_3", "lookup")
			env.subject.on_action_changed("tap_3", "lookup")
			local disabled = "Native macOS gesture 'tap_3_conflict' is disabled — conflict warning suppressed."
			helpers.assert_eq(env.texts("debug"), { disabled })
			helpers.assert_eq(env.texts("info"), {})
			env.read(on)
			env.subject.on_action_changed("tap_3", "lookup")
			env.subject.on_action_changed("tap_3", "lookup")
			env.read(off)
			env.subject.on_action_changed("tap_3", "lookup")
			helpers.assert_eq(env.texts("debug"), { disabled, disabled })
			local enabled = "Native macOS gesture 'tap_3_conflict' is enabled and overlaps slot tap_3."
			helpers.assert_eq(env.texts("info"), { enabled })
		end)
	end)

	helpers.it("opens the Trackpad pane and reports what the launcher answered", function()
		Fixture.with(function(env)
			helpers.assert_eq(env.subject.open_settings(), true)
			env.open_answer = false
			helpers.assert_eq(env.subject.open_settings(), false)
			helpers.assert_eq(env.opened, { URL, URL })
		end)
	end)
end)
