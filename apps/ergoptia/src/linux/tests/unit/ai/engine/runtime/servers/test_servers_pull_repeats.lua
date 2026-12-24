--- tests/unit/ai/engine/runtime/servers/test_servers_pull_repeats.lua

--- ==============================================================================
--- MODULE: Ollama Pull Repeat And Transport Tests
--- DESCRIPTION:
--- Proves the digest and window retries, and the ownership of a transport that is
--- malformed, refused or slow to close.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.support.ai.engine.runtime.model_pull_world")
local run = World.run
local text = World.text
local ORIGIN = World.ORIGIN
local MIB = World.MIB

helpers.describe("Ollama pull repeats", function()
	helpers.it("a digest retry waits for the first transport's close, then starts from nothing", function()
		run(function(_, world)
			world.transport.owned_http.settled = false
			world.start()
			world.frame({ completed = 80, total = 100 })
			world.frame({ status = "success" })
			world.frame(string.rep("x", MIB + 1))
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 1, "the first transport still closes")
			local first = world.transport.owned_http.operations[1]
			first:acknowledge()
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.logged("warn", "pulled once more"), 1)
			world.frame({ completed = 10, total = 100 })
			helpers.assert_eq(world.window.updates[#world.window.updates][2], 10, "the layers start again")
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], true, "the first pull's losses are forgotten")
			world.transport.owned_http.operations[2]:acknowledge()
			helpers.assert_eq(#world.transport.starts, 2, "one retry, dispatched once")
		end)
	end)

	helpers.it("a finished retry leaves nothing to dispatch when its transport closes", function()
		run(function(Download, world)
			world.transport.owned_http.settled = false
			world.start()
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			world.transport.owned_http.operations[1]:acknowledge()
			world.frame({ status = "success" })
			world.done({ ok = true })
			world.transport.owned_http.operations[2]:acknowledge()
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_nil(world.window.retire_calls, "the finished window stays for the user")
		end)
	end)

	helpers.it("the window's retry forgets the failed pull's lines", function()
		run(function(_, world)
			world.start()
			world.frame({ status = "success" })
			world.done({ ok = false })
			world.shown().on_retry()
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[2][2], false, "the old success line does not count")
			world.shown().on_retry()
			world.frame({ error = "boom" })
			world.done({ ok = true })
			world.shown().on_retry()
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[4][2], true, "nor does the old error")
		end)
	end)
end)

helpers.describe("Ollama pull repeats: a closing pull and its consent", function()
	helpers.it("a retry refused while the transport closes leaves the failure as shown", function()
		run(function(Download, world)
			world.transport.owned_http.settled = false
			world.start()
			world.done({ ok = false })
			helpers.assert_eq(Download.retry(), false)
			world.transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 1)
		end)
	end)

	helpers.it("a consent that itself retried the closing pull does not cancel that retry", function()
		run(function(Download, world)
			local during, retried
			world.transport.owned_http.settled = false
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function() during = nil; retried = Download.retry() end
			world.transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(retried, true)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.transport.starts[2].opts.authorized(), true)
		end)
	end)
end)

helpers.describe("Ollama pull repeats (2)", function()
	helpers.it("a consent that started another failed pull refuses the older retry", function()
		run(function(Download, world)
			local during
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function()
				during = nil
				Download.start(ORIGIN, "other:2b", "Other")
				world.done({ ok = false })
			end
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(Download.is_active(), false)
		end)
	end)

	helpers.it("the first pull's success line does not serve the digest retry", function()
		run(function(_, world)
			world.start()
			world.frame({ status = "success" })
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 2)
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], false)
		end)
	end)

	helpers.it("callbacks of the first pull are ignored once the retry runs", function()
		run(function(_, world)
			world.start()
			world.frame({ error = "digest mismatch" })
			local first = world.transport.starts[1]
			first.on_done({ ok = true })
			first.on_chunk('{"completed":1,"total":4}\n{"status":"success"}\n')
			first.on_done({ ok = true })
			helpers.assert_eq(#world.window.updates, 0)
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_eq(#world.transport.starts, 2)
		end)
	end)

	helpers.it("the window's retry pulls afresh, with a new digest allowance", function()
		run(function(Download, world)
			world.start()
			world.frame({ completed = 80, total = 100 })
			world.frame({ status = "success" })
			world.frame(string.rep("x", MIB + 1))
			for _ = 1, 2 do
				world.frame({ error = "digest mismatch" })
				world.done({ ok = true })
			end
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.shown().can_retry(), true)
			helpers.assert_eq(world.shown().on_retry(), true)
			helpers.assert_eq(#world.transport.starts, 3)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(world.shown().can_retry(), false, "the retry runs")
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 4, "the allowance is the new pull's")
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[2][2], true)
		end)
	end)
end)

helpers.describe("Ollama pull repeats (3)", function()
	helpers.it("a retry needs the closed transport, the same window and the consent", function()
		run(function(Download, world)
			local allowed = true
			world.transport.owned_http.settled = false
			world.start(nil, function() if allowed == "raise" then error("gone") end; return allowed end)
			helpers.assert_eq(Download.retry(), false, "the pull runs")
			world.done({ ok = false })
			helpers.assert_eq(Download.retry(), false, "its transport still closes")
			world.transport.owned_http.operations[1]:acknowledge()
			world.transport.owned_http.settled = nil
			for _, session in ipairs({ 12, false }) do
				world.window.session = session or nil
				helpers.assert_eq(Download.retry(), false)
				helpers.assert_eq(world.shown().can_retry(), false)
				helpers.assert_eq(world.shown().is_current(), false)
			end
			world.window.session = 11
			for _, answer in ipairs({ false, "raise", 1 }) do
				allowed = answer
				helpers.assert_eq(Download.retry(), false)
				helpers.assert_eq(world.shown().can_retry(), false)
				helpers.assert_eq(world.shown().is_current(), false)
				helpers.assert_eq(world.shown().classify_failure(), false)
			end
			allowed = true
			helpers.assert_eq(Download.retry({}), false, "another request's callback")
			helpers.assert_eq(world.shown().is_current(), true)
			helpers.assert_eq(world.shown().classify_failure(), true)
			helpers.assert_eq(world.shown().can_retry(), true)
			helpers.assert_eq(#world.transport.starts, 1)
			helpers.assert_eq(Download.retry(), true)
			helpers.assert_eq(#world.transport.starts, 2)
		end)
	end)

	helpers.it("a consent that replaced the window or the pull refuses the retry it was asked for", function()
		run(function(_, world)
			local during
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function() world.window.session = 12 end
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(#world.transport.starts, 1)
		end)
		run(function(Download, world)
			local during
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function() during = nil; Download.cancel() end
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(#world.transport.starts, 1)
			helpers.assert_eq(Download.cancel(), true, "nothing is left to cancel")
		end)
	end)
end)

helpers.describe("Ollama pull repeats (4)", function()
	helpers.it("the callbacks of a replaced window act on nothing", function()
		run(function(Download, world)
			world.start()
			world.done({ ok = false })
			local first = world.shown()
			helpers.assert_eq(Download.start(ORIGIN, "other:2b", "Other"), true)
			helpers.assert_eq(first.on_cancel(), false)
			helpers.assert_eq(first.is_current(), false)
			helpers.assert_eq(first.can_retry(), false)
			helpers.assert_eq(first.classify_failure(), false)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(world.shown().is_current(), true)
			world.done({ ok = false })
			helpers.assert_eq(first.on_retry(), false)
			helpers.assert_eq(first.can_retry(), false)
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.shown().on_cancel(), true)
			helpers.assert_eq(world.shown().can_retry(), false)
		end)
	end)
end)

helpers.describe("Ollama pull transports", function()
	helpers.it("a transport without its capabilities keeps the slot and is never called retired", function()
		local function noop() return true end
		local whole = { started = true, cancel = noop, is_settled = noop, on_settled = noop }
		local builds = { function() return nil end, function() return "operation" end }
		for name in pairs(whole) do
			builds[#builds + 1] = function()
				local operation = {}
				for key, value in pairs(whole) do operation[key] = value end
				operation[name] = nil
				return operation
			end
		end
		for index, build in ipairs(builds) do
			run(function(Download, world)
				package.loaded["core.network.adapters.http_client"].post_stream_owned = build
				helpers.assert_eq(world.start(), false, "case " .. index)
				helpers.assert_eq(Download.is_active(), true)
				helpers.assert_eq(world.start(), false, "an unknown transport is no pull to focus")
				helpers.assert_eq(Download.cancel(), false, "case " .. index)
				helpers.assert_eq(world.start(), false)
			end)
		end
	end)

	helpers.it("a refused transport fails the pull visibly and leaves the retry", function()
		run(function(_, world)
			local http = package.loaded["core.network.adapters.http_client"]
			local original = http.post_stream_owned
			http.post_stream_owned = function(...)
				local operation = original(...)
				operation.started = false
				operation:acknowledge()
				return operation
			end
			local started, acquired = world.start()
			helpers.assert_eq(started, false)
			helpers.assert_eq(acquired, false)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.window.completions[1][3], text("menu.llm.download_failed"))
			http.post_stream_owned = original
			helpers.assert_eq(world.shown().on_retry(), true)
		end)
	end)

	helpers.it("a transport that cannot confirm its close stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Download, world)
				local http = package.loaded["core.network.adapters.http_client"]
				http.post_stream_owned = function()
					return { started = true, cancel = function() return true end, is_settled = observe, on_settled = function() return true end }
				end
				helpers.assert_eq(world.start(), true)
				helpers.assert_eq(Download.cancel(), false)
				helpers.assert_eq(Download.is_active(), true)
			end)
		end
		run(function(Download, world)
			local http = package.loaded["core.network.adapters.http_client"]
			http.post_stream_owned = function()
				return { started = true, cancel = function() error("kill") end, is_settled = function() return true end,
					on_settled = function() return true end }
			end
			world.start()
			helpers.assert_eq(Download.cancel(), false, "a cancellation that raised is not acknowledged")
			helpers.assert_eq(Download.is_active(), true)
		end)
	end)
end)

helpers.describe("Ollama pull transports (2)", function()
	helpers.it("a pull cancelled while its transport was built cancels the one returned", function()
		run(function(Download, world)
			local built = { started = true, cancels = 0, on_settled = function() return true end }
			function built:cancel() self.cancels = self.cancels + 1; return true end
			function built:is_settled() return self.cancels > 0 end
			package.loaded["core.network.adapters.http_client"].post_stream_owned = function()
				helpers.assert_eq(Download.cancel(), false)
				return built
			end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(built.cancels, 1)
			helpers.assert_eq(Download.is_active(), false)
		end)
	end)

	helpers.it("a consent lost while the body was encoded builds no transport", function()
		run(function(_, world)
			local allowed, encode, built = true, Json.encode, 0
			world.transport.owned_http.during_create = function() built = built + 1 end
			Json.encode = function(value) allowed = false; return encode(value) end
			local ok, started = pcall(world.start, nil, function() return allowed end)
			Json.encode = encode
			helpers.assert_eq({ ok, started, built }, { true, false, 0 })
		end)
	end)

	helpers.it("a pull the relay's refusal stops is not reported as started", function()
		run(function(_, world)
			local State = require("ai.engine.ollama.install_state")
			State.note_repair({ ok = true, origin = ORIGIN, relay_refusal = "sign_in_rejected" })
			local ok, started = pcall(world.start)
			State._reset()
			helpers.assert_eq({ ok, started }, { true, false })
			helpers.assert_eq(#world.transport.starts, 0)
		end)
	end)

	helpers.it("a registry answer alone proves the direct route", function()
		run(function(_, world)
			local State = require("ai.engine.ollama.install_state")
			State.note_repair({ ok = true, origin = ORIGIN, direct_fallback = "native_proxy_lookup" })
			world.start()
			world.frame({ error = "file does not exist" })
			local ok = pcall(world.done, { ok = true })
			State._reset()
			helpers.assert_eq(ok, true)
			helpers.assert_eq(world.window.completions[1][3], text("menu.llm.download_failed"))
		end)
	end)

	helpers.it("a consent withdrawn while the transport closes retires the finished pull", function()
		run(function(Download, world)
			local allowed, retired = true, 0
			world.transport.owned_http.settled = false
			world.start(nil, function() return allowed end, function() retired = retired + 1 end)
			world.done({ ok = false })
			allowed = false
			world.transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(retired, 1)
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(#world.window.completions, 1, "its failure was already shown")
			helpers.assert_eq(Download.retry(), false)
		end)
	end)
end)

helpers.describe("Ollama pull transports (3)", function()
	helpers.it("a raising retirement callback is reported and the slot is free", function()
		run(function(Download, world)
			world.start(nil, nil, function() error("holder gone") end)
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_eq(world.logged("error", "holder gone"), 1)
			helpers.assert_eq(world.logged("info", "cancelled for 'qwen:2b'"), 1)
			helpers.assert_eq(world.start(nil, nil, function() end), true)
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_eq(world.logged("error", "retirement"), 1)
		end)
	end)

	helpers.it("a pull started by the retirement callback is not reported as cancelled away", function()
		run(function(Download, world)
			world.start(nil, nil, function() Download.start(ORIGIN, "other:2b", "Other") end)
			helpers.assert_eq(Download.cancel(), false)
			helpers.assert_eq(Download.is_active(), true)
		end)
		run(function(Download, world)
			world.start(nil, nil, function() Download.start(ORIGIN, "other:2b", "Other"); world.done({ ok = false }) end)
			helpers.assert_eq(Download.cancel(), false, "the other pull may still be retried")
			helpers.assert_eq(Download.is_active(), false)
		end)
	end)
end)
