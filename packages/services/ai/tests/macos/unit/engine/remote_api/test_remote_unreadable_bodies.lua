--- tests/unit/ai/engine/remote_api/test_remote_unreadable_bodies.lua

--- ==============================================================================
--- MODULE: Remote Bodies That Are Not JSON (macOS)
--- DESCRIPTION:
--- A gateway may answer with a word, a page or a cut document where the provider
--- sends JSON. Whatever the text, the caller hears the failure and the log keeps
--- one line saying that the answer could not be decoded; an empty body has
--- nothing to decode and adds no such line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local UNREADABLE = { "mutated", "Bad Gateway", "<html>proxy</html>", '{"error":' }

--- Asks a Backboard question and answers its message.
--- @param status number HTTP status of the message's answer.
--- @param body string Its body.
--- @param callback function Receives (world, heard): what the caller was told.
local function answered(status, body, callback)
	World.with(nil, function(world)
		world.select({ id = "b", provider = "backboard", token = "bb", model = "openai/gpt-6" })
		local heard = {}
		world.remote.request_backboard("backboard", { model = "openai/gpt-6", text = "Hi" },
			function() heard[#heard + 1] = "answer" end, function(reason) heard[#heard + 1] = reason end)
		world.reads[1].done(true, "bb")
		world.reply(world.last(), 200, { assistant_id = "one" })
		world.logs = {}
		world.reply(world.last(), status, body)
		callback(world, heard)
	end)
end

helpers.describe("remote API: an answer that is not JSON", function()
	for _, case in ipairs({
		{ what = "a refusal", status = 502, told = "http_502" },
		{ what = "an accepted answer", status = 200, told = "empty_answer" },
	}) do
		for _, body in ipairs(UNREADABLE) do
			helpers.it("logs that " .. case.what .. " could not be decoded: " .. body, function()
				answered(case.status, body, function(world, heard)
					helpers.assert_eq(heard, { case.told })
					helpers.assert_eq(world.logged("error", "decode() failed"), 1)
				end)
			end)
		end

		helpers.it("has nothing to decode in " .. case.what .. " with an empty body", function()
			answered(case.status, "", function(world, heard)
				helpers.assert_eq(heard, { case.told })
				helpers.assert_eq(world.logged("error", "decode() failed"), 0)
			end)
		end)
	end
end)

return true
