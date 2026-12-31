--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_batch_process.lua

--- The transport model exposes each write/shutdown/exit receipt independently;
--- native regressions (tests/hardware/core/run_sqlite_owned_flush_receipts.lua)
--- exercise the same public transport with real SQLite.
local helpers = require("tests.helpers")
local Monotonic = require("core.logger.engine.monotonic") -- Never freeze a temporary native port into the clock.
local names = { "luv", "core.process.adapters.owned_process", "core.fs.engine.sqlite_batch_process" }
local OPTIONS = { timeout_ms = 1000 }

--- A luv whose pipe hands each write and shutdown to the test.
local function pipe_port(ports)
	return {
		exepath = function() return "/owned/luajit" end,
		os_getpid = function() return 1234 end,
		update_time = function() ports.fresh = true end,
		new_pipe = function()
			helpers.assert_true(ports.fresh, "new native ownership must use fresh loop time")
			return {}
		end,
		write = function(pipe, text, callback)
			ports.writes[#ports.writes + 1] = { pipe = pipe, text = text, callback = callback }
			if ports.write_refused then return nil end
			if ports.write_throws then error("controlled acquired write") end
			return {}
		end,
		shutdown = function(pipe, callback)
			ports.shutdowns[#ports.shutdowns + 1] = { pipe = pipe, callback = callback }
			return {}
		end,
	}
end

--- A process owner that starts what it is asked and settles when the test says so.
local function process_port(ports)
	return { start = function(executable, args, options)
		local operation = { started = true, running = true, settled = false, cancels = 0 }
		function operation:is_running() return self.running end
		function operation:is_settled() return self.settled end
		function operation:cancel()
			self.cancels, self.running = self.cancels + 1, false
			options.stdin_owner:cancel()
			return self.settled
		end
		ports.workers[#ports.workers + 1] = { executable = executable, args = args, options = options, operation = operation }
		return operation
	end }
end

local function with_transport(body)
	local previous, previous_now = {}, Monotonic.now_ms
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local ports = { writes = {}, shutdowns = {}, workers = {}, now = 0 }
	Monotonic.now_ms = function() return ports.now end
	package.loaded["luv"] = pipe_port(ports)
	package.loaded["core.process.adapters.owned_process"] = process_port(ports)
	package.loaded["core.fs.engine.sqlite_batch_process"] = nil
	local ok, err = xpcall(function() body(require("core.fs.engine.sqlite_batch_process"), ports) end, debug.traceback)
	Monotonic.now_ms = previous_now
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- The acknowledgment the last written script asks for.
local function ack(ports) return ports.writes[#ports.writes].text:match("%.print (%S+)\n$") .. "\n" end

--- Answers the last script as sqlite3 does.
local function answer(ports, worker, body)
	ports.writes[#ports.writes].callback(nil)
	worker.options.on_output(body .. ack(ports), "stdout")
end

helpers.describe("private SQLite stdin transport", function()
	helpers.it("never places private SQL in argv or retained process output", function()
		with_transport(function(process, ports)
			local sql = "SELECT 'owned-private-transport';"
			local request = process.start("-database.sqlite", sql, OPTIONS)
			local worker = ports.workers[1]
			helpers.assert_eq(worker.args[2], "1234")
			helpers.assert_eq(worker.args[3], "./-database.sqlite")
			helpers.assert_eq(worker.options.capture_output, false)
			for _, value in ipairs(worker.args) do helpers.assert_true(not value:find(sql, 1, true)) end
			helpers.assert_eq(ports.writes[1].text:sub(1, #sql), sql)
			worker.options.on_output("secret-error-body", "stderr")
			helpers.assert_eq(request:poll(), nil)
			answer(ports, worker, "1\n")
			helpers.assert_true(request:poll().ok)
			helpers.assert_eq(request:poll().output, "1\n")
		end)
	end)

	helpers.it("runs the scripts of every flush on one process (linux-flush-one-worker)", function()
		with_transport(function(process, ports)
			for index = 1, 9 do
				local request = process.start("database.sqlite", "SELECT " .. index .. ";", OPTIONS)
				answer(ports, ports.workers[1], index .. "\n")
				helpers.assert_eq(request:poll().output, index .. "\n")
			end
			helpers.assert_eq(#ports.workers, 1)
			helpers.assert_eq(#ports.writes, 9)
			helpers.assert_eq(#ports.shutdowns, 0, "the input stays open between scripts")
		end)
	end)

	helpers.it("waits for the write's own receipt after the acknowledgment", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			ports.workers[1].options.on_output("1\n" .. ack(ports), "stdout")
			helpers.assert_eq(request:poll(), nil)
			ports.writes[1].callback(nil)
			helpers.assert_true(request:poll().ok)
		end)
	end)

	helpers.it("reads an acknowledgment that arrives in pieces", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			ports.writes[1].callback(nil)
			for char in ("7\n" .. ack(ports)):gmatch(".") do
				helpers.assert_eq(request:poll(), nil)
				ports.workers[1].options.on_output(char, "stdout")
			end
			helpers.assert_eq(request:poll().output, "7\n")
		end)
	end)
end)

helpers.describe("SQLite flush worker replaced after a failure", function()
	helpers.it("a refused script ends with its process, and the next one starts another", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "BROKEN;", OPTIONS)
			local operation = ports.workers[1].operation
			ports.writes[1].callback(nil)
			operation.running = false
			helpers.assert_eq(request:poll(), nil, "an exit alone cannot acknowledge native cleanup")
			helpers.assert_true(ports.workers[1].options.stdin_owner:is_settled(), "the exit releases the input")
			operation.settled, operation.result = true, { exit_code = 1 }
			helpers.assert_eq(request:poll().ok, false)
			helpers.assert_eq(request:poll().exit_code, 1)
			local retry = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			helpers.assert_eq(#ports.workers, 2)
			answer(ports, ports.workers[2], "1\n")
			helpers.assert_true(retry:poll().ok)
		end)
	end)

	helpers.it("replaces a worker that died between two scripts before sending the next", function()
		with_transport(function(process, ports)
			local first = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			answer(ports, ports.workers[1], "1\n")
			helpers.assert_true(first:poll().ok)
			ports.workers[1].operation.running = false
			process.start("database.sqlite", "SELECT 2;", OPTIONS)
			helpers.assert_eq(#ports.workers, 2)
			helpers.assert_true(ports.writes[2].pipe ~= ports.writes[1].pipe)
		end)
	end)

	helpers.it("a script past its deadline ends the worker", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			ports.now = OPTIONS.timeout_ms - 1
			helpers.assert_eq(request:poll(), nil)
			helpers.assert_eq(ports.workers[1].operation.cancels, 0)
			ports.now = OPTIONS.timeout_ms
			helpers.assert_eq(request:poll(), nil)
			helpers.assert_eq(ports.workers[1].operation.cancels, 1)
			ports.writes[1].callback("ECANCELED")
			ports.workers[1].operation.settled = true
			helpers.assert_eq(request:poll().ok, false)
		end)
	end)
end)

helpers.describe("SQLite flush worker that ended unseen", function()
	helpers.it("costs the daemon one flush, never its life (sqlite-worker-gone-sigpipe)", function()
		local Shell = require("core.process.adapters.shell_runner")
		local fixture = helpers.driver_root() .. "/tests/fixtures/core/native_worker_gone.lua"
		local status = os.execute(Shell.quote(assert(require("luv").exepath())) .. " " .. Shell.quote(fixture))
		helpers.assert_true(status == true or status == 0, "a write to an ended worker must fail, not end its writer")
	end)

	helpers.it("the daemon is protected before it can start a process", function()
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
		local source = file:read("*a")
		file:close()
		local protected = assert(source:find("survive_closed_pipes()", 1, true), "the daemon never asks for it")
		helpers.assert_true(protected < assert(source:find('host_environment").install()', 1, true)))
	end)
end)

helpers.describe("SQLite flush worker input ownership", function()
	helpers.it("cancellation keeps the exact pending write until its callback", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			local input = ports.workers[1].options.stdin_owner
			helpers.assert_eq(request:cancel(), false)
			helpers.assert_eq(input:is_settled(), false)
			helpers.assert_eq(input:can_close(), false)
			ports.writes[1].callback("ECANCELED")
			helpers.assert_true(input:is_settled())
			helpers.assert_eq(input:result().ok, false)
			helpers.assert_eq(#ports.shutdowns, 0)
		end)
	end)

	helpers.it("a throwing acquired write cannot manufacture a cleanup ACK", function()
		with_transport(function(process, ports)
			ports.write_throws = true
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			local input = ports.workers[1].options.stdin_owner
			request:cancel()
			helpers.assert_eq(input:can_close(), false)
			helpers.assert_eq(request:poll(), nil)
			ports.writes[1].callback("ECANCELED")
			helpers.assert_true(input:can_close())
		end)
	end)

	helpers.it("known write refusal settles only stdin, not native process cleanup", function()
		with_transport(function(process, ports)
			ports.write_refused = true
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			helpers.assert_true(ports.workers[1].options.stdin_owner:can_close())
			helpers.assert_eq(request:poll(), nil)
			ports.workers[1].operation.settled = true
			helpers.assert_eq(request:poll().ok, false)
		end)
	end)
end)

helpers.describe("SQLite flush worker's printed bytes", function()
	helpers.it("bounds protocol stdout and rejects overflow without returning its body", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			answer(ports, ports.workers[1], string.rep("x", 256) .. "\n")
			helpers.assert_eq(ports.workers[1].operation.cancels, 1)
			ports.workers[1].operation.settled = true
			helpers.assert_eq(request:poll().ok, false)
			helpers.assert_eq(request:poll().output, nil)
		end)
	end)

	helpers.it("ends a worker that prints outside a script", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			answer(ports, ports.workers[1], "1\n")
			helpers.assert_true(request:poll().ok)
			ports.workers[1].options.on_output("late\n", "stdout")
			helpers.assert_eq(ports.workers[1].operation.cancels, 1)
		end)
	end)

	helpers.it("replaces a worker before its printed bytes reach the process bound", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			local bound = ports.workers[1].options.max_output_bytes
			ports.workers[1].options.on_output(string.rep("x", bound / 2), "stderr")
			answer(ports, ports.workers[1], "1\n")
			helpers.assert_true(request:poll().ok, "never cut inside a script")
			process.start("database.sqlite", "SELECT 2;", OPTIONS)
			helpers.assert_eq(#ports.workers, 2)
			helpers.assert_eq(#ports.shutdowns, 1, "the old one ends at the end of its input")
		end)
	end)

	helpers.it("a second store gets its own worker", function()
		with_transport(function(process, ports)
			local request = process.start("first.sqlite", "SELECT 1;", OPTIONS)
			answer(ports, ports.workers[1], "1\n")
			helpers.assert_true(request:poll().ok)
			process.start("second.sqlite", "SELECT 1;", OPTIONS)
			helpers.assert_eq(#ports.workers, 2)
			helpers.assert_eq(ports.workers[2].args[3], "./second.sqlite")
			helpers.assert_eq(#ports.shutdowns, 1, "the first store is let go")
		end)
	end)
end)

helpers.describe("end of the SQLite flush worker", function()
	local function idle_worker(process, ports)
		local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
		answer(ports, ports.workers[1], "1\n")
		helpers.assert_true(request:poll().ok)
		return ports.workers[1].operation
	end

	helpers.it("has nothing to end before the first script", function()
		with_transport(function(process) helpers.assert_eq(process.close(OPTIONS.timeout_ms), true) end)
	end)

	helpers.it("ends the input and waits for the process", function()
		with_transport(function(process, ports)
			local operation = idle_worker(process, ports)
			helpers.assert_eq(process.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq(process.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq(#ports.shutdowns, 1)
			ports.shutdowns[1].callback(nil)
			operation.running, operation.settled = false, true
			helpers.assert_eq(process.close(OPTIONS.timeout_ms), true)
			helpers.assert_eq(operation.cancels, 0)
		end)
	end)

	helpers.it("ends a worker that outlives its deadline", function()
		with_transport(function(process, ports)
			local operation = idle_worker(process, ports)
			process.close(OPTIONS.timeout_ms)
			ports.now = OPTIONS.timeout_ms
			process.close(OPTIONS.timeout_ms)
			helpers.assert_eq(operation.cancels, 1)
		end)
	end)

	helpers.it("never ends a worker under a script", function()
		with_transport(function(process, ports)
			local request = process.start("database.sqlite", "SELECT 1;", OPTIONS)
			helpers.assert_eq(process.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq(#ports.shutdowns, 0)
			answer(ports, ports.workers[1], "1\n")
			helpers.assert_true(request:poll().ok)
		end)
	end)
end)
