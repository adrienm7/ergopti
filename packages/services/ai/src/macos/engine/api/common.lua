--- ai/engine/api/common.lua

--- ==============================================================================
--- MODULE: LLM API Common Helpers
--- DESCRIPTION:
--- Centralizes shared helpers used by every LLM backend (MLX, Ollama, remote API)
--- — diversity temperature stepping, exact-text deduplication, retry policy.
--- The tunable numbers live in ``static/ergopti_plus/_shared/ai/data/inference.json``
--- next to defaults.json so the AHK twin (modules/llm/api_common.ahk) reads
--- the SAME values: change a knob there and both drivers track it in lockstep.
---
--- FEATURES & RATIONALE:
--- 1. Single source of truth: tunables (diversity step, retry multiplier, dedup
---    default, rate-limit floor) live in JSON next to the rest of the LLM
---    shared config — no constant ever ships in two languages by accident.
--- 2. Dedup Strategy: Keeps exact dedup behaviour consistent across engines.
--- 3. Diversity Step: Applies the same per-request temperature increment.
--- 4. Unified Logging: Emits the same prediction summary format everywhere.
--- ==============================================================================

local M = {}
local hs     = hs
local Logger = require("core.logger.engine.logger")
local Paths  = require("core.fs.engine.paths")
local FileSystem = require("core.fs.adapters.file_system")   -- OS-pure file read (port FileSystem)
local JsonCodec  = require("core.fs.adapters.json_codec")    -- OS-pure JSON decode (port JsonCodec)
local Temperature = require("ai.engine.policy.temperature")       -- shared diversity temperature algorithm
local FailureClass = require("ai.engine.policy.failure_class")     -- shared authentication-failure verdict
local LOG    = "llm.api_common"




-- =====================================
-- =====================================
-- ======= 1/ Shared Constants =========
-- =====================================
-- =====================================

--- Hardcoded fallback used when inference.json can't be read. Values match
--- the JSON committed alongside this file — keeping them here too means a
--- corrupted / missing JSON never leaves the engine in an undefined state.
local FALLBACK = {
	diversity_temperature = {
		step_when_base_le_0_15  = 0.24,
		step_when_base_le_0_35  = 0.18,
		step_default            = 0.12,
		effective_base_floor    = 0.20,
		max_temperature         = 1.30,
	},
	dedup = {
		enabled_by_default = true,
	},
	retry = {
		max_multiplier         = 2,
		retry_temperature_step = 0.18,
		retry_extra_tokens     = 5,
	},
	stop_sequences = {
		batch = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:" },
		line  = { "<|eot_id|>", "<|im_end|>", "[/INST]", "PREFIX:", "TAIL:", "\n\n", "===", "\n", "\r", "</", "Suite finale", "SUITE", "NEXT_WORDS:" },
	},
}

--- Loads the inference.json sitting next to defaults.json. The path is resolved
--- through the single shared-tree resolver (Paths.shared), which performs the
--- dual-root upward walk — robust to packaged .app builds and symlinked
--- ~/.hammerspoon setups alike. Falls back to FALLBACK on any read/parse failure.
--- @return table The constants table (always non-nil — falls back to FALLBACK).
local function load_inference_constants()
	local p = Paths.shared("ai/data/inference.json")
	if type(p) == "string" and p ~= "" then
		local fh = io.open(p, "r")
		if fh then
			local raw = fh:read("*a")
			fh:close()
			local parsed, decode_err = JsonCodec.decode(raw)
			if decode_err == nil and type(parsed) == "table" then
				Logger.debug(LOG, "Loaded inference constants from %s.", p)
				return parsed
			end
		end
	end
	Logger.warn(LOG, "inference.json not found — using hardcoded fallback.")
	return FALLBACK
end

local INFERENCE = load_inference_constants()

--- Loads the default generation temperature from the shared defaults.json — the
--- same single source DEFAULT_STATE is built from — so every backend's defensive
--- temperature fallback resolves to one value instead of a literal duplicated
--- across the backend adapters. Mirrors 0.1 only when the JSON is unreadable,
--- matching the FALLBACK convention above (a corrupt JSON never leaves the
--- temperature nil).
--- @return number The default generation temperature.
local function load_default_temperature()
	local p = Paths.shared("ai/data/defaults.json")
	if type(p) == "string" and p ~= "" then
		local raw = FileSystem.read(p)
		if raw then
			local ok, parsed = pcall(JsonCodec.decode, raw)
			if ok and type(parsed) == "table" and tonumber(parsed.llm_temperature) then
				return tonumber(parsed.llm_temperature)
			end
		end
	end
	Logger.warn(LOG, "defaults.json llm_temperature unreadable — using mirrored fallback.")
	return 0.1
end

--- Default generation temperature, single-sourced from defaults.json. Backends
--- read it as ``ApiCommon.DEFAULT_TEMPERATURE`` for their defensive fallback so
--- the value is never hardcoded at the call site.
local DEFAULT_TEMPERATURE = load_default_temperature()
M.DEFAULT_TEMPERATURE = DEFAULT_TEMPERATURE

--- The temperature of the AI menu's « Test a prediction », from defaults.json. It
--- has no mirror: a test sent at another temperature would prove nothing, so a
--- missing value fails that test with its cause.
--- @return number
function M.test_prediction_temperature()
	local raw = FileSystem.read(Paths.shared("ai/data/defaults.json"))
	local parsed = raw and JsonCodec.decode(raw)
	local value = type(parsed) == "table" and tonumber(parsed.llm_test_prediction_temperature)
	if not value then error("defaults.json has no llm_test_prediction_temperature", 0) end
	return value
end

--- Loads the default Ollama keep-alive window from the shared defaults.json — the
--- single source every payload builder reads so "30m" is never hardcoded at the
--- call site. Mirrors "30m" only when the JSON is unreadable, matching the
--- FALLBACK convention above (a corrupt JSON never leaves keep_alive nil).
--- @return string The default keep-alive window.
local function load_default_keep_alive()
	local p = Paths.shared("ai/data/defaults.json")
	if type(p) == "string" and p ~= "" then
		local raw = FileSystem.read(p)
		if raw then
			local ok, parsed = pcall(JsonCodec.decode, raw)
			if ok and type(parsed) == "table" and type(parsed.llm_ollama_keep_alive) == "string" then
				return parsed.llm_ollama_keep_alive
			end
		end
	end
	Logger.warn(LOG, "defaults.json llm_ollama_keep_alive unreadable — using mirrored fallback.")
	return "30m"
end

--- Default Ollama keep-alive window, single-sourced from defaults.json. Backends
--- read it as ``ApiCommon.OLLAMA_KEEP_ALIVE`` so the value is never hardcoded at
--- the payload call site (the AHK twin seeds LLM_OLLAMA_KEEP_ALIVE the same way).
M.OLLAMA_KEEP_ALIVE = load_default_keep_alive()

--- Picks a field from the JSON config, falling back to FALLBACK on miss.
--- Keeps the call sites readable: ``cfg("diversity_temperature", "step_default")``.
local function cfg(section, key)
	local sub = INFERENCE[section]
	if type(sub) == "table" and sub[key] ~= nil then return sub[key] end
	return FALLBACK[section][key]
end

M.DEFAULT_DEDUPLICATION_ENABLED = cfg("dedup", "enabled_by_default") == true

-- The diversity policy the shared algorithm reads, resolved and validated once
-- at load: a broken policy fails here rather than inside a request callback,
-- where the error would vanish with the prediction.
local DIVERSITY_POLICY = {}
for _, key in ipairs(Temperature.POLICY_KEYS) do
	DIVERSITY_POLICY[key] = cfg("diversity_temperature", key)
end
Temperature.validate(DIVERSITY_POLICY)

--- Returns the `candidates` section of inference.json: which backends receive
--- every candidate's request at once (batching.backend_overlaps reads it and
--- refuses a missing or malformed one, so no driver guesses).
--- @return table|nil candidates
function M.candidates_policy()
	return INFERENCE.candidates
end

--- Returns the full retry policy, intended for the sequential fetch loop.
--- @return number max_multiplier, number retry_temperature_step, number retry_extra_tokens
function M.get_retry_policy()
	return cfg("retry", "max_multiplier"),
		cfg("retry", "retry_temperature_step"),
		cfg("retry", "retry_extra_tokens")
end

--- Whether a failed prediction call was refused for its credential: such a call
--- is never retried, because the same key is refused again.
--- @param failure any The failure detail a backend callback received.
--- @return boolean refused
function M.is_authentication_failure(failure)
	return FailureClass.is_authentication_failure(failure)
end

--- Returns the stop-sequence array for the given backend variant.
--- Reads directly from the INFERENCE tree returned by the JSON codec.
--- Falls back to FALLBACK on a missing key so a corrupt inference.json never
--- leaves the engine with a nil stop list.
--- @param variant string One of "batch", "line".
--- @return table Array of stop-token strings.
function M.get_stop_sequences(variant)
	local seqs = INFERENCE.stop_sequences
	if type(seqs) == "table" and type(seqs[variant]) == "table" then
		return seqs[variant]
	end
	local fb = FALLBACK.stop_sequences and FALLBACK.stop_sequences[variant]
	if type(fb) == "table" then
		Logger.warn(LOG, "inference.json missing stop_sequences.%s — using hardcoded fallback.", variant)
		return fb
	end
	error("ergopti_plus: inference.json missing stop_sequences." .. tostring(variant) .. " and no fallback available")
end




-- =========================================
-- =========================================
-- ======= 2/ Diversity Temperature ========
-- =========================================
-- =========================================

--- Computes request temperature for a prediction variant through the shared
--- algorithm (_shared/ai/engine/policy/temperature.lua), which the Linux engine and the
--- AHK twin's vectors follow too: the step depends on the base unless one is
--- given, a base below the floor is raised from the second variant on, and the
--- result is clamped at the policy's maximum.
--- @param base_temp number Base temperature configured by the user.
--- @param variant_index number Index of the generated variant (1-based).
--- @param step number|nil Optional diversity increment per variant.
--- @return number The computed temperature.
function M.get_diversity_temperature(base_temp, variant_index, step)
	local idx = math.max(1, tonumber(variant_index) or 1)
	local base = tonumber(base_temp) or DEFAULT_TEMPERATURE
	return Temperature.variant(DIVERSITY_POLICY, base, idx, tonumber(step))
end

--- The temperature of candidate `variant_index` of a prediction request, the
--- shared ladder of every driver (Temperature.candidate): from the user's own
--- temperature, warmer per candidate when auto_raise is on. The backends used
--- to warm a base already raised for the count with a step of their own, which
--- sent 0.30/0.60/0.90 where Linux sent 0.10/0.44/0.68.
--- @param base_temp number The user's temperature.
--- @param variant_index number 1-based candidate index.
--- @param auto_raise boolean llm_auto_raise_temp.
--- @return number
function M.candidate_temperature(base_temp, variant_index, auto_raise)
	return Temperature.candidate(DIVERSITY_POLICY, base_temp, variant_index, auto_raise)
end




-- =====================================
-- =====================================
-- ======= 3/ Dedup Helpers ============
-- =====================================
-- =====================================

--- Builds an empty dedup statistics table.
--- @return table Stats with candidates, duplicates and kept counters.
function M.new_dedup_stats()
	return { candidates = 0, duplicates = 0, kept = 0 }
end

--- Inserts a prediction with optional exact-text deduplication.
--- @param results table Accumulator list.
--- @param pred table Candidate prediction object.
--- @param stats table|nil Dedup statistics accumulator.
--- @param dedup_enabled boolean Whether exact deduplication is enabled.
--- @param logger table Logger module.
--- @param log_name string Logger namespace.
--- @return boolean True when inserted, false when ignored.
function M.insert_prediction(results, pred, stats, dedup_enabled, logger, log_name)
	if type(results) ~= "table" or type(pred) ~= "table" then return false end
	if type(stats) == "table" then
		stats.candidates = (stats.candidates or 0) + 1
	end

	if dedup_enabled ~= true then
		table.insert(results, pred)
		if type(stats) == "table" then
			stats.kept = (stats.kept or 0) + 1
		end
		return true
	end

	local pred_text = tostring(pred.to_type or "")
	for _, existing in ipairs(results) do
		if tostring(existing.to_type or "") == pred_text then
			if logger and type(logger.debug) == "function" then
				logger.debug(log_name, "Déduplication: prédiction ignorée (doublon exact) → %s", pred_text:sub(1, 120))
			end
			if type(stats) == "table" then
				stats.duplicates = (stats.duplicates or 0) + 1
			end
			return false
		end
	end

	table.insert(results, pred)
	if type(stats) == "table" then
		stats.kept = (stats.kept or 0) + 1
	end
	return true
end




-- =====================================
-- =====================================
-- ======= 4/ Logging Helpers ==========
-- =====================================
-- =====================================

--- Logs prediction summary counters for one fetch strategy.
--- @param logger table Logger module.
--- @param log_name string Logger namespace.
--- @param mode string Strategy label (batch/parallel/sequential).
--- @param requested number Requested prediction count.
--- @param stats table|nil Dedup statistics.
--- @param kept_count number Final kept prediction count.
function M.log_prediction_summary(logger, log_name, mode, requested, stats, kept_count)
	if not logger or type(logger.info) ~= "function" then return end
	local s = type(stats) == "table" and stats or {}
	logger.info(
		log_name,
		"Résumé prédictions [%s]: demandées=%d, candidates=%d, doublons=%d, retenues=%d",
		tostring(mode or "unknown"),
		tonumber(requested) or 0,
		s.candidates or 0,
		s.duplicates or 0,
		type(kept_count) == "number" and kept_count or 0
	)
end


--- Invoke an LLM completion callback so a throw inside it cannot vanish.
---
--- Every backend hands its result to a caller-supplied callback, and those
--- hand-offs were written as bare `pcall(on_x, ...)`. pcall without inspecting
--- its result is not error handling, it is error deletion: an engine-side throw
--- — a parser choking on a malformed body, a renderer hitting a nil field —
--- became indistinguishable from a request that simply never completed. No
--- prediction, no error, nothing to search the log for. That is the exact shape
--- of the "green but no prediction" reports.
---
--- xpcall with a traceback rather than plain pcall: by the time the error
--- surfaces the stack is gone, and the traceback is the only thing that says
--- WHICH callback failed and where.
---
--- The error is contained rather than rethrown on purpose. These run from HTTP
--- completion handlers and timer callbacks, where an escaping exception reaches
--- Hammerspoon's own handler and is reported far from its cause; abandoning the
--- one request is the correct blast radius.
---
--- @param fn function|nil The callback. A non-function is a no-op, matching the
---        `type(x) == "function"` guards these call sites already carried.
--- @param name string Callback name, for the log line.
--- @param ... any Forwarded verbatim.
--- @return boolean|nil ok True only when a callable callback completed.
--- @return any result_or_error Exact callback result, or traceback on failure.
function M.protected_call(fn, name, ...)
	if type(fn) ~= "function" then return end
	return Logger.callback(LOG, name, fn, ...)
end


--- Writes a streaming request only after both native file operations acknowledge it.
--- Failed paths are retained: the pathname may have been replaced after opening,
--- so it cannot authorize deleting a concurrent file. Always close before reporting
--- a write failure, including one raised by the native file boundary.
--- @param path string Temporary payload pathname.
--- @param content string Encoded JSON request.
--- @return boolean written True only after exact write and close acknowledgements.
--- @return string|nil detail Local I/O failure, before any transport is allocated.
function M.write_stream_payload(path, content)
	local opened, file, open_error = pcall(io.open, path, "w")
	if not opened or not file then
		return false, tostring(opened and open_error or file)
	end
	local wrote, written, write_error = pcall(function() return file:write(content) end)
	local closed, close_result, close_error = pcall(function() return file:close() end)
	if not wrote or written ~= file then
		return false, "payload write failed: " .. tostring(wrote and write_error or written)
	end
	if not closed or close_result ~= true then
		return false, "payload close failed: " .. tostring(closed and close_error or close_result)
	end
	return true
end

return M
