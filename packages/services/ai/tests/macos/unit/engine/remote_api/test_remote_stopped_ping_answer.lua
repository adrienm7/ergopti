--- tests/unit/ai/engine/remote_api/test_remote_stopped_ping_answer.lua

--- ==============================================================================
--- MODULE: Remote Warmup, The Answer Of A Stopped Ping (macOS)
--- DESCRIPTION:
--- A warmup that was stopped or paused never speaks for the one started after
--- it: its late answer leaves the backend not ready until the newer ping is
--- answered itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local MODELS = '{"data":[]}'

helpers.describe("remote warmup: the late answer of an earlier ping", function()
	for _, ending in ipairs({ "stop_warmup", "pause_warmup" }) do
		helpers.it("does not make the next warmup ready after " .. ending, function()
			World.with(nil, function(world)
				world.select(Cases.entry("a"))
				world.remote.warmup("m")
				local earlier = world.last()
				helpers.assert_eq(world.remote[ending](), true)
				world.remote.warmup("m")
				world.reply(earlier, 200, MODELS)
				helpers.assert_eq(world.remote.is_ready(), false)
				world.reply(world.last(), 200, MODELS)
				helpers.assert_eq(world.remote.is_ready(), true)
			end)
		end)
	end

	helpers.it("logs no refusal for a good answer to a backend already ready", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			world.remote.warmup("m")
			local ping = world.last()
			world.reply(ping, 200, MODELS)
			helpers.assert_eq(world.remote.is_ready(), true)
			world.reply(ping, 200, MODELS)
			helpers.assert_eq(world.logged("warn", "invalid models response"), 0)
		end)
	end)
end)

return true
