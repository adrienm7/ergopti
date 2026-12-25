--- tests/unit/ai/engine/remote/api_remote/test_api_remote_lifecycle_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Request Ownership Under Withdrawal
--- DESCRIPTION:
--- A caller can withdraw its authorization, cancel or supersede a request at
--- any step: nothing more is sent for it, it hears nothing, and the newer
--- lifetime stays. Also the injected inference client and the test reset.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "user", content = "USER" } }
local OPENAI = { provider = "openai", model = "gpt-4o-mini", token = "k" }
local BACKBOARD = { provider = "backboard", token = "bk" }
local JEV = { provider = "typesafe", token = "jk" }
local QUESTIONS = { ok = { type = "noul" } }
local REPLY = { ok = true, status = 200, body = '{"choices":[{"message":{"content":"ok"}}]}' }

--- A callback that records every call.
--- @return function, table
local function sink()
	local calls = {}
	return function(...) calls[#calls + 1] = { ... } end, calls
end

--- An authorization that says yes a fixed number of times, then no.
--- @param times integer
--- @return function
local function yes(times)
	local left = times
	return function()
		left = left - 1
		return left >= 0
	end
end

helpers.describe("api_remote lifecycle: withdrawn authorization", function()

	helpers.it("leaves a running request alone when its successor is not authorized", function()
		World.run(function(remote, world)
			local first, first_calls = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, first)
			remote.chat(OPENAI, nil, MESSAGES, { authorized = yes(0) }, nil, sink())
			helpers.assert_eq(#world.cancels, 0)
			world.posts[1].callback(REPLY)
			helpers.assert_eq(#first_calls, 1)
		end)
	end)

	helpers.it("sends nothing when authorization ends while the previous request is cancelled", function()
		World.run(function(remote, world)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, sink())
			local second = sink()
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, { authorized = yes(1) }, nil, second), false)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_eq(#world.posts, 1)
		end)
	end)

	helpers.it("never posts nor answers for decide and test at any later withdrawal", function()
		for times = 0, 3 do
			World.run(function(remote, world)
				local on_done, done = sink()
				remote.test(OPENAI, on_done, yes(times))
				for _, post in ipairs(world.posts) do post.callback(REPLY) end
				helpers.assert_eq(#done, 0, "test withdrawn after " .. times)
				remote.decide(JEV, "s", QUESTIONS, on_done, yes(times))
				for index = 1, #world.posts do
					world.posts[index].callback({ ok = true, body = '{"answers":{"a":1}}' })
				end
				helpers.assert_eq(#done, 0, "decide withdrawn after " .. times)
			end)
		end
	end)

	helpers.it("decide refuses an unauthorized caller without a request", function()
		World.run(function(remote, world)
			helpers.assert_eq(remote.decide(JEV, "s", QUESTIONS, sink(), yes(0)), false)
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

	helpers.it("sends no Backboard message once the assistant answer comes too late", function()
		World.run(function(remote, world)
			local allowed = true
			local on_done, done = sink()
			remote.chat(BACKBOARD, nil, MESSAGES, { authorized = function() return allowed end }, nil, on_done)
			allowed = false
			world.posts[1].callback({ ok = true, body = '{"assistant_id":"a"}' })
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(#done, 0)
			remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done)
			remote.cancel()
			world.posts[2].callback({ ok = true, body = '{"assistant_id":"b"}' })
			helpers.assert_eq(#world.posts, 2, "a cancelled creation sends no message")
			world.posts[2].callback({ ok = false, status = 500 })
			helpers.assert_eq(#done, 0)
		end)
	end)

end)

helpers.describe("api_remote lifecycle: return values and refusals", function()

	helpers.it("returns true when the answer arrives inside the post itself", function()
		World.run(function(remote, world)
			world.on_request = function(_, request) request.callback(REPLY) end
			local on_done, done = sink()
			helpers.assert_eq(remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done), true)
			helpers.assert_eq(done[1][1], "ok")
		end)
	end)

	helpers.it("answers false for a Backboard chat or decision that cannot be sent", function()
		World.run(function(remote, world)
			world.refuse = "post"
			local on_done, done = sink()
			helpers.assert_eq(remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(done[1][2], "the Backboard assistant could not be created: HTTP transport unavailable")
			helpers.assert_eq(remote.decide({ provider = "backboard", model = "typesafe/jev", token = "bk" },
				"s", QUESTIONS, on_done), false)
			helpers.assert_eq(remote.decide({ provider = "backboard", model = "bare", token = "bk" },
				"s", QUESTIONS, on_done), false)
			helpers.assert_eq(done[3][2], "the Backboard model 'bare' names no provider (<llm_provider>/<model_name>)")
			helpers.assert_eq(remote.chat({ provider = "backboard", token = "" }, nil, MESSAGES, nil, nil, on_done), false)
			helpers.assert_eq(done[4][2], "the API key is missing or invalid")
		end)
	end)

	helpers.it("starts no exchange while a refused cancellation keeps the previous one", function()
		World.run(function(remote, world)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, sink())
			world.cancel_result = false
			helpers.assert_eq(remote.decide(JEV, "s", QUESTIONS, (sink())), false)
			helpers.assert_eq(remote.models({ provider = "openai", token = "k" }, sink()), false)
			helpers.assert_eq(#world.posts + #world.gets, 1)
		end)
	end)

	helpers.it("treats a result that is no table as a transport failure", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			world.posts[1].callback(nil)
			helpers.assert_eq(done[1][2], "transport failed")
			local states = {}
			remote.list_models(OPENAI, function(state) states[#states + 1] = state end)
			world.gets[1].callback(nil)
			helpers.assert_eq(states[1].state, "failed")
			helpers.assert_eq(states[1].reason, "unavailable")
		end)
	end)

	helpers.it("names a single key and posts decisions with the request timeout", function()
		World.run(function(remote, world)
			local on_done, done = sink()
			remote.decide(JEV, "s", QUESTIONS, on_done)
			local options = world.posts[1].options
			helpers.assert_eq(options.timeout_ms,
				require("core.timing.engine.timings").sec("llm", "request_timeout_ms") * 1000)
			helpers.assert_eq(options.failure_log_level, "info")
			world.posts[1].callback({ ok = true, body = '{"zebra":1}' })
			helpers.assert_eq(done[1][2], "the answer holds no answers (keys: zebra)")
		end)
	end)

	helpers.it("accepts a missing completion callback without raising", function()
		World.run(function(remote, world)
			remote.chat(OPENAI, nil, MESSAGES)
			world.posts[1].callback(REPLY)
			helpers.assert_eq(World.logged(world, "error", "Terminal callback raised"), false)
			helpers.assert_eq(remote.is_active(), false)
		end)
	end)

end)

helpers.describe("api_remote lifecycle: listings, inference client and reset", function()

	helpers.it("drops a cancelled local listing and refuses any changed identity field", function()
		World.run(function(remote, world)
			local base = { id = "l", provider = "openai_compat", base_url = "http://127.0.0.1:1/v1", token = "", model = "m" }
			local on_done, done = sink()
			for _, key in ipairs({ "id", "provider", "base_url", "token", "model" }) do
				local entry = {}
				for name, value in pairs(base) do entry[name] = value end
				remote.models(entry, on_done)
				entry[key] = "openai"
				world.gets[#world.gets].callback({ ok = true, status = 200, body = '{"data":[]}' })
				helpers.assert_eq(done[#done][2], "identity_changed", key)
			end
			remote.models(base, on_done)
			remote.cancel()
			world.gets[#world.gets].callback({ ok = true, status = 200, body = '{"data":[]}' })
			helpers.assert_eq(#done, 5)
		end)
	end)

	helpers.it("posts and cancels inference through an injected client until it is removed", function()
		World.run(function(remote, world)
			local sent, cancelled = {}, {}
			remote.set_inference_client({
				post = function(url) sent[#sent + 1] = url; return true end,
				cancel = function(owner) cancelled[#cancelled + 1] = owner; return true end,
			})
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, sink())
			remote.cancel()
			remote.decide(JEV, "s", QUESTIONS, (sink()))
			helpers.assert_eq(#sent, 2)
			helpers.assert_eq(cancelled[1], "llm_remote")
			helpers.assert_eq(#world.posts + #world.cancels, 0)
			remote.cancel()
			remote.set_inference_client(nil)
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, sink())
			helpers.assert_eq(#world.posts, 1)
			local ok, err = pcall(remote.set_inference_client, { post = function() end })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("HttpClient lacks: cancel", 1, true) ~= nil)
		end)
	end)

	helpers.it("the reset forgets assistants, capabilities and the running requests", function()
		World.run(function(remote, world)
			remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, sink())
			world.posts[1].callback({ ok = true, body = '{"assistant_id":"a"}' })
			remote.refresh_capabilities({ provider = "anthropic", token = "k" })
			remote._reset_for_test(world.refused_file)
			helpers.assert_eq(remote.is_active(), false)
			helpers.assert_eq(next(remote._capabilities_for_test()), nil)
			remote.chat(BACKBOARD, nil, MESSAGES, nil, nil, sink())
			helpers.assert_eq(world.posts[#world.posts].url, "https://app.backboard.io/api/assistants")
		end)
	end)

	helpers.it("keeps a capability fetch pending until it answers, on the next tick", function()
		World.run(function(remote, world)
			local entry = { provider = "anthropic", token = "k" }
			remote.refresh_capabilities(entry)
			helpers.assert_eq(world.delay, 0)
			world.deferred[1]()
			helpers.assert_eq(remote._capabilities_for_test().anthropic.pending, true)
			world.gets[1].callback(nil)
			helpers.assert_nil(remote._capabilities_for_test().anthropic.pending)
			helpers.assert_eq(remote.refresh_capabilities({ provider = "anthropic", token = "" }), false)
		end)
	end)

end)

helpers.describe("api_remote lifecycle: listings, inference client and reset (2)", function()

	helpers.it("says why a capability answer is unreadable", function()
		World.run(function(remote, world)
			remote.refresh_capabilities({ provider = "anthropic", token = "k" })
			world.deferred[1]()
			world.gets[1].callback({ ok = true, body = "{}" })
			helpers.assert_true(World.logged(world, "warn", "could not be read (unreadable)"))
		end)
	end)

end)

helpers.describe("api_remote lifecycle: model selector and key test edges", function()

	helpers.it("list_models answers true, names the provider and reports an unsupported entry", function()
		World.run(function(remote, world)
			local states = {}
			local function keep(state) states[#states + 1] = state end
			helpers.assert_eq(remote.list_models(OPENAI, keep), true)
			helpers.assert_true(World.logged(world, "info", "provider=openai)"))
			helpers.assert_eq(remote.list_models({ provider = "typesafe", token = "k" }, keep), false)
			helpers.assert_eq(states[1].state, "failed")
			helpers.assert_eq(remote.list_models(nil, keep), false)
			local ok, err = pcall(remote.list_models, OPENAI, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("list_models requires on_done", 1, true) ~= nil)
			remote.list_models(OPENAI, function() error(42) end)
			world.gets[#world.gets].callback({ ok = false, status = 401 })
			helpers.assert_true(World.logged(world, "error", "details withheld"))
		end)
	end)

	helpers.it("reports an invalid provider list without sending", function()
		World.run(function(remote, world)
			remote.test_request_spec = function() return nil end
			local on_done, done = sink()
			helpers.assert_eq(remote.test(OPENAI, on_done), false)
			helpers.assert_eq(done[1][1], false)
			helpers.assert_eq(done[1][2], "the API provider list is invalid")
			helpers.assert_eq(done[1][3], 0)
			helpers.assert_eq(remote.test(OPENAI, on_done, yes(1)), false)
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(#world.posts, 0)
		end)
	end)

	helpers.it("gives the empty reply as the failure of a key test and first value of a failure", function()
		World.run(function(remote, world)
			world.refuse = "post"
			local on_done, done = sink()
			remote.chat(OPENAI, nil, MESSAGES, nil, nil, on_done)
			helpers.assert_eq(done[1][1], "")
			helpers.assert_eq(done[1][2], "HTTP transport unavailable")
		end)
	end)

end)
