--- tests/unit/ai/engine/remote_api/test_remote_warmup_superseded_resume.lua

--- ==============================================================================
--- MODULE: A Warmup Over A Pending Remote Resume Keeps Its Recovery (macOS)
--- DESCRIPTION:
--- A warmup() made while a resume still reads its Keychain key cancels that
--- read. When the new warmup then fails, the resume is still owed: a readiness
--- read must start it again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

helpers.describe("remote warmup: a warmup over a resume waiting for its key", function()
	helpers.it("leaves the resume recoverable when the new warmup cannot read the key", function()
		World.with(nil, function(world)
			world.select({ id = "a", provider = "openai", token = "keychain:a", model = "m" })
			world.remote.warmup("m")
			world.remote.pause_warmup()
			helpers.assert_eq(world.remote.resume_warmup(), true)
			world.remote.warmup("m")
			world.reads[#world.reads].done(false, nil, "locked")
			local reads = #world.reads
			helpers.assert_eq(world.remote.is_ready(), false)
			world.tick()
			helpers.assert_eq(#world.reads, reads + 1, "the resume reads the key again")
			world.reads[#world.reads].done(true, "clear")
			helpers.assert_eq(#world.requests, 1, "and reaches the provider")
		end)
	end)
end)

return true
