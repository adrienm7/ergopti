--- tests/unit/diagnostics/engine/field_check/behaviour/test_tap_copy_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Tap-Hold Copy Behaviour
--- DESCRIPTION:
--- Exact steps at the edges of the check: the delay just below, at and above
--- the window, ineligible keys, several keys, the five latest durations, the
--- zero defaults, both ways a copy is lost and one finish per run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Check = require("diagnostics.engine.field_check.tap_copy")
local CopyCheck = require("tap_hold.engine.copy_check")

--- Runs the check over facts and returns the step list and the finish count.
local function run(facts)
	local report, finished = Report.new_report("tap_copy"), 0
	Check.tap_copy({ tap_copy_facts = function() return facts end }, report, function() finished = finished + 1 end)
	local steps, by_id = report.result().steps, {}
	for _, step in ipairs(steps) do by_id[step.id] = step end
	helpers.assert_eq(finished, 1)
	return by_id, steps
end

local function step(id, state, value) return { id = id, state = state, value = value } end

local function window_of(keys, window)
	local by_id = run({ window_ms = window or 500, change_count = 0, keys = keys, stats = {} })
	return by_id.copy_window.state .. " " .. by_id.copy_window.value
end

helpers.describe("field check tap copy: exact steps", function()
	helpers.it("fails the watch alone when the keymap holds no statistics", function()
		local _, steps = run({ window_ms = 500, change_count = 1, keys = {} })
		helpers.assert_eq(steps, { step("copy_watch", "fail", "keymap_not_started") })
	end)

	helpers.it("reports zeros and « none » for empty statistics, in order", function()
		local _, steps = run({ window_ms = 500, change_count = 0, stats = {} })
		helpers.assert_eq(steps, {
			step("copy_watch", "pass"),
			step("copy_window", "skip", "no_copy_tap"),
			step("copy_counter", "pass", "0"),
			step("copies_sent", "info", "0:held_none"),
			step("copies_verified", "info", "0"),
			step("copies_on_retry", "info", "0"),
			step("copies_unchecked", "info", "0"),
			step("taps_without_copy", "info", "past_0:within_0:held_none"),
			step("copies_lost", "pass", "0"),
		})
	end)

	helpers.it("counts unchecked copies and both kinds of lost copy", function()
		local by_id = run({ change_count = "7", stats = { outcomes = {
			[CopyCheck.NOT_COPIED] = 2, [CopyCheck.RETRY_REFUSED] = 3, [CopyCheck.COUNTER_UNREADABLE] = 4,
			[CopyCheck.COPIED] = 5, [CopyCheck.COPIED_ON_RETRY] = 6,
		} } })
		helpers.assert_eq(by_id.copies_lost, step("copies_lost", "fail", "5"))
		helpers.assert_eq(by_id.copies_unchecked.value, "4")
		helpers.assert_eq(by_id.copies_verified.value, "5")
		helpers.assert_eq(by_id.copies_on_retry.value, "6")
		helpers.assert_eq(by_id.copy_counter, step("copy_counter", "fail", "unreadable"),
			"a counter that is not a number was not read")
	end)

	helpers.it("fails a copy lost only because the retry was refused", function()
		local by_id = run({ stats = { outcomes = { [CopyCheck.RETRY_REFUSED] = 1 } } })
		helpers.assert_eq(by_id.copies_lost, step("copies_lost", "fail", "1"))
	end)

	helpers.it("keeps the five latest press durations", function()
		local by_id = run({ stats = { held_ms = { 1, 2, 3, 4, 5, 6, 7 }, missing_held_ms = { 8, 9, 10, 11, 12 } } })
		helpers.assert_eq(by_id.copies_sent.value, "0:held_3+4+5+6+7")
		helpers.assert_eq(by_id.taps_without_copy.value, "past_0:within_0:held_8+9+10+11+12")
	end)

	helpers.it("fails an eligible delay below the window, passes it at or above", function()
		local function key(ms) return { { id = "k", deployed_ms = ms, eligible = true } } end
		helpers.assert_eq(window_of(key(499)), "fail short:w500:k:499")
		helpers.assert_eq(window_of(key(500)), "pass w500:k:500")
		helpers.assert_eq(window_of(key(501)), "pass w500:k:501")
	end)

	helpers.it("ignores the delay of an ineligible key and of an unreadable window", function()
		helpers.assert_eq(window_of({ { id = "k", deployed_ms = 1, eligible = false } }), "pass w500:k:1")
		local by_id = run({ keys = { { id = "k", deployed_ms = 1, eligible = true } }, stats = {} })
		helpers.assert_eq(by_id.copy_window, step("copy_window", "pass", "wnil:k:1"))
	end)

	helpers.it("lists every key and fails when a later one is short", function()
		helpers.assert_eq(window_of({
			{ id = "a", deployed_ms = 900, eligible = true },
			{ id = "b", deployed_ms = 100, eligible = true },
		}), "fail short:w500:a:900+b:100")
	end)

	helpers.it("skips a window with no key even when nothing was deployed", function()
		local by_id = run({ keys = {}, deployed = false, stats = {} })
		helpers.assert_eq(by_id.copy_window, step("copy_window", "skip", "no_copy_tap"))
	end)
end)
