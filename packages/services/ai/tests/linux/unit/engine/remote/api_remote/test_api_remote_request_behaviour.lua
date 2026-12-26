--- tests/unit/ai/engine/remote/api_remote/test_api_remote_request_behaviour.lua

--- ==============================================================================
--- MODULE: Remote Request Building Per Wire Format
--- DESCRIPTION:
--- Checks the address, headers and body each provider format receives, the
--- reasons a request is refused before it exists, the server explanations read
--- back and the memory of thinking fields a provider refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_world")
local Json = require("core.text.engine.json")

local MESSAGES = { { role = "system", content = "SYS" }, { role = "user", content = "USER" } }

--- An entry of one provider with a dummy key.
--- @param provider string
--- @param extra table|nil
--- @return table
local function entry(provider, extra)
	local value = { id = "e1", provider = provider, token = "k&y" }
	for key, item in pairs(extra or {}) do value[key] = item end
	return value
end

--- The decoded body of a built request.
--- @param remote table
--- @param provider string
--- @param model string
--- @param messages table|nil
--- @param opts table|nil
--- @return table body, table request
local function body_of(remote, provider, model, messages, opts)
	local request = assert(remote.build_request(entry(provider, { model = model }), messages or MESSAGES, opts))
	return Json.decode(request.body), request
end

helpers.describe("api_remote requests: address and headers", function()

	helpers.it("names the path and the key header of each format", function()
		World.run(function(remote)
			local anthropic = remote.endpoint(entry("anthropic"), "m")
			helpers.assert_eq(anthropic.url, "https://api.anthropic.com/v1/messages")
			helpers.assert_eq(anthropic.headers["x-api-key"], "k&y")
			helpers.assert_eq(anthropic.headers["anthropic-version"], "2023-06-01")
			helpers.assert_eq(anthropic.headers["Content-Type"], "application/json")
			helpers.assert_nil(anthropic.headers.Authorization)

			local gemini = remote.endpoint(entry("gemini"), "models/g x")
			helpers.assert_eq(gemini.url,
				"https://generativelanguage.googleapis.com/v1beta/models/g%20x:generateContent?key=k%26y")
			helpers.assert_nil(gemini.headers.Authorization)

			local agent = remote.endpoint(entry("perplexity"), "m")
			helpers.assert_eq(agent.url, "https://api.perplexity.ai/v1/agent")
			helpers.assert_eq(agent.headers.Authorization, "Bearer k&y")

			local backboard = remote.endpoint(entry("backboard"), "m")
			helpers.assert_eq(backboard.url, "https://app.backboard.io/api")
			helpers.assert_eq(backboard.headers["X-API-Key"], "k&y")
			helpers.assert_nil(backboard.headers.Authorization)

			local decisions = remote.endpoint(entry("typesafe"), "m")
			helpers.assert_eq(decisions.url, "https://api.typesafe.ai/v1/systemone")
			helpers.assert_eq(decisions.headers.Authorization, "Bearer k&y")

			local openai = remote.endpoint(entry("openai"), "m")
			helpers.assert_eq(openai.url, "https://api.openai.com/v1/chat/completions")
			helpers.assert_eq(openai.headers.Authorization, "Bearer k&y")
			helpers.assert_eq(openai.format, "openai")
			helpers.assert_eq(openai.provider, "openai")
			helpers.assert_eq(openai.model, "m")
		end)
	end)

	helpers.it("sends no Authorization at all for a keyless loopback server", function()
		World.run(function(remote)
			local keyless = assert(remote.endpoint({ provider = "openai_compat", token = "",
				base_url = "http://127.0.0.1:1234/v1" }, "m"))
			helpers.assert_nil(keyless.headers.Authorization)
			helpers.assert_eq(keyless.url, "http://127.0.0.1:1234/v1/chat/completions")
		end)
	end)

	helpers.it("says why no request can be made", function()
		World.run(function(remote)
			local function refusal(value, model)
				local endpoint, reason = remote.endpoint(value, model)
				helpers.assert_nil(endpoint)
				return reason
			end
			helpers.assert_eq(refusal(nil, "m"), "no API entry")
			helpers.assert_eq(refusal(entry("nobody"), "m"), "unknown provider nobody")
			helpers.assert_eq(refusal(entry("openai", { token = "" }), "m"), "the API key is missing or invalid")
			helpers.assert_eq(refusal(entry("openai"), ""), "no model is configured")
			helpers.assert_eq(refusal(entry("openai"), nil), "no model is configured")
			helpers.assert_true(refusal(entry("azure"), "m"):find("no account address", 1, true) ~= nil)
			helpers.assert_true(type(refusal(entry("openai", { base_url = "https://u:p@host/v1" }), "m")) == "string")
		end)
	end)

end)

helpers.describe("api_remote requests: address and headers (2)", function()

	helpers.it("follows the running local server's scanned address only at the catalogue address", function()
		World.run(function(remote)
			local name = "ai.engine.local_servers.local_servers"
			local previous = package.loaded[name]
			local scan = { running = true, base_url = "http://127.0.0.1:4321/v1" }
			package.loaded[name] = { port_scan = function(id) return id == "lmstudio" and scan or nil end }
			local ok, err = pcall(function()
				local server = assert(remote.provider("lmstudio"))
				local key = { provider = "lmstudio", token = "" }
				helpers.assert_eq(remote.endpoint(key, "m").url, "http://127.0.0.1:4321/v1/chat/completions")
				key.base_url = "http://127.0.0.1:9999/v1"
				helpers.assert_eq(remote.endpoint(key, "m").url, "http://127.0.0.1:9999/v1/chat/completions")
				key.base_url, scan.running = nil, false
				helpers.assert_eq(remote.endpoint(key, "m").url, remote.normalize_base_url(server.base_url) .. "/chat/completions")
				scan.running, scan.base_url = true, nil
				helpers.assert_eq(remote.endpoint(key, "m").url, remote.normalize_base_url(server.base_url) .. "/chat/completions")
			end)
			package.loaded[name] = previous
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("withholds any address from logs", function()
		World.run(function(remote)
			helpers.assert_eq(remote.redact_url("https://secret.example/v1?key=abc"), "<endpoint redacted>")
		end)
	end)

end)

helpers.describe("api_remote requests: bodies", function()

	helpers.it("sends the two turns, the default temperature and budget to an OpenAI shape", function()
		World.run(function(remote)
			local body, request = body_of(remote, "openai", "gpt-4o-mini")
			helpers.assert_eq(body.model, "gpt-4o-mini")
			helpers.assert_eq(body.messages[1].role, "system")
			helpers.assert_eq(body.messages[1].content, "SYS")
			helpers.assert_eq(body.messages[2].content, "USER")
			helpers.assert_eq(#body.messages, 2)
			helpers.assert_eq(body.stream, false)
			helpers.assert_eq(body.temperature, require("ai.engine.bridge").DEFAULT_TEMPERATURE)
			helpers.assert_eq(body.max_tokens, require("ai.engine.prediction.prompt_builder_core").DEFAULT_MAX_TOKENS)
			helpers.assert_eq(request.model, "gpt-4o-mini")
			helpers.assert_eq(request.provider, "openai")
			helpers.assert_eq(request.format, "openai")
			local custom = body_of(remote, "openai", "gpt-4o-mini", MESSAGES, { temperature = "0.7", max_tokens = 9 })
			helpers.assert_eq(custom.temperature, 0.7)
			helpers.assert_eq(custom.max_tokens, 9)
		end)
	end)

	helpers.it("falls back to the provider's default model and takes no messages", function()
		World.run(function(remote)
			local body = Json.decode(remote.build_request(entry("openai", { model = "" }), nil, nil).body)
			helpers.assert_eq(body.model, "gpt-4o-mini")
			helpers.assert_eq(#body.messages, 1)
			helpers.assert_eq(body.messages[1].content, "")
		end)
	end)

	helpers.it("shapes the Anthropic, Gemini and Agent bodies", function()
		World.run(function(remote)
			local anthropic = body_of(remote, "anthropic", "claude-x", MESSAGES, { temperature = 0.4, max_tokens = 11 })
			helpers.assert_eq(anthropic.system, "SYS")
			helpers.assert_eq(anthropic.max_tokens, 11)
			helpers.assert_eq(anthropic.temperature, 0.4)
			helpers.assert_eq(anthropic.messages[1].role, "user")
			helpers.assert_eq(anthropic.messages[1].content, "USER")

			local gemini = body_of(remote, "gemini", "gemini-x", MESSAGES, { temperature = 0.4, max_tokens = 11 })
			helpers.assert_eq(gemini.systemInstruction.parts[1].text, "SYS")
			helpers.assert_eq(gemini.contents[1].role, "user")
			helpers.assert_eq(gemini.contents[1].parts[1].text, "USER")
			helpers.assert_eq(gemini.generationConfig.temperature, 0.4)
			helpers.assert_eq(gemini.generationConfig.maxOutputTokens, 11)

			local agent = body_of(remote, "perplexity", "sonar", MESSAGES, { temperature = 0.4, max_tokens = 11 })
			helpers.assert_eq(agent.input, "USER")
			helpers.assert_eq(agent.instructions, "SYS")
			helpers.assert_eq(agent.max_output_tokens, 11)
			helpers.assert_eq(agent.temperature, 0.4)
		end)
	end)

	helpers.it("refuses a chat body for Backboard, Jev, a missing entry or an unknown provider", function()
		World.run(function(remote)
			for _, id in ipairs({ "backboard", "typesafe" }) do
				local request, reason = remote.build_request(entry(id), MESSAGES)
				helpers.assert_nil(request)
				helpers.assert_eq(reason, remote.provider(id).label .. " is not sent chat completions")
			end
			local _, missing = remote.build_request(nil, MESSAGES)
			helpers.assert_eq(missing, "no API entry")
			local _, unknown = remote.build_request(entry("nobody"), MESSAGES)
			helpers.assert_eq(unknown, "unknown provider nobody")
			local _, key = remote.build_request(entry("openai", { token = "" }), MESSAGES)
			helpers.assert_eq(key, "the API key is missing or invalid")
		end)
	end)

end)

helpers.describe("api_remote requests: bodies (2)", function()

	helpers.it("merges the catalogue's per-model extras and drops a refused temperature", function()
		World.run(function(remote)
			local provider = assert(remote.provider("openai"))
			provider.model_extras["extra-model"] = { reasoning_effort = "low", top_k = 2 }
			local body = body_of(remote, "openai", "extra-model")
			helpers.assert_eq(body.top_k, 2)
			helpers.assert_eq(body.reasoning_effort, "low")
			helpers.assert_nil(body_of(remote, "openai", "other-model").top_k)
			local sampled = body_of(remote, "anthropic", "claude-opus-5", MESSAGES, { temperature = 0.4 })
			helpers.assert_nil(sampled.temperature)
		end)
	end)

	helpers.it("adds a family's thinking control and reports the paths it added", function()
		World.run(function(remote)
			local body = { model = "claude-opus-5" }
			local out, added = remote.complete_body("anthropic", "claude-opus-5", body)
			helpers.assert_eq(out, body)
			helpers.assert_eq(body.thinking.type, "disabled")
			helpers.assert_true(#added > 0)
			local unchanged, none = remote.complete_body("anthropic", "claude-3-haiku", { temperature = 0.3 })
			helpers.assert_eq(unchanged.temperature, 0.3)
			helpers.assert_eq(#none, 0)
			local ok, err = pcall(remote.complete_body, "nobody", "m", {})
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("unknown provider nobody", 1, true) ~= nil)
		end)
	end)

	helpers.it("adds the local servers' request fields to their OpenAI bodies only", function()
		World.run(function(remote)
			local server = assert(remote.provider("lmstudio"))
			local name, value = next(server.request_fields)
			helpers.assert_true(name ~= nil, "the local catalogue declares a request field")
			local body = remote.complete_body("lmstudio", "plain-model", {})
			helpers.assert_eq(Json.encode(body[name]), Json.encode(value))
			helpers.assert_nil(remote.complete_body("openai", "plain-model", {})[name])
		end)
	end)

	helpers.it("answers Ollama's think value from the model families", function()
		World.run(function(remote)
			helpers.assert_eq(remote.ollama_think("plain-model"), false)
			helpers.assert_eq(remote.ollama_think("gpt-oss:20b"), "low")
		end)
	end)

end)

helpers.describe("api_remote requests: what an answer says", function()

	helpers.it("reads the text of an answer and nil when there is none", function()
		World.run(function(remote)
			helpers.assert_eq(remote.extract_text("openai", '{"choices":[{"message":{"content":"ok"}}]}'), "ok")
			helpers.assert_nil(remote.extract_text("openai", '{"choices":[{"message":{"content":""}}]}'))
			helpers.assert_nil(remote.extract_text("openai", "nope"))
		end)
	end)

	helpers.it("reads a provider's explanation from each shape, cut to 200 bytes", function()
		World.run(function(remote)
			local say = remote.server_message
			helpers.assert_eq(say('{"error":{"message":"bad key"}}'), "bad key")
			helpers.assert_eq(say('{"message":"slow down"}'), "slow down")
			helpers.assert_eq(say('{"error":"plain text","message":5}'), "plain text")
			helpers.assert_eq(say('{"message":"' .. string.rep("a", 250) .. '"}'), string.rep("a", 200))
			helpers.assert_nil(say('{"message":""}'))
			helpers.assert_nil(say('{"error":{"code":1}}'))
			helpers.assert_nil(say("<html>"))
			helpers.assert_nil(say(nil))
		end)
	end)

end)

--- The refusal a provider answers when it does not take a field.
--- @return table
local function refusal()
	return { status = 400, error_body = '{"error":{"message":"Unsupported parameter: reasoning_effort"}}' }
end

--- One OpenAI request whose body carries the reasoning control.
--- @param remote table
--- @return table body, table added
local function reasoning_body(remote)
	local body, added = remote.complete_body("openai", "gpt-oss-20b", {})
	assert(body.reasoning_effort ~= nil, "the fixture model takes a reasoning effort")
	return body, added
end

helpers.describe("api_remote requests: refused thinking fields", function()

	helpers.it("removes a refused field, stores it, and never sends it again", function()
		World.run(function(remote, world)
			local body, added = reasoning_body(remote)
			helpers.assert_eq(remote.thinking_refusal("openai", "gpt-oss-20b", nil, added, body), false)
			helpers.assert_eq(remote.thinking_refusal("openai", "gpt-oss-20b", { status = 500 }, added, body), false)
			helpers.assert_eq(remote.thinking_refusal("openai", "gpt-oss-20b", refusal(), added, body), true)
			helpers.assert_nil(body.reasoning_effort)
			local stored = Json.decode(assert(io.open(world.refused_file, "r")):read("*a"))
			helpers.assert_true(stored["openai|gpt-oss-20b"].reasoning_effort ~= nil)
			helpers.assert_nil(io.open(world.refused_file .. ".tmp", "r"), "the staging file is renamed")
			remote._reset_for_test(world.refused_file)
			helpers.assert_nil(remote.complete_body("openai", "gpt-oss-20b", {}).reasoning_effort,
				"the stored refusal is read back")
		end)
	end)

	helpers.it("forgets refusals whose file cannot be read as JSON", function()
		World.run(function(remote, world)
			local file = assert(io.open(world.refused_file, "w"))
			file:write("{broken")
			file:close()
			helpers.assert_true(remote.complete_body("openai", "gpt-oss-20b", {}).reasoning_effort ~= nil)
			helpers.assert_true(World.logged(world, "error", "refused thinking fields are unreadable"))
		end)
	end)

	helpers.it("keeps an existing staging file and says the refusal was not saved", function()
		World.run(function(remote, world)
			local staged = world.refused_file .. ".tmp"
			local file = assert(io.open(staged, "w"))
			file:write("foreign")
			file:close()
			local body, added = reasoning_body(remote)
			helpers.assert_eq(remote.thinking_refusal("openai", "gpt-oss-20b", refusal(), added, body), true)
			local kept = assert(io.open(staged, "r"))
			local text = kept:read("*a")
			kept:close()
			os.remove(staged)
			helpers.assert_eq(text, "foreign")
			helpers.assert_nil(io.open(world.refused_file, "r"))
			helpers.assert_true(World.logged(world, "error", "could not be saved"))
		end)
	end)

	helpers.it("creates the state folder before writing", function()
		World.run(function(remote)
			local folder = os.tmpname()
			os.remove(folder)
			local path = folder .. "/refused.json"
			remote._reset_for_test(path)
			local body, added = reasoning_body(remote)
			remote.thinking_refusal("openai", "gpt-oss-20b", refusal(), added, body)
			local file = io.open(path, "r")
			local text = file and file:read("*a")
			if file then file:close() end
			os.remove(path)
			os.remove(folder)
			helpers.assert_true(text ~= nil and text:find("reasoning_effort", 1, true) ~= nil)
		end)
	end)

end)
