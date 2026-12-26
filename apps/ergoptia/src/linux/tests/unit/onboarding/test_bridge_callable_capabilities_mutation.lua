--- tests/unit/onboarding/test_bridge_callable_capabilities_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Capability Type Tests
--- DESCRIPTION:
--- The daemon capabilities the wizard calls are functions. A table that merely
--- is callable is no capability: it is never invoked, and the wizard answers as
--- it does without one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")

--- A table that records every call made through its metatable.
--- @param calls table Receives one entry per call.
--- @param answer any Returned by each call.
local function callable(calls, answer)
	return setmetatable({}, { __call = function()
		calls[#calls + 1] = true
		return answer
	end })
end

helpers.describe("onboarding bridge capabilities that are no function", function()
	helpers.it("does not restart through a callable table", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local calls = {}
		state.restart = callable(calls, true)
		helpers.assert_eq(bridge.on_message(Fixture.finish_message(), state), { done = true, restarted = false })
		helpers.assert_eq(#calls, 0)
		helpers.assert_eq(seen.ledger[#seen.ledger - 1], "notify_restart_required")
	end)

	helpers.it("sends no restart notice through a callable table", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		local calls = {}
		state.restart = function() return false end
		state.notify_restart_required = callable(calls, nil)
		helpers.assert_eq(bridge.on_message(Fixture.finish_message(), state), { done = true, restarted = false })
		helpers.assert_eq(#calls, 0)
	end)

	helpers.it("refuses a page whose epoch reader is a callable table", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local calls = {}
		state.webview_manager.current_epoch = callable(calls, 3)
		state.webview_manager.page_current = function() return true end
		helpers.assert_nil(bridge.on_message({ action = "resolveMetricsPath", request = 1 }, state,
			{ app_name = "onboarding", epoch = 3 }))
		helpers.assert_eq(#calls, 0)
		helpers.assert_eq(seen.pushes, {})
	end)
end)
