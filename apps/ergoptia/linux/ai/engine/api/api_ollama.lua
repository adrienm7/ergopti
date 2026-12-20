--- ai/engine/api/api_ollama.lua

--- ==============================================================================
--- MODULE: Ollama API (Linux)
--- DESCRIPTION:
--- Wraps the Ollama HTTP API (/api/chat and /api/generate) for the Linux
--- prediction engine. Handles streaming NDJSON responses through the asynchronous
--- HttpClient adapter, with callback dispatch, cancellation, and timeout ownership.
---
--- FEATURES & RATIONALE:
--- 1. Async transport: the adapter owns a detached curl process and libuv pipes;
---    no network or process wait runs on the grabbed-keyboard call stack.
--- 2. SSE streaming: Ollama returns ndjson (one JSON object per line) or SSE.
---    The parser splits on newlines and extracts the "message.content" field.
--- 3. Cancel: cancel() kills the curl subprocess and suppresses callbacks.
--- 4. Timeout: curl's --max-time provides a hard timeout; the Lua side also
---    tracks cancellation state.
--- 5. Budget: a completed chat is judged against [budgets] llm_local_request_ms,
---    from its dispatch to its terminal marker, as Windows and macOS judge a
---    local request.
--- 6. Candidates at once: the candidates of one prediction (opts.candidate, one
---    group and one index each) are in flight together, each on its own HTTP
---    owner, so Ollama decodes them on its parallel slots over the shared cached
---    prompt prefix instead of three full latencies in a row
---    (_shared/ai/data/inference.json candidates). Any other request still
---    replaces what is in flight, and cancel() terminates every request, each
---    curl process included, so the server stops every sequence.
--- ==============================================================================

local M = {}

-- The cooperative constructor captures one engine owner, not a later compatible export.
local ResponseEngine = require("ai.engine.prediction.engine")
local ResponseCapture, ResponseCurrent = ResponseEngine.capture_runtime_response, ResponseEngine.runtime_response_current
assert(type(ResponseCapture) == "function" and type(ResponseCurrent) == "function",
	"original runtime response owner unavailable")

local Logger = require("core.logger.engine.shim")
local LOG = "ai.engine.api.api_ollama"

-- HTTP request hard timeout comes from the shared timings registry so every
-- driver's LLM call times out identically (no magic seconds literal here).
local Timings = require("core.timing.engine.timings")
local HttpClient = require("core.network.adapters.http_client")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")
local Json = require("core.text.engine.json")
local Monotonic = require("core.logger.engine.monotonic")
local PerfBudget = require("core.logger.engine.perf_budget")

-- The warmup's HTTP owner: a prediction's own request never waits for it.
local WARMUP_OWNER = "ollama_model_warmup"


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- The chat requests in flight, in admission order: one request, or the
-- candidates of one prediction sent at once. A member is current; a request
-- leaves the list at its terminal callback or its cancellation.
local _active = {}
-- Advanced at every admission and cancellation: a terminal callback whose
-- runtime check reentered a cancellation or a successor is not delivered.
local _request_epoch = 0
-- The HTTP owner of candidate N of a prediction sent at once. Each candidate
-- needs its own: the client replaces an owner's request in flight with the next.
local CANDIDATE_OWNER = "ollama_prediction_candidate_"


-- =========================================
-- =========================================
-- ======= 2/ JSON Encoding ================
-- =========================================
-- =========================================

-- The bridge carries the payload contract (endpoint, stream parsing) and
-- delegates JSON to the shared codec. It used to be optional, with a local
-- encoder as a fallback; that copy escaped nothing but quotes and newlines.
local bridge_mod = require("ai.engine.bridge")
local json_encode = bridge_mod.json_encode




-- =========================================
-- =========================================
-- ======= 2.1) Shared inference constants =
-- =========================================

--- Reads a shared JSON file from the cross-driver tree.
--- @param relative string Path under _shared/.
--- @return table|nil
local function read_shared_json(relative)
	local ok_paths, Paths = pcall(require, "core.fs.engine.paths")
	if not ok_paths or not Paths then return nil end
	local root = Paths.shared_root()
	if not root then return nil end
	local body, status = require("core.text.engine.toml_codec.writer").read_classified(root .. "/" .. relative)
	if status ~= "ok" then return nil end
	local ok_bridge, Bridge = pcall(require, "ai.engine.bridge")
	if not ok_bridge or not Bridge or not Bridge.json_decode then return nil end
	local ok, parsed = pcall(Bridge.json_decode, body)
	if not ok or type(parsed) ~= "table" then return nil end
	return parsed
end

-- How long Ollama keeps the model resident after a request. Without it Ollama
-- applies its own default of five minutes, so a user who pauses for longer pays
-- the full model load on their next keystroke — several seconds on a prediction
-- path budgeted in hundreds of milliseconds. The other two drivers have always
-- sent it; this one did not, and the difference was invisible except as "the
-- Linux predictions are sometimes very slow".
local OLLAMA_KEEP_ALIVE = (function()
	local defaults = read_shared_json("ai/data/defaults.json")
	local value = defaults and defaults.llm_ollama_keep_alive
	if type(value) == "string" and value ~= "" then return value end
	Logger.warn(LOG, "defaults.json llm_ollama_keep_alive unreadable — Ollama will apply its own default.")
	return nil
end)()

-- Where a completion must stop. Shared with every other backend through
-- inference.json, which exists precisely so the per-file literals cannot drift.
-- Sending none of them lets the model run past the answer into the next turn of
-- the prompt template, and the user sees the scaffolding of their own prompt
-- offered back as a prediction.
local STOP_SEQUENCES = (function()
	local inference = read_shared_json("ai/data/inference.json")
	local sequences = inference and inference.stop_sequences
	if type(sequences) ~= "table" then
		Logger.warn(LOG, "inference.json stop_sequences unreadable — completions will not be cut short.")
		return {}
	end
	return sequences
end)()

--- The stop list for one request mode.
--- @param line_mode boolean|nil True for single-line completion.
--- @return table|nil
local function stop_for(line_mode)
	local key = line_mode and "line" or "batch"
	local list = STOP_SEQUENCES[key]
	if type(list) == "table" and #list > 0 then return list end
	return nil
end

--- The think field of an Ollama chat body: false, or the effort level of a
--- family that ignores false (thinking_off.json through api_remote, required
--- lazily: api_remote reaches the prediction engine this module loads).
--- @param model string The Ollama model tag.
--- @return boolean|string think
local function ollama_think(model)
	return require("ai.engine.api.api_remote").ollama_think(model)
end


--- Checks the original managed owner after potentially reentrant native readers.
--- @param request table Retained private response owner.
--- @return boolean current
local function runtime_current(request)
	if package.loaded["ai.engine.prediction.engine"] ~= request.runtime_engine
		or request.runtime_engine.capture_runtime_response ~= request.runtime_capture
		or request.runtime_engine.runtime_response_current ~= request.runtime_current then return false end
	local admitted = request.runtime_current(request.runtime_receipt, request.origin) == true
	return admitted and package.loaded["ai.engine.prediction.engine"] == request.runtime_engine
		and request.runtime_engine.capture_runtime_response == request.runtime_capture
		and request.runtime_engine.runtime_response_current == request.runtime_current
end

--- Whether a request is still in flight.
--- @param request table
--- @return boolean
local function is_member(request)
	for _, active in ipairs(_active) do
		if active == request then return true end
	end
	return false
end

--- Removes a request from the in-flight list.
--- @param request table
local function retire(request)
	for index = #_active, 1, -1 do
		if _active[index] == request then table.remove(_active, index) end
	end
end

--- Finishes every external observer with the original lexical request checks.
--- @param request table Original chat operation.
--- @return boolean current
local function request_current(request)
	if request.terminal or not is_member(request) then return false end
	local admitted = runtime_current(request)
	return admitted and not request.terminal and is_member(request)
end

--- Delivers one terminal callback for a request.
--- @param request table
--- @param err string|nil
local function finish_request(request, err)
	if request.terminal then return end
	request.terminal = true
	retire(request)
	local terminal_epoch = _request_epoch
	local admitted = runtime_current(request)
	if admitted and terminal_epoch == _request_epoch and type(request.on_done) == "function" then
		local ok, callback_err = pcall(request.on_done, request.full_text, err, request.usage)
		if not ok then Logger.error(LOG, "chat(): terminal callback raised — %s", tostring(callback_err)) end
	end
end

--- Validates one inference record before exposing its content to the caller.
--- HTTP EOF alone does not prove Ollama completed generation. Only the exact
--- terminal marker closes this stream; whitespace may follow, another record may not.
--- @param request table Retained original response owner.
--- @param line string Complete NDJSON record or trailing EOF fragment.
local function consume_line(request, line)
	local content, parse_error, record = bridge_mod.parse_stream_line(line)
	if parse_error then request.stream_error = parse_error; return end
	if not record then return end
	if request.done_seen then request.stream_error = "Ollama returned a record after its terminal marker"; return end
	if type(record.done) ~= "boolean" then request.stream_error = "Invalid Ollama terminal marker"; return end
	request.done_seen = record.done
	if record.done == true then
		-- The counts the server reports for this request, for the metrics
		local prompt, completion = tonumber(record.prompt_eval_count), tonumber(record.eval_count)
		if prompt and completion then request.usage = { prompt_tokens = prompt, completion_tokens = completion } end
	end
	if content and request_current(request) then
		request.full_text = request.full_text .. content
		if type(request.on_chunk) == "function" then pcall(request.on_chunk, content) end
	end
end

--- Parses every complete NDJSON line in one arbitrarily split transport chunk.
--- @param request table
--- @param chunk string
--- @param flush boolean Whether this is the final transport callback.
local function consume_chunk(request, chunk, flush)
	if request.stream_error then return end
	request.pending = request.pending .. (chunk or "")
	while true do
		local newline = request.pending:find("\n", 1, true)
		if not newline then break end
		local line = request.pending:sub(1, newline - 1):gsub("\r$", "")
		request.pending = request.pending:sub(newline + 1)
		consume_line(request, line)
		if request.stream_error then request.pending = ""; return end
	end
	if flush and request.pending ~= "" then
		local line = request.pending:gsub("\r$", "")
		request.pending = ""
		consume_line(request, line)
	end
end

--- The group a request belongs to: its prediction's token, or nil for a
--- request that is no candidate.
--- @param candidate table|nil
--- @return any
local function candidate_group(candidate)
	return candidate and candidate.group or nil
end

-- =========================================
-- =========================================
-- ======= 3/ Request ======================
-- =========================================
-- =========================================

--- Sends a chat completion request to the Ollama /api/chat endpoint.
--- @param base_url string   Ollama base URL (e.g. "http://127.0.0.1:11435").
--- @param model    string   Model name.
--- @param messages table    Array of { role, content } message objects.
--- @param opts     table|nil  { stream?, temperature?, max_tokens?, verify_local_model?,
---   candidate? = { group, index } }: a candidate joins the requests in flight of
---   the same group (one prediction's candidates sent at once) instead of
---   replacing them; index is its 1-based slot.
--- @param on_chunk function  Called with (delta_text) for each streaming chunk.
--- @param on_done  function  Called with (full_text, error) on completion.
function M.chat(base_url, model, messages, opts, on_chunk, on_done)
	local runtime_engine = ResponseEngine
	local runtime_capture, response_current = ResponseCapture, ResponseCurrent
	if type(runtime_capture) ~= "function" or type(response_current) ~= "function" then return false end
	local fresh_receipt = runtime_capture()
	local options = type(opts) == "table" and opts or {}
	local runtime_receipt = rawget(options, "runtime_response")
	if runtime_receipt == nil then runtime_receipt = fresh_receipt end
	local response = { runtime_engine = runtime_engine, runtime_capture = runtime_capture,
		runtime_current = response_current, runtime_receipt = runtime_receipt, origin = base_url }
	if not runtime_current(response) then return false end
	local candidate = rawget(options, "candidate")
	if candidate ~= nil and (type(candidate) ~= "table" or candidate.group == nil
		or type(candidate.index) ~= "number" or candidate.index < 1 or candidate.index % 1 ~= 0) then
		error("chat(): a candidate needs a group and a whole index from 1", 2)
	end
	-- A candidate joins the other candidates of its prediction; anything else
	-- replaces what is in flight, as one request at a time always did.
	local joins = candidate ~= nil and #_active > 0
	for _, active in ipairs(_active) do
		if active.group ~= candidate_group(candidate) then joins = false end
		if joins and active.index == candidate.index then
			Logger.error(LOG, "chat(): candidate %d is already in flight.", candidate.index)
			return false
		end
	end
	if #_active > 0 and not joins then
		if M.cancel() ~= true then return false end
		-- A cancelled request's terminal callback may reenter and admit a
		-- successor; that successor owns the transport and this call yields.
		if #_active > 0 then return false end
	end
	_request_epoch = _request_epoch + 1

	local stream = options.stream ~= false  -- default: streaming on

	-- Build the JSON payload.
	local payload = {
		model = model,
		messages = messages,
		stream = stream,
		keep_alive = OLLAMA_KEEP_ALIVE,
		-- Windows and macOS disable thinking in the request; stripping the trace
		-- afterwards would still pay its tokens and latency.
		think = ollama_think(model),
		options = { thinking_budget = 0 },
	}
	if type(options.temperature) == "number" then
		payload.options.temperature = options.temperature
	end
	if type(options.max_tokens) == "number" then
		payload.options.num_predict = options.max_tokens
	end
	local stop = stop_for(options.line_mode)
	if stop then
		payload.options.stop = stop
	end

	local json_body = json_encode(payload)
	local url = bridge_mod.ollama_endpoint(base_url, "chat")
	if not runtime_current(response) then return false end
	if not url then
		Logger.error(LOG, "chat(): invalid Ollama origin — cannot build the chat endpoint.")
		if on_done then pcall(on_done, "", "invalid Ollama origin") end
		return
	end

	local request = {
		runtime_engine = runtime_engine, runtime_capture = runtime_capture, runtime_current = response_current,
		runtime_receipt = runtime_receipt, origin = base_url,
		group = candidate_group(candidate), index = candidate and candidate.index or nil,
		-- nil is the client's default owner, the one request of every other call.
		owner = candidate and (CANDIDATE_OWNER .. candidate.index) or nil,
		on_chunk = on_chunk,
		on_done = on_done,
		pending = "",
		full_text = "",
		done_seen = false,
		terminal = false,
	}
	_active[#_active + 1] = request

	Logger.debug(LOG, "chat() → %s (model=%s stream=%s%s)", url, model, tostring(stream),
		candidate and (" candidate=" .. candidate.index) or "")
	local function dispatch()
		if not request_current(request) then return false end
		request.started_ms = Monotonic.now_ms()
		return HttpClient.postStream(url, { ["Content-Type"] = "application/json" }, json_body, {
			timeout_ms = Timings.ms("llm", "ollama_request_timeout_ms"),
			owner = request.owner,
			authorized = function() return request_current(request) end,
		}, function(chunk)
			if not request_current(request) then return end
			consume_chunk(request, chunk, false)
		end, function(result)
			if not request_current(request) then return end
			consume_chunk(request, "", true)
			if not request_current(request) then return end
			if type(result) ~= "table" or result.ok ~= true then
				finish_request(request, LocalModelPolicy.response_failure(result, base_url)
					or (type(result) == "table" and result.error or "HTTP transport failed"))
			elseif request.stream_error then
				finish_request(request, request.stream_error)
			elseif not request.done_seen then
				finish_request(request, "Ollama stream ended before its terminal marker")
			elseif request.full_text == "" then
				finish_request(request, "no response from Ollama")
			else
				local elapsed_ms = Monotonic.now_ms() - request.started_ms
				Logger.debug(LOG, "Ollama completion received (%d chars in %d ms).", #request.full_text, elapsed_ms)
				PerfBudget.judge(Logger, LOG, "llm.local", elapsed_ms,
					function() return Timings.ms("budgets", "llm_local_request_ms") end)
				if not request_current(request) then return end
				finish_request(request, nil)
			end
		end)
	end
	if options.verify_local_model == true then
		return require("ai.engine.ollama.local_model_probe").verify(base_url, model, nil, function(installed, reason)
			if not request_current(request) then return end
			if installed == nil then finish_request(request, reason) return end
			if installed == false then finish_request(request, LocalModelPolicy.failure(model, base_url)) return end
			dispatch()
		end, runtime_receipt)
	end
	return dispatch()
end

--- Asks Ollama to load a model and keep it for the keep-alive window without
--- generating anything: a chat request with no message only loads the weights.
--- Its own HTTP owner, so it never cancels or waits for a prediction.
--- @param base_url string Ollama origin.
--- @param model string Ollama-native tag.
--- @param runtime_receipt table|nil The engine's runtime receipt the target was read with.
--- @param on_done function Receives (loaded, failure): a string, or the missing-model or
---   load failure of the shared policy.
--- @return table operation Owned transport; `started` is false when refused before sending.
function M.warmup(base_url, model, runtime_receipt, on_done)
	local response = { runtime_engine = ResponseEngine, runtime_capture = ResponseCapture,
		runtime_current = ResponseCurrent, runtime_receipt = runtime_receipt, origin = base_url }
	local url = bridge_mod.ollama_endpoint(base_url, "chat")
	if type(on_done) ~= "function" or type(model) ~= "string" or model == "" or not url
		or not runtime_current(response) then
		return { started = false }
	end
	local body = json_encode({ model = model, messages = Json.array({}), stream = false,
		think = ollama_think(model), keep_alive = OLLAMA_KEEP_ALIVE })
	Logger.debug(LOG, "warmup() → %s (model=%s)", url, model)
	return HttpClient.post_stream_owned(url, { ["Content-Type"] = "application/json" }, body, {
		owner = WARMUP_OWNER, timeout_ms = Timings.ms("llm", "warmup_post_timeout_ms"),
		authorized = function() return runtime_current(response) end,
	}, function() end, function(result)
		if not runtime_current(response) then return end
		if type(result) == "table" and result.ok == true then on_done(true); return end
		if type(result) == "table"
			and LocalModelPolicy.load_failed(result.status, result.error_body or result.body) then
			on_done(false, LocalModelPolicy.load_failure(model, base_url))
			return
		end
		on_done(false, LocalModelPolicy.response_failure(result, base_url)
			or (type(result) == "table" and type(result.error) == "string" and result.error) or "HTTP transport failed")
	end)
end

--- Cancels every request in flight, each candidate's curl process included, and
--- publishes one terminal cancellation per request. A candidate left running
--- would keep a server slot decoding a sequence nobody reads.
--- @return boolean Whether every transport termination committed.
function M.cancel()
	if #_active == 0 then return true end
	-- A terminal callback may admit a successor: only the requests in flight
	-- now are cancelled, never one admitted meanwhile.
	local snapshot = {}
	for index, request in ipairs(_active) do snapshot[index] = request end
	local committed = true
	for _, request in ipairs(snapshot) do
		if not request.terminal then
			local cancelled = HttpClient.cancel(request.owner)
			if cancelled ~= true then
				-- Refused: the request stays in flight and owned, and the caller retries.
				committed = false
				Logger.error(LOG, "Request cancellation refused (%s).", request.owner or "default owner")
			elseif not request.terminal then
				-- Native cancellation may settle the request synchronously; if not,
				-- its cancellation is its terminal.
				_request_epoch = _request_epoch + 1
				finish_request(request, "cancelled")
			end
		end
	end
	Logger.debug(LOG, "Request cancellation %s (%d request(s)).", committed and "committed" or "incomplete", #snapshot)
	return committed
end

--- Returns true if a request is currently in flight.
--- @return boolean
function M.is_active()
	return #_active > 0
end

return M
