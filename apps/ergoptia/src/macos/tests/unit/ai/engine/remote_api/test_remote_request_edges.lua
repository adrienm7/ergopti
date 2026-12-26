--- tests/unit/ai/engine/remote_api/test_remote_request_edges.lua

--- ==============================================================================
--- MODULE: Remote Request Edges (macOS)
--- DESCRIPTION:
--- Boundaries of the remote requests: the end of a refused exchange's pause,
--- opaque access tokens, capability listings, a local server with nothing
--- typed, a server id taken by a cloud provider, the retry budget, and answers
--- that arrive as their owner is replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local recorder = Cases.recorder




-- =============================================
-- =============================================
-- ======= 1/ Access Tokens ====================
-- =============================================
-- =============================================

helpers.describe("remote access tokens: edges of the exchange", function()
	-- Seconds after a refusal made at second 1000, against the 60 s pause
	for _, case in ipairs({ { 1059, 1 }, { 1060, 2 } }) do
		helpers.it("has asked " .. case[2] .. " time(s) by second " .. case[1], function()
			World.with(nil, function(world)
				World.add_exchange_provider(world)
				world.remote.prepare_access("exchange", "k", function() end)
				world.tick()
				world.reply(world.last(), 401, "")
				world.now = case[1]
				world.remote.prepare_access("exchange", "k", function() end)
				world.tick()
				helpers.assert_eq(#world.requests, case[2])
			end)
		end)
	end

	helpers.it("asks again when the pause runs out while the request is handled", function()
		World.with(nil, function(world)
			World.add_exchange_provider(world)
			world.remote.prepare_access("exchange", "k", function() end)
			world.tick()
			world.reply(world.last(), 401, "")
			-- A clock that moves between two reads of one request
			local times = { 1059 }
			require("core.events.timer_scheduler").now = function() return table.remove(times, 1) or 1060 end
			world.remote.prepare_access("exchange", "k", function() end)
			world.tick()
			helpers.assert_eq(#world.requests, 2)
		end)
	end)

	for _, token in ipairs({ "x", "mutated", "a.b.c" }) do
		helpers.it("hands a waiter the opaque token '" .. token .. "' as received", function()
			World.with(nil, function(world)
				World.add_exchange_provider(world)
				world.select({ id = "a", provider = "exchange", token = "k", model = "m" })
				local waiter = Cases.resolve(world)
				world.tick()
				world.reply(world.last(), 200, { access_token = token, expires_in = 3600 })
				helpers.assert_eq(waiter.answers[1].ok, true)
				helpers.assert_eq(waiter.answers[1].token, token)
			end)
		end)
	end
end)




-- =============================================
-- =============================================
-- ======= 2/ Capabilities And Servers =========
-- =============================================
-- =============================================

--- Sends one agent chat with a stored key already read.
local function chat(world, provider)
	world.remote.set_entries({ { id = "a", provider = provider, token = "stored", model = "vendor/m" } })
	world.remote.request_chat(provider, "vendor/m", { messages = {} }, function() end, function() end)
	world.reads[#world.reads].done(true, "k")
end

helpers.describe("remote capabilities: which providers are listed", function()
	helpers.it("announces the listing it sends, without calling it unsent", function()
		World.with(nil, function(world)
			chat(world, "openrouter")
			world.tick()
			helpers.assert_eq(world.logged("info", "Capability listing of provider openrouter requested."), 1)
			helpers.assert_eq(world.logged("warn", "could not be sent"), 0)
			helpers.assert_eq(world.remote.__capabilities_for_test().openrouter, { pending = true })
		end)
	end)

	helpers.it("asks nothing of a provider with no capability listing", function()
		World.with(nil, function(world)
			chat(world, "openai")
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(#world.requests, 1, "the chat alone")
		end)
	end)
end)

helpers.describe("remote local servers: without an entry", function()
	helpers.it("sends to the default address, with no key, when nothing was typed", function()
		World.with(nil, function(world)
			world.remote.request_chat("lmstudio", "m", { messages = {} }, function() end, function() end)
			local request = world.requests[1]
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(request.url, world.remote.PROVIDERS.lmstudio.base_url .. "/chat/completions")
			helpers.assert_nil(request.headers.Authorization)
		end)
	end)

	helpers.it("never answers a cloud provider that took a server's id as that server", function()
		local catalogue = Cases.catalogue({
			provider_order = { "lmstudio" }, providers = { lmstudio = Cases.provider() },
		})
		World.with({ catalogue = catalogue }, function(world)
			world.remote.set_entries({ Cases.entry("a", "cloud-key", { provider = "lmstudio" }) })
			helpers.assert_nil(world.remote.local_server_entry("lmstudio"))
		end)
	end)

	helpers.it("settles a discovery superseded while its key was being reported", function()
		World.with(nil, function(world)
			local remote = world.remote
			remote.set_entries({ { id = "a", provider = "lmstudio", token = "keychain:a", model = "m" } })
			remote.refresh_local_server_views()
			local answers = 0
			-- Current when the key arrives, superseded when the probe would leave
			local checks = { true, true }
			remote._probe_local_target(remote.local_server_target("lmstudio"), function(response)
				helpers.assert_nil(response)
				answers = answers + 1
			end, { is_current = function() return table.remove(checks, 1) == true end })
			checks = { true }
			world.reads[#world.reads].done(false, nil, "locked")
			helpers.assert_eq(answers, 1)
			helpers.assert_eq(#world.requests, 0)
		end)
	end)
end)




-- =============================================
-- =============================================
-- ======= 3/ Predictions ======================
-- =============================================
-- =============================================

helpers.describe("remote predictions: edges of an answer", function()
	helpers.it("reports an unparsable answer when the metrics engine is absent", function()
		local preload = package.preload["metrics.engine"]
		local ok, detail = xpcall(function()
			World.with({ prepare = function()
				package.loaded["metrics.engine"] = nil
				package.preload["metrics.engine"] = function() error("metrics unavailable") end
			end }, function(world)
				world.select(Cases.entry("a"))
				local failed, failures = recorder()
				world.remote.fetch_batch("typed", "typed", "m", 0.2, 8, 1, { system = "Continue." }, function() end, failed)
				world.reply(world.last(), 200, { choices = { { message = { content = "   " } } } })
				helpers.assert_eq(#failures, 1)
			end)
		end, debug.traceback)
		package.preload["metrics.engine"] = preload
		if not ok then error(detail, 0) end
	end)

	helpers.it("delivers nothing when the entry changes while the answer is recorded", function()
		World.with(nil, function(world)
			local recorded = 0
			package.loaded["metrics.engine"].log_llm = function()
				recorded = recorded + 1
				world.remote.set_active_entry_id("")
			end
			-- The backend captured the metrics port above, at load
			world.select(Cases.entry("a"))
			local succeeded, successes = recorder()
			world.remote.fetch_batch("typed", "typed", "m", 0.2, 8, 1, { system = "Continue." }, succeeded, function() end)
			world.reply(world.last(), 200, { choices = { { message = { content = " the rest of it" } } } })
			helpers.assert_eq(recorded, 1)
			helpers.assert_eq(#successes, 0)
		end)
	end)

	helpers.it("adds no retry for a retry multiplier below two", function()
		World.with({ prepare = function()
			require("ai.engine.api.common").get_retry_policy = function() return 1.5, 0.1, 5 end
		end }, function(world)
			world.select(Cases.entry("a"))
			local failed, failures = recorder()
			world.remote.fetch_sequential("typed", "typed", "m", 0.2, 8, 2, { system = "Continue." },
				function() end, failed, nil, false, nil, function() return 0.2 end)
			local answered = 0
			while answered < #world.requests do
				answered = answered + 1
				world.reply(world.requests[answered], 500, "")
			end
			helpers.assert_eq(answered, 2, "one attempt for each prediction")
			helpers.assert_eq(#failures, 1)
		end)
	end)
end)
