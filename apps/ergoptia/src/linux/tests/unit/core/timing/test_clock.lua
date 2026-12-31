--- tests/unit/core/timing/test_clock.lua

--- ==============================================================================
--- MODULE: Clock Text Tests
--- DESCRIPTION:
--- Pins core/timing/engine/clock.lua: a given instant, in UTC and in the zone of
--- the device, and the present when no instant is given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Clock = require("core.timing.engine.clock")

helpers.describe("clock text", function()
	helpers.it("writes a given instant, in UTC or in the device's zone", function()
		helpers.assert_eq(Clock.text("!%Y-%m-%dT%H:%M:%SZ", 86461), "1970-01-02T00:01:01Z")
		helpers.assert_eq(Clock.text("%Y%m%d-%H%M%S", 86461), os.date("%Y%m%d-%H%M%S", 86461))
	end)

	helpers.it("writes the present without an instant", function()
		local original = os.time
		os.time = function() return 86461 end
		local ok, written = pcall(Clock.text, "!%Y-%m-%d %H:%M:%S")
		os.time = original
		helpers.assert_eq({ ok, written }, { true, "1970-01-02 00:01:01" })
	end)
end)
