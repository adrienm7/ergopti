--- _shared/tests/lua/ai/benchmark_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Core Behaviour Contract
--- DESCRIPTION:
--- What benchmark_core.lua sends to a server, in which order, where a cancel
--- stops it, and what it makes of the answers: samples, statistics, the Markdown
--- and JSON reports and the closing summary.
---
--- FEATURES & RATIONALE:
--- 1. The fake server holds each request until the case answers it, so a request
---    sent before the previous answer is seen. The elapsed times are scripted.
--- 2. The shared data is a fixture whose prompt spells every value it receives,
---    so one transcript line says the length, the language and the text sent.
--- 3. The user's temperature is 1 (the raise for several candidates is capped
---    there) or the case has one candidate: the ladder is the app's in both.
--- ==============================================================================

local M = {}

local Core = require("ai.engine.benchmark_core")
local Json = require("core.text.engine.json")

local PROMPT = "{min_words}-{max_words} {language}: {context}"

-- The words of the fixture locale; an unknown key raises.
local TEXT = {
	["ai_benchmark.report_title"] = "Report", ["ai_benchmark.report_started"] = "Started",
	["ai_benchmark.report_ram"] = "Memory", ["ai_benchmark.report_legend"] = "Legend.",
	["ai_benchmark.col_pair"] = "Pair", ["ai_benchmark.col_status"] = "Status",
	["ai_benchmark.col_words"] = "Words", ["ai_benchmark.col_strategy"] = "Strategy",
	["ai_benchmark.col_first"] = "First", ["ai_benchmark.col_all"] = "All",
	["ai_benchmark.status_done"] = "Finished", ["ai_benchmark.status_skipped"] = "Left out",
	["ai_benchmark.status_failed"] = "Broken", ["ai_benchmark.status_cancelled"] = "Stopped",
	["common.label_value"] = "{1} = {2}",
}

--- The fixture locale lookup.
--- @param key string Locale key.
--- @return string text
local function t(key)
	return TEXT[key] or error("unknown locale key '" .. tostring(key) .. "'")
end





-- ===============================
-- ===============================
-- ======= 1/ Fixtures ===========
-- ===============================
-- ===============================

--- The shared data of one case.
--- @param template any The basic profile's prompt.
--- @param sweep table|nil The sweep, with `text` the only sentence.
--- @return table data
local function data_with(template, sweep)
	return {
		defaults = {
			llm_min_words = 2, llm_temperature = 1, llm_auto_raise_temp = true,
			llm_context_length = 12, llm_num_predictions = 2,
		},
		inference = {
			diversity_temperature = {
				step_when_base_le_0_15 = 0.5, step_when_base_le_0_35 = 0.5, step_default = 0.25,
				effective_base_floor = 0.25, max_temperature = 2,
			},
			stop_sequences = { line = { "\n", "END" } },
		},
		profiles = { profiles = { 5, { id = "other", system_single = "other {context}" }, { id = "basic", system_single = template } } },
		local_servers = { request_fields = { _comment = "not sent", think = false, stream = true, [1] = "not sent" } },
		benchmark = sweep and { sweep = sweep, sentences = { { language = "en", text = sweep.text } } } or nil,
	}
end

--- One sweep: one prefix ("ab "), one length, one candidate unless changed.
--- @param changes table|nil Sweep fields to change.
--- @return table data
local function sweep_data(changes)
	local sweep = { words = { 3 }, strategies = { "single" }, prefixes = 9, repeats = 1, text = "ab cd" }
	for key, value in pairs(changes or {}) do sweep[key] = value end
	return data_with(PROMPT, sweep)
end

--- A server answer naming its token count.
--- @param tokens number Completion tokens.
--- @param elapsed number Milliseconds.
--- @return table answer { status, response, elapsed }
local function reply(tokens, elapsed)
	return { 200, '{"usage":{"completion_tokens":' .. tokens .. "}}", elapsed }
end

--- Starts a sweep against a server that answers only when told to.
--- @param data table Shared data.
--- @param cancelled boolean|nil Whether the user cancelled already.
--- @return table run { sent, urls, progress, results, cancelled, waiting, answer }
local function start(data, cancelled)
	local run = { sent = {}, urls = {}, progress = {}, results = {}, cancelled = cancelled == true, waiting = {} }
	--- Answers the one request in flight.
	function run.answer(answer)
		assert(#run.waiting == 1, "one request at a time is in flight, found " .. #run.waiting)
		table.remove(run.waiting)(answer[1], answer[2], answer[3])
	end
	Core.run_sweep({
		post = function(url, body, on_result)
			local sent = Json.decode(body)
			run.urls[#run.urls + 1] = url .. " " .. sent.model
			run.sent[#run.sent + 1] = string.format("%s tok @%s %s", tostring(sent.max_tokens), tostring(sent.temperature),
				sent.messages[1].content)
			run.waiting[#run.waiting + 1] = on_result
		end,
	}, { openai_base_url = "http://host/v1", model_id = "m" }, data, {
		progress = function(done, total, cell)
			run.progress[#run.progress + 1] = string.format("%d/%d %d %s", done, total, cell.words, cell.strategy)
		end,
		cancelled = function() return run.cancelled end,
	}, function(cells, stopped) run.results[#run.results + 1] = { cells = cells, cancelled = stopped } end)
	return run
end

--- Runs a sweep, answering the requests in order.
--- @param data table Shared data.
--- @param answers table Answers, one per request.
--- @param cancel_at number|nil Cancels while this request is in flight.
--- @return table run As start().
local function sweep(data, answers, cancel_at)
	local run = start(data)
	for index, answer in ipairs(answers) do
		if index == cancel_at then run.cancelled = true end
		run.answer(answer)
	end
	return run
end





-- =======================================
-- =======================================
-- ======= 2/ Requests And Sweep =========
-- =======================================
-- =======================================

--- Registers the prompt, the budget and the body of one request.
--- @param helpers table Driver assertions and case registration.
local function request_cases(helpers)
	helpers.describe("Benchmark core: the request", function()
		for _, case in ipairs({
			{ "fills every placeholder", PROMPT, "ab ", 5, "en", "2-5 en: ab " },
			{ "asks for no more words at least than at most", PROMPT, "ab ", 1, "en", "1-1 en: ab " },
			{ "keeps the text after the context", "{context}|{language}|{language}", "ab ", 5, "en", "ab |en|en" },
			{ "sends a language with a percent sign as it is", PROMPT, "ab ", 5, "e%1", "2-5 e%1: ab " },
			{ "never reads the typed text as a template", PROMPT, "{language}%1", 5, "en", "2-5 en: {language}%1" },
			{ "caps the text at the user's context length", PROMPT, "0123456789abcdef", 5, "en", "2-5 en: 456789abcdef" },
		}) do
			helpers.it(case[1], function()
				local request = Core.build_request(data_with(case[2]), case[3], case[4], 1, case[5])
				helpers.assert_eq(request.messages, { { role = "user", content = case[6] } })
			end)
		end

		helpers.it("carries the budget, the stops, one temperature per candidate and the public server fields", function()
			local request = Core.build_request(data_with(PROMPT), "ab ", 5, 3, "en")
			helpers.assert_eq(request.max_tokens, 40)
			helpers.assert_eq(request.stop, { "\n", "END" })
			helpers.assert_eq(request.temperatures, { 1, 1.25, 1.5 })
			helpers.assert_eq(request.extra, { think = false, stream = true })
		end)

		helpers.it("accepts a bare list of profiles and adds no server field when none is declared", function()
			local data = data_with(PROMPT)
			data.profiles = data.profiles.profiles
			for _, servers in ipairs({ false, {}, "text" }) do
				data.local_servers = servers
				local request = Core.build_request(data, "ab ", 5, 1, "en")
				helpers.assert_eq({ request.messages[1].content, request.extra }, { "2-5 en: ab ", {} })
			end
		end)

		helpers.it("refuses a missing profile or a prompt without its context, by name", function()
			local function refusal(data)
				return helpers.assert_throws(function() Core.build_request(data, "ab ", 5, 1, "en") end)
			end
			local data = data_with(PROMPT)
			for _, profiles in ipairs({ false, {}, { { id = "other", system_single = PROMPT } } }) do
				data.profiles = profiles
				helpers.assert_contains(refusal(data), "benchmark: unknown prompt profile basic")
			end
			for _, template in ipairs({ "no placeholder", false, 5 }) do
				helpers.assert_contains(refusal(data_with(template)), "benchmark: the basic profile has no {context} template")
			end
		end)

		helpers.it("writes a body whose own fields win over the server's", function()
			local request = Core.build_request(data_with(PROMPT), "ab ", 5, 1, "en")
			helpers.assert_eq(Json.decode(Core.body(request, "m", 0.5)), {
				model = "m", messages = { { role = "user", content = "2-5 en: ab " } }, stream = false,
				max_tokens = 40, temperature = 0.5, stop = { "\n", "END" }, think = false,
			})
			helpers.assert_eq(Json.decode(Core.body(request, "m", 0.5, 1)).max_tokens, 1)
		end)
	end)
end


--- Registers the typed prefixes and what a machine admits.
--- @param helpers table Driver assertions and case registration.
local function plan_cases(helpers)
	helpers.describe("Benchmark core: typed prefixes", function()
		local first = { language = "en", prefix = "a ", previous = "" }
		local second = { language = "en", prefix = "a  bc\t", previous = "a " }
		local third = { language = "fr", prefix = "d ", previous = "" }
		local fourth = { language = "fr", prefix = "d e ", previous = "d " }
		for _, case in ipairs({
			{ "keeps every word end when fewer than asked", 9, { first, second, third, fourth } },
			{ "keeps every word end when exactly as many as asked", 4, { first, second, third, fourth } },
			{ "spreads two over the four word ends", 2, { second, fourth } },
			{ "takes one from the middle", 1, { third } },
		}) do
			helpers.it(case[1], function()
				helpers.assert_eq(Core.sample_prefixes({
					{ language = "en", text = "a  bc\td" }, { language = "fr", text = "d e f" },
				}, case[2]), case[3])
			end)
		end
		helpers.it("does not take leading blanks for a word end", function()
			helpers.assert_eq(Core.sample_prefixes({ { language = "en", text = "  a b" } }, 9),
				{ { language = "en", prefix = "  a ", previous = "" } })
		end)
	end)

	helpers.describe("Benchmark core: admission", function()
		for _, case in ipairs({
			{ "a need equal to the memory share is admitted", { ram_gb = 12 }, { ram_gb = 16, free_disk_gb = 9 }, true },
			{ "a need above the share is refused", { ram_gb = 12.5 }, { ram_gb = 16, free_disk_gb = 9 }, false, "ram" },
			{ "memory is named first when both lack", { ram_gb = 13 }, { ram_gb = 16, free_disk_gb = 0 }, false, "ram" },
			{ "the minimum free disk is enough", { ram_gb = 1 }, { ram_gb = 16, free_disk_gb = 2 }, true },
			{ "less free disk is refused", { ram_gb = 1 }, { ram_gb = 16, free_disk_gb = 1.5 }, false, "disk" },
			{ "an unknown need still checks the disk", nil, { ram_gb = 16, free_disk_gb = 1 }, false, "disk" },
			{ "an unknown need is admitted", {}, { ram_gb = 16, free_disk_gb = 9 }, true },
			{ "an unmeasured machine is admitted", { ram_gb = 99 }, {}, true },
		}) do
			helpers.it(case[1], function()
				local admitted, reason = Core.admit(case[2], case[3], { ram_share = 0.75, min_free_disk_gb = 2 })
				helpers.assert_eq(admitted, case[4])
				helpers.assert_eq(reason, case[5])
			end)
		end
	end)
end


--- Registers the requests of a complete sweep and what it measures.
--- @param helpers table Driver assertions and case registration.
local function sweep_cases(helpers)
	helpers.describe("Benchmark core: the sweep", function()
		helpers.it("primes with the previous prefix, then sends the candidates one after another", function()
			local run = sweep(sweep_data({ strategies = { "single", "sequential" }, text = "ab cd ef" }), {
				reply(1, 900), reply(4, 10), reply(1, 900), reply(5, 20),
				reply(1, 900), reply(6, 30), reply(7, 40), reply(1, 900), reply(8, 50), reply(9, 60),
			})
			helpers.assert_eq(run.sent, {
				"1 tok @1 2-3 en: a", "28 tok @1 2-3 en: ab ",
				"1 tok @1 2-3 en: ab ", "28 tok @1 2-3 en: ab cd ",
				"1 tok @1 2-3 en: a", "28 tok @1 2-3 en: ab ", "28 tok @1.25 2-3 en: ab ",
				"1 tok @1 2-3 en: ab ", "28 tok @1 2-3 en: ab cd ", "28 tok @1.25 2-3 en: ab cd ",
			})
			for index = 1, 10 do helpers.assert_eq(run.urls[index], "http://host/v1/chat/completions m") end
			helpers.assert_eq(run.progress, { "0/4 3 single", "1/4 3 single", "2/4 3 sequential", "3/4 3 sequential" })
			helpers.assert_eq(run.results, { { cancelled = false, cells = {
				{ words = 3, strategy = "single", samples = {
					{ first_ms = 10, all_ms = 10, tokens = 4 }, { first_ms = 20, all_ms = 20, tokens = 5 },
				} },
				{ words = 3, strategy = "sequential", samples = {
					{ first_ms = 30, all_ms = 70, tokens = 13 }, { first_ms = 50, all_ms = 110, tokens = 17 },
				} },
			} } })
		end)

		helpers.it("repeats the prefixes at each length, at the user's temperature", function()
			local data = sweep_data({ words = { 1, 3 }, repeats = 2 })
			data.defaults.llm_temperature = 0.5
			local run = sweep(data, {
				reply(1, 1), reply(1, 1), reply(1, 1), reply(1, 1), reply(1, 1), reply(1, 1), reply(1, 1), reply(1, 1),
			})
			helpers.assert_eq(run.sent, {
				"1 tok @0.5 1-1 en: a", "16 tok @0.5 1-1 en: ab ", "1 tok @0.5 1-1 en: a", "16 tok @0.5 1-1 en: ab ",
				"1 tok @0.5 2-3 en: a", "28 tok @0.5 2-3 en: ab ", "1 tok @0.5 2-3 en: a", "28 tok @0.5 2-3 en: ab ",
			})
			helpers.assert_eq(run.progress, { "0/4 1 single", "1/4 1 single", "2/4 3 single", "3/4 3 single" })
			helpers.assert_eq(#run.results, 1)
		end)

		for _, case in ipairs({
			{ "keeps the first error and still sends the next candidate", { 500, "{}", 10 }, { 503, "{}", 20 },
				{ first_ms = 10, all_ms = 30, tokens = 0, error = "HTTP 500" } },
			{ "takes any status but 200 for an error, kept when a success follows", { 201, "{}", 10 }, reply(3, 20),
				{ first_ms = 10, all_ms = 30, tokens = 3, error = "HTTP 201" } },
			{ "reports a server that never answered", reply(3, 10), { 0, nil, nil },
				{ first_ms = 10, all_ms = 10, tokens = 3, error = "HTTP 0" } },
			{ "counts no token when the answer names none", { 200, "{}", 10 }, { 200, "5", 20 },
				{ first_ms = 10, all_ms = 30, tokens = 0 } },
			{ "counts no token in an unreadable answer", { 200, "{", 10 }, { 200, '{"usage":{}}', 20 },
				{ first_ms = 10, all_ms = 30, tokens = 0 } },
		}) do
			helpers.it(case[1], function()
				local run = sweep(sweep_data({ strategies = { "sequential" } }), { reply(1, 900), case[2], case[3] })
				helpers.assert_eq(run.results, { { cancelled = false, cells = {
					{ words = 3, strategy = "sequential", samples = { case[4] } },
				} } })
			end)
		end
	end)
end

--- Registers where a cancel stops the sweep.
--- @param helpers table Driver assertions and case registration.
local function cancel_cases(helpers)
	helpers.describe("Benchmark core: a cancel", function()
		helpers.it("before the start sends nothing and reports no cell", function()
			for _, words in ipairs({ { 3 }, {} }) do
				local run = start(sweep_data({ words = words }), true)
				helpers.assert_eq({ run.sent, run.progress, run.results }, { {}, {}, { { cells = {}, cancelled = true } } })
			end
		end)

		for _, case in ipairs({
			{ "during the primer sends no candidate", { reply(1, 900) } },
			{ "between two candidates sends no other", { reply(1, 900), reply(4, 10) } },
		}) do
			helpers.it(case[1], function()
				local run = sweep(sweep_data({ strategies = { "sequential" }, repeats = 2 }), case[2], #case[2])
				helpers.assert_eq({ #run.sent, #run.waiting, #run.results }, { #case[2], 0, 1 })
				helpers.assert_eq(run.results[1].cancelled, true)
			end)
		end

		helpers.it("after a sample reports the finished cells and the one it interrupts", function()
			local run = sweep(sweep_data({ words = { 1, 3, 5 }, text = "ab cd ef" }), {
				reply(1, 900), reply(4, 10), reply(1, 900), reply(5, 20), reply(1, 900), reply(6, 30),
			}, 6)
			helpers.assert_eq(#run.sent, 6)
			helpers.assert_eq(run.results, { { cancelled = true, cells = {
				{ words = 1, strategy = "single", samples = {
					{ first_ms = 10, all_ms = 10, tokens = 4 }, { first_ms = 20, all_ms = 20, tokens = 5 },
				} },
				{ words = 3, strategy = "single", samples = { { first_ms = 30, all_ms = 30, tokens = 6 } } },
			} } })
		end)
	end)
end





-- =========================================
-- =========================================
-- ======= 3/ Statistics And Reports =======
-- =========================================
-- =========================================

--- A cell of three measured samples and one failed: medians 200 and 500 ms,
--- p90 400 and 900 ms, 34 tokens in 1700 ms.
--- @param words number Continuation length.
--- @param strategy string Sweep strategy.
--- @return table cell
local function measured_cell(words, strategy)
	return { words = words, strategy = strategy, samples = {
		{ first_ms = 400, all_ms = 900, tokens = 14 }, { first_ms = 100, all_ms = 300, tokens = 12 },
		{ first_ms = 7, all_ms = 7, tokens = 99, error = "HTTP 500" }, { first_ms = 200, all_ms = 500, tokens = 8 },
	} }
end

--- A run with one pair of each status.
--- @return table run
local function finished_run()
	return { started_at = "2026-01-02 03:04:05", machine = { ram_gb = 16 }, pairs = {
		{ label = "A", runtime = "ra", model = "ma", status = "done", cells = {
			measured_cell(3, "sequential"),
			{ words = 5, strategy = "single", samples = { { first_ms = 12, all_ms = 40, tokens = 1 } } },
		} },
		{ label = "B", runtime = "rb", model = "mb", status = "skipped", reason = "ram" },
		{ label = "C", runtime = "rc", model = "mc", status = "failed", reason = "no_free_port", cells = {} },
		{ label = "D", runtime = "rd", model = "md", status = "cancelled", cells = {
			{ words = 3, strategy = "sequential", samples = { { all_ms = 0, tokens = 0, error = "HTTP 0" } } },
		} },
	} }
end

--- Registers the percentiles and the figures of one cell.
--- @param helpers table Driver assertions and case registration.
local function statistics_cases(helpers)
	helpers.describe("Benchmark core: statistics", function()
		for _, case in ipairs({
			{ "the median of an odd count is the middle", { 30, 10, 20 }, 0.5, 20 },
			{ "the median of an even count is the lower middle", { 40, 10, 30, 20 }, 0.5, 20 },
			{ "p90 of ten is the ninth", { 10, 9, 8, 7, 6, 5, 4, 3, 2, 1 }, 0.9, 9 },
			{ "one value is every percentile", { 7 }, 0.9, 7 },
			{ "a share of zero is the smallest", { 3, 2 }, 0, 2 },
			{ "what is not a number is ignored", { "1", 5, false, 4 }, 0.5, 4 },
			{ "no number has no percentile", { "1" }, 0.5, nil },
		}) do
			helpers.it(case[1], function() helpers.assert_eq(Core.percentile(case[2], case[3]), case[4]) end)
		end

		helpers.it("a cell counts its failed samples and leaves them out of the figures", function()
			helpers.assert_eq(Core.cell_stats(measured_cell(3, "sequential")), {
				words = 3, strategy = "sequential", n = 4, errors = 1,
				first_p50 = 200, first_p90 = 400, all_p50 = 500, all_p90 = 900, tok_s = 20,
			})
		end)

		helpers.it("a cell has a decode rate from the first measured millisecond, none without", function()
			helpers.assert_eq(Core.cell_stats({ samples = { { first_ms = 1, all_ms = 1, tokens = 5 } } }).tok_s, 5000)
			helpers.assert_eq(Core.cell_stats({ words = 1, strategy = "single", samples = {
				{ first_ms = 0, all_ms = 0, tokens = 5 },
			} }), { words = 1, strategy = "single", n = 1, errors = 0, first_p50 = 0, first_p90 = 0, all_p50 = 0, all_p90 = 0 })
		end)

		helpers.it("names the reasons the runtime entry point answers", function()
			helpers.assert_eq(Core.SKIP_REASON, {
				unknown_runtime = "unknown_runtime", unsupported = "unsupported", runtime_missing = "runtime_missing",
				model_missing = "model_missing", no_free_port = "no_free_port",
			})
		end)
	end)
end

--- Registers the Markdown report, the JSON report and the summary.
--- @param helpers table Driver assertions and case registration.
local function report_cases(helpers)
	helpers.describe("Benchmark core: reports", function()
		helpers.it("the Markdown report has one row per cell, or one for a pair without any", function()
			helpers.assert_eq(Core.report_markdown(finished_run(), t), table.concat({
				"# Report", "", "Started: 2026-01-02 03:04:05", "Memory: 16 GB", "",
				"| Pair | Status | Words | Strategy | First | All | tok/s | n |",
				"| --- | --- | ---: | --- | ---: | ---: | ---: | ---: |",
				"| A | Finished | 3 | sequential | 200 / 400 | 500 / 900 | 20.0 | 4 (1 ✗) |",
				"| A | Finished | 5 | single | 12 / 12 | 40 / 40 | 25.0 | 1 |",
				"| B | Left out (ram) | | | | | | |",
				"| C | Broken (no_free_port) | | | | | | |",
				"| D | Stopped | 3 | sequential | — / — | — / — | — | 1 (1 ✗) |",
				"", "Legend.", "",
			}, "\n"))
		end)

		helpers.it("the Markdown report says when the memory is unknown", function()
			helpers.assert_contains(Core.report_markdown({ started_at = "now", machine = {}, pairs = {} }, t), "\nMemory: ? GB\n")
		end)

		helpers.it("the JSON report holds the figures of every pair", function()
			helpers.assert_eq(Json.decode(Core.report_json(finished_run())), {
				started_at = "2026-01-02 03:04:05", machine = { ram_gb = 16 }, pairs = {
					{ label = "A", runtime = "ra", model = "ma", status = "done", cells = {
						{ words = 3, strategy = "sequential", n = 4, errors = 1,
							first_p50 = 200, first_p90 = 400, all_p50 = 500, all_p90 = 900, tok_s = 20 },
						{ words = 5, strategy = "single", n = 1, errors = 0,
							first_p50 = 12, first_p90 = 12, all_p50 = 40, all_p90 = 40, tok_s = 25 },
					} },
					{ label = "B", runtime = "rb", model = "mb", status = "skipped", reason = "ram", cells = {} },
					{ label = "C", runtime = "rc", model = "mc", status = "failed", reason = "no_free_port", cells = {} },
					{ label = "D", runtime = "rd", model = "md", status = "cancelled", cells = {
						{ words = 3, strategy = "sequential", n = 1, errors = 1 },
					} },
				},
			})
		end)

		local function reason_text(reason) return "why " .. reason end
		helpers.it("the summary quotes the sequential medians at the asked length, else the status", function()
			helpers.assert_eq(Core.summary(finished_run(), t, 3, reason_text),
				"• A = 200 ms / 500 ms, 20.0 tok/s\n• B = Left out (why ram)\n• C = Broken (why no_free_port)\n"
					.. "• D = — ms / — ms, — tok/s")
			helpers.assert_eq(Core.summary(finished_run(), t, 5, reason_text),
				"• A = Finished\n• B = Left out (why ram)\n• C = Broken (why no_free_port)\n• D = Stopped")
		end)

		helpers.it("the summary refuses to run without the localized reasons", function()
			helpers.assert_contains(helpers.assert_throws(function() Core.summary(finished_run(), t, 3, "why") end),
				"the benchmark summary needs the localized reason sentences")
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	request_cases(helpers)
	plan_cases(helpers)
	sweep_cases(helpers)
	cancel_cases(helpers)
	statistics_cases(helpers)
	report_cases(helpers)
end

return M
