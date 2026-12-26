--- _shared/tests/lua/keyboard/rules/multi_tap_contract.lua

--- ==============================================================================
--- MODULE: Multi-Tap Counter Contract
--- DESCRIPTION:
--- « Twice quickly » (keyboard/engine/multi_tap): a run counts the taps of one
--- key within the window, and ends on another key, a late tap, a repeat, an
--- interrupt or its maximum.
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

local WINDOW_MS, MAX_COUNT = 200, 3

local function register_runs(helpers, new)
	helpers.it("counts taps of one key up to the maximum, then starts again", function()
		local taps = new()
		helpers.assert_eq(taps:tap("shift", 1000), 1)
		helpers.assert_eq(taps:tap("shift", 1000 + WINDOW_MS), 2, "the window includes its last moment")
		helpers.assert_eq(taps:tap("shift", 1300), 3)
		helpers.assert_eq(taps:tap("shift", 1310), 1, "a fourth tap starts a new run")
	end)

	helpers.it("starts again for another key or after the window", function()
		local taps = new()
		taps:tap("shift", 0)
		helpers.assert_eq(taps:tap("ctrl", 10), 1)
		helpers.assert_eq(taps:tap("ctrl", 10 + WINDOW_MS + 1), 1)
	end)

	helpers.it("measures the gap from the release when the caller tells it", function()
		local taps = new()
		taps:released(50)
		helpers.assert_nil(taps.last_ms, "a release with no run is nothing")
		taps:tap("shift", 100)
		taps:released(400)
		helpers.assert_eq(taps:tap("shift", 400 + WINDOW_MS), 2)
	end)

	helpers.it("ends a run on an interrupt, a reset or the repeat of its own key", function()
		for label, stop in pairs({
			interrupt = function(taps) taps:interrupt() end,
			reset = function(taps) taps:reset() end,
			repeated = function(taps) taps:repeat_seen("shift") end,
		}) do
			local taps = new()
			taps:tap("shift", 0)
			stop(taps)
			helpers.assert_eq({ taps:pending(1) }, { nil, 0 }, label)
			helpers.assert_eq(taps:tap("shift", 2), 1, label)
		end
		local taps = new()
		taps:tap("shift", 0)
		taps:repeat_seen("ctrl")
		helpers.assert_eq(taps:tap("shift", 1), 2, "another key's repeat says nothing of this run")
	end)
end

local function register_pending(helpers, new)
	helpers.it("says until when the run can still grow", function()
		local taps = new()
		helpers.assert_eq({ taps:pending(0) }, { nil, 0 })
		taps:tap("shift", 1000)
		helpers.assert_eq({ taps:pending(1000 + WINDOW_MS) }, { "shift", 1, 1000 + WINDOW_MS })
		helpers.assert_eq({ taps:pending(1001 + WINDOW_MS) }, { nil, 1 })
		taps:tap("shift", 1010)
		taps:tap("shift", 1020)
		helpers.assert_eq({ taps:pending(1020) }, { nil, MAX_COUNT }, "a full run takes no more")
	end)
end

local function register_refusals(helpers, MultiTap, new)
	helpers.it("refuses a window or a maximum that would count every tap as the first", function()
		for _, bad in ipairs({ 0, -1, 1.5, "200" }) do
			refused(helpers, function() MultiTap.new({ window_ms = bad, max_count = 2 }) end,
				"multi_tap: window_ms must be a positive whole number, got " .. tostring(bad), true)
			refused(helpers, function() MultiTap.new({ window_ms = 200, max_count = bad }) end,
				"multi_tap: max_count must be a positive whole number, got " .. tostring(bad), true)
		end
		refused(helpers, function() MultiTap.new({ window_ms = nil, max_count = 2 }) end, "got nil")
		refused(helpers, function() MultiTap.new(nil) end, "multi_tap: options table required")
		helpers.assert_eq(MultiTap.new({ window_ms = 1, max_count = 1 }):tap("a", 0), 1, "one is allowed")
	end)

	helpers.it("refuses a tap without its key or its time", function()
		local taps = new()
		refused(helpers, function() taps:tap("", 0) end, "multi_tap: tap id required")
		refused(helpers, function() taps:tap(3, 0) end, "multi_tap: tap id required")
		refused(helpers, function() taps:tap("a", nil) end, "multi_tap: tap time required")
		refused(helpers, function() taps:released("now") end, "multi_tap: release time required")
	end)
end

--- Registers the counter checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local MultiTap = require("keyboard.engine.multi_tap")
	local function new() return MultiTap.new({ window_ms = WINDOW_MS, max_count = MAX_COUNT }) end
	helpers.describe("multi-tap counter (shared-multi-tap)", function()
		register_runs(helpers, new)
		register_pending(helpers, new)
		register_refusals(helpers, MultiTap, new)
	end)
end

return M
