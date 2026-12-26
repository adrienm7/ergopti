--- tests/unit/metrics/engine/storage/test_sqlite_child_exchange.lua

--- ==============================================================================
--- MODULE: Talking To The Persistent sqlite3 Child
--- DESCRIPTION:
--- What one exchange with the child answers when the script or its output is
--- large, when the program cannot start, dies, goes deaf or talks out of turn,
--- and what the child inherits. Stand-in programs play the misbehaviors that
--- the real sqlite3 cannot be asked for.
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

--- Whether the process is gone altogether: a zombie has not been waited for.
local function reaped(pid)
	return require("luv").fs_stat("/proc/" .. pid) == nil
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

helpers.describe("sqlite child: what a script and its output may weigh", function()
	helpers.it("sends a script and collects an output far larger than any pipe", function()
		with_child(function(child, _, db)
			local text = string.rep("abcdefghij", 100000)
			local result = child.run("sqlite3", db, "SELECT '" .. text .. "';\nSELECT '" .. text .. "';", RUN)
			helpers.assert_eq(result.status, "ok")
			helpers.assert_eq(#result.output, 2 * (#text + 1))
			helpers.assert_true(result.output == text .. "\n" .. text .. "\n", "the output lost or gained bytes")
			helpers.assert_eq(result.stderr, "")
		end)
	end)

	helpers.it("returns the diagnostics of a script that still succeeded", function()
		with_child(function(child, _, db)
			local result = child.run("sqlite3", db, ".system echo warned >&2\nSELECT 1;", RUN)
			helpers.assert_eq(result, { status = "ok", output = "1\n", stderr = "warned\n" })
			local empty = child.run("sqlite3", db, "", RUN)
			helpers.assert_eq(empty, { status = "ok", output = "", stderr = "" })
		end)
	end)

	helpers.it("returns every byte of a long refusal", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "loud", "head -c 300000 /dev/zero | tr '\\0' e >&2; exit 7")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.exit_code, #result.stderr }, { "refused", 7, 300000 })
			helpers.assert_nil(child.pid())
		end)
	end)

	helpers.it("recognizes its token however the pipe cuts it", function()
		local Timings = require("core.timing.engine.timings")
		local count = Timings.count
		Timings.count = function(section, key)
			if key == "sqlite_child_read_bytes" then return 7 end
			return count(section, key)
		end
		local ok, reason = pcall(with_child, function(child, _, db)
			local result = child.run("sqlite3", db, "SELECT 'first line'; SELECT 'second';", RUN)
			helpers.assert_eq(result, { status = "ok", output = "first line\nsecond\n", stderr = "" })
		end)
		Timings.count = count
		if not ok then error(reason, 0) end
	end)

	helpers.it("takes a token glued to other output for data, not for the answer", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "glued", ANSWER_TOKENS .. 'printf "row%s\\n" "${line#.print }";; esac; done')
			local result = child.run(program, db, "SELECT 1;", 400)
			helpers.assert_eq({ result.status, result.detail }, { "lost", "deadline" })
		end)
	end)

	helpers.it("ends a child that says more than the answer it owes", function()
		local Timings = require("core.timing.engine.timings")
		local count = Timings.count
		-- One read is exactly the acknowledgment, so what follows it is still in the pipe.
		Timings.count = function(section, key)
			if key == "sqlite_child_read_bytes" then return 49 end
			return count(section, key)
		end
		local ok, reason = pcall(with_child, function(child, dir, db)
			local program = stand_in(dir, "chatty", ANSWER_TOKENS
				.. 'printf "%s\\nextra\\n" "${line#.print }";; esac; done')
			local result
			local lines = Store.logged(function() result = child.run(program, db, "SELECT 1;", RUN) end)
			helpers.assert_eq(result, { status = "lost", detail = "out of frame" })
			helpers.assert_nil(child.pid())
			helpers.assert_eq(Store.count(lines, "error", "answered out of frame"), 1)
		end)
		Timings.count = count
		if not ok then error(reason, 0) end
	end)
end)

helpers.describe("sqlite child: a child that fails", function()
	helpers.it("answers unavailable for a program that does not exist, and leaks nothing", function()
		with_child(function(child, dir, db)
			local before = descriptors()
			local lines = Store.logged(function()
				for _ = 1, 3 do
					local result = child.run(dir .. "/absent", db, "SELECT 1;", RUN)
					helpers.assert_eq(result, { status = "unavailable", detail = "posix_spawnp failed" })
				end
			end)
			helpers.assert_nil(child.pid())
			helpers.assert_eq(descriptors(), before)
			helpers.assert_eq(Store.count(lines, "error", "could not start (posix_spawnp failed)"), 3)
		end)
	end)

	helpers.it("reports how a child ended: its status, or none for a signal", function()
		with_child(function(child, dir, db)
			local result = child.run(stand_in(dir, "quits", "exit 0"), db, string.rep("x", 1000000), RUN)
			helpers.assert_eq({ result.status, result.exit_code, result.stderr }, { "refused", 0, "" })
			result = child.run(stand_in(dir, "killed", "kill -9 $$"), db, "SELECT 1;", RUN)
			helpers.assert_eq(result.status, "refused")
			helpers.assert_nil(result.exit_code)
		end)
	end)

	helpers.it("ends a child that never reads its script at the deadline", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "deaf", "exec sleep 30")
			local result, pid
			local lines
			local elapsed = seconds(function()
				lines = Store.logged(function()
					result = child.run(program, db, string.rep("x", 4000000), 500)
				end)
			end)
			helpers.assert_eq(result, { status = "lost", detail = "deadline" })
			helpers.assert_true(elapsed >= 0.45 and elapsed < 10, "waited " .. elapsed .. " s")
			helpers.assert_eq(Store.count(lines, "error", "missed its 500 ms deadline"), 1)
			pid = child.pid()
			helpers.assert_nil(pid)
		end)
	end)

	helpers.it("keeps no descriptor and no zombie after refusals, deadlines and closes", function()
		with_child(function(child, _, db)
			local before, pids = descriptors(), {}
			for _ = 1, 3 do
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				pids[#pids + 1] = child.pid()
				helpers.assert_eq(child.run("sqlite3", db, "SELECT nothing;", RUN).status, "refused")
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				pids[#pids + 1] = child.pid()
				helpers.assert_eq(child.run("sqlite3", db, ".system sleep 3", 100).status, "lost")
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				pids[#pids + 1] = child.pid()
				helpers.assert_eq(child.close(RUN), true)
			end
			helpers.assert_eq(descriptors(), before)
			for _, pid in ipairs(pids) do helpers.assert_true(reaped(pid), "child " .. pid .. " was not waited for") end
		end)
	end)

end)

helpers.describe("sqlite child: a child that left or stayed", function()
	helpers.it("waits for a child killed between two calls before starting the next", function()
		with_child(function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local pid, before = child.pid(), descriptors()
			assert(require("luv").kill(pid, 9))
			for _ = 1, 500 do
				if not alive(pid) then break end
				require("luv").sleep(10)
			end
			local result
			local lines = Store.logged(function() result = child.run("sqlite3", db, "SELECT 2;", RUN) end)
			helpers.assert_eq(result, { status = "ok", output = "2\n", stderr = "" })
			helpers.assert_true(reaped(pid))
			helpers.assert_eq(descriptors(), before)
			helpers.assert_eq(Store.count(lines, "warn", "had ended (status 9)"), 1)
			helpers.assert_eq(Store.count(lines, "error", ""), 0)
		end)
	end)
end)

helpers.describe("sqlite child: ending it", function()
	helpers.it("answers that there is nothing to end", function()
		with_child(function(child)
			helpers.assert_nil(child.pid())
			helpers.assert_eq(child.close(100), true)
		end)
	end)

	helpers.it("kills a child that stays after end of input, once the wait is over", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "stays", ANSWER_TOKENS
				.. 'echo "${line#.print }";; esac; done; exec sleep 30')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local pid, ended, lines = child.pid(), nil, nil
			local elapsed = seconds(function()
				lines = Store.logged(function() ended = child.close(400) end)
			end)
			helpers.assert_eq(ended, true)
			helpers.assert_true(elapsed >= 0.35 and elapsed < 10, "waited " .. elapsed .. " s")
			helpers.assert_nil(child.pid())
			helpers.assert_true(reaped(pid))
			helpers.assert_eq(Store.count(lines, "warn", "did not end at end of input"), 1)
		end)
	end)

	helpers.it("lets a child that needs a moment to leave do so", function()
		with_child(function(child, dir, db)
			local program = stand_in(dir, "slow", ANSWER_TOKENS
				.. 'echo "${line#.print }";; esac; done; head -c 200000 /dev/zero; head -c 200000 /dev/zero >&2; sleep 0.3')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local pid = child.pid()
			local lines = Store.logged(function() helpers.assert_eq(child.close(), true) end)
			helpers.assert_true(reaped(pid))
			helpers.assert_eq(Store.count(lines, "warn", "did not end"), 0, "it left by itself")
			helpers.assert_eq(Store.count(lines, "debug", "child ended"), 1)
		end)
	end)

	helpers.it("ends the previous store's child when asked for another store", function()
		with_child(function(child, dir, db)
			helpers.assert_eq(child.run("sqlite3", db, "CREATE TABLE first(x);", RUN).status, "ok")
			local pid = child.pid()
			local other = child.run("sqlite3", dir .. "/other.sqlite", "SELECT count(*) FROM sqlite_master;", RUN)
			helpers.assert_eq(other.output, "0\n")
			helpers.assert_true(child.pid() ~= pid and reaped(pid))
		end)
	end)
end)

helpers.describe("sqlite child: what it is started with", function()
	helpers.it("refuses arguments it cannot run", function()
		with_child(function(child, _, db)
			local BAD = { { "", db, "x", 1 }, { 3, db, "x", 1 }, { "sqlite3", "", "x", 1 }, { "sqlite3", 3, "x", 1 },
				{ "sqlite3", db, 3, 1 }, { "sqlite3", db, "x", "1" }, { "sqlite3", db, "x", 0 }, { "sqlite3", db, "x", -1 } }
			for index, arguments in ipairs(BAD) do
				local raised = helpers.assert_throws(function()
					child.run(arguments[1], arguments[2], arguments[3], arguments[4])
				end, "case " .. index)
				helpers.assert_contains(tostring(raised), "invalid run arguments")
			end
			helpers.assert_nil(child.pid())
		end)
	end)

	helpers.it("creates a private store whatever the daemon's umask, and leaves the umask alone", function()
		with_child(function(child, _, db)
			local ffi = require("ffi")
			pcall(ffi.cdef, "unsigned int umask(unsigned int mask);")
			local previous = ffi.C.umask(0)
			local ok, reason = pcall(function()
				helpers.assert_eq(child.run("sqlite3", db, "CREATE TABLE t(x);", RUN).status, "ok")
				helpers.assert_eq(ffi.C.umask(0), 0, "the daemon's umask came back")
			end)
			ffi.C.umask(previous)
			if not ok then error(reason, 0) end
			helpers.assert_eq(require("luv").fs_stat(db).mode % 512, 384)
		end)
	end)

	helpers.it("starts with no ignored SIGPIPE and no blocked signal", function()
		with_child(function(child, dir, db)
			local ffi = require("ffi")
			local program = stand_in(dir, "masks", ANSWER_TOKENS
				.. 'grep -E "^Sig(Blk|Ign)" /proc/self/status; echo "${line#.print }";; esac; done')
			pcall(ffi.cdef, "void *signal(int number, void *handler);")
			local previous = ffi.C.signal(13, ffi.cast("void *", 1))
			local ok, reason = pcall(function()
				local result = child.run(program, db, "SELECT 1;", RUN)
				helpers.assert_eq(result.status, "ok")
				local ignored = assert(result.output:match("SigIgn:%s*(%x+)"))
				helpers.assert_eq(math.floor(tonumber(ignored:sub(-8), 16) / 4096) % 2, 0, "SIGPIPE is still ignored")
				helpers.assert_eq(assert(result.output:match("SigBlk:%s*(%x+)")), "0000000000000000")
			end)
			ffi.C.signal(13, previous)
			if not ok then error(reason, 0) end
		end)
	end)

	helpers.it("takes the daemon's environment and no personal startup file", function()
		with_child(function(child, dir, db)
			local uv = require("luv")
			local file = assert(io.open(dir .. "/.sqliterc", "w"))
			assert(file:write(".print from-the-startup-file\n.headers on\n") and file:close())
			local home = uv.os_getenv("HOME")
			assert(uv.os_setenv("HOME", dir))
			assert(uv.os_setenv("CHILD_PROBE", "inherited"))
			local ok, result = pcall(child.run, "sqlite3", db,
				".system echo $CHILD_PROBE\nSELECT 1 AS named;", RUN)
			assert(uv.os_setenv("HOME", home))
			uv.os_unsetenv("CHILD_PROBE")
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(result.output, "inherited\n1\n")
		end)
	end)

	helpers.it("opens a relative store whose name starts with a dash", function()
		with_child(function(child)
			local name = "-child " .. tostring({}):gsub("%W", "") .. ".sqlite"
			local result = child.run("sqlite3", name, "CREATE TABLE t(x); SELECT count(*) FROM t;", RUN)
			local file = io.open(name, "rb")
			if file then file:close() end
			child.close(RUN)
			os.remove(name)
			helpers.assert_eq({ result.status, result.output, file ~= nil }, { "ok", "0\n", true })
		end)
	end)
end)
