--- tests/unit/ai/engine/runtime/test_servers_ports.lua

--- ==============================================================================
--- MODULE: Local Server Port Scan Readings And Ownership Tests
--- DESCRIPTION:
--- Drives the readers this module hands to the shared port policy over a fake
--- /proc, process runner, clock and timer, then the exact ownership rules of an
--- owned scan: admission, child acquisition, refusal, cancellation, settlement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local SUBJECT = "ai.engine.local_servers.ports"
local LOOKUP_MS = Timings.ms("llm", "local_server_process_lookup_timeout_ms")
local SCAN_MS = Timings.ms("llm", "local_server_port_scan_timeout_ms")
local CMDLINE_BYTES = Timings.count("limits", "proc_cmdline_bytes")
local SETTINGS_BYTES = 1048576
local SLICE = 128
local JAN_PATTERN = require("ai.engine.local_servers.ports_core").process_pattern({
	{ descriptor = { process_names = { "jan" }, command_lines = {} } } })
local SS_ROW = 'LISTEN 0 128 127.0.0.1:1338 0.0.0.0:* users:(("jan",pid=900,fd=30))\n'

--- Loads the module over doubles and runs one scenario. The shared policy keeps
--- its parsers; only its scan is replaced, to hand the injected readers over.
--- @param scenario function Receives (Ports, world).
--- @param doubles table|nil Extra module name -> double.
local function run(scenario, doubles)
	local world = { logs = {}, now = 1000 }
	local replaced = {
		["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				world.logs[#world.logs + 1] = { level = level, text = select("#", ...) > 0 and message:format(...) or message }
			end
		end }),
		["ai.engine.local_servers.ports_core"] = setmetatable({ scan = function(entries, ports, on_done)
			world.entries, world.ports, world.done = entries, ports, on_done
			if world.on_scan then world.on_scan(ports, on_done) end
		end }, { __index = require("ai.engine.local_servers.ports_core") }),
		["core.logger.engine.monotonic"] = { now_ms = function() return world.now end },
	}
	for name, double in pairs(doubles or {}) do replaced[name] = double end
	local held = { [SUBJECT] = package.loaded[SUBJECT] or false }
	for name, double in pairs(replaced) do
		held[name] = package.loaded[name] or false
		package.loaded[name] = double
	end
	package.loaded[SUBJECT] = nil
	--- Counts the log lines of one level holding a text.
	function world.logged(level, text)
		local count = 0
		for _, entry in ipairs(world.logs) do
			if entry.level == level and entry.text:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
	local ok, err = xpcall(function() scenario(require(SUBJECT), world) end, debug.traceback)
	for name, value in pairs(held) do package.loaded[name] = value or nil end
	if not ok then error(err, 0) end
end

--- Builds n numeric directory names as /proc lists them.
local function pid_names(count)
	local names = {}
	for index = 1, count do names[index] = tostring(index) end
	return names
end

--- Builds one scripted native child.
--- @param fields table|nil Fields merged into the child.
local function child(fields)
	local built = { started = true, closed = false, cancels = 0 }
	function built:cancel() self.cancels = self.cancels + 1; return true end
	function built:is_settled() return self.closed end
	function built:on_settled(fn) self.observer = fn; return true end
	for key, value in pairs(fields or {}) do
		if value == "absent" then built[key] = nil else built[key] = value end
	end
	return built
end

--- Collects the calls of one reader callback.
local function sink()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = { n = select("#", ...), ... } end
end

helpers.describe("Local server readings handed to the shared policy", function()
	helpers.it("the policy receives this machine's identity, home, decoder and entries", function()
		run(function(Ports, world)
			Ports._home = function() return "/home/u" end
			Ports._read_file = function(path) return "read " .. path end
			local entries, on_done = { {} }, function() end
			Ports.scan(entries, on_done)
			helpers.assert_true(world.entries == entries and world.done == on_done)
			helpers.assert_eq(world.ports.os, "linux")
			helpers.assert_eq(world.ports.home, "/home/u")
			helpers.assert_eq(world.ports.decode_json('{"a":[1]}'), { a = { 1 } })
			helpers.assert_eq(world.ports.log, "ai.engine.local_servers.ports_core")
			helpers.assert_true(world.ports.logger == package.loaded["core.logger.engine.shim"])
			helpers.assert_eq(world.ports.read_file("/x"), "read /x")
		end)
	end)

	helpers.it("a scan without its entries or its callbacks is refused", function()
		run(function(Ports, world)
			local noop = function() end
			for _, arguments in ipairs({ { nil, noop }, { {}, nil }, { "x", noop } }) do
				helpers.assert_eq(pcall(Ports.scan, arguments[1], arguments[2]), false)
				helpers.assert_eq(pcall(Ports.scan_owned, arguments[1], arguments[2]), false)
			end
			helpers.assert_eq(pcall(Ports.scan_owned, {}, noop, true), false, "an admission is a function")
			helpers.assert_nil(world.ports, "nothing was scanned")
		end)
	end)

	helpers.it("ss lists the sockets under the scan deadline, and only a clean exit is a reading", function()
		run(function(Ports, world)
			local answer, admitted, runs = nil, true, {}
			Ports._run = function(program, args, options, callback)
				runs[#runs + 1] = { program = program, args = args, options = options }
				if answer ~= "silent" then callback(answer) end
				return admitted
			end
			Ports.scan({}, function() end)
			local function listeners(result, accepted)
				answer, admitted = result, accepted ~= false
				local calls, on_listeners = sink()
				world.ports.list_all_listeners(on_listeners)
				helpers.assert_eq(#calls, 1, "exactly one answer")
				return calls[1][1]
			end
			local rows = listeners({ exit_code = 0, stdout = SS_ROW })
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].port, 1338)
			helpers.assert_eq(rows[1].pid, 900)
			helpers.assert_eq(runs[1], { program = "ss", args = { "-Hltnp" }, options = { timeout_ms = SCAN_MS } })
			helpers.assert_eq(listeners({ exit_code = 0 }), {}, "no output is an empty reading")
			helpers.assert_nil(listeners({ exit_code = 1, stdout = SS_ROW }))
			helpers.assert_eq(world.logged("warn", "ss failed (1)"), 1)
			helpers.assert_nil(listeners({ exit_code = 0, error = "group outlived", stdout = SS_ROW }))
			helpers.assert_eq(world.logged("warn", "ss failed (group outlived)"), 1)
			helpers.assert_nil(listeners(nil))
			helpers.assert_eq(world.logged("warn", "ss failed (no result)"), 1)
			helpers.assert_nil(listeners("silent", false), "a refused admission is no reading")
			helpers.assert_eq(#listeners({ exit_code = 0, stdout = SS_ROW }, false), 1, "the answer already given stands")
			local calls, on_listeners = sink()
			answer, admitted = { exit_code = 0, stdout = SS_ROW }, true
			world.ports.list_listeners({ 900 }, on_listeners)
			helpers.assert_eq(calls[1][1][1].port, 1338, "the running servers' listeners use the same reading")
		end)
	end)

	helpers.it("only matching processes leave the walk, one row each, controls and padding folded", function()
		run(function(Ports, world)
			local commands = { [7] = "/usr/bin/jan\0--port\n1\0\0", [8] = "/usr/bin/other\0", [9] = " \0" }
			local read = {}
			Ports._list_proc = function() return { "self", "7", "8x", "x8", "8", "9", "10" } end
			Ports._read_cmdline = function(pid) read[#read + 1] = pid; return commands[pid] end
			Ports.scan({}, function() end)
			local calls, on_text = sink()
			world.ports.list_processes(JAN_PATTERN, on_text)
			helpers.assert_eq(read, { 7, 8, 9, 10 }, "only numeric names are pids")
			helpers.assert_eq(calls, { { n = 1, "7 /usr/bin/jan --port 1" } })
			calls, on_text = sink()
			world.ports.describe_processes({ 7, 8, 9 }, on_text)
			helpers.assert_eq(calls[1][1], "7 /usr/bin/jan --port 1\n8 /usr/bin/other", "a description keeps every command")
		end)
	end)

	helpers.it("the walk yields after one full slice and resumes at the next pid", function()
		for _, count in ipairs({ SLICE, SLICE + 1, 2 * SLICE + 1 }) do
			run(function(Ports, world)
				local read, deferred = {}, {}
				Ports._list_proc = function() return pid_names(count) end
				Ports._read_cmdline = function(pid) read[#read + 1] = pid end
				Ports._defer = function(fn) deferred[#deferred + 1] = fn; return true end
				Ports.scan({}, function() end)
				local calls, on_text = sink()
				world.ports.list_processes(JAN_PATTERN, on_text)
				helpers.assert_eq(#read, SLICE)
				local resumed = 0
				while deferred[resumed + 1] do resumed = resumed + 1; deferred[resumed]() end
				helpers.assert_eq(resumed, math.ceil(count / SLICE) - 1)
				helpers.assert_eq(#read, count)
				for index = 1, count do helpers.assert_eq(read[index], index) end
				helpers.assert_eq(calls, { { n = 1, "" } })
			end)
		end
	end)

	helpers.it("a walk may use its whole deadline and not one millisecond more", function()
		run(function(Ports, world)
			Ports._list_proc = function() return { "1" } end
			local spent = 0
			Ports._read_cmdline = function() world.now = world.now + spent end
			Ports.scan({}, function() end)
			for _, reader in ipairs({
				{ budget = LOOKUP_MS, start = function(fn) world.ports.list_processes(JAN_PATTERN, fn) end },
				{ budget = SCAN_MS, start = function(fn) world.ports.describe_processes({ 1 }, fn) end },
			}) do
				local calls, on_text = sink()
				spent = reader.budget
				reader.start(on_text)
				spent = reader.budget + 1
				reader.start(on_text)
				helpers.assert_eq(#calls, 2)
				helpers.assert_eq(calls[1][1], "")
				helpers.assert_nil(calls[2][1])
				helpers.assert_eq(calls[2][2], "/proc walk did not finish within " .. reader.budget .. " ms")
			end
		end)
	end)

	helpers.it("a walk the loop refuses to resume, or an unreadable listing, is no reading", function()
		run(function(Ports, world)
			Ports._list_proc = function() return pid_names(SLICE + 1) end
			Ports._read_cmdline = function() return "/usr/bin/jan\0" end
			Ports._defer = function() return false end
			Ports.scan({}, function() end)
			local calls, on_text = sink()
			world.ports.list_processes(JAN_PATTERN, on_text)
			helpers.assert_eq(calls, { { n = 2, nil, "/proc walk was not scheduled" } })
			Ports._list_proc = function() return nil, "hidden" end
			calls, on_text = sink()
			world.ports.list_processes(JAN_PATTERN, on_text)
			helpers.assert_eq(calls, { { n = 2, nil, "hidden" } })
		end)
	end)
end)

helpers.describe("Local server native readers", function()
	helpers.it("each default port reaches its own adapter with its arguments", function()
		local calls, timer = {}, { fired = false }
		local function adapter(name, answer)
			return function(...) calls[#calls + 1] = { name, ... }; return answer end
		end
		run(function(Ports, world)
			local callback = function() end
			helpers.assert_eq(Ports._run("ss", { "-x" }, { timeout_ms = 3 }, callback), "ran")
			helpers.assert_eq(calls[1], { "run", "ss", { "-x" }, { timeout_ms = 3 }, callback })
			helpers.assert_eq(Ports._owned_process("ss", {}, { owner = "o" }, callback), "process")
			helpers.assert_eq(calls[2], { "process", "ss", {}, { owner = "o" }, callback })
			helpers.assert_eq(Ports._owned_timer(12, callback), "timer")
			helpers.assert_eq(calls[3], { "timer", 12, callback })
			helpers.assert_eq(Ports._defer(callback), true)
			helpers.assert_eq(calls[4], { "after", 0, callback })
			timer.fired = true
			helpers.assert_eq(Ports._defer(callback), false, "a timer already spent was refused")
			helpers.assert_eq(Ports._home(), "/home/account")
			world.now = 77
			helpers.assert_eq(Ports._now_ms(), 77)
			helpers.assert_eq(Ports._proc_root, "/proc")
		end, {
			["core.process.adapters.runner"] = { run = adapter("run", "ran") },
			["core.process.adapters.owned_process"] = { start = adapter("process", "process") },
			["core.network.engine.managed_http_deadline"] = { start = adapter("timer", "timer") },
			["core.events.timer_scheduler"] = { after = adapter("after", timer) },
			["settings.engine.paths"] = { account_home = function() return "/home/account" end },
		})
	end)

	helpers.it("the listing names every entry of the folder and refuses an absent one", function()
		local uv = require("luv")
		local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-servers-XXXXXX"))
		run(function(Ports)
			Ports._proc_root = root
			helpers.assert_eq(Ports._list_proc(), {})
			for _, name in ipairs({ "12", "self" }) do assert(uv.fs_mkdir(root .. "/" .. name, 448)) end
			local names = Ports._list_proc()
			table.sort(names)
			helpers.assert_eq(names, { "12", "self" })
			for _, name in ipairs(names) do assert(uv.fs_rmdir(root .. "/" .. name)) end
			assert(uv.fs_rmdir(root))
			local listing, cause = Ports._list_proc()
			helpers.assert_nil(listing)
			helpers.assert_eq(cause:sub(1, 27), "/proc is unreadable: ENOENT")
			local real = package.loaded.luv
			package.loaded.luv = {}
			listing, cause = Ports._list_proc()
			package.loaded.luv = real
			helpers.assert_nil(listing)
			helpers.assert_eq(cause, "luv is unavailable to read /proc")
		end)
	end)

	helpers.it("a file is read up to its exact bound and refused one byte past it", function()
		local uv = require("luv")
		local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-servers-XXXXXX"))
		assert(uv.fs_mkdir(root .. "/42", 448))
		local ok, err = xpcall(function()
			run(function(Ports)
				Ports._proc_root = root
				local function check(path, limit, read)
					for extra = 0, 1 do
						local file = assert(io.open(path, "wb"))
						file:write(string.rep("a", limit + extra))
						file:close()
						local content = read()
						if extra == 0 then helpers.assert_eq(content and #content, limit) else helpers.assert_nil(content) end
					end
				end
				check(root .. "/42/cmdline", CMDLINE_BYTES, function() return Ports._read_cmdline(42) end)
				check(root .. "/settings.json", SETTINGS_BYTES, function() return Ports._read_file(root .. "/settings.json") end)
				helpers.assert_nil(Ports._read_cmdline(43), "a vanished pid has no command line")
				helpers.assert_nil(Ports._read_file(root .. "/absent.json"))
			end)
		end, debug.traceback)
		os.remove(root .. "/42/cmdline"); os.remove(root .. "/settings.json"); os.remove(root .. "/42"); os.remove(root)
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("Owned local server scan publication", function()
	helpers.it("results are published once, and the scan is settled only after its callback returned", function()
		run(function(Ports, world)
			local during, results, scope = nil, {}, nil
			scope = Ports.scan_owned({}, function(value)
				results[#results + 1] = value
				during = scope:is_settled()
			end)
			helpers.assert_eq(scope:is_settled(), false, "an unanswered scan is running")
			local child_done = nil
			Ports._owned_process = function(_, _, _, callback) child_done = callback; return child({ closed = true }) end
			world.ports.list_all_listeners(function() world.done("first"); world.done("second") end)
			child_done({ exit_code = 0 })
			helpers.assert_eq(results, { "first" })
			helpers.assert_eq(during, false)
			helpers.assert_eq(scope:is_settled(), true)
			helpers.assert_nil(scope.failed)
			helpers.assert_eq(scope:is_cancelled(), false)
		end)
	end)

	helpers.it("a scan the policy or its consumer broke is failed and never settled", function()
		run(function(Ports, world)
			world.on_scan = function() error("policy") end
			local scope = Ports.scan_owned({}, function() end)
			helpers.assert_eq(scope.failed, true)
			helpers.assert_eq(scope:is_cancelled(), true)
			helpers.assert_eq(scope:is_settled(), false)
		end)
		run(function(Ports, world)
			local deliver
			Ports._owned_process = function(_, _, _, callback) deliver = callback; return child({ closed = true }) end
			local scope = Ports.scan_owned({}, function() error("consumer") end)
			world.ports.list_all_listeners(function() world.done({}) end)
			deliver({ exit_code = 0 })
			helpers.assert_eq(scope.failed, true)
			helpers.assert_eq(scope:is_cancelled(), true)
			helpers.assert_eq(scope:is_settled(), false)
			helpers.assert_eq(world.logged("error", "callback raised"), 1)
		end)
	end)

	helpers.it("a withdrawn, raising or non-boolean admission cancels instead of publishing", function()
		for _, admission in ipairs({ function() return false end, function() error("gone") end, function() return 1 end }) do
			run(function(Ports, world)
				local calls, on_done = sink()
				local scope = Ports.scan_owned({}, on_done, admission)
				world.done({})
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end
		run(function(Ports, world)
			local calls, on_done = sink()
			local scope
			scope = Ports.scan_owned({}, on_done, function() helpers.assert_eq(scope:cancel(), false); return true end)
			world.done({})
			helpers.assert_eq(#calls, 0, "a cancellation inside the admission wins over its answer")
			helpers.assert_eq(scope:is_settled(), true)
		end)
	end)

	helpers.it("a file is neither opened nor used once the admission is withdrawn", function()
		run(function(Ports, world)
			local allowed, opened = true, 0
			Ports._read_file = function() opened = opened + 1; return "{}" end
			local scope = Ports.scan_owned({}, function() end, function() return allowed end)
			helpers.assert_eq(world.ports.read_file("/a"), "{}")
			Ports._read_file = function() opened = opened + 1; allowed = false; return "{}" end
			helpers.assert_nil(world.ports.read_file("/a"), "withdrawn during the read")
			helpers.assert_eq(scope:is_cancelled(), true)
			helpers.assert_nil(world.ports.read_file("/a"))
			helpers.assert_eq(opened, 2)
		end)
		run(function(Ports, world)
			local opened = 0
			Ports._read_file = function() opened = opened + 1; return "{}" end
			local scope = Ports.scan_owned({}, function() end, function() return false end)
			helpers.assert_nil(world.ports.read_file("/a"))
			helpers.assert_eq(opened, 0)
			helpers.assert_eq(scope:is_cancelled(), true)
		end)
	end)

	helpers.it("a walk stops reading at the pid where the admission is withdrawn", function()
		run(function(Ports, world)
			local allowed, read = true, {}
			Ports._list_proc = function() return pid_names(5) end
			Ports._read_cmdline = function(pid)
				read[#read + 1] = pid
				if pid == 2 then allowed = false end
				return "/usr/bin/jan\0"
			end
			local scope = Ports.scan_owned({}, function() end, function() return allowed end)
			local calls, on_text = sink()
			world.ports.list_processes(JAN_PATTERN, on_text)
			helpers.assert_eq(read, { 1, 2 })
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(scope:is_cancelled(), true)
			world.ports.describe_processes({}, on_text)
			helpers.assert_eq(#calls, 0, "a withdrawn scan does not even describe nothing")
		end)
	end)
end)

helpers.describe("Owned local server scan children", function()
	--- Starts an owned scan and asks for its listeners or a second slice.
	--- @param kind string "process" or "timer".
	--- @param Ports table
	--- @param world table
	--- @param build function Builds the native child, receives the constructor's arguments.
	--- @param admission function|nil
	local function begin(kind, Ports, world, build, admission)
		local calls, reader = sink()
		local starts = {}
		local function construct(...)
			starts[#starts + 1] = { ... }
			return build(...)
		end
		Ports._list_proc = function() return pid_names(SLICE + 1) end
		Ports._read_cmdline = function() return nil end
		if kind == "process" then Ports._owned_process = construct else Ports._owned_timer = construct end
		local published, on_done = sink()
		local scope = Ports.scan_owned({}, on_done, admission)
		world.scope = scope
		if kind == "process" then world.ports.list_all_listeners(reader)
		else world.ports.list_processes(JAN_PATTERN, reader) end
		return scope, starts, calls, published
	end

	helpers.it("each process has its own owner name, the scan deadline and a live authorization", function()
		run(function(Ports, world)
			local allowed = true
			local scope, starts = begin("process", Ports, world, function() return child() end, function() return allowed end)
			world.ports.list_listeners({ 1 }, function() end)
			local first, second = starts[1], starts[2]
			helpers.assert_eq(first[1], "ss")
			helpers.assert_eq(first[2], { "-Hltnp" })
			helpers.assert_eq(first[3].timeout_ms, SCAN_MS)
			helpers.assert_true(first[3].owner:match("^local%-server%-port:.") ~= nil)
			helpers.assert_true(first[3].owner ~= second[3].owner)
			helpers.assert_eq(first[3].authorized(), true)
			allowed = false
			helpers.assert_eq(first[3].authorized(), false)
			allowed = true
			scope:cancel()
			helpers.assert_eq(first[3].authorized(), false)
		end)
	end)

	helpers.it("a slice timer is due now and its callback resumes the walk", function()
		run(function(Ports, world)
			world.now = 4321
			local scope, starts, calls = begin("timer", Ports, world, function() return child({ closed = true }) end)
			helpers.assert_eq(starts[1][1], 4321)
			helpers.assert_eq(#calls, 0)
			starts[1][2]()
			helpers.assert_eq(calls, { { n = 1, "" } })
			helpers.assert_eq(#starts, 1)
			helpers.assert_eq(scope:is_settled(), false, "the policy has not concluded")
		end)
	end)

	for _, kind in ipairs({ "process", "timer" }) do
		helpers.it("an uncertain " .. kind .. " child fails the scan and is never acknowledged", function()
			for index, build in ipairs({
				function() error("constructor") end, function() return nil end,
				function() return child({ cancel = "absent" }) end, function() return child({ is_settled = "absent" }) end,
			}) do
				run(function(Ports, world)
					local scope, _, calls = begin(kind, Ports, world, build)
					helpers.assert_eq(scope.failed, true, "case " .. index)
					helpers.assert_eq(scope:is_cancelled(), true)
					helpers.assert_eq(scope:is_settled(), false)
					helpers.assert_eq(scope:cancel(), false)
					helpers.assert_eq(#calls, 0, "no reading is invented")
					helpers.assert_eq(world.logged("error", "could not be acquired"), 1)
				end)
			end
		end)

		helpers.it("a " .. kind .. " child returned to a scan cancelled meanwhile is cancelled", function()
			run(function(Ports, world)
				local built, during = child(), nil
				local scope, _, calls = begin(kind, Ports, world, function() during = world.scope:cancel(); return built end)
				helpers.assert_eq(during, false, "the constructor has not returned its child")
				helpers.assert_eq(built.cancels > 0, true)
				helpers.assert_eq(scope:is_settled(), false)
				helpers.assert_eq(#calls, 0)
				built.closed = true
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("dispatching a " .. kind .. " tells its caller whether an answer will come", function()
			run(function(Ports, world)
				local built
				local scope = begin(kind, Ports, world, function() return built or child() end)
				local function dispatch(next_child)
					built = next_child
					if kind == "timer" then return scope:defer(function() end, function() end) end
					return scope:run("ss", {}, { timeout_ms = 1 }, function() end)
				end
				helpers.assert_eq(dispatch(child()), true)
				helpers.assert_eq(dispatch(child({ started = false })), true, "its close will answer")
				helpers.assert_eq(dispatch(child({ started = false, closed = true })), false)
				helpers.assert_eq(dispatch(child({ started = false, on_settled = function() scope:cancel(); return true end })), false)
				helpers.assert_eq(dispatch(child()), false, "a cancelled scan dispatches nothing")
			end)
			run(function(Ports, world)
				local built = child()
				local scope = begin(kind, Ports, world, function() return built end)
				built = nil
				local answer
				if kind == "timer" then answer = scope:defer(function() end, function() end)
				else answer = scope:run("ss", {}, { timeout_ms = 1 }, function() end) end
				helpers.assert_eq(answer, false, "an uncertain child answers nothing")
			end)
			for _, observe in ipairs({ "absent", function() return false end }) do
				run(function(Ports, world)
					local built = child()
					local scope = begin(kind, Ports, world, function() return built end)
					built = child({ started = false, on_settled = observe })
					local answer
					if kind == "timer" then answer = scope:defer(function() end, function() end)
					else answer = scope:run("ss", {}, { timeout_ms = 1 }, function() end) end
					helpers.assert_eq(answer, false)
				end)
			end
		end)

		helpers.it("a refused and closed " .. kind .. " child is no reading, without cancelling the scan", function()
			run(function(Ports, world)
				local scope, _, calls = begin(kind, Ports, world, function() return child({ started = false, closed = true }) end)
				helpers.assert_eq(#calls, 1)
				helpers.assert_nil(calls[1][1])
				helpers.assert_eq(scope:is_cancelled(), false)
				helpers.assert_nil(scope.failed)
			end)
		end)

		helpers.it("a refused " .. kind .. " child still closing answers when its close is observed", function()
			run(function(Ports, world)
				local built = child({ started = false })
				local scope, _, calls = begin(kind, Ports, world, function() return built end)
				helpers.assert_eq(#calls, 0)
				helpers.assert_nil(scope.failed)
				built.closed = true
				built.observer()
				helpers.assert_eq(#calls, 1)
				helpers.assert_nil(calls[1][1])
				helpers.assert_eq(built.cancels, 0)
			end)
		end)

		helpers.it("a closing " .. kind .. " child that cannot be observed fails the scan", function()
			for index, observe in ipairs({ "absent", function() error("observer") end, function() return false end }) do
				run(function(Ports, world)
					local built = child({ started = false, on_settled = observe })
					local scope, _, calls = begin(kind, Ports, world, function() return built end)
					helpers.assert_eq(scope.failed, true, "case " .. index)
					helpers.assert_eq(scope:is_cancelled(), true)
					helpers.assert_eq(built.cancels, 1)
					helpers.assert_eq(#calls, 0)
					helpers.assert_eq(world.logged("error", index == 1 and "cannot observe" or "observer was refused"), 1)
					helpers.assert_eq(scope:is_settled(), false)
					built.closed = true
					helpers.assert_eq(scope:is_settled(), true, "its close is still a certain acknowledgement")
					helpers.assert_eq(scope:cancel(), true, "a later cancellation reports it")
					helpers.assert_eq(built.cancels, 2)
				end)
			end
		end)

		helpers.it("a withdrawn admission starts no " .. kind .. " and answers nothing", function()
			run(function(Ports, world)
				local asked, scope, starts, calls = 0, nil, nil, nil
				scope, starts, calls = begin(kind, Ports, world, function() return child() end, function()
					asked = asked + 1
					-- The walk itself is admitted once per slice and once per pid.
					return kind == "timer" and asked <= SLICE + 1
				end)
				helpers.assert_eq(#starts, 0)
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("an admission withdrawn by the " .. kind .. " constructor cancels the new child", function()
			run(function(Ports, world)
				local allowed, built = true, child()
				local scope, _, calls = begin(kind, Ports, world, function() allowed = false; return built end,
					function() return allowed end)
				helpers.assert_eq(built.cancels, 1)
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(#calls, 0)
				built.closed = true
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("a late " .. kind .. " callback of a cancelled scan is dropped", function()
			run(function(Ports, world)
				local scope, starts, calls = begin(kind, Ports, world, function() return child({ closed = true }) end)
				helpers.assert_eq(scope:cancel(), true)
				starts[1][kind == "process" and 4 or 2]({ exit_code = 0 })
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(scope:is_settled(), true)
			end)
		end)

		helpers.it("a " .. kind .. " callback after the consent is withdrawn cancels the scan", function()
			run(function(Ports, world)
				local allowed, built = true, child()
				local scope, starts, calls = begin(kind, Ports, world, function() return built end, function() return allowed end)
				allowed = false
				starts[1][kind == "process" and 4 or 2]({ exit_code = 0 })
				helpers.assert_eq(scope:is_cancelled(), true)
				helpers.assert_eq(built.cancels, 1)
				helpers.assert_eq(#calls, 0)
			end)
		end)
	end

	helpers.it("the owner names of one scan never repeat, whatever the collector freed", function()
		run(function(Ports, world)
			local seen, count = {}, 0
			local shared = child()
			Ports._owned_process = function(_, _, options)
				helpers.assert_nil(seen[options.owner], "child " .. (count + 1))
				seen[options.owner], count = true, count + 1
				return shared
			end
			local scope = Ports.scan_owned({}, function() end)
			for _ = 1, 200 do
				world.ports.list_all_listeners(function() end)
				collectgarbage()
			end
			helpers.assert_eq(count, 200)
			helpers.assert_nil(scope.failed)
		end)
	end)

	helpers.it("a started process that carries an error waits for its close as a refused one", function()
		run(function(Ports, world)
			local built = child({ error = "exec refused" })
			local _, _, calls = begin("process", Ports, world, function() return built end)
			helpers.assert_eq(#calls, 0)
			helpers.assert_type(built.observer, "function")
			built.closed = true
			built.observer()
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(world.logged("warn", "ss failed (native process dispatch refused)"), 1)
		end)
	end)

	helpers.it("a child that cannot report its close keeps the scan unsettled", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Ports, world)
				local scope = begin("process", Ports, world, function() return child({ is_settled = observe }) end)
				helpers.assert_eq(scope:cancel(), false)
				helpers.assert_eq(scope:is_settled(), false)
			end)
		end
	end)

	helpers.it("a cancellation re-entered from a child cancels each child once", function()
		run(function(Ports, world)
			local nested, scope = {}, nil
			local first, second = child({ closed = true }), child({ closed = true })
			first.cancel = function(self) self.cancels = self.cancels + 1; nested[#nested + 1] = scope:cancel(); return true end
			local built = { first, second }
			scope = begin("process", Ports, world, function() return table.remove(built, 1) end)
			world.ports.list_listeners({ 1 }, function() end)
			helpers.assert_eq(scope:cancel(), true)
			helpers.assert_eq(nested, { false })
			helpers.assert_eq(first.cancels, 1)
			helpers.assert_eq(second.cancels, 1)
		end)
	end)
end)
