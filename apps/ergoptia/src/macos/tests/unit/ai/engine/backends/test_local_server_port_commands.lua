--- tests/unit/ai/engine/backends/test_local_server_port_commands.lua

--- ==============================================================================
--- MODULE: Local Server Port Scan Command Tests (macOS)
--- DESCRIPTION:
--- Drives ai/engine/local_servers/ports.lua with fake commands, timers and log:
--- the exact argument vectors and deadlines of pgrep, lsof and ps, which exit
--- codes are answers, what each refusal reports, and the default seams over the
--- shell runner and file system adapters.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("ai.engine.local_servers.ports_core")
local Timings = require("core.timing.engine.timings")
local Quote = require("core.text.engine.utils").shell_quote

--- The scan entries of the catalogue the menu module itself admits.
local ENTRIES = helpers.with_fresh_modules({ "ai.engine.local_servers.local_servers" }, function()
	local Servers = require("ai.engine.local_servers.local_servers")
	local entries = {}
	for _, id in ipairs(Servers.ORDER) do
		entries[#entries + 1] = { id = id, descriptor = assert(Servers.DISCOVERY[id]),
			base_url = Servers.SERVERS[id].base_url }
	end
	return entries
end)

--- Runs a scenario over a fresh scanner.
--- @param scenario function Receives (Scanner, world). world.scan() starts a
---        sweep and records its deliveries in world.results.
local function with_scanner(scenario)
	helpers.with_fresh_modules({ "ai.engine.local_servers.ports", "core.events.timer_scheduler",
		"core.logger.engine.logger", "core.process.adapters.shell_runner", "core.fs.adapters.file_system" }, function()
		local world = { runs = {}, timers = {}, logs = {}, results = {}, spawned = {}, files = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, template, ...)
				world.logs[#world.logs + 1] = { level = level, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			after = function(seconds, fn)
				local timer = { seconds = seconds, fn = fn, cancelled = false }
				world.timers[#world.timers + 1] = timer
				return timer, not world.refuse_timer
			end,
			cancel = function(timer) timer.cancelled = true; return true end,
		}
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, args, on_done)
			local handle = { started = 0, settled = world.spawn_settled == true }
			function handle.isSettled() return handle.settled end
			function handle.start() handle.started = handle.started + 1; return world.start_answer end
			function handle.terminate() handle.settled = true; return true end
			world.spawned[#world.spawned + 1] = { executable = executable, args = args, on_done = on_done, handle = handle }
			return handle
		end }
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path)
			local entry = world.files[path]
			if entry then return entry[1], entry[2] end
			return nil, "missing"
		end }
		local Scanner = require("ai.engine.local_servers.ports")
		local default_run, default_read, default_home = Scanner._run, Scanner._read_file, Scanner._home
		world.defaults = { run = default_run, read_file = default_read, home = default_home }
		Scanner._home = function() return "/Users/u" end
		Scanner._read_file = function() return nil end
		Scanner._run = function(executable, args, on_done)
			local run = { executable = executable, args = args, on_done = on_done, terminated = 0 }
			world.runs[#world.runs + 1] = run
			if world.refuse_start then return false, nil end
			local settled = false
			return true, { terminate = function() run.terminated = run.terminated + 1; settled = true end,
				isSettled = function() return settled end }
		end
		function world.scan()
			return Scanner.scan(ENTRIES, function(results) world.results[#world.results + 1] = results end)
		end
		scenario(Scanner, world)
	end)
end

local function logged(world, level, needle)
	for _, line in ipairs(world.logs) do
		if line.level == level and line.text:find(needle, 1, true) then return true end
	end
	return false
end

local SCAN_SECONDS = Timings.ms("llm", "local_server_port_scan_timeout_ms") / 1000
local LOOKUP_MS = Timings.ms("llm", "local_server_process_lookup_timeout_ms")
local JAN = "/Applications/Jan.app/Contents/MacOS/Jan"
local LMSTUDIO = "/Applications/LM Studio.app/Contents/MacOS/LM Studio"

helpers.describe("Local server port scan commands", function()
	helpers.it("looks processes up with pgrep, case-insensitively, by the catalogue pattern", function()
		with_scanner(function(_, world)
			helpers.assert_eq(world.scan(), true)
			helpers.assert_eq(world.runs[1].executable, "/usr/bin/pgrep")
			helpers.assert_eq(world.runs[1].args, { "-l", "-f", "-i", Policy.process_pattern(ENTRIES) })
		end)
	end)

	helpers.it("lists only the listening sockets of every running server's pids, within the scan deadline", function()
		with_scanner(function(_, world)
			world.scan()
			world.runs[1].on_done(0, "900 " .. JAN .. "\n901 " .. JAN)
			local run = world.runs[2]
			helpers.assert_eq(run.executable, "/bin/sh")
			helpers.assert_eq(#run.args, 4)
			helpers.assert_eq(run.args[1], "-c")
			helpers.assert_eq(run.args[4], "900,901")
			helpers.assert_eq(world.timers[2].seconds, SCAN_SECONDS)
			-- Run the script with a fake lsof that matches nothing, as lsof exits 1
			local fake = os.tmpname()
			local file = assert(io.open(fake, "wb"))
			file:write("#!/bin/sh\nprintf '%s ' \"$@\"\nexit 1\n")
			file:close()
			assert(os.execute("/bin/chmod +x " .. Quote(fake)))
			local script = run.args[2]:gsub("/usr/sbin/lsof", fake)
			local output = os.tmpname()
			local _, _, status = os.execute("/bin/sh -c " .. Quote(script) .. " " .. Quote(run.args[3]) .. " "
				.. Quote(run.args[4]) .. " > " .. Quote(output))
			local read = assert(io.open(output, "rb"))
			local printed = read:read("*a")
			read:close()
			os.remove(fake)
			os.remove(output)
			helpers.assert_eq(status, 0, "no matching socket is not a failed command")
			helpers.assert_eq(printed, "-nP -a -iTCP -sTCP:LISTEN -p 900,901 -F pn ")
		end)
	end)

	helpers.it("treats any non-zero exit of the pid listing as no reading", function()
		with_scanner(function(_, world)
			world.scan()
			world.runs[1].on_done(0, "900 " .. JAN)
			world.runs[2].on_done(1, "p900\nn127.0.0.1:4242")
			helpers.assert_eq(world.results[1].jan.source, "default")
			helpers.assert_true(logged(world, "warn", "lsof failed (exit 1)"))
		end)
	end)

	helpers.it("lists every listening socket and then only those pids when the lookup fails", function()
		with_scanner(function(_, world)
			world.scan()
			world.runs[1].on_done(2, "900 " .. JAN)
			helpers.assert_true(logged(world, "warn", "pgrep failed (exit 2)"))
			helpers.assert_true(logged(world, "warn", "(pgrep exited with 2)"), "the sweep names why the list is missing")
			local lsof = world.runs[2]
			helpers.assert_eq(lsof.executable, "/usr/sbin/lsof")
			helpers.assert_eq(lsof.args, { "-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn" })
			helpers.assert_eq(world.timers[2].seconds, SCAN_SECONDS)
			lsof.on_done(0, "p77\nn127.0.0.1:8181\np88\nn127.0.0.1:1338")
			local ps = world.runs[3]
			helpers.assert_eq(ps.executable, "/bin/ps")
			helpers.assert_eq(ps.args, { "-ww", "-o", "pid=,args=", "-p", "77,88" })
			helpers.assert_eq(world.timers[3].seconds, SCAN_SECONDS)
			-- ps exits 1 when a listed pid is gone: the rows it printed still count
			ps.on_done(1, "88 " .. JAN)
			helpers.assert_eq(world.results[1].jan.port, 1338)
			helpers.assert_eq(world.results[1].jan.source, "listening")
			helpers.assert_true(world.timers[2].cancelled and world.timers[3].cancelled)
		end)
	end)
end)

helpers.describe("Local server port scan refusals and deadlines", function()
	helpers.it("settles and says so when a command cannot start", function()
		with_scanner(function(_, world)
			world.refuse_start = true
			world.scan()
			helpers.assert_eq(#world.results, 1)
			helpers.assert_true(logged(world, "error", "pgrep could not start."))
			helpers.assert_true(logged(world, "warn", "(pgrep could not start)"))
			helpers.assert_eq(#world.timers, 0, "no deadline is armed for a command that never ran")
		end)
	end)

	helpers.it("says that a command's deadline could not be armed", function()
		with_scanner(function(_, world)
			world.refuse_timer = true
			world.scan()
			helpers.assert_true(logged(world, "error", "pgrep deadline could not be armed."))
			helpers.assert_true(logged(world, "warn", "(pgrep deadline could not be armed)"))
			helpers.assert_eq(world.runs[1].terminated, 1)
		end)
	end)

	helpers.it("names the deadline a command outlived", function()
		with_scanner(function(_, world)
			world.scan()
			helpers.assert_eq(world.timers[1].seconds, LOOKUP_MS / 1000)
			world.timers[1].fn()
			local needle = string.format("pgrep outlived its %d ms deadline", LOOKUP_MS)
			helpers.assert_true(logged(world, "warn", needle .. "; terminating it."))
			helpers.assert_true(logged(world, "warn", "(" .. needle .. ")"))
			helpers.assert_eq(world.runs[1].terminated, 1)
		end)
	end)

	helpers.it("ignores a second completion and a deadline fired after the answer", function()
		with_scanner(function(_, world)
			world.scan()
			world.runs[1].on_done(1, "")
			world.runs[1].on_done(0, "900 " .. JAN)
			world.timers[1].fn()
			helpers.assert_eq(#world.results, 1)
			helpers.assert_eq(world.results[1].jan.running, false)
			helpers.assert_eq(world.runs[1].terminated, 0)
		end)
	end)

	helpers.it("reads a missing output as an empty answer", function()
		with_scanner(function(_, world)
			world.scan()
			world.runs[1].on_done(0, nil)
			helpers.assert_eq(world.results[1].lmstudio.running, false)
			helpers.assert_eq(#world.runs, 1, "an empty process list is a reading, not a failure")
		end)
	end)

	helpers.it("refuses a scan while an earlier command cannot be retired, naming why", function()
		with_scanner(function(Scanner, world)
			Scanner._run = function(executable, _, on_done)
				world.runs[#world.runs + 1] = { executable = executable, on_done = on_done }
				-- A handle with no way to settle it: it stays owned
				return true, { isSettled = function() error("native status unavailable") end }
			end
			world.scan()
			world.timers[1].fn()
			local before = #world.runs
			world.scan()
			helpers.assert_eq(#world.runs, before, "no further native command starts")
			helpers.assert_true(logged(world, "warn", "(previous port scan task is still retiring)"))
		end)
	end)
end)

helpers.describe("Local server port scan inputs", function()
	for _, case in ipairs({ { "no entries", nil, function() end }, { "no callback", {}, nil } }) do
		helpers.it("refuses a scan with " .. case[1], function()
			with_scanner(function(Scanner)
				local ok, err = pcall(Scanner.scan, case[2], case[3])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "entries and on_done are required")
			end)
		end)
	end

	helpers.it("reads the settings file the user's own server wrote", function()
		with_scanner(function(Scanner, world)
			local reads = {}
			Scanner._read_file = function(path) reads[path] = true; return nil end
			world.scan()
			world.runs[1].on_done(0, "900 omlx-server")
			helpers.assert_true(reads["/Users/u/.omlx/settings.json"])
		end)
	end)
end)

helpers.describe("Local server port scan default seams", function()
	helpers.it("starts the shell runner task and hands its exit code and output on", function()
		with_scanner(function(_, world)
			world.start_answer = true
			local answered
			local started, handle = world.defaults.run("/bin/ps", { "-p", "1" }, function(code, out) answered = { code, out } end)
			helpers.assert_eq(started, true)
			local spawned = world.spawned[1]
			helpers.assert_eq(handle, spawned.handle)
			helpers.assert_eq(spawned.executable, "/bin/ps")
			helpers.assert_eq(spawned.args, { "-p", "1" })
			spawned.on_done(3, "out", "err")
			helpers.assert_eq(answered, { 3, "out" })
		end)
	end)

	helpers.it("reports a task that did not start", function()
		with_scanner(function(_, world)
			world.start_answer = false
			local started, handle = world.defaults.run("/bin/ps", {}, function() end)
			helpers.assert_eq(started, false)
			helpers.assert_eq(handle, world.spawned[1].handle)
		end)
	end)

	helpers.it("never starts a task the runner refused at creation", function()
		with_scanner(function(_, world)
			world.spawn_settled, world.start_answer = true, true
			local started, handle = world.defaults.run("/bin/ps", {}, function() end)
			helpers.assert_eq(started, false)
			helpers.assert_nil(handle)
			helpers.assert_eq(world.spawned[1].handle.started, 0)
		end)
	end)

	helpers.it("reads only a file the file system answers ok with text", function()
		with_scanner(function(_, world)
			world.files["/a"] = { "body", "ok" }
			world.files["/b"] = { "body", "error" }
			world.files["/c"] = { false, "ok" }
			helpers.assert_eq(world.defaults.read_file("/a"), "body")
			helpers.assert_nil(world.defaults.read_file("/b"))
			helpers.assert_nil(world.defaults.read_file("/c"))
			helpers.assert_nil(world.defaults.read_file("/d"))
		end)
	end)

	helpers.it("takes the home folder from the environment", function()
		with_scanner(function(_, world)
			helpers.assert_eq(world.defaults.home(), os.getenv("HOME"))
			helpers.assert_true(world.defaults.home() ~= nil)
		end)
	end)
end)
