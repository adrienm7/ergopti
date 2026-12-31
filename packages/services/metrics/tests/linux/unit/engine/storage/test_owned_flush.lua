--- tests/unit/metrics/engine/storage/test_owned_flush.lua

--- Logical ownership regressions. Native SQLite/pipe/process receipts are covered
--- by run_sqlite_owned_flush_receipts.lua; these ports deliberately stage ACKs.
local helpers = require("tests.helpers")
local Await = require("tests.support.core.await")
local it = require("tests.support.metrics.preferences_fixture").it
local Fakes = require("tests.fakes")
local function assert_false(value) helpers.assert_eq(value, false) end
require("core.logger.engine.monotonic") -- Load the genuine clock before temporary native ports.

-- The launcher that replaces itself with sqlite3, as its command line names it.
local WORKER = "sqlite_process_worker.lua"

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
		local native_popen = require("tests.lua.core.runner_poisoned_path").native(io.popen)
		helpers.assert_eq(debug.getinfo(native_popen, "S").what, "C", "the real native child pipe must execute")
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
	for _, action in ipairs({ "stop", "flush" }) do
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
				local original_hrtime, skew_ns = uv.hrtime, 0
				uv.hrtime = function() return original_hrtime() + skew_ns end
				batch.start = function(...)
					helpers.assert_eq(select(3, ...).timeout_ms, operation_ms, "every real child keeps its canonical deadline")
					if armed and starts + 1 == constructor then
						armed, delayed = false, delayed + 1
						-- Construction can block before the genuine operation starts its
						-- own unchanged deadline. The clock moves by that time, nothing
						-- waits for it. No native receipt is synthesized here.
						skew_ns = skew_ns + operation_ms * 1000000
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
						if action == "flush" then
							native.flush(owner)
							helpers.assert_eq(owner.get_session_stats().keystrokes, 1, "a COMMIT must preserve the live session")
						end
					end)
				end, debug.traceback)
				batch.start, uv.hrtime = original_start, original_hrtime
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
	it("native-fixture-replacement: a launcher is stopped as the program it became", function()
		local uv = require("luv")
		local ended = false
		local child, pid = assert(uv.spawn("/bin/sh", {
			args = { "-c", "sleep 0.2; exec sleep 600", "ergopti-launcher" },
		}, function() ended = true end))
		local replaced = Await.replaced(pid, "ergopti-launcher")
		local file = assert(io.open("/proc/" .. pid .. "/comm", "r"))
		local program = file:read("*l")
		file:close()
		local stopped = Await.stop(pid)
		assert(uv.kill(pid, "sigkill"))
		while not ended do uv.run("once") end
		uv.close(child)
		uv.run("nowait")
		helpers.assert_true(replaced and stopped)
		helpers.assert_eq(program, "sleep", "a stop sent before the replacement can be lost")
	end)
	it("native-fixture-retirement: observes a real timed-out child until physical retirement", function()
		local uv = require("luv")
		local native = require("tests.support.metrics.native_fixture")
		local batch = require("core.fs.engine.sqlite_batch_process")
		local operation_ms = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms")
		local original_spawn, original_start = uv.spawn, batch.start
		local original_hrtime, skew_ns = uv.hrtime, 0
		uv.hrtime = function() return original_hrtime() + skew_ns end
		for _, name in ipairs({ "spawn", "run", "sleep", "new_check", "check_start", "walk" }) do
			helpers.assert_eq(debug.getinfo(uv[name], "S").what, "C", "the regression requires the actual native " .. name)
		end
		local before = {}
		uv.walk(function(handle) before[handle] = true end)
		local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-fixture-retirement-XXXXXX"))
		local collector, child, pid, check
		local armed, blocked, exited, stopped = false, false, false, false
		uv.spawn = function(executable, options, callback)
			if armed and not pid and options.args and tostring(options.args[1]):find(WORKER, 1, true) then
				local handle, actual_pid, code = original_spawn(executable, options, function(...)
					exited = true
					return callback(...)
				end)
				if handle then
					pid = actual_pid
					-- Judged below: the process owner catches what its spawn raises, and
					-- the child it then never knew was told as a handle left open.
					stopped = Await.replaced(pid, WORKER) and Await.stop(pid)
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
					-- exit and close receipts get their next observation turn. The
					-- clock moves by that time, nothing waits for it.
					skew_ns = skew_ns + operation_ms * 1000000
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
		uv.spawn, batch.start, uv.hrtime = original_spawn, original_start, original_hrtime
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
		helpers.assert_true(stopped, "the child must have stopped before anything else reaches it")
		helpers.assert_true(retired, "even the negative baseline must physically retire its child")
		helpers.assert_true(blocked and exited, "the actual callback and native exit must execute")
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
				flush = function() return false end,
				has_flush_debt = function() return true end,
				pump_flush = function() calls = calls + 1 end,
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
				return pcall(fixture.flush, modeled)
			end)
			package.loaded[module_name] = previous
			helpers.assert_true(called, ok)
			helpers.assert_eq(ok, false, "an unchanged phase must never renew indefinitely")
			helpers.assert_contains(detail, "the snapshot must commit before its projection is readable")
			local physical = phase == "reservation" or phase == "commit" or phase == "resolve" or phase == "cleanup"
			local windows = physical and 2 or 1
			helpers.assert_eq(now, windows * budget, "only a physical phase receives one bounded retirement observation window")
			helpers.assert_eq(calls, windows * 4, "each bounded observation must drive its original public owner")
		end)
	end
end)

helpers.describe("native metrics fixture finite observation contract", function()
	for _, scenario in ipairs({
		{ name = "stable ownership expires", frozen = true, phases = { "reservation", "reservation", "reservation" }, generations = { 1, 1, 1 },
			error = "the snapshot must commit before its projection is readable" },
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
			for _, name in ipairs({ "flush", "has_flush_debt", "pump_flush", "get_flush_status" }) do
				helpers.assert_eq(type(real[name]), "function", "the model must mirror the real public methods")
			end
			local uv = require("luv")
			for _, name in ipairs({ "hrtime", "run", "sleep" }) do
				helpers.assert_eq(type(uv[name]), "function", "the model must mirror the real native methods")
			end
			local budget = require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1000000
			local now, calls = 0, 0
			local function settled() return not scenario.frozen and calls >= #scenario.phases end
			local modeled = {
				flush = function() return false end,
				has_flush_debt = function() return not settled() end,
				pump_flush = function() calls = calls + 1 end,
				get_flush_status = function()
					if settled() then return { phase = "idle", generation = 1, committed = true } end
					local index = scenario.frozen and math.min(calls + 1, #scenario.phases) or calls + 1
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
				return pcall(native.flush, modeled)
			end)
			package.loaded[module_name] = previous
			helpers.assert_true(called, ok)
			if scenario.error then
				helpers.assert_eq(ok, false, "invalid observation progress must never acquire an acknowledgment")
				helpers.assert_contains(detail, scenario.error)
			else
				helpers.assert_true(ok, detail)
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

	it("blocks migration, re-init and category edits through retained debt", function()
		with_collector(function(k, ops)
			k.on_keydown("a", 1000, "owned"); k.flush()
			assert_false(k.init({ sqlite_path = "/tmp/other.sqlite" }))
			helpers.assert_eq(k.configuration_snapshot(), nil, "scope preparation must refuse before acquiring runtime rollback")
			assert_false(k.clear_cache())
			assert_false(k.set_app_category("owned", "productive", 1))
			assert_false(k.migrate_stored_text())
			ops[1].outcome, ops[1].physical = "abort", true
			k.pump_flush()
			assert_false(k.clear_cache())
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
			-- The answer waits for data.sql to be flushed and replaced
			for _ = 1, 500 do
				if #replies > 0 then break end
				require("luv").run("once")
				k.pump_flush()
			end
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
		local writer = require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer"))
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", {}, "ngram_chars"), "the public empty insertion remains a no-op")
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", nil, "ngram_chars"), "malformed input remains refused")
		helpers.assert_nil(writer.upsert_ngrams("fixture", "2026-11-07", "Editor", { word = 1 }, "not_a_table"), "an unknown table remains refused")
	end)
end)

require("tests.support.metrics.home_fixture").it("owned-flush-empty-ngram: native transactions refuse malformed no-op groups", function()
	local Home = require("tests.support.metrics.home_fixture")
	require("tests.support.metrics.native_fixture").with(function(collector)
		helpers.assert_true(collector.init(Home.options({ sqlite_path = Home.fresh_db() })))
		local writer = require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer"))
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
