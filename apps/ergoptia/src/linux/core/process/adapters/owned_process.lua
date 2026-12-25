--- core/process/adapters/owned_process.lua

--- ==============================================================================
--- MODULE: Owned Native Process Operation (Linux)
--- DESCRIPTION:
--- Retains a referenced libuv process group, bounded output and every allocated
--- native handle until actual process exit, group absence and close callbacks.
--- A cancellation signal fences delivery without manufacturing settlement.
--- ==============================================================================

local M = {}
local Errors = require("diagnostics.engine.adapter_errors")
local Logger = require("core.logger.engine.shim")
local Exit = require("core.lifecycle.engine.shutdown.libuv_exit")
local Group = require("core.lifecycle.engine.libuv_process_group")
local Admission = require("core.process.engine.owned_process_admission")
local NativeTimer = require("core.timing.engine.native_timer")
local Defaults = require("ai.engine.policy.process_limits").defaults()
local SystemCommands = require("core.process.engine.system_commands")
local available, native = pcall(require, "luv")
if not available then native = nil end

local LOG = "core.process.adapters.owned_process"
local DEFAULT_MAX_OUTPUT_BYTES = Defaults.max_output_bytes
local GROUP_RECHECK_MS = Defaults.group_recheck_ms
local owners = {}





-- ======================================
-- ======================================
-- ======= 1/ Native Receipts ===========
-- ======================================
-- ======================================

local accepted, authorized, stdin_settled = Admission.accepted, Admission.authorized, Admission.stdin_settled

--- Publishes the result only after every physically owned resource settles. The
--- cleanup timer closes last, once the child and its group are gone, so closed
--- handles are the proof of both.
--- @param request table
local function settle(request)
	if request.settled or not stdin_settled(request) then return end
	for _, held in pairs(request.handles) do
		if held.state ~= "closed" then return end
	end
	request.settled = true
	if owners[request.owner] == request.operation then owners[request.owner] = nil end
	local callback_allowed = not request.cancelled
	if callback_allowed and request.options.authorized then
		local ok, value = pcall(request.options.authorized)
		callback_allowed = ok and value == true
	end
	if callback_allowed then
		local ok = pcall(request.callback, request.operation.result)
		if not ok then Logger.error(LOG, "Owned process completion callback failed.") end
	end
	for _, listener in ipairs(request.listeners) do
		local ok = pcall(listener)
		if not ok then Logger.error(LOG, "Owned process settlement callback failed.") end
	end
end

--- Captures one newly allocated native handle before subsequent fallible work.
--- @param request table
--- @param handle any
--- @param kind string
--- @return boolean
local function own_handle(request, handle, kind)
	if type(handle) ~= "userdata" and type(handle) ~= "table" then return false end
	request.handles[kind] = { handle = handle, state = "open" }
	return true
end

--- Whether libuv says a handle is closing; nil when it cannot say.
--- @param handle any
--- @return any
local function is_closing(handle)
	local ok, closing = pcall(native.is_closing, handle)
	if ok then return closing end
	return nil
end

--- Stops and closes a handle, retaining refusal until its own close callback.
--- @param request table
--- @param kind string
local function close_handle(request, kind)
	local held = request.handles[kind]
	if not held or held.state ~= "open" then return end
	if kind == "stdin" then
		local called, ready = pcall(request.stdin_owner.can_close, request.stdin_owner.source)
		if not called or ready ~= true then return end
	end
	if held.stop then
		if not accepted(native[held.stop], held.handle) then
			request.operation.cleanup_error = "native handle stop refused"
			return
		end
		held.stop = nil
	end
	if is_closing(held.handle) ~= false then
		request.operation.cleanup_error = "native handle close ownership refused"
		return
	end
	held.state = "closing"
	-- A rejected call is never admitted: its callback has no authority, then or
	-- during a later attempt.
	local attempt = {}
	local function acknowledge()
		attempt.seen = true
		if not attempt.admitted then return end
		held.state = "closed"
		settle(request)
	end
	local called, receipt, err = pcall(native.close, held.handle, acknowledge)
	-- libuv close returns no value. Require its independent native transition
	-- from the pre-call open state; a malformed nil port cannot invent admission.
	if not called or err ~= nil
		or not (receipt == 0 or receipt == true or receipt == nil and is_closing(held.handle) == true) then
		held.state = "open"
		request.operation.cleanup_error = "native handle close refused"
		return
	end
	attempt.admitted = true
	if attempt.seen then acknowledge() end
end





-- ======================================
-- ======================================
-- ======= 2/ Physical Retirement =======
-- ======================================
-- ======================================

local retry_cleanup

--- Probes native group absence; accepted SIGKILL is never this receipt.
--- @param request table
--- @return boolean
local function group_gone(request)
	if not request.group then return true end
	local ok, absent = Group.signal(native, request.pid, 0)
	if not ok then request.operation.cleanup_error = "native process group probe refused" end
	request.group = not absent
	return absent
end

--- Keeps group cleanup referenced while exit, absence or closure is pending.
--- @param request table
local function watch_cleanup(request)
	local held = request.handles.cleanup
	if held.stop then return end
	held.stop = "timer_stop"
	if not accepted(NativeTimer.start, native, held.handle, GROUP_RECHECK_MS, GROUP_RECHECK_MS, function()
		retry_cleanup(request)
	end) then
		held.stop = nil
		request.operation.cleanup_error = "native cleanup monitor refused"
	end
end

--- Retries only this operation's retained native resources, once it is terminal.
--- @param request table
retry_cleanup = function(request)
	if request.dispatching then return end
	if not group_gone(request) then
		if not request.termination_accepted then
			request.termination_accepted = Group.terminate(native, request.pid)
			if not request.termination_accepted then
				request.operation.cleanup_error = "native process group termination refused"
			end
		end
		watch_cleanup(request)
	end
	for _, kind in ipairs({ "stdin", "timeout", "stdout", "stderr" }) do close_handle(request, kind) end
	if not request.alive then
		close_handle(request, "process")
		if not request.group then close_handle(request, "cleanup") end
	end
	settle(request)
end

--- Fences delivery immediately and defers completion to actual retirement.
--- @param request table
--- @param reason string|nil
local function finish(request, reason)
	if not request.terminal then
		request.terminal = true
		request.operation.result = {
			ok = reason == nil,
			exit_code = request.exit_code or -1,
			stdout = request.text.stdout,
			stderr = request.text.stderr,
			error = reason,
		}
	end
	if request.stdin_owner and not request.stdin_cancelled then
		request.stdin_cancelled = true -- Reserve before private worker reentry.
		pcall(request.stdin_owner.cancel, request.stdin_owner.source)
	end
	retry_cleanup(request)
end

--- Whether the child's input owner, when it has one, failed to feed it.
--- @param request table
--- @return boolean
local function feed_failed(request)
	local input = request.stdin_owner
	if not input then return false end
	local called, result = pcall(input.result, input.source)
	return not called or type(result) ~= "table" or result.ok ~= true
end

--- Takes the request as far as what is known of its child allows: descendants
--- are retired even when they closed both inherited streams, and a normal child
--- completes only after its output streams and its input end.
--- @param request table
local function advance(request)
	if request.dispatching then return end
	if request.terminal then retry_cleanup(request) return end
	if stdin_settled(request) then close_handle(request, "stdin") end
	if request.alive then return end
	close_handle(request, "process")
	if not group_gone(request) then
		finish(request, Errors.PROCESS_GROUP_OUTLIVED_LEADER)
		return
	end
	if not request.stdout_eof or not request.stderr_eof or not stdin_settled(request) then return end
	local reason = request.exit_code ~= 0 and Errors.PROCESS_EXITED_UNSUCCESSFULLY or nil
	if feed_failed(request) then reason = Errors.PROCESS_STDIN_FEED_FAILED end
	finish(request, reason)
end





-- ======================================
-- ======================================
-- ======= 3/ Owned Operation ===========
-- ======================================
-- ======================================

--- The file to start: libuv would search the user's PATH for a bare name.
--- @param executable string An admitted program name or path.
--- @return string|nil path Nil when no trusted copy of the program exists.
local function trusted_program(executable)
	if executable:find("/") then return executable end
	local resolved, path = pcall(SystemCommands.resolve, executable)
	return resolved and path or nil
end

--- Starts a referenced native child and retains its exact cleanup operation.
--- A missing timeout explicitly permits a long-lived child. Group absence can
--- remain pending for unreaped descendant zombies; those remain honest debt.
--- @param executable string An absolute path, or a program name: the trusted
---   resolver finds it, never PATH, and a name it cannot find is ENOENT.
--- @param args table Pure string argument vector.
--- @param options table { owner, timeout_ms?, max_output_bytes?, capture_tail?, capture_output?, authorized?, on_output?, env?, cwd? }.
--- @param callback function Called after physical settlement unless cancelled/stale.
--- @return table operation { started, error, not_found?, spawn_error_code?, cleanup_error, result, cancel, is_running, is_settled, on_settled }.
function M.start(executable, args, options, callback)
	-- ShellRunner uses this owner too. Resolve its pure argv validator only
	-- after both modules have completed initialization, avoiding a require cycle.
	local Shell = require("core.process.adapters.shell_runner")
	options = type(options) == "table" and options or {}
	-- `alive` until the child's exit and `group` until its group's absence are known.
	local request = {
		owner = options.owner, options = options, callback = callback,
		handles = {}, listeners = {}, text = { stdout = "", stderr = "" }, bytes = { stdout = 0, stderr = 0 },
		alive = false, group = false, settled = false, dispatching = true,
	}
	local operation = { started = false }
	request.operation = operation
	function operation:is_settled() return request.settled end
	-- This is observed owned-native lifecycle, not future liveness or HTTP
	-- responder identity. Pending closure debt cannot masquerade as a service.
	local function held_running() return request.alive and not request.terminal end
	function operation:is_running() return held_running() and authorized(request) end
	--- The pid of the running child, which leads its own process group (the
	--- spawn is detached), so a descendant's socket can be told apart from a
	--- foreign one. Nil once the child is no longer held running.
	--- @return number|nil pid
	function operation:pid()
		return held_running() and request.pid or nil
	end
	function operation:on_settled(listener)
		if type(listener) ~= "function" then return false end
		if request.settled then
			local ok = pcall(listener)
			if not ok then Logger.error(LOG, "Owned process settlement callback failed.") end
		else request.listeners[#request.listeners + 1] = listener end
		return true
	end
	function operation:cancel()
		request.cancelled = true
		finish(request, "cancelled")
		return request.settled
	end
	local function refuse(reason)
		operation.error = reason
		request.dispatching = false
		finish(request, reason)
		return operation
	end
	if type(callback) ~= "function" then
		request.callback = function() end
		return refuse("a completion callback is required")
	end
	-- A raw private stdin PIPE transfers handle-close ownership only. No archive
	-- descriptor or publication pointer crosses this bridge. Capture original
	-- receiver/methods before any fallible source admission or native allocation.
	if options.stdin_owner ~= nil then
		local source = options.stdin_owner
		if type(source) ~= "table" then return refuse("invalid stdin owner") end
		local input = { source = source, handle = rawget(source, "handle") }
		if type(input.handle) ~= "userdata" then return refuse("native stdin pipe required") end
		for _, name in ipairs({ "cancel", "is_settled", "on_settled", "can_close", "result" }) do
			input[name] = rawget(source, name)
			if type(input[name]) ~= "function" then return refuse("invalid stdin owner methods") end
		end
		request.stdin_owner = input
		own_handle(request, input.handle, "stdin")
		local called, ack = pcall(input.on_settled, input.source, function()
			if not stdin_settled(request) then return end
			if feed_failed(request) then finish(request, Errors.PROCESS_STDIN_FEED_FAILED) else advance(request) end
		end)
		if not called or ack ~= true then return refuse("stdin settlement subscription refused") end
		if request.terminal then return refuse(Errors.PROCESS_STDIN_FEED_FAILED) end
	end
	if type(request.owner) ~= "string" or request.owner == "" then return refuse("a process owner is required") end
	local refusal = Shell.validate_spawn_args(executable, args)
	if refusal ~= "" then return refuse("argument vector refused: " .. refusal) end
	if options.timeout_ms ~= nil and (type(options.timeout_ms) ~= "number"
		or options.timeout_ms <= 0 or options.timeout_ms % 1 ~= 0) then return refuse("invalid process deadline") end
	local max_output = options.max_output_bytes or DEFAULT_MAX_OUTPUT_BYTES
	if type(max_output) ~= "number" or max_output <= 0 or max_output % 1 ~= 0 then return refuse("invalid output bound") end
	if options.authorized ~= nil and type(options.authorized) ~= "function" then return refuse("invalid source admission") end
	if options.on_output ~= nil and type(options.on_output) ~= "function" then return refuse("invalid output callback") end
	if options.capture_tail ~= nil and type(options.capture_tail) ~= "boolean" then return refuse("invalid output capture policy") end
	if options.capture_output ~= nil and type(options.capture_output) ~= "boolean" then return refuse("invalid output retention policy") end
	if options.capture_output == false and options.capture_tail == true then return refuse("private output cannot retain tails") end
	if options.cwd ~= nil and (type(options.cwd) ~= "string" or options.cwd:sub(1, 1) ~= "/"
		or options.cwd:find("\0")) then return refuse("invalid process working directory") end
	if options.env ~= nil then
		if Shell.validate_spawn_args(executable, options.env) ~= "" then return refuse("invalid process environment") end
		for _, value in ipairs(options.env) do
			if not value:match("^[^=]+=") then return refuse("invalid process environment binding") end
		end
	end
	if not native then return refuse("native asynchronous process support is unavailable") end
	for _, name in ipairs({ "new_pipe", "new_timer", "spawn", "read_start", "read_stop", "timer_start",
		"timer_stop", "is_closing", "close", "kill", "update_time" }) do
		if type(native[name]) ~= "function" then return refuse("native process capability is unavailable") end
	end
	if not authorized(request) then return refuse(Errors.PROCESS_SOURCE_ADMISSION_REFUSED) end
	-- Asked last: source admission can synchronously dispatch another exact operation.
	if owners[request.owner] then return refuse("previous process cleanup pending") end
	owners[request.owner] = operation
	for _, kind in ipairs({ "stdout", "stderr", "cleanup", "timeout" }) do
		if kind ~= "timeout" or options.timeout_ms ~= nil then
			local allocator = native.new_timer
			if kind == "stdout" or kind == "stderr" then allocator = native.new_pipe end
			local ok, handle = pcall(allocator, false)
			if not ok or not own_handle(request, handle, kind) then return refuse(Errors.PROCESS_HANDLE_ALLOCATION_FAILED) end
		end
	end
	-- The source can change while a fallible allocator invokes another owner.
	if not authorized(request) then return refuse(Errors.PROCESS_SOURCE_ADMISSION_REFUSED) end
	local deadline = request.handles.timeout
	if deadline then
		deadline.stop = "timer_stop"
		if not accepted(NativeTimer.start, native, deadline.handle, options.timeout_ms, 0, function()
			finish(request, Errors.PROCESS_DEADLINE_EXCEEDED)
		end) then return refuse(Errors.PROCESS_DEADLINE_REFUSED) end
	end
	if request.terminal then return refuse(Errors.PROCESS_DEADLINE_EXCEEDED) end
	if not authorized(request) then return refuse(Errors.PROCESS_SOURCE_ADMISSION_REFUSED) end
	local program = trusted_program(executable)
	if not program then
		operation.not_found, operation.spawn_error_code = true, "ENOENT"
		return refuse(Errors.PROCESS_DISPATCH_FAILED)
	end
	local handles = request.handles
	request.alive, request.group = true, true
	local spawned, process, pid, spawn_code = pcall(native.spawn, program, {
		args = args, stdio = { handles.stdin and handles.stdin.handle, handles.stdout.handle, handles.stderr.handle },
		detached = true, env = options.env, cwd = options.cwd,
	}, function(code, signal)
		request.alive = false
		request.exit_code = Exit.status(code, signal)
		if operation.result then operation.result.exit_code = request.exit_code end
		advance(request)
	end)
	if not spawned or not process then
		request.alive, request.group = false, false
		operation.not_found = spawned and spawn_code == "ENOENT"
		if spawned and type(spawn_code) == "string" and spawn_code:match("^E[A-Z0-9_]+$") then
			operation.spawn_error_code = spawn_code
		end
		return refuse(Errors.PROCESS_DISPATCH_FAILED)
	end
	request.pid = pid
	if not own_handle(request, process, "process") then return refuse("native process handle malformed") end
	operation.started = true
	if type(pid) ~= "number" or pid < 1 or pid % 1 ~= 0 then return refuse("native process identity malformed") end
	if not authorized(request) then
		request.cancelled = true
		return refuse(Errors.PROCESS_SOURCE_ADMISSION_REFUSED)
	end
	for _, kind in ipairs({ "stdout", "stderr" }) do
		local held = handles[kind]
		held.stop = "read_stop"
		local started = accepted(native.read_start, held.handle, function(err, chunk)
			if request.terminal then return end
			if not authorized(request) then request.cancelled = true finish(request, Errors.PROCESS_SOURCE_ADMISSION_REFUSED) return end
			if err ~= nil then finish(request, "native output read failed") return end
			if chunk == nil then
				request[kind .. "_eof"] = true
				close_handle(request, kind)
				advance(request)
				return
			end
			if type(chunk) ~= "string" then finish(request, "native output receipt malformed") return end
			request.bytes[kind] = request.bytes[kind] + #chunk
			-- Long-lived daemon logs keep bounded diagnostics without eventually
			-- terminating a healthy service because of its total historical output.
			if options.capture_tail ~= true and request.bytes[kind] > max_output then
				finish(request, Errors.PROCESS_OUTPUT_EXCEEDS_BOUND)
				return
			end
			if options.capture_output ~= false then request.text[kind] = (request.text[kind] .. chunk):sub(-max_output) end
			if options.on_output then
				local ok = pcall(options.on_output, chunk, kind)
				if not ok then finish(request, "process output callback failed") end
			end
		end)
		if not started then return refuse(Errors.PROCESS_OUTPUT_WATCH_REFUSED) end
	end
	request.dispatching = false
	advance(request)
	return operation
end

return M
