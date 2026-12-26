--- tests/unit/diagnostics/engine/field_check/behaviour/test_tap_hold_thresholds_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Deployed Tap-Hold Thresholds Behaviour
--- DESCRIPTION:
--- The reader of the deployed configuration at its edges: the required inputs
--- with their refusals, malformed entries skipped, rules outside the managed
--- tag, the mismatch records and the exact step values.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Check = require("diagnostics.engine.field_check.tap_hold_thresholds")

local TAG = "T"
local TAP = "basic.to_if_alone_timeout_milliseconds"
local HELD = "basic.to_if_held_down_threshold_milliseconds"
local EXPECTED = { a = { id = "key_a", ms = 200 }, b = { id = "key_b", ms = 300 } }

local function tap(key, parameters)
	return { from = { key_code = key }, to_if_alone = {}, parameters = parameters }
end

local function config(description, manipulators)
	return { profiles = { { complex_modifications = { rules = {
		{ description = description, manipulators = manipulators },
	} } } } }
end

--- Runs the field check over facts; returns the steps in order.
local function run(facts)
	local report, finished = Report.new_report("thresholds"), 0
	Check.tap_hold_thresholds({ tap_hold_threshold_facts = function() return facts end }, report,
		function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1)
	return report.result().steps
end

local function step(id, state, value) return { id = id, state = state, value = value } end

local function refusal(...)
	local ok, err = pcall(Check.compare, ...)
	helpers.assert_eq(ok, false)
	return tostring(err)
end

helpers.describe("tap-hold thresholds: compare", function()
	helpers.it("requires the expected delays and a non-empty tag", function()
		helpers.assert_contains(refusal({}, nil, TAG), "the expected delays are required")
		helpers.assert_contains(refusal({}, EXPECTED, nil), "the managed tag is required")
		helpers.assert_contains(refusal({}, EXPECTED, ""), "the managed tag is required")
	end)

	helpers.it("finds nothing in a configuration without the expected shape", function()
		local nothing = { checked = 0, mismatches = {} }
		for _, bad in ipairs({ false, "x", {}, { profiles = "x" }, { profiles = { "x" } },
			{ profiles = { { complex_modifications = "x" } } },
			{ profiles = { { complex_modifications = { rules = "x" } } } },
			{ profiles = { { complex_modifications = { rules = { "x", {}, { description = 4 } } } } } },
			config("[T: r", "x"),
			config("[T: r", { "x", {}, { from = "a" }, tap("z"), { from = { key_code = "a" } },
				{ from = { key_code = "a" }, to_if_alone = "x" } }),
		}) do
			helpers.assert_eq(Check.compare(bad, EXPECTED, TAG), nothing)
		end
	end)

	helpers.it("reads only rules whose description opens with the tag and its colon", function()
		for _, description in ipairs({ "[Tx: r", "x [T: r", "[T] r", "T: r" }) do
			helpers.assert_eq(Check.compare(config(description, { tap("a") }), EXPECTED, TAG).checked, 0, description)
		end
		helpers.assert_eq(Check.compare(config("[T: r", { tap("a") }), EXPECTED, TAG).checked, 1)
	end)

	helpers.it("reads every profile and records id, expected and the wrong value", function()
		local deployed = config("[T: r", { tap("a", { [TAP] = 201 }), tap("b", { [TAP] = 300, [HELD] = 299 }) })
		deployed.profiles[2] = config("[T: r", { tap("a", "none") }).profiles[1]
		helpers.assert_eq(Check.compare(deployed, EXPECTED, TAG), { checked = 3, mismatches = {
			{ id = "key_a", expected = 200, actual = 201 },
			{ id = "key_b", expected = 300, actual = 299 },
			{ id = "key_a", expected = 200 },
		} })
	end)

	helpers.it("accepts a held threshold equal to the delay or absent", function()
		local deployed = config("[T: r", { tap("a", { [TAP] = 200, [HELD] = 200 }), tap("b", { [TAP] = 300 }) })
		helpers.assert_eq(Check.compare(deployed, EXPECTED, TAG), { checked = 2, mismatches = {} })
	end)
end)

helpers.describe("tap-hold thresholds: the check", function()
	helpers.it("skips unless the integration is exactly on", function()
		for _, enabled in ipairs({ false, "yes", 1 }) do
			helpers.assert_eq(run({ enabled = enabled }), { step("thresholds_config", "skip", "integration_off") })
		end
	end)

	helpers.it("fails a configuration absent without a reason as unreadable", function()
		helpers.assert_eq(run({ enabled = true }), { step("thresholds_config", "fail", "unreadable") })
	end)

	helpers.it("names the first of several mismatches with their count", function()
		local steps = run({ enabled = true, tag = TAG, expected = EXPECTED,
			config = config("[T: r", { tap("b", { [TAP] = 1 }), tap("a", { [TAP] = 2 }) }) })
		helpers.assert_eq(steps, {
			step("thresholds_config", "pass"),
			step("thresholds_checked", "info", "2"),
			step("thresholds_match", "fail", "mismatch_2:key_b:1_not_300"),
		})
	end)

	helpers.it("passes with the three steps in order", function()
		local steps = run({ enabled = true, tag = TAG, expected = EXPECTED,
			config = config("[T: r", { tap("a", { [TAP] = 200 }) }) })
		helpers.assert_eq(steps, {
			step("thresholds_config", "pass"),
			step("thresholds_checked", "info", "1"),
			step("thresholds_match", "pass"),
		})
	end)
end)
