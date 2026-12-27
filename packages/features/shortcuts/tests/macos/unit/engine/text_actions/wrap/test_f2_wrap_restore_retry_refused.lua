--- tests/unit/shortcuts/engine/text_actions/wrap/test_f2_wrap_restore_retry_refused.lua

--- ==============================================================================
--- MODULE: Wrap Selection Refused Restore Retry
--- DESCRIPTION:
--- A clipboard restore fails after the paste and the timer meant to retry it is
--- refused with an error: the retry goes through the deferred callback, so the clipboard comes
--- back without waiting for a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Wrap = require("tests.unit.shortcuts.engine.text_actions.wrap.r2b_wrap_helpers")

helpers.describe("wrap restore: refused retry timer", function()
	helpers.it("restores the clipboard from a deferred callback", function()
		World.run(nil, function(world)
			helpers.assert_eq(Wrap.wrap(world), true)
			world.complete("complete")
			world.plan.restore = { "false" }
			world.plan.after = { "throw" }
			world.fire()
			helpers.assert_eq(#world.armed(), 0)
			helpers.assert_eq(world.clipboard, { [World.PLAIN_UTI] = "(word)" })
			world.run_deferred()
			Wrap.assert_restored(world)
		end)
	end)
end)
