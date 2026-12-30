--- _shared/tests/lua/ai/policy/remote_response_classifier_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Remote LLM Response Classifier Behaviour Contract
--- DESCRIPTION:
--- States what a remote provider answer is read as: its token usage, its
--- assistant text, the refusal of error envelopes and malformed content, and
--- the pricing of a request. Expected figures are worked out by hand.
--- ==============================================================================

local M = {}
local Classifier = require("ai.engine.policy.remote_response_classifier")
local Json = require("core.text.engine.json")

local NAN = 0 / 0

--- Asserts one usage table: the three token counts and a zero cost.
--- @param helpers table Driver assertions.
--- @param usage table Usage returned by the module.
--- @param expected table { prompt, completion, total }
--- @param label string Case label.
local function assert_usage(helpers, usage, expected, label)
	helpers.assert_eq(usage.prompt_tokens, expected[1], label .. ": prompt_tokens")
	helpers.assert_eq(usage.completion_tokens, expected[2], label .. ": completion_tokens")
	helpers.assert_eq(usage.total_tokens, expected[3], label .. ": total_tokens")
	helpers.assert_eq(usage.est_cost_usd, 0, label .. ": est_cost_usd")
end





-- ===========================
-- ===========================
-- ======= 1/ Usage ==========
-- ===========================
-- ===========================

-- { label, format, root, { prompt, completion, total } }
local USAGE_CASES = {
	{ "openai reads its own counts and keeps the reported total", "openai",
		{ usage = { prompt_tokens = 4, completion_tokens = 5, total_tokens = 20 } }, { 4, 5, 20 } },
	{ "an unknown format is read as openai", "mistral",
		{ usage = { prompt_tokens = 4, completion_tokens = 5, total_tokens = 20 } }, { 4, 5, 20 } },
	{ "backboard reads the openai names", "backboard",
		{ usage = { prompt_tokens = 6, completion_tokens = 7, total_tokens = 30 } }, { 6, 7, 30 } },
	{ "anthropic sums input and output and ignores a reported total", "anthropic",
		{ usage = { input_tokens = 8, output_tokens = 9, total_tokens = 999 } }, { 8, 9, 17 } },
	{ "gemini reads usageMetadata", "gemini",
		{ usageMetadata = { promptTokenCount = 2, candidatesTokenCount = 3, totalTokenCount = 11 } }, { 2, 3, 11 } },
	{ "gemini ignores an openai usage map", "gemini",
		{ usage = { prompt_tokens = 2, completion_tokens = 3, total_tokens = 5 } }, { 0, 0, 0 } },
	{ "the agent format keeps its reported total", "perplexity_agent",
		{ usage = { input_tokens = 2, output_tokens = 3, total_tokens = 12 } }, { 2, 3, 12 } },
	{ "a zero total is replaced by the sum", "openai",
		{ usage = { prompt_tokens = 4, completion_tokens = 5, total_tokens = 0 } }, { 4, 5, 9 } },
	{ "a total without parts is kept", "openai", { usage = { total_tokens = 13 } }, { 0, 0, 13 } },
	{ "negative, NaN and string counts are zero", "openai",
		{ usage = { prompt_tokens = -1, completion_tokens = NAN, total_tokens = "8" } }, { 0, 0, 0 } },
	{ "fractional counts above zero are kept", "openai",
		{ usage = { prompt_tokens = 0.5, completion_tokens = 1 } }, { 0.5, 1, 1.5 } },
}

local function usage_cases(helpers)
	helpers.describe("remote response usage", function()
		for _, case in ipairs(USAGE_CASES) do
			helpers.it(case[1], function()
				assert_usage(helpers, Classifier.usage(case[2], case[3]), case[4], case[1])
			end)
		end
		helpers.it("a missing root or usage map is zero usage in every format", function()
			for _, format in ipairs({ "openai", "anthropic", "gemini", "perplexity_agent" }) do
				for index, root in ipairs({ {}, { usage = "3", usageMetadata = 3 }, "text", false }) do
					assert_usage(helpers, Classifier.usage(format, root), { 0, 0, 0 }, format .. " root " .. index)
				end
				assert_usage(helpers, Classifier.usage(format, nil), { 0, 0, 0 }, format .. " nil root")
			end
		end)
	end)
end





-- ====================================
-- ====================================
-- ======= 2/ Text and validity =======
-- ====================================
-- ====================================

local ANSWER = '"choices":[{"message":{"content":"yes"}}]'

-- { label, format, body, expected text }, every body being a JSON object or array
local TEXT_CASES = {
	{ "openai string content", "openai", "{" .. ANSWER .. "}", "yes" },
	{ "openai typed content joins its text blocks in order and skips others", "openai",
		'{"choices":[{"message":{"content":[{"type":"text","text":"a"},{"type":"image","text":"z"},{"type":"text","text":"b"}]}}]}',
		"ab" },
	{ "openai without choices", "openai", "{}", "" },
	{ "openai choices that are not a list", "openai", '{"choices":"no"}', "" },
	{ "openai empty choices", "openai", '{"choices":[]}', "" },
	{ "openai a choice that is not an object", "openai", '{"choices":[7]}', "" },
	{ "openai a message that is not an object", "openai", '{"choices":[{"message":7}]}', "" },
	{ "openai a message without content", "openai", '{"choices":[{"message":{}}]}', "" },
	{ "openai numeric content", "openai", '{"choices":[{"message":{"content":5}}]}', "" },
	{ "an array root has no text", "openai", "[1]", "" },
	{ "anthropic joins text blocks", "anthropic",
		'{"content":[{"type":"text","text":"a"},{"type":"tool_use"},{"type":"text","text":"b"}]}', "ab" },
	{ "anthropic object content is refused", "anthropic", '{"content":{"type":"text","text":"a"}}', "" },
	{ "anthropic string content is refused", "anthropic", '{"content":"a"}', "" },
	{ "anthropic a later non-object block refuses the whole text", "anthropic",
		'{"content":[{"type":"text","text":"a"},"b"]}', "" },
	{ "anthropic a later null block refuses the whole text", "anthropic",
		'{"content":[{"type":"text","text":"a"},null]}', "" },
	{ "anthropic a later list block refuses the whole text", "anthropic",
		'{"content":[{"type":"text","text":"a"},[]]}', "" },
	{ "anthropic a non-string text refuses the whole text", "anthropic",
		'{"content":[{"type":"text","text":"a"},{"type":"text","text":4}]}', "" },
	{ "gemini joins parts and skips thoughts and textless parts", "gemini",
		'{"candidates":[{"content":{"parts":[{"text":"a"},{"text":"t","thought":true},{"functionCall":{}},'
			.. '{"thought":false,"text":"b"}]}}]}', "ab" },
	{ "gemini a thought with a non-string text is skipped", "gemini",
		'{"candidates":[{"content":{"parts":[{"thought":true,"text":1},{"text":"a"}]}}]}', "a" },
	{ "gemini a non-string text refuses the whole text", "gemini",
		'{"candidates":[{"content":{"parts":[{"text":"a"},{"text":1}]}}]}', "" },
	{ "gemini a later string part refuses the whole text", "gemini",
		'{"candidates":[{"content":{"parts":[{"text":"a"},"b"]}}]}', "" },
	{ "gemini a later null part refuses the whole text", "gemini",
		'{"candidates":[{"content":{"parts":[{"text":"a"},null]}}]}', "" },
	{ "gemini a later list part refuses the whole text", "gemini",
		'{"candidates":[{"content":{"parts":[{"text":"a"},[]]}}]}', "" },
	{ "gemini without candidates", "gemini", "{}", "" },
	{ "gemini candidates that are not a list", "gemini", '{"candidates":3}', "" },
	{ "gemini empty candidates", "gemini", '{"candidates":[]}', "" },
	{ "gemini a candidate that is not an object", "gemini", '{"candidates":[3]}', "" },
	{ "gemini a candidate without content", "gemini", '{"candidates":[{}]}', "" },
	{ "gemini content that is not an object", "gemini", '{"candidates":[{"content":3}]}', "" },
	{ "gemini content without parts", "gemini", '{"candidates":[{"content":{}}]}', "" },
	{ "gemini parts that are an object", "gemini", '{"candidates":[{"content":{"parts":{"text":"a"}}}]}', "" },
	{ "gemini ignores openai choices", "gemini", "{" .. ANSWER .. "}", "" },
	{ "backboard content", "backboard", '{"content":"yes"}', "yes" },
	{ "backboard non-string content", "backboard", '{"content":[{"type":"text","text":"a"}]}', "" },
	{ "agent output text", "perplexity_agent",
		'{"output":[{"type":"message","content":[{"type":"output_text","text":"yes"}]}]}', "yes" },
	{ "agent without output", "perplexity_agent", "{" .. ANSWER .. "}", "" },
	{ "a null error makes a chat answer a failure", "openai", '{"error":null,' .. ANSWER .. "}", "" },
	{ "a false error makes a chat answer a failure", "openai", '{"error":false,' .. ANSWER .. "}", "" },
	{ "a nested error does not", "openai", '{"meta":{"error":"x"},' .. ANSWER .. "}", "yes" },
	{ "the agent format accepts a null error", "perplexity_agent",
		'{"error":null,"output":[{"type":"message","content":[{"type":"output_text","text":"yes"}]}]}', "yes" },
	{ "the agent format refuses an error object", "perplexity_agent",
		'{"error":{"message":"x"},"output":[{"type":"message","content":[{"type":"output_text","text":"no"}]}]}', "" },
	{ "the agent format refuses a failed status", "perplexity_agent",
		'{"status":"failed","output":[{"type":"message","content":[{"type":"output_text","text":"no"}]}]}', "" },
}

local function text_cases(helpers)
	helpers.describe("remote response text", function()
		for _, case in ipairs(TEXT_CASES) do
			helpers.it(case[1], function()
				local result = Classifier.classify(case[2], case[3])
				helpers.assert_eq(result.text, case[4], case[1])
				helpers.assert_eq(result.valid_json, true, case[1] .. ": valid_json")
			end)
		end
		helpers.it("an error envelope still reports the usage of its root", function()
			local result = Classifier.classify("openai",
				'{"error":"x","usage":{"prompt_tokens":3,"completion_tokens":4}}')
			assert_usage(helpers, result.usage, { 3, 4, 7 }, "error envelope")
		end)
		helpers.it("a body that is not a JSON object or array is invalid and empty", function()
			-- { label, body }
			local bodies = { { "empty", "" }, { "number", 5 }, { "table", { usage = {} } }, { "broken", "{" },
				{ "null root", "null" }, { "scalar root", "5" }, { "string root", '"yes"' } }
			for _, case in ipairs(bodies) do
				local result = Classifier.classify("openai", case[2])
				helpers.assert_eq(result.valid_json, false, case[1] .. ": valid_json")
				helpers.assert_eq(result.text, "", case[1] .. ": text")
				assert_usage(helpers, result.usage, { 0, 0, 0 }, case[1])
			end
			local absent = Classifier.classify("openai", nil)
			helpers.assert_eq(absent.valid_json, false, "nil body: valid_json")
			helpers.assert_eq(absent.text, "", "nil body: text")
			assert_usage(helpers, absent.usage, { 0, 0, 0 }, "nil body")
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 3/ Cost ==========
-- ==========================
-- ==========================

local function price_cases(helpers)
	helpers.describe("remote model prices", function()
		helpers.it("keeps finite nonnegative rows with only their two prices", function()
			local prices, skipped = Classifier.parse_prices({
				paid = { ["in"] = 3, ["out"] = 15, note = "x" },
				free = { ["in"] = 0, ["out"] = 0 },
			})
			helpers.assert_eq(prices.paid["in"], 3, "in price")
			helpers.assert_eq(prices.paid["out"], 15, "out price")
			helpers.assert_eq(prices.paid.note, nil, "extra field")
			helpers.assert_eq(prices.free["in"], 0, "free in price")
			helpers.assert_eq(prices.free["out"], 0, "free out price")
			helpers.assert_eq(#skipped, 0, "nothing skipped")
		end)
		helpers.it("refuses every invalid row and lists the ids sorted", function()
			local prices, skipped = Classifier.parse_prices({
				m09 = { ["in"] = 1 }, m08 = { ["out"] = 1 }, m07 = { ["in"] = "1", ["out"] = 1 },
				m06 = { ["in"] = 1, ["out"] = -1 }, m05 = { ["in"] = -1, ["out"] = 1 },
				m04 = { ["in"] = NAN, ["out"] = 1 }, m03 = { ["in"] = math.huge, ["out"] = 1 },
				m02 = { ["in"] = 1, ["out"] = -math.huge }, m01 = 4,
				[""] = { ["in"] = 1, ["out"] = 1 }, [7] = { ["in"] = 1, ["out"] = 1 },
			})
			helpers.assert_eq(next(prices), nil, "no row admitted")
			helpers.assert_eq(table.concat(skipped, ","), ",7,m01,m02,m03,m04,m05,m06,m07,m08,m09", "skipped ids")
			helpers.assert_eq(#skipped, 11, "skipped count")
		end)
		helpers.it("a missing or null catalogue member gives two empty tables", function()
			for _, raw in ipairs({ "text", 5, false, Json.decode_lossless("null") }) do
				local prices, skipped = Classifier.parse_prices(raw)
				helpers.assert_eq(next(prices), nil, "prices")
				helpers.assert_eq(next(skipped), nil, "skipped")
			end
			local prices, skipped = Classifier.parse_prices(nil)
			helpers.assert_eq(next(prices), nil, "nil prices")
			helpers.assert_eq(next(skipped), nil, "nil skipped")
		end)
	end)
end

local function cost_cases(helpers)
	helpers.describe("remote request cost", function()
		local prices = { m = { ["in"] = 3, ["out"] = 15 }, [5] = { ["in"] = 3, ["out"] = 15 } }
		helpers.it("prices each direction per million tokens", function()
			-- 2000 * 3 + 1000 * 15 = 21000 millionths of a dollar
			local cost = Classifier.estimate_cost(prices, "m", 2000, 1000)
			helpers.assert_true(math.abs(cost - 0.021) < 1e-12, "cost was " .. tostring(cost))
		end)
		helpers.it("costs 0 for an unpriced or unnamed model and for no price map", function()
			helpers.assert_eq(Classifier.estimate_cost(prices, "other", 10, 10), 0, "unknown model")
			helpers.assert_eq(Classifier.estimate_cost(prices, nil, 10, 10), 0, "no model")
			helpers.assert_eq(Classifier.estimate_cost(prices, 5, 10, 10), 0, "a model id is a string")
			helpers.assert_eq(Classifier.estimate_cost(nil, "m", 10, 10), 0, "no prices")
			helpers.assert_eq(Classifier.estimate_cost("m", "len", 10, 10), 0, "prices not a table")
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	usage_cases(helpers)
	text_cases(helpers)
	price_cases(helpers)
	cost_cases(helpers)
end

return M
