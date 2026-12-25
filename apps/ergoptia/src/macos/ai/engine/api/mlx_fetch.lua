--- ai/engine/api/mlx_fetch.lua

--- ==============================================================================
--- MODULE: LLM API Fetch Strategies (Apple MLX)
--- DESCRIPTION:
--- The dispatch layer of the MLX controller: turns a single prediction request
--- into the right number of HTTP inferences and aggregates the results. It owns
--- the "how many requests, in what order, with what retry policy" strategy; the
--- request/response mechanics (post_and_parse / post_and_parse_streaming) live in
--- mlx_inference.lua and are injected here through M.init().
---
--- FEATURES & RATIONALE:
--- 1. batch / parallel / sequential strategies share one public signature so the
---    prediction engine can swap them without caring about the dispatch shape.
--- 2. State-free: every cross-cutting dependency (the post functions, the dedup
---    flag) is injected through M.init(), so this module owns no MLX state of its
---    own and re-declares no default — the single source of truth is the request
---    engine in mlx_inference.lua.
--- ==============================================================================

local M = {}

local Logger         = require("core.logger.engine.logger")
local ApiCommon      = require("ai.engine.api.common")
local Profiles       = require("ai.engine.settings.profiles")
local TokenBudget = require("ai.engine.request_plan.token_budget")
local TimerScheduler = require("core.events.timer_scheduler")
local ProgressiveReveal = require("ai.engine.prediction.progressive_reveal")
-- MLX log channel; every MLX line lands in ErgoptiPlus_mlx.log.
local LOG            = "llm.api_mlx"

-- Retry policy comes from _shared/ai/data/inference.json (see common.lua),
-- read from the canonical source so the fan-out retry budget is never hardcoded
-- or duplicated.
local _RETRY_MAX_MULT, _RETRY_TEMP_STEP, _RETRY_EXTRA_TOKENS = ApiCommon.get_retry_policy()
local RETRY_FAILED_PREDICTION_ENABLED        = (_RETRY_MAX_MULT or 0) > 1
local RETRY_FAILED_PREDICTION_MAX_MULTIPLIER = _RETRY_MAX_MULT

-- Request mechanics injected by api_mlx through M.init(); nil until then.
local _post_and_parse           = nil
local _post_and_parse_streaming = nil
local _dedup_enabled            = false

--- Guard: every public fetch entry point depends on the injected post functions.
--- Logs an ERROR and bails when called before M.init() so a wiring regression is
--- loud instead of a nil-call crash deep inside a callback.
--- @param func_name string The caller, for the log line.
--- @return boolean True when the injected mechanics are available.
local function require_ctx(func_name)
	if not _post_and_parse or not _post_and_parse_streaming then
		Logger.error(LOG, "'%s' called before ApiMlxFetch.init() — request mechanics not injected.", func_name)
		return false
	end
	return true
end

--- Injects the request-mechanics functions and config owned by api_mlx.
--- @param ctx table { post_and_parse, post_and_parse_streaming, dedup_enabled }.
function M.init(ctx)
	if type(ctx) ~= "table" then
		Logger.error(LOG, "ApiMlxFetch.init(): ctx must be a table — module non-functional.")
		return
	end
	_post_and_parse           = ctx.post_and_parse
	_post_and_parse_streaming = ctx.post_and_parse_streaming
	_dedup_enabled            = ctx.dedup_enabled and true or false
	Logger.debug(LOG, "ApiMlxFetch initialized (dedup=%s).", tostring(_dedup_enabled))
end





--- ===================================
--- ===================================
--- ======= 1/ Fetch Strategies =======
--- ===================================
--- ===================================

--- Dispatches a single API request asking for N clustered predictions.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature.
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming (controlled by ../init.lua).
--- @param on_partial function|nil Optional token-by-token streaming callback.
function M.fetch_batch(full_text, tail_text, model_name, temperature,
                       max_predict, num_predictions, profile,
                       on_success, on_fail, request_id_provider, streaming, on_partial)
	if not require_ctx("fetch_batch") then
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	local effective_temp = tonumber(temperature) or ApiCommon.DEFAULT_TEMPERATURE
	local system_prompt  = Profiles.resolve_system_prompt(profile, num_predictions)
	local tokens         = TokenBudget.for_call(tonumber(max_predict), num_predictions)
	local is_batch       = profile.batch
	local dedup_stats    = ApiCommon.new_dedup_stats()
	local post_fn        = streaming and _post_and_parse_streaming or _post_and_parse
	local initial_request_id = type(request_id_provider) == "function" and request_id_provider() or nil
	local function request_is_current()
		return type(request_id_provider) ~= "function"
			or initial_request_id == nil
			or request_id_provider() == initial_request_id
	end

	local t0 = TimerScheduler.now()
	post_fn(model_name, system_prompt, full_text, tail_text,
		effective_temp, tokens, num_predictions, is_batch,
		function(results)
			if not request_is_current() then return end
			local ms = math.floor((TimerScheduler.now() - t0) * 1000)
			ApiCommon.log_prediction_summary(Logger, LOG, "batch", num_predictions, dedup_stats, #results)
			-- With streaming OFF: reveal each prediction one by one (complete, no animation) so
			-- the user sees slot 1 fill, then slot 2, etc. rather than all appearing at once.
			-- Each doAfter(0) yields to the event loop so the tooltip renders between reveals.
			-- With streaming ON: on_partial_cb already showed each pred token by token;
			-- emit the final call directly to replace stream placeholders with diff colors.
			if not streaming and #results > 1 then
				ProgressiveReveal.deliver(results, on_success, ms, request_is_current)
			else
				if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, true) end
			end
		end,
		on_fail,
		dedup_stats,
		streaming and on_partial or nil)
end

--- Dispatches multiple parallel API requests incrementing the temperature to aggregate predictions.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature.
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming.
--- @param on_partial function|nil Optional token-by-token streaming callback.
function M.fetch_parallel(full_text, tail_text, model_name, temperature,
                          max_predict, num_predictions, profile,
                          on_success, on_fail, request_id_provider, streaming, on_partial,
                          candidate_temperature)
	-- MLX can produce unstable outputs under parallel fan-out with some models
	-- Force sequential dispatch for reliability while keeping the same public API
	return M.fetch_sequential(full_text, tail_text, model_name, temperature,
		max_predict, num_predictions, profile,
		on_success, on_fail, request_id_provider, streaming, on_partial, candidate_temperature)
end

--- Dispatches multiple sequential API requests to avoid parallel connection dropping.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature.
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming.
--- @param on_partial function|nil Optional token-by-token streaming callback.
function M.fetch_sequential(full_text, tail_text, model_name, temperature,
                             max_predict, num_predictions, profile,
                             on_success, on_fail, request_id_provider, streaming, on_partial,
                             candidate_temperature)
	if type(candidate_temperature) ~= "function" then
		error("fetch_sequential needs the candidate temperature ladder", 2)
	end
	if not require_ctx("fetch_sequential") then
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	local system_prompt = Profiles.resolve_system_prompt(profile, 1)
	local t0            = TimerScheduler.now()
	local results       = {}
	local requested_predictions = math.max(1, math.floor(tonumber(num_predictions) or 1))
	local max_attempts = requested_predictions
	if RETRY_FAILED_PREDICTION_ENABLED == true then
		max_attempts = math.max(requested_predictions, requested_predictions * math.max(1, math.floor(tonumber(RETRY_FAILED_PREDICTION_MAX_MULTIPLIER))))
	end
	local attempt_index = 1
	local dedup_stats   = ApiCommon.new_dedup_stats()
	local initial_request_id = type(request_id_provider) == "function" and request_id_provider() or nil

	local function request_is_current()
		if type(request_id_provider) == "function" then
			local current_request_id = request_id_provider()
			if initial_request_id ~= nil and current_request_id ~= initial_request_id then
				Logger.debug(LOG, "Request batch cancelled: ID changed from %s to %s at step %d/%d",
					tostring(initial_request_id), tostring(current_request_id), attempt_index, max_attempts)
				return false
			end
		end
		return true
	end

	local function do_next()
		if not request_is_current() then return end

		if #results >= requested_predictions or attempt_index > max_attempts then
			if #results == 0 then if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end return end
			ApiCommon.log_prediction_summary(Logger, LOG, "sequential", requested_predictions, dedup_stats, #results)
			local ms = math.floor((TimerScheduler.now() - t0) * 1000)
			if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, true) end
			return
		end

		local variant_index  = attempt_index
		attempt_index        = attempt_index + 1
		local variant_temp   = candidate_temperature(variant_index)
		local primary_tokens = tonumber(max_predict)
		-- Each variant streams its tokens via on_partial so the tooltip shows each
		-- prediction building in its own slot; ../prediction/engine.lua keeps the cursor
		-- at slot 1 (or wherever the user navigated) regardless of which slot streams
		local function request_variant(attempt, tokens, temp)
			if not request_is_current() then return end
			-- Only the first attempt streams: a retry is a new completion that does
			-- not extend the failed one's text and would overwrite the growing preview.
			local stream_attempt = streaming and attempt == 1
			local post_fn = stream_attempt and _post_and_parse_streaming or _post_and_parse
			-- Every streamed variant is an independent completion. A fresh identity
			-- per stream lets the handler restart its cumulative-prefix filter at
			-- this boundary while still rejecting a broken prefix inside one stream.
			local stream_identity = {}
			local variant_partial = (stream_attempt and type(on_partial) == "function")
				and function(partial_raw) return on_partial(partial_raw, stream_identity) end
				or nil
			post_fn(model_name, system_prompt, full_text, tail_text,
				temp, tokens, 1, false,
				function(preds)
					if not request_is_current() then return end
					if type(preds) == "table" and type(preds[1]) == "table" then
						if #results < requested_predictions then
							ApiCommon.insert_prediction(results, preds[1], dedup_stats, _dedup_enabled, Logger, LOG)
							local ms = math.floor((TimerScheduler.now() - t0) * 1000)
							if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, false) end
						end
					end
					do_next()
				end,
				function(failure)
					-- The handler shows a stream's rows until told otherwise: withdraw
					-- the failed one, or Tab types it while the retry runs (AIM-001).
					if variant_partial then
						ApiCommon.protected_call(on_partial, "on_partial", false, stream_identity)
					end
					-- A refused key is refused again: neither a retry nor another variant.
					if ApiCommon.is_authentication_failure(failure) then
						Logger.warn(LOG, "[%s] Variant %d/%d stopped: the credential was refused (no retry).",
							tostring(model_name), variant_index, max_attempts)
						attempt_index = max_attempts + 1
						do_next()
						return
					end
					-- The quick retry is an attempt of the budget, as on Windows and Linux:
					-- outside it one prediction at multiplier 2 sent four requests, not two.
					if attempt < 2 and attempt_index <= max_attempts then
						attempt_index = attempt_index + 1
						-- Same retry policy as api_ollama and api_remote: the step and the
						-- extra-token budget come from the shared inference manifest rather
						-- than from literals here, and the ceiling matches theirs. The old
						-- hardcoded 0.60 cap meant a profile configured above it could never
						-- raise temperature on a retry at all, so the retry re-sent an
						-- effectively identical request and failed the same way.
						-- No budget given stays no budget: the retry adds room only to one.
						local retry_tokens = tokens and tokens + _RETRY_EXTRA_TOKENS
						local retry_temp   = math.min(1.30, (tonumber(temp) or ApiCommon.DEFAULT_TEMPERATURE) + _RETRY_TEMP_STEP)
						Logger.debug(LOG, "[%s] Variant %d/%d quick chat retry: tokens=%s temp=%.2f",
							model_name, variant_index, max_attempts, tostring(retry_tokens), retry_temp)
						request_variant(attempt + 1, retry_tokens, retry_temp)
						return
					end
					do_next()
				end,
				ApiCommon.new_dedup_stats(),
				variant_partial)
		end

		request_variant(1, primary_tokens, variant_temp)
	end

	do_next()
end

return M
