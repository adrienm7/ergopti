--- tests/unit/gestures/engine/config/test_conflicts_preferences.lua

--- ==============================================================================
--- MODULE: System Gesture Preferences
--- DESCRIPTION:
--- What each macOS preference key and value does to the slots, how the answers of
--- the four domains combine, and which failed read still proves nothing is set.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.system_conflicts_fixture")

local UNAVAILABLE = "System gesture preferences are unavailable; conflicts remain unverified."
local CACHED = "System gesture settings cached."

--- @return string The state of one slot after reading `output` from every domain.
local function state_after(output, slot)
	local state
	Fixture.with(function(env)
		env.read(output)
		state = env.subject.slot_system_state(slot)
	end)
	return state
end

--- Key, value written, slot, state with the key, state without it.
local KEYS = {
	{ "TrackpadThreeFingerDrag", "1", "swipe_3_left", "taken", "free" },
	{ "com.apple.trackpad.threeFingerDragGesture", "1", "swipe_3_up", "taken", "free" },
	{ "TrackpadThreeFingerTapGesture", "0", "tap_3", "free", "taken" },
	{ "com.apple.trackpad.threeFingerTapGesture", "0", "tap_3", "free", "taken" },
	{ "TrackpadThreeFingerHorizSwipeGesture", "2", "swipe_3_left", "taken", "free" },
	{ "com.apple.trackpad.threeFingerHorizSwipeGesture", "2", "swipe_3_right", "taken", "free" },
	{ "TrackpadThreeFingerVertSwipeGesture", "2", "swipe_3_down", "taken", "free" },
	{ "com.apple.trackpad.threeFingerVertSwipeGesture", "2", "swipe_3_up", "taken", "free" },
	{ "TrackpadFourFingerHorizSwipeGesture", "0", "swipe_4_left", "free", "taken" },
	{ "com.apple.trackpad.fourFingerHorizSwipeGesture", "0", "swipe_4_left", "free", "taken" },
	{ "TrackpadFourFingerVertSwipeGesture", "0", "swipe_4_up", "free", "taken" },
	{ "com.apple.trackpad.fourFingerVertSwipeGesture", "0", "swipe_4_up", "free", "taken" },
	{ "showMissionControlGestureEnabled", "0", "swipe_4_up", "free", "taken" },
	{ "showAppExposeGestureEnabled", "1", "swipe_4_down", "taken", "free" },
}

helpers.describe("system gesture preferences", function()
	helpers.it("reads each key, written quoted or not, and applies macOS defaults without it", function()
		for _, case in ipairs(KEYS) do
			local key, value, slot, with, without = case[1], case[2], case[3], case[4], case[5]
			helpers.assert_eq(state_after('{\n    "' .. key .. '" = ' .. value .. ";\n}", slot), with, "quoted " .. key)
			helpers.assert_eq(state_after("{\n    " .. key .. " = " .. value .. ";\n}", slot), with, "bare " .. key)
			helpers.assert_eq(state_after("{\n    TrackpadPinch = 1;\n}", slot), without, "absent " .. key)
		end
	end)

	helpers.it("requires Tap to click, under either of its names, for the two-finger tap", function()
		for _, key in ipairs({ "Clicking", "com.apple.mouse.tapBehavior" }) do
			helpers.assert_eq(state_after('"' .. key .. '" = 1;', "tap_2"), "taken", key)
		end
		helpers.assert_eq(state_after("Clicking = 1; TrackpadRightClick = 0;", "tap_2"), "free")
		helpers.assert_eq(state_after("TrackpadPinch = 1;", "tap_2"), "free")
	end)

	helpers.it("understands the boolean spellings and ignores any other word", function()
		for _, word in ipairs({ "false", "no", "FALSE", "No", "0" }) do
			helpers.assert_eq(state_after("Clicking = 1; TrackpadRightClick = " .. word .. " ;", "tap_2"), "free", word)
		end
		for _, word in ipairs({ "true", "yes", "YES", "True", "2" }) do
			helpers.assert_eq(state_after("Clicking = " .. word .. " ;\n", "tap_2"), "taken", word)
		end
		helpers.assert_eq(state_after("TrackpadThreeFingerTapGesture = maybe; TrackpadPinch = 1;", "tap_3"), "taken",
			"an unreadable value leaves the macOS default")
	end)

	helpers.it("does not take a longer preference name for a known one", function()
		Fixture.with(function(env)
			env.read("MyTrackpadPinch = 1;")
			helpers.assert_nil(env.subject.native_pinch_enabled())
		end)
	end)
end)

helpers.describe("system gesture preferences across settings", function()
	helpers.it("keeps a gesture on when any domain still enables it", function()
		local off, on = "TrackpadThreeFingerHorizSwipeGesture = 0;", "TrackpadThreeFingerHorizSwipeGesture = 2;"
		for _, outputs in ipairs({ { on, off, "", "" }, { off, on, "", "" }, { off, off, on, "" }, { off, off, off, on } }) do
			Fixture.with(function(env)
				env.read(outputs)
				helpers.assert_eq(env.subject.slot_system_state("swipe_3_left"), "taken")
				helpers.assert_type(env.subject.on_action_changed("swipe_3_left", "a"), "table")
			end)
		end
	end)

	helpers.it("frees the App Exposé swipe under either name of the four-finger setting", function()
		for _, key in ipairs({ "TrackpadFourFingerVertSwipeGesture", "com.apple.trackpad.fourFingerVertSwipeGesture" }) do
			local shown = "showAppExposeGestureEnabled = 1;"
			helpers.assert_eq(state_after(shown .. '"' .. key .. '" = 0;', "swipe_4_down"), "free", key)
			helpers.assert_eq(state_after(shown, "swipe_4_down"), "taken", key)
		end
	end)

	helpers.it("does not take a longer quoted preference name for a known one", function()
		Fixture.with(function(env)
			env.read('"MyTrackpadPinch" = 1;')
			helpers.assert_nil(env.subject.native_pinch_enabled())
		end)
	end)
end)

helpers.describe("system gesture preferences and snapshot completeness", function()
	helpers.it("counts a setting written in one domain only as observed", function()
		for _, output in ipairs({ "TrackpadThreeFingerHorizSwipeGesture = 0;", "TrackpadThreeFingerDrag = 0;" }) do
			Fixture.with(function(env)
				env.read({ output, "", "", "" })
				helpers.assert_eq(env.subject.slot_system_state("swipe_3_left"), "unverified", output)
			end)
		end
		for _, case in ipairs({ { "TrackpadPinch = 1;", true }, { "TrackpadPinch = 0;", false } }) do
			Fixture.with(function(env)
				env.read({ case[1], "", "", "" })
				helpers.assert_eq(env.subject.native_pinch_enabled(), case[2], case[1])
			end)
		end
	end)

	helpers.it("holds nothing but the scroll before the first read, and lists no disabled gesture", function()
		Fixture.with(function(env)
			for _, slot in ipairs({ "tap_2", "tap_3", "swipe_3_left", "swipe_4_up" }) do
				helpers.assert_eq(env.subject.slot_system_state(slot), "free", slot)
			end
			env.read("TrackpadThreeFingerTapGesture = 0;")
			helpers.assert_eq(env.subject.active_conflicts({ tap_3 = "a" }), {})
		end)
	end)

	helpers.it("reports the native pinch from every domain", function()
		Fixture.with(function(env)
			helpers.assert_nil(env.subject.native_pinch_enabled(), "nothing is read yet")
			env.read("Unrelated = 1;")
			helpers.assert_nil(env.subject.native_pinch_enabled(), "not written")
			env.read("TrackpadPinch = 0;")
			helpers.assert_eq(env.subject.native_pinch_enabled(), false)
			env.read({ "TrackpadPinch = 0;", "TrackpadPinch = 1;", "", "" })
			helpers.assert_eq(env.subject.native_pinch_enabled(), true)
		end)
	end)
end)

helpers.describe("system gesture preference defaults", function()
	helpers.it("needs both the swipe and the drag settings before calling three fingers free", function()
		local swipe, drag = "TrackpadThreeFingerHorizSwipeGesture = 0;", "TrackpadThreeFingerDrag = 0;"
		helpers.assert_eq(state_after(swipe, "swipe_3_left"), "unverified")
		helpers.assert_eq(state_after(drag, "swipe_3_left"), "unverified")
		helpers.assert_eq(state_after(swipe .. drag, "swipe_3_left"), "free")
		helpers.assert_eq(state_after("TrackpadPinch = 1;", "swipe_3_left"), "free", "both defaults apply")
		helpers.assert_eq(state_after(swipe .. "TrackpadThreeFingerDrag = 1;", "swipe_3_left"), "taken")
		helpers.assert_eq(state_after("TrackpadThreeFingerHorizSwipeGesture = 2;" .. drag, "swipe_3_left"), "taken")
		Fixture.with(function(env)
			env.read(swipe .. "TrackpadThreeFingerDrag = 1;")
			helpers.assert_type(env.subject.on_action_changed("swipe_3_left", "a"), "table",
				"a three-finger drag still uses the fingers")
			env.read(swipe .. drag)
			helpers.assert_nil(env.subject.on_action_changed("swipe_3_left", "a"))
		end)
	end)

	helpers.it("warns for a default-off swipe it cannot prove disabled, never for an off gate", function()
		Fixture.with(function(env)
			env.read("TrackpadPinch = 1;")
			local function warned(slot) return env.subject.on_action_changed(slot, "a") ~= nil end
			helpers.assert_eq(warned("tap_3"), true)
			helpers.assert_eq(warned("swipe_4_up"), true, "Mission Control is on by default")
			helpers.assert_eq(warned("swipe_4_down"), false, "App Exposé is off by default")
			helpers.assert_eq(warned("tap_2"), false, "Tap to click is off by default")
			helpers.assert_eq(warned("swipe_3_left"), true, "the settings are not written")
			helpers.assert_eq(warned("swipe_2_up"), true, "no preference stops the scroll")
		end)
	end)

	helpers.it("applies the macOS defaults when no domain was ever written", function()
		Fixture.with(function(env)
			env.subject.refresh()
			for index, task in ipairs(env.tasks) do
				task.finish(1, "", "2026-12-20 defaults[9]\r\n  Domain " .. Fixture.DOMAINS[index] .. " does not exist  \r\n")
			end
			helpers.assert_eq(env.subject.slot_system_state("tap_3"), "taken")
			helpers.assert_eq(env.subject.slot_system_state("tap_2"), "free")
			helpers.assert_eq(env.subject.slot_system_state("swipe_3_left"), "free")
			helpers.assert_eq(env.subject.slot_system_state("swipe_4_down"), "free")
			helpers.assert_nil(env.subject.on_action_changed("tap_2", "a"), "a proven absence is a complete read")
			helpers.assert_eq(env.texts("success"), { CACHED })
			helpers.assert_eq(env.texts("warn"), {})
		end)
	end)
end)

helpers.describe("system gesture preference read failures", function()
	helpers.it("treats any other failure of one domain as unknown", function()
		local domain = Fixture.DOMAINS[1]
		local absent = "Domain " .. domain .. " does not exist"
		local failures = {
			{ 1, "", "permission denied" }, { 2, "", absent }, { 1, "", nil },
			{ 1, "", "Domain " .. Fixture.DOMAINS[2] .. " does not exist" },
			{ 1, "", "prefix " .. absent }, { 0, nil, "" }, { -1, "TrackpadPinch = 1;", "" },
		}
		for number, failure in ipairs(failures) do
			Fixture.with(function(env)
				env.subject.refresh()
				env.tasks[1].finish(failure[1], failure[2], failure[3])
				env.answer("TrackpadThreeFingerTapGesture = 0;")
				helpers.assert_eq(env.subject.slot_system_state("tap_3"), "unverified", "failure " .. number)
				helpers.assert_type(env.subject.on_action_changed("tap_3", "a"), "table", "failure " .. number)
				helpers.assert_nil(env.subject.native_pinch_enabled(), "a failed output is not read")
				helpers.assert_eq(env.texts("warn"), { UNAVAILABLE }, "failure " .. number)
				helpers.assert_eq(env.texts("success"), {}, "failure " .. number)
			end)
		end
	end)

	helpers.it("warns about an empty answer, and confirms a readable one", function()
		Fixture.with(function(env)
			env.read("")
			helpers.assert_eq(env.texts("warn"), { UNAVAILABLE })
			helpers.assert_eq(env.subject.slot_system_state("tap_3"), "unverified")
			helpers.assert_eq(env.subject.slot_system_state("swipe_2_up"), "taken")
			helpers.assert_type(env.subject.on_action_changed("tap_2", "a"), "table",
				"an empty read proves nothing disabled")
			env.logs = {}
			env.read("Unrelated = 1;")
			helpers.assert_eq(env.texts("warn"), { UNAVAILABLE }, "no known preference was read")
			env.logs = {}
			env.read("Unrelated = 1; TrackpadPinch = 1;")
			helpers.assert_eq(env.texts("warn"), {})
			helpers.assert_eq(env.texts("success"), { CACHED })
			helpers.assert_eq(env.texts("start"), { "Reading system gesture settings asynchronously…" })
		end)
	end)
end)
