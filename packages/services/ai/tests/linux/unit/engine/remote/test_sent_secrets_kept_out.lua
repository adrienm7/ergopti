--- tests/unit/ai/engine/remote/test_sent_secrets_kept_out.lua

--- ==============================================================================
--- MODULE: A Service That Repeats What It Was Sent
--- DESCRIPTION:
--- A provider or a token service may quote the key it refuses. The key reaches
--- neither the log nor the reason handed to the page; the rest of the sentence
--- stays, so the refusal is still explained.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local KEY = "FAKE%KEY/1234567890"
local MESSAGES = { { role = "user", content = "u" } }
local SENTENCE = "Provided key %s could not be found"

--- Checks that one reason and the whole log explain the refusal without a secret.
--- @param world table
--- @param reason string
--- @param secret string
local function explained_without(world, reason, secret)
	helpers.assert_contains(reason, "Provided key <secret> could not be found")
	for _, spelling in ipairs({ secret, (require("core.text.engine.utils_core").percent_encode(secret)), secret:sub(1, 10) }) do
		helpers.assert_nil(reason:find(spelling, 1, true), "the reason holds the key")
		helpers.assert_nil(table.concat(world.logs, "\n"):find(spelling, 1, true), "the log holds the key")
	end
end

--- The refusal of a service that repeats a secret.
--- @param secret string
--- @param status integer|nil
--- @return table result
local function refusal(secret, status)
	return { ok = false, status = status or 401,
		error_body = Json.encode({ error = { message = SENTENCE:format(secret) } }) }
end

helpers.describe("a service that repeats the secret it was sent", function()
	helpers.it("a refused token exchange keeps the key out", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.chat({ id = "w", provider = "watsonx", token = KEY, model = "m",
				base_url = "https://us-south.ml.cloud.ibm.com/ml/v1" }, nil, MESSAGES, nil, nil, on_done)
			while #world.deferred > 0 do table.remove(world.deferred, 1)() end
			world.posts[1].callback({ ok = false, status = 400, error_body = Json.encode({ errorMessage = SENTENCE:format(KEY) }) })
			explained_without(world, done[1][2], KEY)
			helpers.assert_true(World.logged(world, "error", "could not be found"), "the log explains the refusal")
		end)
	end)

	helpers.it("a refused request with an access token keeps the token out", function()
		World.run(function(remote, world)
			local token = "FAKEaccess.token-0987654321"
			local on_done, done = World.sink()
			remote.chat({ id = "w", provider = "watsonx", token = KEY, model = "m",
				base_url = "https://us-south.ml.cloud.ibm.com/ml/v1" }, nil, MESSAGES, nil, nil, on_done)
			while #world.deferred > 0 do table.remove(world.deferred, 1)() end
			World.answer(world.posts[1], { access_token = token, expires_in = 3600 })
			world.posts[2].callback(refusal(token))
			explained_without(world, done[1][2], token)
		end)
	end)

	for _, provider in ipairs({ "openai", "anthropic", "gemini", "backboard" }) do
		helpers.it("a refused chat of " .. provider .. " keeps the key out", function()
			World.run(function(remote, world)
				local on_done, done = World.sink()
				remote.chat({ id = "e", provider = provider, token = KEY }, nil, MESSAGES, nil, nil, on_done)
				world.posts[1].callback(refusal(KEY))
				explained_without(world, done[1][2], KEY)
				helpers.assert_contains(done[1][2], "HTTP 401")
			end)
		end)
	end

	helpers.it("a refused decision keeps the key out", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.decide({ id = "t", provider = "typesafe", token = KEY }, "state", { q = { type = "boolean" } }, on_done)
			world.posts[1].callback(refusal(KEY))
			explained_without(world, done[1][2], KEY)
		end)
	end)

	helpers.it("a transport error that quotes the address keeps the key out", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.chat({ id = "g", provider = "gemini", token = KEY }, nil, MESSAGES, nil, nil, on_done)
			world.posts[1].callback({ ok = false, status = 0, error = "bad URL " .. world.posts[1].url })
			helpers.assert_contains(done[1][2], "?key=<secret>")
		end)
	end)
end)

helpers.describe("a service that repeats the secret of a screen reading", function()
	helpers.it("the reason of a refused screenshot keeps the key out", function()
		World.run(function(remote, world)
			local Vision = helpers.load_module("ai.engine.prediction.vision_request")
			local target = assert(remote.endpoint({ id = "o", provider = "openai", token = KEY }, "gpt-4o-mini"))
			local on_done, done = World.sink()
			Vision.send(target, { messages = {} }, on_done)
			world.posts[1].callback(refusal(KEY))
			explained_without(world, done[1][2], KEY)
		end)
	end)
end)
