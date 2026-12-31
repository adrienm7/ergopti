--- tests/unit/ai/engine/remote/test_remote_formats_mutation.lua

--- ==============================================================================
--- MODULE: Remote API Format Shape Pins
--- DESCRIPTION:
--- Pins the guards and branches of common/ai/engine/api/remote_formats.lua that
--- the shared vectors leave open, for the Backboard, decisions, Agent API and
--- error-field shapes.
--- ==============================================================================

local helpers = require("tests.helpers")

local Formats = require("ai.engine.api.remote_formats")
local PRODUCT = require("core.text._generated.identifiers").product_names.app

local NULL = setmetatable({}, { __name = "json null" })

--- Stands for the decoder's null test.
local function is_null(value) return value == NULL end





-- ============================================
-- ============================================
-- ======= 1/ Backboard =======================
-- ============================================
-- ============================================

helpers.describe("remote_formats backboard", function()
	helpers.it("names its key header and assistant", function()
		helpers.assert_eq(Formats.BACKBOARD_KEY_HEADER, "X-API-Key")
		helpers.assert_eq(Formats.BACKBOARD_ASSISTANT_NAME, PRODUCT)
	end)

	helpers.it("splits at the first slash and keeps inner spaces and dots", function()
		local cases = {
			{ "a/b", "a", "b" },
			{ "9a-b_c.d/m n/o", "9a-b_c.d", "m n/o" },
		}
		for _, case in ipairs(cases) do
			local provider, name = Formats.backboard_split_model(case[1])
			helpers.assert_eq(provider, case[2])
			helpers.assert_eq(name, case[3])
		end
	end)

	helpers.it("finds no provider in a malformed id", function()
		for _, model in ipairs({ "-a/m", "_a/m", ".a/m", "a b/m", "a:b/m", "a/m ", "a/\tm", "a/m\n", "model", "" }) do
			local provider, name = Formats.backboard_split_model(model)
			helpers.assert_nil(provider, string.format("%q", model))
			helpers.assert_nil(name, string.format("%q", model))
		end
		helpers.assert_nil(Formats.backboard_split_model(nil))
		helpers.assert_nil(Formats.backboard_split_model(5))
	end)

	helpers.it("builds the assistant creation request", function()
		helpers.assert_eq(Formats.backboard_assistant_request("u"),
			{ url = "u/assistants", body = { name = PRODUCT, system_prompt = "" } })
	end)

	helpers.it("reads only a non-empty string assistant id", function()
		helpers.assert_eq(Formats.backboard_assistant_id({ assistant_id = "a" }), "a")
		helpers.assert_nil(Formats.backboard_assistant_id({ assistant_id = 5 }))
		helpers.assert_nil(Formats.backboard_assistant_id({ assistant_id = "" }))
		helpers.assert_nil(Formats.backboard_assistant_id("a"))
		helpers.assert_nil(Formats.backboard_assistant_id(nil))
	end)

	helpers.it("builds a message request with and without questions", function()
		local spec = { assistant_id = "id", model = "p/m", system = "s", text = "t" }
		local body = { content = "t", assistant_id = "id", llm_provider = "p", model_name = "m",
			system_prompt = "s", memory = "off", stream = false }
		helpers.assert_eq(Formats.backboard_message_request("u", spec), { url = "u/threads/messages", body = body })
		spec.questions = { q = 1 }
		body.system_one = { questions = { q = 1 } }
		helpers.assert_eq(Formats.backboard_message_request("u", spec), { url = "u/threads/messages", body = body })
	end)

	helpers.it("builds no message request for a model without a provider", function()
		helpers.assert_nil(Formats.backboard_message_request("u", { model = "m", text = "t" }))
		helpers.assert_nil(Formats.backboard_message_request("u", { text = "t" }))
	end)

	helpers.it("reads only string content, an empty one included", function()
		helpers.assert_eq(Formats.backboard_text({ content = "c" }), "c")
		helpers.assert_eq(Formats.backboard_text({ content = "" }), "")
		helpers.assert_nil(Formats.backboard_text({ content = 5 }))
		helpers.assert_nil(Formats.backboard_text("c"))
		helpers.assert_nil(Formats.backboard_text(nil))
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Jev answers =====================
-- ============================================
-- ============================================

helpers.describe("remote_formats backboard decision answers", function()
	--- @return function decode A decoder answering one value and recording its input.
	local function decoder(value, seen)
		return function(text)
			seen[#seen + 1] = text
			return value
		end
	end

	helpers.it("reads system_one first, then answers, then content", function()
		local seen = {}
		local decode = decoder({ answers = { "content" } }, seen)
		local response = { system_one = { answers = { "one" } }, answers = { "top" }, content = "json" }
		local answers, where = Formats.backboard_decision_answers(response, decode)
		helpers.assert_eq(answers, { "one" })
		helpers.assert_eq(where, "system_one")
		response.system_one = nil
		answers, where = Formats.backboard_decision_answers(response, decode)
		helpers.assert_eq(answers, { "top" })
		helpers.assert_eq(where, "answers")
		helpers.assert_eq(seen, {}, "content is not decoded while a field answers")
		response.answers = nil
		answers, where = Formats.backboard_decision_answers(response, decode)
		helpers.assert_eq(answers, { "content" })
		helpers.assert_eq(where, "content")
		helpers.assert_eq(seen, { "json" })
	end)

	helpers.it("passes over fields that are not tables", function()
		for _, system_one in ipairs({ "text", { answers = "text" }, {} }) do
			local answers, where = Formats.backboard_decision_answers(
				{ system_one = system_one, answers = { "top" } }, decoder(nil, {}))
			helpers.assert_eq(answers, { "top" })
			helpers.assert_eq(where, "answers")
		end
		local answers, where = Formats.backboard_decision_answers(
			{ answers = "text", content = "json" }, decoder({ answers = { "c" } }, {}))
		helpers.assert_eq(answers, { "c" })
		helpers.assert_eq(where, "content")
	end)

	helpers.it("finds nothing in an unusable response or content", function()
		local raising = function() error("not JSON") end
		local cases = {
			{ nil, raising }, { "text", raising }, { {}, raising }, { { content = "x" }, raising },
			{ { content = "x" }, decoder("text", {}) }, { { content = "x" }, decoder({}, {}) },
			{ { content = "x" }, decoder({ answers = "text" }, {}) },
		}
		for index, case in ipairs(cases) do
			local answers, where = Formats.backboard_decision_answers(case[1], case[2])
			helpers.assert_nil(answers, "case " .. index)
			helpers.assert_nil(where, "case " .. index)
		end
		helpers.assert_nil(Formats.backboard_decision_answers({ content = "x" },
			function() error({ answers = { "from the error" } }) end), "a raised value is never an answer")
		local seen = {}
		helpers.assert_nil(Formats.backboard_decision_answers({ content = 5 }, decoder({ answers = {} }, seen)))
		helpers.assert_eq(seen, {}, "only string content is decoded")
	end)
end)





-- ============================================
-- ============================================
-- ======= 3/ Decisions =======================
-- ============================================
-- ============================================

helpers.describe("remote_formats decisions", function()
	helpers.it("carries the key as a bearer token", function()
		helpers.assert_eq(Formats.DECISIONS_KEY_HEADER, "Authorization")
		helpers.assert_eq(Formats.decisions_key_value("abc"), "Bearer abc")
	end)

	helpers.it("puts model, state and questions in the body", function()
		helpers.assert_eq(Formats.decisions_body("m", "s", { q = 1 }), { model = "m", state = "s", questions = { q = 1 } })
	end)

	helpers.it("reads only a table of answers", function()
		helpers.assert_eq(Formats.decisions_answers({ answers = { a = 1 } }), { a = 1 })
		helpers.assert_nil(Formats.decisions_answers({ answers = "a" }))
		helpers.assert_nil(Formats.decisions_answers("a"))
		helpers.assert_nil(Formats.decisions_answers(nil))
	end)
end)





-- ============================================
-- ============================================
-- ======= 4/ Agent API =======================
-- ============================================
-- ============================================

helpers.describe("remote_formats Agent API", function()
	helpers.it("names its format and path", function()
		helpers.assert_eq(Formats.AGENT_FORMAT, "perplexity_agent")
		helpers.assert_eq(Formats.AGENT_PATH, "/agent")
	end)

	helpers.it("declares no tool and omits absent instructions and temperature", function()
		local expected = { model = "m", input = "t", max_output_tokens = 3, stream = false }
		for _, system in ipairs({ "", 5, false }) do
			helpers.assert_eq(Formats.agent_body({ model = "m", text = "t", max_tokens = 3, system = system }), expected)
		end
		helpers.assert_eq(Formats.agent_body({ model = "m", text = "t", max_tokens = 3 }), expected)
	end)

	helpers.it("keeps a zero temperature and a system instruction", function()
		helpers.assert_eq(
			Formats.agent_body({ model = "m", text = "t", max_tokens = 3, system = "s", temperature = 0 }),
			{ model = "m", input = "t", max_output_tokens = 3, stream = false, instructions = "s", temperature = 0 })
	end)

	helpers.it("joins every output_text of every message, in order", function()
		local output = {
			"noise",
			{ type = "message", content = { "noise", { type = "output_text", text = "a" },
				{ type = "refusal", text = "no" }, { type = "output_text", text = 5 }, { type = "output_text", text = "b" } } },
			{ type = "reasoning", content = { { type = "output_text", text = "no" } } },
			{ type = "message", content = "no" },
			{ type = "message", content = { { type = "output_text", text = "c" } } },
		}
		helpers.assert_eq(Formats.agent_text({ output = output }), "abc")
	end)

	helpers.it("tells an empty output from no output", function()
		helpers.assert_eq(Formats.agent_text({ output = {} }), "")
		helpers.assert_nil(Formats.agent_text({ output = "text" }))
		helpers.assert_nil(Formats.agent_text({}))
		helpers.assert_nil(Formats.agent_text("text"))
		helpers.assert_nil(Formats.agent_text(nil))
	end)

	helpers.it("fails on a non-null error or a failed status", function()
		helpers.assert_eq(Formats.agent_failed({ error = { message = "x" } }, is_null), true)
		helpers.assert_eq(Formats.agent_failed({ error = false, status = "completed" }, is_null), true)
		helpers.assert_eq(Formats.agent_failed({ error = NULL, status = "failed" }, is_null), true)
		helpers.assert_eq(Formats.agent_failed({ status = "failed" }, is_null), true)
		helpers.assert_eq(Formats.agent_failed({ error = NULL, status = "completed" }, is_null), false)
		helpers.assert_eq(Formats.agent_failed({}, is_null), false)
		helpers.assert_eq(Formats.agent_failed("failed", is_null), false)
		helpers.assert_eq(Formats.agent_failed(nil, is_null), false)
	end)

	helpers.it("ignores an inherited error and asks about an owned one only", function()
		local inherited = setmetatable({}, { __index = { error = "x" } })
		local asked = {}
		helpers.assert_eq(Formats.agent_failed(inherited, function(value)
			asked[#asked + 1] = value
			return false
		end), false)
		helpers.assert_eq(asked, {})
	end)
end)





-- ============================================
-- ============================================
-- ======= 5/ Error fields ====================
-- ============================================
-- ============================================

helpers.describe("remote_formats.response_has_error", function()
	helpers.it("answers true for any owned error field, false and null included", function()
		for _, value in ipairs({ false, NULL, "x", 0 }) do
			helpers.assert_eq(Formats.response_has_error({ error = value }), true)
		end
	end)

	helpers.it("answers false for nested, inherited and absent fields", function()
		helpers.assert_eq(Formats.response_has_error({}), false)
		helpers.assert_eq(Formats.response_has_error({ meta = { error = "x" } }), false)
		helpers.assert_eq(Formats.response_has_error(setmetatable({}, { __index = { error = "x" } })), false)
		helpers.assert_eq(Formats.response_has_error("error"), false)
		helpers.assert_eq(Formats.response_has_error(nil), false)
	end)
end)
