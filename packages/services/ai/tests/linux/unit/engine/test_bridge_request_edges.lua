--- tests/unit/ai/engine/test_bridge_request_edges.lua

--- ==============================================================================
--- MODULE: Ollama Bridge Request Edges
--- DESCRIPTION:
--- Tags with no character are refused, a system prompt naming the context gets
--- what was typed, or nothing, and an empty answer body carries no text.
--- ==============================================================================

local helpers = require("tests.helpers")

local Bridge = require("ai.engine.bridge")

local function system_of(prompt, buffer)
	local payload = Bridge.build_payload(buffer, { model = "m:2b", system_prompt = prompt })
	return payload.messages[1].content
end

helpers.describe("Ollama bridge edges", function()
	helpers.it("admits a tag only when it has characters of a tag", function()
		helpers.assert_eq(Bridge.valid_ollama_tag(""), false)
		helpers.assert_eq(Bridge.valid_ollama_tag("qwen:2b"), true)
	end)

	helpers.it("puts the typed text where the system prompt asks for it", function()
		helpers.assert_eq(system_of("Continue: {context}", "Bonjour 100%"), "Continue: Bonjour 100%")
		helpers.assert_eq(system_of("Continue: {context}", nil), "Continue: ")
		helpers.assert_eq(system_of("Continue.", "Bonjour"), "Continue.")
	end)

	helpers.it("finds no text in an empty or absent body", function()
		helpers.assert_nil(Bridge.parse_response(""))
		helpers.assert_nil(Bridge.parse_response(nil))
	end)
end)
