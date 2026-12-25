--- _shared/tests/lua/ai/prediction/prompt_builder_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Prompt Builder Behaviour Contract
--- DESCRIPTION:
--- What the shared request parameter builder promises both Lua drivers: the word
--- tail, the token budget, the temperature, the context cap, the chat messages
--- and the cross-driver vectors it publishes. Expected values are worked out by
--- hand from the rules of the module header.
--- ==============================================================================

local M = {}
local Builder = require("ai.engine.prediction.prompt_builder_core")





-- ==================================
-- ==================================
-- ======= 1/ Request Values ========
-- ==================================
-- ==================================

--- Registers one case per row of a build_params table.
--- @param helpers table Driver assertions and case registration.
--- @param key string Field of the result under test.
--- @param rows table Rows { label, buffer, config, expected }.
local function run_rows(helpers, key, rows)
	for _, row in ipairs(rows) do
		helpers.it(row[1], function()
			local actual = Builder.build_params(row[2], row[3])[key]
			if type(row[4]) == "number" then
				helpers.assert_true(math.abs(actual - row[4]) < 1e-9, row[1] .. ": got " .. tostring(actual))
			else
				helpers.assert_eq(actual, row[4], row[1])
			end
		end)
	end
end

--- Registers the word tail, token budget and temperature cases.
--- @param helpers table Driver assertions and case registration.
local function run_values(helpers)
	helpers.describe("Shared prompt builder request values", function()
		run_rows(helpers, "context_tail", {
			{ "the tail is the last five words", "w1 w2 w3 w4 w5 w6 w7", {}, "w3 w4 w5 w6 w7" },
			{ "a short buffer keeps every word", "  one \n two ", {}, "one two" },
			{ "a single word is its own tail", "one", {}, "one" },
			{ "a blank buffer has no tail", " \n\t ", {}, "" },
			{ "a missing buffer has no tail", nil, {}, "" },
		})
		run_rows(helpers, "max_tokens", {
			{ "no word cap gives the default budget", "a", { max_words = 0 }, 150 },
			{ "a negative word cap counts as none", "a", { max_words = -3 }, 150 },
			{ "one word budgets six tokens plus ten", "a", { max_words = 1 }, 16 },
			{ "five words budget forty tokens", "a", { max_words = 5 }, 40 },
			{ "the budget never drops under fifteen", "a", { max_words = 0.5 }, 15 },
		})
		run_rows(helpers, "temperature", {
			{ "the default temperature decodes greedily", "a", nil, 0 },
			{ "the default temperature is 0.1", "a", { num_predictions = 2 }, 0.1 },
			{ "one prediction at the threshold is greedy", "a", { temperature = 0.15 }, 0 },
			{ "one prediction above the threshold keeps it", "a", { temperature = 0.16 }, 0.16 },
			{ "several predictions are never greedy", "a", { temperature = 0.1, num_predictions = 2 }, 0.1 },
			{ "diversity is off unless asked", "a", { temperature = 0.2, num_predictions = 3 }, 0.2 },
			{ "each extra prediction adds a tenth", "a",
				{ temperature = 0.2, num_predictions = 3, auto_raise_temp = true }, 0.4 },
			{ "two predictions add one tenth", "a",
				{ temperature = 0.2, num_predictions = 2, auto_raise_temp = true }, 0.3 },
			{ "diversity stops at 1.0", "a",
				{ temperature = 0.9, num_predictions = 10, auto_raise_temp = true }, 1.0 },
			{ "a single prediction is not capped", "a",
				{ temperature = 1.5, auto_raise_temp = true }, 1.5 },
		})
	end)
end





-- =======================================
-- =======================================
-- ======= 2/ Context And Defaults =======
-- =======================================
-- =======================================

--- Registers the context cap and default cases.
--- @param helpers table Driver assertions and case registration.
local function run_context(helpers)
	local long = ("a"):rep(200) .. ("b"):rep(100)
	-- A lone invalid byte: forwarding an untouched buffer must not decode it
	local bad_hundred = "\255" .. ("a"):rep(99)

	helpers.describe("Shared prompt builder context cap", function()
		run_rows(helpers, "context", {
			{ "no setting forwards the whole buffer", long, {}, long },
			{ "no config forwards the whole buffer", long, nil, long },
			{ "a zero word cap forwards the whole buffer", long, { max_words = 0 }, long },
			{ "one word keeps at least 100 characters", long, { max_words = 1 }, ("b"):rep(100) },
			{ "five words keep 40 characters each", long, { max_words = 5 }, ("a"):rep(100) .. ("b"):rep(100) },
			{ "a buffer within the word limit is untouched", "abc", { max_words = 2 }, "abc" },
			{ "a user cap beats the word heuristic", long,
				{ max_words = 1, context_window_chars = 120 }, ("a"):rep(20) .. ("b"):rep(100) },
			{ "a user cap of one keeps one character", "abc", { context_window_chars = 1 }, "c" },
			{ "a zero user cap is no override", long,
				{ max_words = 1, context_window_chars = 0 }, ("b"):rep(100) },
			{ "a user cap counts characters", "ééééé", { context_window_chars = 2 }, "éé" },
			{ "a buffer exactly at the user cap is untouched", "\255ab", { context_window_chars = 3 }, "\255ab" },
			{ "a buffer exactly at the word limit is untouched", bad_hundred, { max_words = 1 }, bad_hundred },
		})

		helpers.it("an empty config takes every documented default", function()
			helpers.assert_eq(Builder.build_params("hi there", {}), {
				context = "hi there", context_tail = "hi there", max_tokens = 150, temperature = 0,
				min_words = 1, max_words = 0, language = "fr", num_predictions = 1,
			})
		end)

		helpers.it("configured values are passed through", function()
			local result = Builder.build_params("x", { min_words = 3, max_words = 4,
				num_predictions = 6, language = "en", temperature = 0.7 })
			helpers.assert_eq({ result.min_words, result.max_words, result.num_predictions, result.language },
				{ 3, 4, 6, "en" })
		end)

		helpers.it("the shared constants have their canonical values", function()
			local expected = {
				CONTEXT_TAIL_WORDS = 5, DEFAULT_MAX_TOKENS = 150, MIN_MAX_TOKENS = 15,
				WORDS_TO_TOKENS_RATIO = 6, TOKEN_BUDGET_OVERHEAD = 10, TEMP_DIVERSITY_CAP = 1.0,
				TEMP_INCREMENT_PER_PRED = 0.1, GREEDY_TEMP_THRESHOLD = 0.15,
				CONTEXT_CHARS_PER_WORD = 40, CONTEXT_MIN_CHARS = 100,
			}
			for name, value in pairs(expected) do helpers.assert_eq(Builder[name], value, name) end
		end)
	end)
end





-- ================================
-- ================================
-- ======= 3/ Chat Messages =======
-- ================================
-- ================================

--- Registers the message composition cases.
--- @param helpers table Driver assertions and case registration.
local function run_messages(helpers)
	local function system(content) return { role = "system", content = content } end
	local function user(content) return { role = "user", content = content } end
	local shaped = 'PREFIX: "the cat"\nTAIL: "cat"'
	local untailed = 'PREFIX: "the cat"\nTAIL: ""'
	local rows = {
		{ "a plain prompt sends the typed text", { "Continue.", "the cat", "cat" },
			{ system("Continue."), user("the cat") } },
		{ "PREFIX and TAIL reshape the user turn", { "Use PREFIX then TAIL", "the cat", "cat" },
			{ system("Use PREFIX then TAIL"), user(shaped) } },
		{ "PREFIX may open the prompt", { "PREFIX/TAIL", "the cat", "cat" },
			{ system("PREFIX/TAIL"), user(shaped) } },
		{ "TAIL may open the prompt", { "TAIL, PREFIX", "the cat", "cat" },
			{ system("TAIL, PREFIX"), user(shaped) } },
		{ "PREFIX alone does not reshape", { "PREFIX only", "the cat", "cat" },
			{ system("PREFIX only"), user("the cat") } },
		{ "TAIL alone does not reshape", { "TAIL only", "the cat", "cat" },
			{ system("TAIL only"), user("the cat") } },
		{ "a missing tail reads as empty", { "PREFIX TAIL", "the cat" },
			{ system("PREFIX TAIL"), user(untailed) } },
		{ "a non-string tail reads as empty", { "PREFIX TAIL", "the cat", 7 },
			{ system("PREFIX TAIL"), user(untailed) } },
		{ "a raw profile sends no system message", { "", "the cat" }, { user("the cat") } },
		{ "a blank system prompt is omitted", { " \n ", "the cat" }, { user("the cat") } },
		{ "a missing system prompt is omitted", { nil, "the cat" }, { user("the cat") } },
		{ "a non-string system prompt is omitted", { 42, "the cat" }, { user("the cat") } },
		{ "a non-string context is sent empty", { "Go.", 42 }, { system("Go."), user("") } },
		{ "a missing context is sent empty", { "Go." }, { system("Go."), user("") } },
	}

	helpers.describe("Shared prompt builder chat messages", function()
		for _, row in ipairs(rows) do
			helpers.it(row[1], function()
				helpers.assert_eq(Builder.build_messages(row[2][1], row[2][2], row[2][3]), row[3], row[1])
			end)
		end
	end)
end





-- ====================================
-- ====================================
-- ======= 4/ Published Vectors =======
-- ====================================
-- ====================================

--- Registers the cross-driver vector table, which mirrors
--- PromptBuilder.js:promptBuilderTestVectors() and feeds both drivers' tests.
--- @param helpers table Driver assertions and case registration.
local function run_vectors(helpers)
	local function config(max_words, predictions, temperature, raise)
		return { max_words = max_words, num_predictions = predictions,
			temperature = temperature, auto_raise_temp = raise }
	end
	local expected = {
		{ id = "default_config", buffer = "hello world", config = config(0, 1, 0.1),
			expected = { max_tokens = 150, temperature = 0, context_tail = "hello world",
				min_words = 1, num_predictions = 1 } },
		{ id = "token_budget_from_max_words", buffer = "some context", config = config(5, 1, 0.5),
			expected = { max_tokens = 40, temperature = 0.5 } },
		{ id = "min_token_floor", buffer = "context", config = config(1, 1, 0.1),
			expected = { max_tokens = 16 } },
		{ id = "auto_raise_temperature", buffer = "le chat", config = config(3, 3, 0.2, true),
			expected = { temperature = 0.4 } },
		{ id = "temperature_diversity_cap", buffer = "le chat", config = config(5, 10, 0.9, true),
			expected = { temperature = 1.0 } },
		{ id = "context_truncation", buffer = ("a "):rep(200), config = config(2, 1, 0.1),
			expected = { context_length_max = 100 } },
		{ id = "tail_extraction", buffer = "word1 word2 word3 word4 word5 word6 word7",
			config = config(0, 1, 0.1), expected = { context_tail = "word3 word4 word5 word6 word7" } },
		{ id = "language_passthrough", buffer = "some text", config = { language = "en" },
			expected = { language = "en" } },
	}

	helpers.describe("Shared prompt builder published vectors", function()
		helpers.it("publishes the vectors of the JavaScript reference, each described", function()
			local vectors = Builder.test_vectors()
			helpers.assert_eq(#vectors, 8)
			for index, vector in ipairs(vectors) do
				local label = expected[index].id
				helpers.assert_true(type(vector.description) == "string" and vector.description ~= "",
					label .. " needs a description")
				helpers.assert_eq({ id = vector.id, buffer = vector.buffer, config = vector.config,
					expected = vector.expected }, expected[index], label)
			end
		end)
	end)
end





-- ==============================
-- ==============================
-- ======= 5/ Entry Point =======
-- ==============================
-- ==============================

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_values(helpers)
	run_context(helpers)
	run_messages(helpers)
	run_vectors(helpers)
end

return M
