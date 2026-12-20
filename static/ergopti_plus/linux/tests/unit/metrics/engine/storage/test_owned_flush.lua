--- tests/unit/metrics/engine/storage/test_owned_flush.lua

--- Logical ownership regressions. Native SQLite/pipe/process receipts are covered
--- by run_sqlite_owned_flush_receipts.lua; these ports deliberately stage ACKs.
local helpers = require("tests.helpers")
local it = require("tests.support.metrics.preferences_fixture").it
local Fakes = require("tests.fakes")
local function assert_false(value) helpers.assert_eq(value, false) end
require("core.logger.engine.monotonic") -- Load the genuine clock before temporary native ports.

local function read_committed_input(database)
	local shell = require("core.process.adapters.shell_runner")
	assert(shell.has_command("sqlite3"), "SQLite CLI is required for the independent native COMMIT assertion")
	local ok, retained, failure = shell.exec_checked("sqlite3 -init /dev/null -bail -readonly "
		.. shell.quote(database) .. " " .. shell.quote("SELECT COUNT(*) FROM events_typing;"))
	assert(ok, failure)
	return retained
end

helpers.describe("native metrics fixture SQLite admission", function()
	it("native-fixture-sqlite-admission: a missing CLI refuses before opening the independent query", function()
		local shell = require("core.process.adapters.shell_runner")
		helpers.assert_eq(type(shell.has_command), "function", "the probe must mirror the real shell API")
		helpers.assert_eq(type(shell.exec_checked), "function", "the query must mirror the real checked shell API")
		local original_probe, original_checked = shell.has_command, shell.exec_checked
		local probes, executions = 0, 0
		shell.has_command = function(program)
			helpers.assert_eq(program, "sqlite3")
			probes = probes + 1
			return false
		end
		shell.exec_checked = function()
			executions = executions + 1
			return false, "", "the independent query must not launch without SQLite"
		end
		local ok, detail = pcall(read_committed_input, "/nonexistent/ergopti-fixture-admission/metrics.sqlite")
		shell.has_command, shell.exec_checked = original_probe, original_checked
		helpers.assert_eq(ok, false, "missing mandatory SQLite must never skip its native assertion")
		helpers.assert_eq(executions, 0, "the mandatory CLI must be admitted before any independent query")
		helpers.assert_eq(probes, 1, "the real required-tool boundary must be exercised")
		helpers.assert_contains(detail, "SQLite CLI is required for the independent native COMMIT assertion")
	end)
	it("native-fixture-sqlite-exit: expected-looking rows from a failed real CLI cannot certify COMMIT", function()
		local uv = require("luv")
		for _, name in ipairs({ "fs_mkdtemp", "os_getenv", "os_setenv", "os_unsetenv", "fs_open", "fs_write", "fs_close", "kill", "walk" }) do
			helpers.assert_eq(debug.getinfo(uv[name], "S").what, "C", "the regression requires the actual native " .. name)
		end
		helpers.assert_eq(debug.getinfo(io.popen, "S").what, "C", "the real native child pipe must execute")
		local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-sqlite-witness-XXXXXX"))
		local original_path = assert(uv.os_getenv("PATH"), "the test runner must declare PATH")
		local original_tmp = uv.os_getenv("TMPDIR")
		local shell = require("core.process.adapters.shell_runner")
		local before = {}
		uv.walk(function(handle) before[handle] = true end)
		local accepted, detail, pid
		local ok, failure = xpcall(function()
			local script = table.concat({
				"#!/bin/sh",
				"printf '%s\\n' \"$$\" > " .. shell.quote(directory .. "/pid"),
				"printf '1\\n'",
				"exit 73",
				"",
			}, "\n")
			local fd = assert(uv.fs_open(directory .. "/sqlite3", "wx", 448))
			local written, write_error = uv.fs_write(fd, script, 0)
			local closed, close_error = uv.fs_close(fd)
			helpers.assert_eq(written, #script, write_error)
			helpers.assert_true(closed, close_error)
			assert(uv.os_setenv("PATH", directory .. ":" .. original_path))
			assert(uv.os_setenv("TMPDIR", directory))
			accepted, detail = pcall(read_committed_input, directory .. "/unused.sqlite")
			local file = assert(io.open(directory .. "/pid", "rb"))
			pid = tonumber(file:read("*a"))
			assert(file:close())
		end, debug.traceback)
		assert(uv.os_setenv("PATH", original_path))
		if original_tmp then assert(uv.os_setenv("TMPDIR", original_tmp)) else assert(uv.os_unsetenv("TMPDIR")) end
		local absent, _, absence_code
		if pid then absent, _, absence_code = uv.kill(pid, 0) end
		local residual = 0
		uv.walk(function(handle) if not before[handle] then residual = residual + 1 end end)
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(directory)) do assert(uv.fs_unlink(directory .. "/" .. name)) end
		assert(uv.fs_rmdir(directory))
		helpers.assert_true(ok, failure)
		helpers.assert_true(type(pid) == "number" and pid > 0, "the exact private native CLI must execute")
		helpers.assert_eq(absent, nil)
		helpers.assert_eq(absence_code, "ESRCH", "the failed native CLI must be reaped before accepting a witness")
		helpers.assert_eq(residual, 0, "the independent query must leave no new native handles")
		helpers.assert_eq(accepted, false, "stdout alone cannot certify a native COMMIT witness")
		helpers.assert_contains(detail, "command exited with status 73")
	end)
end)

helpers.describe("native metrics fixture construction deadlines", function()
	for _, action in ipairs({ "stop", "reset", "flush" }) do
		for _, constructor in ipairs({ 1, 2 }) do
			it("native-fixture-deadline: " .. action .. " observes constructor " .. constructor .. " after blocking work", function()
				local uv = require("luv")
				helpers.assert_eq(debug.getinfo(uv.fs_stat, "S").what, "C", "the actual native provider is required")
				local native = require("tests.support.metrics.native_fixture")
				local batch = require("core.fs.engine.sqlite_batch_process")
				local original_start = assert(batch.start)
				local operation_ms = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
				local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-fixture-deadline-XXXXXX"))
				local database = directory .. "/metrics.sqlite"
				local armed, delayed, starts, collector = false, 0, 0, nil
				batch.start = function(...)
					helpers.assert_eq(select(3, ...).timeout_ms, operation_ms, "every real child keeps its canonical deadline")
					if armed and starts + 1 == constructor then
						armed, delayed = false, delayed + 1
						-- Construction can block before the genuine operation starts its
						-- own unchanged deadline. No native receipt is synthesized here.
						uv.sleep(operation_ms)
					end
					starts = starts + 1
					return original_start(...)
				end
				local ok, failure = xpcall(function()
					native.with(function(owner)
						collector = owner
						owner.init({ sqlite_path = database })
						require("tests.support.metrics.consent_fixture").enable(owner)
						owner.on_keydown("x", 1000, "fixture-deadline")
						armed = true
						if action == "reset" then
							native.reset(owner)
							helpers.assert_eq(owner.get_session_stats().keystrokes, 0, "only actual COMMIT resets the session")
						elseif action == "flush" then
							native.flush(owner)
							helpers.assert_eq(owner.get_session_stats().keystrokes, 1, "a COMMIT must preserve the live session")
						end
					end)
				end, debug.traceback)
				batch.start = original_start
				-- Keep the regression's negative run from abandoning its real child
				-- when the unfixed fixture rejects a freshly acquired operation.
				local until_ns = uv.hrtime() + operation_ms * 1000000
				local settled = collector and collector.stop()
				while not settled and collector and uv.hrtime() < until_ns do
					uv.run("nowait"); uv.sleep(1); settled = collector.stop()
				end
				local retained
				if settled then
					retained = read_committed_input(database)
				end
				for name in uv.fs_scandir_next, assert(uv.fs_scandir(directory)) do
					assert(uv.fs_unlink(directory .. "/" .. name))
				end
				assert(uv.fs_rmdir(directory))
				helpers.assert_true(settled, "the actual native owner must retire even in the negative regression run")
				helpers.assert_true(ok, failure)
				helpers.assert_eq(delayed, 1, "exactly one real constructor must exercise the blocked interval")
				helpers.assert_true(starts >= 1, "the real native transport must execute")
				helpers.assert_eq(collector.has_flush_debt(), false)
				helpers.assert_eq(collector.get_flush_status().committed, true)
				helpers.assert_eq(retained, "1\n", "independent SQLite must observe the exact committed input once")
			end)
		end
	end
end)

helpers.describe("native metrics fixture retirement observation", function()
	it("native-fixture-retirement: observes a real timed-out child until physical retirement", function()
		local uv = require("luv")
		local native = require("tests.support.metrics.native_fixture")
		local batch = require("core.fs.engine.sqlite_batch_process")
		local operation_ms = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
		local original_spawn, original_timer_start, original_start = uv.spawn, uv.timer_start, batch.start
		for _, name in ipairs({ "spawn", "timer_start", "run", "sleep", "new_check", "check_start", "walk" }) do
			helpers.assert_eq(debug.getinfo(uv[name], "S").what, "C", "the regression requires the actual native " .. name)
		end
		local before = {}
		uv.walk(function(handle) before[handle] = true end)
		local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-fixture-retirement-XXXXXX"))
		local collector, child, pid, check
		local armed, deadline_fired, blocked, exited = false, false, false, false
		uv.timer_start = function(handle, timeout, repeat_ms, callback)
			if armed and not pid and timeout == operation_ms and repeat_ms == 0 then
				return original_timer_start(handle, timeout, repeat_ms, function(...)
					deadline_fired = true
					return callback(...)
				end)
			end
			return original_timer_start(handle, timeout, repeat_ms, callback)
		end
		uv.spawn = function(executable, options, callback)
			if armed and not pid and options.args and tostring(options.args[1]):find("sqlite_process_worker.lua", 1, true) then
				local handle, actual_pid, code = original_spawn(executable, options, function(...)
					exited = true
					return callback(...)
				end)
				if handle then
					pid = actual_pid
					assert(uv.kill(pid, "sigstop") == 0)
				end
				return handle, actual_pid, code
			end
			return original_spawn(executable, options, callback)
		end
		batch.start = function(...)
			helpers.assert_eq(select(3, ...).timeout_ms, operation_ms, "the real execution deadline must remain canonical")
			local request = original_start(...)
			if armed and pid and not child then
				child = assert(request)
				check = assert(uv.new_check())
				assert(uv.check_start(check, function()
					assert(uv.check_stop(check) == 0)
					uv.close(check)
					blocked = true
					-- A real callback can cross the execution deadline before native
					-- exit and close receipts get their next observation turn.
					uv.sleep(operation_ms)
				end) == 0)
			end
			return request
		end
		local ok, failure = xpcall(function()
			native.with(function(owner)
				collector = owner
				owner.init({ sqlite_path = directory .. "/metrics.sqlite" })
				require("tests.support.metrics.consent_fixture").enable(owner)
				owner.on_keydown("x", 1000, "fixture-retirement")
				armed = true
			end)
		end, debug.traceback)
		uv.spawn, uv.timer_start, batch.start = original_spawn, original_timer_start, original_start
		if check and not uv.is_closing(check) then uv.check_stop(check); uv.close(check) end
		-- The negative baseline must also retire its exact real child. Preserve
		-- its failed assertion while independently draining the acquired owner.
		local until_ns = uv.hrtime() + operation_ms * 1000000
		local retired = collector and collector.stop()
		while not retired and collector and uv.hrtime() < until_ns do
			uv.sleep(1); uv.run("nowait"); retired = collector.stop()
		end
		for _ = 1, 4 do uv.run("nowait") end
		local residual = 0
		uv.walk(function(handle) if not before[handle] then residual = residual + 1 end end)
		local status = collector and collector.get_flush_status()
		local result = child and child:poll()
		local absent, _, absence_code
		if pid then absent, _, absence_code = uv.kill(pid, 0) end
		for name in uv.fs_scandir_next, assert(uv.fs_scandir(directory)) do assert(uv.fs_unlink(directory .. "/" .. name)) end
		assert(uv.fs_rmdir(directory))
		helpers.assert_true(retired, "even the negative baseline must physically retire its child")
		helpers.assert_true(blocked and deadline_fired and exited, "the actual callback, unchanged execution timeout and native exit must execute")
		helpers.assert_eq(absent, nil)
		helpers.assert_eq(absence_code, "ESRCH", "the exact owned native PID must be gone")
		helpers.assert_eq(residual, 0, "no newly acquired native handle may survive the scenario")
		helpers.assert_true(child:is_settled(), "the real batch must acknowledge physical settlement")
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.exit_code, 137, "the real execution timeout must terminate the stopped child")
		helpers.assert_eq(status.committed, false, "physical retirement cannot invent a COMMIT")
		helpers.assert_eq(status.has_debt, true, "failed persistence must retain its logical source")
		helpers.assert_true(ok, failure)
	end)
	for _, phase in ipairs({ "reservation", "commit", "resolve", "cleanup", "idle", "reservation_retry", "compose_retry",
		"commit_retry", "resolve_retry", "cleanup_retry", "uncertain" }) do
		it("native-fixture-retirement-model: frozen " .. phase .. " has a finite observation limit", function()
			local budget = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1000000
			local now, calls = 0, 0
			local modeled = {
				reset_session = function() calls = calls + 1; return false end,
				pump_flush = function() end,
				get_flush_status = function() return { phase = phase, generation = 1 } end,
			}
			local modeled_uv = {
				hrtime = function() return now end,
				run = function(mode) helpers.assert_eq(mode, "nowait"); return false end,
				sleep = function(ms) helpers.assert_eq(ms, 1); now = now + budget / 4 end,
			}
			local module_name = "tests.support.metrics.native_fixture"
			local previous = package.loaded[module_name]
			local called, ok, detail = pcall(function()
				local fixture = helpers.load_module_with_dependency(module_name, "luv", modeled_uv)
				return pcall(fixture.reset, modeled)
			end)
			package.loaded[module_name] = previous
			helpers.assert_true(called, ok)
			helpers.assert_eq(ok, false, "an unchanged phase must never renew indefinitely")
			helpers.assert_contains(detail, "native COMMIT and cleanup must acknowledge the reset")
			local physical = phase == "reservation" or phase == "commit" or phase == "resolve" or phase == "cleanup"
			local windows = physical and 2 or 1
			helpers.assert_eq(now, windows * budget, "only a physical phase receives one bounded retirement observation window")
			helpers.assert_eq(calls, 1 + windows * 4, "each bounded observation must drive its original public owner")
		end)
	end
end)

helpers.describe("native metrics fixture finite observation contract", function()
	for _, scenario in ipairs({
		{ name = "stable ownership expires", frozen = true, phases = { "reservation", "reservation", "reservation" }, generations = { 1, 1, 1 },
			error = "native COMMIT and cleanup must acknowledge the reset" },
		{ name = "a phase cannot be revisited", phases = { "reservation", "commit", "reservation" }, generations = { 1, 1, 1 },
			error = "revisited an acknowledged phase" },
		{ name = "only one closing generation is admitted", phases = { "reservation", "reservation", "reservation" }, generations = { 1, 2, 3 },
			error = "more than one closing generation" },
		{ name = "an unknown phase cannot renew its budget", phases = { "unpublished" }, generations = { 1 },
			error = "Unknown native fixture phase" },
		{ name = "one closing snapshot advances through real phase names", phases = { "reservation", "reservation", "commit" }, generations = { 1, 2, 2 } },
	}) do
		it("native-fixture-deadline-model: " .. scenario.name, function()
			local real = require("metrics.engine.keystats")
			for _, name in ipairs({ "reset_session", "pump_flush", "get_flush_status" }) do
				helpers.assert_eq(type(real[name]), "function", "the model must mirror the real public methods")
			end
			local uv = require("luv")
			for _, name in ipairs({ "hrtime", "run", "sleep" }) do
				helpers.assert_eq(type(uv[name]), "function", "the model must mirror the real native methods")
			end
			local budget = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1000000
			local now, calls = 0, 0
			local modeled = {
				reset_session = function() calls = calls + 1; return not scenario.frozen and calls > #scenario.phases end,
				pump_flush = function() end,
				get_flush_status = function()
					local index = scenario.frozen and math.min(calls, #scenario.phases) or calls
					return { phase = assert(scenario.phases[index]), generation = assert(scenario.generations[index]) }
				end,
			}
			-- These finite protocol controls acquire and pump no real process. A canonical
			-- budget, split by the declared observations, detects renewal on an
			-- unchanged state without waiting on wall-clock scheduling.
			local modeled_uv = {
				hrtime = function() now = now + budget / #scenario.phases; return now end,
				run = function(mode) helpers.assert_eq(mode, "nowait"); return false end,
				sleep = function(ms) helpers.assert_eq(ms, 1) end,
			}
			local module_name = "tests.support.metrics.native_fixture"
			local previous = package.loaded[module_name]
			local called, ok, detail = pcall(function()
				local native = helpers.load_module_with_dependency(module_name, "luv", modeled_uv)
				return pcall(native.reset, modeled)
			end)
			package.loaded[module_name] = previous
			helpers.assert_true(called, ok)
			if scenario.error then
				helpers.assert_eq(ok, false, "invalid observation progress must never acquire an acknowledgement")
				helpers.assert_contains(detail, scenario.error)
			else
				helpers.assert_true(ok, detail)
				helpers.assert_eq(detail, true)
			end
		end)
	end
end)

local function with_collector(body, launch)
	local writer_name, keystats_name = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
	local old_writer, old_keystats = package.loaded[writer_name], package.loaded[keystats_name]
	local metrics_name = "metrics.engine.collector"
	local old_metrics = package.loaded[metrics_name]
	local writer, operations, collector = Fakes.sqlite_writer(), {}, nil
	writer.start_flush = function(device, payload)
		if launch then return launch(collector, device, payload) end
		local op = { payload = payload, current_phase = "commit", physical = false }
		function op:pump()
			if self.physical and self.outcome == "commit" then
				self.done, self.safe, self.result = true, true, { committed = true }
			elseif self.physical and self.outcome == "abort" then
				self.safe, self.current_phase = true, "commit_retry"
				if self.stopped then self.done, self.result = true, { committed = false, error = "controlled rollback" } end
			end
			return self.done == true
		end
		function op:is_settled() return self.done == true end
		function op:is_read_safe() return self.safe == true end
		function op:is_retryable() return self.current_phase == "commit_retry" and not self.done end
		function op:phase() return self.current_phase end
		function op:retry()
			self.retries = (self.retries or 0) + 1
			self.physical, self.safe, self.outcome, self.current_phase = false, false, nil, "commit"
			return true
		end
		function op:cancel() self.stopped = true; return self:is_settled() end
		operations[#operations + 1] = op
		return op
	end
	package.loaded[writer_name], package.loaded[keystats_name], package.loaded[metrics_name] = writer, nil, nil
	local ok, err = xpcall(function()
		collector = require(keystats_name)
		collector.init({ sqlite_path = "/tmp/owned-flush-logical.sqlite" })
		require("tests.support.metrics.consent_fixture").enable(collector)
		body(collector, operations, writer)
	end, debug.traceback)
	package.loaded[writer_name], package.loaded[keystats_name], package.loaded[metrics_name] = old_writer, old_keystats, old_metrics
	if not ok then error(err, 0) end
end

helpers.describe("logical-sqlite-flush-fake-contract", function()
	it("logical-sqlite-flush-fake-contract: inherited unknown methods cannot claim private file debt", function()
		local unknown = function() return true end
		local writer = setmetatable({}, { __index = function() return unknown end })
		require("tests.support.core.sqlite_flush_fake").attach(writer)
		helpers.assert_eq(type(rawget(writer, "has_private_file_debt")), "function",
			"the logical fixture must declare its native resource capability explicitly")
		assert_false(writer.has_private_file_debt())
		helpers.assert_true(writer.unmodeled_operation == unknown and writer.unmodeled_operation(),
			"declaring one capability must not neutralize other unknown-method controls")
	end)

	it("logical-sqlite-flush-fake-contract: an explicitly modeled debt callback retains its authority", function()
		local checks = 0
		local debt = function() checks = checks + 1; return true end
		local writer = { has_private_file_debt = debt }
		require("tests.support.core.sqlite_flush_fake").attach(writer)
		helpers.assert_true(rawequal(writer.has_private_file_debt, debt))
		helpers.assert_true(writer.has_private_file_debt())
		helpers.assert_eq(checks, 1, "a modeled native refusal must remain observable")
	end)
end)

helpers.describe("owned SQLite collector flush", function()
	for _, phase in ipairs({ "pending", "rollback", "stopping", "healthy" }) do
		it("rendered session reset preserves its real " .. phase .. " acknowledgement", function()
			with_collector(function(k, ops)
				local Logger, I18n = require("core.logger.engine.shim"), require("core.i18n.engine.i18n")
				local startup, menu_name = "onboarding.ui.menu_start_at_login", "menu.ui.builder.builder"
				local old_startup, old_menu = package.loaded[startup], package.loaded[menu_name]
				package.loaded[startup] = { command_available = function() return false end,
					enabled = function() return false end,
					snapshot = function() return { command_available = false, enabled = false } end }
				local info, failure = Logger.info, Logger.error
				local successes, refusals = 0, 0
				Logger.info = function(tag, message, ...)
					if message == "Metrics session reset." then successes = successes + 1 end
					return info(tag, message, ...)
				end
				Logger.error = function(tag, message, ...)
					if message == "Metrics session reset was refused; the session is unchanged." then refusals = refusals + 1 end
					return failure(tag, message, ...)
				end
				local ok, err = xpcall(function()
					k.on_keydown("a", 1000, "owned")
					if phase ~= "healthy" then
						assert_false(k.flush())
						if phase == "rollback" then
							ops[1].outcome, ops[1].physical = "abort", true
							assert_false(k.pump_flush())
						elseif phase == "stopping" then assert_false(k.stop()) end
						helpers.assert_true(k.has_flush_debt())
					end
					local menu = helpers.load_module("menu.ui.builder.builder").build({ keystats = k })
					local reset
					for _, parent in ipairs(menu) do
						if parent.title == I18n.get("menu.metrics.title") then
							for _, row in ipairs(parent.menu or {}) do
								if row.title == I18n.get("menu.metrics.reset_session") then reset = row end
							end
						end
					end
					helpers.assert_true(type(reset) == "table" and type(reset.fn) == "function")
					helpers.assert_eq(reset.disabled == true, false)
					local generation = k.get_flush_status().generation
					local result = reset.fn()
					helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
					helpers.assert_true(k.has_flush_debt())
					helpers.assert_eq(successes, 0, "An unacknowledged reset must not announce success")
					if phase == "healthy" then
						helpers.assert_true(result, "one healthy click owns its asynchronous completion")
						helpers.assert_eq(refusals, 0, "accepted native work is not a refusal")
						helpers.assert_true(k.get_flush_status().generation > generation)
						ops[1].outcome, ops[1].physical = "commit", true
						helpers.assert_true(k.pump_flush())
						helpers.assert_eq(k.get_session_stats().keystrokes, 0)
						helpers.assert_eq(successes, 1)
						helpers.assert_eq(refusals, 0)
					else
						assert_false(result)
						helpers.assert_eq(refusals, 1)
						helpers.assert_eq(k.get_flush_status().generation, generation)
						if phase ~= "stopping" then
							ops[1].outcome, ops[1].physical = "commit", true
							helpers.assert_true(k.pump_flush())
							k.on_keydown("b", 1100, "owned")
							helpers.assert_true(reset.fn(), "a fresh user request owns new input after the old write settles")
							helpers.assert_eq(ops[2].payload.raw.typing[1].text, "b")
							ops[2].outcome, ops[2].physical = "commit", true
							helpers.assert_true(k.pump_flush())
							helpers.assert_eq(k._pending_buffer_count_for_test(), 0)
							helpers.assert_eq(successes, 1)
							helpers.assert_eq(refusals, 1)
						end
					end
				end, debug.traceback)
				Logger.info, Logger.error = info, failure
				package.loaded[startup], package.loaded[menu_name] = old_startup, old_menu
				if not ok then error(err, 0) end
			end)
		end)
	end

	it("never publishes staged COMMIT before exact physical ACK", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.flush())
			local calls = 0
			k.when_flush_settled(function() calls = calls + 1 end)
			ops[1].outcome = "commit"
			assert_false(k.pump_flush())
			helpers.assert_eq(calls, 0)
			helpers.assert_true(k.is_flush_pending())
			helpers.assert_eq(k.get_dashboard_payload(), nil)
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
			ops[1].physical = true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(calls, 1)
			assert_false(k.has_flush_debt())
		end)
	end)

	it("known rollback exposes all old+new RAM while retry keeps the original snapshot", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned"); k.flush()
			k.on_keydown("b", 1100, "owned")
			local generation = k.get_flush_status().generation
			ops[1].outcome, ops[1].physical = "abort", true
			k.pump_flush()
			helpers.assert_true(k.get_flush_status().read_safe)
			helpers.assert_true(k.has_flush_debt())
			assert_false(k.reset_session())
			local range = assert(k.get_range_payload())
			helpers.assert_eq(range.today.owned.c.a.c, 1)
			helpers.assert_eq(range.today.owned.c.b.c, 1)
			k.flush()
			helpers.assert_true(k.get_flush_status().generation > generation)
			helpers.assert_eq(#ops, 1)
			helpers.assert_eq(ops[1].payload.raw.typing[1].text, "a")
			helpers.assert_eq(ops[1].retries, 1)
			ops[1].outcome, ops[1].physical = "commit", true
			k.pump_flush(); k.flush()
			helpers.assert_eq(#ops, 2)
			helpers.assert_eq(ops[2].payload.raw.typing[1].text, "b")
		end)
	end)

	it("blocks reset, migration, re-init and category edits through retained debt", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned"); k.flush()
			assert_false(k.init({ sqlite_path = "/tmp/other.sqlite" }))
			helpers.assert_eq(k.configuration_snapshot(), nil, "scope preparation must refuse before acquiring runtime rollback")
			assert_false(k.clear_cache())
			assert_false(k.set_app_category("owned", "productive", 1))
			assert_false(k.set_encrypt_enabled(true))
			assert_false(k.migrate_stored_text())
			ops[1].outcome, ops[1].physical = "abort", true
			k.pump_flush()
			assert_false(k.clear_cache())
			assert_false(k.reset_session())
		end)
	end)

	it("stop closes producers and waits old plus exactly one final snapshot", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned"); k.flush()
			k.on_keydown("b", 1100, "owned")
			local callbacks = 0; k.when_flush_settled(function() callbacks = callbacks + 1 end)
			assert_false(k.stop())
			k.on_keydown("c", 1200, "owned")
			helpers.assert_eq(k._pending_buffer_count_for_test(), 2)
			ops[1].outcome, ops[1].physical = "commit", true
			assert_false(k.stop())
			helpers.assert_eq(#ops, 2)
			helpers.assert_eq(ops[2].payload.raw.typing[1].text, "b")
			ops[2].outcome, ops[2].physical = "commit", true
			helpers.assert_true(k.stop())
			helpers.assert_true(k.stop())
			helpers.assert_eq(#ops, 2)
			helpers.assert_eq(callbacks, 0)
			assert_false(k.flush())
			assert_false(k.when_flush_settled(function() error("stopped observer ran") end))
		end)
	end)

	it("failed business persistence acknowledges only physical retirement and retains source", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned"); k.flush()
			assert_false(k.stop())
			ops[1].outcome = "abort"
			assert_false(k.stop())
			ops[1].physical = true
			helpers.assert_true(k.stop())
			helpers.assert_true(k.has_flush_debt())
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
			assert_false(k.get_flush_status().committed)
		end)
	end)

	it("nil dispatch restores old prefix plus synchronously admitted new input", function()
		with_collector(function(k)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.flush())
			assert_false(k.has_flush_debt())
			helpers.assert_eq(k._pending_buffer_count_for_test(), 2)
			local row = assert(k.get_range_payload()).today.owned.c
			helpers.assert_eq(row.a.c, 1); helpers.assert_eq(row.b.c, 1)
		end, function(k) k.on_keydown("b", 1100, "owned"); return nil end)
	end)

	it("a throwing dispatch retains uncertain ownership instead of inventing ACK", function()
		with_collector(function(k)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.flush())
			helpers.assert_true(k.has_flush_debt())
			assert_false(k.get_flush_status().read_safe)
			assert_false(k.stop())
		end, function() error("controlled uncertain acquisition") end)
	end)


	it("(live-range-app-filter) RAM characters, sources and physical keys honor selected apps", function()
		with_collector(function(k)
			for _, app in ipairs({ "org.example.selected", "org.example.excluded" }) do
				k.on_keydown("a", 1000, app)
				k.record_physical_key(app, 30, 1000)
				k.record_synthetic_output(app, "s", "hotstring", 1100)
			end
			for _, apps in ipairs({ { "org.example.selected" }, { false, "", "org.example.selected" } }) do
				local today = assert(k.get_range_payload(nil, nil, apps)).today
				helpers.assert_nil(today["org.example.excluded"], "An excluded app must not be reintroduced from RAM")
				helpers.assert_eq(today["org.example.selected"].c.a.c, 1)
				helpers.assert_eq(today["org.example.selected"].c.s.hs, 1)
				helpers.assert_eq(today["org.example.selected"].sc_kb["30"].c, 1)
			end
			helpers.assert_eq(next(assert(k.get_range_payload(nil, nil, { "other" })).today), nil)
		end)
	end)

	it("(live-range-app-filter) absent or wholly invalid selection keeps the SQL all-apps contract", function()
		with_collector(function(k)
			k.on_keydown("a", 1000, "org.example.selected")
			k.on_keydown("b", 1100, "org.example.excluded")
			for _, apps in ipairs({ false, {}, { false, "" } }) do
				local today = assert(k.get_range_payload(nil, nil, apps)).today
				helpers.assert_eq(today["org.example.selected"].c.a.c, 1)
				helpers.assert_eq(today["org.example.excluded"].c.b.c, 1)
			end
		end)
	end)

	it("(live-range-app-filter) rollback retains complete RAM while selection survives the COMMIT watermark", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "selected")
			k.on_keydown("x", 1100, "excluded")
			k.flush()
			k.on_keydown("b", 1200, "selected")
			k.on_keydown("y", 1300, "excluded")
			helpers.assert_nil(k.get_range_payload(nil, nil, { "selected" }))
			ops[1].outcome, ops[1].physical = "abort", true
			k.pump_flush()
			local today = assert(k.get_range_payload(nil, nil, { "selected" })).today
			helpers.assert_nil(today.excluded)
			helpers.assert_eq(today.selected.c.a.c, 1)
			helpers.assert_eq(today.selected.c.b.c, 1)
			k.flush()
			ops[1].outcome, ops[1].physical = "commit", true
			k.pump_flush()
			today = assert(k.get_range_payload(nil, nil, { "selected" })).today
			helpers.assert_nil(today.excluded)
			helpers.assert_nil(today.selected.c.a, "Committed characters leave the live delta")
			helpers.assert_eq(today.selected.c.b.c, 1)
			local all = assert(k.get_range_payload()).today
			helpers.assert_eq(all.excluded.c.y.c, 1, "Selection cannot discard retained input")
		end)
	end)


	it("(sqlite-range-date-boundary) excluded days never regain live characters or physical keys", function()
		with_collector(function(k)
			k.on_keydown("a", 1000, "selected")
			k.record_physical_key("selected", 30, 1000)
			for _, bounds in ipairs({ { "2020-01-01", "2020-01-01" }, { "2100-01-01", "2100-01-01" } }) do
				local payload = assert(k.get_range_payload(bounds[1], bounds[2], { "selected" }))
				helpers.assert_nil(next(payload.today), "Excluded live input must stay outside the requested dates")
			end
			local today = os.date("%Y-%m-%d")
			local payload = assert(k.get_range_payload(today, today, { "selected" }))
			helpers.assert_eq(payload.today.selected.c.a.c, 1)
			helpers.assert_eq(payload.today.selected.sc_kb["30"].c, 1)
		end)
	end)


	it("(sqlite-range-date-boundary) a missing projection owner refuses instead of merging unrestricted RAM", function()
		local name = "metrics.engine.reader.sqlite_reader"
		local previous, preload = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
		package.preload[name] = function() error("deliberately absent projection owner") end
		local ok, err = xpcall(function()
			with_collector(function(k)
				k.on_keydown("a", 1000, "selected")
				local payload, reason = k.get_range_payload("2020-01-01", "2020-01-01")
				helpers.assert_nil(payload)
				helpers.assert_eq(reason, "SQLite projection unavailable")
				helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
			end)
		end, debug.traceback)
		package.loaded[name], package.preload[name] = previous, preload
		if not ok then error(err, 0) end
	end)


	it("(sqlite-range-date-boundary) one captured day owns both SQL and RAM across midnight", function()
		local calendar = require("metrics.engine.calendar")
		local capture, captures, querying = calendar.capture, 0, false
		local first = os.time({ year = 2026, month = 10, day = 18, hour = 23, min = 59, sec = 59 })
		calendar.capture = function()
			local wall = first
			if querying then captures = captures + 1; if captures > 1 then wall = first + 2 end end
			return { wall_ms = wall * 1000, mono_ms = 1000, date = os.date("%Y-%m-%d", wall),
				ts = os.date("!%Y-%m-%d %H:%M:%S", wall) }
		end
		local ok, err = xpcall(function()
			with_collector(function(k)
				k.on_keydown("a", 1000, "selected")
				querying = true
				local payload = assert(k.get_range_payload("2026-10-18", "2026-10-18", { "selected" }))
				helpers.assert_eq(payload.today.selected.c.a.c, 1)
				helpers.assert_eq(captures, 1, "SQL and RAM must share the original local date")
			end)
		end, debug.traceback)
		calendar.capture = capture
		if not ok then error(err, 0) end
	end)

	it("healthy reset returns a real ACK and retires its UI generation", function()
		with_collector(function(k, operations)
			local generation = k.get_flush_status().generation
			k.on_keydown("a", 1000, "owned")
			assert_false(k.reset_session())
			helpers.assert_eq(operations[1].payload.raw.typing[1].text, "a")
			helpers.assert_eq(k.get_session_stats().keystrokes, 1)
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_true(k.reset_session())
			helpers.assert_true(k.get_flush_status().generation > generation)
			helpers.assert_eq(k._pending_buffer_count_for_test(), 0)
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
		end)
	end)
end)

helpers.describe("linux-open-session-crash-recovery", function()
	--- A keystroke stamp just before now on the monotonic clock the flush settles
	--- with. A fixed small stamp read as typed long ago once the host had been up
	--- longer than the session gap, so the session closed at the first flush.
	local function recent_stamp(index)
		return math.floor(require("core.logger.engine.monotonic").now_ms()) - 1000 + 100 * index
	end
	--- Starts one collector process against a shared logical database.
	local function process(writer, body)
		local writer_name, keystats_name = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
		local old_writer, old_keystats = package.loaded[writer_name], package.loaded[keystats_name]
		package.loaded[writer_name], package.loaded[keystats_name] = writer, nil
		local ok, err = xpcall(function()
			local collector = require(keystats_name)
			-- A store of its own metrics folder: an identity another test minted
			-- under the shared test HOME must not rename this device.
			local uv = require("luv")
			collector.init({ sqlite_path = "/tmp/open-walk-logical.sqlite",
				metrics_dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-open-walk-XXXXXX")) .. "/metrics" })
			require("tests.support.metrics.consent_fixture").enable(collector)
			body(collector)
		end, debug.traceback)
		package.loaded[writer_name], package.loaded[keystats_name] = old_writer, old_keystats
		if not ok then error(err, 0) end
	end
	local function record(writer)
		for key, value in pairs(writer.meta) do
			if key:find("^open_walk:") then return value end
		end
	end
	local function sessions_for(writer, app)
		local rows = {}
		for _, entry in ipairs(writer.sessions) do
			if entry.row.app == app then rows[#rows + 1] = entry.row end
		end
		return rows
	end

	it("linux-open-session-crash-recovery: the session still open at a COMMIT is recorded with it", function()
		local writer = Fakes.sqlite_writer()
		process(writer, function(k)
			for index, char in ipairs({ "a", "b", "c" }) do k.on_keydown(char, recent_stamp(index), "owned") end
			helpers.assert_true(k.flush())
		end)
		local text = record(writer)
		helpers.assert_true(type(text) == "string", "an open session must be recorded beside the rows it was cut from")
		helpers.assert_contains(text, '"app":"owned"')
		helpers.assert_eq(#sessions_for(writer, "owned"), 0, "the session is still open, not credited")
	end)

	it("linux-open-session-crash-recovery: a process after a crash credits the open session once", function()
		local writer = Fakes.sqlite_writer()
		process(writer, function(k)
			for index, char in ipairs({ "a", "b", "c" }) do k.on_keydown(char, recent_stamp(index), "owned") end
			helpers.assert_true(k.flush())
			-- No stop(): the process dies here, before its final flush.
		end)
		process(writer, function(k)
			helpers.assert_true(k.flush())
			local credited = sessions_for(writer, "owned")
			helpers.assert_eq(#credited, 1, "the crashed session must be credited by the next process")
			helpers.assert_eq(credited[1].count_total, 1)
			helpers.assert_eq(credited[1].longest_chars, 3)
			helpers.assert_eq(record(writer), "[]", "the credited session leaves the record")
			helpers.assert_true(k.flush())
			helpers.assert_eq(#sessions_for(writer, "owned"), 1, "a recovered session is credited exactly once")
		end)
	end)

	it("linux-open-session-crash-recovery: a clean stop leaves nothing to recover", function()
		local writer = Fakes.sqlite_writer()
		process(writer, function(k)
			for index, char in ipairs({ "a", "b" }) do k.on_keydown(char, recent_stamp(index), "owned") end
			helpers.assert_true(k.flush())
			k.stop()
			helpers.assert_eq(#sessions_for(writer, "owned"), 1)
			helpers.assert_eq(record(writer), "[]")
		end)
		process(writer, function(k)
			k.flush()
			helpers.assert_eq(#sessions_for(writer, "owned"), 1, "a stopped process's session is not credited twice")
		end)
	end)

	it("linux-open-session-crash-recovery: an unchanged open state is not rewritten", function()
		local writer = Fakes.sqlite_writer()
		local writes = 0
		local start = writer.start_flush
		writer.start_flush = function(device, payload)
			for _, entry in ipairs(payload.upserts) do
				if entry.kind == "open_walk" then writes = writes + 1 end
			end
			return start(device, payload)
		end
		process(writer, function(k)
			helpers.assert_true(k.flush())
			helpers.assert_eq(writes, 0, "nothing open and nothing recorded: no write")
			k.on_keydown("a", recent_stamp(1), "owned")
			helpers.assert_true(k.flush())
			helpers.assert_eq(writes, 1)
			helpers.assert_true(k.flush())
			helpers.assert_eq(writes, 1, "an unchanged open session is not written again")
		end)
	end)

	it("linux-open-session-crash-recovery: a malformed record credits nothing and is replaced", function()
		for _, text in ipairs({ "not json", '[{"date":"2026-10-21","app":"owned","session":[1]}]', '{"app":"x"}' }) do
			local writer = Fakes.sqlite_writer()
			-- The driver names its device after the kernel nodename, not the hostname
			-- program, which minimal Arch, Fedora and openSUSE images lack.
			local nodename = assert(io.open("/proc/sys/kernel/hostname", "rb"))
			local host = (nodename:read("*l") or "linux"):gsub("%s+", "")
			nodename:close()
			writer.meta["open_walk:linux-" .. host] = text
			process(writer, function(k)
				for index, char in ipairs({ "a", "b" }) do k.on_keydown(char, recent_stamp(index), "fresh") end
				helpers.assert_true(k.flush())
			end)
			helpers.assert_eq(#writer.sessions, 0, text)
			helpers.assert_contains(record(writer), '"app":"fresh"')
		end
	end)
end)

helpers.describe("session reset preserves committed and pending history", function()
	it("reset-preserves-history: waits for close COMMIT before clearing live counters", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			k.on_keydown("b", 1100, "owned")
			assert_false(k.reset_session())
			helpers.assert_eq(k.get_session_stats().keystrokes, 2, "pending reset cannot clear live counters")
			helpers.assert_eq(operations[1].payload.raw.typing[1].text, "ab")
			helpers.assert_eq(#operations[1].payload.raw.sessions, 2)
			helpers.assert_eq(operations[1].payload.raw.sessions[1].kind, "session_start")
			helpers.assert_eq(operations[1].payload.raw.sessions[2].kind, "session_end")
			helpers.assert_eq(operations[1].payload.raw.sessions[2].duration_ms, 100)
			assert_false(k.reset_session())
			helpers.assert_eq(#operations, 1, "an unacknowledged reset cannot launch another writer")
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_true(k.pump_flush())
			local generation = k.get_flush_status().generation
			helpers.assert_true(k.reset_session())
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
			helpers.assert_eq(k.get_flush_status().generation, generation + 1)
			helpers.assert_eq(#operations, 1, "acknowledged closing history must not be written twice")
			helpers.assert_true(k.flush())
			helpers.assert_eq(#operations, 1, "a later flush cannot replay reset history")
			helpers.assert_eq(k.get_app_stats().owned.keystrokes, 2, "the daily app history is not a live session counter")
		end)
	end)

	it("reset-preserves-history: retains input arriving during an outstanding reset", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.reset_session())
			k.on_keydown("b", 1100, "owned")
			helpers.assert_eq(operations[1].payload.raw.typing[1].text, "a", "the original reset snapshot stays immutable")
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1, "successor input remains independently owned")
			assert_false(k.reset_session())
			helpers.assert_eq(#operations, 2)
			helpers.assert_eq(operations[2].payload.raw.typing[1].text, "b")
			helpers.assert_eq(#operations[2].payload.raw.sessions, 2)
			operations[2].outcome, operations[2].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_true(k.reset_session())
			helpers.assert_eq(k.get_app_stats().owned.keystrokes, 2)
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
			helpers.assert_eq(k._pending_buffer_count_for_test(), 0)
			k.on_keydown("c", 1200, "owned")
			assert_false(k.flush())
			helpers.assert_eq(operations[3].payload.raw.typing[1].text, "c")
			local added_chars = 0
			for _, entry in ipairs(operations[3].payload.upserts) do
				if entry.kind == "app_day" then added_chars = added_chars + entry.args[3].chars end
			end
			helpers.assert_eq(added_chars, 1, "daily COMMIT watermarks prevent recrediting the old session")
		end)
	end)

	it("reset-preserves-history: a refused writer retains the source and live figures", function()
		with_collector(function(k)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.reset_session())
			helpers.assert_eq(k.get_session_stats().keystrokes, 1)
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
			assert_false(k.has_flush_debt(), "refusal acquired no native owner")
			assert_false(k.reset_session())
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1, "retry cannot discard the original input")
		end, function() return nil end)
	end)

	it("reset-preserves-history: closes a paused session without ending its pause", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			k.suspend_collection()
			assert_false(k.reset_session())
			helpers.assert_eq(operations[1].payload.raw.typing[1].text, "a")
			helpers.assert_eq(operations[1].payload.raw.sessions[2].kind, "session_end")
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_true(k.reset_session())
			helpers.assert_true(k.is_collection_suspended())
		end)
	end)
end)

helpers.describe("session reset receipt currency", function()
	it("reset-preserves-history: an ordinary successor flush cannot reuse the old reset receipt", function()
		with_collector(function(k, operations)
			local now = math.floor(require("core.logger.engine.monotonic").now_ms())
			k.on_keydown("a", now, "owned")
			assert_false(k.reset_session())
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			k.on_keydown("b", now + 100, "owned")
			assert_false(k.flush())
			operations[2].outcome, operations[2].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(k._pending_buffer_count_for_test(), 0, "the ordinary flush has stored the successor text")
			assert_false(k.reset_session())
			helpers.assert_eq(#operations, 3, "the successor's open session needs its own closing transaction")
			helpers.assert_eq(#operations[3].payload.raw.typing, 0)
			helpers.assert_eq(operations[3].payload.raw.sessions[1].kind, "session_end")
			local settled_sessions = 0
			for _, entry in ipairs(operations[3].payload.upserts) do
				if entry.kind == "session" then settled_sessions = settled_sessions + entry.args[1].count_total end
			end
			helpers.assert_eq(settled_sessions, 1, "the old successful reset cannot suppress aggregate settlement")
			operations[3].outcome, operations[3].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_true(k.reset_session())
		end)
	end)
end)

helpers.describe("session reset inline capture", function()
	it("reset-preserves-history: synchronous COMMIT retains input admitted inside dispatch", function()
		local committed_writer, launches = Fakes.sqlite_writer(), 0
		with_collector(function(k)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.reset_session())
			helpers.assert_eq(k.get_session_stats().keystrokes, 2, "inline successor input must keep its live session")
			helpers.assert_eq(k._pending_buffer_count_for_test(), 1)
			helpers.assert_true(k.reset_session())
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
			helpers.assert_eq(k.get_app_stats().owned.keystrokes, 2)
		end, function(k, device, payload)
			launches = launches + 1
			if launches == 1 then k.on_keydown("b", 1100, "owned") end
			return committed_writer.start_flush(device, payload)
		end)
		helpers.assert_eq(#committed_writer.typing, 2)
		helpers.assert_eq(committed_writer.typing[1].row.text, "a")
		helpers.assert_eq(committed_writer.typing[2].row.text, "b")
		helpers.assert_eq(#committed_writer.session_events, 4, "each admitted session retains both lifecycle markers")
	end)
end)

helpers.describe("session reset refusal keeps exact session ownership", function()
	for _, reentrant in ipairs({ false, true }) do
		it("reset-refusal-owner: retains the original session with reentrant=" .. tostring(reentrant), function()
			local writer, admitted, launches = Fakes.sqlite_writer(), false, 0
			local clock = require("core.logger.engine.monotonic")
			local calendar = require("metrics.engine.calendar")
			local previous_now, previous_capture = clock.now_ms, calendar.capture
			local now, initial = math.floor(clock.now_ms()), calendar.capture()
			local initial_now = now
			clock.now_ms = function() return now end
			-- Module isolation can give Calendar a different clock table. Both
			-- capture coordinates must advance with this fixture's elapsed time.
			calendar.capture = function()
				local wall = initial.wall_ms + now - initial_now
				return { wall_ms = wall, mono_ms = now,
					date = os.date("%Y-%m-%d", math.floor(wall / 1000)),
					ts = os.date("!%Y-%m-%d %H:%M:%S", math.floor(wall / 1000)) }
			end
			local ok, err = pcall(function()
				with_collector(function(k)
					k.on_keydown("a", now, "owned")
					assert_false(k.reset_session())
					assert_false(k.has_flush_debt(), "a refused constructor acquired no native owner")
					now = now + 100
					k.on_keydown("c", now, "owned")
					admitted = true
					helpers.assert_true(k.flush())
					local kinds = {}
					for _, event in ipairs(writer.session_events) do kinds[#kinds + 1] = event.row.kind end
					local expected = reentrant and { "session_start", "idle_start", "idle_end" } or { "session_start" }
					helpers.assert_eq(kinds, expected, "the refused reset must publish neither a close nor a successor start")
					helpers.assert_eq(k.get_session_stats().keystrokes, reentrant and 3 or 2)
					helpers.assert_eq(writer.typing[1].row.text, reentrant and "abc" or "ac")
				end, function(k, device, payload)
					launches = launches + 1
					if not admitted then
						if reentrant then
							now = now + 100
							k.on_keydown("b", now, "owned")
							now = now + require("core.timing.engine.timings").ms("keystats", "micro_idle_timeout_ms") + 1
							assert_false(k.flush())
						end
						assert_false(k.reset_session(), "nested construction cannot replace the original reset owner")
						return nil
					end
					return writer.start_flush(device, payload)
				end)
			end)
			clock.now_ms, calendar.capture = previous_now, previous_capture
			if not ok then error(err, 0) end
			helpers.assert_eq(launches, 2, "nested reset cannot acquire another constructor")
		end)
	end
end)

helpers.describe("session reset construction reentry", function()
	it("reset-refusal-owner: nested reset cannot enter before native reservation", function()
		local writer, launches, nested = Fakes.sqlite_writer(), 0, nil
		local previous_date, intercept, collector = os.date, false, nil
		os.date = function(...)
			if intercept then
				intercept = false
				assert_false(collector.has_flush_debt(), "the nested call precedes native reservation")
				nested = collector.reset_session()
			end
			return previous_date(...)
		end
		local ok, err = pcall(function()
			with_collector(function(k)
				collector = k
				k.on_keydown("a", 1000, "owned")
				intercept = true
				helpers.assert_true(k.reset_session())
				assert_false(nested, "the original construction owner must refuse a second reset")
				helpers.assert_eq(k.get_session_stats().keystrokes, 0)
			end, function(_, device, payload)
				launches = launches + 1
				return writer.start_flush(device, payload)
			end)
		end)
		os.date = previous_date
		if not ok then error(err, 0) end
		helpers.assert_eq(launches, 1)
		helpers.assert_eq(#writer.session_events, 2)
		helpers.assert_eq(writer.session_events[1].row.kind, "session_start")
		helpers.assert_eq(writer.session_events[2].row.kind, "session_end")
	end)
end)

helpers.describe("session reset construction frame retirement", function()
	it("reset-frame-throw: a failed timestamp restores the source owner and permits retry", function()
		local writer, intercept = Fakes.sqlite_writer(), false
		local previous_date = os.date
		os.date = function(...)
			if intercept then intercept = false; error("controlled reset timestamp failure") end
			return previous_date(...)
		end
		local ok, err = pcall(function()
			with_collector(function(k)
				local now = math.floor(require("core.logger.engine.monotonic").now_ms())
				k.on_keydown("a", now, "owned")
				intercept = true
				helpers.assert_eq(pcall(k.reset_session), false)
				assert_false(k.has_flush_debt())
				k.on_keydown("b", now + 100, "owned")
				helpers.assert_true(k.reset_session(), "a failed constructor cannot keep owning the next reset")
			end, function(_, device, payload) return writer.start_flush(device, payload) end)
		end)
		os.date = previous_date
		if not ok then error(err, 0) end
		helpers.assert_eq(writer.typing[1].row.text, "ab")
		helpers.assert_eq(#writer.session_events, 2)
		helpers.assert_eq(writer.session_events[2].row.duration_ms, 100)
	end)

	it("reset-frame-throw: a throwing native observation retires the temporary dual branch", function()
		local module_name = "metrics.engine.system.session_events"
		local original = require(module_name)
		local tracker_inputs = {}
		local wrapped = {}
		for key, value in pairs(original) do wrapped[key] = value end
		wrapped.new = function(options)
			local tracker = original.new(options)
			local index = #tracker_inputs + 1
			tracker_inputs[index] = 0
			local input = tracker.input
			tracker.input = function(...)
				tracker_inputs[index] = tracker_inputs[index] + 1
				return input(...)
			end
			return tracker
		end
		package.loaded[module_name] = wrapped
		local foreign = setmetatable({}, { __tostring = function() error("must not format a foreign error") end })
		local first, launches, observe = nil, 0, false
		local writer = Fakes.sqlite_writer()
		local ok, err = pcall(function()
			with_collector(function(k)
				local now = math.floor(require("core.logger.engine.monotonic").now_ms())
				k.on_keydown("a", now, "owned")
				local called, failure = pcall(k.reset_session)
				helpers.assert_eq(called, false)
				helpers.assert_true(failure == foreign, "the original error object must propagate without formatting")
				helpers.assert_true(k.has_flush_debt(), "uncertain native ownership must remain retained")
				k.on_keydown("b", now + 100, "owned")
				helpers.assert_eq(tracker_inputs[1], 1, "the retired rollback branch cannot receive later input")
				helpers.assert_eq(tracker_inputs[2], 1, "the successor remains the sole live capture owner")
				observe, first.result = true, { committed = true }
				helpers.assert_true(k.pump_flush())
				helpers.assert_true(k.reset_session())
			end, function(_, device, payload)
				launches = launches + 1
				if launches > 1 then return writer.start_flush(device, payload) end
				first = { pump = function() return observe end, is_settled = function() return observe end,
					is_retryable = function() return false end, phase = function() return "commit" end,
					cancel = function() return false end,
					is_read_safe = function() if not observe then error(foreign, 0) end; return true end }
				return first
			end)
		end)
		package.loaded[module_name] = original
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("one-click owned metrics session reset", function()
	it("reset-one-click: completes once after its exact native ACK with an opaque receipt", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			local origin, replies, receipt = k.get_flush_status().generation, {}, nil
			helpers.assert_true(k.request_session_reset(function(success, completed)
				replies[#replies + 1], receipt = success, completed
			end))
			helpers.assert_eq(#replies, 0)
			assert_false(k.reset_session(), "a borrowed synchronous reset cannot replace the user request")
			assert_false(k.request_session_reset(function() error("duplicate callback") end))
			operations[1].outcome = "commit"
			assert_false(k.pump_flush())
			helpers.assert_eq(#replies, 0, "SQLite COMMIT without physical cleanup is not completion")
			operations[1].physical = true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(replies, { true })
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
			local generation, success = k.reset_receipt_generation(receipt, origin)
			helpers.assert_eq(generation, k.get_flush_status().generation)
			helpers.assert_eq(success, true)
			receipt.generation = -1
			helpers.assert_eq(k.reset_receipt_generation(receipt, origin), generation, "caller fields carry no authority")
			helpers.assert_nil(k.reset_receipt_generation({}, origin))
			helpers.assert_nil(k.reset_receipt_generation(receipt, origin + 1))
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(#replies, 1)
			helpers.assert_true(k.reset_session())
			helpers.assert_nil(k.reset_receipt_generation(receipt, origin), "a later generation retires the old receipt")
		end)
	end)

	it("reset-one-click: automatically closes fresh input before completing the same request", function()
		with_collector(function(k, operations)
			local replies = {}
			k.on_keydown("a", 1000, "owned")
			helpers.assert_true(k.request_session_reset(function(success) replies[#replies + 1] = success end))
			k.on_keydown("b", 1100, "owned")
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(#operations, 1, "receipt pumping must not acquire fresh successor work")
			for _ = 1, 3 do helpers.assert_true(k.pump_flush()) end
			helpers.assert_eq(#operations, 1, "idle pumping leaves fresh dispatch to the periodic scheduler")
			assert_false(k.flush())
			helpers.assert_eq(#operations, 2, "the periodic dispatcher closes the same request without another click")
			helpers.assert_eq(#replies, 0)
			helpers.assert_eq(operations[2].payload.raw.typing[1].text, "b")
			operations[2].outcome, operations[2].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(replies, { true })
			helpers.assert_eq(k.get_app_stats().owned.keystrokes, 2)
			helpers.assert_eq(k.get_session_stats().keystrokes, 0)
		end)
	end)

	it("reset-one-click: a refused constructor completes false without altering its session", function()
		local admitted, writer = false, Fakes.sqlite_writer()
		with_collector(function(k)
			local now = math.floor(require("core.logger.engine.monotonic").now_ms())
			k.on_keydown("a", now, "owned")
			local origin, replies, receipt = k.get_flush_status().generation, {}, nil
			helpers.assert_true(k.request_session_reset(function(success, completed)
				replies[#replies + 1], receipt = success, completed
			end))
			helpers.assert_eq(replies, { false })
			local _, success = k.reset_receipt_generation(receipt, origin)
			helpers.assert_eq(success, false)
			k.on_keydown("b", now + 100, "owned")
			admitted = true
			helpers.assert_true(k.flush())
			helpers.assert_eq(#writer.session_events, 1, "a refused request cannot close its original session")
			helpers.assert_eq(writer.typing[1].row.text, "ab")
		end, function(_, device, payload)
			if not admitted then return nil end
			return writer.start_flush(device, payload)
		end)
	end)
end)

helpers.describe("one-click rendered reset with native SQLite", function()
	it("reset-one-click-native: one menu action finishes after COMMIT without a refusal ERROR", function()
		local database = os.tmpname()
		os.remove(database)
		local native = require("tests.support.metrics.native_fixture")
		local logger, i18n = require("core.logger.engine.shim"), require("core.i18n.engine.i18n")
		local previous_info, previous_error = logger.info, logger.error
		local startup = "onboarding.ui.menu_start_at_login"
		local previous_startup = package.loaded[startup]
		local successes, refusals = 0, 0
		logger.info = function(tag, message, ...)
			if message == "Metrics session reset." then successes = successes + 1 end
			return previous_info(tag, message, ...)
		end
		logger.error = function(tag, message, ...)
			if message == "Metrics session reset was refused; the session is unchanged." then refusals = refusals + 1 end
			return previous_error(tag, message, ...)
		end
		package.loaded[startup] = { command_available = function() return false end, enabled = function() return false end,
			snapshot = function() return { command_available = false, enabled = false } end }
		local ok, err = pcall(function()
			native.with(function(k)
				k.init({ sqlite_path = database })
				require("tests.support.metrics.consent_fixture").enable(k)
				k.on_keydown("a", math.floor(require("core.logger.engine.monotonic").now_ms()), "owned")
				local menu = helpers.load_module("menu.ui.builder.builder").build({ keystats = k })
				local reset
				for _, parent in ipairs(menu) do
					if parent.title == i18n.get("menu.metrics.title") then
						for _, row in ipairs(parent.menu or {}) do
							if row.title == i18n.get("menu.metrics.reset_session") then reset = row end
						end
					end
				end
				helpers.assert_true(reset ~= nil and type(reset.fn) == "function")
				helpers.assert_true(reset.fn(), "one rendered click accepts its healthy native operation")
				helpers.assert_eq(successes, 0)
				helpers.assert_eq(refusals, 0)
				helpers.assert_eq(k.get_session_stats().keystrokes, 1, "no live reset before its actual COMMIT")
				native.flush(k)
				helpers.assert_eq(k.get_session_stats().keystrokes, 0)
				helpers.assert_eq(successes, 1)
				helpers.assert_eq(refusals, 0)
				helpers.assert_eq(require("metrics.engine.journal.sqlite_writer").query_rows("SELECT COUNT(*) FROM events_typing;"), { "1" })
			end)
		end)
		logger.info, logger.error, package.loaded[startup] = previous_info, previous_error, previous_startup
		os.remove(database)
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("owned reset bridge completion", function()
	for _, mode in ipairs({ "current", "closed", "replacement", "forged", "rebound", "duplicate" }) do
		it("reset-owned-page: " .. mode .. " keeps its exact source and document receipt", function()
			with_collector(function(k, operations)
				local bridge = helpers.load_module("metrics.ui.metrics_apps.bridge")
				bridge._reset()
				local epoch, reads, pushed = 1, 0, {}
				k.get_dashboard_payload = function()
					reads = reads + 1
					return { metrics_manifest = { witness = 17 }, app_icons = {}, _prefetch_data = {}, driver_meta = { os = "linux" } }
				end
				if mode == "forged" or mode == "duplicate" then
					local start = k.request_session_reset
					k.request_session_reset = function(complete)
						return start(function(success, receipt)
							if mode == "forged" then complete(success, { generation = k.get_flush_status().generation })
							else complete(success, receipt); complete(success, receipt) end
						end)
					end
				end
				local state = { keystats = k, webview_manager = {
					page_current = function(app, owner) return app == "metrics_apps" and owner == epoch end,
				} }
				bridge._push = function(reply) pushed[#pushed + 1] = reply; return true end
				k.on_keydown("a", 1000, "owned")
				local generation = k.get_flush_status().generation
				helpers.assert_nil(bridge.on_message({ action = "reset" }, state, { app_name = "metrics_apps", epoch = 1 }))
				helpers.assert_eq(reads, 0)
				helpers.assert_eq(#pushed, 0)
				if mode == "closed" then bridge.on_window_closed(1); epoch = 2 end
				if mode == "replacement" then state.keystats = {} end
				if mode == "rebound" then k.reset_receipt_generation = function() error("replacement verifier must not run") end end
				operations[1].outcome, operations[1].physical = "commit", true
				helpers.assert_true(k.pump_flush())
				helpers.assert_eq(k.get_session_stats().keystrokes, 0, "the admitted business request finishes independently of page publication")
				helpers.assert_eq(k.get_flush_status().generation, generation + 2)
				local expected = (mode == "current" or mode == "duplicate") and 1 or 0
				helpers.assert_eq(#pushed, expected)
				helpers.assert_eq(reads, expected, "invalid ownership cannot even read a replacement page's payload")
				if expected == 1 then
					helpers.assert_eq(pushed[1].reset, true)
					helpers.assert_eq(pushed[1].metrics_manifest.witness, 17)
				end
				bridge._reset()
			end)
		end)
	end
end)

helpers.describe("owned reset native bridge", function()
	it("reset-one-click-native: the real async writer sends one complete page reply", function()
		local database = os.tmpname()
		os.remove(database)
		local native = require("tests.support.metrics.native_fixture")
		local ok, err = pcall(function()
			native.with(function(k)
				k.init({ sqlite_path = database })
				require("tests.support.metrics.consent_fixture").enable(k)
				k.on_keydown("a", math.floor(require("core.logger.engine.monotonic").now_ms()), "owned")
				local bridge = helpers.load_module("metrics.ui.metrics_apps.bridge")
				bridge._reset()
				local pushed = {}
				bridge._push = function(reply) pushed[#pushed + 1] = reply; return true end
				local state = { keystats = k, webview_manager = { page_current = function(app, epoch)
					return app == "metrics_apps" and epoch == 1
				end } }
				helpers.assert_nil(bridge.on_message({ action = "reset" }, state, { app_name = "metrics_apps", epoch = 1 }))
				helpers.assert_eq(#pushed, 0)
				native.flush(k)
				helpers.assert_eq(#pushed, 1)
				helpers.assert_eq(pushed[1].reset, true)
				helpers.assert_eq(pushed[1].metrics_manifest[os.date("%Y-%m-%d")].owned.chars, 1)
				helpers.assert_eq(k.get_session_stats().keystrokes, 0)
				bridge._reset()
			end)
		end)
		os.remove(database)
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("owned reset admission and shutdown", function()
	it("reset-one-click: pre-existing debt refuses without a hidden continuation", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			assert_false(k.flush())
			local callbacks = 0
			assert_false(k.request_session_reset(function() callbacks = callbacks + 1 end))
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.pump_flush())
			helpers.assert_eq(callbacks, 0)
			helpers.assert_eq(k.get_session_stats().keystrokes, 1, "an unrelated COMMIT cannot finish a refused request")
		end)
	end)

	it("reset-one-click: shutdown cancels its callback once without a success receipt", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			local origin, replies, receipt = k.get_flush_status().generation, {}, nil
			helpers.assert_true(k.request_session_reset(function(success, completed)
				replies[#replies + 1], receipt = success, completed
			end))
			assert_false(k.stop())
			helpers.assert_eq(replies, { false })
			helpers.assert_nil(k.reset_receipt_generation(receipt, origin), "a stopping collector cannot authorize a page reply")
			operations[1].outcome, operations[1].physical = "commit", true
			helpers.assert_true(k.stop())
			helpers.assert_eq(replies, { false })
		end)
	end)
end)

helpers.describe("native sampled reset acknowledgement", function()
	it("reset-sampled-native-ack: consumes the exact committed reset source once", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local root = helpers.driver_root()
		local fixture = root .. "/tests/hardware/metrics/run_reset_ack.lua"
		local runtime, provider = "luajit", ""
		if rawget(_G, "jit") then
			-- Distribution suites compile real luv outside the default C search path.
			runtime = assert(require("core.process.interpreter").from_arguments(arg))
			provider = " LUA_CPATH=" .. quote(package.cpath)
		end
		-- A stock-Lua parent cannot lend its native-module ABI to the JIT child.
		local status = os.execute("env -u LUA_PATH -u LUA_CPATH" .. provider .. " " .. quote(runtime) .. " "
			.. quote(fixture) .. " " .. quote(root))
		helpers.assert_true(status == true or status == 0, "actual sampled reset must finish once after COMMIT and cleanup")
	end)
end)

helpers.describe("dashboard export and purge through the owning writer", function()
	local function tombstones(op)
		local found = {}
		for _, event in ipairs(op.payload.raw.system or {}) do
			if event.action == "metrics_purge" then found[#found + 1] = event end
		end
		return found
	end

	it("metrics-purge-after-settle: the tombstone waits for the pending flush and completes after its own COMMIT", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			k.flush()
			helpers.assert_eq(#operations, 1)
			local replies = {}
			helpers.assert_true(k.request_metrics_maintenance("purge", function(success, path)
				replies[#replies + 1] = { success, path }
			end))
			assert_false(k.request_metrics_maintenance("export", function() error("duplicate owner") end))
			helpers.assert_eq(#tombstones(operations[1]), 0, "the tombstone must not ride the unsettled flush")
			operations[1].outcome, operations[1].physical = "commit", true
			k.pump_flush()
			helpers.assert_eq(#operations, 2, "the settled flush hands over to the tombstone's flush")
			local tombstone = tombstones(operations[2])
			helpers.assert_eq(#tombstone, 1)
			helpers.assert_true(tombstone[1].ts:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.%d%d%d$") ~= nil)
			helpers.assert_true(tombstone[1].metadata.utc:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.%d%d%d$") ~= nil)
			helpers.assert_eq(tombstone[1].ts, tombstone[1].metadata.utc, "a Linux tombstone stamps ts in UTC (KMD-1)")
			helpers.assert_eq(#replies, 0, "no answer before the tombstone commits")
			operations[2].outcome, operations[2].physical = "commit", true
			k.pump_flush()
			helpers.assert_eq(replies, { { true, nil } })
		end)
	end)

	it("metrics-purge-refused: a stopping writer answers false once", function()
		with_collector(function(k, operations)
			k.on_keydown("a", 1000, "owned")
			k.flush()
			local replies = {}
			helpers.assert_true(k.request_metrics_maintenance("purge", function(success) replies[#replies + 1] = success end))
			operations[1].outcome, operations[1].physical = "abort", true
			k.stop()
			helpers.assert_eq(replies, { false })
		end)
	end)

	it("metrics-export-after-settle: the copy is taken by VACUUM INTO once the flush settles", function()
		with_collector(function(k, operations, writer)
			local home = os.tmpname()
			os.remove(home)
			assert(os.execute("mkdir -p '" .. home .. "/Downloads'"))
			local getenv = os.getenv
			os.getenv = function(name)
				if name == "HOME" then return home end
				if name == "XDG_DOWNLOAD_DIR" then return nil end
				return getenv(name)
			end
			local ok, err = pcall(function()
				k.on_keydown("a", 1000, "owned")
				k.flush()
				writer.executed = {}
				local replies = {}
				helpers.assert_true(k.request_metrics_maintenance("export", function(success, path)
					replies[#replies + 1] = { success, path }
				end))
				helpers.assert_eq(#writer.executed, 0, "no copy of an unsettled store")
				operations[1].outcome, operations[1].physical = "commit", true
				k.pump_flush()
				helpers.assert_eq(#replies, 1)
				helpers.assert_eq(replies[1][1], true)
				helpers.assert_true(replies[1][2]:match("^" .. home:gsub("%p", "%%%0")
					.. "/Downloads/ergopti%-metrics%-%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d%.sqlite$") ~= nil)
				helpers.assert_eq(writer.executed[#writer.executed], "VACUUM INTO '" .. replies[1][2] .. "';")
			end)
			os.getenv = getenv
			os.execute("rm -rf '" .. home .. "'")
			if not ok then error(err, 0) end
		end)
	end)

	it("metrics-maintenance-vectors: the shared helper renders the shared tombstone and export name", function()
		local Maintenance = require("metrics.engine.maintenance")
		local handle = assert(io.open(require("core.fs.engine.paths").shared(
			"tests/corpus/keystats/metrics_maintenance_vectors.json"), "rb"))
		local vectors = require("core.text.engine.json").decode(handle:read("*a"))
		handle:close()
		local tombstone = Maintenance.tombstone(vectors.tombstone.epoch, require("core.timing.host_zone"))
		helpers.assert_eq(tombstone.action, vectors.tombstone.action)
		helpers.assert_eq(tombstone.metadata.utc, vectors.tombstone.utc)
		helpers.assert_eq(tombstone.ts:sub(-4), vectors.tombstone.millis)
		helpers.assert_eq(tombstone.ts:sub(1, 10), tombstone.date)
		local name = Maintenance.export_file_name(vectors.tombstone.epoch, require("core.timing.host_zone"))
		helpers.assert_eq(name:sub(1, #vectors.export.prefix), vectors.export.prefix)
		helpers.assert_eq(name:sub(-#vectors.export.extension), vectors.export.extension)
		helpers.assert_true(name:match("^ergopti%-metrics%-%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d%.sqlite$") ~= nil)
		helpers.assert_eq(Maintenance.downloads_dir(function(key) return ({ HOME = "/h" })[key] end), "/h/Downloads")
		helpers.assert_eq(Maintenance.downloads_dir(function(key)
			return ({ HOME = "/h", XDG_DOWNLOAD_DIR = "/d" })[key]
		end), "/d")
		helpers.assert_nil(Maintenance.downloads_dir(function() return nil end))
	end)

	it("metrics-maintenance-kind: an unknown kind or a missing callback is refused", function()
		with_collector(function(k)
			assert_false(k.request_metrics_maintenance("drop", function() end))
			assert_false(k.request_metrics_maintenance("purge"))
		end)
	end)
end)

require("tests.support.metrics.home_fixture").it("owned-flush-empty-ngram: native stop commits admitted zero-count groups", function()
	local Home = require("tests.support.metrics.home_fixture")
	local Native = require("tests.support.metrics.native_fixture")
	Native.with(function(collector)
		helpers.assert_true(collector.init(Home.options({ sqlite_path = Home.fresh_db() })))
		require("tests.support.metrics.consent_fixture").enable(collector)
		local now = require("core.logger.engine.monotonic").now_ms()
		for index = 1, 10 do collector.record_hotstring("Editor", "😀", "😀😀", now + index, "static", 1, index == 10) end
		Native.flush(collector)
		Native.flush(collector)
		local until_ms = now + require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
		while not collector.stop() and require("core.logger.engine.monotonic").now_ms() < until_ms do
			require("luv").run("nowait")
			require("luv").sleep(1)
		end
		helpers.assert_true(collector.stop(), "the native stop must retire")
		helpers.assert_true(collector.get_flush_status().committed, "an empty n-gram group must not refuse the closing transaction")
		local writer = require("metrics.engine.journal.sqlite_writer")
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", {}, "ngram_chars"), "the public empty insertion remains a no-op")
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", nil, "ngram_chars"), "malformed input remains refused")
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", { word = 1 }, "not_a_table"), "an unknown table remains refused")
	end)
end)

require("tests.support.metrics.home_fixture").it("owned-flush-empty-ngram: native transactions refuse malformed no-op groups", function()
	local Home = require("tests.support.metrics.home_fixture")
	require("tests.support.metrics.native_fixture").with(function(collector)
		helpers.assert_true(collector.init(Home.options({ sqlite_path = Home.fresh_db() })))
		local writer = require("metrics.engine.journal.sqlite_writer")
		local now = require("core.logger.engine.monotonic").now_ms
		local uv = require("luv")
		local groups = { { word = "bad" }, { word = -1 }, { word = 0 / 0 }, { word = {} },
			{ word = { c = 0, sources = "bad" } }, { word = { c = 0, td = "bad" } },
			{ word = { c = 0, sources = { manual = -1 } } },
			{}, { word = 0 }, { word = { c = 0, td = 0, cd = 0, e = 1, sources = { hotstring = 0 } } },
			{ word = "bad", valid = { c = 1, sources = { manual = 2, negative = -1, invalid = "bad" } } } }
		for index, group in ipairs(groups) do
			local expected = index > 7
			local operation = assert(writer.start_flush("fixture", {
				raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} },
				upserts = { { kind = "ngrams", args = { "2026-11-07", "Editor", group, "ngram_chars" } } },
			}))
			local until_ms = now() + require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
			while not operation:is_settled() and now() < until_ms do
				operation:pump()
				if operation:is_retryable() then operation:cancel() end
				uv.run("nowait"); uv.sleep(1)
			end
			helpers.assert_true(operation:is_settled(), "the native transaction must retire")
			helpers.assert_eq(operation.result.committed, expected, "only structurally valid zero-count groups may commit: " .. index)
		end
		helpers.assert_eq(writer.query_rows("SELECT count(*) FROM ngram_chars;"), { "1" }, "only the historical positive path writes a row")
		helpers.assert_eq(writer.query_rows("SELECT token,c,esrc_json FROM ngram_chars;"), { 'valid|1|{"manual":2}' }, "mixed groups keep the original positive-row and source filters")
	end)
end)
