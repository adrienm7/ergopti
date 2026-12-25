--- core/process/adapters/shell_runner.lua

--- ==============================================================================
--- MODULE: ShellRunner Adapter (Hammerspoon)
--- DESCRIPTION:
--- Wraps hs.execute (synchronous shell) and hs.task (async subprocess) behind
--- a stable adapter surface so domain modules can run shell commands and spawn
--- subprocesses without a direct dependency on those hs.* APIs.
---
--- FEATURES & RATIONALE:
--- 1. exec(): synchronous shell execution via hs.execute. Returns the stdout
---    string. Best-effort — failures return "" rather than raising. Used for
---    fire-and-forget operations (mkdir, pkill, nohup daemon starts, stat calls).
---    exec_checked() returns stdout only after a zero exit. Both refuse a
---    command containing NUL, which popen(3) would silently cut short.
--- 2. spawn(): async subprocess via hs.task. Returns an opaque handle with
---    lifecycle and streaming-input methods. Supports both the 3-arg form (no
---    streaming callback) and the 4-arg form (streaming chunk callback). Used
---    for curl streaming, supervised helpers, and discovery probes.
--- 3. All hs.task interactions are wrapped in pcall so a task failure never
---    propagates to the caller as an unhandled exception.
--- 4. Every async child receives a verified environment copy with launcher
---    identity and logger credentials removed before native start.
--- 5. Non-streaming completion output is bounded before any consumer callback;
---    an oversized result becomes one small explicit failure terminal.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local PhaseStats = require("metrics.engine.perf.phase_stats")
local DeferredWork = require("core.timing.engine.deferred_work")
local TaskEnvironment = require("core.process.adapters.task_environment")
local RuntimeLog = require("diagnostics.engine.runtime_log")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local LOG = "core.process.adapters.shell_runner"

--- Monotonic milliseconds for process durations. A clock that raises or answers
--- no finite number degrades to whole-second wall time: the value only feeds a
--- diagnostic duration, never a decision.
--- @return number
local function now_ms()
	local ok, sample = pcall(function() return hs.timer.absoluteTime() / 1e6 end)
	if ok and sample < math.huge then return sample end
	return os.time() * 1000
end

-- Every exit is reported by program name, status and duration through one
-- throttled recorder; the command line is never logged because it can carry
-- user text. Successful spawns and their exit codes used to leave no trace.
local _log_exit = RuntimeLog.new_process_log(Logger, LOG, now_ms)

--- Times the child as the phase process.<program> (the Linux driver records the
--- same phase on every spawn path), then reports its exit as above. The
--- synchronous run/capture paths used to leave no phase: only the task path did.
--- @param program string Sanitised program basename from RuntimeLog.program_name.
--- @param status any Exit status.
--- @param duration_ms number Wall milliseconds.
--- @return boolean logged Whether the throttled recorder wrote a line.
local function _record_exit(program, status, duration_ms)
	PhaseStats.add_ms("process." .. tostring(program), duration_ms)
	return _log_exit(program, status, duration_ms)
end
-- Read through the registry's generated table, as the logger transport does,
-- so this early boot module takes no infra.timings dependency.
local CAPTURED_OUTPUT_MAX_BYTES = require("_generated.registry_limits").count("limits", "shell_captured_output_bytes")
local CAPTURED_OUTPUT_LIMIT_EXIT_CODE = -1
local CAPTURED_OUTPUT_LIMIT_DETAIL = "ShellRunner output limit exceeded."

-- Holds strong references to every live hs.task so Lua's GC cannot kill
-- a subprocess before its on_done callback fires (Hammerspoon GC pitfall:
-- an hs.task not referenced from a GC root is collected and the OS process
-- is killed silently mid-run).
M._active_tasks = {}


-- =========================================
-- =========================================
-- ======= 1/ Synchronous Shell ============
-- =========================================
-- =========================================

--- Returns the C-string refusal for a synchronous command, or nil when admissible.
--- hs.execute hands the command to popen(3) as a char *, so /bin/sh would run
--- only the prefix before an embedded NUL: a different command than composed.
--- @param cmd any Candidate command.
--- @return string|nil reason
local function sync_command_refusal(cmd)
	if type(cmd) ~= "string" or cmd == "" then return "command must be a non-empty string" end
	if cmd:find("\0", 1, true) then return "command contains NUL, which /bin/sh cannot receive" end
end

--- Runs one admitted command through hs.execute and records its exit.
--- @param cmd string Admitted command.
--- @return boolean ok, any output, any status, any exit_type, any code
local function run_sync(cmd)
	local started_ms = now_ms()
	local ok, output, status, exit_type, rc = pcall(hs.execute, cmd)
	if ok then _record_exit(RuntimeLog.program_name(cmd), rc, now_ms() - started_ms) end
	return ok, output, status, exit_type, rc
end

--- Names the end of a shell that did not exit with status zero.
--- @param status any Success flag of the native call.
--- @param exit_type any "exit" or "signal".
--- @param code any Exit status or signal number.
--- @return string|nil reason
local function exit_refusal(status, exit_type, code)
	if exit_type == "exit" and code == 0 and status == true then return nil end
	return string.format("the shell ended by %s with status %s", tostring(exit_type), tostring(code))
end

--- Executes a shell command synchronously and returns its stdout.
--- Wraps hs.execute(). The command is run via /bin/sh -c.
--- Failures return an empty string — the adapter never raises.
--- @param cmd string Shell command string.
--- @return string stdout output, or "" on any error.
function M.exec(cmd)
	local refusal = sync_command_refusal(cmd)
	if refusal then
		Logger.error(LOG, "exec() refused for '%s': %s.",
			RuntimeLog.program_name(tostring(cmd):match("^[^%z]*")), refusal)
		return ""
	end
	local ok, result = run_sync(cmd)
	if not ok then
		Logger.error(LOG, "exec() failed for '%s': %s", RuntimeLog.program_name(cmd), ErrorDescription.describe(result))
		return ""
	end
	return type(result) == "string" and result or ""
end

--- Executes a shell command synchronously and admits stdout only after exit 0.
--- Useful output alone is not success: a failed openssl prints the blocks it
--- decrypted before its padding check, and that prefix is not the plaintext.
--- @param cmd string Shell command string.
--- @return string|nil stdout Exact output after a verified zero exit.
--- @return string|nil reason Fixed refusal text; it never quotes the command.
function M.exec_checked(cmd)
	local refusal = sync_command_refusal(cmd)
	if refusal then return nil, refusal end
	local ok, output, status, exit_type, rc = run_sync(cmd)
	if not ok then return nil, "the native shell call raised" end
	local ended = exit_refusal(status, exit_type, rc)
	if ended then return nil, ended end
	if type(output) ~= "string" then return nil, "the shell returned no output string" end
	return output
end

--- Composes `cmd` so that it receives EXACTLY `input` on standard input.
--- The bytes travel as one printf %b operand: every backslash is doubled and
--- every NUL becomes backslash-0000, so the command stays a valid C string while
--- the pipe still carries NUL. Unlike a heredoc, nothing is appended, nothing
--- is staged in a temporary file, and a leading "-" is an operand, not an
--- option. pipefail makes a failed producer the pipeline's status; a shell
--- without pipefail refuses the whole command rather than trusting the last
--- stage.
--- @param cmd string Composed consumer command without NUL.
--- @param input string Exact standard-input bytes.
--- @return string|nil command
--- @return string|nil reason
function M.exact_stdin_pipeline(cmd, input)
	local refusal = sync_command_refusal(cmd)
	if refusal then return nil, refusal end
	if type(input) ~= "string" then return nil, "input must be a string" end
	local operand = input:gsub("\\", "\\\\"):gsub("\0", "\\0000"):gsub("'", "'\\''")
	return "set -o pipefail; printf '%b' '" .. operand .. "' | " .. cmd
end

-- Native boundary of exec_private_stdin(); each pending cleanup retains its
-- original provider even when a test installs another one for the next call.
local DEFAULT_PRIVATE_STDIN_NATIVE = {
	popen = io.popen, tmpname = os.tmpname, open = io.open, remove = os.remove,
	classify_no_follow = function(path) return require("core.fs.adapters.file_system").classify_no_follow(path) end,
}
local _private_stdin_native = DEFAULT_PRIVATE_STDIN_NATIVE
local _private_stdin_cleanup, _private_stdin_busy
local PRIVATE_OUTPUT_CLEANUP_PENDING = "private output cleanup remains pending"

--- Replaces the native boundary of exec_private_stdin(); nil restores it.
--- @param native table|nil Table with popen, tmpname, open, remove and classify_no_follow.
function M._set_private_stdin_native(native)
	_private_stdin_native = type(native) == "table" and native or DEFAULT_PRIVATE_STDIN_NATIVE
end

--- Keeps a private output for the next call. Native errors may quote private
--- paths, so the line names none, and one debt is reported once instead of
--- flooding a per-keystroke cipher caller.
--- @param receipt table Cleanup receipt of the output.
--- @param refused string Native step that refused, and what is retained.
--- @return boolean settled Always false.
local function retain_private_output(receipt, refused)
	if not receipt.reported then
		receipt.reported = true
		Logger.error(LOG, "exec_private_stdin() private output %s is retained for retry.", refused)
	end
	return false
end

--- Settles only the private output pathname retained by the current transaction.
--- @return boolean settled
local function settle_private_output()
	local receipt = _private_stdin_cleanup
	if not receipt then return true end
	if receipt.file then
		local _, closed = pcall(function() return receipt.file:close() end)
		if closed ~= true then return retain_private_output(receipt, "close refused; the handle") end
		receipt.file = nil
	end
	local _, removed = pcall(receipt.native.remove, receipt.path)
	if removed ~= true then
		local _, _, status = pcall(receipt.native.classify_no_follow, receipt.path)
		if status ~= "absent" then return retain_private_output(receipt, "unlink refused; the pathname") end
	end
	_private_stdin_cleanup = nil
	if receipt.reported then Logger.debug(LOG, "Retained private output cleanup settled.") end
	return true
end

--- Runs one admitted private command while its caller owns the synchronous frame.
--- @param cmd string Validated command.
--- @param input string Exact input bytes.
--- @return string|nil stdout
--- @return string|nil reason
local function run_private_stdin(cmd, input)
	local native = _private_stdin_native
	local made, out_path = pcall(native.tmpname)
	-- The path is spliced unquoted into the command, so only a plain path is admitted.
	if not made or not tostring(out_path):match("^/[%w/._-]+$") then
		return nil, "no private output file could be created"
	end
	_private_stdin_cleanup = { path = out_path, native = native }
	local started_ms = now_ms()
	local opened, pipe = pcall(native.popen, cmd .. " > " .. out_path, "w")
	if not opened or not pipe then return nil, "the native shell pipe could not be opened" end
	local written_ok, written = pcall(function() return pipe:write(input) end)
	local closed_ok, status, exit_type, rc = pcall(function() return pipe:close() end)
	if closed_ok then _record_exit(RuntimeLog.program_name(cmd), rc, now_ms() - started_ms) end
	local read_ok, output = pcall(function()
		-- Record ownership before reading, which may raise or return an error.
		_private_stdin_cleanup.file = native.open(out_path, "rb")
		return _private_stdin_cleanup.file:read("a")
	end)
	if not written_ok or not written then return nil, "standard input was not fully delivered" end
	local ended = exit_refusal(status, exit_type, rc)
	if ended then return nil, ended end
	if not read_ok or type(output) ~= "string" then return nil, "the command output could not be read" end
	return output
end

--- Runs `cmd` with exact private standard input and publishes output only after
--- its mkstemp(3) output file is removed. Secrets never enter command arguments.
--- An unlink refusal retains one exact cleanup receipt; later calls retry that
--- receipt before any new allocation. Process-exit diagnostics cannot reenter
--- the synchronous transaction and replace its owner.
--- @param cmd string Composed consumer command without NUL.
--- @param input string Exact standard-input bytes, NUL included.
--- @return string|nil stdout Exact output after zero exit and committed cleanup.
--- @return string|nil reason Fixed refusal text; never the command, path or input.
function M.exec_private_stdin(cmd, input)
	local refusal = sync_command_refusal(cmd)
	if refusal then return nil, refusal end
	if type(input) ~= "string" then return nil, "input must be a string" end
	if _private_stdin_busy then return nil, "a private shell operation is already active" end
	_private_stdin_busy = true
	local ok, output, reason = xpcall(function()
		if not settle_private_output() then return nil, PRIVATE_OUTPUT_CLEANUP_PENDING end
		local candidate, failure = run_private_stdin(cmd, input)
		if not settle_private_output() then return nil, PRIVATE_OUTPUT_CLEANUP_PENDING end
		return candidate, failure
	end, function()
		-- The raised value may quote the input: only the frames are kept.
		return debug.traceback()
	end)
	_private_stdin_busy = false
	if ok then return output, reason end
	-- Keep any original cleanup owner even if an unexpected diagnostic throws.
	pcall(settle_private_output)
	Logger.error(LOG, "exec_private_stdin() failed without publishing private output: %s", output)
	return nil, "the private shell transaction failed"
end


-- =========================================
-- =========================================
-- ======= 2/ Async Subprocess =============
-- =========================================
-- =========================================

--- Validates a spawn request before any native task object exists.
---
--- An argument vector becomes an execve(2) argv: every element is a C string and
--- nothing else. hs.task.new() neither converts a number nor names the offending
--- slot -- it just returns nil -- so a caller that hands over a timing constant
--- loses its whole subprocess behind a generic "returned no task" line. Refuse by
--- INDEX instead. On the Windows driver the identical defect killed the metrics
--- worker for sixteen days, and the argument index was the only diagnostic that
--- located it (keystats-worker-timings-must-be-strings).
---
--- @param executable any Expected: a non-empty string path.
--- @param args any Expected: a pure array of strings; nil means "no arguments".
--- @return string Empty when admissible, otherwise the refusal reason.
M.validate_spawn_args = require("core.process.engine.spawn_args").validate

--- Gives the logger of a spawn. A private program leaves one fixed line, because
--- a native message may quote its path, its arguments or its output.
--- @param private boolean|nil
--- @return table logger
local function process_logger(private)
	if not private then return Logger end
	local function closed() Logger.error(LOG, "Private user program native operation refused.") end
	return { error = closed, warn = closed }
end

--- Runs one settlement observer; its throw is logged and stops nobody else.
--- @param logger table Logger of the spawn.
--- @param observer function
local function notify_settlement(logger, observer)
	local ok, err = xpcall(observer, debug.traceback)
	if not ok then
		logger.error(LOG, "spawn.onSettled() observer raised: %s", ErrorDescription.describe(err))
	end
end

--- The inert handle returned when a spawn request is refused. It answers the
--- whole production handle contract so a caller cannot tell a refusal apart from
--- a launch failure by shape alone: start() is false, and the task is settled
--- because no process was ever created.
--- @param logger table Logger of the spawn.
--- @return table
local function refused_handle(logger)
	local handle = {}
	function handle.start() return false end
	function handle.set_input() return false end
	function handle.close_input() return false end
	function handle.terminate() return true, "settled" end
	function handle.isSettled() return true end
	function handle.wasStartAttempted() return false end
	function handle.onSettled(observer)
		if type(observer) ~= "function" then return false end
		notify_settlement(logger, observer)
		return true
	end
	return handle
end

--- Counts the bytes of one optional output value.
--- @param output any
--- @return integer
local function byte_count(output) return #tostring(output or "") end

--- Answers true only when the native task itself says that it does not run.
--- @param task userdata Native task.
--- @return boolean
local function proven_not_running(task)
	local ok, running = pcall(function() return task:isRunning() end)
	return ok and running == false
end

--- Spawns an async subprocess and returns an opaque handle.
--- The handle exposes start() and terminate() — both are safe to call multiple
--- times and on a nil/dead task. start() returns a boolean the caller must check
--- when it latches an "in flight" flag, since a launch failure is only logged.
--- terminate() distinguishes an accepted SIGTERM that is still pending from
--- native exit settlement; only the completion callback proves the latter.
---
--- @param executable string Absolute path to the binary (e.g. "/usr/bin/curl").
--- @param args        table  Array of string arguments (no shell expansion).
--- @param on_done     function|nil Completion callback: fn(exit_code, stdout, stderr).
--- @param on_chunk    function|nil Streaming callback: fn(task, stdout_chunk, stderr_chunk).
---        When nil, total terminal stdout plus stderr is capped at 4 MiB before
---        consumer delivery. Potentially unbounded producers must use streaming.
---        So must a child that lives on its standard input: Hammerspoon closes
---        the input of a non-streaming task at its launch.
--- @param environment table|nil Explicit child values, copied and verified without
---   modifying the Hammerspoon environment or admitting launcher-only authority.
--- @param private boolean|nil Uses payload-free native task logging.
--- @param owned_protocol boolean|nil Retains cancellation/retirement receipt delivery.
--- @param protocol_limit number|nil Bounded start-frame bytes; old callers keep 512.
--- @return table Handle with start() (returns boolean) and terminate() methods.
function M.spawn(executable, args, on_done, on_chunk, environment, private, owned_protocol, protocol_limit)
	local Logger = process_logger(private)
	if protocol_limit ~= nil and (not owned_protocol or type(protocol_limit) ~= "number"
		or protocol_limit % 1 ~= 0 or protocol_limit < 512 or protocol_limit > 90000) then return refused_handle(Logger) end
	local refusal = M.validate_spawn_args(executable, args)
	if refusal ~= "" then
		Logger.error(LOG, "spawn(): refused for '%s' — %s.",
			tostring(executable), refusal)
		return refused_handle(Logger)
	end
	-- The system curl is checked at its point of use; the gate logs and tells.
	local SystemCurl = require("core.network.adapters.system_curl")
	if executable == SystemCurl.PATH and not SystemCurl.check("a spawned transfer") then
		return refused_handle(Logger)
	end
	local handle = {}
	-- The live native task, nil once settled, and the one a protocol answers to.
	local _task, _protocol_task
	-- prepared, starting, started, start_failed, terminating, terminated, completed.
	local _lifecycle
	local _start_dispatching, _start_attempted, _start_committed, _started_ms
	local _input_closed, _business_stream_closed
	local _pending_completion
	local _pending_chunks, _pending_protocol_bytes = {}, 0
	local _settlement_observers = {}

	--- Reports whether this exact handle attempted native start, including refusal.
	--- @return boolean attempted
	function handle.wasStartAttempted() return _start_attempted or false end

	--- Returns literal true only when no exact native task remains retained.
	function handle.isSettled()
		return _task == nil and not _start_dispatching
	end

	local function _notify_settled()
		if not handle.isSettled() then return end
		local observers = _settlement_observers
		_settlement_observers = {}
		for _, observer in ipairs(observers) do notify_settlement(Logger, observer) end
	end

	--- Observes exact settlement once; already-settled handles notify synchronously.
	--- @param observer function Zero-arity terminal observer.
	--- @return boolean registered
	function handle.onSettled(observer)
		if type(observer) ~= "function" then return false end
		_settlement_observers[#_settlement_observers + 1] = observer
		_notify_settled()
		return true
	end

	--- Closes a streaming task's standard input, delivering EOF exactly once, so
	--- a supervised helper observes it.
	--- @return boolean True when no input is left open.
	function handle.close_input()
		if not _task or _input_closed then return true end
		local ok, result = pcall(function() return _task:closeInput() end)
		if not ok or not result then
			Logger.error(LOG, "spawn.close_input(): closing task input failed for %s — %s",
				executable, ErrorDescription.describe(result))
			return false
		end
		_input_closed = true
		return true
	end

	--- Writes bytes to a live streaming task without exposing its native handle.
	--- Multiple native writes are deliberately not queued here because the task
	--- API discards input that has not yet drained. Protocol owners must serialize
	--- writes with acknowledgements before calling this method again.
	--- @param data string Bytes to forward to the task's standard input.
	--- @return boolean True when the native task accepted the input.
	function handle.set_input(data)
		if not _task or _input_closed then
			Logger.error(LOG, "spawn.set_input(): no writable task exists for %s.", executable)
			return false
		end
		if type(data) ~= "string" or data == "" then
			Logger.error(LOG, "spawn.set_input(): input must be a non-empty string for %s.", executable)
			return false
		end
		-- libtask.m closes the input of a non-streaming task at its launch, or once
		-- the input queued before it is written: nothing written later is ever read.
		if type(on_chunk) ~= "function" and _lifecycle ~= "prepared" then
			Logger.error(LOG, "spawn.set_input(): %s has no streaming callback, so its input closed at its launch.",
				executable)
			return false
		end
		local ok, result = pcall(function() return _task:setInput(data) end)
		if not ok or not result then
			Logger.error(LOG, "spawn.set_input(): task input failed for %s — %s",
				executable, ErrorDescription.describe(result))
			return false
		end
		return true
	end

	--- Requests subprocess termination. Idempotent and retryable.
	--- @return boolean accepted True when SIGTERM was accepted or no task remains.
	--- @return string state `settled`, `pending`, or `refused`.
	function handle.terminate()
		local task = _task
		if not task then return true, "settled" end
		if _lifecycle == "prepared"
			or (not owned_protocol and _lifecycle == "start_failed" and proven_not_running(task)) then
			-- No process was launched, so releasing the prepared object is exact
			-- settlement and requires no signal or completion callback.
			_task = nil
			_lifecycle = "terminated"
			M._active_tasks[task] = nil
			_notify_settled()
			return true, "settled"
		end
		if owned_protocol then
			-- Only EOF asks the retained native owner to retire its complete tree.
			-- A helper signal or isRunning() result is never a retirement receipt.
			local closed = handle.close_input()
			return closed, closed and "pending" or "refused"
		end
		_business_stream_closed = true
		if _lifecycle == "terminating" then return true, "pending" end

		local stopped, stop_result = pcall(function() return task:terminate() end)
		-- Exact completion wins even when the native terminate frame later returns
		-- false/nil or raises: wrapped_on_done has synchronously proved settlement
		-- and there is no capability left to retain or retry.
		if not _task then return true, "settled" end
		if not stopped or not stop_result then
			-- Keep both the native task and its GC pin: this handle is the only exact
			-- capability that can retry termination without process discovery.
			Logger.error(LOG, "spawn.terminate(): native task stop failed; retained for retry — %s",
				ErrorDescription.describe(stop_result))
			return false, "refused"
		end
		-- hs.task:terminate() only sends SIGTERM and the task normally exits later.
		-- Retain the exact handle and GC pin until wrapped_on_done observes that
		-- exit; otherwise a successor can overlap native side effects.
		_input_closed = true
		_lifecycle = "terminating"
		return true, "pending"
	end

	--- Forwards a callback's throw to the log + crash reporter, deferring the
	--- reporter call off the current callback's stack frame so a long report build
	--- never runs inline from an hs.task completion/streaming callback. This is now
	--- the ONE live path into the reporter: the logger's timer guard deliberately
	--- stops at the errors sink, because a timer-callback throw is recoverable and
	--- crash_reports/ is reserved for genuine fatals. If this call ever disappears,
	--- the reporter becomes unreachable dead code again (F-HIGH-5).
	--- @param label string Identifies which callback threw, for the log line.
	--- @param err any The error value captured by xpcall.
	local function report_callback_throw(label, err)
		Logger.error(LOG, "%s callback threw for '%s': %s", label, executable, ErrorDescription.describe(err))
		if not private and type(_G.ergopti_report_crash) == "function" then
			local report_ctx = "shell_runner." .. label .. ": " .. ErrorDescription.describe(err)
			DeferredWork.after(0,
				function() pcall(_G.ergopti_report_crash, report_ctx) end,
				"shell_runner.crash_report")
		end
	end

	-- Reached once at most: wrapped_on_done accepts one completion of the task.
	local function _deliver_business_completion(exit_code, stdout, stderr)
		if not _start_committed then return end
		_business_stream_closed = true
		if type(on_chunk) ~= "function" then
			local output_bytes = byte_count(stdout) + byte_count(stderr)
			if output_bytes > CAPTURED_OUTPUT_MAX_BYTES then
				Logger.error(LOG,
					"spawn(): captured output for '%s' exceeded the %d-byte limit (%d bytes); consumer delivery was refused.",
					executable, CAPTURED_OUTPUT_MAX_BYTES, output_bytes)
				exit_code = CAPTURED_OUTPUT_LIMIT_EXIT_CODE
				stdout = ""
				stderr = CAPTURED_OUTPUT_LIMIT_DETAIL
			end
		end
		if type(on_done) ~= "function" then return end
		local ok, err = xpcall(function()
			return on_done(exit_code, stdout, stderr)
		end, debug.traceback)
		if not ok then report_callback_throw("on_done", err) end
	end

	-- Wrap on_done to release the GC-root reference once the subprocess exits.
	-- hs.task completion callback signature is (exitCode, stdOut, stdErr) — no
	-- task object is passed. Use the closure upvalue `_task` for the GC-pin release,
	-- not the first argument (which would be the exit code integer).
	-- The nil guard contains a duplicate or hostile completion after another
	-- terminal path has already released the task.
	local function wrapped_on_done(exit_code, stdout, stderr)
		local completed_task = _task
		if not completed_task then
			Logger.warn(LOG, "Ignoring a completion callback for '%s', already settled.", executable)
			return
		end
		M._active_tasks[completed_task] = nil
		_task = nil
		_lifecycle = "completed"
		if not private then
			local program = RuntimeLog.program_name(executable)
			_record_exit(program, exit_code, _started_ms and now_ms() - _started_ms or 0)
		end
		if _start_dispatching then
			_pending_completion = table.pack(exit_code, stdout, stderr)
			return
		end
		_deliver_business_completion(exit_code, stdout, stderr)
		_notify_settled()
	end

	-- Wrap on_chunk the same way wrapped_on_done wraps on_done. Before this fix,
	-- on_chunk was passed raw into hs.task.new — a throw inside SSE-chunk
	-- handling (e.g. api_ollama/api_mlx_inference's streaming parsers) was
	-- swallowed to the HS Console only, reintroducing the "vert mais aucune
	-- prédiction" silent-failure class specifically for the streaming path
	-- (F-HIGH-21). hs.task's streaming callback contract expects a boolean
	-- return (true = keep streaming, false = stop); default to true on a
	-- caught throw so a single bad chunk does not also kill the whole stream
	-- (the real production on_chunk closures already re-check their own
	-- generation guards on the next chunk).
	-- Completion and termination close the business stream permanently: a late
	-- native chunk is not an authorized application event. A protocol still
	-- receives its own task's late receipts, which prove what became of its tree.
	local _deliver_business_chunk = function(task, stdout_chunk, stderr_chunk)
		if not _start_committed then return true end
		if owned_protocol then
			if task ~= _protocol_task then return true end
		elseif _business_stream_closed then
			return true
		end
		local ok, result_or_err = xpcall(function()
			return on_chunk(task, stdout_chunk, stderr_chunk)
		end, debug.traceback)
		if not ok then
			report_callback_throw("on_chunk", result_or_err)
			return true
		end
		if result_or_err == false then _business_stream_closed = true end
		return result_or_err
	end

	--- Buffers one protocol chunk published before the launch decision. A frame
	--- above the budget is replaced by one invalid line, which its owner refuses.
	--- @param chunk table Packed native chunk.
	local function _buffer_protocol_chunk(chunk)
		local size = byte_count(chunk[2]) + byte_count(chunk[3])
		if size == 0 then return end
		local max_bytes = require("core.process.adapters.owned_program_runner").MAX_PROTOCOL_BYTES
		_pending_protocol_bytes = _pending_protocol_bytes + size
		if _pending_protocol_bytes > (protocol_limit or max_bytes) or #_pending_chunks >= max_bytes then
			_pending_protocol_bytes = math.huge
			_pending_chunks = { table.pack(chunk[1], "V1 INVALID\n", "") }
			return
		end
		_pending_chunks[#_pending_chunks + 1] = chunk
	end

	local function wrapped_on_chunk(task, stdout_chunk, stderr_chunk)
		if not _start_dispatching then return _deliver_business_chunk(task, stdout_chunk, stderr_chunk) end
		-- Native doubles can publish output from inside start() before the launch
		-- decision crosses back into Lua. Retain the event until literal start
		-- commitment; a refused start discards it with the acquisition rollback.
		if _task then
			local chunk = table.pack(task, stdout_chunk, stderr_chunk)
			if owned_protocol then _buffer_protocol_chunk(chunk) else _pending_chunks[#_pending_chunks + 1] = chunk end
		end
		return true
	end

	--- Delivers what the native start published before the launch decision.
	local function _replay_start()
		_start_committed = true
		for _, chunk in ipairs(_pending_chunks) do
			if _deliver_business_chunk(table.unpack(chunk, 1, chunk.n)) == false then handle.terminate() end
		end
		if _pending_completion then
			_deliver_business_completion(table.unpack(_pending_completion, 1, _pending_completion.n))
		end
	end

	--- Starts the underlying task, reporting the outcome to the caller.
	--- Callers that latch an "in flight" flag before calling this MUST branch on
	--- the return value: this function never raises, so a logged-only failure is
	--- invisible to pcall and would leave such a flag set for the process lifetime.
	--- @return boolean True when the subprocess was started, false on any failure.
	function handle.start()
		if _lifecycle == "starting" or _lifecycle == "started" then return true end
		if _lifecycle ~= "prepared" then
			Logger.error(LOG,
				"spawn.start(): exact task is not startable in lifecycle '%s' for %s", _lifecycle, executable)
			return false
		end
		local task = _task
		_lifecycle = "starting"
		_start_dispatching = true
		_start_attempted = true
		local ok, started = pcall(function() return task:start() end)
		_start_dispatching = false
		if ok and started and (private ~= true or started == true or started == task) then
			_started_ms = now_ms()
			if _lifecycle == "starting" then _lifecycle = "started" end
			_replay_start()
			_notify_settled()
			return true
		end

		if not ok then
			Logger.error(LOG, "spawn.start(): hs.task:start() failed — %s", ErrorDescription.describe(started))
		else
			Logger.error(LOG, "spawn.start(): hs.task:start() refused to launch %s", executable)
		end
		_lifecycle = "start_failed"
		if owned_protocol then
			-- Failed start can follow native launch. Keep the exact input and bounded
			-- receipt stream while the private protocol owner cancels admission.
			_replay_start()
		else
			_input_closed = true
		end
		-- False/nil/throw may follow native mutation. Without proof that nothing
		-- runs, this retains the exact task, initiates rollback, and awaits its
		-- real completion callback.
		handle.terminate()
		_notify_settled()
		return false
	end

	-- Build the hs.task — choose 3-arg or 4-arg form depending on on_chunk.
	local ok, task_or_err
	if type(on_chunk) == "function" then
		ok, task_or_err = pcall(hs.task.new, executable, wrapped_on_done, wrapped_on_chunk, args)
	else
		ok, task_or_err = pcall(hs.task.new, executable, wrapped_on_done, args)
	end

	-- A pcall SUCCESS is not proof a task exists: hs.task.new() RETURNS nil rather
	-- than raising when the launch path is not an executable file. Without the nil
	-- test the pin below evaluates `M._active_tasks[nil] = true`, which throws
	-- "table index is nil" straight out of spawn(), past every pcall here.
	if not ok or task_or_err == nil then
		Logger.error(LOG, "spawn(): hs.task.new('%s') returned no task — %s", executable, tostring(task_or_err))
		return refused_handle(Logger)
	end
	local sanitized, sanitize_err = TaskEnvironment.sanitize(task_or_err, environment)
	if not sanitized then
		Logger.error(LOG, "spawn(): child environment sanitization failed for '%s' — %s.",
			executable, tostring(sanitize_err))
		return refused_handle(Logger)
	end
	_task, _protocol_task = task_or_err, task_or_err
	_lifecycle = "prepared"
	-- Pin the task in M._active_tasks so the GC cannot collect it while
	-- the subprocess is still running (shell-runner-gc-kill fix).
	M._active_tasks[_task] = true
	return handle
end





-- ===============================================
-- ===============================================
-- ======= 3/ Non-blocking OS Conveniences =======
-- ===============================================
-- ===============================================

-- These exist so the interactive layer — everything that runs in response to
-- a live keystroke or gesture — has a non-blocking way to do what it used
-- `hs.execute` and `hs.osascript.applescript` for. Both of those APIs are
-- synchronous: they hold the single Hammerspoon runloop until the child exits, so
-- the keyboard tap receives nothing for the duration and macOS can disable it for
-- missing its deadline. `hs.timer.doAfter(0, …)` does not help — the timer body
-- runs on that same runloop, which moves the freeze instead of removing it.

-- Absolute paths: the interactive layer must not depend on the inherited PATH,
-- which differs between a login shell and the Hammerspoon process.
local OPEN_BIN      = "/usr/bin/open"
local OSASCRIPT_BIN = "/usr/bin/osascript"

--- Invokes a caller-supplied callback so a throw inside it is LOGGED, not eaten.
---
--- `pcall` is deliberately not used: it returns the error and discards it, which
--- is the swallowing pattern `wrapped_on_done` was fixed for and that
--- `tests/unit/core/process/test_shell_runner_on_done_visible.lua` pins against. These
--- callbacks run from an hs.task completion, where a bare throw is invisible.
--- @param label string Identifies the call site in the log line.
--- @param fn function|nil The callback. Nothing happens when it is absent.
--- @param ... any Arguments forwarded to the callback.
local function invoke_guarded(label, fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = xpcall(fn, debug.traceback, ...)
	if not ok then
		Logger.error(LOG, "%s callback threw: %s", label, ErrorDescription.describe(err))
	end
end

--- Drops the trailing whitespace of one program output.
--- @param output any
--- @return string|nil text Nil when the native task gave no string.
local function stripped(output)
	return type(output) == "string" and output:gsub("%s+$", "") or nil
end

--- Refuses one request before any program is involved.
--- @param site string Function that refuses.
--- @param reason string What the request lacked.
--- @param on_done function|nil Told false.
--- @return boolean started Always false.
local function reject(site, reason, on_done)
	Logger.error(LOG, "%s(): %s.", site, reason)
	invoke_guarded(site .. ".reject", on_done, false)
	return false
end

--- Runs one program and tells its end to a guarded callback, exactly once: a
--- task that never launched never calls back, so a caller waiting on the
--- callback would otherwise wait forever.
--- @param site string Function that asks, for the callback label.
--- @param subject string What runs, for the log.
--- @param executable string Absolute path of the program.
--- @param args table Argument vector; no shell ever sees it.
--- @param on_done function|nil fn(ok, stdout, stderr).
--- @return boolean started True when the subprocess was started.
--- @return table|nil handle Exact lifecycle handle; nil only before construction.
local function launch(site, subject, executable, args, on_done)
	Logger.trace(LOG, "%s: starting asynchronously…", subject)
	local handle = M.spawn(executable, args, function(exit_code, stdout, stderr)
		local ok = exit_code == 0
		if ok then
			Logger.done(LOG, "%s completed.", subject)
		else
			Logger.warn(LOG, "%s failed (code %s): %s", subject, tostring(exit_code), tostring(stripped(stderr)))
		end
		invoke_guarded(site .. ".done", on_done, ok, stripped(stdout), stderr)
	end)
	if handle.isSettled() then
		Logger.error(LOG, "%s: no task could be constructed.", subject)
		invoke_guarded(site .. ".construct_failed", on_done, false)
		return false
	end
	local started = handle.start()
	if not started then
		Logger.error(LOG, "%s: the task could not start.", subject)
		invoke_guarded(site .. ".launch_failed", on_done, false)
	end
	return started, handle
end

--- Opens a file, folder or URL with Launch Services, without blocking.
---
--- `open` waits for Launch Services to resolve the handler and, on a cold start,
--- for the target application to finish launching — seconds, not milliseconds.
---
--- @param target string Path or URL to open. Passed as an argv entry, so a space,
---        a quote or a `$` is delivered verbatim and no shell re-interprets it.
--- @param on_done function|nil Optional fn(ok) called with true on exit code 0.
--- @return boolean started True when the subprocess was started.
--- @return table|nil handle Exact lifecycle handle; nil only before construction.
function M.open(target, on_done)
	if type(target) ~= "string" or target == "" then
		return reject("open", "target must be a non-empty string — nothing opened", on_done)
	end
	return launch("open", "Opening '" .. target .. "'", OPEN_BIN, { target }, on_done)
end

--- Shows a file selected in its Finder window (open -R), without blocking.
--- @param path string Absolute path of the file, passed as an argv entry.
--- @param on_done function|nil Optional fn(ok) called with true on exit code 0.
--- @return boolean started True when the subprocess was started.
--- @return table|nil handle Exact lifecycle handle; nil only before construction.
function M.reveal(path, on_done)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then
		return reject("reveal", "path must be absolute — nothing shown", on_done)
	end
	return M.run(OPEN_BIN, { "-R", path }, on_done)
end

--- Runs an AppleScript without blocking, reporting its result to a callback.
---
--- @param script string The AppleScript source.
--- @param on_done function|nil fn(ok, output) where ok is true on exit code 0 and
---        output is stdout with the trailing newline `osascript` always appends
---        stripped — callers compare against bare tokens like "ok", and the raw
---        stdout never equals one.
--- @return boolean started True when the subprocess was started.
--- @return table|nil handle Exact lifecycle handle; nil only before construction.
function M.applescript(script, on_done)
	if type(script) ~= "string" or script == "" then
		return reject("applescript", "script must be a non-empty string — nothing run", on_done)
	end
	return launch("applescript", "AppleScript (" .. #script .. " bytes)", OSASCRIPT_BIN, { "-e", script }, on_done)
end

--- Constructs a privacy-safe literal-argv task; terminal receipts expose no child output.
--- terminal receives Boolean success and the native signed integer status, or nil
--- when the native status is unavailable. No signal interpretation is inferred.
function M.spawn_private(executable, arguments, terminal, admitted, source)
	return require("core.process.adapters.owned_program_runner").spawn(M.spawn, executable, arguments, terminal, admitted, source)
end

--- Reports whether the bundle-owned native program supervisor can be resolved.
--- @return boolean available
function M.private_program_available()
	return require("core.process.adapters.owned_program_runner").available()
end

--- Runs one program with an argument vector without blocking, for the system
--- actions whose native command is a plain binary (pmset, xattr, chmod, kill).
---
--- @param executable string Absolute path of the program.
--- @param args table Argument vector; no shell ever sees it.
--- @param on_done function|nil fn(ok, stdout, stderr) where ok is true on exit
---        code 0 and stdout has its trailing whitespace stripped.
--- @return boolean started True when the subprocess was started.
--- @return table|nil handle Exact lifecycle handle; nil only before construction.
function M.run(executable, args, on_done)
	return launch("run", RuntimeLog.program_name(executable), executable, args, on_done)
end

return M
