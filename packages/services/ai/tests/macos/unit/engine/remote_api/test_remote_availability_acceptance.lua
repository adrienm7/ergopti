--- tests/unit/ai/engine/remote_api/test_remote_availability_acceptance.lua

--- ==============================================================================
--- MODULE: Remote Availability — What The Caller Is Told At Once
--- DESCRIPTION:
--- A check whose entry cannot be resolved answers missing and reports that it
--- was not accepted; a dispatched one reports that it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote availability acceptance", function()
	helpers.it("refuses a check for an entry without a key", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", ""))
			local missing, calls = Cases.recorder()
			helpers.assert_eq(world.remote.check_availability("m", nil, missing), false)
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("accepts a check it could send", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			helpers.assert_eq(world.remote.check_availability("m"), true)
			helpers.assert_eq(#world.requests, 1)
		end)
	end)

	helpers.it("refuses a check whose transport does not take it", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			for _, client in pairs(world.clients) do client.dispatch = false end
			local cancelled, calls = Cases.recorder()
			local accepted = world.remote.check_availability("m", nil, nil, cancelled)
			helpers.assert_eq({ accepted, #calls }, { false, 1 })
		end)
	end)
end)

return true
