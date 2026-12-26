--- tests/unit/ai/ui/menu/root/test_switch_missing_function.lua

--- ==============================================================================
--- MODULE: AI Switch Without A Function
--- DESCRIPTION:
--- A switch-on whose arming function is missing must not run the disarming one
--- in its place and report success.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Switches a remote API menu after one of its runtime functions went missing.
--- @param enabled boolean The stored position.
--- @param owner string World field holding the function: "trigger" or "startup_runtime".
--- @param name string The missing function.
--- @param callback function Receives the world after the switch.
local function switch_without(enabled, owner, name, callback)
	with_root({ state = { llm_enabled = enabled, llm_backend = "api", llm_model = "" } }, function(world)
		world.build()
		world[owner][name] = nil
		world.forget()
		helpers.assert_eq(world.toggle(), true)
		helpers.assert_eq(world.state.llm_enabled, not enabled)
		callback(world)
	end)
end

local CASES = {
	{ enabled = false, owner = "trigger", name = "arm_shortcuts", opposite = "trigger.disarm_shortcuts",
		label = "AI profile shortcuts", phase = "armed at the switch-on" },
	{ enabled = true, owner = "trigger", name = "disarm_shortcuts", opposite = "trigger.arm_shortcuts",
		label = "AI profile shortcuts", phase = "disarmed at the switch-off" },
	{ enabled = false, owner = "startup_runtime", name = "arm", opposite = "startup.disarm",
		label = "AI startup runtime", phase = "armed at the switch-on" },
	{ enabled = true, owner = "startup_runtime", name = "disarm", opposite = "startup.arm",
		label = "AI startup runtime", phase = "disarmed at the switch-off" },
}

helpers.describe("AI switch with a missing runtime function", function()
	for _, case in ipairs(CASES) do
		helpers.it("refuses and says so without " .. case.owner .. "." .. case.name, function()
			switch_without(case.enabled, case.owner, case.name, function(world)
				helpers.assert_eq(world.count(case.opposite), 0, "the opposite function never runs")
				helpers.assert_eq(world.logged("error"), {
					case.label .. " cannot be " .. case.phase .. ": the function is missing.",
					"AI runtime only partly " .. case.phase .. ".",
				})
			end)
		end)
	end
end)
