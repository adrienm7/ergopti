--- tests/unit/metrics/engine/storage/test_sqlite_child_host.lua

--- ==============================================================================
--- MODULE: What The Persistent sqlite3 Child Runs On
--- DESCRIPTION:
--- The child beside everything else the daemon holds: a runtime that cannot
--- host it, a process out of descriptors, its own dead children among others,
--- and a kernel that collected a child before the daemon could.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local CHILD = "metrics.engine.journal.sqlite_child"
local RUN = 20000

-- A stand-in that answers the token of each script, as sqlite3 does.
local ANSWER_TOKENS = 'while IFS= read -r line; do case "$line" in ".print "*) '

--- Runs a body with a fresh folder and a child module of its own.
local function with_child(body)
	local dir = Store.temp_dir()
	local child = helpers.fresh_module(CHILD)
	local ok, reason = xpcall(function() body(child, dir, dir .. "/metrics.sqlite") end, debug.traceback)
	child.close(2000)
	Store.remove(dir)
	if not ok then error(reason, 0) end
end

--- Writes a shell stand-in for sqlite3 and returns its path.
local function stand_in(dir, name, body)
	local path = dir .. "/" .. name
	local file = assert(io.open(path, "w"))
	assert(file:write("#!/bin/sh\n" .. body .. "\n") and file:close())
	assert(require("luv").fs_chmod(path, 493))
	return path
end

local function alive(pid)
	local file = io.open("/proc/" .. pid .. "/stat", "r")
	if not file then return false end
	local state = file:read("*a"):match("^.*%)%s+(%a)")
	file:close()
	return state ~= "Z" and state ~= "X"
end

local function descriptors()
	local uv, count = require("luv"), 0
	local scan = assert(uv.fs_scandir("/proc/self/fd"))
	while uv.fs_scandir_next(scan) do count = count + 1 end
	return count
end

local function seconds(body)
	local uv = require("luv")
	local started = uv.hrtime()
	body()
	return (uv.hrtime() - started) / 1e9
end

if not rawget(_G, "jit") then return end

--- Loads the child as a runtime without what it needs would, and returns it.
local function child_without(change, restore)
	change()
	local ok, child = pcall(helpers.fresh_module, CHILD)
	local answered, available = pcall(function() return child.available() end)
	restore()
	assert(ok, tostring(child))
	assert(answered, tostring(available))
	return child, available
end

helpers.describe("sqlite child: a runtime that cannot host it", function()
	local function refuses(change, restore)
		local child, available = child_without(change, restore)
		helpers.assert_eq(available, false)
		helpers.assert_eq(child.run("sqlite3", "/tmp/never.sqlite", "SELECT 1;", 100),
			{ status = "unavailable", detail = "no FFI runtime" })
		helpers.assert_nil(child.pid())
		helpers.assert_eq(child.close(100), true)
	end

	helpers.it("is one without the JIT", function()
		local jit_library = jit
		refuses(function() rawset(_G, "jit", nil) end, function() rawset(_G, "jit", jit_library) end)
	end)

	local ffi = require("ffi")
	local FAKES = {
		{ "one that is not Linux", setmetatable({ os = "OSX" }, { __index = ffi }) },
		{ "one whose C library lacks a function", setmetatable({ os = "Linux", cdef = function() end,
			C = setmetatable({}, { __index = function() error("missing symbol") end }) }, { __index = ffi }) },
	}
	for _, case in ipairs(FAKES) do
		helpers.it("is " .. case[1], function()
			refuses(function() package.loaded.ffi = case[2] end, function() package.loaded.ffi = ffi end)
		end)
	end
end)

--- Runs the body with only `free` descriptor numbers left to the process.
local function with_descriptors_left(free, body)
	local ffi = require("ffi")
	pcall(ffi.cdef, [[
		struct test_child_rlimit { unsigned long current; unsigned long maximum; };
		int getrlimit(int resource, struct test_child_rlimit *limit);
		int setrlimit(int resource, const struct test_child_rlimit *limit);
	]])
	local previous = ffi.new("struct test_child_rlimit[1]")
	assert(ffi.C.getrlimit(7, previous) == 0)
	local lowered = ffi.new("struct test_child_rlimit[1]", { { 128, previous[0].maximum } })
	assert(ffi.C.setrlimit(7, lowered) == 0)
	local held = {}
	while true do
		local file = io.open("/dev/null", "r")
		if not file then break end
		held[#held + 1] = file
	end
	for _ = 1, free do table.remove(held):close() end
	local ok, reason = pcall(body)
	for _, file in ipairs(held) do file:close() end
	assert(ffi.C.setrlimit(7, previous) == 0)
	if not ok then error(reason, 0) end
end

helpers.describe("sqlite child: a process out of descriptors", function()
	local CASES = { { 0, "socketpair failed" }, { 1, "socketpair failed" }, { 2, "pipe2 failed" },
		{ 3, "pipe2 failed" }, { 4, "pipe2 failed" }, { 5, "pipe2 failed" } }
	for _, case in ipairs(CASES) do
		helpers.it("answers unavailable with " .. case[1] .. " left and keeps none of them", function()
			with_child(function(child, _, db)
				local before, result, left = descriptors(), nil, 0
				with_descriptors_left(case[1], function()
					result = child.run("sqlite3", db, "SELECT 1;", RUN)
					local files = {}
					while true do
						local file = io.open("/dev/null", "r")
						if not file then break end
						files[#files + 1] = file
					end
					left = #files
					for _, file in ipairs(files) do file:close() end
				end)
				helpers.assert_eq(result, { status = "unavailable", detail = case[2] })
				helpers.assert_eq(left, case[1], "descriptors were kept")
				helpers.assert_eq(descriptors(), before)
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			end)
		end)
	end
end)

helpers.describe("sqlite child: beside the daemon's other processes", function()
	helpers.it("waits for its own dead child only, never for another of the daemon's", function()
		with_child(function(child, _, db)
			local uv = require("luv")
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local exited, other, pid = false, nil, nil
			other, pid = assert(uv.spawn("/bin/sh", { args = { "-c", "exit 0" } }, function()
				exited = true
				other:close()
			end))
			local sqlite = child.pid()
			assert(uv.kill(sqlite, 9))
			for _ = 1, 500 do
				if not alive(sqlite) and not alive(pid) then break end
				uv.sleep(10)
			end
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 2;", RUN).output, "2\n")
			local deadline = uv.hrtime() + 5e9
			while not exited and uv.hrtime() < deadline do
				uv.run("nowait")
				uv.sleep(5)
			end
			helpers.assert_true(exited, "another process's exit was taken from its owner")
		end)
	end)

	helpers.it("gives no status for a child the kernel already collected", function()
		with_child(function(child, _, db)
			local ffi = require("ffi")
			pcall(ffi.cdef, "void *signal(int number, void *handler);")
			local previous = ffi.C.signal(17, ffi.cast("void *", 1))
			local ok, result = pcall(child.run, "sqlite3", db, "SELECT nothing;", RUN)
			ffi.C.signal(17, previous)
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(result.status, "refused")
			helpers.assert_nil(result.exit_code)
		end)
	end)

	helpers.it("ends a late child that ignores every signal it can", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "stubborn",
				"trap '' HUP INT QUIT USR1 USR2 PIPE ALRM TERM; exec sleep 30")
			local result
			local elapsed = seconds(function() result = child.run(program, db, "SELECT 1;", 400) end)
			helpers.assert_eq(result, { status = "lost", detail = "deadline" })
			helpers.assert_true(elapsed < 10, "waited " .. elapsed .. " s")
		end)
	end)

	helpers.it("names itself in what it logs", function()
		with_child(function(child, dir, db)
			local lines = Store.logged(function() child.run(dir .. "/absent", db, "SELECT 1;", RUN) end)
			helpers.assert_eq(Store.count(lines, "error", "[" .. CHILD .. "]"), 1)
		end)
	end)
end)

helpers.describe("sqlite child: a child that goes half way", function()
	helpers.it("collects every diagnostic left in the pipe when the child ends", function()
		local Timings = require("core.timing.engine.timings")
		local count = Timings.count
		-- Small reads: most of the diagnostics are still unread when stdout closes.
		Timings.count = function(section, key)
			if key == "sqlite_child_read_bytes" then return 7 end
			return count(section, key)
		end
		local ok, reason = pcall(with_child, function(child, dir, db)
			-- It fits the pipe, so the child writes it all and is gone long before it is read.
			local program = stand_in(dir, "dies", "printf '%050000d' 0 >&2; exit 3")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.exit_code, result.stderr }, { "refused", 3, string.rep("0", 50000) })
		end)
		Timings.count = count
		if not ok then error(reason, 0) end
	end)

	helpers.it("answers as soon as the child is gone, whoever still holds its diagnostics", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "leaves", "sleep 4 >/dev/null </dev/null & echo gone >&2; exit 3")
			local uv, result = require("luv"), nil
			local started = uv.hrtime()
			result = child.run(program, db, "SELECT 1;", 1500)
			helpers.assert_eq(result, { status = "refused", exit_code = 3, stderr = "gone\n" })
			helpers.assert_true((uv.hrtime() - started) / 1e9 < 3, "it waited for a process that is not the child")
		end)
	end)

	helpers.it("replaces a child that closed its output between two calls", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "closes", ANSWER_TOKENS
				.. 'echo "${line#.print }"; sleep 0.1; exec >&-; exec sleep 30;; esac; done')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local pid = child.pid()
			require("luv").sleep(300)
			local result
			local lines = Store.logged(function() result = child.run(program, db, "SELECT 2;", 3000) end)
			helpers.assert_eq(result.status, "ok", "the script was sent to a child that could not answer")
			helpers.assert_true(child.pid() ~= pid)
			helpers.assert_eq(Store.count(lines, "error", "wrote out of frame"), 1)
		end)
	end)

	helpers.it("accepts the shortest deadline there is", function()
		with_child(function(child, _, db)
			local status = child.run("sqlite3", db, "SELECT 1;", 1).status
			helpers.assert_true(status == "ok" or status == "lost", status)
		end)
	end)
end)
