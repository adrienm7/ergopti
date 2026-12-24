--- core/network/adapters/curl_http_client.lua

--- ==============================================================================
--- MODULE: HttpClient Adapter (Linux)
--- DESCRIPTION:
--- Owns asynchronous curl subprocesses for buffered GET and POST requests and
--- streaming HTTP POSTs.
--- The libuv process, pipes, timeout, cancellation, and terminal callback are
--- one transaction so network I/O never blocks the grabbed-keyboard loop.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")

local Logger = require("core.logger.engine.shim")
-- A caught callback failure is described without running its __tostring.
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local ShellRunner = require("core.process.adapters.shell_runner")
local LibuvExit = require("core.lifecycle.engine.shutdown.libuv_exit")
local BodyPipe = require("core.network.engine.http_body_pipe")
local OutputTarget = require("core.network.engine.http_output_target")
local EventLoop = require("core.events.loop")
local NativeTimer = require("core.timing.engine.native_timer")
local ExactIdentity = require("core.network.engine.curl_identity")
local RedirectReceipt = require("core.network.engine.http_redirect_receipt")
local Timings = require("core.timing.engine.timings")
local ProcessGroup = require("core.lifecycle.engine.libuv_process_group")
local RedirectPolicy = require("core.network.engine.http_redirect_policy")
local HeaderPolicy = require("core.network.engine.http_header_policy")
local HeaderSnapshot = require("core.network.engine.http_headers")
local TransportPolicy = require("core.network.engine.http_transport_policy")
local LOG = "core.network.adapters.http_client"

local ok_luv, luv = pcall(require, "luv")
if not ok_luv then luv = nil end


-- =========================================
-- =========================================
-- ======= 1/ Constants ====================
-- =========================================
-- =========================================

local DEFAULT_TIMEOUT_MS = Timings.ms("adapters", "default_timeout_ms")
local DEFAULT_OWNER = "default"
local CLEANUP_POLL_MS = Timings.ms("llm", "poll_interval_ms")
local MAX_DIAGNOSTIC_BYTES = Timings.count("limits", "http_diagnostic_bytes")
local STATUS_MARKER = "ERGOPTI_HTTP_STATUS:"
local PROXY_MARKER = "ERGOPTI_PROXY_STATUS:"
local NATIVE_TRAILER_BYTES = #STATUS_MARKER + #PROXY_MARKER + 32
local MAX_SAFE_INTEGER = 9007199254740991
-- Only genuine preflight capabilities can reuse admitted private header bytes.
local prepared_headers = setmetatable({}, { __mode = "k" })

-- The HTTP status of a conditional request whose cached copy is still current.
local HTTP_NOT_MODIFIED = 304

--- Whether caller headers carry a cache validator (If-None-Match, If-Modified-Since).
--- @param headers table
--- @return boolean
local function has_validator_header(headers)
	for name in pairs(headers) do
		local lower = tostring(name):lower()
		if lower == "if-none-match" or lower == "if-modified-since" then return true end
	end
	return false
end

--- Whether a result is the 304 a conditional request asked for. The result
--- stays not ok (no body came back), but it is the answer, not a failure: it
--- is logged as such instead of an ERROR the user sees in the error window.
--- @param result table Port result envelope.
--- @param conditional boolean Whether the request carried a validator.
--- @return boolean
function M.is_not_modified_answer(result, conditional)
	return conditional == true and type(result) == "table" and tonumber(result.status) == HTTP_NOT_MODIFIED
end

--- Exposes the existing native default to the private managed wrapper.
--- @return number
function M.default_timeout_ms() return DEFAULT_TIMEOUT_MS end

M.HAS_ASYNC = luv ~= nil


-- =========================================
-- =========================================
-- ======= 2/ Request Ownership ============
-- =========================================
-- =========================================

local _active = {}
-- Logical activity preserves the historical boolean port. Owned requests retain
-- a separate exact operation until process exit AND every native close callback.
local _owned = {}
local settle_owned
local retry_owned_cleanup
local notify_output_reader_closed

--- Resolves a stable request owner without allowing an empty table key.
--- @param owner any
--- @return string
local function request_owner(owner)
	return type(owner) == "string" and owner ~= "" and owner or DEFAULT_OWNER
end

--- Retains exceptional body cleanup in the existing physical settlement owner.
--- @param request table
local function retain_body_cleanup(request)
	if request.operation or not request.body_owner then return end
	local operation = { _settled = false, _cancelled = false, _listeners = {},
		_request = request, _body_cleanup = true }
	request.operation = operation
	_owned[request.owner] = operation
end

--- Closes a libuv handle once.
--- @param handle any
local function close_handle(handle, request)
	if not handle or not luv then return false end
	if request and (request.operation or request.body_owner) then
		local receipt = request.handles[handle]
		if not receipt then return false end
		if receipt.state == "closed" or receipt.state == "closing" then return true end
		local ok_closing, closing = pcall(luv.is_closing, handle)
		-- Another actor's scheduled close is not our closure acknowledgment.
		if not ok_closing or closing then retain_body_cleanup(request); return false end
		receipt.state = "closing"
		local attempt = { admitted = false, callback_seen = false }
		receipt.attempt = attempt
		local ok, accepted, err = pcall(luv.close, handle, function()
			if receipt.attempt ~= attempt then return end
			attempt.callback_seen = true
			if attempt.admitted then
				receipt.state = "closed"
				if notify_output_reader_closed then notify_output_reader_closed(request, handle, receipt) end
				settle_owned(request)
			end
		end)
		if not ok or accepted == false or err ~= nil then
			receipt.attempt = nil
			receipt.state = "open"
			retain_body_cleanup(request)
			return false
		end
		if request.body_owner and not attempt.callback_seen then
			local state_ok, scheduled = pcall(luv.is_closing, handle)
			if not state_ok or not scheduled then
				receipt.attempt = nil
				receipt.state = "open"
				retain_body_cleanup(request)
				return false
			end
		end
		attempt.admitted = true
		if attempt.callback_seen then
			receipt.state = "closed"
			if notify_output_reader_closed then notify_output_reader_closed(request, handle, receipt) end
			settle_owned(request)
		end
		return true
	end
	local closing = false
	if type(luv.is_closing) == "function" then
		local ok, value = pcall(luv.is_closing, handle)
		closing = ok and value == true
	end
	if not closing then pcall(luv.close, handle) end
end

--- Stops and closes a request timer.
--- @param request table
local function close_timer(request)
	if not request.timer then return end
	pcall(luv.timer_stop, request.timer)
	if close_handle(request.timer, request) or not request.operation then request.timer = nil end
end

--- Stops and closes one captured stream.
--- @param request table
--- @param field string
local function close_stream(request, field)
	local stream = request[field]
	if not stream then return end
	if type(luv.read_stop) == "function" then pcall(luv.read_stop, stream) end
	if close_handle(stream, request) or not request.operation then request[field] = nil end
end

--- Closes one owned anonymous-pipe descriptor before handle transfer/inheritance.
--- @param request table
--- @param field string
--- @return boolean
local function close_body_descriptor(request, field)
	local descriptor = request[field]
	if descriptor == nil then return true end
	-- An errored close can still retire its FD. Verify the original pipe object
	-- before retrying a number that another open may already have reused.
	local stat_ok, stat, _, code = pcall(luv.fs_fstat, descriptor)
	local identity = request[field .. "_identity"]
	if stat_ok and (code == "EBADF" or (stat and identity and
		(stat.dev ~= identity.dev or stat.ino ~= identity.ino or stat.type ~= identity.type))) then
		request[field] = nil
		return true
	end
	if not stat_ok or type(stat) ~= "table" or not identity then
		-- Unknown initial metadata cannot become a new ownership claim on retry.
		retain_body_cleanup(request)
		return false
	end
	local ok, accepted = pcall(luv.fs_close, descriptor)
	if not ok or accepted == nil or accepted == false then retain_body_cleanup(request); return false end
	request[field] = nil
	return true
end

--- Closes the process handle after libuv has reported its exit.
--- @param request table
local function close_process(request)
	if not request.process or not request.exited then return end
	if close_handle(request.process, request) or not request.operation then request.process = nil end
end

--- Checks only the captured optional source capability while retaining its exact owner.
--- @param request table
--- @return boolean
local function owned_authorized(request)
	local operation = request.operation
	if not request.authorized then return true end
	if request.authorization_revoked or request.authorizing or operation._cancelled
		or operation._settled or _owned[request.owner] ~= operation then return false end
	request.authorizing = true
	local ok, accepted = pcall(request.authorized)
	request.authorizing = false
	local current = ok and accepted == true and not operation._cancelled
		and not operation._settled and _owned[request.owner] == operation
	if not current then request.authorization_revoked = true end
	return current
end

--- Holds native retirement until the exact parent filesystem ledger retires.
local function output_write_pending(request)
	return request.output_sink ~= nil and request.output_sink:has_pending_write()
end

notify_output_reader_closed = function(request, handle, receipt)
	local input = request.output_input
	if not input or input.reader ~= handle or input.receipt ~= receipt
		or receipt.state ~= "closed" or input.notified then return end
	input.notified = true
	request.observing_output = true
	local listeners = input.listeners
	input.listeners = {}
	for _, callback in ipairs(listeners) do pcall(callback) end
	request.observing_output = false
end

--- Releases only exact physical ownership after group absence and every close ACK.
--- @param request table
local function finalize_owned(request)
	local operation = request.operation
	if not operation or operation._settled or not request.terminal or request.authorizing
		or request.observing_terminal or request.observing_identity or request.observing_output
		or request.observing_conditional then return end
	if output_write_pending(request) then return end
	if request.identity_owner and not request.identity_owner:is_settled() then return end
	for _, owner in ipairs(request.etag_owners or {}) do if not owner:is_settled() then return end end
	if request.spawned and not request.exited then return end
	if not operation._body_cleanup and request.spawned and not request.group_absent then return end
	if request.body_readfd ~= nil or request.body_writefd ~= nil
		or request.etag_readfd ~= nil or request.etag_writefd ~= nil then return end
	for _, receipt in pairs(request.handles) do
		if receipt.state ~= "closed" then return end
	end
	-- A foreign capability may reenter cancellation. Keep the reservation and
	-- fence recursive finalization until it returns after every physical ACK.
	if not operation._cancelled and not request.suppress_callback
		and type(request.on_done) == "function" and not owned_authorized(request) then
		request.suppress_callback = true
	end
	request.output_physically_retired = request.output_sink ~= nil
	operation._settled = true
	if _owned[request.owner] == operation then _owned[request.owner] = nil end
	local result = request.result
	if not operation._cancelled and not request.suppress_callback and type(request.on_done) == "function" then
		local ok, err = pcall(request.on_done, result)
		if not ok then Logger.error(LOG, "Owned HTTP terminal callback raised: %s.", ErrorDescription.describe(err)) end
	end
	local listeners = operation._listeners
	operation._listeners = {}
	for _, listener in ipairs(listeners) do
		local ok, err = pcall(listener)
		if not ok then Logger.error(LOG, "Owned HTTP settlement callback raised: %s.", ErrorDescription.describe(err)) end
	end
end

--- Retains the original timer as a referenced cleanup monitor until its own ACK.
--- @param request table
local function arm_owned_cleanup(request)
	local timer = request.timer
	local receipt = timer and request.handles[timer]
	if not receipt or receipt.state ~= "open" or request.cleanup_monitor then return end
	local ok, accepted, err = pcall(NativeTimer.start, luv, timer,
		CLEANUP_POLL_MS, CLEANUP_POLL_MS, function()
			local operation = request.operation
			if operation._settled or _owned[request.owner] ~= operation then return end
			retry_owned_cleanup(request)
		end)
	request.cleanup_monitor = ok and accepted ~= nil and accepted ~= false and err == nil
end

--- Retries only the acquired group and captured handles; signal acceptance is not absence.
--- @param request table
retry_owned_cleanup = function(request)
	local operation = request.operation
	local strong = operation and not operation._body_cleanup
	if strong then
		if operation._settled or _owned[request.owner] ~= operation
			or not request.terminal or request.cleanup_running then return end
		request.cleanup_running = true
		if not request.spawned then
			request.group_absent = true
		elseif not request.group_absent then
			local accepted, absent = ProcessGroup.signal(luv, request.pid, 0)
			if accepted and not absent then
				ProcessGroup.terminate(luv, request.pid)
				accepted, absent = ProcessGroup.signal(luv, request.pid, 0)
			end
			request.group_absent = absent
		end
	end
	if request.identity_owner then request.identity_owner:cancel() end
	for _, owner in ipairs(request.etag_owners or {}) do owner:cancel() end
	close_body_descriptor(request, "body_readfd")
	close_body_descriptor(request, "body_writefd")
	close_body_descriptor(request, "etag_readfd")
	close_body_descriptor(request, "etag_writefd")
	if not strong then close_timer(request) end
	close_stream(request, "stdin")
	close_stream(request, "body_pipe")
	close_stream(request, "body_reader")
	close_stream(request, "etag_reader")
	close_stream(request, "etag_writer")
	close_stream(request, "stdout")
	close_stream(request, "stderr")
	close_process(request)
	if strong then
		local ready = (not request.spawned or request.exited) and request.group_absent
			and request.body_readfd == nil and request.body_writefd == nil
			and request.etag_readfd == nil and request.etag_writefd == nil
		if request.identity_owner and not request.identity_owner:is_settled() then ready = false end
		for _, owner in ipairs(request.etag_owners or {}) do if not owner:is_settled() then ready = false end end
		if output_write_pending(request) then ready = false end
		for handle, receipt in pairs(request.handles) do
			if handle ~= request.timer and receipt.state ~= "closed" then ready = false end
		end
		if ready then
			request.cleanup_monitor = false
			close_timer(request)
		end
		-- A refused monitor close has stopped the timer: rearm the same handle,
		-- never discard its debt or allocate a second physical policy owner.
		arm_owned_cleanup(request)
		request.cleanup_running = false
	end
	finalize_owned(request)
end

--- Drives terminal native ACKs without recursively entering synchronous close ports.
--- @param request table
settle_owned = function(request)
	local operation = request.operation
	if not operation or operation._settled or not request.terminal
		or request.observing_terminal or request.observing_identity or request.observing_output
		or request.observing_conditional then return end
	if not operation._body_cleanup then
		retry_owned_cleanup(request)
	else
		finalize_owned(request)
	end
end

--- Recognizes optional direct-service unavailability from original native facts.
--- Unknown connection provenance remains unknown; it never proves an empty list.
--- @param request table
--- @param result table
--- @return boolean
local function optional_service_failure(request, result)
	local route, receipt = request.proxy_selection, result.failure_receipt
	if type(route) ~= "table" or route.mode ~= "direct" or type(receipt) ~= "table"
		or receipt.backend ~= "curl" or receipt.proxy_mode ~= "direct"
		or receipt.curl_exit ~= request.exit_code or receipt.http_status ~= result.status then return false end
	if result.status == 0 then return request.exit_code == 7 and receipt.stage == "connect" end
	return result.status >= 500 and result.status <= 599 and receipt.stage == "http"
		and receipt.failure_provenance == "verified" and (request.exit_code == 0 or request.exit_code == 22)
end

--- Recognizes a missing network or a failing server from original native
--- facts: no HTTP answer because the host name did not resolve, the connection
--- was refused or the transfer timed out (curl exits 6, 7 and 28 at the connect
--- stage), or a verified HTTP 5xx. A caller that asked for the "info" level
--- classifies and logs these itself (the updater's check), so they are no
--- error here; anything else keeps the ERROR line.
--- @param request table
--- @param result table
--- @return boolean
local function connectivity_failure(request, result)
	local receipt = result.failure_receipt
	if type(receipt) ~= "table" or receipt.backend ~= "curl" or receipt.failure_provenance ~= "verified"
		or receipt.curl_exit ~= request.exit_code or receipt.http_status ~= result.status then return false end
	if result.status == 0 then
		return receipt.stage == "connect"
			and (request.exit_code == 6 or request.exit_code == 7 or request.exit_code == 28)
	end
	return result.status >= 500 and result.status <= 599 and receipt.stage == "http"
end

--- Publishes one terminal result and makes all stale callbacks inert.
--- @param request table
--- @param result table
--- @param suppress_callback boolean|nil
--- @param transport_failure boolean|nil Only a normal native terminal receipt may select a diagnostic level.
local function finish(request, result, suppress_callback, transport_failure)
	if request.terminal then return end
	request.terminal = true
	request.result = result
	request.suppress_callback = suppress_callback == true
	request.observing_terminal = true -- Reserve before output cancellation can reenter native cleanup.
	if request.output_sink then
		-- A completed transport receipt may continue at another admitted proxy
		-- or URL. Retain the FD only after actual EOF/exit and no filesystem
		-- failure; cancellation/early refusal still revokes it immediately.
		local keep = request.output_transport_completion == true and request.exited == true and request.stdout_eof == true and request.stderr_eof == true
			and not request.cleanup_intent and not request.authorization_revoked
			and request.operation and not request.operation._cancelled
			and request.output_failure == nil and request.output_sink:failure() == nil
		request.output_sink:stop(not keep)
	end
	if _active[request.owner] == request then _active[request.owner] = nil end
	-- Logical observation precedes even an immediately acknowledged close.
	-- Its copy cannot mutate the pending physical completion receipt.
	if request.operation and type(request.operation._on_terminal) == "function" then
		request.observing_terminal = true
		local snapshot = {}
		for key, value in pairs(result) do
			if type(value) == "table" then
				local copy = {}
				for field, fact in pairs(value) do copy[field] = fact end
				snapshot[key] = copy
			else snapshot[key] = value end
		end
		local observed = pcall(request.operation._on_terminal, snapshot)
		if not observed then Logger.error(LOG, "Native HTTP terminal observer raised.") end
	end
	request.observing_terminal = false
	if request.operation and not request.operation._body_cleanup then
		retry_owned_cleanup(request)
	else
		if request.identity_owner then request.identity_owner:cancel() end
		for _, owner in ipairs(request.etag_owners or {}) do owner:cancel() end
		close_body_descriptor(request, "body_readfd")
		close_body_descriptor(request, "body_writefd")
		close_body_descriptor(request, "etag_readfd")
		close_body_descriptor(request, "etag_writefd")
		close_timer(request)
		close_stream(request, "stdin")
		close_stream(request, "body_pipe")
		close_stream(request, "body_reader")
		close_stream(request, "etag_reader")
		close_stream(request, "etag_writer")
		close_stream(request, "stdout")
		close_stream(request, "stderr")
		close_process(request)
	end
	if result.ok then
		Logger.debug(LOG, "HTTP request completed (status=%d).", result.status or 0)
	elseif M.is_not_modified_answer(result, request.caller_validator == true or request.sent_validator ~= nil) then
		Logger.debug(LOG, "HTTP request answered 304 Not Modified: the caller's cached copy is current.")
	elseif result.error ~= "cancelled" then
		if transport_failure == true and request.failure_log_level == "warn" and optional_service_failure(request, result) then
			Logger.warn(LOG, "HTTP request failed: %s.", tostring(result.error))
		elseif transport_failure == true and request.failure_log_level == "info" and connectivity_failure(request, result) then
			Logger.info(LOG, "HTTP request failed: %s (the caller names the cause).", tostring(result.error))
		else
			Logger.error(LOG, "HTTP request failed: %s.", tostring(result.error))
		end
	end
	if request.operation then
		settle_owned(request)
		return
	end
	if not suppress_callback and type(request.on_done) == "function" then
		local ok, err = pcall(request.on_done, result)
		if not ok then Logger.error(LOG, "HTTP terminal callback raised: %s.", ErrorDescription.describe(err)) end
	end
end

--- Terminates the entire owned curl process group.
--- @param request table
--- @return boolean
local function terminate_group(request)
	-- Private intent is recorded before native signal/group probes can reenter.
	-- Refused termination is still cleanup intent, never transport completion.
	request.cleanup_intent = true
	local operation = request.operation
	if operation and not operation._body_cleanup then
		if operation._settled or _owned[request.owner] ~= operation then return false end
		if request.group_absent then return true end
	end
	return ProcessGroup.terminate(luv, request.pid)
end


-- =========================================
-- =========================================
-- ======= 3/ Curl Request =================
-- =========================================
-- =========================================

--- Quotes one value for a curl config file, escaping what its parser reads
--- inside quotes: backslash, double quote, and the control escapes.
--- @param value string
--- @return string
local function config_quote(value)
	local escaped = value:gsub('[\\"]', "\\%0"):gsub("\n", "\\n"):gsub("\r", "\\r")
		:gsub("\t", "\\t"):gsub("\v", "\\v")
	return '"' .. escaped .. '"'
end

--- Reads conditional bytes under the existing exact descriptor ledger and timer.
local function read_etag(request, path, missing_allowed)
	if request.terminal then return nil end
	if not owned_authorized(request) then
		finish(request, { ok = false, status = 0, body = "", error = "request authorization withdrawn" }, true)
		return nil
	end
	request.observing_conditional = true
	local owner = ExactIdentity.new(luv, function(message) Logger.error(LOG, "%s", message) end)
	request.etag_owners = request.etag_owners or {}
	request.etag_owners[#request.etag_owners + 1] = owner
	local registered = owner:on_settled(function() settle_owned(request) end)
	local called, bytes = false, nil
	if registered == true then called, bytes = pcall(owner.read_regular, owner, path, MAX_DIAGNOSTIC_BYTES, missing_allowed) end
	request.observing_conditional = false
	if not called then owner:cancel() end
	if request.terminal then settle_owned(request); return nil end
	return called and owner:is_settled() and type(bytes) == "string" and bytes or nil
end

--- Binds the accepted representation only to its actual final endpoint/validator.
local function attach_etag(request, result)
	-- A refused conditional request still wrote its final headers: an exhausted
	-- GitHub rate limit names its reset time there (403/429, curl exit 22).
	if request.conditional and request.etag_headers_eof == true and not request.terminal
		and (result.status == 403 or result.status == 429) then
		result.rate_limit = RedirectReceipt.response_rate_limit(request.etag_headers, result.status)
	end
	if not request.conditional or request.etag_headers_eof ~= true or request.exit_code ~= 0
		or request.exit_signal ~= 0 or (result.ok ~= true and result.status ~= 304) then return result end
	local headers = RedirectReceipt.response_etag(request.etag_headers, result.status, HeaderPolicy.validate)
	if not headers then return result end
	local receipt = result.redirect_receipt
	local effective = type(receipt) == "table" and receipt.effective_url or not request.follow_redirects and request.url or nil
	if type(effective) ~= "string" then return result end
	local saved = request.conditional.save and read_etag(request, request.conditional.save, false) or nil
	if request.terminal then return result end
	if saved then saved = saved:gsub("[\r\n]", "") end
	local validator = headers.value or result.status == 304 and request.sent_validator or nil
	result.etag_receipt = { format = "curl-etag-final-v1", effective_url = effective,
		conditional_sent = request.sent_validator ~= nil, sent_validator = request.sent_validator,
		validator = validator, associated = validator ~= nil and saved == validator }
	return result
end

--- Builds shell-free curl arguments and the config curl reads from stdin.
--- @param url string
--- @param headers table
--- @param body string|nil
--- @param options table
--- @return table
local function curl_args(url, headers, body, options)
	local timeout_ms = options.timeout_ms
	local args = {
		-- Curl only ignores personal config when this is its first argument.
		-- Inherited location/insecure/output can otherwise override our policy.
		"--disable",
		-- A caller URL is one literal target, never curl's range/list language.
		"--globoff",
		"--silent", "--show-error", "--no-buffer", "--fail-with-body",
		"--max-time", tostring(math.max(1, math.ceil(timeout_ms / 1000))),
		"--proto", options.protocols,
	}
	-- Data selects POST itself. A custom POST word would survive 303 even
	-- when curl switches to retrieval and discards the original body.
	if options.method ~= "POST" then
		args[#args + 1] = "--request"
		args[#args + 1] = options.method
	end
	if options.follow_redirects then
		args[#args + 1] = "--location"
		-- An HTTPS caller keeps TLS on every native-followed hop even without
		-- the updater's separate https_only constraint on the initial request.
		if options.https_only or url:lower():match("^https://") then
			args[#args + 1] = "--proto-redir"
			args[#args + 1] = "=https"
		end
	end
	if options.https_only then
		args[#args + 1] = "--tlsv1.2"
	end
	if options.etag_compare and not options.conditional then
		args[#args + 1] = "--etag-compare"
		args[#args + 1] = options.etag_compare
	end
	if options.etag_save then
		args[#args + 1] = "--etag-save"
		args[#args + 1] = options.etag_save
	end
	if options.conditional then
		args[#args + 1] = "--dump-header"
		args[#args + 1] = "/dev/fd/4"
	end
	if options.output_path then
		args[#args + 1] = "--output"
		args[#args + 1] = options.output_path
	end
	-- curl asks for the rest of the file and exits 33, before any byte, when the
	-- server answers with the whole one (a proxy may drop the Range header).
	if options.resume_from and options.resume_from > 0 then
		args[#args + 1] = "--continue-at"
		args[#args + 1] = string.format("%d", options.resume_from)
	end
	if options.max_download_bytes then
		args[#args + 1] = "--max-filesize"
		args[#args + 1] = tostring(options.max_download_bytes)
	end
	-- A transfer that receives nothing for this long is stopped, as Windows'
	-- WinHTTP receive timeout does (the release archive's idle bound).
	local idle_ms = options.receive_idle_timeout_ms
	if idle_ms ~= nil then
		if type(idle_ms) ~= "number" or idle_ms < 1000 or idle_ms % 1 ~= 0 then error("HTTP receive idle timeout refused") end
		args[#args + 1] = "--speed-limit"
		args[#args + 1] = "1"
		args[#args + 1] = "--speed-time"
		args[#args + 1] = string.format("%d", math.floor(idle_ms / 1000))
	end
	args[#args + 1] = "--write-out"
	-- Streaming bodies go directly to NDJSON consumers. Curl's stderr channel
	-- carries the receipt separately, so split status markers are never data.
	local private_trailer = ""
	if options.proxy_selection then
		private_trailer = "%{stderr}\n" .. PROXY_MARKER .. "%{http_connect}:"
			.. (options.proxy_metrics_available and "%{proxy_used}" or "?") .. "\n"
	end
	args[#args + 1] = (options.single_hop_redirect and RedirectReceipt.write_out((options.resume_from or 0) > 0) or "") .. private_trailer
		.. (options.buffered and (private_trailer ~= "" and "%{stdout}" or "") or "%{stderr}")
		.. "\n" .. STATUS_MARKER .. "%{http_code}\n"
	-- Headers, body and URL go through a config read from stdin. On the command
	-- line they were readable by every local process through /proc/<pid>/cmdline:
	-- an API key in a header or a Gemini URL, and the typed text in the body.
	args[#args + 1] = "--config"
	args[#args + 1] = "-"
	local lines = {}
	local selection = options.proxy_selection
	if selection then
		if selection.mode == "selected" then
			lines[#lines + 1] = "proxy = " .. config_quote(selection.proxy)
			-- A company proxy that asks for Negotiate is answered with the session's
			-- Kerberos ticket, as Windows' WinHTTP answers with the signed-in user
			-- (NET-002). Only for a proxy URL without its own credentials, which an
			-- empty proxy-user would replace, and a curl that reports SPNEGO;
			-- NTLM stays refused ({ergoptia.docs}/design/proxy-auth-relay.md).
			local authority = tostring(selection.proxy):match("^[%a][%w+.-]*://([^/?#]*)") or ""
			if options.proxy_negotiate_available == true and not authority:find("@", 1, true) then
				lines[#lines + 1] = "proxy-anyauth"
				lines[#lines + 1] = 'proxy-user = ":"'
			end
		elseif selection.mode == "direct" then
			lines[#lines + 1] = 'proxy = ""'
			lines[#lines + 1] = 'noproxy = "*"'
		end
	end
	local prepared = options.prepared_headers and prepared_headers[options.prepared_headers]
	if options.prepared_headers then
		if not prepared or not HeaderSnapshot.matches(headers, prepared.view) then error("HTTP prepared headers refused") end
		for _, row in ipairs(prepared.rows) do
			local wire_header = row.value:match("^[ \t]*$") and row.name .. ";" or row.name .. ": " .. row.value
			lines[#lines + 1] = "header = " .. config_quote(wire_header)
		end
	else
		for _, name in ipairs(TableUtil.sorted_keys(headers)) do
			local header_name, header_value = tostring(name), tostring(headers[name])
			local allowed, err = HeaderPolicy.validate(header_name, header_value)
			if not allowed then error(err) end
			-- Curl's empty colon form removes a field; semicolon sends an empty
			-- value, preserving the caller's distinction between present and absent.
			local wire_header = header_value:match("^[ \t]*$") and header_name .. ";"
				or header_name .. ": " .. header_value
			lines[#lines + 1] = "header = " .. config_quote(wire_header)
		end
	end
	if options.sent_validator ~= nil then
		lines[#lines + 1] = "header = " .. config_quote("If-None-Match: " .. options.sent_validator)
	end
	-- Curl config lines are limited to 10 MB. A separate inherited pipe carries
	-- admitted caller text without putting it in a config line, argv or a file.
	-- Only this fixed reference is interpreted as a filename; caller @ is data.
	if body ~= nil then lines[#lines + 1] = 'data-binary = "@/dev/fd/3"' end
	lines[#lines + 1] = "url = " .. config_quote(url)
	return args, table.concat(lines, "\n") .. "\n"
end

--- Withholds managed native diagnostics that can contain private proxy data.
--- @param request table
--- @param text string
--- @return string
local function public_diagnostic(request, text)
	if request.proxy_selection then return "curl exited with code " .. tostring(request.exit_code) end
	return text
end

--- Adds only observed, complete terminal native metrics to managed results.
--- @param request table
--- @param result table
--- @return table
local function native_receipt(request, result)
	if not request.proxy_selection then return result end
	local tail = request.stderr_tail:gsub("\n" .. STATUS_MARKER .. "%d%d%d\n?$", "")
	local connect_text, used = tail:match("\n" .. PROXY_MARKER .. "(%d%d%d):([01?])\n?$")
	local connect = tonumber(connect_text)
	local stage, provenance = "connect", "unavailable"
	if request.exit_code == 5 and connect ~= nil then stage, provenance = "proxy_resolve", "verified"
	elseif request.exit_code == 60 then stage, provenance = "tls", "verified"
	elseif connect and connect >= 300 then stage, provenance = "proxy_connect", "verified"
	elseif result.status and result.status > 0 then stage, provenance = "http", "verified"
	elseif request.exit_code == 7 and connect ~= nil and request.proxy_metrics_available and used == "1" then
		stage, provenance = "proxy_connect", "verified"
	elseif (request.exit_code == 6 or request.exit_code == 7) and request.proxy_selection.mode == "direct" then
		-- The admitted route is direct, so no proxy stood between: the host's own
		-- name failed to resolve, or the host refused the connection
		-- (managed_network.json curl_host_unreachable)
		stage, provenance = "connect", "verified"
	elseif request.exit_code == 28 and (result.status or 0) == 0 then
		-- No answer within the deadline (managed_network.json curl_timeout)
		stage, provenance = "connect", "verified"
	end
	result.failure_receipt = {
		stage = stage, backend = "curl", failure_provenance = provenance,
		curl_exit = request.exit_code, http_status = result.status or 0,
		proxy_connect_status = connect,
		proxy_mode = request.proxy_selection.capability == "unavailable" and "unavailable" or request.proxy_selection.mode,
		tls_verification = "enforced",
	}
	if request.proxy_metrics_available and (used == "0" or used == "1") then result.proxy_used = used == "1" end
	return result
end

--- Converts a completed buffered curl request to the port result envelope.
--- @param request table
--- @return table
--- @return boolean|nil Expected transport failure rather than a malformed receipt or native I/O fault.
local function buffered_result(request)
	local body, status_text = request.stdout_text:match(
		"^(.*)\n" .. STATUS_MARKER .. "(%d%d%d)\n?$")
	local status = tonumber(status_text)
	if request.exit_code ~= 0 and (not status or status == 0) then
		return {
			ok = false, status = 0, body = "",
			error = public_diagnostic(request, request.stderr_text ~= "" and request.stderr_text
				or "curl exited with code " .. tostring(request.exit_code)),
		}, request.exit_signal == 0
	end
	if not status then
		return { ok = false, status = 0, body = "", error = "missing HTTP status" }
	end
	-- The read budget includes room for curl's receipt. Once separated, neither
	-- successful bytes nor refused HTTP diagnostics may borrow that allowance.
	if request.max_body_bytes and #body > request.max_body_bytes then
		return { ok = false, status = 0, body = "", error = "response body exceeds limit" }
	end
	local http_success = status >= 200 and status < 300
	local succeeded = http_success and request.exit_code == 0
	local failure
	if not http_success then
		failure = "HTTP " .. tostring(status)
	elseif not succeeded then
		failure = public_diagnostic(request, request.stderr_text ~= "" and request.stderr_text
			or "curl exited with code " .. tostring(request.exit_code))
	end
	return {
		ok = succeeded,
		status = status,
		body = succeeded and body or "",
		-- A refused request explains itself in its body ("invalid API key").
		-- Curl's fail-with-body exit 22 still proves a completed HTTP rejection;
		-- other exits can leave a valid JSON prefix before transport truncation.
		error_body = not http_success and (request.exit_code == 0 or request.exit_code == 22) and body or nil,
		error = failure,
	}, not succeeded and status > 0 and request.exit_signal == 0
end

--- Converts a completed stream without treating curl exit or stderr as HTTP status.
--- @param request table
--- @return table
--- @return boolean|nil Expected transport failure after a normal process exit.
local function streaming_result(request)
	local status = tonumber(request.stderr_tail:match("\n" .. STATUS_MARKER .. "(%d%d%d)\n?$"))
	local diagnostic = public_diagnostic(request, request.stderr_text:gsub("\n" .. STATUS_MARKER .. "%d%d%d\n?$", ""))
	if not status or status == 0 then
		return { ok = false, status = 0, body = "", error = diagnostic ~= "" and diagnostic
			or (request.exit_code ~= 0 and "curl exited with code " .. tostring(request.exit_code)
				or "missing HTTP status") }, request.exit_code ~= 0 and request.exit_signal == 0
	end
	local http_success = status >= 200 and status < 300
	local succeeded = http_success and request.exit_code == 0
	local failure
	if not http_success then
		failure = "HTTP " .. tostring(status)
	elseif not succeeded then
		failure = diagnostic ~= "" and diagnostic or "curl exited with code " .. tostring(request.exit_code)
	end
	return {
		ok = succeeded, status = status, body = "",
		error_body = not http_success and (request.exit_code == 0 or request.exit_code == 22)
			and not request.error_body_truncated and request.error_body_text or nil,
		error = failure,
	}, not succeeded and request.exit_signal == 0
end

--- Completes once both the process and its two output streams ended.
--- @param request table
local function maybe_complete(request)
	if request.terminal or not request.exited or not request.stdout_eof or not request.stderr_eof
		or request.conditional and not request.etag_headers_eof then
		return
	end
	if request.proxy_selection then
		request.stderr_text = request.stderr_text:gsub("\n" .. PROXY_MARKER .. "%d%d%d:[01?]\n", "")
	end
	if output_write_pending(request) then return end
	RedirectReceipt.settle_exit(request)
	if request.output_failure then
		finish(request, { ok = false, status = 0, body = "", error = "archive output write failed",
			failure_receipt = request.output_failure })
	elseif request.buffered then
		request.output_transport_completion = true
		local result, transport_failure = buffered_result(request)
		result = native_receipt(request, result)
		if request.single_hop_redirect then result = RedirectReceipt.attach(request, result) end
		finish(request, attach_etag(request, result), nil, transport_failure)
	else
		request.output_transport_completion = true
		local result, transport_failure = streaming_result(request)
		result = native_receipt(request, result)
		if request.single_hop_redirect then result = RedirectReceipt.attach(request, result) end
		finish(request, result, nil, transport_failure)
	end
	close_process(request)
end

--- Copies only finite safe scalar identity observations from the private owner.
--- @param value table|nil
--- @return table|nil
local function copy_executable_identity(value)
	if type(value) ~= "table" then return nil end
	local copy = {}
	for _, key in ipairs({ "device", "inode", "size", "mtime_sec", "mtime_nsec", "ctime_sec", "ctime_nsec" }) do
		local field = value[key]
		if type(field) ~= "number" or field < 0 or field > MAX_SAFE_INTEGER or field % 1 ~= 0 then return nil end
		if (key == "mtime_nsec" or key == "ctime_nsec") and field >= 1000000000 then return nil end
		copy[key] = field
	end
	return copy
end

--- Rechecks requested native feature admission at actual composition time.
--- This practical stat fence creates no handle, probe process or file owner.
--- @param options table
local function admit_curl_metrics(options)
	if not options.proxy_metrics_available then return end
	options.proxy_metrics_available = false
	if not luv or type(luv.fs_stat) ~= "function" then return end
	local observed, stat, native_error, native_status = pcall(luv.fs_stat, options.curl_executable)
	if not observed or native_error ~= nil or native_status ~= nil or type(stat) ~= "table"
		or type(stat.mtime) ~= "table" or type(stat.ctime) ~= "table" then return end
	local actual = copy_executable_identity({ device = stat.dev, inode = stat.ino, size = stat.size,
		mtime_sec = stat.mtime.sec, mtime_nsec = stat.mtime.nsec, ctime_sec = stat.ctime.sec, ctime_nsec = stat.ctime.nsec })
	if not actual then return end
	for key, value in pairs(options.curl_executable_identity) do
		if actual[key] ~= value then return end
	end
	options.proxy_metrics_available = true
end

--- Binds one private target to the exact owned request and captured stdout.
--- Backpressure and reader closure never borrow another operation by owner name.
local function bind_output_target(request, target)
	local operation, reader = request.operation, request.stdout
	local receipt = reader and request.handles[reader]
	if not operation or operation._body_cleanup or not receipt then return false end
	local input = { reader = reader, receipt = receipt, listeners = {}, notified = false }
	local paused, read_callback = false, nil
	request.output_input = input
	local function exact()
		return request.operation == operation and not operation._settled
			and _owned[request.owner] == operation and request.output_input == input
	end
	local function readable()
		return exact() and not request.terminal and not operation._cancelled
			and request.stdout == reader and receipt.state == "open" and not request.stdout_eof
	end
	function input:live()
		if not readable() or not owned_authorized(request) then return false end
		return readable()
	end
	function input:pause()
		if not self:live() then return false end
		paused = true -- Reserve before reentrant native read-stop.
		local called, ack, err = pcall(luv.read_stop, reader)
		return called and ack ~= nil and ack ~= false and err == nil and readable()
	end
	function input:resume()
		if not paused or not read_callback or not self:live() then return false end
		local inspected, closing = pcall(luv.is_closing, reader)
		-- Source/native probes precede the original lease's final clock fence.
		if not inspected or closing ~= false or not OutputTarget.resume_admit(target, operation, function()
				return owned_authorized(request) and readable()
			end) or not readable() then return false end
		paused = false -- A synchronous callback may legitimately pause a new write.
		local called, ack, err = pcall(luv.read_start, reader, read_callback)
		local resumed = called and ack ~= nil and ack ~= false and err == nil
		-- curl has kept writing while paused: the next chunk is already in the
		-- pipe, and libuv registers the restarted reader only on its next poll.
		if resumed then EventLoop.wake() end
		return resumed and exact()
	end
	function input:abort(ticket, producer)
		if not rawequal(producer, operation) or not OutputTarget.owns(target, ticket, producer) or not exact() then return false end
		local failure = OutputTarget.failure(target)
		terminate_group(request)
		if not request.terminal then
			finish(request, { ok = false, status = 0, body = "", error = "archive output refused",
				failure_receipt = failure })
		else settle_owned(request) end
		return true -- Logical/native cleanup intent; physical ACK is separate.
	end
	function input:reader_closed(ticket, producer)
		return producer == operation and OutputTarget.owns(target, ticket, producer)
			and input.reader == reader and input.receipt == receipt and receipt.state == "closed"
	end
	function input:on_reader_closed(ticket, producer, callback)
		if not rawequal(producer, operation) or not OutputTarget.owns(target, ticket, producer)
			or type(callback) ~= "function" then return false end
		if receipt.state == "closed" then pcall(callback)
		else input.listeners[#input.listeners + 1] = callback end
		return true
	end
	function input:continuation_receipt(ticket, producer, result)
		if not rawequal(producer, operation) or not OutputTarget.owns(target, ticket, producer)
			or not rawequal(request.operation, operation) or not rawequal(request.result, result)
			or request.output_physically_retired ~= true or request.stdout_eof ~= true
			or not rawequal(input.reader, reader) or not rawequal(input.receipt, receipt)
			or receipt.state ~= "closed" then return nil end
		return { result = result, reader_eof = true, physical_settled = true,
			cancelled = request.cleanup_intent == true or request.authorization_revoked == true or operation._cancelled == true,
			received_bytes = request.output_bytes }
	end
	function input:write_ack(failure)
		if not exact() then return end
		if type(failure) == "table" and request.output_failure == nil then
			local copy = {}
			for key, value in next, failure do if type(value) ~= "table" then copy[key] = value end end
			request.output_failure = copy
		end
		-- Exact ACK ledger is already retired by the sink, including final ENOSPC.
		if not request.terminal then maybe_complete(request) else settle_owned(request) end
	end
	function input:set_read_callback(callback) read_callback = callback end
	local sink = OutputTarget.attach(target, operation, input)
	if not sink or not exact() then return false end
	request.output_sink, request.output_target = sink, target
	return true
end

--- Normalizes native metadata once without acquiring or cancelling resources.
--- @param url string
--- @param headers table
--- @param body string|nil
--- @param options table
--- @return table|nil
--- @return string|nil
local function admit_metadata(url, headers, body, options)
	if type(options) ~= "table" then return nil, "native HTTP options are invalid" end
	local failure_log_level = rawget(options, "failure_log_level")
	if failure_log_level == nil then failure_log_level = "error" end
	if failure_log_level ~= "error" and failure_log_level ~= "warn" and failure_log_level ~= "info" then
		return nil, "HTTP failure log level is invalid"
	end
	if type(headers) ~= "table" then return nil, "native HTTP headers are invalid" end
	if body ~= nil and type(body) ~= "string" then return nil, "native HTTP body is invalid" end
	if type(url) ~= "string" or url == "" then return nil, ("curl URL must be a non-empty string") end
	-- Curl reads the URL from a C-string config value. NUL silently selects a
	-- shorter address, so refuse before native side effects or owner replacement.
	if url:find("\0", 1, true) then
		-- Private refusal text does not include caller data.
		return nil, ("curl config URL cannot contain NUL")
	end
	-- Curl's previous config parser truncated literal NUL. Refuse it before
	-- owner replacement; JSON's literal \\u0000 escape remains exact text.
	if body ~= nil and body:find("\0", 1, true) then return nil, ("curl request body cannot contain NUL") end
	local protocols, transport_error = TransportPolicy.resolve(url, options.https_only == true)
	if not protocols then return nil, (transport_error) end
	local follow_redirects = options.follow_redirects
	if follow_redirects then
		local allowed, err = RedirectPolicy.allows_native_follow(headers)
		if allowed == nil then
			-- Keep the canonical redirect refusal.
			return nil, (err)
		end
		-- Curl protects Authorization but forwards custom API-key headers.
		-- Keep the original request and its HTTP receipt; refuse native follow
		-- until the adapter owns and filters every redirect hop explicitly.
		follow_redirects = allowed
	end
	local body_limit = rawget(options, "max_body_bytes")
	if body_limit ~= nil then
		body_limit = tonumber(body_limit)
		if not body_limit or body_limit ~= body_limit or body_limit < 0
			or body_limit > MAX_SAFE_INTEGER or body_limit % 1 ~= 0 then
			return nil, "native HTTP response body limit is invalid"
		end
	end
	local output_target = rawget(options, "output_target")
	if output_target ~= nil then
		local limit = rawget(options, "max_download_bytes")
		if not OutputTarget.valid(output_target) or body ~= nil or options.method ~= "GET"
			or options.buffered ~= false or options.output_path ~= nil
			or options.etag_compare ~= nil or options.etag_save ~= nil or follow_redirects
			or type(limit) ~= "number" or limit ~= limit or limit <= 0
			or limit % 1 ~= 0 or limit > MAX_SAFE_INTEGER then
			return nil, "native archive output target is invalid"
		end
	end
	if options.resume_from ~= nil and (options.output_path == nil or type(options.resume_from) ~= "number"
		or options.resume_from < 0 or options.resume_from % 1 ~= 0 or options.resume_from > MAX_SAFE_INTEGER) then
		return nil, "native download offset is invalid"
	end
	for _, key in ipairs({ "etag_compare", "etag_save", "etag_expected_url", "etag_expected_value" }) do
		local value = options[key]
		-- These paths become native argv; retain the safe byte-boundary diagnostic.
		if (key == "etag_compare" or key == "etag_save") and type(value) == "string"
			and value:find("\0", 1, true) then
			return nil, "curl conditional file argument cannot contain NUL"
		end
		if value ~= nil and (type(value) ~= "string" or value == "" or value:find("[%z\r\n]")) then
			return nil, "native HTTP conditional options are invalid"
		end
	end
	if (options.etag_expected_url ~= nil or options.etag_expected_value ~= nil) and options.etag_compare == nil then
		return nil, "native HTTP conditional association is invalid"
	end
	if options.etag_affinity ~= nil and type(options.etag_affinity) ~= "boolean" then
		return nil, "native HTTP ETag affinity option is invalid"
	end
	if options.etag_affinity == true and (options.method ~= "GET" or options.buffered ~= true
		or body ~= nil or options.output_path ~= nil or output_target ~= nil or options.etag_save == nil
		or not follow_redirects and options.single_hop_redirect ~= true) then
		return nil, "native HTTP ETag affinity ownership is unavailable"
	end
	local timeout_ms = tonumber(options.timeout_ms) or DEFAULT_TIMEOUT_MS
	if options.prepared_headers ~= nil then
		local prepared = prepared_headers[options.prepared_headers]
		if not prepared or not HeaderSnapshot.matches(headers, prepared.view) then
			return nil, "HTTP prepared headers refused"
		end
	end
	local request_options = {
		prepared_headers = options.prepared_headers,
		protocols = protocols,
		buffered = options.buffered == true,
		max_body_bytes = body_limit,
		method = options.method or "POST",
		failure_log_level = failure_log_level,
		timeout_ms = timeout_ms,
		follow_redirects = follow_redirects == true,
		https_only = options.https_only == true,
		etag_affinity = options.etag_affinity,
		etag_compare = options.etag_compare,
		etag_save = options.etag_save,
		etag_expected_url = options.etag_expected_url, etag_expected_value = options.etag_expected_value,
		output_path = options.output_path,
		output_target = output_target,
		-- Told the bytes an owned archive output received, for its progress (UPD-07)
		on_progress = output_target ~= nil and type(options.on_progress) == "function" and options.on_progress or nil,
		resume_from = output_target ~= nil and OutputTarget.base(output_target) or options.resume_from,
		max_download_bytes = options.max_download_bytes,
		receive_idle_timeout_ms = options.receive_idle_timeout_ms,
		proxy_selection = options.proxy_selection,
		-- The private runtime's curl unless the caller pinned one (settings/engine/preferences/owned_programs.lua).
		curl_executable = options.curl_executable or require("settings.engine.preferences.owned_programs").path("curl"),
		curl_executable_identity = copy_executable_identity(options.curl_executable_identity),
		curl_executable_identity_exact = ExactIdentity.copy(options.curl_executable_identity_exact),
		proxy_metrics_available = options.proxy_metrics_available == true and type(options.curl_executable) == "string",
		-- Only the probed executable's own SPNEGO feature admits proxy-anyauth.
		proxy_negotiate_available = options.proxy_negotiate_available == true and type(options.curl_executable) == "string",
	}
	if options.prepared_headers then
		local conditional = prepared_headers[options.prepared_headers].conditional
		if conditional then
			if conditional.compare ~= options.etag_compare or conditional.save ~= options.etag_save
				or conditional.affinity ~= options.etag_affinity
				or conditional.expected_url ~= options.etag_expected_url or conditional.expected_value ~= options.etag_expected_value then
				return nil, "HTTP prepared conditional validator refused"
			end
			request_options.conditional = conditional
		end
	end
	if options.curl_executable ~= nil and (type(options.curl_executable) ~= "string"
		or options.curl_executable:sub(1, 1) ~= "/" or options.curl_executable:find("[%z\r\n]")) then
		return nil, "native curl executable is invalid"
	end
	if options.curl_executable_identity_exact ~= nil and (not request_options.curl_executable_identity_exact
		or options.curl_executable_identity ~= nil) then return nil, "native curl exact identity is invalid" end
	request_options.proxy_metrics_available = request_options.proxy_metrics_available
		and (request_options.curl_executable_identity ~= nil or request_options.curl_executable_identity_exact ~= nil)
	local selection = request_options.proxy_selection
	if selection ~= nil then
		if type(selection) ~= "table" or (selection.mode ~= "selected" and selection.mode ~= "direct"
			and selection.mode ~= "environment") then return nil, "native proxy selection is invalid" end
		if selection.mode == "selected" and (selection.bypass ~= "environment" or type(selection.proxy) ~= "string" or selection.proxy == ""
			or selection.proxy:find("[%z\r\n]")) then return nil, "native proxy selection is invalid" end
		-- Snapshot private admitted inputs; caller mutation cannot change a child.
		request_options.proxy_selection = { mode = selection.mode, proxy = selection.proxy, capability = selection.capability,
			bypass = selection.bypass }
	end
	if options.single_hop_redirect ~= nil and type(options.single_hop_redirect) ~= "boolean" then
		return nil, "native HTTP redirect options are invalid"
	end
	if options.single_hop_redirect == true then
		local json_bytes, url_bytes = options.single_hop_receipt_bytes, options.single_hop_url_bytes
		local authority = url:match("^[^:]+://([^/?#]*)")
		local streamed_archive = output_target ~= nil and request_options.buffered == false
		if request_options.method ~= "GET" or (not request_options.buffered and not streamed_archive) or body ~= nil
			or request_options.output_path ~= nil
			or (options.etag_compare ~= nil or options.etag_save ~= nil) and request_options.conditional == nil
			or request_options.proxy_selection == nil or not authority or authority:find("@", 1, true)
			or type(json_bytes) ~= "number" or json_bytes < 1 or json_bytes > MAX_DIAGNOSTIC_BYTES or json_bytes % 1 ~= 0
			or type(url_bytes) ~= "number" or url_bytes < 1 or url_bytes > MAX_DIAGNOSTIC_BYTES or url_bytes % 1 ~= 0
			or RedirectReceipt.allowance(json_bytes, url_bytes) + NATIVE_TRAILER_BYTES > MAX_DIAGNOSTIC_BYTES then
			return nil, "native HTTP redirect options are invalid"
		end
		request_options.single_hop_redirect = true
		request_options.single_hop_receipt_bytes, request_options.single_hop_url_bytes = json_bytes, url_bytes
		request_options.follow_redirects = false
	end
	return request_options
end

--- Refuses metadata before the managed owner starts any native child.
--- @param url string
--- @param headers table
--- @param body string|nil
--- @param options table
--- @return boolean
--- @return string|nil
--- @return table|nil Prepared private header token.
--- @return table|nil Detached admitted header view.
--- @return boolean|nil Canonical native-follow permission.
function M.preflight(url, headers, body, options)
	local normalized, err = admit_metadata(url, headers, body, options)
	if not normalized then return false, err end
	local captured, rows, view = pcall(HeaderSnapshot.capture, headers, HeaderPolicy.validate)
	if not captured then return false, "curl configuration refused" end
	-- Caller keys may be converted exactly once during capture. The detached
	-- admitted string inventory, rather than the original key types, decides
	-- whether the actual wire headers may follow in the legacy native mode.
	if normalized.follow_redirects then
		local allowed, follow_error = RedirectPolicy.allows_native_follow(view)
		if allowed == nil then return false, follow_error end
		normalized.follow_redirects = allowed
	end
	local token = {}
	local conditional
	if normalized.method == "GET" and normalized.buffered and (normalized.etag_compare ~= nil or normalized.etag_save ~= nil) then
		conditional = { compare = normalized.etag_compare, save = normalized.etag_save, affinity = normalized.etag_affinity,
			expected_url = normalized.etag_expected_url, expected_value = normalized.etag_expected_value, loaded = false }
	end
	prepared_headers[token] = { rows = rows, view = view, conditional = conditional }
	normalized.conditional = conditional
	normalized.prepared_headers = token
	local composed, argv = pcall(curl_args, url, view, body, normalized)
	if not composed then return false, "curl configuration refused" end
	local refused = ShellRunner.validate_spawn_args(normalized.curl_executable, argv)
	if refused ~= "" then return false, "curl argument vector refused: " .. refused end
	return true, nil, token, HeaderSnapshot.copy(view), normalized.follow_redirects
end

--- Rebinds an admitted snapshot after canonical redirect field removal.
--- @param token table Genuine private header capability.
--- @param headers table Detached string subset.
--- @return table|nil New private capability; no caller values are evaluated.
function M.rebind_prepared_headers(token, headers)
	local prepared = prepared_headers[token]
	if not prepared then return nil end
	local rows, view = HeaderSnapshot.subset(prepared.rows, prepared.view, headers)
	if not rows then return nil end
	local rebound = {}
	prepared_headers[rebound] = { rows = rows, view = view, conditional = prepared.conditional }
	return rebound
end

--- Starts one asynchronous curl process.
--- @param url string
--- @param headers table
--- @param body string
--- @param options table
--- @param on_chunk function|nil
--- @param on_done function
--- @return boolean
local function start_request(url, headers, body, options, on_chunk, on_done, operation, authorized)
	local request
	local function reject(message)
		local result = { ok = false, status = 0, body = "", error = message }
		if request then finish(request, result); return false end
		if operation then operation._settled = true end
		if type(on_done) == "function" then
			local ok, err = pcall(on_done, result)
			if not ok then Logger.error(LOG, "HTTP rejection callback raised: %s.", ErrorDescription.describe(err)) end
		end
		return false
	end
	local function new_request(owner)
		return {
			owner = owner,
			operation = operation,
			authorized = authorized,
			body_owner = body ~= nil,
			handles = {},
			spawned = false,
			buffered = options.buffered == true,
			on_chunk = on_chunk,
			on_done = on_done,
			stdout_text = "",
			stderr_text = "",
			stderr_tail = "",
			error_body_text = "",
			error_body_truncated = false,
			stdout_eof = false,
			stderr_eof = false,
			exited = false,
			terminal = false,
			-- A 304 answers a request that carried a validator: the caller reuses
			-- its cached copy (layouts catalogue.resolve_index), so it is no error.
			caller_validator = type(headers) == "table" and has_validator_header(headers),
		}
	end
	if authorized then
		local owner = request_owner(options.owner)
		-- Reserve before the first caller capability or metadata callback. A
		-- refused successor never invokes another operation's source capability.
		if _owned[owner] then operation._settled = true; return false end
		request = new_request(owner)
		operation._request = request
		_owned[owner] = operation
		if not owned_authorized(request) then
			finish(request, { ok = false, status = 0, body = "", error = "request authorization withdrawn" }, true)
			return false
		end
	end
	local request_options, admission_error = admit_metadata(url, headers, body, options)
	if not request_options then return reject(admission_error) end
	local timeout_ms = request_options.timeout_ms
	-- The new descriptor-bearing representation requires the physical native
	-- operation used by the managed wrapper. Legacy boolean ports are unchanged.
	if request_options.single_hop_redirect and not operation then
		return reject("owned curl redirect observation unavailable")
	end
	if (request_options.curl_executable_identity_exact or request_options.output_target) and not operation then
		return reject("owned curl exact identity observation unavailable")
	end
	-- Metadata refusal is transactional too: an invalid replacement must not
	-- retire a valid owner or leave timers/pipes behind after composition raises.
	local owner = request_owner(options.owner)
	local predecessor = _active[owner]
	local composed, argv, config
	if not operation or (predecessor and not predecessor.operation) then
		if request_options.curl_executable_identity_exact then
			-- Transactional early composition must remain free of descriptor I/O.
			-- Rebuild after the exact operation is registered and observed below.
			local requested = request_options.proxy_metrics_available
			request_options.proxy_metrics_available = false
			composed, argv, config = pcall(curl_args, url, headers, body, request_options)
			request_options.proxy_metrics_available = requested
		else
			admit_curl_metrics(request_options)
			composed, argv, config = pcall(curl_args, url, headers, body, request_options)
		end
		if not composed then
			Logger.error(LOG, "Cannot compose curl configuration; request refused.")
			return reject("curl configuration refused")
		end
		local argv_refusal = ShellRunner.validate_spawn_args(request_options.curl_executable, argv)
		if argv_refusal ~= "" then return reject("curl argument vector refused: " .. argv_refusal) end
	end
	if _owned[owner] and _owned[owner] ~= operation then return reject("previous request cleanup pending") end
	if _active[owner] and not M.cancel(owner) then
		return reject("previous request cancellation failed")
	end
	if authorized and _owned[owner] ~= operation then return reject("previous request cleanup pending") end
	if not luv or type(luv.spawn) ~= "function" then
		return reject("asynchronous HTTP unavailable")
	end

	request = request or new_request(owner)
	request.max_body_bytes = request_options.max_body_bytes
	request.failure_log_level = request_options.failure_log_level
	request.proxy_selection = request_options.proxy_selection
	request.proxy_metrics_available = request_options.proxy_metrics_available
	request.single_hop_redirect = request_options.single_hop_redirect
	request.resumed = (request_options.resume_from or 0) > 0
	request.single_hop_receipt_bytes = request_options.single_hop_receipt_bytes
	request.single_hop_url_bytes = request_options.single_hop_url_bytes
	request.conditional, request.url, request.follow_redirects = request_options.conditional, url, request_options.follow_redirects
	request.etag_headers, request.etag_headers_eof = "", request.conditional == nil
	local handles_ok
	if operation or request.body_owner then
		if operation then operation._request = request; _owned[owner] = operation end
		-- Capture each allocation immediately: a later constructor throw must not
		-- discard earlier handles or turn cleanup debt into a settled refusal.
		handles_ok = pcall(function()
			for _, field in ipairs({ "stdin", "stdout", "stderr", "timer" }) do
				local handle
				if field == "timer" then handle = luv.new_timer() else handle = luv.new_pipe(false) end
				if not handle then error("native handle allocation refused") end
				request[field] = handle
				request.handles[handle] = { state = "open" }
			end
		end)
	else
		local stdin, stdout, stderr, timer
		handles_ok, stdin, stdout, stderr, timer = pcall(function()
			return luv.new_pipe(false), luv.new_pipe(false), luv.new_pipe(false), luv.new_timer()
		end)
		request.stdin, request.stdout, request.stderr, request.timer = stdin, stdout, stderr, timer
	end
	if not handles_ok or not request.stdin or not request.stdout or not request.stderr or not request.timer then
		finish(request, { ok = false, status = 0, body = "", error = "libuv handle allocation failed" })
		return false
	end
	if request_options.output_target then
		request.output_bytes, request.max_download_bytes = request_options.resume_from or 0, request_options.max_download_bytes
		request.on_progress = request_options.on_progress
		if not bind_output_target(request, request_options.output_target) then
			finish(request, { ok = false, status = 0, body = "", error = "archive output binding refused" })
			return false
		end
	end
	if body ~= nil then
		local body_ok = pcall(function()
			request.body_pipe = luv.new_pipe(false)
			if not request.body_pipe then error("native body handle allocation refused") end
			request.handles[request.body_pipe] = { state = "open" }
			request.body_reader = luv.new_pipe(false)
			if not request.body_reader then error("native body reader allocation refused") end
			request.handles[request.body_reader] = { state = "open" }
			local pair = BodyPipe.allocate(luv)
			if not pair then error("native body pipe allocation refused") end
			request.body_readfd, request.body_writefd = pair.read, pair.write
			if type(pair.read) ~= "number" or type(pair.write) ~= "number" then error("invalid native body pipe") end
			for _, field in ipairs({ "body_readfd", "body_writefd" }) do
				local stat = assert(luv.fs_fstat(request[field]))
				request[field .. "_identity"] = { dev = stat.dev, ino = stat.ino, type = stat.type }
			end
			-- A spawn-created luv channel is a socketpair, which curl cannot reopen
			-- through /dev/fd. Inherit a real anonymous pipe's read descriptor.
			local accepted, err = luv.pipe_open(request.body_reader, pair.read)
			if accepted == nil or accepted == false or err ~= nil then error("native body reader attachment refused") end
			request.body_readfd = nil -- The reader handle now owns this descriptor.
			accepted, err = luv.pipe_open(request.body_pipe, pair.write)
			if accepted == nil or accepted == false or err ~= nil then error("native body pipe attachment refused") end
			request.body_writefd = nil -- The tracked handle now owns this descriptor.
		end)
		if not body_ok then
			finish(request, { ok = false, status = 0, body = "", error = "libuv handle allocation failed" })
			return false
		end
	end

	if request.conditional then
		local allocated = pcall(function()
			for _, field in ipairs({ "etag_reader", "etag_writer" }) do
				request[field] = assert(luv.new_pipe(false))
				request.handles[request[field]] = { state = "open" }
			end
			local pair = assert(BodyPipe.allocate(luv))
			request.etag_readfd, request.etag_writefd = pair.read, pair.write
			for _, field in ipairs({ "etag_readfd", "etag_writefd" }) do
				local stat = assert(luv.fs_fstat(request[field]))
				request[field .. "_identity"] = { dev = stat.dev, ino = stat.ino, type = stat.type }
			end
			local accepted, error_code = luv.pipe_open(request.etag_reader, pair.read)
			assert(accepted ~= nil and accepted ~= false and error_code == nil)
			request.etag_readfd = nil
			accepted, error_code = luv.pipe_open(request.etag_writer, pair.write)
			assert(accepted ~= nil and accepted ~= false and error_code == nil)
			request.etag_writefd = nil
		end)
		if not allocated then finish(request, { ok = false, status = 0, body = "", error = "conditional header pipe allocation refused" }); return false end
	end
	local timer_ok, timer_result = pcall(NativeTimer.start, luv, request.timer, math.ceil(timeout_ms), 0, function()
		if request.terminal then return end
		terminate_group(request)
		finish(request, { ok = false, status = 0, body = "", error = "timeout" })
	end)
	if not timer_ok or timer_result == false or timer_result == nil then
		finish(request, { ok = false, status = 0, body = "", error = "timeout activation failed" })
		return false
	end

	if request.conditional then
		local conditional = request.conditional
		if not conditional.loaded then
			local bytes = ""
			if conditional.compare then bytes = read_etag(request, conditional.compare, true) end
			if bytes == nil or request.terminal then
				finish(request, { ok = false, status = 0, body = "", error = "conditional validator snapshot refused" }); return false
			end
			local value = bytes:gsub("[\r\n]", "")
			if value == "" then value = '""' end
			if HeaderPolicy.validate("If-None-Match", value) ~= true
				or conditional.expected_value ~= nil and conditional.expected_value ~= value then
				finish(request, { ok = false, status = 0, body = "", error = "conditional validator association changed" }); return false
			end
			conditional.value, conditional.loaded = value, true
		end
		if conditional.compare and (conditional.expected_url == nil or conditional.expected_url == url) then
			request_options.sent_validator, request.sent_validator = conditional.value, conditional.value
		end
		composed = nil -- The only actual wire composition follows owned snapshot admission.
	end
	if request_options.curl_executable_identity_exact then
		local requested = request_options.proxy_metrics_available
		request_options.proxy_metrics_available = false
		if requested then
			request.observing_identity = true
			local observed, actual = pcall(function()
				local identity_owner = ExactIdentity.new(luv, function(message) Logger.error(LOG, "%s", message) end)
				request.identity_owner = identity_owner -- Registered before the first open.
				local registered, registration_error, registration_status = identity_owner:on_settled(function() settle_owned(request) end)
				if registered ~= true or registration_error ~= nil or registration_status ~= nil then
					error("Exact image settlement registration refused.")
				end
				return identity_owner:observe_planned(request_options.curl_executable)
			end)
			request.observing_identity = false -- Finally, even after constructor/observer refusal.
			local identity_owner = request.identity_owner
			if not observed then
				if identity_owner then identity_owner:cancel() end
				finish(request, { ok = false, status = 0, body = "", error = "curl exact identity observation failed" })
				return false
			end
			if request.terminal or operation._cancelled then settle_owned(request); return false end
			if not identity_owner:is_settled() then
				finish(request, { ok = false, status = 0, body = "", error = "curl exact identity retirement unavailable" })
				return false
			end
			request_options.proxy_metrics_available = ExactIdentity.equal(actual, request_options.curl_executable_identity_exact)
		end
		-- Even a regular predecessor's already-admitted argv cannot reuse an
		-- unobserved exact feature. Compose once more from the current FD receipt.
		composed = nil
	end

	-- First owned requests retain late construction and its physical close debt.
	-- Replacements of regular owners reuse metadata admitted before cancellation.
	if operation and not composed then
		local built
		if not request_options.curl_executable_identity_exact then admit_curl_metrics(request_options) end
		request.proxy_metrics_available = request_options.proxy_metrics_available
		built, argv, config = pcall(curl_args, url, headers, body, request_options)
		if not built then
			finish(request, { ok = false, status = 0, body = "", error = "curl request construction failed" })
			return false
		end
		local owned_refusal = ShellRunner.validate_spawn_args(request_options.curl_executable, argv)
		if owned_refusal ~= "" then
			finish(request, { ok = false, status = 0, body = "", error = "curl argument vector refused: " .. owned_refusal })
			return false
		end
	end
	-- This is the last admission after credential/config/native setup callbacks;
	-- the following call is the only physical dispatch point.
	if operation and not owned_authorized(request) then
		finish(request, { ok = false, status = 0, body = "", error = "request authorization withdrawn" }, true)
		return false
	end
	if request.output_target and (not OutputTarget.resume_admit(request.output_target, operation, function()
		return owned_authorized(request) and not request.terminal and not operation._cancelled
			and _owned[owner] == operation
	end) or request.terminal or operation._cancelled or _owned[owner] ~= operation) then
		finish(request, { ok = false, status = 0, body = "", error = "archive output authorization withdrawn" }, true)
		return false
	end
	local spawn_ok, process, pid, spawn_error = pcall(luv.spawn, request_options.curl_executable, {
		args = argv,
		stdio = { request.stdin, request.stdout, request.stderr, request.body_reader, request.etag_writer },
		detached = true,
	}, function(code, signal)
		request.exited = true
		request.exit_code = LibuvExit.status(code, signal)
		request.exit_signal = signal
		maybe_complete(request)
		close_process(request)
		if request.operation and request.operation._body_cleanup then retry_owned_cleanup(request)
		else settle_owned(request) end
	end)
	if not spawn_ok or not process or not pid then
		finish(request, {
			ok = false, status = 0, body = "",
			error = "curl spawn failed: " .. tostring(spawn_error or pid or process),
		})
		return false
	end
	request.process = process
	request.pid = pid
	request.spawned = true
	if operation or request.body_owner then request.handles[process] = { state = "open" } end
	-- The child inherited its own fd3. Retaining the parent's reader would hide
	-- a child exit from the writer; release it before asynchronous body delivery.
	if request.body_reader and not close_handle(request.body_reader, request) then
		terminate_group(request)
		finish(request, { ok = false, status = 0, body = "", error = "curl body pipe retirement failed" })
		return false
	end
	request.body_reader = nil
	if request.etag_writer then
		if not close_handle(request.etag_writer, request) then
			terminate_group(request); finish(request, { ok = false, status = 0, body = "", error = "conditional header writer retirement refused" }); return false
		end
		request.etag_writer = nil
	end
	if request.etag_reader then
		local reading, accepted = pcall(luv.read_start, request.etag_reader, function(error_code, bytes)
			if request.terminal then return end
			if error_code or bytes ~= nil and (type(bytes) ~= "string" or #bytes > MAX_DIAGNOSTIC_BYTES - #request.etag_headers) then
				terminate_group(request); finish(request, { ok = false, status = 0, body = "", error = "conditional response headers refused" })
			elseif bytes == nil then request.etag_headers_eof = true; maybe_complete(request)
			else request.etag_headers = request.etag_headers .. bytes end
		end)
		if not reading or accepted == false or accepted == nil then
			terminate_group(request); finish(request, { ok = false, status = 0, body = "", error = "conditional header reader activation refused" }); return false
		end
	end

	local write_ok, write_result = pcall(luv.write, request.stdin, config, function(write_err)
		if write_err and not request.terminal then
			terminate_group(request)
			finish(request, { ok = false, status = 0, body = "", error = "curl config write failed: " .. tostring(write_err) })
			return
		end
		close_stream(request, "stdin")
	end)
	if not write_ok or write_result == false or write_result == nil then
		terminate_group(request)
		finish(request, { ok = false, status = 0, body = "", error = "curl config write failed" })
		return false
	end

	local stdout_callback = function(err, chunk)
		if request.terminal then return end
		if err then
			terminate_group(request)
			finish(request, { ok = false, status = 0, body = "", error = tostring(err) })
		elseif chunk == nil then
			request.stdout_eof = true
			if request.output_sink then request.output_sink:eof() end
			maybe_complete(request)
		elseif request.output_sink then
			if type(chunk) ~= "string" or #chunk > request.max_download_bytes - request.output_bytes then
				terminate_group(request)
				finish(request, { ok = false, status = 0, body = "", error = "archive output exceeds limit" })
				return
			end
			request.output_bytes = request.output_bytes + #chunk
			if not request.output_sink:consume(chunk) then
				terminate_group(request)
				finish(request, { ok = false, status = 0, body = "", error = "archive output refused",
					failure_receipt = request.output_sink:failure() })
			elseif request.on_progress then
				local ok, progress_err = pcall(request.on_progress, request.output_bytes)
				if not ok then Logger.error(LOG, "HTTP progress callback raised: %s.", ErrorDescription.describe(progress_err)) end
			end
		elseif request.buffered then
			request.stdout_text = request.stdout_text .. chunk
			if request.max_body_bytes
				and #request.stdout_text > request.max_body_bytes + #STATUS_MARKER + 16 then
				terminate_group(request)
				finish(request, {
					ok = false, status = 0, body = "", error = "response body exceeds limit",
				})
			end
		else
			-- Status is known only at curl completion. Keep a bounded body prefix
			-- for refused HTTP receipts independently of the caller's parser.
			local remaining = MAX_DIAGNOSTIC_BYTES - #request.error_body_text
			-- A prefix can itself be valid JSON while discarded trailing bytes
			-- invalidate the complete response. Never publish it as evidence.
			if #chunk > remaining then request.error_body_truncated = true end
			if remaining > 0 then request.error_body_text = request.error_body_text .. chunk:sub(1, remaining) end
			if request.operation and not request.operation._body_cleanup
				and not owned_authorized(request) then
				finish(request, { ok = false, status = 0, body = "", error = "request authorization withdrawn" }, true)
				return
			end
			if type(request.on_chunk) == "function" then
				local ok, callback_err = pcall(request.on_chunk, chunk)
				if not ok then Logger.error(LOG, "HTTP chunk callback raised: %s.", ErrorDescription.describe(callback_err)) end
			end
		end
	end
	if request.output_input then request.output_input:set_read_callback(stdout_callback) end
	local stdout_ok, stdout_result = pcall(luv.read_start, request.stdout, stdout_callback)
	local stderr_ok, stderr_result = pcall(luv.read_start, request.stderr, function(err, chunk)
		if request.terminal then return end
		if err then
			terminate_group(request)
			finish(request, { ok = false, status = 0, body = "", error = tostring(err) })
		elseif chunk == nil then
			request.stderr_eof = true
			maybe_complete(request)
		else
			-- Preserve the receipt's final bytes even when preceding diagnostics
			-- exhaust their budget; stderr can split at every marker boundary.
			local allowance = request.proxy_selection and NATIVE_TRAILER_BYTES or (#STATUS_MARKER + 16)
			if request.single_hop_redirect then
				allowance = allowance + RedirectReceipt.allowance(request.single_hop_receipt_bytes, request.single_hop_url_bytes)
			end
			request.stderr_tail = (request.stderr_tail .. chunk):sub(-allowance)
			local remaining = MAX_DIAGNOSTIC_BYTES - #request.stderr_text
			if remaining > 0 then request.stderr_text = request.stderr_text .. chunk:sub(1, remaining) end
		end
	end)
	if not stdout_ok or stdout_result == false or stdout_result == nil
		or not stderr_ok or stderr_result == false or stderr_result == nil then
		terminate_group(request)
		finish(request, { ok = false, status = 0, body = "", error = "pipe activation failed" })
		return false
	end
	if request.body_pipe then
		local body_ok, body_result = pcall(luv.write, request.body_pipe, body, function(write_err)
			if write_err and not request.terminal then
				terminate_group(request)
				finish(request, { ok = false, status = 0, body = "", error = "curl body write failed" })
				return
			end
			close_stream(request, "body_pipe")
		end)
		if not body_ok or body_result == false or body_result == nil then
			terminate_group(request)
			finish(request, { ok = false, status = 0, body = "", error = "curl body write failed" })
			return false
		end
	end

	-- Native seams can complete or cancel synchronously during stream/body
	-- activation. Never republish that retired strong owner as logical activity.
	if operation and not operation._body_cleanup and (request.terminal
		or operation._cancelled or operation._settled or _owned[owner] ~= operation) then
		if not request.terminal then
			finish(request, { ok = false, status = 0, body = "", error = "cancelled" }, true)
		end
		return false
	end
	_active[owner] = request
	Logger.debug(LOG, "HTTP request dispatched asynchronously (owner=%s, pid=%d).", owner, pid)
	return true
end


-- =========================================
-- =========================================
-- ======= 4/ Adapter Methods ==============
-- =========================================
-- =========================================

--- Sends a buffered HTTP POST required by the shared HttpClient port.
--- @param url string
--- @param headers table
--- @param body string
--- @param callback function
--- @param options table|nil { timeout_ms?, owner?, max_body_bytes? }
function M.post(url, headers, body, callback, options)
	local request_options = {}
	if type(options) == "table" then
		for key, value in pairs(options) do request_options[key] = value end
	end
	request_options.buffered = true
	request_options.method = "POST"
	return start_request(url, type(headers) == "table" and headers or {},
		type(body) == "string" and body or "", request_options, nil, callback)
end

--- Sends a bounded buffered HTTP GET without blocking the event loop.
--- @param url string
--- @param headers table
--- @param options table|nil { timeout_ms?, max_body_bytes?, owner?, follow_redirects?, https_only?, etag_compare?, etag_save? }
--- @param callback function
--- @return boolean Whether the asynchronous request was dispatched.
function M.get(url, headers, options, callback)
	local request_options = {}
	if type(options) == "table" then
		for key, value in pairs(options) do request_options[key] = value end
	end
	request_options.buffered = true
	request_options.method = "GET"
	return start_request(url, type(headers) == "table" and headers or {}, nil,
		request_options, nil, callback)
end

--- Starts a buffered GET with retained physical cleanup ownership.
--- The existing get/cancel booleans remain logical dispatch/signal receipts.
--- This optional operation supplies the stronger contract needed by discovery:
--- cancellation fences delivery immediately, while successors wait for actual
--- process exit and all owned native handle close callbacks.
--- @param url string
--- @param headers table
--- @param options table|nil { authorized?: function }
--- @param callback function
--- @return table Operation { started, cancel, is_settled, on_settled }.
local function owned_request(url, headers, body, options, on_chunk, on_done, method, buffered)
	-- Capture source admission before any option/header metatable callback.
	local authorized
	if type(options) == "table" then authorized = rawget(options, "authorized") end
	local logical_api = type(options) == "table" and rawget(options, "owned_api") == false
	local operation = { started = false, _settled = false, _cancelled = false, _listeners = {},
		_on_terminal = type(options) == "table" and rawget(options, "on_native_terminal") or nil }
	function operation:is_settled() return self._settled end
	function operation:on_settled(listener)
		if type(listener) ~= "function" then return false end
		if self._settled then
			local ok, err = pcall(listener)
			if not ok then Logger.error(LOG, "Owned HTTP settlement callback raised: %s.", ErrorDescription.describe(err)) end
		else
			self._listeners[#self._listeners + 1] = listener
		end
		return true
	end
	function operation:request_cancel()
		-- Owned intent fences delivery even when the native signal is refused.
		if not logical_api then self._cancelled = true end
		if self._settled then return true end
		local request = self._request
		if not request then return false end
		request.cleanup_intent = true
		-- A reaped leader can leave group descendants holding captured pipes.
		if request.spawned and (not request.terminal or not request.exited)
			and not terminate_group(request) then return false end
		self._cancelled = true
		if not request.terminal then
			finish(request, { ok = false, status = 0, body = "", error = "cancelled" }, true)
		else
			if request.output_sink then request.output_sink:stop(true) end
			retry_owned_cleanup(request)
		end
		-- A refused construction owns its exact anonymous-pipe descriptors even
		-- when cancellation intent is accepted. Return the native retirement
		-- refusal, never claim descriptor closure from logical revocation.
		if request.terminal and not request.spawned
			and (request.body_readfd ~= nil or request.body_writefd ~= nil) then
			return false, "body-descriptor-retirement-pending"
		end
		return true
	end
	function operation:cancel()
		self:request_cancel()
		return self._settled
	end

	local request_options = {}
	if type(options) == "table" then
		for key, value in next, options do request_options[key] = value end
	end
	if authorized ~= nil and type(authorized) ~= "function" then
		operation._settled = true
		return operation
	end
	if buffered ~= nil then request_options.buffered = buffered end
	if method ~= nil then request_options.method = method end
	-- A streaming owner without an optional source still reserves before caller
	-- metadata and brackets chunk delivery with its exact retained operation.
	if (request_options.method == "POST" or request_options.output_target ~= nil) and authorized == nil then
		authorized = function() return true end
	end
	if authorized then
		local ok, started = pcall(start_request, url, type(headers) == "table" and headers or {}, body,
			request_options, on_chunk, on_done, operation, authorized)
		if not ok then
			if operation._request then
				finish(operation._request, { ok = false, status = 0, body = "", error = "owned request admission failed" })
			else
				operation._settled = true
			end
		else
			operation.started = started
		end
	else
		operation.started = start_request(url, type(headers) == "table" and headers or {}, body,
			request_options, on_chunk, on_done, operation)
	end
	return operation
end

--- Starts a buffered GET with the existing exact physical cleanup contract.
--- @param url string
--- @param headers table
--- @param options table|nil Optional captured source admission.
--- @param callback function
--- @return table Retained operation { started, cancel, is_settled, on_settled }.
function M.get_owned(url, headers, options, callback)
	return owned_request(url, headers, nil, options, nil, callback, "GET", true)
end

--- Dispatches one native transaction for the private managed coordinator.
--- @param url string
--- @param headers table
--- @param body string|nil
--- @param options table
--- @param on_chunk function|nil
--- @param on_done function
--- @return table
function M.dispatch_owned(url, headers, body, options, on_chunk, on_done)
	local invalid
	if type(options) ~= "table" then invalid = "native HTTP options are invalid"
	elseif type(headers) ~= "table" then invalid = "native HTTP headers are invalid"
	elseif body ~= nil and type(body) ~= "string" then invalid = "native HTTP body is invalid" end
	if invalid then
		local operation = { started = false }
		function operation:is_settled() return true end
		function operation:cancel() return true end
		function operation:request_cancel() return true end
		function operation:on_settled(listener)
			if type(listener) ~= "function" then return false end
			local observed = pcall(listener)
			if not observed then Logger.error(LOG, "Owned HTTP refusal observer raised.") end
			return true
		end
		if type(on_done) == "function" then
			local observed = pcall(on_done, { ok = false, status = 0, body = "", error = invalid })
			if not observed then Logger.error(LOG, "Owned HTTP refusal callback raised.") end
		end
		return operation
	end
	return owned_request(url, headers, body, options, on_chunk, on_done)
end

--- Streams a POST while retaining exact body FD/process/group/close ownership.
--- Chunks require literal current source admission; terminal delivery additionally
--- requires actual group absence and every acquired descriptor/handle close ACK.
--- @param url string
--- @param headers table
--- @param body string
--- @param options table|nil Optional captured authorized function.
--- @param on_chunk function
--- @param on_done function
--- @return table Retained operation { started, cancel, is_settled, on_settled }.
function M.post_stream_owned(url, headers, body, options, on_chunk, on_done)
	return owned_request(url, headers, type(body) == "string" and body or "", options,
		on_chunk, on_done, "POST", false)
end

--- Downloads one response body directly to a caller-owned temporary file.
--- @param url string
--- @param headers table
--- @param destination string Absolute destination path.
--- @param options table|nil { timeout_ms?, max_download_bytes?, owner?, https_only? }
--- @param callback function
--- @return boolean Whether the asynchronous request was dispatched.
function M.download(url, headers, destination, options, callback)
	if type(destination) ~= "string" or destination:sub(1, 1) ~= "/" then
		if type(callback) == "function" then
			callback({ ok = false, status = 0, body = "", error = "invalid download path" })
		end
		return false
	end
	local request_options = {}
	if type(options) == "table" then
		for key, value in pairs(options) do request_options[key] = value end
	end
	request_options.buffered = true
	request_options.method = "GET"
	request_options.follow_redirects = true
	request_options.output_path = destination
	return start_request(url, type(headers) == "table" and headers or {}, nil,
		request_options, nil, callback)
end

--- Sends a streaming HTTP POST without blocking the event loop.
--- @param url string
--- @param headers table
--- @param body string
--- @param options table { timeout_ms? }
--- @param on_chunk function Called with raw response chunks.
--- @param on_done function Called once with the result envelope.
--- @return boolean Whether the asynchronous request was dispatched.
function M.postStream(url, headers, body, options, on_chunk, on_done)
	local request_options = {}
	if type(options) == "table" then
		for key, value in pairs(options) do request_options[key] = value end
	end
	request_options.method = "POST"
	return start_request(url, type(headers) == "table" and headers or {},
		type(body) == "string" and body or "", request_options,
		on_chunk, on_done)
end

--- Cancels the active request without invoking the port callback.
--- @param owner string|nil Request owner; defaults to the canonical port owner.
--- @return boolean Whether the owned process group accepted termination.
function M.cancel(owner)
	local key = request_owner(owner)
	if not _active[key] then
		local operation = _owned[key]
		if operation and operation._request and operation._request.identity_owner then return operation:cancel() end
		if not operation or not operation._body_cleanup then return true end
		operation._cancelled = true
		local retained = operation._request
		if retained.spawned and not retained.exited and not terminate_group(retained) then return false end
		retry_owned_cleanup(retained)
		return operation._settled
	end
	local request = _active[key]
	if not terminate_group(request) then
		Logger.error(LOG, "HTTP cancellation failed for pid=%s; ownership retained.",
			tostring(request.pid))
		return false
	end
	finish(request, { ok = false, status = 0, body = "", error = "cancelled" }, true)
	return true
end

--- Returns true while a request owns a live curl process.
--- @param owner string|nil Request owner; defaults to the canonical port owner.
--- @return boolean
function M.isActive(owner)
	local key = request_owner(owner)
	local operation = _owned[key]
	local request = operation and operation._request
	if request and request.identity_owner and not request.identity_owner:is_settled() then return true end
	return _active[key] ~= nil
end

return M
