--- ai/engine/local_servers/model_download.lua

--- ==============================================================================
--- MODULE: Ollama Model Download
--- DESCRIPTION:
--- Owns one asynchronous Ollama /api/pull request, parses its NDJSON progress,
--- and publishes progress into the shared download window without blocking the
--- grabbed-keyboard event loop.
--- ==============================================================================

local M = {}

local HttpBridge = require("ai.engine.bridge")
local HttpClient = require("core.network.adapters.http_client")
local Json = require("core.text.engine.json")
local NumberPolicy = require("core.text.engine.number_policy")
local Logger = require("core.logger.engine.shim")
local DownloadWindow = require("updater.ui.download_window.bridge")
local WindowSessionId, RetireWindow, CompleteWindow = DownloadWindow.session_id, DownloadWindow.retire, DownloadWindow.complete

local LOG = "ai.engine.local_servers.model_download"
local OWNER = "ollama_model_pull"
-- Ollama emits short status/byte counters, not model data, on this NDJSON stream.
local MAX_PROGRESS_FRAME_BYTES = 1024 * 1024

local _active = nil
-- The one observer of pull percentages (the model selector page) and the
-- last whole percentage told, by "<attempt>|<percent>".
local _progress_listener = nil
local _told = nil
-- Retain the exact creator/transport after logical progress has completed.
local _retained = nil
local _retry_request = nil
local _attempt_serial = 0

local function translated(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	return ok and type(i18n.get) == "function" and i18n.get(key) or key
end

local valid_tag = HttpBridge.valid_ollama_tag

-- The decoded shared pull error classes, read once.
local _pull_errors = nil

--- Reads the closed classes of a failed Ollama pull, shared with the Windows and
--- macOS drivers.
--- @return table|nil errors { classes = { { marker, class }, ... }, digest_mismatch_retries }
--- @return string|nil reason
local function pull_errors()
	if _pull_errors then return _pull_errors end
	local path = require("core.fs.engine.paths").shared("ai/data/ollama_pull_errors.json")
	if not path then return nil, "ollama_pull_errors_unreadable" end
	local data, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status ~= "ok" or type(data) ~= "string" then return nil, "ollama_pull_errors_unreadable" end
	local ok, decoded = pcall(Json.decode, data)
	if not ok or type(decoded) ~= "table" or type(decoded.classes) ~= "table" or #decoded.classes == 0
		or type(decoded.digest_mismatch_retries) ~= "number" or decoded.digest_mismatch_retries < 0
		or decoded.digest_mismatch_retries % 1 ~= 0 then
		return nil, "ollama_pull_errors_invalid"
	end
	for _, row in ipairs(decoded.classes) do
		if type(row) ~= "table" or type(row[1]) ~= "string" or row[1] == "" or type(row[2]) ~= "string"
			or row[2] == "" or row[1] ~= row[1]:lower() then
			return nil, "ollama_pull_errors_invalid"
		end
	end
	_pull_errors = decoded
	return decoded
end

--- Names the class of one Ollama pull error message, first match wins.
--- @param message string The error field of an /api/pull frame.
--- @return string|nil class nil for no message; "other" for an unknown one.
function M.error_class(message)
	if type(message) ~= "string" or message == "" then return nil end
	local errors, reason = pull_errors()
	if not errors then error("Ollama pull error classes unavailable: " .. tostring(reason), 2) end
	local lowered = message:lower()
	for _, row in ipairs(errors.classes) do
		if lowered:find(row[1], 1, true) then return row[2] end
	end
	return "other"
end

-- An answer the registry itself gave: the route reached it.
local REGISTRY_ANSWERS = { "file does not exist" }

--- The failure the window shows. A pull the managed daemon fetched direct,
--- because its PAC route was unusable, names both causes as macOS does.
--- @param request table
--- @return string message
local function failure_message(request)
	local remote = request.remote_error
	local stage = require("ai.engine.ollama.install_state").direct_fallback(request.base_url)
	if stage == nil or type(remote) ~= "string" then return translated("menu.llm.download_failed") end
	for _, answer in ipairs(REGISTRY_ANSWERS) do
		if remote:find(answer, 1, true) then return translated("menu.llm.download_failed") end
	end
	Logger.error(LOG, "The automatic network configuration was unusable (%s) and the direct connection failed: %s.",
		stage, remote)
	return translated("network.failure.pac_unreachable_direct_failed")
end

--- Tells the percentage observer a new whole percentage of one pull, or nil
--- once the pull ended.
--- @param request table
--- @param percent number|nil
local function tell(request, percent)
	if type(_progress_listener) ~= "function" then return end
	local whole = percent ~= nil and math.floor(percent) or nil
	local signature = tostring(request.attempt) .. "|" .. tostring(whole)
	if signature == _told then return end
	_told = signature
	local ok, err = pcall(_progress_listener, request.tag, whole)
	if not ok then Logger.error(LOG, "Model-download percentage observer raised: %s", tostring(err)) end
end

--- Observes actual physical retirement, never a legacy cancellation signal.
--- @param request table
--- @return boolean
local function settled(request)
	if request.creating or request.acquiring or request.unknown then return false end
	if not request.operation then return true end
	local ok, value = pcall(request.settled, request.operation)
	return ok and value == true
end

--- Ends every source callback with exact private request/attempt guards.
--- @param request table
--- @param attempt integer|nil
--- @return boolean
local function current(request, attempt)
	local allowed = true
	if request.admission ~= nil then
		if type(request.admission) ~= "function" then return false end
		local ok, value = pcall(request.admission)
		allowed = ok and value == true
	end
	return allowed and _retained == request and not request.cancelled
		and (attempt == nil or request.attempt == attempt)
end

local function finish(request, attempt, succeeded, message, failure_receipt)
	if not current(request, attempt) then
		if _active == request and _retained == request and request.attempt == attempt and not request.terminal then
			request.cancelled, request.shutting_down = true, true
			M.cancel(request)
		end
		return
	end
	if _active ~= request or request.terminal then return end
	request.terminal = true
	_active = nil
	_retry_request = not succeeded and request or nil
	tell(request, nil)
	DownloadWindow.complete(request.session_id, succeeded, message, failure_receipt)
	if current(request, attempt) and type(request.on_done) == "function" then
		local ok, err = pcall(request.on_done, succeeded, request.tag)
		if not ok then Logger.error(LOG, "Model-download completion callback raised: %s", tostring(err)) end
	end
end

local function consume_line(request, line)
	if line == "" then return end
	local ok, message = pcall(Json.decode, line)
	if not ok or type(message) ~= "table" then
		Logger.warn(LOG, "Ignored malformed Ollama pull progress frame.")
		return
	end
	if type(message.error) == "string" and message.error ~= "" then
		request.remote_error = message.error
		return
	end
	if message.status == "success" then request.saw_success = true end
	local completed = tonumber(message.completed)
	local total = tonumber(message.total)
	local percentage, transfer = nil, nil
	if NumberPolicy.is_finite(completed) and NumberPolicy.is_finite(total)
		and completed >= 0 and total > 0 then
		-- Each frame counts one layer: the weights, then the small template,
		-- licence and parameter layers (the manifest's order), each from zero.
		-- Its own fraction sent the bar back to 0 % after the weights; the pull's
		-- is the sum over its layers, and a layer whose size only now joins the
		-- sum does not take back what was shown.
		request.layers[type(message.digest) == "string" and message.digest or ""] =
			{ completed = math.min(completed, total), total = total }
		local done, size = 0, 0
		for _, layer in pairs(request.layers) do
			done, size = done + layer.completed, size + layer.total
		end
		if NumberPolicy.is_finite(size) then
			percentage = math.max(done / size * 100, request.shown_percentage)
			request.shown_percentage = percentage
			-- The page words the bytes (size, speed, time left), not only the bar.
			transfer = { done = math.floor(done), total = math.floor(size) }
		end
	end
	if not current(request, request.attempt) or _active ~= request then return end
	if percentage then tell(request, percentage) end
	DownloadWindow.update(request.session_id, percentage,
		translated("ollama.downloading"), type(message.status) == "string" and message.status or nil, transfer)
end

local function consume_chunk(request, chunk, flush)
	chunk = type(chunk) == "string" and chunk or ""
	local offset = 1
	while offset <= #chunk do
		if request.cancelled or _active ~= request then return end
		local newline = chunk:find("\n", offset, true)
		local last = newline and newline - 1 or #chunk
		local length = last - offset + 1
		if not request.discarding then
			local size = #request.pending + length
			local last_byte = length > 0 and chunk:sub(last, last) or request.pending:sub(-1)
			if size > MAX_PROGRESS_FRAME_BYTES and not (size == MAX_PROGRESS_FRAME_BYTES + 1 and last_byte == "\r") then
				request.pending = ""
				request.discarding, request.lost_frame = true, true
				if not request.oversize_logged then
					request.oversize_logged = true
					Logger.warn(LOG, "Ignored oversized Ollama pull progress frame.")
				end
			else
				request.pending = request.pending .. chunk:sub(offset, last)
			end
		end
		if not newline then break end
		if not request.discarding then
			local line = request.pending:gsub("\r$", "")
			request.pending = ""
			consume_line(request, line)
		end
		request.discarding = false
		offset = newline + 1
	end
	if flush then
		if #request.pending > MAX_PROGRESS_FRAME_BYTES then
			request.lost_frame = true
			if not request.oversize_logged then
				request.oversize_logged = true
				Logger.warn(LOG, "Ignored oversized Ollama pull progress frame.")
			end
		elseif not request.discarding and request.pending ~= "" then consume_line(request, request.pending) end
		request.pending, request.discarding = "", false
	end
end

local dispatch

--- Pulls a digest-mismatched model once more in the same window: Ollama has
--- already removed the layer whose sha256 did not match.
--- @param request table
local function redispatch(request)
	request.pending, request.discarding, request.lost_frame = "", false, false
	request.remote_error = nil
	request.saw_success = false
	-- The transport retires after its terminal callback; the settlement
	-- observer dispatches once it has.
	if settled(request) then return dispatch(request) end
	request.redispatch = true
	return false
end

function dispatch(request)
	if not settled(request) or request.cancelled or _retained ~= request then return false end
	request.acquiring = true
	request.operation, request.retire, request.settled = nil, nil, nil
	_attempt_serial = _attempt_serial + 1
	local attempt = _attempt_serial
	request.attempt = attempt
	request.layers, request.shown_percentage = {}, 0
	_active, _retained = request, request
	-- The daemon started without its proxy after a refused sign-in: it serves the
	-- models on disk, and a pull is refused here with the relay's own message.
	local InstallState = require("ai.engine.ollama.install_state")
	local refusal_key = InstallState.pull_refusal_key(request.base_url)
	if refusal_key then
		Logger.error(LOG, "Ollama model pull refused: the proxy sign-in relay refused (%s).",
			tostring(InstallState.relay_refusal(request.base_url)))
		request.acquiring = false
		finish(request, attempt, false, translated(refusal_key))
		return false
	end
	local url = HttpBridge.ollama_endpoint(request.base_url, "pull")
	local ok_body, body = pcall(Json.encode, { name = request.tag, stream = true })
	if not url or not ok_body or type(body) ~= "string" then
		request.acquiring = false
		finish(request, attempt, false, translated("menu.llm.download_failed"))
		return false
	end
	if not current(request, attempt) or _active ~= request or request.terminal then
		request.acquiring = false
		request.cancelled, request.shutting_down = true, true
		M.cancel(request)
		return false
	end
	local called, operation = pcall(HttpClient.post_stream_owned,
		url, { ["Content-Type"] = "application/json" }, body, {
			owner = OWNER, timeout_ms = require("core.timing.engine.timings").ms("llm", "ollama_model_pull_timeout_ms"),
			authorized = function()
				return current(request, attempt) and _active == request and not request.terminal
			end,
		}, function(chunk)
			if not current(request, attempt) or _active ~= request or request.terminal then return end
			consume_chunk(request, chunk, false)
		end, function(result)
			if not current(request, attempt) or _active ~= request or request.terminal then return end
			consume_chunk(request, "", true)
			local succeeded = type(result) == "table" and result.ok == true
				and request.saw_success == true and request.remote_error == nil and not request.lost_frame
			local digest_mismatch = not succeeded and M.error_class(request.remote_error) == "digest_mismatch"
			if digest_mismatch and request.digest_retries < pull_errors().digest_mismatch_retries then
				request.digest_retries = request.digest_retries + 1
				Logger.warn(LOG, "The Ollama pull of '%s' failed its digest check; Ollama removed the layer, so it is pulled once more.",
					request.tag)
				redispatch(request)
				return
			end
			local message = translated("download_window.done_success")
			local pull_class = not succeeded and M.error_class(request.remote_error) or nil
			local install_key, install_level = nil, nil
			if pull_class then
				local key, _, level = require("ai.engine.ollama.install_error_messages").for_pull(pull_class)
				install_key, install_level = key, level
			end
			if digest_mismatch then
				Logger.error(LOG, "The Ollama pull of '%s' failed its digest check again.", request.tag)
				message = string.format(translated("ollama.digest_mismatch"), request.tag)
			elseif install_key then
				-- A full disk names its cause, as the runtime install does (OLL-14); a
				-- missing network names it at INFO, being no fault (maintainer report
				-- 2026-12-18): the window the user opened shows it.
				local log_failure = install_level == "info" and Logger.info or Logger.error
				log_failure(LOG, "The Ollama pull of '%s' failed as %s: %s.", request.tag, pull_class, request.remote_error)
				message = string.format(translated(install_key), request.tag)
			elseif not succeeded then
				message = failure_message(request)
			end
			finish(request, attempt, succeeded, message,
				type(result) == "table" and result.ok ~= true and result.failure_receipt or nil)
		end)
	request.acquiring = false
	if not called or type(operation) ~= "table" or type(operation.cancel) ~= "function"
		or type(operation.is_settled) ~= "function" or type(operation.on_settled) ~= "function"
		or type(operation.started) ~= "boolean" then
		request.cancelled, request.unknown = true, true
		return false
	end
	request.operation, request.retire, request.settled = operation, operation.cancel, operation.is_settled
	local notify = operation.on_settled
	notify(operation, function()
		if _retained ~= request or request.attempt ~= attempt or request.cancelling then return end
		local allowed = current(request, attempt)
		if _retained ~= request or request.attempt ~= attempt then return end
		if not allowed or request.cancelled then
			request.cancelled, request.shutting_down = true, true
			M.cancel(request)
		elseif request.redispatch then
			request.redispatch = false
			dispatch(request)
		end
	end)
	if request.cancelled then M.cancel(request); return false end
	if operation.started ~= true then
		if current(request, attempt) then
			finish(request, attempt, false, translated("menu.llm.download_failed"))
		end
		return false
	end
	Logger.info(LOG, "Ollama model pull started for '%s'.", request.tag)
	return true
end

--- Sets the one observer of pull percentages: it receives (tag, percent)
--- at each new whole percentage of a pull, then (tag, nil) once it ended.
--- nil removes it.
--- @param listener function|nil
function M.set_progress_listener(listener)
	if listener ~= nil and type(listener) ~= "function" then
		error("model_download.set_progress_listener requires a function or nil", 2)
	end
	_progress_listener = listener
end

--- Starts one model pull and its progress window.
--- @param base_url string
--- @param tag string Ollama-native model identity.
--- @param label string Human-readable catalogue name.
--- @param on_done function|nil
--- @param admission function|nil Current consent, rechecked after native UI creation and on every retry.
--- @param on_retired function|nil Exact cleanup notification after retained transport and UI retirement.
--- @return boolean handled Existing menu focus remains a handled action.
--- @return boolean|nil acquired True only for a newly dispatched owned pull.
function M.start(base_url, tag, label, on_done, admission, on_retired)
	if _active then
		if _active.creating or _active.acquiring or _active.cancelled then return false end
		if _active.tag == tag then return DownloadWindow.focus(_active.session_id), false end
		return false
	end
	if _retained and not settled(_retained) then return false end
	local errors, errors_reason = pull_errors()
	if not errors then
		Logger.error(LOG, "Ollama model pull refused: its error classes are unavailable (%s).", errors_reason)
		return false
	end
	if type(base_url) ~= "string" or base_url == "" or not valid_tag(tag)
			or type(label) ~= "string" or label == ""
			or (on_retired ~= nil and type(on_retired) ~= "function") then
		return false
	end
	local request = {
		base_url = base_url,
		tag = tag,
		label = label,
		on_done = on_done, on_retired = on_retired,
		admission = admission,
		pending = "",
		remote_error = nil,
		saw_success = false,
		digest_retries = 0,
		terminal = false, creating = true,
	}
	_active, _retained, _retry_request = request, request, nil
	local shown, session = pcall(DownloadWindow.show, {
		kind = "ollama_model",
		label = label,
		on_cancel = function() return M.cancel(request) end,
		on_retry = function() return M.retry(request) end,
		is_current = function()
			local session_id = DownloadWindow.session_id()
			return current(request) and (_active == request or _retry_request == request)
				and request.session_id == session_id
		end,
		classify_failure = function() return not request.cancelled and current(request) end,
		can_retry = function()
			if _active or _retry_request ~= request or request.cancelled
				or request.session_id ~= DownloadWindow.session_id() then return false end
			return current(request) and _active == nil and _retry_request == request
		end,
	})
	request.creating = false
	if not shown then request.cancelled, request.unknown = true, true; return false end
	request.session_id = session
	if request.cancelled then M.shutdown(); return false end
	if not session then
		if _active == request then _active = nil end
		if _retained == request then _retained = nil end
		return false
	end
	local dispatched = dispatch(request)
	return dispatched, dispatched == true
end

--- Cancels the exact owned curl process group.
--- @return boolean
function M.cancel(expected)
	local request = _active or _retained or _retry_request
	if expected ~= nil and request ~= expected then return false end
	if not request then return true end
	request.cancelled = true
	if request.creating or request.acquiring or request.unknown or request.ui_completing or request.cancelling then return false end
	if request.operation then
		-- A synchronous settlement belongs to this executing cancel claim; the
		-- caller still owns immediate cancellation presentation until it returns.
		request.cancelling = true
		local called = pcall(request.retire, request.operation)
		request.cancelling = false
		if not called or not settled(request) then return false end
	end
	if request.shutting_down and request.session_id and not request.ui_retired then
		local observed, session_id = pcall(WindowSessionId)
		if not observed or (session_id ~= nil and (type(session_id) ~= "number"
			or session_id <= 0 or session_id % 1 ~= 0)) then return false end
		if _retained ~= request and _active ~= request and _retry_request ~= request then return false end
		if session_id == request.session_id and not request.terminal and not request.ui_cancelled then
			-- Cancellation presentation is cleanup of this known namespace, never
			-- a stale server result, retry receipt or model-selection callback.
			request.ui_completing = true
			local named, message = pcall(translated, "ollama.download_cancelled")
			local same, live = pcall(WindowSessionId)
			if not named or not same or (_retained ~= request and _active ~= request and _retry_request ~= request)
				or live ~= request.session_id then request.ui_completing = false; return false end
			local called, completed = pcall(CompleteWindow, request.session_id, false, message)
			local read, now = pcall(WindowSessionId)
			request.ui_completing = false
			if not read or (now ~= nil and (type(now) ~= "number" or now <= 0 or now % 1 ~= 0))
				or (_retained ~= request and _active ~= request and _retry_request ~= request) then return false end
			if now == request.session_id and (not called or completed ~= true) then return false end
			request.ui_cancelled = true
			session_id = now
		end
		if session_id == request.session_id then
			request.ui_completing = true
			local ok, retired = pcall(RetireWindow, request.session_id)
			local read, now = pcall(WindowSessionId)
			request.ui_completing = false
			if not read or (now ~= nil and (type(now) ~= "number" or now <= 0 or now % 1 ~= 0))
				or (_retained ~= request and _active ~= request and _retry_request ~= request) then return false end
			if now == request.session_id and (not ok or retired ~= true) then return false end
		end
		-- A successfully observed absent/new serial proves this old namespace gone.
		-- Never send retirement to a different session or treat read failure as absence.
		request.ui_retired = true
	end
	if not settled(request) then return false end
	request.terminal = true
	if _active == request then _active = nil end
	if _retry_request == request then _retry_request = nil end
	if _retained == request then _retained = nil end
	Logger.info(LOG, "Ollama model pull canceled for '%s'.", request.tag)
	if type(request.on_retired) == "function" and not request.retirement_notified then
		request.retirement_notified = true
		local called, err = pcall(request.on_retired)
		if not called then Logger.error(LOG, "Model-download retirement callback raised: %s", tostring(err)) end
	end
	return _active == nil and _retained == nil and _retry_request == nil
end

--- Re-dispatches the last failed request in the same progress session.
--- @return boolean
function M.retry(expected)
	if _active or (_retained and not settled(_retained)) then return false end
	local session_id = DownloadWindow.session_id()
	if not session_id then return false end
	-- The retry callback is retained by DownloadWindow inside the old request's
	-- closure; recover that request through the explicit seam set on settlement.
	local request = _retry_request
	if not request or (expected ~= nil and request ~= expected)
		or request.cancelled or request.session_id ~= session_id then return false end
	if type(request.admission) == "function" then
		local ok, allowed = pcall(request.admission)
		if not ok or allowed ~= true then return false end
	end
	-- Admission can retire this failed request or start a different operation.
	if _active or _retry_request ~= request or request.cancelled
		or request.session_id ~= DownloadWindow.session_id() then return false end
	request.pending, request.discarding, request.lost_frame = "", false, false
	request.remote_error = nil
	request.saw_success = false
	request.digest_retries = 0
	local attempt = request.attempt
	request.terminal = false
	local sent = dispatch(request)
	-- A transport that no longer confirmed its closure took the retry back.
	if request.attempt == attempt then request.terminal = true end
	return sent
end

--- Reports whether a pull owns a live transport.
function M.is_active()
	return _active ~= nil
end

--- Stops transport before daemon shutdown.
function M.shutdown()
	local request = _active or _retained or _retry_request
	if request then request.shutting_down = true end
	if M.cancel() ~= true then return false end
	return _active == nil and _retained == nil and _retry_request == nil
end

return M
