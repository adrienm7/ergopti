--- tests/unit/ai/engine/remote_api/test_remote_key_progress_log.lua

--- ==============================================================================
--- MODULE: Remote Key Progress Log
--- DESCRIPTION:
--- What a request does with a key before it can be sent is traced: a Backboard
--- assistant asked for and created, and a key that waits for its access token.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

helpers.describe("remote key progress log", function()
	helpers.it("traces the Backboard assistant of a key, without the key", function()
		World.with(nil, function(world)
			world.remote.set_entries({ { id = "b", provider = "backboard", token = "secret-key" } })
			world.remote.request_backboard("backboard", { model = "openai/m", system = "sys", text = "hello" },
				function() end, function() end)
			world.reads[#world.reads].done(true, "secret-key")
			helpers.assert_eq(world.logged("info", "Backboard assistant requested for this key -> "), 1)
			world.reply(world.last(), 200, { assistant_id = "one" })
			helpers.assert_eq(world.logged("info", "Backboard assistant created;"), 1)
			helpers.assert_eq(world.logged("info", "secret-key"), 0)
		end)
	end)

	helpers.it("traces an entry that waits for its access token", function()
		World.with(nil, function(world)
			World.add_exchange_provider(world)
			world.remote.set_entries({ { id = "x", provider = "exchange", token = "stored-key" } })
			world.remote.set_active_entry_id("x")
			world.tick()
			helpers.assert_eq(world.logged("debug", "Starting the access-token exchange of API entry 'x'."), 1)
			helpers.assert_eq(world.logged("debug", "API entry 'x' waits for its access token."), 1)
		end)
	end)
end)

return true
