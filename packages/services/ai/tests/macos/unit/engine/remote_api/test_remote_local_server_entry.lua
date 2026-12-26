--- tests/unit/ai/engine/remote_api/test_remote_local_server_entry.lua

--- ==============================================================================
--- MODULE: Remote Local Server Entry
--- DESCRIPTION:
--- Only a local server has a local server entry: a cloud account never answers
--- for one, even when it is the active entry.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote local server entry", function()
	helpers.it("has none for a cloud provider", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			helpers.assert_nil(world.remote.local_server_entry("openai"))
			helpers.assert_nil(world.remote.local_server_entry(7))
		end)
	end)
end)

return true
