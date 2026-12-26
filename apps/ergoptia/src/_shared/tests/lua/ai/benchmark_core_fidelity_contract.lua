--- _shared/tests/lua/ai/benchmark_core_fidelity_contract.lua

--- ==============================================================================
--- MODULE: Benchmark Fidelity Contract
--- DESCRIPTION:
--- The benchmark must measure what the app sends and count only what it measured.
---
--- ROOT CAUSE ENCODED:
--- 1. The candidates climbed a ladder from a temperature already raised for their
---    number (0.30/0.48/0.66), while every driver sends 0.10/0.44/0.68.
--- 2. A cancel stored the sample it interrupted, so a run stopped during the
---    primer reported a median of 0 ms over one request.
--- 3. The first primer was the first byte of the text, half of an accented letter.
--- 4. A malformed usage member raised inside the HTTP callback.
--- ==============================================================================

local M = {}

local Core = require("ai.engine.benchmark_core")
local Json = require("core.text.engine.json")

--- The shared data of one case, with the shipped temperature policy.
--- @param text string The only benchmark sentence.
--- @param auto_raise boolean The user's automatic raise.
--- @return table data
local function data_for(text, auto_raise)
	return {
		defaults = {
			llm_min_words = 1, llm_temperature = 0.1, llm_auto_raise_temp = auto_raise,
			llm_context_length = 100, llm_num_predictions = 2,
		},
		inference = {
			diversity_temperature = {
				step_when_base_le_0_15 = 0.24, step_when_base_le_0_35 = 0.18, step_default = 0.12,
				effective_base_floor = 0.2, max_temperature = 1.3,
			},
			stop_sequences = { line = { "\n" } },
		},
		profiles = { { id = "basic", system_single = "{context}" } },
		benchmark = {
			sweep = { words = { 3 }, strategies = { "sequential" }, prefixes = 9, repeats = 1 },
			sentences = { { language = "fr", text = text } },
		},
	}
end

--- Runs a sweep, answering every request at once with 10 ms and 2 tokens.
--- @param text string The only benchmark sentence.
--- @param cancel_at number|nil Cancels while this request is in flight.
--- @param response string|nil Body of every answer.
--- @return table run { sent, cells, cancelled }
local function sweep(text, cancel_at, response)
	local run, stop = { sent = {} }, false
	Core.run_sweep({
		post = function(_, body, on_result)
			run.sent[#run.sent + 1] = Json.decode(body).messages[1].content
			stop = stop or #run.sent == cancel_at
			on_result(200, response or '{"usage":{"completion_tokens":2}}', 10)
		end,
	}, { openai_base_url = "http://host/v1", model_id = "m" }, data_for(text, true), {
		progress = function() end,
		cancelled = function() return stop end,
	}, function(cells, cancelled) run.cells, run.cancelled = cells, cancelled end)
	return run
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Benchmark fidelity", function()
		for _, case in ipairs({
			{ "three candidates climb from the user's temperature", true, { 0.1, 0.44, 0.68 } },
			{ "a single candidate runs at the user's temperature", true, { 0.1 } },
			{ "without the automatic raise every candidate keeps it", false, { 0.1, 0.1, 0.1 } },
		}) do
			helpers.it(case[1], function()
				local request = Core.build_request(data_for("a b", case[2]), "a ", 3, #case[3], "fr")
				helpers.assert_eq(#request.temperatures, #case[3])
				for index, expected in ipairs(case[3]) do
					helpers.assert_true(math.abs(request.temperatures[index] - expected) < 1e-9,
						("candidate %d: got %s"):format(index, request.temperatures[index]))
				end
			end)
		end

		local whole = { first_ms = 10, all_ms = 20, tokens = 4 }
		for _, case in ipairs({
			{ "a cancel during the primer measures nothing", 1, {} },
			{ "a cancel between two candidates measures nothing", 2, {} },
			{ "a cancel during the last candidate keeps its sample", 3, { whole } },
			{ "a cancel during a later sample keeps only the finished one", 5, { whole } },
		}) do
			helpers.it(case[1], function()
				local run = sweep("a b c", case[2])
				helpers.assert_eq({ #run.sent, run.cancelled }, { case[2], true })
				helpers.assert_eq(run.cells[1] and run.cells[1].samples or {}, case[3])
			end)
		end

		helpers.it("the first primer is a whole character", function()
			helpers.assert_eq(sweep("Émile dort").sent[1], "É")
			helpers.assert_eq(sweep("Il dort").sent[1], "I")
		end)

		helpers.it("a usage member that is no object counts no token", function()
			for _, usage in ipairs({ "5", '"many"', "true" }) do
				local run = sweep("a b", nil, '{"usage":' .. usage .. "}")
				helpers.assert_eq(run.cells[1].samples, { { first_ms = 10, all_ms = 20, tokens = 0 } }, usage)
			end
		end)
	end)
end

return M
