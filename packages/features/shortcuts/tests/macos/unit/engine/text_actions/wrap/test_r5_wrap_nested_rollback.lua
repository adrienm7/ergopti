--- tests/unit/shortcuts/engine/text_actions/wrap/test_r5_wrap_nested_rollback.lua

--- ==============================================================================
--- MODULE: Wrap Selection Nested Rollback
--- DESCRIPTION:
--- A refused paste cancels its transaction, whose completion rolls the wrap back
--- before the refusal itself does. With the pasteboard refusing every restore of
--- both rollbacks, a retry must stay armed and give the user's clipboard back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Rollback = require("tests.unit.shortcuts.engine.text_actions.wrap.r2b_wrap_helpers")

-- Each rollback restores once itself, then once more through its recovery
local REFUSALS = { "false", "false", "false", "false" }

helpers.describe("wrap selection — rollback entered twice", function()
	for _, port in ipairs({ "paste", "seal" }) do
		helpers.it("keeps a restore retry armed after the refused " .. port, function()
			World.run(nil, function(world)
				world.plan[port] = { "false" }
				world.plan.restore = { table.unpack(REFUSALS) }

				helpers.assert_eq(Rollback.wrap(world), false)
				helpers.assert_eq(world.calls.restore, #REFUSALS)
				helpers.assert_eq(#world.armed(), 1)

				world.fire()

				Rollback.assert_restored(world)
			end)
		end)
	end
end)
