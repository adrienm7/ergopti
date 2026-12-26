--- tests/unit/ai/engine/remote_api/test_remote_pause_silences_waiters.lua

--- ==============================================================================
--- MODULE: Remote Pause — Waiting Callers
--- DESCRIPTION:
--- A pause or a resume drops the callers waiting for a Keychain key without
--- answering them: they asked for work the user has just stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote lifecycle and waiting callers", function()
	for _, operation in ipairs({ "pause_warmup", "resume_warmup" }) do
		helpers.it("answers no waiting caller on " .. operation, function()
			World.with(nil, function(world)
				world.select(Cases.entry("a", "keychain:a"))
				local waiter = Cases.resolve(world)
				world.remote[operation]()
				helpers.assert_eq(#waiter.answers, 0)
				world.reads[1].done(true, "late")
				helpers.assert_eq(#waiter.answers, 0)
			end)
		end)
	end
end)

return true
