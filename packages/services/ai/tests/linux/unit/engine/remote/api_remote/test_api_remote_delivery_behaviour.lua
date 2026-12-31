--- tests/unit/ai/engine/remote/api_remote/test_api_remote_delivery_behaviour.lua

--- ==============================================================================
--- MODULE: What A Chat Hands Over And When
--- DESCRIPTION:
--- Any word is delivered as it came, with a warning when it was slow; a withdrawn chat neither tries again nor logs, and an answer that comes
--- before the post returns is no fault.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { id = "o", provider = "openai", model = "gpt-4o-mini", token = "k" }
local BACKBOARD = { id = "b", provider = "backboard", token = "bk", model = "openai/gpt-4o-mini" }

--- @param text string
--- @return table reply
local function reply(text) return { choices = { { message = { content = text } } } } end

--- An authorization allowed for a number of checks, then refused.
--- @return function admission, function allow allow(count)
local function counted()
	local left = math.huge
	return function() left = left - 1; return left >= 0 end, function(count) left = count end
end

helpers.describe("api_remote delivery: the text", function()

	helpers.it("delivers any word as it came", function()
		World.run(function(remote, world)
			for index, word in ipairs({ "mutated", "0", "nil" }) do
				local on_done, done = World.sink()
				remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
				World.answer(world.posts[index], reply(word))
				helpers.assert_eq(done[1][1], word)
				helpers.assert_nil(done[1][2])
			end
		end)
	end)

	helpers.it("streams to a function only", function()
		World.run(function(remote, world)
			local calls = 0
			local on_done, done = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, setmetatable({}, { __call = function() calls = calls + 1 end }), on_done)
			World.answer(world.posts[1], reply("Bonjour"))
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(done[1][1], "Bonjour")
		end)
	end)

	helpers.it("warns about a slow reply, and only then", function()
		World.run(function(remote, world)
			local budget = require("core.timing.engine.timings").ms("budgets", "llm_remote_request_ms")
			remote.chat(OPENAI, nil, MESSAGES)
			World.answer(world.posts[1], reply("a"))
			helpers.assert_eq(World.logged(world, "warn", "llm.remote"), false)
			remote.chat(OPENAI, nil, MESSAGES)
			world.now = world.now + budget / 1000 + 1
			World.answer(world.posts[2], reply("b"))
			helpers.assert_true(World.logged(world, "warn", "llm.remote"))
		end)
	end)

end)

helpers.describe("api_remote delivery: a failure", function()

	helpers.it("names itself when a receipt cannot be classified", function()
		World.run(function(remote, world)
			local unreadable = setmetatable({ held = true }, { __index = function() error("no receipt") end })
			remote.chat(OPENAI, nil, MESSAGES)
			world.posts[1].callback({ ok = false, status = 0, error = "x", failure_receipt = unreadable })
			helpers.assert_true(World.logged(world, "error", "The remote API failure receipt could not be classified"))
		end)
	end)

	helpers.it("hands over no receipt when a decision failed without one", function()
		World.run(function(remote, world)
			local on_done, done = World.sink()
			remote.decide({ id = "t", provider = "typesafe", token = "k" }, "s", { q = { type = "boolean" } }, on_done)
			world.posts[1].callback({ ok = false, status = 500 })
			helpers.assert_eq(done[1].n, 2)
		end)
	end)

	helpers.it("tries no refused field again for a withdrawn chat", function()
		World.run(function(remote, world)
			local admission, allow = counted()
			remote.chat({ provider = "openai", model = "gpt-oss-20b", token = "k" }, nil, MESSAGES,
				{ authorized = admission })
			allow(0)
			local lines = #world.logs
			world.posts[1].callback({ ok = false, status = 400,
				error_body = '{"error":{"message":"Unsupported parameter: reasoning_effort"}}' })
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(#world.logs, lines)
		end)
	end)

	helpers.it("logs no reply of a chat withdrawn while it is read", function()
		World.run(function(remote, world)
			local admission, allow = counted()
			local on_done, done = World.sink()
			remote.chat(OPENAI, nil, MESSAGES, { authorized = admission }, nil, on_done)
			allow(1)
			local lines = #world.logs
			World.answer(world.posts[1], reply("Bonjour"))
			helpers.assert_eq(#world.logs, lines)
			helpers.assert_eq(#done, 0)
		end)
	end)

end)

helpers.describe("api_remote delivery: Backboard", function()

	helpers.it("says a chat answered inside its own post is no longer running", function()
		World.run(function(remote, world)
			world.on_request = function(_, request)
				World.answer(request, #world.posts == 1 and { assistant_id = "a" } or { content = "Bonjour" })
			end
			local on_done, done = World.sink()
			helpers.assert_eq(remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(done[1][1], "Bonjour")
		end)
	end)

end)
