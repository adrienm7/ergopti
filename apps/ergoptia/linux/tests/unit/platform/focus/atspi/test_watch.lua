--- tests/unit/platform/focus/atspi/test_watch.lua

--- ==============================================================================
--- MODULE: Resident Focus Watch Privacy Regression Tests
--- DESCRIPTION:
--- Exercises exact native receipt ownership, bounded fresh input admission and
--- physical retirement. Same-window transitions cannot borrow an old ordinary
--- field's verdict, including before delayed focus notifications are delivered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Watch = require("platform.focus.atspi_focus_watch")
local Guard = require("metrics.engine.focus_guard")

helpers.describe("native focus descriptor close receipts", function()
	for _, refused in ipairs({ 41, 42, "throw" }) do
		helpers.it("retains ambiguous close debt for descriptor " .. refused, function()
			local saved_ffi, saved_uv = package.loaded.ffi, package.loaded.luv
			local calls, next_fd = {}, 40
			local ffi = { cdef = function() end, new = function() return {} end, C = {
				mkfifo = function() return 0 end,
				open = function() next_fd = next_fd + 1; return next_fd end,
				close = function(fd)
					calls[#calls + 1] = fd
					if refused == "throw" and fd == 41 then error("injected close exception") end
					return fd == refused and -1 or 0
				end,
			} }
			local uv = { fs_mkdtemp = function() return "/private-focus" end, fs_chmod = function() return true end,
				fs_unlink = function() return true end, fs_rmdir = function() return true end }
			local ok, err = xpcall(function()
				package.loaded.ffi, package.loaded.luv = ffi, uv
				local name, create = debug.getupvalue(Watch.new, 2)
				assert(name == "native_transport", "test must exercise the actual native transport")
				local transport = create()
				helpers.assert_eq(transport.close(), false)
				helpers.assert_eq(transport.cleanup(), true, "endpoint paths can be removed independently")
				helpers.assert_eq(transport.close(), false, "a prior ambiguous native close remains unsettled")
				helpers.assert_eq(calls, { 41, 42 }, "an ambiguous fd must never be closed again")
			end, debug.traceback)
			package.loaded.ffi, package.loaded.luv = saved_ffi, saved_uv
			if not ok then error(err, 0) end
		end)
	end
end)

--- Requires a literal false admission result.
local function assert_false(value, message) helpers.assert_eq(value, false, message) end

--- Builds a deterministic private transport and separately settled child.
--- @return table fixture
local function fixture()
	local state = { now = 1000, sequence = 0, request = 0, queue = {}, changes = {},
		running = true, settled = false, closed = 0, removed = 0, started = 0, role = 61, path = "/field/one" }
	local transport = {}
	local operation = { started = true }
	function operation:is_running() return state.running end
	function operation:is_settled() return state.settled end
	function operation:on_settled(callback) state.on_settled = callback end
	function operation:cancel() state.running = false; state.cancelled = true; return state.settled end
	function transport.command() return "luajit", {} end
	function transport.close() state.closed = state.closed + 1; return true end
	function transport.cleanup()
		state.removed = state.removed + 1
		return state.cleanup_refused ~= true
	end
	function transport.read()
		if #state.queue > 0 then return table.remove(state.queue, 1) end
		return nil, state.eof and "eof" or "again"
	end
	function state.message(kind, fields)
		state.sequence = state.sequence + 1
		local message = { kind = kind, sequence = state.sequence, request = state.request, at_ms = state.now }
		if kind == "snapshot" then
			message.role, message.active_scope, message.bus, message.path = state.role, true, ":1.2", state.path
		end
		for key, value in pairs(fields or {}) do message[key] = value end
		state.queue[#state.queue + 1] = Json.encode(message) .. "\n"
	end
	function transport.request(request)
		state.request = request
		if state.answer then state.message("snapshot") end
		return state.write_refused ~= true
	end
	state.watch = Watch.new({ on_session_left = function() state.left = (state.left or 0) + 1 end, now_ms = function() return state.now end,
		create_transport = function() return transport end,
		start_process = function() state.started = state.started + 1; state.settled = false; return operation end,
		pause = function() state.now = state.now + 1; if state.on_pause then state.on_pause() end end,
		restore_accessibility = function()
			state.restored = (state.restored or 0) + 1
			if state.restore_refused then return false, "injected refusal" end
			return true
		end,
	})
	function state.ready()
		helpers.assert_true(state.watch.start())
		state.message("ready")
		state.message("snapshot")
		helpers.assert_true(state.watch.pump())
	end
	function state.retire()
		state.settled = true
		if state.on_settled then state.on_settled() end
	end
	return state
end





-- ===========================================
-- ===========================================
-- ======= 1/ Native Receipt Authority =======
-- ===========================================
-- ===========================================

helpers.describe("AT-SPI focus watcher: current native authority", function()
	helpers.it("notifies when path and role boundaries collide in concatenation", function()
		local state = fixture()
		state.path, state.role = "/a1", 2
		state.watch.on_change(function(snapshot) state.changes[#state.changes + 1] = snapshot or false end)
		state.ready()
		state.path, state.role = "/a", 12
		state.message("snapshot")
		helpers.assert_true(state.watch.pump())
		helpers.assert_eq(#state.changes, 2, "a distinct focus must notify listeners")
		helpers.assert_eq(state.changes[2].path, "/a")
		helpers.assert_eq(state.changes[2].role, 12)
	end)

	helpers.it("imports the native worker without changing the caller's JIT policy", function()
		local available, jit = pcall(require, "jit")
		local before = nil
		if available then before = jit.status() end
		local name = "platform.focus.atspi_focus_watch_worker"
		local previous = package.loaded[name]
		package.loaded[name] = nil
		local loaded, worker = pcall(require, name)
		package.loaded[name] = previous
		helpers.assert_true(loaded)
		helpers.assert_eq(type(worker.run), "function")
		if available then helpers.assert_eq(jit.status(), before) end
	end)

	helpers.it("publishes same-window ordinary/password/control changes without a keyboard navigation event", function()
		local state = fixture()
		state.watch.on_change(function(snapshot) state.changes[#state.changes + 1] = snapshot or false end)
		state.ready()
		state.message("unknown")
		state.role, state.path = 40, "/field/password"
		state.message("snapshot")
		helpers.assert_true(state.watch.pump())
		helpers.assert_eq(state.changes[2], false)
		helpers.assert_eq(state.watch.snapshot().role, 40)
		state.role, state.path = 61, "/field/two"
		state.message("snapshot")
		state.watch.pump()
		helpers.assert_eq(state.watch.snapshot().path, "/field/two")
		helpers.assert_eq(state.started, 1, "transitions reuse the exact resident child")
	end)

	helpers.it("keeps programmable destination ownership on the resident receipt and clears it on unknown", function()
		local state = fixture()
		state.ready()
		local destination = require("hotstrings.adapters.user_hotstring_destination")
		helpers.assert_eq(destination.capture().path, "/field/one")
		state.message("unknown")
		state.watch.pump()
		helpers.assert_nil(destination.capture(), "unknown must retire the shared programmable destination")
	end)

	helpers.it("rejects source-stale backlog instead of renewing it from receive time", function()
		local state = fixture()
		state.ready()
		state.message("heartbeat")
		state.now = state.now + 1001
		assert_false(state.watch.pump())
		helpers.assert_nil(state.watch.snapshot())
		helpers.assert_nil(state.cancelled, "stale authority cannot cancel a potentially healthy resident")
	end)

	helpers.it("discards aged backlog without killing a healthy resident's fresh admission", function()
		local state = fixture()
		state.ready()
		state.message("snapshot")
		state.now = state.now + 1500
		state.message("heartbeat")
		helpers.assert_true(state.watch.pump(), "the newest source heartbeat proves the resident remains available")
		helpers.assert_nil(state.watch.snapshot(), "a new heartbeat cannot renew an old field verdict")
		helpers.assert_nil(state.cancelled, "an aged queued answer must not terminate the live owner")
		state.answer = true
		helpers.assert_eq(state.watch.barrier().role, 61, "only a fresh matching request may reopen input")
	end)

	helpers.it("recovers from parent scheduling silence using a causally fresh resident response", function()
		local state = fixture()
		state.ready()
		state.now = state.now + 1500
		assert_false(state.watch.pump())
		helpers.assert_nil(state.watch.snapshot())
		helpers.assert_nil(state.cancelled)
		state.answer = true
		helpers.assert_eq(state.watch.barrier().role, 61)
		helpers.assert_eq(state.started, 1, "recovery must keep the same exact resident child")
	end)

	helpers.it("withholds an aged answer for the current request even when a fresh heartbeat follows", function()
		local state = fixture()
		state.ready()
		helpers.assert_nil(state.watch.barrier())
		local captured_at = state.now
		state.now = state.now + 1500
		state.message("snapshot", { at_ms = captured_at })
		state.message("heartbeat")
		helpers.assert_true(state.watch.pump())
		helpers.assert_nil(state.watch.snapshot(), "neither stale matching answers nor heartbeats admit input")
		helpers.assert_nil(state.cancelled)
		state.answer = true
		helpers.assert_eq(state.watch.barrier().role, 61)
	end)

	helpers.it("keeps malformed aged frames fatal instead of treating them as harmless stale data", function()
		local state = fixture()
		state.ready()
		state.message("snapshot", { role = "invalid" })
		state.now = state.now + 1500
		assert_false(state.watch.pump())
		helpers.assert_true(state.cancelled)
	end)

	helpers.it("(focus-backlog) defers honest queued heartbeats across the pump frame budget", function()
		local state = fixture()
		state.ready()
		-- A blocking tray dialog leaves the resident alive. Native pipe reads
		-- coalesce its ordinary heartbeat frames while the daemon is occupied.
		for _ = 1, 129 do state.now = state.now + 250; state.message("heartbeat") end
		local bytes = table.concat(state.queue)
		state.queue = {}
		for offset = 1, #bytes, 4096 do
			state.queue[#state.queue + 1] = bytes:sub(offset, offset + 4095)
		end
		state.watch.pump()
		helpers.assert_nil(state.cancelled, "the work budget cannot turn an honest backlog into fatal protocol corruption")
		helpers.assert_nil(state.watch.snapshot(), "old fields remain revoked while queued heartbeats drain")
		state.answer = true
		helpers.assert_eq(state.watch.barrier().role, 61, "only a fresh matching response can restore collection")
		helpers.assert_eq(state.started, 1, "backlog recovery must retain the original native helper")
	end)

	helpers.it("(focus-backlog) withholds an answer when a newer unknown frame exceeds this drain", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.on_pause = nil
			state.message("snapshot")
			for _ = 1, 127 do state.message("heartbeat") end
			state.message("unknown")
			local bytes = table.concat(state.queue)
			state.queue = {}
			for offset = 1, #bytes, 4096 do state.queue[#state.queue + 1] = bytes:sub(offset, offset + 4095) end
		end
		helpers.assert_nil(state.watch.barrier(), "the early answer cannot outrun an unread native revocation")
		helpers.assert_nil(state.watch.snapshot())
		helpers.assert_nil(state.cancelled)
		state.watch.pump()
		helpers.assert_nil(state.watch.snapshot(), "the next pump must drain retained frames without new pipe data")
		state.answer, state.role = true, 40
		helpers.assert_eq(state.watch.barrier().role, 40, "fresh password authority must not borrow the older ordinary field")
	end)

	helpers.it("(focus-backlog) keeps a malformed deferred native frame fatal on the next drain", function()
		local state = fixture()
		state.ready()
		for _ = 1, 128 do state.message("heartbeat") end
		state.queue[#state.queue + 1] = "invalid-json\n"
		local bytes = table.concat(state.queue)
		state.queue = {}
		for offset = 1, #bytes, 4096 do state.queue[#state.queue + 1] = bytes:sub(offset, offset + 4095) end
		state.watch.pump()
		helpers.assert_nil(state.cancelled, "an honest bounded prefix is deferred without cancelling its helper")
		helpers.assert_nil(state.watch.snapshot())
		assert_false(state.watch.pump())
		helpers.assert_true(state.cancelled, "malformed data remains fatal after crossing the work boundary")
	end)

	for name, malformed in pairs({ rollback = { sequence = 1 }, future = { at_ms = 2000 },
		request = { request = 9 }, fractional = { role = 40.5 }, role_type = { role = "61" } }) do
		helpers.it("withholds invalid native " .. name .. " receipts", function()
			local state = fixture()
			state.ready()
			state.message("snapshot", malformed)
			assert_false(state.watch.pump())
			helpers.assert_nil(state.watch.snapshot())
		end)
	end

	helpers.it("does not admit a field without exact active native identity", function()
		local state = fixture()
		state.ready()
		state.message("snapshot", { active_scope = false })
		state.watch.pump()
		helpers.assert_nil(state.watch.snapshot())
		state.message("heartbeat")
		state.watch.pump()
		helpers.assert_nil(state.watch.snapshot(), "heartbeats cannot reopen an unknown focus")
	end)

	helpers.it("bounds malformed and overlong output without spinning", function()
		for _, value in ipairs({ "invalid-json\n", string.rep("x", 65537) }) do
			local state = fixture()
			state.ready()
			state.queue[#state.queue + 1] = value
			assert_false(state.watch.pump())
			helpers.assert_true(state.cancelled)
		end
	end)
end)





-- =========================================
-- =========================================
-- ======= 2/ Fresh Input Admission ========
-- =========================================
-- =========================================

helpers.describe("AT-SPI focus watcher: causal input barrier", function()
	helpers.it("reads a fresh role before collection even when no focus notification arrived", function()
		local state = fixture()
		state.ready()
		helpers.assert_eq(state.watch.snapshot().role, 61)
		state.answer, state.role, state.path = true, 40, "/field/password"
		local answer = state.watch.barrier()
		helpers.assert_eq(answer.role, 40, "admission cannot reuse the old ordinary snapshot")
		helpers.assert_eq(state.request, 1)
		helpers.assert_eq(state.started, 1, "freshness must not fork another helper")
	end)

	helpers.it("withholds on a short barrier timeout and refuses the previous request's delayed answer", function()
		local state = fixture()
		state.ready()
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_true(state.now <= 1021, "input may not wait for the one-second probe deadline")
		state.message("snapshot")
		helpers.assert_nil(state.watch.barrier(), "a late earlier answer cannot authorize a later sample")
		helpers.assert_nil(state.watch.snapshot())
	end)

	helpers.it("(linux-output-barrier-budget) admits a slower answer only within the budget its caller passes", function()
		local lease = require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms")
		for _, budget in ipairs({ "input", lease }) do
			local state = fixture()
			state.ready()
			-- The application answers 100 ms late, as GTK does while it still draws
			-- the Backspaces an expansion just sent it.
			state.on_pause = function()
				if state.now == 1100 then state.message("snapshot") end
			end
			local answer = state.watch.barrier(budget ~= "input" and budget or nil)
			if budget == "input" then
				helpers.assert_nil(answer, "an input callback still waits no longer than its short budget")
			else
				helpers.assert_eq(answer and answer.role, 61, "an output boundary admits the late fresh answer")
			end
		end
		local state = fixture()
		state.ready()
		for _, refused in ipairs({ 0, 1.5, lease + 1, "20" }) do
			assert_false((pcall(state.watch.barrier, refused)), "a budget beyond the receipt lease is refused")
		end
	end)

	helpers.it("admits an on-time native answer when the parent resumes after its deadline", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.now = 1030
		end
		helpers.assert_eq(state.watch.barrier().role, 61)
		helpers.assert_eq(state.now, 1030, "the final drain must not wait again")
	end)

	helpers.it("refuses a matching native response emitted after the admission deadline", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1021.527 })
			state.now = 1030
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_nil(state.watch.snapshot())
	end)

	helpers.it("does not let a new heartbeat renew an expired on-time barrier answer", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.now = 2500
			state.message("heartbeat")
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_nil(state.watch.snapshot())
	end)

	helpers.it("refuses an on-time queued answer after its native owner has exited", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.now, state.running = 1030, false
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_true(state.cancelled)
	end)

	helpers.it("refuses an on-time queued answer when its native pipe ends before the final drain", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.now, state.eof = 1030, true
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_true(state.cancelled)
	end)

	helpers.it("keeps a later malformed native frame fatal during the final bounded drain", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.queue[#state.queue + 1] = "invalid-json\n"
			state.now = 1030
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_true(state.cancelled)
	end)

	helpers.it("retains a newer unknown verdict after an on-time queued ordinary answer", function()
		local state = fixture()
		state.ready()
		state.on_pause = function()
			state.message("snapshot", { at_ms = 1005 })
			state.now = 1030
			state.message("unknown")
		end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_nil(state.watch.snapshot())
	end)

	helpers.it("resets logical text and closes metrics on a same-window programmatic password", function()
		local state = fixture()
		local epoch, secure, resets = 0, true, 0
		local detector = {
			invalidateFocus = function() epoch = epoch + 1; secure = true; return epoch end,
			publishFocus = function(role, requested) if requested ~= epoch then return false end; secure = role == 40; return true end,
			isSecureField = function() return secure end,
		}
		local metric_secure = true
		local guard = Guard.new({ watch = state.watch, detector = detector,
			keystats = { set_secure_field = function(value) metric_secure = value end },
			now_ms = function() return state.now end, reset_text = function() resets = resets + 1 end })
		state.ready()
		state.answer = true
		assert_false(guard.blocks_text())
		assert_false(metric_secure)
		local before, requested = resets, state.request
		state.role, state.path = 40, "/field/password"
		-- The worker's listener reports the programmatic move by itself: an
		-- unknown frame at the focus event, then the new field's receipt.
		state.message("unknown"); state.message("snapshot")
		helpers.assert_true(guard.blocks_text())
		helpers.assert_true(metric_secure)
		helpers.assert_true(resets > before)
		state.role, state.path = 61, "/field/two"
		state.message("unknown"); state.message("snapshot")
		assert_false(guard.blocks_text())
		assert_false(metric_secure)
		helpers.assert_eq(state.request, requested, "a key's check sends the worker no query")
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Physical Retirement ========
-- =======================================
-- =======================================

helpers.describe("AT-SPI focus watcher: native lifecycle", function()
	helpers.it("focus-retirement-listener-native: retires real processes and FIFOs after observer refusal", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		-- The production transport uses LuaJIT FFI; both suite ABIs qualify that
		-- actual driver runtime instead of fabricating a stock-Lua native backend.
		-- Default Linux sessions need not export TMPDIR; the native temp owner
		-- must still allocate private, uniquely owned fixture directories.
		local runtime, native_environment = "luajit", ""
		if rawget(_G, "jit") then
			-- Reuse the actual JIT interpreter and its admitted provider paths.
			-- Minimal distributions build luv outside the interpreter defaults.
			runtime = assert(require("core.process.interpreter").from_arguments(arg))
			native_environment = " LUA_CPATH=" .. quote(package.cpath)
		end
		-- A stock-Lua parent cannot lend its foreign native-module ABI to JIT.
		local status = os.execute("env -u TMPDIR -u LUA_PATH -u LUA_CPATH" .. native_environment .. " " .. quote(runtime) .. " "
			.. quote(root .. "/tests/hardware/run_focus_listener_retirement.lua") .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "native focus listener retirement must remain truthful")
	end)

	for _, trigger in ipairs({ "stop", "eof", "worker" }) do
		for _, failure_kind in ipairs({ "string", "foreign" }) do
			helpers.it("focus-retirement-listener: " .. trigger .. " retains cleanup after " .. failure_kind .. " notification failure", function()
				local state = fixture()
				local failure = failure_kind == "string" and "listener refusal" or setmetatable({}, {
					__tostring = function() error("foreign renderer refused") end,
				})
				state.watch.on_change(function(snapshot) if snapshot == nil then error(failure) end end)
				state.ready()
				local Logger = require("core.logger.engine.shim")
				local original_error, diagnostics = Logger.error, {}
				Logger.error = function(_, template, detail) diagnostics[#diagnostics + 1] = { template, detail } end
				local ok, result = pcall(function()
					if trigger == "stop" then return state.watch.stop() end
					if trigger == "eof" then state.eof = true else state.running = false end
					return state.watch.pump()
				end)
				Logger.error = original_error
				helpers.assert_true(ok, "notification refusal cannot prevent native cancellation")
				helpers.assert_eq(#diagnostics, 1, "the original listener refusal must remain observable once")
				helpers.assert_eq(diagnostics[1][1], "Native focus revocation listener failed: %s")
				helpers.assert_true(diagnostics[1][2]:find(failure_kind == "string" and "listener refusal" or "error object (table)", 1, true) ~= nil)
				assert_false(result, "physical cleanup still requires the original worker receipt")
				helpers.assert_true(state.cancelled, "the exact worker must receive cancellation despite its listener")
				helpers.assert_nil(state.watch.snapshot(), "revoked receipt must never regain authority")
				assert_false(state.watch.start(), "native cleanup debt forbids successor admission")
				helpers.assert_eq(state.closed, 0, "live worker retains its FIFO endpoints")
				state.retire()
				helpers.assert_true(state.watch.is_settled())
				helpers.assert_eq(state.closed, 1)
				helpers.assert_eq(state.removed, 2, "ready unlink and final retirement each retain their own receipt")
				helpers.assert_true(state.watch.stop(), "retired cleanup remains idempotent")
			end)
		end
	end

	helpers.it("distinguishes initial no-writer EOF from authority loss after a receipt", function()
		local state = fixture()
		state.eof = true
		helpers.assert_true(state.watch.start())
		assert_false(state.watch.pump())
		helpers.assert_nil(state.cancelled)
		state.eof = false
		state.message("ready")
		state.message("snapshot")
		state.watch.pump()
		state.eof = true
		assert_false(state.watch.pump())
		helpers.assert_true(state.cancelled)
	end)

	helpers.it("closes on startup stall or worker death without borrowing old insecure state", function()
		local state = fixture()
		state.watch.start()
		state.now = state.now + 1001
		assert_false(state.watch.pump())
		helpers.assert_nil(state.cancelled, "an unready but live listener may still complete startup")
		state.message("ready")
		state.message("snapshot")
		helpers.assert_true(state.watch.pump())
		local other = fixture()
		other.ready()
		other.running = false
		assert_false(other.watch.pump())
		helpers.assert_nil(other.watch.snapshot())
	end)

	helpers.it("retains process and endpoint cleanup debt until physical acknowledgment", function()
		local state = fixture()
		state.ready()
		assert_false(state.watch.stop())
		helpers.assert_eq(state.closed, 0, "a still-running child owns its endpoints")
		assert_false(state.watch.is_settled())
		assert_false(state.watch.start())
		state.cleanup_refused = true
		state.retire()
		assert_false(state.watch.is_settled())
		state.cleanup_refused = false
		helpers.assert_true(state.watch.is_settled(), "a transient unlink refusal is retryable")
		state.running = true
		helpers.assert_true(state.watch.start())
		helpers.assert_eq(state.started, 2)
	end)
end)




-- ===========================================
-- ===========================================
-- ======= 4/ Authority Reasons ==============
-- ===========================================
-- ===========================================

helpers.describe("AT-SPI focus watcher: the authority it holds", function()
	-- Field report, KDE Plasma Wayland, 2026-11-25: every withheld hotstring
	-- looked alike. The guard names the reason from this answer.
	helpers.it("(text-automation-window) names a window on no application of the bus as absent", function()
		local state = fixture()
		helpers.assert_eq(state.watch.authority(), "unavailable", "no worker yet")
		state.ready()
		helpers.assert_eq(state.watch.authority(), "field")
		state.on_pause = function()
			if not state.answered then state.answered = true; state.message("absent") end
		end
		helpers.assert_eq(state.watch.barrier(), nil)
		helpers.assert_eq(state.watch.authority(), "absent")
		state.answered = false
		state.on_pause = function()
			if not state.answered then state.answered = true; state.message("unknown") end
		end
		helpers.assert_eq(state.watch.barrier(), nil)
		helpers.assert_eq(state.watch.authority(), "unanswered", "an inconclusive walk is not an absent window")
	end)

	helpers.it("(text-automation-window) reports the session's accessibility switch from readiness", function()
		local state = fixture()
		helpers.assert_true(state.watch.start())
		state.message("ready", { accessibility = "enabled_now" })
		helpers.assert_true(state.watch.pump())
		helpers.assert_eq(state.watch.accessibility(), "enabled_now")
	end)

	helpers.it("(text-automation-window) refuses an unknown accessibility state", function()
		local state = fixture()
		helpers.assert_true(state.watch.start())
		state.message("ready", { accessibility = "maybe" })
		state.watch.pump()
		helpers.assert_eq(state.watch.authority(), "unavailable")
	end)
end)

helpers.describe("AT-SPI focus watcher: the session's accessibility switch at stop", function()
	helpers.it("(a11y-switch-restore) turns the switch back off when its worker turned it on", function()
		local state = fixture()
		helpers.assert_true(state.watch.start())
		state.message("ready", { accessibility = "enabled_now" })
		helpers.assert_true(state.watch.pump())
		state.retire()
		helpers.assert_true(state.watch.stop())
		helpers.assert_eq(state.restored, 1, "the switch Ergopti turned on is turned off at stop")
		helpers.assert_true(state.watch.stop())
		helpers.assert_eq(state.restored, 1, "a second stop restores nothing more")
	end)

	helpers.it("(a11y-switch-restore) leaves a switch it found on untouched", function()
		local state = fixture()
		helpers.assert_true(state.watch.start())
		state.message("ready", { accessibility = "enabled" })
		helpers.assert_true(state.watch.pump())
		state.retire()
		helpers.assert_true(state.watch.stop())
		helpers.assert_eq(state.restored, nil, "a screen reader's or the user's switch is not Ergopti's to turn off")
	end)

	helpers.it("(a11y-switch-restore) does not hold the shutdown on a refused restore", function()
		local state = fixture()
		state.restore_refused = true
		helpers.assert_true(state.watch.start())
		state.message("ready", { accessibility = "enabled_now" })
		helpers.assert_true(state.watch.pump())
		state.retire()
		helpers.assert_true(state.watch.stop(), "the process and pipes settled; the switch is only logged")
		helpers.assert_eq(state.restored, 1)
	end)
end)

helpers.describe("session lock and sleep through the focus worker", function()
	helpers.it("tells the listener, even late, and keeps the field's verdict", function()
		local state = fixture()
		state.ready()
		state.message("session_left")
		helpers.assert_true(state.watch.pump())
		helpers.assert_eq(state.left, 1)
		helpers.assert_true(state.watch.snapshot() ~= nil, "a lock is no focus change")
		state.message("session_left")
		state.now = state.now + 3600000
		state.watch.pump()
		helpers.assert_eq(state.left, 2, "read after the machine woke up")
	end)
end)
