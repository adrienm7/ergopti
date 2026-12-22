--- platform/focus/atspi_focus_watch.lua

--- ==============================================================================
--- MODULE: Native Accessibility Focus Watch Owner (Linux)
--- DESCRIPTION:
--- Owns one isolated AT-SPI listener and private nonblocking FIFO transport.
--- Input callbacks drain native receipts without dispatching a nested libuv loop.
--- Missing, stale, malformed and physically retired authority stays fail-closed.
--- ==============================================================================

local M = {}
local Json = require("core.text.engine.json")
local Monotonic = require("core.logger.engine.monotonic")
local Timings = require("core.timing.engine.timings")
local OwnedProcess = require("core.process.adapters.owned_process")
local Paths = require("core.fs.engine.paths")
local AtspiFocus = require("platform.focus.atspi_focus")
local Logger = require("core.logger.engine.shim")
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local LOG = "platform.focus.atspi_focus_watch"
local MAX_FOCUS_OUTPUT_BYTES = require("ai.engine.policy.process_limits").defaults().max_output_bytes
local MAX_FRAMES = 128

-- The command that turns the session's accessibility switch back off. The
-- worker turns it on when it finds it off ("enabled_now"); every application
-- then publishes its accessibility tree for the rest of the session, which
-- costs memory and CPU for nothing once Ergopti has stopped.
local A11Y_RESTORE_ARGS = { "call", "--session", "--timeout", "2", "--dest", "org.a11y.Bus",
	"--object-path", "/org/a11y/bus", "--method", "org.freedesktop.DBus.Properties.Set",
	"org.a11y.Status", "IsEnabled", "<false>" }

--- Turns the session's accessibility switch back off through gdbus.
--- @return boolean restored
--- @return string|nil reason Why it could not be restored.
local function restore_accessibility_switch()
	local ShellRunner = require("core.process.adapters.shell_runner")
	if not ShellRunner.has_command("gdbus", true) then return false, "gdbus is not installed" end
	local words = { "gdbus" }
	for _, argument in ipairs(A11Y_RESTORE_ARGS) do words[#words + 1] = ShellRunner.quote(argument) end
	if ShellRunner.run(table.concat(words, " ") .. " >/dev/null 2>&1") ~= true then
		return false, "the accessibility bus refused the change"
	end
	return true
end

--- Allocates only daemon-owned FIFO endpoints with close-on-exec descriptors.
--- @return table transport
local function native_transport()
	local ffi = require("ffi")
	local uv = require("luv")
	ffi.cdef([[
		int mkfifo(const char *path, unsigned int mode);
		int open(const char *path, int flags, ...);
		long read(int fd, void *buffer, unsigned long count);
		long write(int fd, const void *buffer, unsigned long count);
		int close(int fd);
	]])
	local directory = assert(uv.fs_mkdtemp("/tmp/ergopti-focus-XXXXXX"))
	local transport = { directory = directory, events_path = directory .. "/events", control_path = directory .. "/control" }
	local events_fd, control_fd = nil, nil
	-- A failed close is ambiguous: Linux may already have released the number,
	-- so retrying it could close a different owner's descriptor.
	local close_ambiguous = false
	local files = {}
	local buffer = ffi.new("char[4096]")
	function transport.close()
		for _, descriptor in ipairs({ events_fd or -1, control_fd or -1 }) do
			if descriptor >= 0 then
				local called, result = pcall(ffi.C.close, descriptor)
				if not called or result ~= 0 then close_ambiguous = true end
			end
		end
		events_fd, control_fd = nil, nil
		return not close_ambiguous
	end
	function transport.cleanup()
		local accepted = true
		for path in pairs(files) do
			local ok, _, code = uv.fs_unlink(path)
			if ok or code == "ENOENT" then files[path] = nil else accepted = false end
		end
		if next(files) == nil and directory then
			local ok, _, code = uv.fs_rmdir(directory)
			if ok or code == "ENOENT" then directory = nil else accepted = false end
		end
		return accepted and directory == nil
	end
	local ok = pcall(function()
		assert(uv.fs_chmod(directory, 448)) -- 0700, independently of the caller's umask.
		for _, path in ipairs({ transport.events_path, transport.control_path }) do
			assert(ffi.C.mkfifo(path, 384) == 0, "private focus FIFO creation failed") -- 0600.
			files[path] = true
		end
		events_fd = ffi.C.open(transport.events_path, 2048 + 524288) -- O_RDONLY | O_NONBLOCK | O_CLOEXEC.
		assert(events_fd >= 0, "private focus output could not be opened")
		control_fd = ffi.C.open(transport.control_path, 2 + 2048 + 524288) -- O_RDWR | O_NONBLOCK | O_CLOEXEC.
		assert(control_fd >= 0, "private focus control could not be opened")
	end)
	if not ok then
		transport.error = "native endpoint allocation failed"
		transport.close()
		transport.cleanup()
		return transport
	end
	function transport.read()
		if events_fd == nil then return nil, "closed" end
		local count = tonumber(ffi.C.read(events_fd, buffer, 4096))
		if count > 0 then return ffi.string(buffer, count) end
		if count == 0 then return nil, "eof" end
		local code = ffi.errno()
		if code == 11 then return nil, "again" end -- EAGAIN.
		if code == 4 then return "" end -- EINTR retries within the pump's work bound.
		return nil, "read failed"
	end
	function transport.request(request, selection)
		if control_fd == nil then return false end
		local encoded = (selection == true and "S" or "R") .. tostring(request) .. "\n"
		return ffi.C.write(control_fd, encoded, #encoded) == #encoded
	end
	function transport.command()
		local executable = assert(uv.exepath(), "native interpreter identity unavailable")
		local shared_lua = assert(Paths.shared_root(), "shared Lua library unavailable")
		return executable, { Paths.driver_root() .. "/platform/focus/atspi_focus_watch_worker.lua",
			transport.events_path, tostring(uv.os_getpid()),
			tostring(Timings.ms("privacy", "focus_settle_ms")), transport.control_path, shared_lua }
	end
	return transport
end

--- Creates one independently owned native focus watcher.
--- Test transports model native ownership without requiring LuaJIT or libatspi.
--- @param options table|nil { now_ms?, create_transport?, start_process?, restore_accessibility? }
--- @return table watcher
function M.new(options)
	options = options or {}
	local now_ms = options.now_ms or Monotonic.now_ms
	local create_transport = options.create_transport or native_transport
	local start_process = options.start_process or OwnedProcess.start
	local restore_accessibility = options.restore_accessibility or restore_accessibility_switch
	local lease_ms = Timings.ms("privacy", "atspi_probe_timeout_ms")
	local barrier_ms = Timings.ms("privacy", "focus_barrier_timeout_ms")
	local pause = options.pause or function()
		require("luv").sleep(Timings.ms("privacy", "focus_pump_sleep_ms"))
	end
	local watcher = {}
	local transport, operation, callback = nil, nil, nil
	local active, ready, failed = false, false, false
	local receipt, last_at, sequence, request = nil, nil, 0, 0
	local pending, received = "", false
	local answered_request, answered_at = -1, nil
	-- When the latest request was sent, so poll() renews one left unanswered.
	local requested_at = nil
	-- The kind of the answer to answered_request: "snapshot", "unknown" or
	-- "absent" (the focused window is on no application of the bus).
	local answered_kind = nil
	-- The selected length the answer to answered_request carried: only a
	-- selection request's snapshot has one, nil otherwise.
	local answered_selected = nil
	-- The session's accessibility switch as the worker found it.
	local accessibility = nil
	-- Whether this watcher's worker turned the switch on, so stop() turns it
	-- back off. start() does not clear it: a later worker would find the switch
	-- on ("enabled") only because this one turned it on.
	local switched_on = false
	local cleanup_ok = true
	-- Whether a caret frame arrived since take_caret_move() last answered.
	local caret_moved = false
	-- The field of the last receipt, which the published caret belongs to.
	local caret_field = nil

	local function publish(snapshot)
		local changed = (receipt == nil) ~= (snapshot == nil)
			or (receipt ~= nil and snapshot ~= nil
				and (receipt.bus ~= snapshot.bus or receipt.path ~= snapshot.path or receipt.role ~= snapshot.role))
		receipt = snapshot
		AtspiFocus._publish_resident_snapshot(snapshot)
		-- The caret goes with its field, not with one receipt: a refresh withdraws
		-- the receipt and then confirms the same field, whose worker has no caret
		-- move to report again. cached_caret() answers for the live receipt only.
		if snapshot and (caret_field == nil or caret_field.bus ~= snapshot.bus or caret_field.path ~= snapshot.path) then
			AtspiFocus._publish_resident_caret(nil)
			caret_field, caret_moved = { bus = snapshot.bus, path = snapshot.path }, false
		end
		if callback and changed then callback(snapshot) end
	end
	local function cleanup()
		if operation and not operation:is_settled() then return false end
		if transport then
			local closed = transport.close() == true
			local removed = transport.cleanup() == true
			cleanup_ok = closed and removed
			if cleanup_ok then transport = nil end
		end
		return cleanup_ok and transport == nil
	end
	--- A revocation listener cannot borrow cancellation or endpoint ownership.
	--- The receipt is cleared before notification; retire its exact native owner
	--- even when a consumer refuses the accompanying logical-state update.
	local function retire()
		local notified, failure = pcall(publish, nil)
		if operation then operation:cancel() end
		local retired = cleanup()
		if not notified then
			pcall(Logger.error, LOG, "Native focus revocation listener failed: %s", ErrorDescription.describe(failure))
		end
		return retired
	end
	local function fail(reason)
		if not failed then Logger.warn(LOG, "Native focus authority withheld (%s).", reason) end
		failed, ready = true, false
		retire()
	end

	--- Registers the single privacy owner before starting the native listener.
	--- @param listener function Receives a detached native receipt or nil.
	function watcher.on_change(listener)
		assert(callback == nil and not active and type(listener) == "function", "focus watcher listener already initialized")
		callback = listener
	end

	--- Starts one exact helper, refusing a new generation until old debt settles.
	--- @return boolean started
	function watcher.start()
		if active or not cleanup() then return false end
		active, ready, failed = true, false, false
		operation = nil
		receipt, last_at, sequence, request, pending, received = nil, nil, 0, 0, "", false
		answered_request, answered_at, answered_kind, requested_at = -1, nil, nil, nil
		answered_selected = nil
		-- A new worker reads the caret itself: none of an earlier one is kept.
		caret_field, caret_moved = nil, false
		watcher.started_at = now_ms()
		local ok, owned = pcall(create_transport)
		if not ok or type(owned) ~= "table" then fail("transport unavailable"); return false end
		transport = owned
		if transport.error then fail(transport.error); return false end
		local commanded, executable, arguments = pcall(transport.command)
		if not commanded then fail("interpreter unavailable"); return false end
		local ended = false
		local spawned, child = pcall(start_process, executable, arguments, {
			owner = "accessibility-focus-watch", capture_tail = true,
			max_output_bytes = MAX_FOCUS_OUTPUT_BYTES, cwd = Paths.driver_root(),
		}, function()
			ended = true
			if operation then fail("worker exited") end
		end)
		operation = spawned and child or nil
		if operation then operation:on_settled(cleanup) end
		if not operation or operation.started ~= true or ended then fail("worker dispatch refused"); return false end
		return true
	end

	local function consume(message)
		local now = now_ms()
		if type(message) ~= "table" or type(message.sequence) ~= "number" or message.sequence % 1 ~= 0
			or message.sequence ~= sequence + 1 or type(message.at_ms) ~= "number"
			or message.at_ms ~= message.at_ms or message.at_ms < 0 or message.at_ms > now
			or type(message.request) ~= "number" or message.request % 1 ~= 0 or message.request < 0
			or message.request > request then return false end
		if last_at and message.at_ms < last_at then return false end
		local kind, candidate = message.kind, nil
		if kind == "snapshot" then
			if not ready or type(message.role) ~= "number" or message.role < 0 or message.role % 1 ~= 0
				or type(message.active_scope) ~= "boolean" then return false end
			if message.selected ~= nil and (type(message.selected) ~= "number" or message.selected < 0
				or message.selected % 1 ~= 0) then return false end
			if message.active_scope == true and type(message.bus) == "string" and message.bus:match("^:%d+%.%d+$")
				and type(message.path) == "string" and message.path:match("^/[%w_/]+$") then
				candidate = { role = message.role, bus = message.bus, path = message.path }
			end
		elseif kind == "caret" then
			-- Geometry of the focused field's caret, never text. Integers in
			-- screen pixels, a positive height and a non-negative width.
			for _, field in ipairs({ "x", "y", "w", "h" }) do
				local value = message[field]
				if type(value) ~= "number" or value % 1 ~= 0 or math.abs(value) > 1000000 then return false end
			end
			if message.h <= 0 or message.w < 0 then return false end
		elseif kind ~= "ready" and kind ~= "heartbeat" and kind ~= "unknown" and kind ~= "absent" then return false end
		if kind == "ready" and message.accessibility ~= nil and message.accessibility ~= "enabled"
			and message.accessibility ~= "enabled_now" and message.accessibility ~= "unavailable" then return false end
		sequence, last_at = message.sequence, message.at_ms
		if kind == "ready" then
			-- Both ends are open now. Unlink the private names before admitting
			-- input, so an unclean daemon death leaves no FIFO or directory.
			if transport.cleanup() ~= true then return false end
			ready = true
			accessibility = message.accessibility
			if accessibility == "enabled_now" then
				switched_on = true
				Logger.info(LOG, "Accessibility (AT-SPI) was off in this session: switched on, so applications report their focused field.")
			elseif accessibility == "unavailable" then
				Logger.warn(LOG, "The session's accessibility switch (org.a11y.Status) could not be read; applications that report fields only while it is on stay unchecked.")
			end
		end
		if now - message.at_ms > lease_ms then
			-- A busy daemon can accumulate honest old frames while its resident
			-- remains healthy. Retire their authority, retaining the exact owner
			-- so only a new matching admission request can restore the verdict.
			publish(nil)
			return true
		end
		if kind == "caret" then
			-- Kept with the field it belongs to; a caret without a live focus
			-- receipt has no field to belong to.
			AtspiFocus._publish_resident_caret(receipt and { x = message.x, y = message.y, w = message.w,
				h = message.h, bus = receipt.bus, path = receipt.path } or nil)
			caret_moved = receipt ~= nil
			return true
		end
		if kind == "ready" or message.request ~= request or kind == "heartbeat" then return true end
		answered_request, answered_at, answered_kind = request, message.at_ms, kind
		answered_selected = kind == "snapshot" and message.selected or nil
		publish(kind == "snapshot" and candidate or nil)
		return true
	end

	--- Drains only a bounded number of already-available native messages.
	--- @return boolean available
	function watcher.pump()
		if not active or failed or not transport then return false end
		if operation and not operation:is_running() then fail("worker unavailable"); return false end
		local bytes, frames, exhausted = 0, 0, false
		for read = 1, MAX_FRAMES do
			-- A previous bounded drain may retain complete frames even when the
			-- pipe has no new bytes. Consume those before requesting another read.
			while frames < MAX_FRAMES do
				local newline = pending:find("\n", 1, true)
				if not newline then break end
				local line = pending:sub(1, newline - 1)
				pending = pending:sub(newline + 1)
				frames = frames + 1
				local ok, message = pcall(Json.decode, line)
				if not ok or not consume(message) then fail("invalid native receipt"); break end
			end
			if failed then break end
			if frames == MAX_FRAMES then exhausted = true; break end
			local chunk, status = transport.read()
			if chunk == nil then
				if status ~= "again" and not (status == "eof" and not received) then fail("output ended") end
				break
			end
			received = true
			bytes = bytes + #chunk
			pending = pending .. chunk
			if bytes > MAX_FOCUS_OUTPUT_BYTES or #pending > MAX_FOCUS_OUTPUT_BYTES then fail("output exceeded bound"); break end
			if read == MAX_FRAMES then exhausted = true end
		end
		if exhausted and not failed then
			-- Work limits defer honest backlog; they do not corrupt its owner.
			-- Unread frames may revoke the field, so no earlier answer can admit
			-- input until a later bounded drain obtains a fresh matching receipt.
			publish(nil)
			return false
		end
		local fresh = last_at ~= nil and now_ms() - last_at <= lease_ms
		if not fresh then publish(nil) end
		return ready and not failed and fresh
	end

	--- Whether the focused field's caret moved since the last call. Frames only
	--- set this flag: they are drained on the keystroke path too (barrier), where
	--- no window may be moved. The event loop asks here once its keys are
	--- pumped, and however many moves were drained make one tooltip move.
	--- @return boolean moved
	function watcher.take_caret_move()
		local moved = caret_moved
		caret_moved = false
		return moved
	end

	--- Invalidates locally before requesting a fresh resident traversal.
	--- @return boolean requested
	function watcher.invalidate()
		publish(nil)
		if not active or failed or not transport then return false end
		request, requested_at = request + 1, now_ms()
		if not transport.request(request) then fail("refresh request refused"); return false end
		return true
	end

	--- Sends one request and waits for its fresh answer within the budget.
	--- @param budget_ms number|nil Answer deadline; nil for the input budget.
	--- @param selection boolean True asks the focused field's selected length too.
	--- @return boolean answered
	local function await(budget_ms, selection)
		assert(budget_ms == nil or (type(budget_ms) == "number" and budget_ms > 0
			and budget_ms % 1 == 0 and budget_ms <= lease_ms), "focus barrier budget refused")
		watcher.pump()
		if not ready or failed or not transport then return false end
		request, requested_at = request + 1, now_ms()
		if not transport.request(request, selection) then fail("admission request refused"); return false end
		local deadline = now_ms() + (budget_ms or barrier_ms)
		while true do
			-- The scheduler may resume a one-millisecond pause after the budget.
			-- Drain once without waiting, accepting only a response the worker
			-- actually emitted before the deadline and whose source lease holds.
			watcher.pump()
			if failed then return false end
			if answered_request == request then
				if answered_at <= deadline and now_ms() - answered_at <= lease_ms then return true end
				break
			end
			if now_ms() > deadline then break end
			pause()
		end
		publish(nil)
		return false
	end

	--- Obtains a causally fresh resident answer before logical input collection.
	--- Timeout withholds logical collection and never starts a second process.
	--- An input callback keeps the short default budget, since a physical key
	--- waits on it. An output boundary may pass a longer one, up to the lease of
	--- a receipt: the application is then still busy with the keys just sent to
	--- it, and a refusal there aborts the whole injection.
	--- @param budget_ms number|nil Answer deadline; nil for the input budget.
	--- @return table|nil receipt
	function watcher.barrier(budget_ms)
		if not await(budget_ms, false) then return nil end
		return watcher.snapshot()
	end

	--- How many characters the focused field holds selected, asked only when a
	--- replacement fires in a browser: an address bar selects its inline
	--- completion after the caret and the first Backspace only clears it. The
	--- worker reads the selection's offsets, never its text. The answer is also
	--- a fresh barrier receipt.
	--- @param budget_ms number|nil Answer deadline; nil for the input budget.
	--- @return integer|nil length nil without a fresh answer or a readable field.
	function watcher.selection_length(budget_ms)
		if not await(budget_ms, true) or not watcher.snapshot() then return nil end
		return answered_selected
	end

	--- Answers without waiting, for an input callback once the worker let a
	--- barrier's budget pass: drains what it sent and returns the receipt of a
	--- fresh answer to the latest request. With none, one request stays
	--- outstanding, renewed after a lease, so a later key finds its answer.
	--- @return table|nil receipt The fresh answer's receipt.
	--- @return boolean answered Whether the latest request has a fresh answer.
	function watcher.poll()
		watcher.pump()
		if not ready or failed or not transport then return nil, false end
		if answered_request == request then
			if answered_at ~= nil and now_ms() - answered_at <= lease_ms then return watcher.snapshot(), true end
		elseif requested_at ~= nil and now_ms() - requested_at <= lease_ms then
			return nil, false
		end
		request, requested_at = request + 1, now_ms()
		if not transport.request(request) then fail("admission request refused") end
		return nil, false
	end

	--- Whether the latest request has a fresh answer, from RAM only.
	--- @return boolean answered
	function watcher.answered()
		return answered_request == request and answered_at ~= nil and now_ms() - answered_at <= lease_ms
	end

	--- Returns the last live, exact focused-control receipt without native work.
	--- @return table|nil receipt
	function watcher.snapshot()
		if not ready or failed or not receipt or last_at == nil or now_ms() - last_at > lease_ms then return nil end
		return { role = receipt.role, bus = receipt.bus, path = receipt.path }
	end

	--- Says, from RAM only, what authority the watcher holds over the focus.
	--- @return string "field" (a fresh exact receipt), "absent" (the worker's
	--- fresh answer to the latest request: the focused window is on no
	--- application of the bus), "unanswered" (no fresh answer to the latest
	--- request, or an inconclusive one) or "unavailable" (no running worker).
	function watcher.authority()
		if not active or failed or not transport or not ready then return "unavailable" end
		if watcher.snapshot() then return "field" end
		if answered_request == request and answered_kind == "absent" and answered_at ~= nil
			and now_ms() - answered_at <= lease_ms then return "absent" end
		return "unanswered"
	end

	--- The session's accessibility switch as the worker found it at startup.
	--- @return string|nil "enabled", "enabled_now", "unavailable" or nil before readiness.
	function watcher.accessibility() return accessibility end

	--- Waits only during daemon startup, before entering the native event loop.
	--- @return boolean ready
	function watcher.wait_ready()
		local ok, uv = pcall(require, "luv")
		if not ok or not active then return false end
		watcher.started_at = now_ms()
		while now_ms() - watcher.started_at <= lease_ms do
			uv.run("nowait")
			if watcher.pump() then return true end
			if failed then return false end
			uv.sleep(Timings.ms("privacy", "focus_pump_sleep_ms"))
		end
		publish(nil)
		return false
	end

	--- Fences publications and retains physical cleanup debt until acknowledged.
	--- @return boolean settled
	--- Turns the session's accessibility switch back off when one of this
	--- watcher's workers turned it on: Ergopti leaves the session as it found it.
	--- A refusal is logged, never retried, and does not hold the shutdown.
	function watcher.stop()
		active, ready = false, false
		local retired = retire()
		if switched_on then
			switched_on = false
			Logger.info(LOG, "Turning the session's accessibility switch back off: Ergopti turned it on.")
			local called, restored, reason = pcall(restore_accessibility)
			if called and restored == true then
				Logger.success(LOG, "The session's accessibility switch is off again, as Ergopti found it.")
			else
				Logger.warn(LOG, "The session's accessibility switch stays on: %s.",
					called and tostring(reason or "not restored") or ErrorDescription.describe(restored))
			end
		end
		return retired
	end

	--- Returns physical process, descriptor and private-directory settlement.
	--- @return boolean settled
	function watcher.is_settled() return cleanup() end

	return watcher
end

return M
