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
