--- _shared/tests/lua/layouts/emulation/pause_switch_bounds_contract.lua

--- ==============================================================================
--- MODULE: Pause Switch Policy Bounds Contract
--- DESCRIPTION:
--- The refusals the vector contract of
--- layouts/engine/layout/pause_switch_policy.lua leaves open.
--- ==============================================================================

local Policy = require("layouts.engine.layout.pause_switch_policy")

local M = {}

--- The error of a refused call made from this file, which it must name.
local function refusal(helpers, name, ...)
	local arguments = { ... }
	local ok, failure = pcall(function()
		local answer = Policy[name](arguments[1], arguments[2])
		return answer
	end)
	helpers.assert_eq(ok, false)
	helpers.assert_contains(tostring(failure), "pause_switch_bounds_contract")
	return tostring(failure)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("pause switch policy bounds (shared contract)", function()
		helpers.it("refuses settings that are not a table, even ones that can be indexed", function()
			for _, settings in ipairs({ "settings", 4, false }) do
				helpers.assert_contains(refusal(helpers, "target", settings, "pause"), "must be a table")
			end
		end)

		helpers.it("refuses a state and an event it does not know, blaming the caller", function()
			helpers.assert_contains(refusal(helpers, "startup_event", "paused"), "the startup pause state must be a boolean")
			helpers.assert_contains(refusal(helpers, "target", {}, "sleep"), "unknown pause switch event: sleep")
		end)

		helpers.it("says why a stored target cannot be one", function()
			local valid, reason = Policy.valid_target(5)
			helpers.assert_eq(valid, false)
			helpers.assert_contains(reason, "not a text value")
		end)

		helpers.it("switches only for a switch stored as true", function()
			helpers.assert_nil(Policy.target({ enabled = "yes", on_pause = "fr" }, "pause"))
			helpers.assert_eq(Policy.target({ enabled = true, on_pause = "fr" }, "quit"), "fr")
		end)
	end)
end

return M
