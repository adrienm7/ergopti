--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_stop_wiring.lua

--- ==============================================================================
--- MODULE: Turning The Metrics Off Starts The Pending Purge
--- DESCRIPTION:
--- The driver stops the engine when the metrics are off, also at a start: that is
--- when a recorded purge must still reach this device's history file.
--- ==============================================================================

local helpers = require("tests.helpers")
local ActivationFixture = require("tests.unit.metrics.engine.lifecycle.test_activation_callback_fail_closed")

local OFFLINE = "metrics.engine.journal.purge_offline"

helpers.describe("the engine stopped with the metrics off", function()
	helpers.it("asks for the recorded purges over its own metrics folders", function()
		local context = ActivationFixture.load_keystats({})
		local previous, calls = package.loaded[OFFLINE], {}
		package.loaded[OFFLINE] = { start = function(...) calls[#calls + 1] = { ... } end, cancel = function() end }
		local stopped, result = pcall(context.keystats.stop)
		package.loaded[OFFLINE] = previous
		helpers.assert_true(stopped, tostring(result))
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq({ calls[1][1], calls[1][2] }, { context.state.LOG_DIR, context.state.CACHE_DIR })
	end)
end)
