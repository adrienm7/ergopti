--- tests/unit/ai/engine/bootstrap/test_pause_owner_closed_replay.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Replay Refused By A Closing Script
--- DESCRIPTION:
--- A replay may find the script closed before the pause reaches its owner. The
--- work it had just authorised is then withdrawn, even if the script opens again
--- under the same epoch before that pause arrives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")

helpers.describe("bootstrap pause owner replay refused while the script closes", function()
	helpers.it("withdraws what the replay had authorised", function()
		World.run(function(controller, world)
			local token = World.committed(controller)
			helpers.assert_eq(world.owner.pause(), true)
			world.epoch = 6
			helpers.assert_eq(world.owner.resume(), true)
			local during
			world.replay = function()
				during = controller.capture(token)
				world.pending = true
				return false
			end
			world.fire()
			helpers.assert_not_nil(during)
			world.pending = false
			helpers.assert_eq(controller.is_current(token, during), false)
			helpers.assert_nil(controller.capture(token))
			helpers.assert_eq(world.failures, {}, "nothing failed: the coming resume replays it")
			helpers.assert_eq(controller.is_committed(token), true)
		end)
	end)
end)
