--- tests/unit/core/fs/engine/test_sqlite_batch_worker.lua

--- ==============================================================================
--- MODULE: SQLite Batch Worker
--- DESCRIPTION:
--- The typing history is flushed by one long-lived sqlite3 while the same loop
--- reads the keyboard. A lost acknowledgement would count rows twice, and a
--- worker forgotten alive would hold the database. The pipe and the process are
--- replaced, so each native receipt arrives when a case says so; real SQLite is
--- run by tests/hardware/core/run_sqlite_owned_flush_receipts.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Monotonic = require("core.logger.engine.monotonic")
local MODULE = "core.fs.engine.sqlite_batch_process"
local PROCESS = "core.process.adapters.owned_process"
local OPTIONS = { timeout_ms = 1000 }
-- What the process owner lets a child print, and the answer a script may give.
local PRINT_BOUND, ANSWER_BOUND = 65536, 256

--- Runs a body over a fresh module with its pipe, process and clock replaced.
--- @param body function Receives the module and the ports.
--- @param prepare function|nil Changes the ports before the module loads.
local function with_worker(body, prepare)
	local luv, process, now_ms = package.loaded.luv, package.loaded[PROCESS], Monotonic.now_ms
	local ports = { writes = {}, shutdowns = {}, workers = {}, now = 0, updates = 0 }
	ports.luv = {
		exepath = function() return "/owned/luajit" end,
		os_getpid = function() return 1234 end,
		update_time = function() ports.updates = ports.updates + 1 end,
		new_pipe = function(ipc)
			helpers.assert_eq(ipc, false)
			helpers.assert_true(ports.updates > 0, "a deadline counts from the loop's present time")
			if ports.no_pipe then return nil end
			return {}
		end,
		write = function(pipe, text, callback)
			ports.writes[#ports.writes + 1] = { pipe = pipe, text = text, callback = callback }
			if ports.write_refused then return nil end
			return {}
		end,
		shutdown = function(pipe, callback)
			ports.shutdowns[#ports.shutdowns + 1] = { pipe = pipe, callback = callback }
			return {}
		end,
	}
	ports.start = function(executable, args, options, callback)
		helpers.assert_eq(type(callback), "function", "the process owner refuses a missing completion")
		local operation = {
			started = not ports.start_refused, running = not ports.start_refused, settled = false, cancels = 0,
			is_running = function(self) return self.running end,
			is_settled = function(self) return self.settled end,
			cancel = function(self)
				self.running = false
				self.cancels = self.cancels + 1
				options.stdin_owner:cancel()
				return self.settled
			end,
		}
		table.insert(ports.workers, { operation = operation, options = options, args = args, executable = executable })
		if ports.on_start then ports.on_start(options) end
		return operation
	end
	if prepare then prepare(ports) end
	Monotonic.now_ms = function() return ports.now end
	package.loaded.luv, package.loaded[PROCESS] = ports.luv, { start = ports.start }
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), ports) end)
	package.loaded.luv, package.loaded[PROCESS], Monotonic.now_ms = luv, process, now_ms
	if not ok then error(err, 0) end
end

--- The acknowledgement the last written script asks for.
--- @param ports table
--- @return string
local function ack(ports) return ports.writes[#ports.writes].text:match("%.print (%S+)\n$") .. "\n" end

--- Runs one script to its good end on the last worker.
--- @param Batch table
--- @param ports table
--- @param path string|nil
--- @return table worker
local function run_one(Batch, ports, path)
	local request = Batch.start(path or "/db", "SELECT 1;", OPTIONS)
	local worker = ports.workers[#ports.workers]
	ports.writes[#ports.writes].callback(nil)
	worker.options.on_output("1\n" .. ack(ports), "stdout")
	helpers.assert_eq(request:poll(), { ok = true, output = "1\n" })
	return worker
end

helpers.describe("SQLite batch worker: its start", function()
	helpers.it("runs the bound worker script on the exact store, without its output kept", function()
		with_worker(function(Batch, ports)
			helpers.assert_eq(Batch.is_available(), true)
			run_one(Batch, ports, "/data/db")
			local worker = ports.workers[1]
			helpers.assert_eq(worker.executable, "/owned/luajit")
			local script = assert(io.open(worker.args[1], "r"), "the worker script exists")
			helpers.assert_contains(script:read("*a"), "sqlite3")
			script:close()
			helpers.assert_eq({ worker.args[1]:sub(1, 1), worker.args[2], worker.args[3], #worker.args }, { "/", "1234", "/data/db", 3 })
			helpers.assert_eq({ worker.options.capture_output, worker.options.max_output_bytes }, { false, PRINT_BOUND })
			run_one(Batch, ports, "-odd")
			helpers.assert_eq(ports.workers[2].args[3], "./-odd", "a name never reads as an option")
			helpers.assert_true(ports.workers[2].options.owner ~= worker.options.owner, "two workers may be alive at once")
			helpers.assert_eq(worker.options.owner:match("^[%a-]+"), "sqlite-batch-worker")
			helpers.assert_true(ports.workers[1].options.stdin_owner.handle ~= ports.workers[2].options.stdin_owner.handle)
			helpers.assert_eq(ports.writes[1].pipe, worker.options.stdin_owner.handle)
		end)
	end)

	helpers.it("names the installation's LuaJIT when another Lua runs the daemon", function()
		local jit = rawget(_G, "jit")
		with_worker(function(Batch, ports)
			rawset(_G, "jit", nil)
			local ok, err = pcall(Batch.start, "/db", "SELECT 1;", OPTIONS)
			rawset(_G, "jit", jit)
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(ports.workers[1].executable, "luajit")
		end)
	end)

	helpers.it("gives no request without a pipe or without the event loop", function()
		with_worker(function(Batch, ports)
			ports.no_pipe = true
			helpers.assert_nil(Batch.start("/db", "SELECT 1;", OPTIONS))
			helpers.assert_eq(#ports.workers, 0)
			ports.no_pipe = false
			run_one(Batch, ports)
		end)
		local loaded, preload = package.loaded.luv, package.preload.luv
		for _, luv in ipairs({ false, {}, "luv" }) do
			package.loaded.luv, package.preload.luv = luv or nil, function() error("no luv in this fixture") end
			local ok, Batch = pcall(helpers.fresh_module, MODULE)
			package.loaded.luv, package.preload.luv = loaded, preload
			helpers.assert_true(ok, tostring(Batch))
			helpers.assert_eq(Batch.is_available(), false)
			helpers.assert_nil(Batch.start("/db", "SELECT 1;", OPTIONS))
		end
	end)
end)

helpers.describe("SQLite batch worker: a start that is refused", function()
	helpers.it("refuses a call that could not run", function()
		with_worker(function(Batch, ports)
			for _, case in ipairs({ { nil, "S", OPTIONS }, { "", "S", OPTIONS }, { "\0/db", "S", OPTIONS }, { "/db\0x", "S", OPTIONS },
				{ "/db", nil, OPTIONS }, { "/db", "", OPTIONS }, { "/db", "\0S", OPTIONS }, { "/db", "S\0", OPTIONS },
				{ "/db", "S", nil }, { "/db", "S", {} }, { "/db", "S", { timeout_ms = "9" } }, { "/db", "S", { timeout_ms = 0 } } }) do
				helpers.assert_eq(pcall(Batch.start, case[1], case[2], case[3]), false)
			end
			for _, timeout in ipairs({ 0, -1, "9", false }) do helpers.assert_eq(pcall(Batch.close, timeout), false) end
			helpers.assert_eq(#ports.workers, 0)
			helpers.assert_not_nil(Batch.start("/db", "S", { timeout_ms = 1 }))
			local ok, err = pcall(Batch.start, "/db", "S", OPTIONS)
			helpers.assert_eq(ok, false, "one script at a time")
			helpers.assert_contains(tostring(err), "not settled")
			helpers.assert_eq(#ports.writes, 1)
		end)
	end)

	helpers.it("sends nothing to a process that did not start, and reports its end", function()
		with_worker(function(Batch, ports)
			ports.start_refused = true
			local request = Batch.start("/db", "SELECT 1;", OPTIONS)
			helpers.assert_eq(#ports.writes, 0)
			helpers.assert_eq(request:is_settled(), false)
			ports.workers[1].operation.settled = true
			helpers.assert_eq(request:poll(), { ok = false })
			helpers.assert_eq(request:is_settled(), true)
			helpers.assert_eq(Batch.close(1), true)
		end)
	end)

	helpers.it("ends a process that already printed out of frame while it started", function()
		with_worker(function(Batch, ports)
			ports.on_start = function(options) options.on_output("early", "stdout") end
			Batch.start("/db", "SELECT 1;", OPTIONS)
			helpers.assert_eq(ports.workers[1].operation.cancels, 1)
		end)
		with_worker(function(Batch, ports)
			ports.on_start = function(options) options.on_output("a warning", "stderr") end
			Batch.start("/db", "SELECT 1;", OPTIONS)
			helpers.assert_eq(ports.workers[1].operation.cancels, 0)
		end)
	end)
end)

helpers.describe("SQLite batch worker: an answer", function()
	--- Answers one script with the given chunks.
	--- @param chunks function(token) -> chunks
	--- @return table|nil result What the request gives.
	--- @return number cancels
	local function answered(chunks)
		local result, cancels
		with_worker(function(Batch, ports)
			local request = Batch.start("/db", "SELECT 1;", OPTIONS)
			ports.writes[1].callback(nil)
			for _, chunk in ipairs(chunks(ack(ports))) do ports.workers[1].options.on_output(chunk, "stdout") end
			result, cancels = request:poll(), ports.workers[1].operation.cancels
		end)
		return result, cancels
	end

	helpers.it("may be as long as the protocol allows, not one byte more", function()
		local longest = string.rep("x", ANSWER_BOUND - 1) .. "\n"
		helpers.assert_eq({ answered(function(token) return { longest .. token } end) }, { { ok = true, output = longest }, 0 })
		helpers.assert_eq({ answered(function(token) return { "x" .. longest .. token } end) }, { nil, 1 })
		-- Before its token comes, room is left for exactly that token.
		helpers.assert_eq({ answered(function(token) return { string.rep("x", ANSWER_BOUND + #token) } end) }, { nil, 0 })
		helpers.assert_eq({ answered(function(token) return { string.rep("x", ANSWER_BOUND + #token + 1) } end) }, { nil, 1 })
	end)

	helpers.it("is refused with any byte after its token", function()
		helpers.assert_eq({ answered(function(token) return { "1\n" .. token .. "x" } end) }, { nil, 1 })
		helpers.assert_eq({ answered(function(token) return { "1\n" .. token, "x" } end) }, { { ok = true, output = "1\n" }, 1 })
	end)

	helpers.it("does not keep an overflow to judge the next bytes with", function()
		local _, cancels = answered(function(token) return { string.rep("x", ANSWER_BOUND + #token + 1), "x" } end)
		helpers.assert_eq(cancels, 1)
	end)

	helpers.it("counts only once its script left the daemon, and stays the same after", function()
		with_worker(function(Batch, ports)
			local request = Batch.start("/db", "SELECT 1;", OPTIONS)
			ports.workers[1].options.on_output("1\n" .. ack(ports), "stdout")
			helpers.assert_nil(request:poll())
			ports.writes[1].callback(nil)
			local result = request:poll()
			helpers.assert_eq(result, { ok = true, output = "1\n" })
			ports.now = OPTIONS.timeout_ms * 2
			helpers.assert_eq(rawequal(request:poll(), result), true)
			helpers.assert_eq(request:cancel(), true, "an ended script has nothing to cancel")
			helpers.assert_eq(ports.workers[1].operation.cancels, 0)
		end)
	end)
end)

helpers.describe("SQLite batch worker: a failure", function()
	helpers.it("ends the script with its process and starts another for the next", function()
		with_worker(function(Batch, ports)
			run_one(Batch, ports)
			local request, worker = Batch.start("/db", "BROKEN;", OPTIONS), ports.workers[1]
			ports.writes[2].callback(nil)
			worker.operation.running = false
			helpers.assert_nil(request:poll(), "an exit alone is not the end of the process's pipes")
			helpers.assert_eq(worker.options.stdin_owner:is_settled(), true, "the exit releases the input")
			worker.operation.settled, worker.operation.result = true, { exit_code = 7 }
			helpers.assert_eq(request:poll(), { ok = false, exit_code = 7 })
			run_one(Batch, ports)
			helpers.assert_eq(#ports.workers, 2)
		end)
	end)

	helpers.it("cancels a script exactly at its deadline, counted from its own start", function()
		with_worker(function(Batch, ports)
			ports.now = 500
			local request, operation = Batch.start("/db", "SELECT 1;", OPTIONS), ports.workers[1].operation
			ports.now = 500 + OPTIONS.timeout_ms - 1
			helpers.assert_nil(request:poll())
			helpers.assert_eq(operation.cancels, 0)
			ports.now = 500 + OPTIONS.timeout_ms
			helpers.assert_nil(request:poll())
			helpers.assert_eq(operation.cancels, 1)
		end)
	end)

	helpers.it("cancels on request and settles with the process", function()
		with_worker(function(Batch, ports)
			local request, operation = Batch.start("/db", "SELECT 1;", OPTIONS), ports.workers[1].operation
			helpers.assert_eq(request:cancel(), false)
			helpers.assert_eq(operation.cancels, 1)
			operation.settled = true
			helpers.assert_eq(request:cancel(), true)
		end)
	end)

	helpers.it("ends the process when its script could not be sent", function()
		with_worker(function(Batch, ports)
			local request, worker = Batch.start("/db", "SELECT 1;", OPTIONS), ports.workers[1]
			ports.writes[1].callback("EPIPE")
			helpers.assert_eq(worker.operation.cancels, 1)
			worker.options.on_output(ack(ports), "stdout")
			helpers.assert_nil(request:poll(), "an acknowledgement cannot vouch for a script that was not sent")
		end)
	end)
end)

helpers.describe("SQLite batch worker: its replacement", function()
	helpers.it("comes between two scripts once it printed half of what it may", function()
		for printed, workers in pairs({ [PRINT_BOUND / 2 - 1] = 1, [PRINT_BOUND / 2] = 2 }) do
			with_worker(function(Batch, ports)
				local request, worker = Batch.start("/db", "SELECT 1;", OPTIONS), ports.workers[1]
				local answer = "1\n" .. ack(ports)
				ports.writes[1].callback(nil)
				worker.options.on_output(string.rep("x", printed - #answer - 5), "stderr")
				worker.options.on_output("xxxxx", "stderr")
				worker.options.on_output(answer, "stdout")
				helpers.assert_eq(request:poll().ok, true, "never inside a script")
				run_one(Batch, ports)
				helpers.assert_eq({ #ports.workers, #ports.shutdowns, worker.operation.cancels }, { workers, workers - 1, 0 })
			end)
		end
	end)

	helpers.it("lets the first store go when another is written", function()
		with_worker(function(Batch, ports)
			local first = run_one(Batch, ports, "/a")
			local second = run_one(Batch, ports, "/b")
			run_one(Batch, ports, "/b")
			helpers.assert_eq({ #ports.workers, #ports.shutdowns }, { 2, 1 })
			helpers.assert_eq(ports.shutdowns[1].pipe, first.options.stdin_owner.handle)
			-- Both are ended by the session's end, the first only once.
			first.operation.settled = true
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq(ports.shutdowns[2].pipe, second.options.stdin_owner.handle)
			second.operation.settled = true
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), true)
			helpers.assert_eq(#ports.shutdowns, 2)
		end)
	end)
end)

helpers.describe("SQLite batch worker: one that died or ended", function()
	helpers.it("replaces a worker that died between two scripts, without ending its input", function()
		with_worker(function(Batch, ports)
			local worker = run_one(Batch, ports)
			worker.operation.running = false
			run_one(Batch, ports)
			helpers.assert_eq({ #ports.workers, #ports.shutdowns }, { 2, 0 })
			local second = ports.workers[2]
			second.operation.running = false
			Batch.close(OPTIONS.timeout_ms)
			helpers.assert_eq({ #ports.shutdowns, second.options.stdin_owner:is_settled() }, { 0, true }, "nor at the end of the session")
			helpers.assert_eq(worker.options.stdin_owner:is_settled(), true)
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), false)
		end)
	end)

	helpers.it("forgets a retired worker once its process ended, while another works on", function()
		with_worker(function(Batch, ports)
			local retired = setmetatable({}, { __mode = "k" })
			local first = run_one(Batch, ports, "/a")
			run_one(Batch, ports, "/b")
			ports.shutdowns[1].callback(nil)
			first.operation.running, first.operation.settled = false, true
			retired[first.operation] = true
			run_one(Batch, ports, "/b")
			first = nil
			table.remove(ports.workers, 1)
			ports.writes, ports.shutdowns = {}, {}
			-- A traced loop may still root the last object it read: interpret and collect twice.
			jit.flush()
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(retired), "a session of many replacements keeps none of them")
		end)
	end)
end)

helpers.describe("SQLite batch worker: the end of the session", function()
	helpers.it("ends an idle worker at the end of its input, or at the deadline of its end", function()
		with_worker(function(Batch, ports)
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), true, "nothing runs before the first script")
			local operation = run_one(Batch, ports).operation
			ports.now = 5000
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq({ #ports.shutdowns, operation.cancels }, { 1, 0 })
			ports.now = 5000 + OPTIONS.timeout_ms - 1
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq(operation.cancels, 0)
			ports.now = 5000 + OPTIONS.timeout_ms
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), false)
			helpers.assert_eq({ #ports.shutdowns, operation.cancels }, { 1, 1 })
			operation.settled = true
			helpers.assert_eq(Batch.close(OPTIONS.timeout_ms), true)
			helpers.assert_eq(Batch.close(1), true)
		end)
	end)

	helpers.it("never ends a worker under a script", function()
		with_worker(function(Batch, ports)
			local request = Batch.start("/db", "SELECT 1;", OPTIONS)
			helpers.assert_eq(Batch.close(1), false)
			ports.now = 10
			helpers.assert_eq(Batch.close(1), false)
			helpers.assert_eq({ #ports.shutdowns, ports.workers[1].operation.cancels }, { 0, 0 })
			ports.writes[1].callback(nil)
			ports.workers[1].options.on_output(ack(ports), "stdout")
			helpers.assert_eq(request:poll(), { ok = true, output = "" })
		end)
	end)
end)

--- The input of a worker whose first script is being written.
--- @param body function Receives the input, the ports and the module.
local function with_input(body)
	with_worker(function(Batch, ports)
		Batch.start("/db", "SELECT 1;", OPTIONS)
		body(ports.workers[1].options.stdin_owner, ports, Batch)
	end)
end

helpers.describe("SQLite batch worker: the ownership of its input", function()
	helpers.it("settles once released and once no write is pending, and tells each listener once", function()
		with_input(function(input, ports)
			local told = {}
			helpers.assert_eq(input:on_settled("not a function"), false)
			helpers.assert_eq(input:on_settled(function() told[#told + 1] = "first"; error("a listener's own failure") end), true)
			helpers.assert_eq(input:on_settled(function() told[#told + 1] = "second" end), true)
			helpers.assert_eq({ input:is_settled(), input:can_close(), input:result() }, { false, false, { ok = true } })
			input:release()
			helpers.assert_eq({ input:is_settled(), input:can_close(), #told }, { false, false, 0 })
			ports.writes[1].callback(nil)
			helpers.assert_eq({ input:is_settled(), input:can_close(), input:result() }, { true, true, { ok = true } })
			helpers.assert_eq(told, { "first", "second" })
			input:release()
			helpers.assert_eq(#told, 2)
			helpers.assert_eq(input:on_settled(function() told[#told + 1] = "late"; error("a listener's own failure") end), true)
			helpers.assert_eq(told[3], "late")
		end)
	end)

	helpers.it("tells its listeners at once when nothing is pending", function()
		for _, ending in ipairs({ "release", "cancel" }) do
			with_input(function(input, ports)
				local told = 0
				input:on_settled(function() told = told + 1 end)
				ports.writes[1].callback(nil)
				helpers.assert_eq(told, 0, ending)
				input[ending](input)
				helpers.assert_eq({ told, input:is_settled() }, { 1, true }, ending)
			end)
		end
	end)

	helpers.it("counts one receipt per write, however often it is given", function()
		with_input(function(input, ports)
			ports.writes[1].callback(nil)
			ports.writes[1].callback("a second receipt")
			helpers.assert_eq(ports.workers[1].operation.cancels, 0)
			helpers.assert_eq(input:result(), { ok = true })
			input:finish()
			helpers.assert_eq(input:is_settled(), false)
			ports.shutdowns[1].callback(nil)
			helpers.assert_eq({ input:is_settled(), input:result() }, { true, { ok = true } })
			input:finish()
			helpers.assert_eq(#ports.shutdowns, 1, "an ended input is not ended again")
		end)
	end)
end)

helpers.describe("SQLite batch worker: an input that fails", function()
	helpers.it("fails on a refused, a failed and a cancelled write", function()
		with_input(function(input, ports)
			ports.writes[1].callback("EPIPE")
			helpers.assert_eq({ input:is_settled(), input:result() }, { true, { ok = false } })
		end)
		with_input(function(input, ports)
			local failure
			ports.writes[1].callback(nil)
			input:write("more", function(err) failure = err end)
			ports.writes[2].callback("EPIPE")
			helpers.assert_eq({ failure, input:is_settled(), input:result() }, { "EPIPE", true, { ok = false } }, "a failed write ends the input")
		end)
		with_input(function(input, ports)
			helpers.assert_eq(input:cancel(), false)
			helpers.assert_eq(input:result(), { ok = false })
			ports.writes[1].callback("ECANCELED")
			helpers.assert_eq(input:cancel(), true)
		end)
		with_worker(function(Batch, ports)
			Batch.start("/db", "SELECT 1;", OPTIONS)
			local input = ports.workers[1].options.stdin_owner
			helpers.assert_eq({ input:is_settled(), input:result(), ports.workers[1].operation.cancels }, { true, { ok = false }, 1 })
		end, function(ports) ports.write_refused = true end)
	end)

	helpers.it("keeps a write whose native call raised, until its own receipt", function()
		with_worker(function(Batch, ports)
			Batch.start("/db", "SELECT 1;", OPTIONS)
			local input = ports.workers[1].options.stdin_owner
			input:cancel()
			helpers.assert_eq(input:is_settled(), false)
			ports.receipt("ECANCELED")
			helpers.assert_eq(input:is_settled(), true)
		end, function(ports)
			ports.luv.write = function(_, _, callback) ports.receipt = callback; error("raised after it took the write") end
		end)
	end)
end)
