--- tests/unit/metrics/engine/keystats/test_withheld_refusals.lua

--- ==============================================================================
--- MODULE: Withheld Counters Without A Clock
--- DESCRIPTION:
--- A withheld character is counted whatever the daemon's clock module is worth:
--- the stamp is then absent, and nothing is raised into the typing path.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.typed_input_withheld"
local CLOCK = "core.logger.engine.monotonic"

helpers.describe("withheld typed input: the clock and the observer", function()
	for label, clock in pairs({ ["answers no table"] = true, ["has no reading"] = {},
		["refuses its reading"] = { now_ms = function() error("clock") end } }) do
		helpers.it("withheld-clock: a clock that " .. label .. " leaves the count and no stamp", function()
			local previous = package.loaded[CLOCK]
			package.loaded[CLOCK] = clock
			local Withheld = helpers.fresh_module(MODULE)
			local ok, reason = pcall(Withheld.record, "field_not_admitted")
			package.loaded[CLOCK] = previous
			helpers.assert_true(ok, tostring(reason))
			helpers.assert_eq(Withheld.snapshot().counts.field_not_admitted, 1)
			helpers.assert_nil(Withheld.snapshot().last_ms)
		end)
	end

	helpers.it("withheld-observer: an observer that is no function is refused by name", function()
		local ok, reason = pcall(helpers.fresh_module(MODULE).set_observer, "loud")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(reason), "function or nil")
	end)
end)
