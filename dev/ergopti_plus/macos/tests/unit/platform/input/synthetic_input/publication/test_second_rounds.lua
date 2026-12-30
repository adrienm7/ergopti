--- tests/unit/platform/input/synthetic_input/publication/test_second_rounds.lua

--- ==============================================================================
--- MODULE: Synthetic Input Second Rounds
--- DESCRIPTION:
--- What a first ordered action, a first refusal or a first replay leaves behind
--- must not reach the next one: no key is lost, and nothing is reported twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("tests.support.platform.synthetic_input_publication_fixture")

helpers.describe("keys typed behind one ordered action after another", function()
	helpers.it("are all replayed, in every round", function()
		Publication.with_world(nil, function(world)
			local dropped = 0
			world.integrity.report_drop = function() dropped = dropped + 1 end
			for round, key in ipairs({ "k", "l", "m" }) do
				world.api.defer_consumed_input_action("round", function() end)
				local fence = world.api.claim_physical_fence(world:key(key, true, 40 + round))
				helpers.assert_eq(fence ~= nil and fence.consume_original, true, key .. " waits behind the action")
				world:settle()
			end
			helpers.assert_eq(world:posted(), "k:down l:down m:down")
			helpers.assert_eq(dropped, 0, "a key that was posted is not reported as lost")
			world:assert_quiet("three rounds")
		end)
	end)
end)

helpers.describe("an owner whose timer refuses to stop", function()
	helpers.it("is reported once, however often it is asked", function()
		Publication.with_world({ timer_stop_failures = 50 }, function(world)
			local owner = world:reserved()
			world.api.cancel_reserved_successor(owner)
			for _ = 1, 3 do world.api.cancel_reserved_successor(owner) end
			for _ = 1, 6 do world:tick(world.api.PERIODIC_OWNER_TICK_SEC) end
			world:tick(0)
			helpers.assert_eq(world:logged("error", "cleanup remains pending"), 1)
		end)
	end)
end)
