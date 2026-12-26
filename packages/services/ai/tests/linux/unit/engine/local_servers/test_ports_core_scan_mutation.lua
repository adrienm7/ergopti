--- tests/unit/ai/engine/local_servers/test_ports_core_scan_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Listening Ports And Scan Boundaries
--- DESCRIPTION:
--- Pins how ai/engine/local_servers/ports_core.lua chooses among listening
--- ports, copies and describes a result, and drives a whole scan: the readers
--- called, their arguments, the results published and the log lines written.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("ai.engine.local_servers.ports_core")

local BASE = "http://127.0.0.1:8000/v1"
local UNLISTED = "process list unreadable"

--- Builds a listening socket row.
--- @param pid number
--- @param port number
--- @param host string|nil
--- @param command string|nil
--- @return table listener
local function listener(pid, port, host, command)
	return { pid = pid, port = port, host = host or "127.0.0.1", command = command }
end

--- Builds a result of pids 7 and 8 that waits for its listening ports.
--- @param detail string|nil The settings problem met before.
--- @return table result
local function waiting(detail)
	return { id = "srv", running = true, pids = { 7, 8 }, base_url = BASE, port = 8000, needs_listeners = true, detail = detail }
end

--- Builds the expected record of a server found on a listening port.
--- @param port number
--- @param listed string The ports of the detail.
--- @param host string|nil
--- @return table result
local function listening_on(port, listed, host)
	return { id = "srv", running = true, pids = { 7, 8 }, port = port, source = "listening", detail = "listening on " .. listed,
		base_url = "http://" .. (host or "127.0.0.1") .. ":" .. port .. "/v1" }
end





-- =====================================
-- =====================================
-- ======= 1/ Listening Ports ==========
-- =====================================
-- =====================================

helpers.describe("Listening port choice (ports-core-mutation)", function()
	helpers.it("leaves a result that needs no listening port untouched", function()
		local result = { id = "srv", running = true, pids = { 7 }, base_url = BASE, port = 8000, source = "cli", detail = "--port" }
		helpers.assert_true(Ports.apply_listeners(result, { listener(7, 9000) }) == result, "the same record is returned")
		helpers.assert_eq(result, { id = "srv", running = true, pids = { 7 }, base_url = BASE, port = 8000, source = "cli",
			detail = "--port" })
	end)

	helpers.it("falls back to the catalogue port and says what was missing", function()
		local cases = {
			{ nil, nil, "listening ports unread" }, { nil, "s.json: no port", "listening ports unread; s.json: no port" },
			{ {}, nil, "no listening port" }, { { listener(9, 9000) }, "s.json: no port", "no listening port; s.json: no port" },
		}
		for index = 1, 4 do
			local result = waiting(cases[index][2])
			helpers.assert_true(Ports.apply_listeners(result, cases[index][1]) == result, "the same record is returned")
			helpers.assert_eq(result, { id = "srv", running = true, pids = { 7, 8 }, base_url = BASE, port = 8000,
				source = "default", detail = cases[index][3] }, "case " .. index)
		end
	end)

	helpers.it("takes the lowest port of its own processes, in numeric order", function()
		local result = waiting("s.json: no port")
		helpers.assert_true(Ports.apply_listeners(result, { listener(8, 10000), listener(9, 80), listener(7, 9000),
			listener(8, 9000) }) == result, "the same record is returned")
		helpers.assert_eq(result, listening_on(9000, "9000,10000"))
	end)

	helpers.it("prefers the catalogue port over a lower or higher one", function()
		helpers.assert_eq(Ports.apply_listeners(waiting(), { listener(7, 9000), listener(7, 8000), listener(7, 70) }),
			listening_on(8000, "70,8000,9000"))
	end)

	helpers.it("uses the IPv6 loopback only when the chosen port is bound to nothing else", function()
		local cases = {
			{ { listener(7, 9000, "[::1]") }, "9000", "[::1]" }, { { listener(7, 9000, "::1") }, "9000", "[::1]" },
			{ { listener(7, 9000, "[::1]"), listener(8, 9000, "::1") }, "9000", "[::1]" },
			{ { listener(7, 9000, "[::1]"), listener(8, 9000) }, "9000", nil },
			{ { listener(7, 9000), listener(8, 9000, "[::1]") }, "9000", nil },
			{ { listener(7, 9000, "[::]") }, "9000", nil }, { { listener(7, 9000, "*") }, "9000", nil },
			{ { listener(7, 9000, "[::1]"), listener(7, 9001) }, "9000,9001", "[::1]" },
			{ { listener(7, 9000), listener(7, 9001, "[::1]") }, "9000,9001", nil },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Ports.apply_listeners(waiting(), case[1]), listening_on(9000, case[2], case[3]), "case " .. index)
		end
	end)
end)

helpers.describe("Listening ports without a process list (ports-core-mutation)", function()
	local descriptor = { process_names = { "srv" }, command_lines = {} }

	--- Applies listeners to a fresh unlisted result.
	--- @param listeners table|nil
	--- @param processes table|nil
	--- @return table result
	local function apply(listeners, processes)
		local result = { id = "srv", running = true, pids = {}, base_url = BASE, port = 8000, needs_all_listeners = true,
			detail = UNLISTED }
		helpers.assert_true(Ports.apply_unlisted_listeners(result, descriptor, listeners, processes) == result,
			"the same record is returned")
		return result
	end

	helpers.it("leaves a result its settings file completed untouched", function()
		local result = { id = "srv", running = true, pids = {}, base_url = BASE, port = 8181, source = "config", detail = "s.json" }
		helpers.assert_true(Ports.apply_unlisted_listeners(result, descriptor, { listener(7, 9000, nil, "srv") }, nil) == result)
		helpers.assert_eq(result, { id = "srv", running = true, pids = {}, base_url = BASE, port = 8181, source = "config",
			detail = "s.json" })
	end)

	helpers.it("owns the sockets named by their command line or their command name, once per pid", function()
		local result = apply(
			{ listener(5, 90, nil, "other"), listener(7, 9001, nil, "python3"), listener(7, 9000, nil, "python3"),
				listener(8, 9002, nil, "srv"), listener(6, 80) },
			{ { pid = 5, command = "/bin/other" }, { pid = 7, command = "/bin/srv --x" }, { pid = 8, command = "renamed" } })
		local expected = listening_on(9000, "9000,9001,9002; " .. UNLISTED)
		helpers.assert_eq(result, expected)
	end)

	helpers.it("falls back to the catalogue port when no socket is the server's or none was read", function()
		helpers.assert_eq(apply({ listener(5, 90, nil, "other") }, { { pid = 5, command = "/bin/other" } }),
			{ id = "srv", running = true, pids = {}, base_url = BASE, port = 8000, source = "default",
				detail = "no listening port; " .. UNLISTED })
		helpers.assert_eq(apply(nil, nil), { id = "srv", running = true, pids = {}, base_url = BASE, port = 8000,
			source = "default", detail = "listening ports unread; " .. UNLISTED })
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Copy And Log =============
-- =====================================
-- =====================================

helpers.describe("Result copy and description (ports-core-mutation)", function()
	helpers.it("copies the public fields and the key only on request", function()
		local result = { id = "srv", running = true, pids = { 7, 8 }, base_url = BASE, port = 8000, source = "cli",
			detail = "--port", api_key = "sk-1", needs_listeners = true }
		local public = { running = true, pids = { 7, 8 }, base_url = BASE, port = 8000, source = "cli", detail = "--port" }
		local copy = Ports.copy_result(result, false)
		helpers.assert_eq(copy, public)
		copy.pids[1] = 99
		helpers.assert_eq(result.pids, { 7, 8 }, "the scan's own pids are not shared")
		public.api_key = "sk-1"
		helpers.assert_eq(Ports.copy_result(result, true), public)
	end)

	helpers.it("copies an absent result as nil and absent pids as none", function()
		helpers.assert_eq(Ports.copy_result(nil, true), nil)
		helpers.assert_eq(Ports.copy_result({ running = false, port = 8000 }, true), { running = false, port = 8000, pids = {} })
	end)

	helpers.it("describes a result by its pids, port, source and detail", function()
		helpers.assert_eq(Ports.describe({ running = false, detail = "no running process" }),
			"not running (no running process): not probed")
		helpers.assert_eq(Ports.describe({ running = false }), "not running (nil): not probed")
		helpers.assert_eq(Ports.describe({ running = true, pids = { 7, 8 }, port = 81, source = "cli", detail = "--port" }),
			"pid 7,8, port 81 from cli (--port)")
		helpers.assert_eq(Ports.describe({ running = true, pids = { 7 }, port = 81, source = "cli" }), "pid 7, port 81 from cli")
		helpers.assert_eq(Ports.describe({ running = true, pids = {}, port = 81, source = "default", detail = "x" }),
			"pid unknown, port 81 from default (x)")
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Scan =====================
-- =====================================
-- =====================================

--- Builds a catalogue entry whose process name is its id.
--- @param id string
--- @param port number The catalogue port.
--- @param extra table|nil More descriptor fields.
--- @return table entry
local function entry(id, port, extra)
	local raw = { process_names = { id } }
	for key, value in pairs(extra or {}) do raw[key] = value end
	return { id = id, descriptor = assert(Ports.descriptor(id, raw)), base_url = "http://127.0.0.1:" .. port .. "/v1" }
end

--- Builds fake readers that record their calls and keep their callbacks.
--- @return table world { ports, calls, logs, finished }.
local function new_world()
	local world = { calls = {}, logs = {}, finished = {} }
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "warn", "done" }) do
		logger[level] = function(tag, format, ...)
			helpers.assert_eq(tag, "tag")
			world.logs[#world.logs + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	--- Records one reader call.
	--- @param name string
	--- @param argument any
	--- @param callback function
	local function record(name, argument, callback)
		world.calls[#world.calls + 1] = { name = name, argument = argument }
		world.answer = callback
	end
	world.ports = {
		os = "linux", home = "/home/u", logger = logger, log = "tag",
		read_file = function(path) return path == "/home/u/.b/s.json" and "8181" or nil end,
		decode_json = function(raw) return { port = tonumber(raw) } end,
		list_processes = function(pattern, callback) record("list_processes", pattern, callback) end,
		list_listeners = function(pids, callback) record("list_listeners", pids, callback) end,
		list_all_listeners = function(callback) record("list_all_listeners", nil, callback) end,
		describe_processes = function(pids, callback) record("describe_processes", pids, callback) end,
	}
	world.on_done = function(results) world.finished[#world.finished + 1] = results end
	return world
end

local configured = { config_files = { { os = { "linux" }, dir = "~/.b", file = "s.json", port_key = "port" } } }
local lookup = "(^|/)a(\\.exe)?( |$)|(^|/)b(\\.exe)?( |$)"
local WARNING = "warn: The process list is unreadable (%s): local servers are probed at the port of their "
	.. "settings file, else of a listening process of their name, else of the catalogue."

helpers.describe("Local server scan (ports-core-mutation)", function()
	for _, name in ipairs({ "list_processes", "list_listeners", "list_all_listeners", "describe_processes" }) do
		helpers.it("refuses to start without " .. name, function()
			local world = new_world()
			world.ports[name] = nil
			local err = helpers.assert_throws(function() Ports.scan({ entry("a", 8000) }, world.ports, world.on_done) end)
			helpers.assert_contains(tostring(err), "local_server_ports.scan: ports." .. name .. " is required")
			helpers.assert_eq({ #world.calls, #world.logs, #world.finished }, { 0, 0, 0 })
		end)
	end

	helpers.it("settles without a socket reading when every running server has a port", function()
		local world = new_world()
		Ports.scan({ entry("a", 8000), entry("b", 8001, configured) }, world.ports, world.on_done)
		helpers.assert_eq(world.calls, { { name = "list_processes", argument = lookup } })
		helpers.assert_eq(world.finished, {})
		world.answer("11 /bin/b")
		helpers.assert_eq(#world.calls, 1, "no socket is read")
		helpers.assert_eq(world.finished, { {
			a = { id = "a", running = false, pids = {}, base_url = "http://127.0.0.1:8000/v1", port = 8000,
				detail = "no running process" },
			b = { id = "b", running = true, pids = { 11 }, base_url = "http://127.0.0.1:8181/v1", port = 8181,
				source = "config", detail = "/home/u/.b/s.json" },
		} })
		helpers.assert_eq(world.logs, {
			"trace: Scanning 2 local server process(es)…",
			"debug: Local server 'a': not running (no running process): not probed.",
			"debug: Local server 'b': pid 11, port 8181 from config (/home/u/.b/s.json).",
			"info: Local server ports: a=off, b=8181/config.",
			"done: Local server process scan settled.",
		})
	end)

	helpers.it("an empty process list is an answer: nothing runs", function()
		local world = new_world()
		Ports.scan({ entry("a", 8000) }, world.ports, world.on_done)
		world.answer("")
		helpers.assert_eq(#world.calls, 1)
		helpers.assert_eq(world.finished[1].a.running, false)
		helpers.assert_eq(world.logs[#world.logs], "done: Local server process scan settled.")
	end)

	helpers.it("reads the sockets of the running servers without a port, each pid once", function()
		local world = new_world()
		local shared = { command_lines = { "common" } }
		Ports.scan({ entry("a", 8000, shared), entry("b", 8001, configured), entry("c", 8002, shared) }, world.ports, world.on_done)
		world.answer("10 /bin/a\n11 /bin/b\n12 common\n13 /bin/c")
		helpers.assert_eq(#world.calls, 2)
		helpers.assert_eq(world.calls[2], { name = "list_listeners", argument = { 10, 12, 13 } })
		helpers.assert_eq(world.finished, {}, "the scan waits for the sockets")
		world.answer({ listener(10, 9000), listener(13, 9500) })
		helpers.assert_eq(#world.finished, 1)
		local results = world.finished[1]
		helpers.assert_eq({ results.a.pids, results.a.port, results.a.source, results.a.needs_listeners },
			{ { 10, 12 }, 9000, "listening" })
		helpers.assert_eq({ results.b.port, results.b.source }, { 8181, "config" })
		helpers.assert_eq({ results.c.pids, results.c.port, results.c.detail }, { { 12, 13 }, 9500, "listening on 9500" })
		helpers.assert_eq(world.logs[#world.logs - 1],
			"info: Local server ports: a=9000/listening, b=8181/config, c=9500/listening.")
	end)

	helpers.it("unread sockets leave a running server at its catalogue port", function()
		local world = new_world()
		Ports.scan({ entry("a", 8000) }, world.ports, world.on_done)
		world.answer("10 a")
		world.answer(nil)
		helpers.assert_eq(world.finished[1].a, { id = "a", running = true, pids = { 10 }, base_url = "http://127.0.0.1:8000/v1",
			port = 8000, source = "default", detail = "listening ports unread" })
	end)
end)

helpers.describe("Local server scan settings files and owners (ports-core-mutation)", function()
	helpers.it("resolves the settings files against the driver's system and an absent home", function()
		local world = new_world()
		local read = {}
		world.ports.home = nil
		world.ports.read_file = function(path) read[#read + 1] = path end
		local files = { config_files = { configured.config_files[1],
			{ os = { "windows" }, dir = "/w", file = "s.json", port_key = "port" } } }
		Ports.scan({ entry("b", 8001, files) }, world.ports, world.on_done)
		world.answer("11 b")
		helpers.assert_eq(read, { "/.b/s.json" })
	end)

	helpers.it("without a process list, a settings-file port settles the scan at once", function()
		local world = new_world()
		Ports.scan({ entry("b", 8001, configured) }, world.ports, world.on_done)
		world.answer(nil, "timed out")
		helpers.assert_eq(#world.calls, 1, "no socket is read")
		helpers.assert_eq(world.finished, { { b = { id = "b", running = true, pids = {}, base_url = "http://127.0.0.1:8181/v1",
			port = 8181, source = "config", detail = "/home/u/.b/s.json; " .. UNLISTED } } })
		helpers.assert_eq(world.logs, {
			"trace: Scanning 1 local server process(es)…",
			WARNING:format("timed out"),
			"debug: Local server 'b': pid unknown, port 8181 from config (/home/u/.b/s.json; process list unreadable).",
			"info: Local server ports: b=8181/config.",
			"done: Local server process scan settled without a process list.",
		})
	end)

	helpers.it("without a process list, names the owners of every socket, each pid once", function()
		local world = new_world()
		Ports.scan({ entry("a", 8000), entry("b", 8001, configured), entry("c", 8002) }, world.ports, world.on_done)
		world.answer(nil)
		helpers.assert_eq(world.logs[2], WARNING:format("no reading"))
		helpers.assert_eq(world.calls[2], { name = "list_all_listeners" })
		helpers.assert_eq(world.finished, {})
		world.answer({ listener(20, 9000, nil, "python3"), listener(20, 9001, nil, "python3"), listener(21, 9002, nil, "c") })
		helpers.assert_eq(world.calls[3], { name = "describe_processes", argument = { 20, 21 } })
		helpers.assert_eq(world.finished, {}, "the scan waits for the command lines")
		world.answer("20 /bin/a\n21 renamed")
		helpers.assert_eq(#world.finished, 1)
		local results = world.finished[1]
		helpers.assert_eq({ results.a.pids, results.a.port, results.a.detail },
			{ { 20 }, 9000, "listening on 9000,9001; " .. UNLISTED })
		helpers.assert_eq({ results.b.port, results.b.source }, { 8181, "config" })
		helpers.assert_eq({ results.c.pids, results.c.port, results.c.source }, { { 21 }, 9002, "listening" })
		helpers.assert_eq(world.logs[#world.logs], "done: Local server process scan settled without a process list.")
	end)

	helpers.it("without command lines, the command name of the socket is enough", function()
		local world = new_world()
		Ports.scan({ entry("a", 8000), entry("c", 8002) }, world.ports, world.on_done)
		world.answer(nil)
		world.answer({ listener(20, 9000, nil, "python3"), listener(21, 9002, nil, "c") })
		world.answer(nil)
		helpers.assert_eq({ world.finished[1].a.port, world.finished[1].a.source }, { 8000, "default" })
		helpers.assert_eq({ world.finished[1].c.port, world.finished[1].c.source }, { 9002, "listening" })
	end)

	helpers.it("without a process list nor a socket, asks for no command line", function()
		for _, case in ipairs({ { {}, "no listening port; " }, { nil, "listening ports unread; " } }) do
			local world = new_world()
			Ports.scan({ entry("a", 8000) }, world.ports, world.on_done)
			world.answer(nil)
			world.answer(case[1])
			helpers.assert_eq(#world.calls, 2)
			helpers.assert_eq(#world.finished, 1)
			helpers.assert_eq(world.finished[1].a.detail, case[2] .. UNLISTED)
		end
	end)
end)
