--- tests/unit/ai/engine/ollama/test_bridge_contract_outcomes.lua

--- ==============================================================================
--- MODULE: Linux LLM Bridge Contract Outcomes
--- DESCRIPTION:
--- The bridge's boundaries: which origins and model tags it accepts, which
--- payload and response shapes it produces or refuses, and the defaults it
--- shares with the other drivers, compared with the shared file itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("ai.engine.bridge")
local Json = require("core.text.engine.json")

local ORIGIN = "http://127.0.0.1:11435"

helpers.describe("LLM bridge shared defaults", function()
	helpers.it("equals the shared defaults file", function()
		local path = require("core.fs.engine.paths").shared("ai/data/defaults.json")
		local handle = assert(io.open(path, "r"))
		local shared = assert(Json.decode(handle:read("*a")))
		handle:close()
		helpers.assert_eq(Bridge.TEST_PREDICTION_TEMPERATURE, shared.llm_test_prediction_temperature)
		helpers.assert_eq(Bridge.DEFAULT_DISABLE_PASSWORD_FIELDS, shared.llm_disable_password_fields)
		helpers.assert_eq(Bridge.DEFAULT_DISABLE_URL_BARS, shared.llm_disable_url_bars)
	end)
end)

helpers.describe("LLM bridge origins and tags", function()
	helpers.it("accepts both port bounds and a port given as text, and nothing beyond", function()
		helpers.assert_eq(Bridge.resolve_base_url(1024), "http://127.0.0.1:1024")
		helpers.assert_eq(Bridge.resolve_base_url(65535), "http://127.0.0.1:65535")
		helpers.assert_eq(Bridge.resolve_base_url("12000"), "http://127.0.0.1:12000")
		helpers.assert_eq(Bridge.resolve_base_url(1023), "")
		helpers.assert_eq(Bridge.resolve_base_url(65536), "")
	end)

	helpers.it("builds the pull endpoint and accepts an https origin", function()
		helpers.assert_eq(Bridge.ollama_endpoint(ORIGIN, "pull"), ORIGIN .. "/api/pull")
		helpers.assert_eq(Bridge.ollama_endpoint("https://host:2000/", "chat"), "https://host:2000/api/chat")
	end)

	helpers.it("refuses a non-text origin and one holding a space", function()
		helpers.assert_nil(Bridge.ollama_endpoint(nil, "chat"))
		helpers.assert_nil(Bridge.ollama_endpoint(11435, "chat"))
		helpers.assert_nil(Bridge.ollama_endpoint("http://host name", "chat"))
	end)

	helpers.it("accepts hyphens and dots in a tag, refusing empty and non-text values", function()
		helpers.assert_true(Bridge.valid_ollama_tag("qwen3-coder:0.6b"))
		helpers.assert_true(Bridge.valid_ollama_tag("hf.co/user/repo:Q4_K_M"))
		helpers.assert_eq(Bridge.valid_ollama_tag(""), false)
		helpers.assert_eq(Bridge.valid_ollama_tag(5), false)
		helpers.assert_eq(Bridge.valid_ollama_tag(nil), false)
	end)
end)

helpers.describe("LLM bridge payload", function()
	helpers.it("substitutes only the first context placeholder", function()
		local payload = Bridge.build_payload("abc", { system_prompt = "A {context} B {context}" })
		helpers.assert_eq(payload.messages[1].content, "A abc B {context}")
	end)

	helpers.it("sends no empty system message and an empty text for no buffer", function()
		local payload = Bridge.build_payload(nil, { system_prompt = "" })
		helpers.assert_eq(#payload.messages, 1)
		helpers.assert_eq(payload.messages[1].role, "user")
		helpers.assert_eq(payload.messages[1].content, "")
	end)

	helpers.it("sends the thinking level the model's family needs", function()
		local name = "ai.engine.api.api_remote"
		local saved = package.loaded[name]
		package.loaded[name] = { ollama_think = function(model) return model == "m" and "low" or false end }
		local ok, payload = pcall(Bridge.build_payload, "a", { model = "m" })
		package.loaded[name] = saved
		assert(ok, payload)
		helpers.assert_eq(payload.think, "low")
	end)

	helpers.it("passes the configuration to the request parameters", function()
		helpers.assert_eq(Bridge.build_request_params("abc", { num_predictions = 7 }).num_predictions, 7)
	end)
end)

helpers.describe("LLM bridge responses", function()
	helpers.it("answers nil for every shape that carries no text", function()
		for _, body in ipairs({ "5", '{"message":{"content":5}}', '{"response":5}' }) do
			helpers.assert_nil(Bridge.parse_response(body), body)
		end
		helpers.assert_nil(Bridge.parse_response(nil))
		helpers.assert_nil(Bridge.parse_response(5))
	end)

	helpers.it("treats a structured stream error as an error", function()
		local content, err = Bridge.parse_stream_line('{"error":{"code":1},"done":true}')
		helpers.assert_nil(content)
		helpers.assert_eq(err, "Ollama reported a stream error")
	end)
end)
