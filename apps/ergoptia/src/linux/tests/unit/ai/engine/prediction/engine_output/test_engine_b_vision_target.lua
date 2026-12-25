--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_vision_target.lua

--- ==============================================================================
--- MODULE: Screen Reading Request, Configuration And Target
--- DESCRIPTION:
--- Which vision.json is admitted, which backends are offered, and where a
--- request goes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.vision_request_world")
local Json = require("core.text.engine.json")
local with_module, valid_config, LOCAL_URL, MODULE = World.with_module, World.valid_config, World.LOCAL_URL, World.MODULE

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
			helpers.assert_eq(tostring(err):match("^.*/([%w_]+%.lua):%d+: (.*)$"), "test_engine_b_vision_target.lua",
				"the caller without a callback is blamed")
			helpers.assert_contains(err, ": vision_request.prepare_target requires a callback")
		end)
	end)
end)

helpers.describe("vision request: where a request goes, part 2", function()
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
