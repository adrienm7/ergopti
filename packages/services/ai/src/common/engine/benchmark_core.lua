--- common/ai/engine/benchmark_core.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Core
--- DESCRIPTION:
--- The in-app port of {tools}/bench/ai-keystroke's sweep: for one running
--- (runtime, model) session it sends the app's own prediction request for
--- typed prefixes of the benchmark sentences, at each continuation length,
--- with one candidate and with the app's sequential variants, and reports
--- the latency of the first and of every candidate and the decode rate.
--- The driver injects the HTTP post and the clock, so the same core runs on
--- every driver and in the tests against a fake server.
---
--- FEATURES & RATIONALE:
--- 1. The app's request, not a copy: the context cap and the token budget come
---    from prompt_builder_core.lua, each candidate's temperature from
---    policy/temperature.lua, the prompt from profiles.json, the stops
---    from inference.json and the local-server body fields from
---    local_servers.json (thinking off), as the drivers send them.
--- 2. Realistic cache: before each measured request a 1-token primer sends the
---    previous prefix, so a server that reuses its prompt cache is measured as
---    the user's typing would use it.
--- 3. Cancel between requests: a cancel ends the pair after the request in
---    flight; the finished samples are still reported, the interrupted one is
---    not a measure.
--- 4. Admission first: a pair whose RAM need exceeds the share of memory the
---    plan allows, or with too little free disk for its report, is skipped
---    with its reason before anything starts.
--- ==============================================================================

local M = {}

local Json          = require("core.text.engine.json")
local LabelValue    = require("core.i18n.engine.label_value")
local PromptBuilder = require("ai.engine.prediction.prompt_builder_core")
local Temperature   = require("ai.engine.policy.temperature")

-- The profile the measured request uses: the app's default line prediction.
M.PROFILE = "basic"

-- Why a runtime and model pair cannot run, as the runtime entry point
-- (macos/ai/engine/runtimes/control.lua) answers it and the report names it.
M.SKIP_REASON = {
	unknown_runtime = "unknown_runtime",
	unsupported     = "unsupported",
	runtime_missing = "runtime_missing",
	model_missing   = "model_missing",
	no_free_port    = "no_free_port",
}

-- The locale key of each pair status the report names.
local STATUS_KEYS = {
	done = "ai_benchmark.status_done", skipped = "ai_benchmark.status_skipped",
	failed = "ai_benchmark.status_failed", cancelled = "ai_benchmark.status_cancelled",
}





-- ======================================
-- ======================================
-- ======= 1/ The App's Request =========
-- ======================================
-- ======================================

--- Finds a profile by id.
--- @param profiles table profiles.json.
--- @param id string Profile id.
--- @return table profile
local function find_profile(profiles, id)
	local list = type(profiles) == "table" and (profiles.profiles or profiles) or {}
	for _, profile in ipairs(list) do
		if type(profile) == "table" and profile.id == id then return profile end
	end
	error("benchmark: unknown prompt profile " .. tostring(id))
end

--- Builds the request the app sends for one typed buffer.
--- @param data table { defaults, inference, profiles, local_servers } decoded shared files.
--- @param buffer string The text typed so far.
--- @param max_words number Continuation length in words.
--- @param variants number Candidates (1 or the app's number of predictions).
--- @param language string Prompt fallback language.
--- @return table request { messages, max_tokens, temperatures, stop, extra }
function M.build_request(data, buffer, max_words, variants, language)
	local defaults = data.defaults
	local min_words = math.min(defaults.llm_min_words, max_words)
	local params = PromptBuilder.build_params(buffer, {
		max_words = max_words, min_words = min_words, num_predictions = variants,
		language = language, context_window_chars = defaults.llm_context_length,
	})
	local profile = find_profile(data.profiles, M.PROFILE)
	local template = profile.system_single
	if type(template) ~= "string" or not template:find("{context}", 1, true) then
		error("benchmark: the " .. M.PROFILE .. " profile has no {context} template")
	end
	local function literal(value) return (tostring(value):gsub("%%", "%%%%")) end
	local user = template:gsub("{min_words}", literal(min_words)):gsub("{max_words}", literal(max_words))
		:gsub("{language}", literal(language))
	local at = user:find("{context}", 1, true)
	user = user:sub(1, at - 1) .. params.context .. user:sub(at + #"{context}")
	local temperatures = {}
	for index = 1, variants do
		temperatures[index] = Temperature.candidate(data.inference.diversity_temperature, defaults.llm_temperature, index,
			defaults.llm_auto_raise_temp)
	end
	local extra = {}
	for key, value in pairs(type(data.local_servers) == "table" and data.local_servers.request_fields or {}) do
		if type(key) == "string" and key:sub(1, 1) ~= "_" then extra[key] = value end
	end
	return {
		messages = { { role = "user", content = user } },
		max_tokens = params.max_tokens,
		temperatures = temperatures,
		stop = data.inference.stop_sequences.line,
		extra = extra,
	}
end

--- The JSON body of one chat completion.
--- @param request table From build_request.
--- @param model string Model id the server names.
--- @param temperature number This candidate's temperature.
--- @param max_tokens number|nil Override (the 1-token primer).
--- @return string body
function M.body(request, model, temperature, max_tokens)
	local body = {
		model = model, messages = request.messages, stream = false,
		max_tokens = max_tokens or request.max_tokens, temperature = temperature, stop = request.stop,
	}
	for key, value in pairs(request.extra) do
		if body[key] == nil then body[key] = value end
	end
	return Json.encode(body)
end





-- ====================================
-- ====================================
-- ======= 2/ Typed Prefixes ==========
-- ====================================
-- ====================================

--- The buffers at which a word just ended (the app's word trigger), with the
--- prefix before each, spread evenly over all sentences.
--- @param sentences table { { language, text } }.
--- @param count number How many prefixes to keep.
--- @return table prefixes { { language, prefix, previous } }
function M.sample_prefixes(sentences, count)
	local all = {}
	for _, sentence in ipairs(sentences) do
		local text, previous = sentence.text, ""
		for index = 2, #text do
			local char = text:sub(index, index)
			if char:match("%s") and text:sub(index - 1, index - 1):match("%S") then
				local prefix = text:sub(1, index)
				all[#all + 1] = { language = sentence.language, prefix = prefix, previous = previous }
				previous = prefix
			end
		end
	end
	if #all <= count then return all end
	local picked = {}
	for index = 0, count - 1 do
		picked[#picked + 1] = all[math.floor((index + 0.5) * #all / count) + 1]
	end
	return picked
end





-- =================================
-- =================================
-- ======= 3/ Admission ============
-- =================================
-- =================================

--- Whether a pair may run on this machine.
--- @param need table { ram_gb } from the catalogue.
--- @param machine table { ram_gb, free_disk_gb }.
--- @param admission table benchmark.json admission.
--- @return boolean admitted
--- @return string|nil reason "ram" or "disk"
function M.admit(need, machine, admission)
	local ram = tonumber(need and need.ram_gb)
	if ram and tonumber(machine.ram_gb) and ram > machine.ram_gb * admission.ram_share then return false, "ram" end
	if tonumber(machine.free_disk_gb) and machine.free_disk_gb < admission.min_free_disk_gb then return false, "disk" end
	return true, nil
end





-- ================================
-- ================================
-- ======= 4/ The Sweep ===========
-- ================================
-- ================================

--- The first character of a text, whole: half of one is not valid JSON text.
--- @param text string UTF-8 text.
--- @return string character
local function first_character(text)
	return text:match("^[^\128-\191][\128-\191]*")
end

--- Runs the sweep against one ready session.
--- @param ports table { post = function(url, body, on_result(status, body, elapsed_ms)), now_ms = function() }.
--- @param session table { openai_base_url, model_id }.
--- @param data table Shared data (as build_request) plus benchmark = benchmark.json.
--- @param hooks table { progress = function(done, total, cell), cancelled = function() -> boolean }; the
---        cell { words, strategy } is the driver's to word in the user's language, never English text.
--- @param on_done function Receives (cells, cancelled): cells = { { words, strategy, samples } },
---        sample = { first_ms, all_ms, tokens, error }.
function M.run_sweep(ports, session, data, hooks, on_done)
	local sweep = data.benchmark.sweep
	local variants = data.defaults.llm_num_predictions
	local prefixes = M.sample_prefixes(data.benchmark.sentences, sweep.prefixes)
	local url = session.openai_base_url .. "/chat/completions"
	local jobs = {}
	for _, words in ipairs(sweep.words) do
		for _, strategy in ipairs(sweep.strategies) do
			local job = { cell = { words = words, strategy = strategy, samples = {} }, samples = {} }
			for _ = 1, sweep.repeats do
				for _, sample in ipairs(prefixes) do job.samples[#job.samples + 1] = sample end
			end
			jobs[#jobs + 1] = job
		end
	end
	local total = 0
	for _, job in ipairs(jobs) do total = total + #job.samples end
	local done_count, cells = 0, {}

	local function post(body, callback)
		ports.post(url, body, function(status, response, elapsed)
			local decoded = type(response) == "string" and Json.decode(response) or nil
			local usage = type(decoded) == "table" and decoded.usage or nil
			callback(status == 200, type(usage) == "table" and tonumber(usage.completion_tokens) or 0, elapsed,
				status ~= 200 and ("HTTP " .. tostring(status)) or nil)
		end)
	end

	local job_index, sample_index = 1, 0
	local step
	--- Measures one sample: the primer, then one or every variant in order.
	local function measure(job, sample)
		local cell = job.cell
		local count = cell.strategy == "single" and 1 or variants
		local request = M.build_request(data, sample.prefix, cell.words, count, sample.language)
		local primer = M.build_request(data, sample.previous ~= "" and sample.previous or first_character(sample.prefix),
			cell.words, 1, sample.language)
		post(M.body(primer, session.model_id, primer.temperatures[1], 1), function()
			local result = { first_ms = nil, all_ms = 0, tokens = 0, error = nil }
			local variant = 0
			local function next_variant()
				variant = variant + 1
				if variant > count then
					cell.samples[#cell.samples + 1] = result
					done_count = done_count + 1
				end
				-- A sample a cancel cut short is no measure: it is left out
				if variant > count or hooks.cancelled() then return step() end
				post(M.body(request, session.model_id, request.temperatures[variant]), function(ok, tokens, elapsed, err)
					if not ok then result.error = result.error or err end
					result.all_ms = result.all_ms + (elapsed or 0)
					if variant == 1 then result.first_ms = elapsed end
					result.tokens = result.tokens + tokens
					next_variant()
				end)
			end
			next_variant()
		end)
	end

	step = function()
		if hooks.cancelled() then
			-- The cell measured so far is still reported.
			local current = jobs[job_index]
			if current and #current.cell.samples > 0 then cells[#cells + 1] = current.cell end
			on_done(cells, true)
			return
		end
		local job = jobs[job_index]
		if not job then
			on_done(cells, false)
			return
		end
		sample_index = sample_index + 1
		local sample = job.samples[sample_index]
		if not sample then
			cells[#cells + 1] = job.cell
			job_index, sample_index = job_index + 1, 0
			step()
			return
		end
		hooks.progress(done_count, total, { words = job.cell.words, strategy = job.cell.strategy })
		measure(job, sample)
	end
	step()
end





-- ==================================
-- ==================================
-- ======= 5/ Statistics ============
-- ==================================
-- ==================================

--- One percentile of a list of numbers (nearest rank), or nil when empty.
--- @param values table Numbers.
--- @param share number 0.5 for the median, 0.9 for p90.
--- @return number|nil value
function M.percentile(values, share)
	local sorted = {}
	for _, value in ipairs(values) do if type(value) == "number" then sorted[#sorted + 1] = value end end
	if #sorted == 0 then return nil end
	table.sort(sorted)
	return sorted[math.max(1, math.ceil(share * #sorted))]
end

--- Summarises one cell.
--- @param cell table { words, strategy, samples }.
--- @return table stats { words, strategy, n, errors, first_p50, first_p90, all_p50, all_p90, tok_s }
function M.cell_stats(cell)
	local first, all, tokens, ms, errors = {}, {}, 0, 0, 0
	for _, sample in ipairs(cell.samples) do
		if sample.error then
			errors = errors + 1
		else
			first[#first + 1] = sample.first_ms
			all[#all + 1] = sample.all_ms
			tokens, ms = tokens + sample.tokens, ms + sample.all_ms
		end
	end
	return {
		words = cell.words, strategy = cell.strategy, n = #cell.samples, errors = errors,
		first_p50 = M.percentile(first, 0.5), first_p90 = M.percentile(first, 0.9),
		all_p50 = M.percentile(all, 0.5), all_p90 = M.percentile(all, 0.9),
		tok_s = ms > 0 and tokens * 1000 / ms or nil,
	}
end





-- ===============================
-- ===============================
-- ======= 6/ The Report =========
-- ===============================
-- ===============================

local function ms(value) return value and string.format("%.0f", value) or "—" end

--- The Markdown report of a whole run.
--- @param run table { started_at, machine = { ram_gb, os }, pairs = { { label, runtime, model,
---        status = "done"|"skipped"|"failed"|"cancelled", reason, cells } } }.
--- @param t function Locale lookup (key -> text).
--- @return string markdown
function M.report_markdown(run, t)
	local lines = {
		"# " .. t("ai_benchmark.report_title"), "",
		string.format("%s: %s", t("ai_benchmark.report_started"), tostring(run.started_at)),
		string.format("%s: %s GB", t("ai_benchmark.report_ram"), tostring(run.machine.ram_gb or "?")), "",
		"| " .. t("ai_benchmark.col_pair") .. " | " .. t("ai_benchmark.col_status") .. " | "
			.. t("ai_benchmark.col_words") .. " | " .. t("ai_benchmark.col_strategy") .. " | "
			.. t("ai_benchmark.col_first") .. " | " .. t("ai_benchmark.col_all") .. " | tok/s | n |",
		"| --- | --- | ---: | --- | ---: | ---: | ---: | ---: |",
	}
	for _, pair in ipairs(run.pairs) do
		local status = t(STATUS_KEYS[pair.status]) .. (pair.reason and (" (" .. pair.reason .. ")") or "")
		if not pair.cells or #pair.cells == 0 then
			lines[#lines + 1] = string.format("| %s | %s | | | | | | |", pair.label, status)
		end
		for _, cell in ipairs(pair.cells or {}) do
			local s = M.cell_stats(cell)
			lines[#lines + 1] = string.format("| %s | %s | %d | %s | %s / %s | %s / %s | %s | %d%s |",
				pair.label, status, s.words, s.strategy, ms(s.first_p50), ms(s.first_p90), ms(s.all_p50), ms(s.all_p90),
				s.tok_s and string.format("%.1f", s.tok_s) or "—", s.n, s.errors > 0 and (" (" .. s.errors .. " ✗)") or "")
		end
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = t("ai_benchmark.report_legend")
	return table.concat(lines, "\n") .. "\n"
end

--- The machine-readable report.
--- @param run table As report_markdown.
--- @return string json
function M.report_json(run)
	local out = { started_at = run.started_at, machine = run.machine, pairs = {} }
	for _, pair in ipairs(run.pairs) do
		local stats = {}
		for _, cell in ipairs(pair.cells or {}) do stats[#stats + 1] = M.cell_stats(cell) end
		out.pairs[#out.pairs + 1] = { label = pair.label, runtime = pair.runtime, model = pair.model,
			status = pair.status, reason = pair.reason, cells = stats }
	end
	return Json.encode(out)
end

--- The one-paragraph summary shown when the run ends: per pair, the median
--- first-candidate latency at the app's default length.
--- @param run table As report_markdown.
--- @param t function Locale lookup.
--- @param words number The continuation length to quote.
--- @param reason_text function Localized sentence of a runner reason: the
---   reason itself is a code or a runtime's English detail, never user text.
--- @return string summary
function M.summary(run, t, words, reason_text)
	assert(type(reason_text) == "function", "the benchmark summary needs the localized reason sentences")
	local lines = {}
	for _, pair in ipairs(run.pairs) do
		local text = t(STATUS_KEYS[pair.status]) .. (pair.reason and (" (" .. reason_text(pair.reason) .. ")") or "")
		for _, cell in ipairs(pair.cells or {}) do
			if cell.words == words and cell.strategy == "sequential" then
				local s = M.cell_stats(cell)
				text = string.format("%s ms / %s ms, %s tok/s", ms(s.first_p50), ms(s.all_p50),
					s.tok_s and string.format("%.1f", s.tok_s) or "—")
			end
		end
		lines[#lines + 1] = "• " .. LabelValue.compose(t, pair.label, text)
	end
	return table.concat(lines, "\n")
end

return M
