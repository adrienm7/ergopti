--- tests/unit/ai/engine/remote_api/test_bug_remote_resume_twice.lua

--- ==============================================================================
--- MODULE: A Repeated Remote Resume Keeps The Warmup (macOS)
--- DESCRIPTION:
--- A second resume_warmup() while the first still reads its Keychain key
--- cancels that read, so it must start the probe again: otherwise it answers
--- true, sends nothing and no readiness read recovers the warmup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

helpers.describe("remote warmup: resumed twice before its key arrived", function()
	helpers.it("still probes the provider", function()
		World.with(nil, function(world)
			world.select({ id = "a", provider = "openai", token = "keychain:a", model = "m" })
			world.remote.warmup("m")
			world.remote.pause_warmup()
			helpers.assert_eq(world.remote.resume_warmup(), true)
			helpers.assert_eq(world.remote.resume_warmup(), true)
			world.remote.is_ready()
			world.tick()
			for _, read in ipairs(world.reads) do read.done(true, "clear") end
			helpers.assert_eq(#world.requests, 1, "an accepted resume must reach the provider")
		end)
	end)
end)
