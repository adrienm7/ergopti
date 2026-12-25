--- tests/unit/core/process/test_sqlite_process_worker.lua

--- ==============================================================================
--- MODULE: The SQLite Child's Launcher
--- DESCRIPTION:
--- What the launcher does before SQLite takes its place: it dies with the daemon,
--- serves only that daemon, and opens only a private database. Run in process over
--- its own native calls; nothing is replaced.
--- ==============================================================================

local h = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local real = require("ffi")
local run = require("tests.support.core.network.probe_script").run

local SCRIPT = "/opt/driver/" .. ("core.process.adapters.sqlite_process_worker"):gsub("%.", "/") .. ".lua"
local ADMISSION, PROGRAMS = "core.fs.engine.private_sqlite_file", "settings.engine.preferences.owned_programs"

--- Starts the launcher as a program.
--- @param change table|nil { arguments, bound, parent, admitted, env, path }
--- @return table outcome See the probe script runner, table calls
local function launch(change)
	change = change or {}
	local path = change.path or SCRIPT
	local calls = { order = {} }
	local arguments = change.arguments or { "41", "/data/a b.sqlite" }
	arguments[0] = path
	local declared = ""
	local native = {
		prctl = function(option, value, ...)
			calls.order[#calls.order + 1] = "bind"
			calls.bound = { option, tonumber(value), ... }
			return change.bound or 0
		end,
		getppid = function() calls.order[#calls.order + 1] = "parent"; return change.parent or 41 end,
		umask = function(mask) calls.order[#calls.order + 1] = "mask"; calls.mask = mask end,
		execvp = function(program, argv)
			calls.order[#calls.order + 1] = "exec"
			local words = {}
			while argv[#words] ~= nil do words[#words + 1] = real.string(argv[#words]) end
			calls.exec = { program, words }
			return -1
		end,
	}
	-- As the FFI does, only what the launcher declared can be called.
	local ffi = setmetatable({ cdef = function(text) declared = text end, C = setmetatable({}, { __index = function(_, name)
		return declared:find("%f[%w_]" .. name .. "%(") and native[name] or error("missing declaration for " .. name, 0)
	end }) }, { __index = real })
	local outcome = run("process/adapters/sqlite_process_worker", { chunkname = "@" .. path, arguments = arguments, env = change.env, modules = {
		ffi = ffi,
		[ADMISSION] = { creation_mask = 63, admit = function(database)
			calls.order[#calls.order + 1] = "admit"
			calls.admitted = database
			return change.admitted ~= false
		end },
		[PROGRAMS] = { resolve = function(name) return "/runtime/bin/" .. name end },
	} })
	return outcome, calls
end

h.describe("SQLite launcher", function()
	h.it("(sqlite-launcher) binds to its daemon, then becomes SQLite on the private database", function()
		local outcome, calls = launch()
		h.assert_eq(calls.order, { "bind", "parent", "admit", "mask", "exec" })
		h.assert_eq({ calls.bound, calls.admitted, calls.mask }, { { 1, 9, 0, 0, 0 }, "/data/a b.sqlite", 63 })
		h.assert_eq(calls.exec, { "/runtime/bin/sqlite3", { "/runtime/bin/sqlite3", "-init", "/dev/null", "-bail", "-noheader", "/data/a b.sqlite" } })
		h.assert_contains(outcome.error, "SQLite process replacement refused")
		h.assert_eq(outcome.path:sub(1, 19), "/opt/driver/?.lua;" .. outcome.path:sub(19, 19))
	end)

	h.it("(sqlite-launcher) stops before the database when a step is refused", function()
		for name, case in pairs({
			["no parent"] = { { arguments = { "x", "/a" } }, "SQLite parent identity unavailable", {} },
			["zero parent"] = { { arguments = { "0", "/a" } }, "SQLite parent identity unavailable", {} },
			["part of a parent"] = { { arguments = { "4.5", "/a" } }, "SQLite parent identity unavailable", {} },
			["no database"] = { { arguments = { "41" } }, "assertion failed", {} },
			["empty database"] = { { arguments = { "41", "" } }, "assertion failed", {} },
			["cut database"] = { { arguments = { "41", "/a\0b" } }, "assertion failed", {} },
			["no bond"] = { { bound = -1 }, "SQLite parent lifetime binding failed", { "bind" } },
			["another parent"] = { { parent = 1 }, "SQLite parent already exited", { "bind", "parent" } },
			["another place"] = { { path = "/opt/worker.lua" }, "SQLite worker source unavailable", { "bind", "parent" } },
			["not private"] = { { admitted = false }, "SQLite private file admission refused", { "bind", "parent", "admit" } },
		}) do
			local outcome, calls = launch(case[1])
			h.assert_contains(outcome.error, case[2])
			h.assert_eq(calls.order, case[3], name)
		end
	end)

	h.it("(sqlite-launcher) finds its modules through the literal loader when it is started by one", function()
		local outcome, calls = launch({ env = { ERGOPTI_LITERAL_DRIVER_ROOT = "/opt/driver", ERGOPTI_LITERAL_SHARED_ROOT = "/opt/shared" } })
		h.assert_eq({ outcome.prepends, calls.order[5] }, { { { { "/opt/driver", ".lua" } } }, "exec" })
		h.assert_nil(outcome.path:find("/opt/driver/?.lua", 1, true))
	end)

	h.it("(sqlite-launcher) tells that loader who started it", function()
		for index, case in ipairs({ { {}, nil }, { { ERGOPTI_LITERAL_DIRECT = "1" }, "child-direct" }, { { ERGOPTI_LITERAL_DAEMON = "1" }, "daemon" }, { { ERGOPTI_LITERAL_DIRECT = "1", ERGOPTI_LITERAL_DAEMON = "1" }, "child-direct" },
			{ { ERGOPTI_LITERAL_DIRECT = "0", ERGOPTI_LITERAL_DAEMON = "0" }, nil } }) do
			local env = { ERGOPTI_LITERAL_DRIVER_ROOT = "/opt/driver", ERGOPTI_LITERAL_SHARED_ROOT = "/opt/shared", ERGOPTI_RUNTIME_PREFIX = "/runtime" }
			for name, value in pairs(case[1]) do env[name] = value end
			local outcome = launch({ env = env })
			h.assert_eq({ outcome.loader, outcome.installs }, { "/opt/driver/core/lifecycle/engine/literal_module_loader.lua", { { n = 4, "/opt/driver", "/opt/shared", "/runtime", case[2] } } }, "case " .. index)
		end
		local outcome, calls = launch({ env = { ERGOPTI_LITERAL_DRIVER_ROOT = "/opt/driver" } })
		h.assert_contains(outcome.error, "literal shared root unavailable")
		h.assert_eq(calls.order, {})
		outcome, calls = launch({ env = { ERGOPTI_LITERAL_DRIVER_ROOT = "" } })
		h.assert_eq({ outcome.installs, outcome.prepends, calls.order[5] }, { {}, {}, "exec" }, "an empty root is none")
	end)

	h.it("(sqlite-launcher) serves the first process of a container", function()
		local _, calls = launch({ arguments = { "1", "/a" }, parent = 1 })
		h.assert_eq(calls.order[5], "exec")
	end)

	h.it("(sqlite-launcher) binds nothing when it is only imported", function()
		local outcome = run("process/adapters/sqlite_process_worker", { arguments = { [0] = "/opt/other.lua" } })
		h.assert_nil(outcome.error)
		h.assert_eq({ type(outcome.result.run), outcome.installs }, { "function", {} })
	end)
end)
