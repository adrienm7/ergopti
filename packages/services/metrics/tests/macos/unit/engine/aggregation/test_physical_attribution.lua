--- tests/unit/metrics/engine/aggregation/test_physical_attribution.lua

--- A physical press or release without its exact origin is refused by name
--- before any row changes, and a new row starts from zero.
local helpers = require("tests.helpers")
local with_events = require("tests.support.layouts.physical_accounting_scope").run

local SPACE_KEYCODE = 49

--- A valid delivery with some fields replaced; NONE removes a field.
local NONE = {}
local function delivery(action, changes)
	local entry = { action = action, capture = "lease-a", device = "41", keycode = SPACE_KEYCODE, hold_ms = 0,
		timestamp = "2026-09-12 10:00:00.000", app = "TestApp" }
	for name, value in pairs(changes or {}) do entry[name] = value ~= NONE and value or nil end
	return entry
end

--- The only row of an aggregate family.
local function only(family)
	local key, row = next(family)
	helpers.assert_nil(next(family, key))
	return row
end

local REFUSED = {
	{ "exact device identifier", { device = 41 } },
	{ "exact device identifier", { device = "abc" } },
	{ "exact device identifier", { device = "0" } },
	{ "exact device identifier", { device = "041" } },
	{ "decimal identifier", { device = "18446744073709551616" } },
	{ "integer keycode", { keycode = 1.5 } },
	{ "captured application", { app = "" } },
	{ "captured timestamp", { timestamp = "10:00" } },
	{ "capture ownership", { capture = NONE } },
}

helpers.describe("physical attribution", function()
	for _, action in ipairs({ "physical_press", "physical_release" }) do
		helpers.it("names what a " .. action .. " lacks and credits nothing", function()
			with_events(function(events, state)
				for _, case in ipairs(REFUSED) do
					local ok, failure = pcall(events.walk_system_event, delivery(action, case[2]))
					helpers.assert_eq(ok, false, case[1])
					helpers.assert_contains(tostring(failure), case[1])
				end
				for _, family in ipairs({ "kc_ngram", "kc_hold", "ergo" }) do
					helpers.assert_nil(next(state.agg_batch[family]), family)
				end
			end)
		end)
	end

	helpers.it("starts an ergonomic row from zero on a key without a finger", function()
		with_events(function(events, state)
			events.walk_system_event(delivery("physical_press"))
			local row = only(state.agg_batch.ergo)
			helpers.assert_eq(row.same_finger_streak_max, 0)
			helpers.assert_eq(row.same_hand_streak_max, 0)
			helpers.assert_eq(row.auto_repeat_count, 0)
		end)
	end)

	helpers.it("starts a hold row from zero", function()
		with_events(function(events, state)
			events.walk_system_event(delivery("physical_release"))
			local row = only(state.agg_batch.kc_hold)
			helpers.assert_eq({ row.count, row.sum_ms, row.max_ms, row.tap_count, row.hold_count }, { 1, 0, 0, 1, 0 })
		end)
	end)
end)
