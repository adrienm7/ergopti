--- tests/unit/ai/engine/settings/entries/test_api_token_store_environment_lost.lua

--- ==============================================================================
--- MODULE: API Token Store, An Environment That Is Gone
--- DESCRIPTION:
--- The background store needs the daemon's environment to hand the key over. When
--- the library that reads it is lost after the key got its revision, no child is
--- started and the caller is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.token_store_world")

helpers.describe("api_token_store: an environment that is gone", function()
	helpers.it("starts no child and tells the caller", function()
		local world, calls, answers = World.new_world(), {}, {}
		local random = world.uv.random
		-- A module that returned nothing loads as true.
		world.uv.random = function(size) package.loaded["luv"] = true; return random(size) end
		World.with_store(world, function(store)
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			store.store_async("entry", "csk-CANARY", 1234, function(...) answers[#answers + 1] = { ... } end)
		end)
		helpers.assert_eq(#calls, 0)
		helpers.assert_eq(answers, { { nil, "the process environment is unreadable" } })
	end)
end)
