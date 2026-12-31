--- tests/unit/core/lifecycle/shutdown/test_session_lock_contract.lua

--- ==============================================================================
--- MODULE: Session Lock Contract
--- DESCRIPTION:
--- Each native answer the lock may get, over a kernel double: which descriptor
--- counts as the launcher's lock, which failure is another running instance, and
--- that no refusal leaves a descriptor open. The real kernel locks, the
--- launcher and the daemon are covered by test_session_lock.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.shutdown.session_lock"
local MARKER = "ERGOPTI_SESSION_LOCK_FD"
local FOLDER = "/run/user/1/" .. require("core.fs._generated.app_dirs").linux.folder_name
local LOCK = FOLDER .. "/ergopti.lock"
local GATE = "/shared/restart.gate"
-- Linux's own numbers (asm-generic fcntl.h, file.h, errno-base.h).
local RDWR_CREAT_CLOEXEC, NONBLOCK, EXCLUSIVE_NOW = 2 + 64 + 524288, 2048, 2 + 4
local EEXIST, EAGAIN, EACCES = 17, 11, 13

--- Runs a case over a private lock and a kernel double. `kernel.answer[name]`
--- replaces one native answer; `kernel.calls` keeps every call in order.
--- @param env table Environment variables the case defines.
--- @param callback function (lock, kernel)
local function with_kernel(env, callback)
	local kernel = { answer = {}, calls = {}, errno = 0, declared = 0, home = nil, next_fd = 20,
		stats = { [9] = { type = "file", dev = 1, ino = 2 }, [LOCK] = { type = "file", dev = 1, ino = 2 } } }
	local declarations = ""
	--- Builds one libc function; the module must have declared it first.
	local function native(name, default)
		return function(...)
			assert(declarations:find(" " .. name .. "(", 1, true), name .. " was not declared")
			local call = { name, ... }
			kernel.calls[#kernel.calls + 1] = call
			local answer = kernel.answer[name]
			if type(answer) == "function" then answer = answer(...) end
			if answer ~= nil then return answer end
			return default()
		end
	end
	local function zero() return 0 end
	local C = { fcntl = native("fcntl", zero), unsetenv = native("unsetenv", zero), close = native("close", zero),
		flock = native("flock", zero), mkdir = native("mkdir", zero),
		open = native("open", function() kernel.next_fd = kernel.next_fd + 1; return kernel.next_fd end) }
	local Paths, getenv = require("settings.engine.paths"), os.getenv
	local account_home = Paths.account_home
	local restore = helpers.keep_loaded({ "ffi", "luv" })
	package.loaded.ffi = { C = C, errno = function() return kernel.errno end,
		-- C varargs need a typed integer: a plain Lua number would arrive as a double.
		new = function(kind, value) return kind .. ":" .. value end,
		cdef = function(text) kernel.declared = kernel.declared + 1; declarations = declarations .. text end }
	package.loaded.luv = { constants = { O_NONBLOCK = NONBLOCK },
		fs_fstat = function(fd) return kernel.stats[fd] end, fs_stat = function(path) return kernel.stats[path] end }
	os.getenv = function(name)
		if name == MARKER or name == "XDG_RUNTIME_DIR" then return env[name] end
		return getenv(name)
	end
	Paths.account_home = function() return kernel.home end
	local ok, detail = pcall(function() callback(helpers.fresh_module(MODULE), kernel) end)
	restore()
	os.getenv, Paths.account_home = getenv, account_home
	if not ok then error(detail, 0) end
end

local INHERITED = { [MARKER] = "9", XDG_RUNTIME_DIR = "/run/user/1" }
local DIRECT = { XDG_RUNTIME_DIR = "/run/user/1" }

--- The calls a refusal makes on one path or descriptor after a given call name.
--- @param kernel table
--- @param name string
--- @return table calls
local function calls_of(kernel, name)
	local found = {}
	for _, call in ipairs(kernel.calls) do if call[1] == name then found[#found + 1] = call end end
	return found
end

helpers.describe("session lock: inherited from the launcher", function()
	helpers.it("needs nothing without a launcher marker", function()
		with_kernel(DIRECT, function(lock, kernel)
			helpers.assert_eq(lock.protect(), true)
			helpers.assert_eq(kernel.calls, {})
		end)
	end)

	helpers.it("keeps the descriptor from its children, verifies it and withdraws the marker", function()
		-- Bit 1 stands for a flag the kernel may already report: it is kept.
		for flags, expected in pairs({ [0] = "int:1", [1] = "int:1", [2] = "int:3" }) do
			with_kernel(INHERITED, function(lock, kernel)
				kernel.answer.fcntl = function(_, command) return command == 1 and flags or 0 end
				helpers.assert_eq({ lock.protect() }, { true })
				helpers.assert_eq(kernel.calls, { { "fcntl", 9, 1 }, { "fcntl", 9, 2, expected },
					{ "flock", 9, EXCLUSIVE_NOW }, { "unsetenv", MARKER } })
				helpers.assert_eq({ lock.acquire() }, { true })
				helpers.assert_eq(#calls_of(kernel, "open"), 0, "the launcher's lock is already this process's")
				lock.release()
				helpers.assert_eq(#calls_of(kernel, "close"), 0, "the launcher's lock is never released here")
			end)
		end
	end)

	helpers.it("refuses a marker, a descriptor or a file that is not the launcher's lock", function()
		local file = { type = "file", dev = 1, ino = 2 }
		--- Builds a kernel change replacing both stats.
		local function stats(held, expected)
			return function(kernel) kernel.stats = { [9] = held or nil, [LOCK] = expected or nil } end
		end
		for label, case in pairs({
			["closed descriptor"] = { function(kernel) kernel.answer.fcntl = -1 end, "unavailable" },
			["refused flag"] = { function(kernel)
				kernel.answer.fcntl = function(_, command) return command == 2 and -1 or 0 end
			end, "restricted" },
			["no open file"] = { stats(false, file), "does not match" },
			["no lock file"] = { stats(file, false), "does not match" },
			["held type"] = { stats({ type = "fifo", dev = 1, ino = 2 }, file), "does not match" },
			["expected type"] = { stats(file, { type = "fifo", dev = 1, ino = 2 }), "does not match" },
			["no device"] = { stats({ type = "file", ino = 2 }, { type = "file", ino = 2 }), "does not match" },
			["no inode"] = { stats({ type = "file", dev = 1 }, { type = "file", dev = 1 }), "does not match" },
			["other device"] = { stats(file, { type = "file", dev = 9, ino = 2 }), "does not match" },
			["other inode"] = { stats(file, { type = "file", dev = 1, ino = 9 }), "does not match" },
			["refused lock"] = { function(kernel) kernel.answer.flock = -1 end, "verified" },
			["refused withdrawal"] = { function(kernel) kernel.answer.unsetenv = -1 end, "marker" },
		}) do
			with_kernel(INHERITED, function(lock, kernel)
				case[1](kernel)
				local protected, why = lock.protect()
				helpers.assert_eq(protected, false, label)
				helpers.assert_contains(why, case[2], label)
				kernel.answer = {}
				lock.acquire()
				helpers.assert_eq(#calls_of(kernel, "open"), 1, label .. ": a refused marker proves no ownership")
			end)
		end
		with_kernel({ [MARKER] = "8", XDG_RUNTIME_DIR = "/run/user/1" }, function(lock, kernel)
			local protected, why = lock.protect()
			helpers.assert_eq({ protected, #kernel.calls }, { false, 0 }, "another descriptor is left alone")
			helpers.assert_contains(why, "marker")
		end)
	end)

	helpers.it("refuses an inherited lock without a folder to compare it with", function()
		with_kernel({ [MARKER] = "9" }, function(lock)
			local protected, why = lock.protect()
			helpers.assert_eq(protected, false)
			helpers.assert_contains(why, "HOME")
		end)
	end)
end)

helpers.describe("session lock: taken by the daemon", function()
	helpers.it("creates its private folder and file, once per process", function()
		with_kernel(DIRECT, function(lock, kernel)
			kernel.stats[21] = { type = "file" }
			helpers.assert_eq({ lock.acquire() }, { true })
			local expected = { { "mkdir", "/run/user/1", tonumber("700", 8) }, { "mkdir", FOLDER, tonumber("700", 8) },
				{ "open", LOCK, RDWR_CREAT_CLOEXEC + NONBLOCK, "int:" .. tonumber("600", 8) }, { "flock", 21, EXCLUSIVE_NOW } }
			helpers.assert_eq(kernel.calls, expected)
			helpers.assert_eq({ lock.acquire() }, { true })
			helpers.assert_eq(#kernel.calls, 4, "the owner does not contend with itself")
			lock.release()
			helpers.assert_eq(kernel.declared, 1, "the native functions are declared once")
		end)
	end)

	helpers.it("releases its descriptor once, and can lock again", function()
		with_kernel(DIRECT, function(lock, kernel)
			kernel.stats[21], kernel.stats[22] = { type = "file" }, { type = "file" }
			lock.release()
			helpers.assert_eq(kernel.calls, {}, "nothing is held yet")
			lock.acquire()
			lock.release()
			lock.release()
			helpers.assert_eq(calls_of(kernel, "close"), { { "close", 21 } })
			helpers.assert_eq({ lock.acquire() }, { true })
			helpers.assert_eq(#calls_of(kernel, "open"), 2)
		end)
	end)

	helpers.it("falls back to the account's cache folder, and refuses a relative root", function()
		for _, runtime in ipairs({ "", false }) do
			with_kernel({ XDG_RUNTIME_DIR = runtime or nil }, function(lock, kernel)
				kernel.home, kernel.stats[21] = "/home/u", { type = "file" }
				helpers.assert_eq({ lock.acquire() }, { true })
				helpers.assert_eq(kernel.calls[1][2], "/home/u/.cache")
			end)
		end
		with_kernel({}, function(lock, kernel)
			local acquired, why, contended = lock.acquire()
			helpers.assert_eq({ acquired, contended, #kernel.calls }, { false, nil, 0 })
			helpers.assert_contains(why, "HOME")
		end)
		with_kernel({ XDG_RUNTIME_DIR = "run/user/1" }, function(lock, kernel)
			local acquired, why = lock.acquire()
			helpers.assert_eq({ acquired, #kernel.calls }, { false, 0 })
			helpers.assert_contains(why, "must be absolute")
		end)
	end)
end)

helpers.describe("session lock: native refusals", function()
	helpers.it("accepts folders that exist, and names the one it cannot create", function()
		with_kernel(DIRECT, function(lock, kernel)
			kernel.answer.mkdir, kernel.errno, kernel.stats[21] = -1, EEXIST, { type = "file" }
			helpers.assert_eq({ lock.acquire() }, { true })
		end)
		for refused, path in pairs({ [1] = "/run/user/1", [2] = FOLDER }) do
			with_kernel(DIRECT, function(lock, kernel)
				kernel.errno = EACCES
				kernel.answer.mkdir = function() return #kernel.calls == refused and -1 or 0 end
				local acquired, why = lock.acquire()
				helpers.assert_eq({ acquired, #kernel.calls }, { false, refused })
				helpers.assert_contains(why, "could not be created: " .. path)
			end)
		end
	end)

	helpers.it("accepts descriptor zero and refuses a failed open", function()
		with_kernel(DIRECT, function(lock, kernel)
			kernel.answer.open, kernel.stats[0] = 0, { type = "file" }
			helpers.assert_eq({ lock.acquire() }, { true })
		end)
		with_kernel(DIRECT, function(lock, kernel)
			kernel.answer.open = -1
			local acquired, why, contended = lock.acquire()
			helpers.assert_eq({ acquired, contended, #calls_of(kernel, "flock"), #calls_of(kernel, "close") }, { false, nil, 0, 0 })
			helpers.assert_contains(why, "could not be opened: " .. LOCK)
		end)
	end)

	helpers.it("closes and refuses what is no regular file", function()
		for label, stat in pairs({ ["no answer"] = false, fifo = { type = "fifo" } }) do
			with_kernel(DIRECT, function(lock, kernel)
				kernel.stats[21] = stat or nil
				local acquired, why = lock.acquire()
				helpers.assert_eq(acquired, false, label)
				helpers.assert_eq(why, "code=not_regular path=" .. LOCK)
				helpers.assert_eq({ calls_of(kernel, "close"), #calls_of(kernel, "flock") }, { { { "close", 21 } }, 0 }, label)
			end)
		end
	end)

	helpers.it("tells another running instance from a failed lock, and closes both", function()
		for errno, case in pairs({ [EAGAIN] = { true, "already running" }, [EACCES] = { nil, "could not be taken" } }) do
			with_kernel(DIRECT, function(lock, kernel)
				kernel.stats[21], kernel.stats[22] = { type = "file" }, { type = "file" }
				kernel.answer.flock, kernel.errno = -1, errno
				local acquired, why, contended = lock.acquire()
				helpers.assert_eq({ acquired, contended }, { false, case[1] })
				helpers.assert_contains(why, case[2])
				helpers.assert_contains(why, errno == EAGAIN and "(" .. LOCK .. " is held)" or LOCK)
				helpers.assert_eq(calls_of(kernel, "close"), { { "close", 21 } })
				kernel.answer.flock = 0
				helpers.assert_eq({ lock.acquire() }, { true }, "a later attempt is a new one")
			end)
		end
	end)
end)

helpers.describe("session lock: restart gate", function()
	helpers.it("needs an absolute path", function()
		with_kernel(DIRECT, function(lock, kernel)
			for _, path in ipairs({ "gate", "", 7, "a/b" }) do
				local ok, detail = pcall(lock.hold_restart_gate, path)
				helpers.assert_eq(ok, false, tostring(path))
				helpers.assert_contains(detail, "absolute path")
			end
			helpers.assert_eq(kernel.calls, {})
		end)
	end)

	helpers.it("holds one private gate until the process exits", function()
		with_kernel(DIRECT, function(lock, kernel)
			helpers.assert_eq({ lock.hold_restart_gate(GATE) }, { true })
			helpers.assert_eq(kernel.calls, { { "open", GATE, RDWR_CREAT_CLOEXEC, "int:" .. tonumber("600", 8) },
				{ "flock", 21, EXCLUSIVE_NOW } })
			helpers.assert_eq({ lock.hold_restart_gate(GATE) }, { true })
			local held, why = lock.hold_restart_gate("/other")
			helpers.assert_eq(held, false)
			helpers.assert_contains(why, "already held at " .. GATE .. ".")
			helpers.assert_eq(#kernel.calls, 2, "neither request reaches the kernel")
		end)
	end)

	helpers.it("refuses a gate it cannot open or lock, and can be asked again", function()
		with_kernel(DIRECT, function(lock, kernel)
			kernel.answer.open = -1
			local held, why = lock.hold_restart_gate(GATE)
			helpers.assert_eq({ held, #kernel.calls }, { false, 1 })
			helpers.assert_contains(why, "could not be opened: " .. GATE)
			kernel.answer.open, kernel.answer.flock = nil, -1
			held, why = lock.hold_restart_gate(GATE)
			helpers.assert_eq({ held, calls_of(kernel, "close") }, { false, { { "close", 21 } } })
			helpers.assert_contains(why, "held by another process: " .. GATE)
			kernel.answer.flock, kernel.answer.open = nil, 0
			helpers.assert_eq({ lock.hold_restart_gate(GATE) }, { true }, "descriptor zero is a descriptor")
		end)
	end)
end)
