--- _shared/tests/lua/layouts/emulation/pause_switch_bounds_contract.lua

--- ==============================================================================
--- MODULE: Pause Switch Policy Bounds Contract
--- DESCRIPTION:
--- The refusals the vector contract of
--- layouts/engine/layout/pause_switch_policy.lua leaves open.
--- ==============================================================================

local Policy = require("layouts.engine.layout.pause_switch_policy")

local M = {}

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("pause switch policy bounds (shared contract)", function()
		helpers.it("refuses settings that are not a table, even ones that can be indexed", function()
			for _, settings in ipairs({ "settings", 4, false }) do
				local ok, failure = pcall(Policy.target, settings, "pause")
				helpers.assert_eq(ok, false, tostring(settings))
				helpers.assert_true(tostring(failure):find("must be a table", 1, true) ~= nil)
			end
		end)

		helpers.it("switches only for a switch stored as true", function()
			helpers.assert_nil(Policy.target({ enabled = "yes", on_pause = "fr" }, "pause"))
			helpers.assert_eq(Policy.target({ enabled = true, on_pause = "fr" }, "quit"), "fr")
		end)
	end)
end

return M
