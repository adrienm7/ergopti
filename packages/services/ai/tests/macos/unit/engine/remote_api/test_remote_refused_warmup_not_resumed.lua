--- tests/unit/ai/engine/remote_api/test_remote_refused_warmup_not_resumed.lua

--- ==============================================================================
--- MODULE: Remote Warmup, Nothing To Bring Back (macOS)
--- DESCRIPTION:
--- A pause brings back only a warmup it interrupted: not one that was refused
--- over a Keychain read that will not stop, nor one that never started.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

--- Pauses then resumes, and counts what that sent or read.
local function pause_and_resume(world)
	local before = #world.requests + #world.reads
	helpers.assert_eq(world.remote.pause_warmup(), true)
	helpers.assert_eq(world.remote.resume_warmup(), true)
	world.remote.is_ready()
	world.tick()
	return #world.requests + #world.reads - before
end

helpers.describe("remote warmup: a pause with nothing to bring back", function()
	for _, case in ipairs({ { "after a ping that left", true }, { "as the first warmup", false } }) do
		helpers.it("resumes no warmup refused over a read that will not stop, " .. case[1], function()
			World.with(nil, function(world)
				local remote = world.remote
				world.select(Cases.entry("a", "keychain:a"))
				if case[2] then
					remote.warmup("m")
					world.reads[1].done(true, "clear")
					helpers.assert_eq(#world.requests, 1)
					helpers.assert_eq(remote.resume_warmup(), true)
				end
				Cases.resolve(world)
				world.read_cancel = false
				helpers.assert_eq(remote.resume_warmup(), false)
				helpers.assert_eq(remote.warmup("m"), false)
				world.read_cancel = true
				helpers.assert_eq(pause_and_resume(world), 0)
			end)
		end)
	end

	helpers.it("resumes nothing, however often it pauses, when no warmup ran", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			world.remote.warmup("m")
			world.reply(world.last(), 200, '{"data":[]}')
			for _ = 1, 3 do helpers.assert_eq(pause_and_resume(world), 0) end
		end)
	end)
end)

return true
