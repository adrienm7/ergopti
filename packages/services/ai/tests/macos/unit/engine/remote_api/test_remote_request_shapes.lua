--- tests/unit/ai/engine/remote_api/test_remote_request_shapes.lua

--- ==============================================================================
--- MODULE: Remote Request Shapes (macOS)
--- DESCRIPTION:
--- Pins what each wire format sends: the address (entry, provider default or
--- scanned local server), the authentication header, the inference and models
--- URLs, the JSON body with its defaults, and the redacted URL a log may hold.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

local OPENAI = "https://api.openai.com/v1"

local function entry(changes)
	local made = { id = "a", provider = "openai", token = "k", model = "gpt-4o-mini" }
	for key, value in pairs(changes or {}) do made[key] = value end
	return made
end

--- Checks the availability of one entry and returns the request it sent.
local function probe_of(world, changes)
	world.select(entry(changes))
	local before = #world.requests
	local missing = 0
	world.remote.check_availability(nil, function() end, function() missing = missing + 1 end)
	if #world.requests == before then return nil, missing end
	return world.last(), missing
end

--- Sends one agent chat and returns the request it posted.
local function chat(world, provider, model, token)
	world.remote.set_entries({ entry({ provider = provider, token = "stored" }) })
	local failures = {}
	world.remote.request_chat(provider, model, { messages = {} }, function() end,
		function(reason) failures[#failures + 1] = reason end)
	local before = #world.requests
	world.reads[#world.reads].done(true, token or "k")
	return #world.requests > before and world.last() or nil, failures
end




-- =========================================
-- =========================================
-- ======= 1/ Addresses ====================
-- =========================================
-- =========================================

helpers.describe("remote request: address", function()
	helpers.it("uses the entry's address, else the provider's", function()
		World.with(nil, function(world)
			helpers.assert_eq(probe_of(world).url, OPENAI .. "/models")
			helpers.assert_eq(probe_of(world, { base_url = "" }).url, OPENAI .. "/models")
			helpers.assert_eq(probe_of(world, { base_url = "https://mine.example/v9/" }).url, "https://mine.example/v9/models")
		end)
	end)

	helpers.it("sends nothing to an unfilled address template or an invalid address", function()
		World.with(nil, function(world)
			local request, missing = probe_of(world, { provider = "azure" })
			helpers.assert_nil(request)
			helpers.assert_eq(missing, 1)
			helpers.assert_eq(world.logged("error", "Remote availability check refused invalid endpoint configuration for "
				.. "provider 'azure' (entry 'a'): the entry has no account address: add it again from the provider list."), 1)
			request = probe_of(world, { base_url = "ftp://mine.example" })
			helpers.assert_nil(request)
			helpers.assert_eq(world.logged("error", "base URL scheme must be http or https"), 1)
		end)
	end)

	helpers.it("follows the scanned address of a running local server only", function()
		World.with(nil, function(world)
			local servers = require("ai.engine.local_servers.local_servers")
			local local_entry = { provider = "lmstudio", token = "" }
			helpers.assert_eq(probe_of(world, local_entry).url, "http://127.0.0.1:1234/v1/models")
			servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4321/v1" } })
			helpers.assert_eq(probe_of(world, local_entry).url, "http://127.0.0.1:4321/v1/models")
			servers.set_port_scans({ lmstudio = { running = false, base_url = "http://127.0.0.1:4321/v1" } })
			helpers.assert_eq(probe_of(world, local_entry).url, "http://127.0.0.1:1234/v1/models")
			local_entry.base_url = "http://127.0.0.1:5555/v1"
			servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4321/v1" } })
			helpers.assert_eq(probe_of(world, local_entry).url, "http://127.0.0.1:5555/v1/models", "a typed address wins")
		end)
	end)

	helpers.it("a warmup locates a local server first, unless its address is known", function()
		World.with(nil, function(world)
			local servers = require("ai.engine.local_servers.local_servers")
			local scans = 0
			world.remote.detect_local_servers = function() scans = scans + 1; return true end
			local function warm(changes)
				world.select(entry(changes))
				local before = #world.requests
				world.remote.warmup("m")
				return #world.requests - before
			end
			helpers.assert_eq(warm({ provider = "lmstudio", token = "" }), 0)
			helpers.assert_eq(scans, 1)
			helpers.assert_eq(warm({ provider = "lmstudio", token = "", base_url = "" }), 0)
			helpers.assert_eq(scans, 2)
			servers.set_port_scans({ lmstudio = { running = false, base_url = "http://127.0.0.1:1234/v1" } })
			helpers.assert_eq(warm({ provider = "lmstudio", token = "" }), 0)
			helpers.assert_eq(scans, 3)
			helpers.assert_eq(warm({ provider = "lmstudio", token = "", base_url = "http://127.0.0.1:1/v1" }), 1)
			servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:1234/v1" } })
			helpers.assert_eq(warm({ provider = "lmstudio", token = "" }), 1)
			helpers.assert_eq(warm({ provider = "openai" }), 1)
			helpers.assert_eq(scans, 3)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ URLs And Headers =============
-- =========================================
-- =========================================

helpers.describe("remote request: URLs and headers of each format", function()
	helpers.it("authenticates a models probe the way its format does", function()
		World.with(nil, function(world)
			local json = { ["Content-Type"] = "application/json" }
			local openai = probe_of(world)
			helpers.assert_eq(openai.method, "GET")
			helpers.assert_eq(openai.headers, { ["Content-Type"] = "application/json", Authorization = "Bearer k" })
			local anthropic = probe_of(world, { provider = "anthropic" })
			helpers.assert_eq(anthropic.url, "https://api.anthropic.com/v1/models")
			helpers.assert_eq(anthropic.headers, { ["Content-Type"] = "application/json", ["x-api-key"] = "k",
				["anthropic-version"] = "2023-06-01" })
			local gemini = probe_of(world, { provider = "gemini" })
			helpers.assert_eq(gemini.url, "https://generativelanguage.googleapis.com/v1beta/models?key=q(k)")
			helpers.assert_eq(gemini.headers, json)
			helpers.assert_eq(probe_of(world, { provider = "lmstudio", token = "" }).headers, json, "no key, no header")
		end)
	end)

	helpers.it("posts a chat to its format's endpoint", function()
		World.with(nil, function(world)
			helpers.assert_eq(chat(world, "openai", "m").url, OPENAI .. "/chat/completions")
			helpers.assert_eq(chat(world, "anthropic", "m").url, "https://api.anthropic.com/v1/messages")
			helpers.assert_eq(chat(world, "perplexity", "m").url, "https://api.perplexity.ai/v1/agent")
			local base = "https://generativelanguage.googleapis.com/v1beta/models/"
			helpers.assert_eq(chat(world, "gemini", "gemini-x").url, base .. "s(gemini-x):generateContent?key=q(k)")
			helpers.assert_eq(chat(world, "gemini", "models/gemini-x").url, base .. "s(gemini-x):generateContent?key=q(k)",
				"a resource name is not doubled")
			local refused, failures = chat(world, "gemini", "models/")
			helpers.assert_nil(refused)
			helpers.assert_eq(failures, { "invalid_endpoint" })
			helpers.assert_eq(world.logged("error", "Gemini model name is empty"), 1)
		end)
	end)

	helpers.it("tests an entry holding no key without any authentication header", function()
		World.with(nil, function(world)
			local spec = world.remote.get_test_request_spec()
			for _, provider in ipairs({ "openai", "anthropic", "backboard" }) do
				world.remote.test_request(entry({ provider = provider, token = "", model = "openai/m" }), spec,
					function() end, function() end)
				local headers = world.last().headers
				helpers.assert_eq(headers["Content-Type"], "application/json")
				for _, name in ipairs({ "Authorization", "x-api-key", "X-API-Key" }) do
					helpers.assert_nil(headers[name], provider .. " " .. name)
				end
			end
			helpers.assert_eq(#world.requests, 3)
		end)
	end)

	helpers.it("sends a Backboard or decisions key in its own header", function()
		World.with(nil, function(world)
			world.remote.set_entries({ entry({ provider = "backboard" }), entry({ id = "t", provider = "typesafe" }) })
			world.remote.request_backboard("backboard", { model = "openai/m" }, function() end, function() end)
			world.reads[1].done(true, "bb")
			helpers.assert_eq(world.last().headers, { ["Content-Type"] = "application/json", ["X-API-Key"] = "bb" })
			world.remote.request_decisions("typesafe", "jev", "state", { ok = {} }, function() end, function() end)
			world.reads[2].done(true, "tk")
			helpers.assert_eq(world.last().url, "https://api.typesafe.ai/v1/systemone")
			helpers.assert_eq(world.last().headers, { ["Content-Type"] = "application/json", Authorization = "Bearer tk" })
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Logged URLs ==================
-- =========================================
-- =========================================

helpers.describe("remote request: logged URLs hold no credential", function()
	for _, case in ipairs({
		{ "https://x.example/v1/models?key=abc", "https://x.example/v1/models?key=REDACTED" },
		{ "https://x.example/?API_KEY=abc&page=2", "https://x.example/?API_KEY=REDACTED&page=2" },
		{ "https://x.example/?page=2&apikey=a&access_token=b&Token=c#frag",
			"https://x.example/?page=2&apikey=REDACTED&access_token=REDACTED&Token=REDACTED#frag" },
		{ "https://user:p@ss@x.example/v1", "https://REDACTED@x.example/v1" },
		{ "svn+ssh://user@x.example", "svn+ssh://REDACTED@x.example" },
		{ "https://x.example/a@b?mail=c@d", "https://x.example/a@b?mail=c@d" },
		{ "https://x.example/v1", "https://x.example/v1" },
		{ "", "" },
	}) do
		helpers.it("redacts " .. (case[1] == "" and "an empty URL" or case[1]), function()
			World.with(nil, function(world) helpers.assert_eq(world.remote.__redact_url_for_test(case[1]), case[2]) end)
		end)
	end

	helpers.it("reads no URL as empty text", function()
		World.with(nil, function(world) helpers.assert_eq(world.remote.__redact_url_for_test(nil), "") end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ Bodies =======================
-- =========================================
-- =========================================

helpers.describe("remote request: bodies", function()
	--- Runs a callback over the real body builder.
	local function with_builder(callback)
		World.with(nil, function(world) callback(world.remote.__build_payload_for_test) end)
	end

	helpers.it("builds each format's body", function()
		with_builder(function(build)
			helpers.assert_eq(build("anthropic", "m", "sys", "text", 0.3, 20), { model = "m", system = "sys",
				messages = { { role = "user", content = "text" } }, max_tokens = 20, temperature = 0.3 })
			helpers.assert_eq(build("gemini", "m", "sys", "text", 0.3, 20), {
				systemInstruction = { parts = { { text = "sys" } } },
				contents = { { role = "user", parts = { { text = "text" } } } },
				generationConfig = { temperature = 0.3, maxOutputTokens = 20 } })
			helpers.assert_eq(build("perplexity_agent", "m", "sys", "text", 0.3, 20), { model = "m", input = "text",
				instructions = "sys", max_output_tokens = 20, temperature = 0.3, stream = false })
			helpers.assert_eq(build("openai", "m", "sys", "text", "0.3", "20"), { model = "m",
				messages = { { role = "system", content = "sys" }, { role = "user", content = "text" } },
				temperature = 0.3, max_tokens = 20, stream = false })
		end)
	end)

	helpers.it("omits an empty or missing system instruction and sends an empty user turn", function()
		with_builder(function(build)
			for _, system in ipairs({ "", false }) do
				helpers.assert_nil(build("anthropic", "m", system, nil).system)
				helpers.assert_eq(build("anthropic", "m", system, nil).messages, { { role = "user", content = "" } })
				helpers.assert_nil(build("gemini", "m", system, nil).systemInstruction)
				helpers.assert_eq(build("gemini", "m", system, nil).contents, { { role = "user", parts = { { text = "" } } } })
				helpers.assert_eq(build("perplexity_agent", "m", system, nil).input, "")
				helpers.assert_nil(build("perplexity_agent", "m", system, nil).instructions)
				helpers.assert_eq(build("openai", "m", system, nil).messages, { { role = "user", content = "" } })
			end
		end)
	end)

	helpers.it("falls back to the shared temperature and budget", function()
		with_builder(function(build)
			local temperature = require("ai.engine.api.common").DEFAULT_TEMPERATURE
			local budget = require("ai.engine.prediction.prompt_builder_core").DEFAULT_MAX_TOKENS
			helpers.assert_type(temperature, "number")
			helpers.assert_type(budget, "number")
			local body = build("openai", "m", nil, "x", nil, nil)
			helpers.assert_eq(body.temperature, temperature)
			helpers.assert_eq(body.max_tokens, budget)
			body = build("openai", "m", nil, "x", "warm", "many")
			helpers.assert_eq(body.temperature, temperature)
			helpers.assert_eq(body.max_tokens, budget)
			helpers.assert_eq(build("openai", "m", nil, "x", 0, 1).temperature, 0, "zero is a temperature")
		end)
	end)

	helpers.it("merges scalar model extras over the body, then request fields under it, for openai only", function()
		with_builder(function(build)
			local extras = { reasoning = "hidden", seed = 7, temperature = 1, flag = true, ["bad-name"] = "x", [1] = "x", ["9a"] = "x" }
			local fields = { chat_template_kwargs = { enable_thinking = false }, max_tokens = 999 }
			helpers.assert_eq(build("openai", "m", nil, "x", 0.5, 9, extras, fields), { model = "m",
				messages = { { role = "user", content = "x" } }, temperature = 1, max_tokens = 9, stream = false,
				reasoning = "hidden", seed = 7, chat_template_kwargs = { enable_thinking = false } })
			for _, format in ipairs({ "anthropic", "gemini", "perplexity_agent" }) do
				local body = build(format, "m", nil, "x", 0.5, 9, extras, fields)
				helpers.assert_nil(body.reasoning)
				helpers.assert_nil(body.chat_template_kwargs)
			end
			helpers.assert_nil(build("openai", "m", nil, "x", 0.5, 9, "text").reasoning)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 5/ Retry Budget =================
-- =========================================
-- =========================================

helpers.describe("remote request: the shared retry budget", function()
	--- Counts the requests one failing prediction sends under a retry multiplier.
	local function attempts(multiplier)
		local sent
		World.with({ prepare = function()
			local common = require("ai.engine.api.common")
			local policy = common.get_retry_policy
			common.get_retry_policy = function()
				local _, step, tokens = policy()
				return multiplier, step, tokens
			end
		end }, function(world)
			world.select(entry())
			local failed = 0
			world.remote.fetch_sequential("text", "", "m", 0.2, 8, 1, { batch = false }, function() end,
				function() failed = failed + 1 end, nil, nil, nil, function() return 0.2 end)
			local answered = 0
			while answered < #world.requests and answered < 9 do
				answered = answered + 1
				world.reply(world.requests[answered], 500, "{}")
			end
			sent = #world.requests
			helpers.assert_eq(failed, 1)
		end)
		return sent
	end

	helpers.it("sends one failing prediction as many times as the multiplier", function()
		helpers.assert_eq(attempts(1), 1)
		helpers.assert_eq(attempts(2), 2)
		helpers.assert_eq(attempts(3), 3)
	end)
end)
