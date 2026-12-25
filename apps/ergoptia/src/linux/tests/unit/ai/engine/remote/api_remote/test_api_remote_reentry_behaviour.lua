--- tests/unit/ai/engine/remote/api_remote/test_api_remote_reentry_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Requests Under Re-entrant Callbacks
--- DESCRIPTION:
--- A cancellation or an authorization check can start another request before
--- it returns. The newer request then owns the transport, and a caller whose
--- authorization ever said no hears nothing and sends nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "user", content = "u" } }
local OPENAI = { provider = "openai", model = "gpt-4o-mini", token = "k" }
local BACKBOARD = { provider = "backboard", token = "bk" }
local JEV = { provider = "typesafe", token = "jk" }
local WATSONX = { provider = "watsonx", token = "ibm-key", model = "ibm/granite",
	base_url = "https://us-south.ml.cloud.ibm.com/ml/gateway/v1" }
local QUESTIONS = { ok = { type = "noul" } }
local ANSWERS = {
	chat = { ok = true, status = 200, body = '{"choices":[{"message":{"content":"ok"}}]}' },
	assistant = { ok = true, status = 200, body = '{"assistant_id":"a","content":"ok"}' },
	decide = { ok = true, status = 200, body = '{"answers":{"ok":1}}' },
}

--- A callback that counts its calls and keeps the last arguments.
--- @return function, table
local function sink()
	local calls = { n = 0 }
	return function(...) calls.n, calls.last = calls.n + 1, { ... } end, calls
end

--- Runs one request under an authorization that turns false after n checks, and
--- reports what it still did afterwards.
--- @param n integer
--- @param start function start(remote, on_done, admission)
--- @param result table The answer given to every post.
--- @return boolean refused, integer posts_after_refusal, integer done_calls
local function withdraw_after(n, start, result)
	local refused, at_refusal, posts, done_calls = false, 0, 0, 0
	World.run(function(remote, world)
		local left = n
		local function admission()
			left = left - 1
			if left >= 0 then return true end
			if not refused then refused, at_refusal = true, #world.posts end
			return false
		end
		local on_done, done = sink()
		start(remote, on_done, admission)
		local index = 1
		while world.posts[index] do
			world.posts[index].callback(result)
			index = index + 1
		end
		posts, done_calls = #world.posts, done.n
	end)
	return refused, refused and posts - at_refusal or 0, done_calls
end

helpers.describe("api_remote re-entry: authorization withdrawn at every step", function()

	local starts = {
		chat = { function(remote, on_done, admission)
			remote.chat(OPENAI, nil, MESSAGES, { authorized = admission }, nil, on_done)
		end, ANSWERS.chat },
		backboard = { function(remote, on_done, admission)
			remote.chat(BACKBOARD, nil, MESSAGES, { authorized = admission }, nil, on_done)
		end, ANSWERS.assistant },
		decide = { function(remote, on_done, admission)
			remote.decide(JEV, "s", QUESTIONS, on_done, admission)
		end, ANSWERS.decide },
	}

	for name, case in pairs(starts) do
		helpers.it("sends and reports nothing after a refusal during " .. name, function()
			local delivered = false
			for n = 0, 25 do
				local refused, after, done = withdraw_after(n, case[1], case[2])
				if refused then
					helpers.assert_eq(after, 0, name .. " posted after refusal " .. n)
					helpers.assert_eq(done, 0, name .. " answered after refusal " .. n)
				else
					helpers.assert_eq(done, 1, name .. " answers when never refused")
					delivered = true
				end
			end
			helpers.assert_true(delivered)
		end)
	end

	helpers.it("answers false for a test refused at any point before it sends", function()
		for n = 0, 8 do
			World.run(function(remote, world)
				local left = n
				local sent = remote.test(OPENAI, sink(), function()
					left = left - 1
					return left >= 0
				end)
				helpers.assert_eq(sent, #world.posts == 1, "test refused after " .. n)
			end)
		end
	end)

end)

helpers.describe("api_remote re-entry: a newer request started from inside", function()

	helpers.it("leaves the successor started during a cancellation in charge", function()
		World.run(function(remote, world)
			local first, first_calls = sink()
			local outer, outer_calls = sink()
			local inner, inner_calls = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, first)
			world.on_cancel = function()
				world.on_cancel = nil
				remote.chat(OPENAI, nil, MESSAGES, nil, nil, inner)
			end
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, nil, nil, outer), false)
			helpers.assert_eq(#world.posts, 2)
			world.posts[2].callback(ANSWERS.chat)
			helpers.assert_eq(inner_calls.n, 1)
			helpers.assert_eq(first_calls.n + outer_calls.n, 0)
		end)
	end)

	helpers.it("keeps the successor started while cancel() is running", function()
		World.run(function(remote, world)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, (sink()))
			local inner, inner_calls = sink()
			world.on_cancel = function()
				world.on_cancel = nil
				remote.chat(OPENAI, nil, MESSAGES, nil, nil, inner)
			end
			remote.cancel()
			helpers.assert_eq(remote.is_active(), true)
			world.posts[2].callback(ANSWERS.chat)
			helpers.assert_eq(inner_calls.n, 1)
		end)
	end)

	helpers.it("refuses a test whose authorization itself started a request", function()
		World.run(function(remote, world)
			local started = false
			local sent = remote.test(OPENAI, sink(), function()
				if not started then
					started = true
					remote.chat(OPENAI, nil, MESSAGES, nil, nil, (sink()))
				end
				return true
			end)
			helpers.assert_eq(sent, false)
			helpers.assert_eq(#world.posts, 1)
		end)
	end)

	helpers.it("never resends a refused field for a cancelled request", function()
		World.run(function(remote, world)
			remote.chat({ provider = "openai", model = "gpt-oss-20b", token = "k" }, nil, MESSAGES, nil, nil, (sink()))
			remote.cancel()
			world.posts[1].callback({ ok = false, status = 400,
				error_body = '{"message":"reasoning_effort is not supported"}' })
			helpers.assert_eq(#world.posts, 1)
		end)
	end)

end)

helpers.describe("api_remote re-entry: replies, keys and resets", function()

	helpers.it("delivers a one-letter reply", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			world.posts[1].callback({ ok = true, body = '{"choices":[{"message":{"content":"x"}}]}' })
			helpers.assert_eq(done.last[1], "x")
		end)
	end)

	helpers.it("gives a waiting chat the plain reason of an exchange that answered 200", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.chat(WATSONX, nil, MESSAGES, nil, nil, on_done)
			world.posts[1].callback({ ok = true, status = 200, body = "{}" })
			helpers.assert_eq(done.n, 1)
			helpers.assert_eq(done.last[1], "")
			helpers.assert_eq(done.last[2]:match("^HTTP"), nil)
		end)
	end)

	helpers.it("logs a waiter that raises and keeps the exchange alive", function()
		World.run(function(remote, world)
			remote.prepare_access(WATSONX, function() error("boom") end)
			world.posts[1].callback({ ok = false, status = 401 })
			helpers.assert_true(World.logged(world, "error", "Access token waiter failed."))
		end)
	end)

	helpers.it("times a refused exchange of a key test and stays silent once withdrawn", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.test(WATSONX, on_done)
			world.now = world.now + 3
			world.posts[1].callback({ ok = false, status = 401 })
			helpers.assert_eq(done.last[1], false)
			helpers.assert_eq(done.last[3], 3000)
			remote._reset_for_test(world.refused_file)
			local allowed, silent = true, {}
			remote.test(WATSONX, function() silent[#silent + 1] = true end, function() return allowed end)
			helpers.assert_eq(#world.posts, 2, "the reset forgets the refused exchange")
			allowed = false
			world.posts[2].callback({ ok = false, status = 401 })
			helpers.assert_eq(#silent, 0)
		end)
	end)

	helpers.it("answers false when the probe of a fresh token cannot be sent", function()
		World.run(function(remote, world)
			local auth = remote.provider("watsonx").auth
			remote.prewarm_access(WATSONX)
			world.posts[1].callback({ ok = true, status = 200,
				body = Json.encode({ [auth.token_field] = "t", [auth.expires_field] = 3600 }) })
			world.refuse = "post"
			helpers.assert_eq(remote.test(WATSONX, (sink())), false)
		end)
	end)

	helpers.it("ignores a model that is not text when routing System 1", function()
		World.run(function(remote)
			helpers.assert_eq(remote.is_decision_entry({ provider = "backboard", model = 5 }), false)
		end)
	end)

	helpers.it("schedules no capability fetch for an entry without a key", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.refresh_capabilities({ provider = "anthropic", token = "" }), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

end)

helpers.describe("api_remote re-entry: replies, keys and resets (2)", function()

	helpers.it("keeps the refusals in the driver's state folder by default", function()
		local name = "settings.engine.paths"
		local previous, asked = package.loaded[name], {}
		package.loaded[name] = { state = function(file) asked[#asked + 1] = file; return "/nonexistent/" .. file end }
		local ok, err = pcall(World.run, function(remote)
			remote._reset_for_test(nil)
			remote.complete_body("openai", "gpt-oss-20b", {})
		end)
		package.loaded[name] = previous
		if not ok then error(err, 0) end
		helpers.assert_eq(asked[1], "llm_thinking_refused.json")
	end)

end)
