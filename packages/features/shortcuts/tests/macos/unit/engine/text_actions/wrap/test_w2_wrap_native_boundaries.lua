--- tests/unit/shortcuts/engine/text_actions/wrap/test_w2_wrap_native_boundaries.lua

--- ==============================================================================
--- MODULE: Wrap Selection Native Boundaries
--- DESCRIPTION:
--- A clipboard write that raises is never counted as written, a completion
--- reported twice aborts nothing, and only real functions are called to carry
--- and write the deferred diagnostics.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")
local Wrap = require("tests.unit.shortcuts.engine.text_actions.wrap.r2b_wrap_helpers")

--- A table that answers like a function and counts how often it is called.
local function callable(calls)
	return setmetatable({}, { __call = function() calls.count = calls.count + 1 return true end })
end

helpers.describe("wrap selection: native boundaries", function()
	helpers.it("gives the clipboard back when the write raises true", function()
		World.run(nil, function(world)
			world.plan.set = { function() error(true, 0) end }
			helpers.assert_eq(Wrap.wrap(world), false)
			helpers.assert_eq(#world.pasted, 0)
			Wrap.assert_restored(world)
		end)
	end)

	helpers.it("aborts nothing when a finished paste completes a second time", function()
		World.run(nil, function(world)
			helpers.assert_eq(Wrap.wrap(world), true)
			world.complete("complete")
			world.fire()
			Wrap.assert_restored(world)
			world.transactions[1].on_complete(world.transactions[1], "cancelled")
			world.run_deferred()
			helpers.assert_eq(World.logged(world, "error", "Wrap transaction aborted"), false)
		end)
	end)

	helpers.it("calls no dispatcher that is not a function", function()
		World.run(nil, function(world)
			local calls = { count = 0 }
			require("platform.input.synthetic_input").defer_after_callback = callable(calls)
			helpers.assert_eq(world.text.wrap_selection("", "(", ")"), false)
			helpers.assert_eq(calls.count, 0)
		end)
	end)

	helpers.it("calls no logger level that is not a function", function()
		World.run(nil, function(world)
			local calls = { count = 0 }
			require("core.logger.engine.logger").error = callable(calls)
			helpers.assert_eq(world.text.wrap_selection("", "(", ")"), false)
			helpers.assert_eq(world.run_deferred(), 1)
			helpers.assert_eq(calls.count, 0)
		end)
	end)
end)
