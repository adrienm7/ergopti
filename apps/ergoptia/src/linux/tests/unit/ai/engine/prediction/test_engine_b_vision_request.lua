--- tests/unit/ai/engine/prediction/test_engine_b_vision_request.lua

--- ==============================================================================
--- MODULE: Screen Reading Requests, Boundary By Boundary
--- DESCRIPTION:
--- ai/engine/prediction/vision_request.lua driven through its public functions
--- with every neighbour scripted: the shared file read, the provider client,
--- the stored API entries, the local Ollama address, the model probe and the
--- HTTP client. Covers which configuration is admitted, where a request goes,
--- and that one request is answered exactly once whatever the transport does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "ai.engine.prediction.vision_request"
local REPLACED = {
	MODULE, "core.logger.engine.shim", "core.fs.engine.paths", "core.text.engine.toml_codec.writer",
	"core.i18n.engine.i18n", "core.network.adapters.http_client", "ai.engine.api.api_remote",
	"ai.engine.settings.api_entries", "ai.engine.settings.profiles", "ai.engine.bridge",
	"ai.engine.ollama.local_model_probe",
}
local LOCAL_URL = "http://127.0.0.1:11434"

--- The smallest vision.json parse_config admits, decoded, fresh for each call.
--- @return table config
local function valid_config()
	return { screen_tag = "SCREEN:", answer_tag = "ANSWER:", image_mime = "image/png", read_prompt = "Read",
		max_image_edge = 1, read_max_tokens = 1, answer_max_tokens = 1, default_models = { ["local"] = "eye", acme = "acme-v" },
		answers = { { id = "reply", prompt = "Reply" } }, error_answers = { { id = "cause", prompt = "Why" } } }
end

--- Runs body with a fresh module over scripted neighbours.
--- @param opts table|nil { entries?, active?, base_url?, resolved_url?, no_file?, status? }
--- @param body function Receives the module and the world of recorded calls.
local function with_module(opts, body)
	opts = opts or {}
	local restore = helpers.keep_loaded(REPLACED)
	local world = { errors = {}, infos = {}, posts = {}, cancels = {}, probes = {}, done = {}, resolved = {}, reads = {},
		uses = {}, access = {}, status = opts.status or "ok", post_result = true, cancel_result = true }
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, format, ...)
		world.errors[#world.errors + 1] = { tag = tag, text = string.format(format, ...) }
	end
	logger.info = function(tag, format, ...)
		world.infos[#world.infos + 1] = { tag = tag, text = string.format(format, ...) }
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		world.resolved[#world.resolved + 1] = relative
		return not opts.no_file and "/shared/" .. relative or nil
	end }
	package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function(path)
		world.reads[#world.reads + 1] = path
		return Json.encode(valid_config()), world.status
	end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
	package.loaded["core.network.adapters.http_client"] = {
		post = function(url, headers, encoded, callback, options)
			world.posts[#world.posts + 1] = { url = url, headers = headers, body = Json.decode(encoded),
				callback = callback, options = options }
			return world.post_result
		end,
		cancel = function(owner)
			world.cancels[#world.cancels + 1] = owner
			return world.cancel_result
		end,
	}
	package.loaded["ai.engine.api.api_remote"] = {
		provider = function(id) return (id == "acme" or id == "blind") and { id = id } or nil end,
		serves = function(id, use) return id == "acme" and use == "vision" end,
		providers_for = function(use)
			world.uses[#world.uses + 1] = use
			return { { id = "acme", label = "Acme" }, { id = "zeta", label = "Zeta" } }
		end,
		endpoint = function(entry, model)
			return { url = "https://acme.test/v1", headers = {}, format = "openai", provider = entry.provider,
				model = model, entry = entry }
		end,
		prepare_access = function(entry, on_ready)
			world.access[#world.access + 1] = { entry = entry, on_ready = on_ready }
		end,
		complete_body = function(provider, model, request_body)
			world.completed = { provider = provider, model = model }
			request_body.thinking = "off"
			world.added = { "thinking" }
			return request_body, world.added
		end,
		thinking_refusal = function(provider, model, result, added, request_body)
			world.refusals = (world.refusals or 0) + 1
			world.refusal_args = { provider = provider, model = model, result = result, added = added }
			if result.refuses_thinking then request_body.thinking = nil; return true end
			return false
		end,
		extract_text = function(format, text) return format == "openai" and text or nil end,
		server_message = function(text) return text and "said " .. text or nil end,
		redact_url = function() return "<redacted>" end,
	}
	package.loaded["ai.engine.settings.api_entries"] = {
		active = function() return opts.active end,
		list = function() return opts.entries or {} end,
	}
	package.loaded["ai.engine.settings.profiles"] = { get_base_url = function() return opts.base_url end }
	package.loaded["ai.engine.bridge"] = {
		resolve_base_url = function() return opts.resolved_url or LOCAL_URL end,
		ollama_endpoint = function(base, path)
			if base == "bad" then return nil end
			return base .. "/api/" .. path
		end,
	}
	package.loaded["ai.engine.ollama.local_model_probe"] = {
		verify = function(base_url, model, owner, callback)
			world.probes[#world.probes + 1] = { base_url = base_url, model = model, owner = owner, callback = callback }
			return true
		end,
	}
	package.loaded[MODULE] = nil

	--- Records one answer of a request.
	function world.on_done(text, err) world.done[#world.done + 1] = { text = text, err = err } end

	local ok, err = pcall(body, require(MODULE), world)
	restore()
	if not ok then error(err, 0) end
end

--- @return table target A provider's target, as resolve_target returns it.
local function remote_target()
	return { url = "https://acme.test/v1", headers = { Key = "k" }, format = "openai", provider = "acme", model = "acme-v" }
end

--- @return table target The local server's target.
local function local_target()
	return { url = LOCAL_URL .. "/api/chat", headers = {}, format = "ollama", base_url = LOCAL_URL }
end





-- ====================================================
-- ====================================================
-- ================= 1/ Configuration =================
-- ====================================================
-- ====================================================

helpers.describe("vision request: what vision.json must hold", function()
	helpers.it("admits the smallest valid file and refuses each broken field by name", function()
		with_module(nil, function(Request)
			local parsed, none = Request.parse_config(Json.encode(valid_config()))
			helpers.assert_nil(none)
			helpers.assert_eq(parsed.answers[1].id, "reply")
			local cases = {}
			for _, key in ipairs({ "screen_tag", "answer_tag", "image_mime", "read_prompt" }) do
				cases[#cases + 1] = { key, "", "vision.json has no " .. key }
				cases[#cases + 1] = { key, 3, "vision.json has no " .. key }
			end
			for _, key in ipairs({ "max_image_edge", "read_max_tokens", "answer_max_tokens" }) do
				for _, value in ipairs({ 0, 2.5, "9" }) do
					cases[#cases + 1] = { key, value, "vision.json " .. key .. " is not a positive integer" }
				end
			end
			cases[#cases + 1] = { "default_models", "x", "vision.json has no default_models" }
			for _, list in ipairs({ "answers", "error_answers" }) do
				cases[#cases + 1] = { list, "x", "vision.json has no " .. list }
				cases[#cases + 1] = { list, Json.decode("[]"), "vision.json has no " .. list }
				for _, broken in ipairs({ "x", { prompt = "p" }, { id = "b", prompt = 2 }, { id = "b", prompt = "" } }) do
					cases[#cases + 1] = { list, { { id = "a", prompt = "p" }, broken },
						"vision.json " .. list .. " entry 2 is invalid" }
				end
			end
			for index, case in ipairs(cases) do
				local config = valid_config()
				config[case[1]] = case[2]
				local refused, reason = Request.parse_config(Json.encode(config))
				helpers.assert_nil(refused, "case " .. index)
				helpers.assert_eq(reason, case[3], "case " .. index)
			end
			local larger = valid_config()
			larger.max_image_edge = 1568
			helpers.assert_not_nil(Request.parse_config(Json.encode(larger)))
			for _, text in ipairs({ "", "12", "{" }) do
				local refused, reason = Request.parse_config(text)
				helpers.assert_nil(refused)
				helpers.assert_eq(reason, "vision.json is missing or not JSON")
			end
			helpers.assert_eq(select(2, Request.parse_config(nil)), "vision.json is missing or not JSON")
		end)
	end)

	helpers.it("reads the shared file once, and again after a reset", function()
		with_module(nil, function(Request, world)
			local config = Request.config()
			helpers.assert_eq(config.default_models["local"], "eye")
			helpers.assert_eq(world.resolved[1], "ai/data/vision.json")
			helpers.assert_eq(world.reads[1], "/shared/ai/data/vision.json")
			helpers.assert_eq(Request.config(), config)
			helpers.assert_eq(#world.reads, 1)
			Request._reset_for_test()
			helpers.assert_not_nil(Request.config())
			helpers.assert_eq(#world.reads, 2)
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("a failed read is an installation fault: logged, never used", function()
		with_module({ status = "refused" }, function(Request, world)
			helpers.assert_nil(Request.config())
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq(world.errors[1].tag, MODULE)
			helpers.assert_contains(world.errors[1].text, "vision.json is missing or not JSON")
			world.status = "ok"
			helpers.assert_not_nil(Request.config(), "a repaired file loads")
		end)
		with_module({ no_file = true }, function(Request, world)
			helpers.assert_nil(Request.config())
			helpers.assert_eq(#world.reads, 0, "an unresolved path is not read")
		end)
	end)
end)

helpers.describe("vision request: the backends the editors offer", function()
	helpers.it("lists the local server, then the providers of the use with their default models", function()
		with_module(nil, function(Request, world)
			local choices = Request.backend_choices()
			helpers.assert_eq(world.uses[1], "vision")
			helpers.assert_eq(#choices, 3)
			helpers.assert_eq(choices[1].value, "local")
			helpers.assert_eq(choices[1].label, "<llm.vision.local_backend>")
			helpers.assert_eq(choices[1].defaultModel, "eye")
			helpers.assert_eq(choices[2].value, "acme")
			helpers.assert_eq(choices[2].label, "Acme")
			helpers.assert_eq(choices[2].defaultModel, "acme-v")
			helpers.assert_eq(choices[3].defaultModel, "", "a backend without a default says so")
		end)
	end)

	helpers.it("uses the caller's defaults and use without reading vision.json", function()
		with_module(nil, function(Request, world)
			local choices = Request.backend_choices({ zeta = "z1" }, "chat")
			helpers.assert_eq(world.uses[1], "chat")
			helpers.assert_eq(choices[1].defaultModel, "")
			helpers.assert_eq(choices[2].defaultModel, "")
			helpers.assert_eq(choices[3].defaultModel, "z1")
			helpers.assert_eq(#world.reads, 0)
		end)
	end)

	helpers.it("still lists the backends, without defaults, when vision.json cannot be read", function()
		with_module({ no_file = true }, function(Request)
			local choices = Request.backend_choices()
			helpers.assert_eq(#choices, 3)
			helpers.assert_eq(choices[1].defaultModel, "")
		end)
	end)
end)





-- ===========================================================
-- ===========================================================
-- ======================== 2/ Target ========================
-- ===========================================================
-- ===========================================================

helpers.describe("vision request: where a request goes", function()
	helpers.it("prefers the active entry of the provider, else its first stored one", function()
		local first, second = { id = 1, provider = "acme" }, { id = 2, provider = "acme" }
		local other = { id = 3, provider = "blind" }
		with_module({ active = second, entries = { other, first, second } }, function(Request)
			helpers.assert_eq(Request.entry_for("acme"), second)
			helpers.assert_eq(Request.entry_for("blind"), other)
			helpers.assert_nil(Request.entry_for("zeta"))
		end)
		with_module({ active = other, entries = { other, first, second } }, function(Request)
			helpers.assert_eq(Request.entry_for("acme"), first)
		end)
		with_module({ entries = { first } }, function(Request)
			helpers.assert_eq(Request.entry_for("acme"), first, "no active entry at all")
		end)
	end)

	helpers.it("sends the local backend to the profile's Ollama, else to the resolved one", function()
		with_module({ base_url = "http://10.0.0.2:1" }, function(Request)
			local target, reason = Request.resolve_target("local", "eye")
			helpers.assert_nil(reason)
			helpers.assert_eq(target.url, "http://10.0.0.2:1/api/chat")
			helpers.assert_eq(target.base_url, "http://10.0.0.2:1")
			helpers.assert_eq(target.format, "ollama")
			helpers.assert_eq(target.headers["Content-Type"], "application/json")
		end)
		with_module({ resolved_url = "http://10.0.0.3:1" }, function(Request)
			helpers.assert_eq(Request.resolve_target("local", "eye").base_url, "http://10.0.0.3:1")
		end)
		with_module({ base_url = "bad" }, function(Request)
			local target, reason = Request.resolve_target("local", "eye")
			helpers.assert_nil(target)
			helpers.assert_eq(reason, "invalid Ollama origin")
		end)
	end)

	helpers.it("refuses an unknown provider, one that reads no image, and one without a key", function()
		with_module({ entries = { { provider = "blind" } } }, function(Request)
			for backend, expected in pairs({ nope = "unknown provider nope", blind = "the provider blind reads no image",
				acme = "no API key is stored for acme" }) do
				local target, reason = Request.resolve_target(backend, "m")
				helpers.assert_nil(target)
				helpers.assert_eq(reason, expected)
			end
		end)
	end)

	helpers.it("sends a provider to its endpoint, with the stored entry and the model", function()
		local entry = { provider = "acme" }
		with_module({ entries = { entry } }, function(Request)
			local target = Request.resolve_target("acme", "acme-x")
			helpers.assert_eq(target.entry, entry)
			helpers.assert_eq(target.model, "acme-x")
		end)
	end)

	helpers.it("prepare_target answers at once without a key to exchange", function()
		with_module({ active = { provider = "local" } }, function(Request, world)
			local got = {}
			Request.prepare_target("local", "eye", function(target, reason) got[#got + 1] = { target, reason } end)
			helpers.assert_eq(got[1][1].url, LOCAL_URL .. "/api/chat")
			Request.prepare_target("acme", "m", function(target, reason) got[#got + 1] = { target, reason } end)
			helpers.assert_nil(got[2][1])
			helpers.assert_eq(got[2][2], "no API key is stored for acme")
			helpers.assert_eq(#world.access, 0)
			local ok, err = pcall(function()
				local target = Request.prepare_target("local", "eye")
				return target
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):match("^.*/([%w_]+%.lua):%d+: (.*)$"), "test_engine_b_vision_request.lua",
				"the caller without a callback is blamed")
			helpers.assert_contains(err, ": vision_request.prepare_target requires a callback")
		end)
	end)

	helpers.it("prepare_target waits for the access token, then resolves or tells the refusal", function()
		local entry = { provider = "acme" }
		with_module({ entries = { entry } }, function(Request, world)
			local got = {}
			local function on_target(target, reason) got[#got + 1] = { target = target, reason = reason } end
			Request.prepare_target("acme", "acme-x", on_target)
			helpers.assert_eq(world.access[1].entry, entry)
			helpers.assert_eq(#got, 0, "nothing before the exchange settles")
			world.access[1].on_ready(true)
			helpers.assert_eq(#got, 1)
			helpers.assert_eq(got[1].target.model, "acme-x")
			Request.prepare_target("acme", "acme-x", on_target)
			world.access[2].on_ready(false, "key refused")
			helpers.assert_eq(#got, 2, "answered once")
			helpers.assert_nil(got[2].target)
			helpers.assert_eq(got[2].reason, "key refused")
			Request.prepare_target("acme", "acme-x", on_target)
			world.access[3].on_ready(false)
			helpers.assert_eq(got[3].reason, "the access token could not be fetched")
		end)
	end)
end)





-- ========================================================
-- ========================================================
-- ===================== 3/ Transport =====================
-- ========================================================
-- ========================================================

helpers.describe("vision request: sending to a provider", function()
	helpers.it("completes the body, posts it under its own owner and returns the text", function()
		with_module(nil, function(Request, world)
			helpers.assert_eq(Request.send(remote_target(), { n = 1 }, world.on_done), true)
			local post = world.posts[1]
			helpers.assert_eq(world.completed.provider, "acme")
			helpers.assert_eq(world.completed.model, "acme-v")
			helpers.assert_eq(post.url, "https://acme.test/v1")
			helpers.assert_eq(post.headers.Key, "k")
			helpers.assert_eq(post.body.thinking, "off")
			helpers.assert_eq(post.options.owner, "llm_vision")
			helpers.assert_eq(post.options.timeout_ms, require("core.timing.engine.timings").ms("llm", "request_timeout_ms"))
			helpers.assert_eq(#world.probes, 0, "a provider's model is not probed locally")
			helpers.assert_eq(world.infos[1].tag, MODULE)
			post.callback({ ok = true, status = 200, body = "seen" })
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].text, "seen")
			helpers.assert_nil(world.done[1].err)
			post.callback({ ok = true, status = 200, body = "again" })
			helpers.assert_eq(#world.done, 1, "one answer per request")
			helpers.assert_eq(#world.cancels, 0)
		end)
	end)

	helpers.it("a transport that refuses the post is reported to the caller", function()
		with_module(nil, function(Request, world)
			world.post_result = false
			helpers.assert_eq(Request.send(remote_target(), {}, world.on_done), false)
		end)
	end)

	helpers.it("tells the status, the server's message or the transport's error", function()
		local cases = {
			{ { ok = false, status = 500 }, "HTTP 500" },
			{ { ok = false, status = 429, error_body = "slow" }, "HTTP 429: said slow" },
			{ { ok = false, status = 0, error = "timeout" }, "timeout" },
			{ { ok = false, status = 0 }, "transport failed" },
			{ "broken", "transport failed" },
			{ { status = 200, body = "text without ok" }, "HTTP 200" },
			{ { ok = true, status = 200, body = "" }, "the response holds no answer text" },
			{ { ok = true, status = 200 }, "the response holds no answer text" },
		}
		for index, case in ipairs(cases) do
			with_module(nil, function(Request, world)
				Request.send(remote_target(), {}, world.on_done)
				world.posts[1].callback(case[1])
				helpers.assert_eq(#world.done, 1, "case " .. index)
				helpers.assert_nil(world.done[1].text)
				helpers.assert_eq(world.done[1].err, case[2], "case " .. index)
			end)
		end
	end)

	helpers.it("sends once more without a refused thinking field, and only once", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), { n = 1 }, world.on_done)
			local refusal = { ok = false, status = 400, refuses_thinking = true }
			world.posts[1].callback(refusal)
			helpers.assert_eq(world.refusal_args.provider, "acme")
			helpers.assert_eq(world.refusal_args.model, "acme-v")
			helpers.assert_eq(world.refusal_args.result, refusal)
			helpers.assert_eq(world.refusal_args.added, world.added)
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(#world.done, 0, "the first refusal is not an answer")
			local again = world.posts[2]
			helpers.assert_nil(again.body.thinking)
			helpers.assert_eq(again.body.n, 1)
			helpers.assert_eq(again.url, "https://acme.test/v1")
			helpers.assert_eq(again.headers.Key, "k")
			helpers.assert_eq(again.options.owner, "llm_vision")
			helpers.assert_eq(again.options.timeout_ms, world.posts[1].options.timeout_ms)
			again.callback(refusal)
			helpers.assert_eq(#world.posts, 2, "never a third request")
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)

	helpers.it("answers with the refusal when the second request cannot leave", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.post_result = false
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.posts, 2)
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)

	helpers.it("a second request answered while its post is refused is told once", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			package.loaded["core.network.adapters.http_client"].post = function(_, _, _, callback)
				callback({ ok = true, status = 200, body = "seen" })
				return false
			end
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].text, "seen")
		end)
	end)

	helpers.it("a body that cannot be encoded is refused before any request", function()
		with_module(nil, function(Request, world)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, sent = pcall(Request.send, remote_target(), {}, world.on_done)
			Json.encode = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(sent, false)
			helpers.assert_eq(world.done[1].err, "request could not be encoded")
			helpers.assert_nil(world.done[1].text)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	helpers.it("answers with the refusal when the shortened body cannot be encoded", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			local original = Json.encode
			Json.encode = function() return nil end
			local ok, err = pcall(world.posts[1].callback, { ok = false, status = 400, refuses_thinking = true })
			Json.encode = original
			helpers.assert_eq(ok, true, tostring(err))
			helpers.assert_eq(#world.posts, 1)
			helpers.assert_eq(world.done[1].err, "HTTP 400")
		end)
	end)
end)

helpers.describe("vision request: sending to the local server", function()
	helpers.it("probes the model first, then posts and reads the message content", function()
		with_module(nil, function(Request, world)
			helpers.assert_eq(Request.send(local_target(), { model = "eye" }, world.on_done), true)
			helpers.assert_eq(#world.posts, 0, "nothing leaves before the model is known")
			helpers.assert_nil(world.completed, "the provider rules do not apply")
			helpers.assert_eq(world.probes[1].base_url, LOCAL_URL)
			helpers.assert_eq(world.probes[1].model, "eye")
			helpers.assert_eq(world.probes[1].owner, "llm_vision")
			world.probes[1].callback(true)
			helpers.assert_eq(world.posts[1].url, LOCAL_URL .. "/api/chat")
			world.posts[1].callback({ ok = true, status = 200, body = '{"message":{"content":"seen"}}' })
			helpers.assert_eq(world.done[1].text, "seen")
		end)
	end)

	helpers.it("an unreadable answer holds no text", function()
		for _, body in ipairs({ "not json", "12", "{}", '{"message":"x"}', '{"message":{"content":7}}',
			'{"message":{"content":""}}', false }) do
			with_module(nil, function(Request, world)
				Request.send(local_target(), { model = "eye" }, world.on_done)
				world.probes[1].callback(true)
				world.posts[1].callback({ ok = true, status = 200, body = body or nil })
				helpers.assert_eq(#world.done, 1)
				helpers.assert_nil(world.done[1].text)
				helpers.assert_eq(world.done[1].err, "the response holds no answer text")
			end)
		end
	end)

	helpers.it("a missing model is named, before the request or when the server says so", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[1].callback(false)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 1)
			helpers.assert_eq(world.done[1].err.reason, "model_missing")
			helpers.assert_eq(world.done[1].err.model, "eye")
			helpers.assert_eq(world.done[1].err.base_url, LOCAL_URL)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[2].callback(true)
			world.posts[1].callback({ ok = false, status = 404, error_body = '{"error":"model \'eye\' not found"}' })
			helpers.assert_eq(#world.done, 2)
			helpers.assert_eq(world.done[2].err.reason, "model_missing")
			helpers.assert_eq(world.done[2].err.base_url, LOCAL_URL)
			helpers.assert_nil(world.refusals, "no provider rule judges a local refusal")
		end)
	end)

	helpers.it("a provider's 404 is never a missing local model", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.posts[1].callback({ ok = false, status = 404, error_body = '{"error":"model \'eye\' not found"}' })
			helpers.assert_eq(type(world.done[1].err), "string")
			helpers.assert_contains(world.done[1].err, "HTTP 404")
		end)
	end)

	helpers.it("an unknown model list is a failure, not a request", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			world.probes[1].callback(nil, "model_list_unavailable")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 1)
			helpers.assert_nil(world.done[1].text)
			helpers.assert_eq(world.done[1].err, "model_list_unavailable")
		end)
	end)
end)

helpers.describe("vision request: one request at a time", function()
	helpers.it("a newer request withdraws the one in flight, whose answers are dropped", function()
		with_module(nil, function(Request, world)
			local old = {}
			Request.send(remote_target(), { n = 1 }, function(text) old[#old + 1] = text end)
			helpers.assert_eq(Request.send(remote_target(), { n = 2 }, world.on_done), true)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_eq(world.cancels[1], "llm_vision")
			world.posts[1].callback({ ok = true, status = 200, body = "late" })
			helpers.assert_eq(#old, 0)
			helpers.assert_eq(#world.done, 0)
			world.posts[2].callback({ ok = true, status = 200, body = "fresh" })
			helpers.assert_eq(world.done[1].text, "fresh")
		end)
	end)

	helpers.it("a refused cancellation keeps the request in flight and sends nothing new", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, world.on_done)
			world.cancel_result = false
			helpers.assert_eq(Request.cancel(), false)
			helpers.assert_eq(Request.send(remote_target(), {}, world.on_done), false)
			helpers.assert_eq(#world.posts, 1)
			world.posts[1].callback({ ok = true, status = 200, body = "kept" })
			helpers.assert_eq(world.done[1].text, "kept")
		end)
	end)

	helpers.it("a cancelled request answers nobody, neither from its probe nor from its post", function()
		with_module(nil, function(Request, world)
			Request.send(local_target(), { model = "eye" }, world.on_done)
			helpers.assert_eq(Request.cancel(), true)
			world.probes[1].callback(true)
			world.probes[1].callback(false)
			world.probes[1].callback(nil, "late")
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_eq(#world.done, 0)
			Request.send(remote_target(), {}, world.on_done)
			helpers.assert_eq(#world.cancels, 1, "a settled cancellation leaves nothing to withdraw")
			Request.cancel()
			world.posts[1].callback({ ok = false, status = 400, refuses_thinking = true })
			helpers.assert_eq(#world.posts, 1, "a withdrawn request is never sent again")
			helpers.assert_eq(#world.done, 0)
		end)
	end)

	helpers.it("a request may be sent from the answer of the previous one", function()
		with_module(nil, function(Request, world)
			Request.send(remote_target(), {}, function()
				world.nested = Request.send(remote_target(), {}, world.on_done)
			end)
			world.posts[1].callback({ ok = true, status = 200, body = "one" })
			helpers.assert_eq(world.nested, true)
			helpers.assert_eq(#world.cancels, 0, "the finished request is not cancelled")
			world.posts[2].callback({ ok = true, status = 200, body = "two" })
			helpers.assert_eq(world.done[1].text, "two")
		end)
	end)
end)
