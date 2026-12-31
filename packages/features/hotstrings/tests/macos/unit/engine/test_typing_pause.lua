--- tests/unit/hotstrings/engine/test_typing_pause.lua

--- ==============================================================================
--- MODULE: Typing Pause Tests
--- DESCRIPTION:
--- States when the window classification is read again while someone types: at
--- a pause once the answer is old enough, never for an idle Mac, never past
--- the time the answer may live.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pause = require("hotstrings.engine.typing_pause")

local TTL = 5

--- Asserts one decision.
local function decides(step, delay, now, read_at, key_at)
	local got_step, got_delay = Pause.next_step(now, read_at, key_at, TTL)
	helpers.assert_eq(got_step, step)
	if delay == nil then helpers.assert_nil(got_delay)
	else helpers.assert_true(math.abs(got_delay - delay) < 1e-9, tostring(got_delay)) end
end

helpers.describe("typing pause: when the classification is read again", function()
	helpers.it("reads at a pause once the answer is old enough", function()
		decides("read", nil, 103, 100, 102.5)
		decides("read", nil, 104.9, 100, 100)
	end)

	helpers.it("waits for the end of a burst, then for the answer to age", function()
		decides("wait", 0.3, 103.5, 100, 103.4)
		decides("wait", 2, 101, 100, 100.1)
		decides("wait", 3, 100, 100, 100)
	end)

	helpers.it("leaves the read to the deadline when no pause fits before it", function()
		decides("leave", nil, 104.8, 100, 104.8)
		decides("leave", nil, 105, 100, 101)
	end)

	helpers.it("leaves an idle Mac and a clock set back alone", function()
		decides("leave", nil, 104, 100, nil)
		decides("leave", nil, 104, 100, 99)
		decides("leave", nil, 99, 100, 100)
	end)
end)
