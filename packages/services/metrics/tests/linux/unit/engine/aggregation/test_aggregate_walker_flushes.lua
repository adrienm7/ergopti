--- tests/unit/metrics/engine/aggregation/test_aggregate_walker_flushes.lua

--- ==============================================================================
--- MODULE: What One Flush Owes The Next
--- DESCRIPTION:
--- The walk runs at every flush of an application's keys. A correction begun
--- before a flush still counts after it, and the keyboard's fingers are not
--- looked up again each time.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local DAY, APP = "2026-11-05", "kate"
local KEY = DAY .. "\1" .. APP

local function fresh()
	return helpers.fresh_module("metrics.engine.aggregate_walker")
end

local function walk(walker, events, ctx)
	return walker.walk(events, DAY, APP, nil, { physical_layout = "qwerty" }, ctx)
end

helpers.describe("An application's keys across flushes", function()
	it("counts the recovery from a Backspace typed just before a flush", function()
		local walker, ctx = fresh(), {}
		walk(walker, { { "a", 120, {} }, { "[BS]", 120, {} } }, ctx)
		local batch = walk(walker, { { "b", 130, {} } }, ctx)
		helpers.assert_eq(batch.errors[KEY].recovery_count, 1)
		helpers.assert_eq(batch.errors[KEY].recovery_sum_ms, 130)
	end)

	it("starts afresh the marks and runs a carried context has lost or damaged", function()
		local walker = fresh()
		local batch = walk(walker, { { "a", 120, {} }, { " ", 120, {} } },
			{ word_err = 1, last_was_bs = 1, bs_run_len = 1 })
		helpers.assert_eq(batch.ngram.ngram_words[KEY .. "\1a"].e or 0, 0, "the word was typed without a mistake")
		helpers.assert_eq(batch.errors[KEY].recovery_count, 0, "no correction preceded it")
		for _, lost in ipairs({ "same_finger_run", "same_hand_run" }) do
			local ctx = {}
			walk(walker, { { "f", 120, {} } }, ctx)
			ctx[lost] = nil
			batch = walk(walker, { { "r", 120, {} } }, ctx)
			local row = batch.ergo[KEY]
			helpers.assert_eq({ same_finger_run = row.same_finger_streak_max, same_hand_run = row.same_hand_streak_max },
				{ same_finger_run = lost == "same_finger_run" and 1 or 2, same_hand_run = lost == "same_hand_run" and 1 or 2 })
		end
	end)

	it("looks the keyboard's fingers up once, not at every flush", function()
		local Paths = require("core.fs.engine.paths")
		local shared, asked = Paths.shared, 0
		Paths.shared = function(...)
			asked = asked + 1
			return shared(...)
		end
		local walker = fresh()
		local ok, reason = pcall(function()
			walk(walker, { { "a", 120, {} } }, {})
			walk(walker, { { "b", 120, {} } }, {})
		end)
		Paths.shared = shared
		assert(ok, reason)
		helpers.assert_eq(asked, 1)
	end)
end)
