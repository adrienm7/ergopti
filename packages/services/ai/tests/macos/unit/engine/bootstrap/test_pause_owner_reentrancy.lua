--- tests/unit/ai/engine/bootstrap/test_pause_owner_reentrancy.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Pause Owner Re-entrancy
--- DESCRIPTION:
--- The checker's hooks can themselves resume or complete the intent. One timer
--- at most stays armed for it, a completed intent is never replayed, and the
--- log says who the replay was left to.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

helpers.describe("bootstrap pause owner re-entered by its checker", function()
	helpers.it("stops the timer a nested resume armed before arming its own", function()
		World.run(function(controller, world)
			World.committed(controller)
			world.owner.pause()
			world.quiesce = function()
				world.quiesce = true
				helpers.assert_eq(world.owner.resume(), true)
				return true
			end
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(#world.handles, 2)
			helpers.assert_eq(world.cancels, { world.handles[1] })
			world.fire(2)
			helpers.assert_eq(#world.replays, 1)
		end)
	end)

	helpers.it("refuses the resume while that nested timer will not stop", function()
		World.run(function(controller, world)
			World.committed(controller)
			world.owner.pause()
			world.quiesce = function()
				world.quiesce = true
				helpers.assert_eq(world.owner.resume(), true)
				world.cancel_answer = function() return false end
				return true
			end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(#world.handles, 1)
		end)
	end)

	helpers.it("never replays an intent completed while its unobserved timer would not stop", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			world.owner.pause()
			world.observe_answer = function() return false end
			world.cancel_answer = function() return false end
			helpers.assert_eq(world.owner.resume(), false)
			helpers.assert_eq(controller.complete(token), false)
			helpers.assert_eq(controller.is_committed(token), false)
			world.observe_answer, world.cancel_answer = nil, nil
			helpers.assert_eq(world.owner.pause(), true)
			helpers.assert_eq(world.owner.resume(), true)
			helpers.assert_eq(#world.handles, 1, "nothing is staged for it")
			helpers.assert_eq(controller.complete(token), true)
			helpers.assert_not_nil(controller.begin())
		end)
	end)

	helpers.it("says that a refused replay was left to the pause that landed inside it", function()
		World.run(function(controller, world)
			World.committed(controller)
			world.owner.pause()
			world.owner.resume()
			world.replay = function() world.owner.pause(); return false end
			world.fire()
			local said = Fixture.texts(world.records, "debug")
			helpers.assert_contains(said[#said], "Test bootstrap replay left to the newer pause.")
			helpers.assert_eq(World.errors(world), 0)
		end)
	end)
end)
