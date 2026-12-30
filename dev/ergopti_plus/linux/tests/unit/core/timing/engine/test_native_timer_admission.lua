--- tests/unit/core/timing/engine/test_native_timer_admission.lua

--- ==============================================================================
--- MODULE: Native Relative Timer Admission Tests
--- DESCRIPTION:
--- Both delays of a timer are admitted against the shared ceiling, whichever of
--- the two is out of range, and a refusal has libuv's own failure shape so the
--- caller's receipt check reads it as a timer that was not armed.
--- ==============================================================================

local helpers = require("tests.helpers")
local NativeTimer = require("core.timing.engine.native_timer")
local CEILING_MS = require("core.text.engine.number_policy").MAX_TIMER_DELAY_MS

--- Starts a timer over a recording libuv double.
--- @param timeout_ms any
--- @param repeat_ms any
--- @return table calls, any receipt, any detail
local function start(timeout_ms, repeat_ms)
	local calls = {}
	local receipt, detail = NativeTimer.start({
		update_time = function() calls[#calls + 1] = "update_time" end,
		timer_start = function(_, timeout, interval)
			calls[#calls + 1] = { timeout, interval }
			return 0
		end,
	}, {}, timeout_ms, repeat_ms, function() end)
	return calls, receipt, detail
end

helpers.describe("native timer admission", function()
	helpers.it("arms every delay up to the ceiling with a refreshed clock", function()
		for _, case in ipairs({ { 0, 0 }, { 5, 0 }, { 5, 7 }, { CEILING_MS, 0 }, { 0, CEILING_MS } }) do
			local calls, receipt, detail = start(case[1], case[2])
			helpers.assert_eq(calls, { "update_time", { case[1], case[2] } })
			helpers.assert_eq({ receipt, detail }, { 0 })
		end
	end)

	helpers.it("refuses either delay beyond the ceiling and leaves libuv untouched", function()
		for _, case in ipairs({ { CEILING_MS * 2, 0 }, { 0, CEILING_MS * 2 }, { math.huge, math.huge }, { 0 / 0, 1 }, { 1, "2" } }) do
			local calls, receipt, detail = start(case[1], case[2])
			helpers.assert_eq(calls, {})
			helpers.assert_eq(receipt, nil)
			helpers.assert_contains(detail, tostring(case[1]) .. "/" .. tostring(case[2]) .. " ms",
				"the refusal names both delays")
			helpers.assert_contains(detail, string.format("%.0f ms ceiling", CEILING_MS))
		end
	end)
end)
