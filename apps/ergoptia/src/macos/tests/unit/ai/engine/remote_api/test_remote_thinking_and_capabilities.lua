--- tests/unit/ai/engine/remote_api/test_remote_thinking_and_capabilities.lua

--- ==============================================================================
--- MODULE: Remote Thinking Control And Capability Listings (macOS)
--- DESCRIPTION:
--- Pins how the remote backend turns a model's reasoning off, how it keeps the
--- fields a provider refused, and how it fetches a provider's capability
--- listing: when, from which URL, and what each failed fetch leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local REFUSED_KEY = "llm_thinking_refused"

--- A settings storage holding one value for the refused fields.
local function storage_fake(stored, read_ok, write_ok)
	local fake = { reads = {}, writes = {} }
	fake.module = {
		read_exact = function(key)
			fake.reads[#fake.reads + 1] = key
			return read_ok ~= false, stored
		end,
		set = function(key, value)
			fake.writes[#fake.writes + 1] = { key = key, value = value }
			return write_ok ~= false
		end,
		get = function(_, default) return default end,
	}
	return fake
end

--- Sends one agent chat and returns its decoded body and its request.
local function chat(world, provider, model, on_fail)
	world.remote.set_entries({ { id = "a", provider = provider, token = "stored", model = model } })
	world.remote.request_chat(provider, model, { messages = {}, temperature = 0.4 }, function() end, on_fail or function() end)
	world.reads[#world.reads].done(true, "k")
	return world.body(world.last()), world.last()
end




-- =========================================
-- =========================================
-- ======= 1/ Thinking Fields ==============
-- =========================================
-- =========================================

helpers.describe("remote thinking: fields added to a body", function()
	helpers.it("adds the family's control through the provider's dialect and lists its path", function()
		World.with(nil, function(world)
			local apply = world.remote.__apply_thinking_off_for_test
			local body = { temperature = 0.4 }
			local returned, added = apply("openai", world.remote.PROVIDERS.openai, "gpt-5.1", body)
			helpers.assert_true(rawequal(returned, body))
			helpers.assert_eq(body, { temperature = 0.4, reasoning_effort = "none" })
			helpers.assert_eq(added, { { "reasoning_effort" } })
			helpers.assert_eq(world.logged("debug", "applies to model gpt-5.1 through provider 'openai' (effort)"), 1)
			helpers.assert_eq(world.logged("debug", "default sampling"), 0)
		end)
	end)

	helpers.it("adds nothing for an unknown model, or a provider without a dialect", function()
		World.with(nil, function(world)
			local apply = world.remote.__apply_thinking_off_for_test
			local body, added = apply("openai", world.remote.PROVIDERS.openai, "gpt-4o-mini", { temperature = 0.4 })
			helpers.assert_eq(body, { temperature = 0.4 })
			helpers.assert_eq(added, {})
			body, added = apply("bare", { format = "openai" }, "gpt-5.1", {})
			helpers.assert_eq(body, {})
			helpers.assert_eq(added, {})
			helpers.assert_eq(world.logged("debug", "Thinking off"), 0)
		end)
	end)

	helpers.it("drops the temperature of a model that takes only its default, when one is set", function()
		World.with(nil, function(world)
			local apply = world.remote.__apply_thinking_off_for_test
			local anthropic = world.remote.PROVIDERS.anthropic
			helpers.assert_nil(apply("anthropic", anthropic, "claude-opus-4-8", { temperature = 0 }).temperature)
			helpers.assert_eq(world.logged("debug", "Model claude-opus-4-8 accepts only the default sampling"), 1)
			apply("anthropic", anthropic, "claude-opus-4-8", {})
			helpers.assert_eq(world.logged("debug", "accepts only the default sampling"), 1, "nothing to drop, nothing to say")
			helpers.assert_eq(apply("anthropic", anthropic, "claude-haiku-4-5", { temperature = 0 }).temperature, 0)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Refused Fields ===============
-- =========================================
-- =========================================

helpers.describe("remote thinking: refused fields kept across restarts", function()
	helpers.it("reads the store once, at the first request, and skips what it names", function()
		local storage = storage_fake({ ["openai|gpt-5.1"] = { reasoning_effort = os.time() - 60 } })
		World.with({ storage = storage.module }, function(world)
			helpers.assert_eq(storage.reads, {}, "not read at load")
			helpers.assert_nil(chat(world, "openai", "gpt-5.1").reasoning_effort)
			helpers.assert_eq(chat(world, "openai", "gpt-5.2").reasoning_effort, "none", "another model is unaffected")
			helpers.assert_eq(storage.reads, { REFUSED_KEY })
			helpers.assert_eq(world.logged("warn", "") + world.logged("error", ""), 0)
		end)
	end)

	helpers.it("forgets a refusal after its expiry and drops malformed ones, saying so", function()
		local month = 30 * 24 * 3600
		local storage = storage_fake({ ["openai|gpt-5.1"] = { reasoning_effort = os.time() - month - 60 },
			["openai|gpt-5.2"] = { reasoning_effort = os.time() - month + 600 }, broken = "text" })
		World.with({ storage = storage.module }, function(world)
			helpers.assert_eq(chat(world, "openai", "gpt-5.1").reasoning_effort, "none")
			helpers.assert_nil(chat(world, "openai", "gpt-5.2").reasoning_effort)
			helpers.assert_eq(world.logged("warn", "2 malformed refused thinking field entr(ies) dropped"), 1)
		end)
	end)

	helpers.it("reports a single malformed refusal too", function()
		local storage = storage_fake({ broken = "text" })
		World.with({ storage = storage.module }, function(world)
			helpers.assert_eq(world.remote.__thinking_refused_for_test(), {})
			helpers.assert_eq(world.logged("warn", "1 malformed refused thinking field entr(ies) dropped"), 1)
		end)
	end)

	helpers.it("remembers no refusal when the families could not be read", function()
		local storage = storage_fake({ ["openai|gpt-5.1"] = { reasoning_effort = 500 } })
		World.with({ storage = storage.module, prepare = function()
			package.loaded["ai.engine.api.thinking_families"] = { families = function() return {} end }
		end }, function(world)
			local clock = os.time
			os.time = function() return 500 end
			local read, refused = pcall(world.remote.__thinking_refused_for_test)
			os.time = clock
			helpers.assert_eq(read, true, tostring(refused))
			helpers.assert_eq(refused, {})
		end)
	end)

	helpers.it("learns them again when the store cannot be read, whatever it returned", function()
		local storage = storage_fake({ ["openai|gpt-5.1"] = { reasoning_effort = os.time() - 60 } }, false)
		World.with({ storage = storage.module }, function(world)
			helpers.assert_eq(chat(world, "openai", "gpt-5.1").reasoning_effort, "none")
			helpers.assert_eq(world.logged("error", "could not be read; they are learned again"), 1)
			helpers.assert_eq(world.logged("warn", "malformed"), 0)
		end)
	end)

	for _, write_ok in ipairs({ true, false }) do
		helpers.it("saves a refusal and reports a failed save only (saved: " .. tostring(write_ok) .. ")", function()
			local storage = storage_fake(nil, true, write_ok)
			World.with({ storage = storage.module }, function(world)
				local failures = 0
				local _, request = chat(world, "openai", "gpt-5.1", function() failures = failures + 1 end)
				world.reply(request, 400, { error = { message = "Unknown parameter: reasoning_effort" } })
				helpers.assert_eq(#storage.writes, 1)
				helpers.assert_eq(storage.writes[1].key, REFUSED_KEY)
				helpers.assert_type(storage.writes[1].value["openai|gpt-5.1"].reasoning_effort, "number")
				helpers.assert_true(rawequal(storage.writes[1].value, world.remote.__thinking_refused_for_test()))
				helpers.assert_eq(world.logged("error", "could not be saved"), write_ok and 0 or 1)
				helpers.assert_eq(failures, 0)
				helpers.assert_nil(world.body(world.last()).reasoning_effort, "sent once more without it")
				helpers.assert_nil(chat(world, "openai", "gpt-5.1").reasoning_effort, "and never again this session")
			end)
		end)
	end
end)




-- =========================================
-- =========================================
-- ======= 3/ Capability Listings ==========
-- =========================================
-- =========================================

local LISTING = { data = { { id = "vendor/model-a", supported_parameters = { "temperature" } } } }

--- The capability record of one provider.
local function capability(world, provider) return world.remote.__capabilities_for_test()[provider] end

helpers.describe("remote capabilities: fetching a listing", function()
	helpers.it("asks the provider's models with its page size and key, on its own client, once a day", function()
		World.with(nil, function(world)
			chat(world, "openrouter", "vendor/model-a")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(capability(world, "openrouter"), { pending = true })
			world.tick()
			local request = world.last()
			helpers.assert_eq(request.method, "GET")
			helpers.assert_eq(request.url, "https://openrouter.ai/api/v1/models")
			helpers.assert_eq(request.headers.Authorization, "Bearer k")
			helpers.assert_eq(request.client, "client8", "a client of its own")
			helpers.assert_eq(world.clients.client8.options, world.clients.infer.options)
			world.reply(request, 200, LISTING)
			local record = capability(world, "openrouter")
			helpers.assert_nil(record.pending)
			helpers.assert_eq(record.records["vendor/model-a"], { params = { temperature = true } })
			helpers.assert_true(math.abs(record.at - os.time()) <= 5)
			helpers.assert_eq(world.logged("info", "Capability listing of provider openrouter: 1 model(s) described"), 1)
			chat(world, "openrouter", "vendor/model-a")
			helpers.assert_eq(#world.timers, 0, "fresh")
			record.at = os.time() - 24 * 3600
			chat(world, "openrouter", "vendor/model-a")
			world.tick()
			helpers.assert_eq(world.last().client, "client8", "the provider keeps its client")
		end)
	end)

	helpers.it("appends the page size after an existing query, or starts one", function()
		World.with(nil, function(world)
			chat(world, "gemini", "gemini-2.5-flash")
			world.tick()
			helpers.assert_eq(world.last().url,
				"https://generativelanguage.googleapis.com/v1beta/models?key=q(k)&pageSize=1000")
			chat(world, "anthropic", "claude-opus-5")
			world.tick()
			helpers.assert_eq(world.last().url, "https://api.anthropic.com/v1/models?limit=1000")
			helpers.assert_eq(world.last().headers["x-api-key"], "k")
		end)
	end)

	helpers.it("a described model loses the controls its listing lacks", function()
		World.with(nil, function(world)
			local dialect = world.remote.PROVIDERS.openrouter.thinking_dialect
			helpers.assert_true(next(dialect) ~= nil, "OpenRouter carries reasoning controls")
			local before = chat(world, "openrouter", "openai/gpt-5.1")
			world.tick()
			world.reply(world.last(), 200, { data = { { id = "openai/gpt-5.1", supported_parameters = { "temperature" } } } })
			local after = chat(world, "openrouter", "openai/gpt-5.1")
			local added = 0
			for field in pairs(before) do if after[field] == nil then added = added + 1 end end
			helpers.assert_eq(added, 1, "exactly the reasoning field is gone")
		end)
	end)
end)

helpers.describe("remote capabilities: a fetch that fails", function()
	for _, case in ipairs({
		{ "an HTTP failure", { ok = false, status = 503, body = "" }, "unavailable (status=503): kept the old one" },
		{ "no response", "no table", "unavailable (status=nil): kept the old one" },
		{ "a body that is not JSON", { ok = true, status = 200, body = "<html>" }, "could not be read (unreadable)" },
		{ "a body without models", { ok = true, status = 200, body = "{}" }, "could not be read (unreadable)" },
	}) do
		helpers.it("keeps the old listing after " .. case[1] .. ", and waits a day to ask again", function()
			World.with(nil, function(world)
				chat(world, "openrouter", "vendor/model-a")
				world.tick()
				world.reply(world.last(), 200, LISTING)
				capability(world, "openrouter").at = 1
				chat(world, "openrouter", "vendor/model-a")
				world.tick()
				world.last().done(case[2])
				helpers.assert_eq(world.logged("warn", case[3]), 1)
				local record = capability(world, "openrouter")
				helpers.assert_nil(record.pending)
				helpers.assert_true(record.records["vendor/model-a"] ~= nil)
				helpers.assert_true(math.abs(record.at - os.time()) <= 5)
				chat(world, "openrouter", "vendor/model-a")
				helpers.assert_eq(#world.timers, 0)
			end)
		end)
	end

	helpers.it("settles a fetch that could not be sent or scheduled", function()
		World.with(nil, function(world)
			world.after_modes = { "refuse" }
			chat(world, "openrouter", "vendor/model-a")
			helpers.assert_eq(world.logged("warn", "Capability listing of provider openrouter could not be scheduled"), 1)
			helpers.assert_nil(capability(world, "openrouter").pending)
			capability(world, "openrouter").at = nil
			chat(world, "openrouter", "vendor/model-a")
			local real_new = require("core.network.adapters.http_client").new
			require("core.network.adapters.http_client").new = function(options)
				local client = real_new(options)
				client.dispatch = false
				return client
			end
			world.tick()
			helpers.assert_eq(world.logged("warn", "Capability listing of provider openrouter could not be sent"), 1)
			helpers.assert_nil(capability(world, "openrouter").pending)
			helpers.assert_nil(capability(world, "openrouter").records)
			helpers.assert_eq(world.logged("warn", "could not be scheduled"), 1)
		end)
	end)

	helpers.it("asks nothing of a provider without a listing", function()
		World.with(nil, function(world)
			chat(world, "openai", "gpt-5.1")
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_nil(capability(world, "openai"))
		end)
	end)
end)
