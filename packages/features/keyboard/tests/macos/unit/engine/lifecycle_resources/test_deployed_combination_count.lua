--- tests/unit/keyboard/engine/lifecycle_resources/test_deployed_combination_count.lua

--- ==============================================================================
--- MODULE: Deployed Combination Count
--- DESCRIPTION:
--- The boot and each deployment write how many key combinations are bound. A
--- combination the user never set is not one of them, or a report from a Mac
--- shows bindings that do not exist.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

helpers.describe("the count of the deployed key combinations", function()
	helpers.it("holds only the combinations that do something", function()
		local none = { tap = "none", hold = "none", combo = "none" }
		local cases = {
			{ "never set", nil, 0 },
			{ "emptied", none, 0 },
			{ "without a slot", {}, 0 },
			{ "with a tap", { tap = "escape" }, 1 },
			{ "with a hold", { tap = "none", hold = "cmd" }, 1 },
			{ "with a chord", { combo = "copy" }, 1 },
		}
		for _, case in ipairs(cases) do
			fixture.with_running(function(world)
				world.answer("config.load_mod_combos", { { id = "pair" } })
				world.settings.mod_combos_config = { pair = case[2] }
			end, function(engine, world)
				local boot = world.logged("success", case[3] .. " combo")
				helpers.assert_eq(boot, 1, "the boot counts a combination " .. case[1])
				world.forget()
				fixture.activate(engine, world)
				helpers.assert_eq(world.logged("success", "regenerated: " .. case[3] .. " combo"), 1, case[1])
			end)
		end
	end)
end)
