--- tests/unit/core/process/test_host_environment_starts.lua

--- ==============================================================================
--- MODULE: The Environment of Each Start
--- DESCRIPTION:
--- What test_host_environment.lua leaves open: a session with nothing to put
--- back, a record that names no path, each way luv may start a program, and the
--- daemon's own call, which names none of its ports.
--- ==============================================================================

local h = require("tests.helpers")

local HOST, LOGGER = "core.process.adapters.host_environment", "core.logger.engine.shim"
local ROOT = "/opt/a+b"

--- A launcher's record over a fixed table.
local function recorded(values)
	local env = { ERGOPTI_HOST_ENV_NAMES = "LUA_PATH LUA_CPATH", ERGOPTI_HOST_ENV_SET_LUA_PATH = "/home", ERGOPTI_RUNTIME_PREFIX = ROOT }
	for name, value in pairs(values or {}) do env[name] = value or nil end
	return function(name) return env[name] end
end

--- Installs over recording ports.
--- @param change table|nil Ports replaced; false removes one.
--- @return table world { io, os, luv, started, logs }, table module
local function installed(change)
	local world = { started = {}, logs = {} }
	world.io = { popen = function(command, mode) world.started[#world.started + 1] = { command, mode } end }
	world.os = { execute = function(...) world.started[#world.started + 1] = { ... }; return "status" end }
	world.luv = { spawn = function(...) world.started[#world.started + 1] = { ... }; return "process" end,
		os_environ = function() return { HOME = "/h", LUA_PATH = "bundle", LUA_CPATH = "bundle", ERGOPTI_HOST_ENV_NAMES = "x",
			ERGOPTI_HOST_ENV_SET_LUA_PATH = "/home" } end }
	local logger = h.make_logger_stub()
	logger.info = function(source, text, ...) world.logs[#world.logs + 1] = source .. ": " .. text:format(...) end
	local ports = { getenv = recorded(), io = world.io, os = world.os, luv = world.luv, logger = logger }
	for name, value in pairs(change or {}) do ports[name] = value or nil end
	local Host = h.fresh_module(HOST)
	h.assert_eq(Host.install(ports), true)
	return world, Host
end

h.describe("host environment: the record", function()
	h.it("(host-environment-starts) puts back only what the session had", function()
		local Host = h.fresh_module(HOST)
		local none = Host.read(recorded({ ERGOPTI_HOST_ENV_SET_LUA_PATH = false }))
		h.assert_eq(Host.shell_prefix(none), "unset ERGOPTI_HOST_ENV_NAMES ERGOPTI_HOST_ENV_SET_LUA_PATH LUA_PATH ERGOPTI_HOST_ENV_SET_LUA_CPATH LUA_CPATH; ",
			"an export of nothing would print the whole environment")
		local one = Host.read(recorded())
		h.assert_eq(Host.shell_prefix(one), "unset ERGOPTI_HOST_ENV_NAMES ERGOPTI_HOST_ENV_SET_LUA_PATH ERGOPTI_HOST_ENV_SET_LUA_CPATH LUA_CPATH; export LUA_PATH='/home'; ")
		h.assert_eq(Host.spawn_environment(one, { A = "1", LUA_CPATH = "bundle" }), { "A=1", "LUA_PATH=/home" })
	end)

	h.it("(host-environment-starts) refuses a name or a root it cannot use", function()
		local Host = h.fresh_module(HOST)
		for name, case in pairs({ ["bad name"] = { { ERGOPTI_HOST_ENV_NAMES = "lower" }, "invalid ERGOPTI_HOST_ENV_NAMES entry" },
			["relative root"] = { { ERGOPTI_RUNTIME_PREFIX = "usr" }, "invalid ERGOPTI_RUNTIME_PREFIX" } }) do
			local ok, err = pcall(Host.read, recorded(case[1]))
			h.assert_eq(ok, false, name)
			h.assert_contains(err, case[2])
		end
		for _, root in ipairs({ "", false }) do
			h.assert_eq(Host.read(recorded({ ERGOPTI_RUNTIME_PREFIX = root })).owned, {})
		end
	end)

	h.it("(host-environment-starts) knows an owned program by its exact root", function()
		local Host = h.fresh_module(HOST)
		local record = Host.read(recorded())
		h.assert_eq({ Host.is_owned(record, "'" .. ROOT .. "/bin/x'"), Host.is_owned(record, "/opt/aab/bin/x") }, { true, false })
	end)
end)

h.describe("host environment: the starts", function()
	h.it("(host-environment-starts) keeps every other argument and answer", function()
		local world = installed()
		world.io.popen("ls", "r")
		h.assert_eq(world.os.execute(), "status")
		h.assert_eq({ world.started[1][2], #world.started[2] }, { "r", 0 })
		local on_exit = function() end
		h.assert_eq(world.luv.spawn("/bin/ls", { stdio = { 1 }, detached = true }, on_exit), "process")
		local path, options, callback = unpack(world.started[3])
		h.assert_eq({ path, options, callback == on_exit }, { "/bin/ls", { stdio = { 1 }, detached = true, env = { "HOME=/h", "LUA_PATH=/home" } }, true })
	end)

	h.it("(host-environment-starts) reads the program among mixed arguments", function()
		local world = installed()
		world.luv.spawn("/bin/env", { args = { 1, "A=1", ROOT .. "/bin/x" } })
		world.luv.spawn("/bin/env", { args = "text" })
		world.luv.spawn("/bin/env", "no options")
		h.assert_eq({ world.started[1][2].env, world.started[2][2].env ~= nil, world.started[3][2] }, { nil, true, "no options" })
	end)

	h.it("(host-environment-starts) works with whatever luv offers", function()
		for _, luv in ipairs({ { spawn = "x", os_environ = print }, { spawn = print }, "a reason" }) do
			local world = installed({ luv = luv })
			h.assert_eq(type(luv) == "table" and luv.spawn == print or luv.spawn == "x" or luv == "a reason", true, "nothing is wrapped")
			world.io.popen("ls")
			h.assert_eq(#world.started, 1)
		end
	end)

	h.it("(host-environment-starts) says once how much it put back", function()
		h.assert_eq(installed().logs, { "core.process.adapters.host_environment: Host programs start with the session's environment (2 variable(s) restored)." })
	end)
end)

h.describe("host environment: the daemon's own call", function()
	--- Installs without naming the ports of the process.
	--- @param getenv function
	--- @param check function Receives the module and what luv started.
	local function as_daemon(getenv, check)
		local restore, preload = h.keep_loaded({ "luv", LOGGER }), package.preload.luv
		local popen, execute, native = io.popen, os.execute, os.getenv
		local started = {}
		package.loaded.luv = { spawn = function(_, options) started[#started + 1] = options end, os_environ = function() return { A = "1" } end }
		package.loaded[LOGGER] = h.make_logger_stub()
		os.getenv = getenv
		local ok, err = pcall(function() check(h.fresh_module(HOST), started) end)
		io.popen, os.execute, os.getenv, package.preload.luv = popen, execute, native, preload
		restore()
		if not ok then error(err, 0) end
	end

	h.it("(host-environment-starts) wraps the process's own ports", function()
		local popen, execute = io.popen, os.execute
		as_daemon(recorded(), function(Host, started)
			h.assert_eq(Host.install(), true)
			h.assert_eq({ io.popen ~= popen, os.execute ~= execute }, { true, true })
			package.loaded.luv.spawn("/bin/ls", {})
			h.assert_eq(started[1].env, { "A=1", "LUA_PATH=/home" })
		end)
		as_daemon(function() return nil end, function(Host)
			h.assert_eq(Host.install(), false)
			h.assert_eq(io.popen, popen)
		end)
	end)

	h.it("(host-environment-starts) needs no luv", function()
		as_daemon(recorded(), function(Host)
			package.loaded.luv, package.preload.luv = nil, function() error("no luv") end
			h.assert_eq(Host.install(), true)
		end)
	end)
end)
