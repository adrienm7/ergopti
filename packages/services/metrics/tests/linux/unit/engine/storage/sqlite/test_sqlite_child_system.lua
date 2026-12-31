--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_child_system.lua

--- ==============================================================================
--- MODULE: What The Persistent sqlite3 Child Asks Of The System
--- DESCRIPTION:
--- The daemon lives for weeks and starts a child after each refusal: what one
--- start borrows from the C library goes back to it, no turn is spent on a pipe
--- that has nothing to give or no room, a child that is leaving may finish, and
--- one ended for talking out of turn does nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local Host = require("tests.support.metrics.engine.storage.child_host")
local Kernel = require("tests.support.metrics.engine.storage.child_kernel")
local Store = require("tests.support.metrics.engine.storage.real_store")

if not rawget(_G, "jit") then return end

local RUN = Host.RUN
-- More than a socket holds: a child that does not read leaves most of it unsent.
local LONG_SCRIPT = string.rep("x", 4000000)
-- The bytes of one acknowledgment: a read of that size leaves what follows it unread.
local ONE_ANSWER = 49
-- A child that is waited for costs a handful of polls; one spun on, thousands.
local FEW_CALLS = 60

--- Whether a file exists.
local function exists(path)
	return require("luv").fs_stat(path) ~= nil
end

--- Waits until a condition holds, for five seconds at most.
local function wait_until(holds, what)
	for _ = 1, 500 do
		if holds() then return end
		require("luv").sleep(10)
	end
	error("still waiting for " .. what)
end

--- Creates an empty file.
local function touch(path)
	assert(io.open(path, "w")):close()
end

helpers.describe("sqlite child: what a start borrows from the C library", function()
	--- C library calls that keep account of what is ready for use and not given back.
	--- POSIX leaves the use of an object that was not initialized undefined.
	local function accounted()
		local ffi = require("ffi")
		local calls, ready, given, misused = {}, {}, {}, {}
		local function name_of(object) return tostring(ffi.cast("uintptr_t", object)) end
		local function opens(call, kind)
			calls[call] = function(real, object)
				ready[name_of(object)] = kind
				return real(object)
			end
		end
		local function closes(call)
			calls[call] = function(real, object)
				ready[name_of(object)] = nil
				return real(object)
			end
		end
		local function uses(call, ...)
			local positions = { ... }
			calls[call] = function(real, ...)
				for _, position in ipairs(positions) do
					if not ready[name_of((select(position, ...)))] then misused[#misused + 1] = call end
				end
				given[call] = true
				return real(...)
			end
		end
		opens("actions_init", "file actions")
		opens("attr_init", "attributes")
		opens("sigemptyset", "signal set")
		closes("actions_destroy")
		closes("attr_destroy")
		uses("actions_dup2", 1)
		uses("sigaddset", 1)
		uses("attr_flags", 1)
		uses("attr_sigdefault", 1, 2)
		uses("attr_sigmask", 1, 2)
		uses("spawnp", 3, 4)
		return calls, function()
			local kept = {}
			for _, kind in pairs(ready) do
				if kind ~= "signal set" then kept[#kept + 1] = kind end
			end
			table.sort(kept)
			return { kept = kept, misused = misused, signals_chosen = given.attr_sigdefault and given.attr_sigmask }
		end
	end

	for _, case in ipairs({ { "that succeeds", "sqlite3", "ok" }, { "that fails", "/absent/sqlite3", "unavailable" } }) do
		helpers.it("is made ready before it is used and given back, by a start " .. case[1], function()
			local calls, account = accounted()
			Kernel.with(calls, function(child, _, db)
				helpers.assert_eq(child.run(case[2], db, "SELECT 1;", RUN).status, case[3])
				helpers.assert_eq(account(), { kept = {}, misused = {}, signals_chosen = true })
			end)
		end)
	end

	helpers.it("shows in the log, once for each child", function()
		Host.with_child(function(child, _, db)
			local lines = Store.logged(function()
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 2;", RUN).status, "ok")
			end)
			helpers.assert_eq(Store.count(lines, "debug", "child started (pid " .. child.pid() .. ")"), 1)
			helpers.assert_eq(Store.count(lines, "debug", "child started"), 1)
		end)
	end)
end)

helpers.describe("sqlite child: a script the child does not take", function()
	helpers.it("is not spun on because the child wrote where it should read", function()
		local calls, polls = {}, nil
		calls.poll, polls = Kernel.counted()
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "confused", "echo noise >&0; exec sleep 30")
			helpers.assert_eq(child.run(program, db, LONG_SCRIPT, 500).status, "lost")
			helpers.assert_true(polls() < FEW_CALLS, polls() .. " polls")
		end)
	end)

	--- Runs a stand-in that never reads and returns its result and the refused writes.
	local function refused_writes(body, deadline)
		local calls, refused, result = {}, 0, nil
		Kernel.with(calls, function(child, dir, db)
			calls.send = function(real, ...)
				local wrote = real(...)
				if wrote <= 0 then refused = refused + 1 end
				touch(dir .. "/full")
				return wrote
			end
			result = child.run(Host.stand_in(dir, "deaf", (body:gsub("DIR", dir))), db, LONG_SCRIPT, deadline)
		end)
		return result, refused
	end

	helpers.it("is offered only when there is room, however much the child says meanwhile", function()
		local result, refused = refused_writes("while [ ! -e 'DIR/full' ]; do sleep 0.01; done;"
			.. " for word in a b c d e; do echo $word; sleep 0.03; done; exec sleep 30", 600)
		helpers.assert_eq(result, { status = "lost", detail = "deadline" })
		helpers.assert_eq(refused, 0)
	end)

	helpers.it("is offered no more once the child has left", function()
		local result, refused = refused_writes("while [ ! -e 'DIR/full' ]; do sleep 0.01; done; exit 3", RUN)
		helpers.assert_eq({ result.status, result.exit_code }, { "refused", 3 })
		helpers.assert_eq(refused, 0)
	end)
end)

helpers.describe("sqlite child: what a leaving child left in its diagnostics", function()
	helpers.it("is read without waiting for more, though another process holds them open", function()
		local calls = {}
		Kernel.with(calls, function(child, dir, db)
			local ended, waits = false, 0
			calls.read = function(real, ...)
				local count = real(...)
				if count == 0 then ended = true end
				return count
			end
			calls.poll = function(real, fds, count, timeout)
				-- A wait on a closed pipe is for the child itself to leave.
				if ended and fds[0].fd >= 0 and timeout ~= 0 then waits = waits + 1 end
				return real(fds, count, timeout)
			end
			local program = Host.stand_in(dir, "leaves", "while [ -d '" .. dir .. "' ]; do sleep 0.1; done >/dev/null </dev/null &"
				.. " echo gone >&2; exit 3")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq(result, { status = "refused", exit_code = 3, stderr = "gone\n" })
			helpers.assert_true(ended, "the end of the output was read")
			helpers.assert_eq(waits, 0)
		end)
	end)

	helpers.it("is given up when the pipe announces bytes and gives none", function()
		local calls = {}
		Kernel.with(calls, function(child, dir, db)
			local ended, refused, seen_dead = false, 0, false
			calls.poll = function(real, ...)
				-- Everything the child will ever say is in its pipes before the first look.
				if not seen_dead then
					local pid = child.pid()
					wait_until(function() return not Host.alive(pid) end, "the child to leave")
					seen_dead = true
				end
				return real(...)
			end
			calls.read = function(real, ...)
				if ended and refused < FEW_CALLS then
					refused = refused + 1
					return -1, Kernel.EAGAIN
				end
				local count = real(...)
				if count == 0 then ended = true end
				return count
			end
			local program = Host.stand_in(dir, "leaves", "printf '%01000d' 0 >&2; exit 3")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.exit_code }, { "refused", 3 })
			helpers.assert_eq(refused, 1, "it asked again and again")
		end, 7)
	end)
end)

helpers.describe("sqlite child: how one ends", function()
	helpers.it("lets a child that closed its output finish what it was doing", function()
		Host.with_child(function(child, dir, db)
			local program = Host.stand_in(dir, "finishes", "exec >&-; sleep 0.3; : > '" .. dir .. "/finished'; exit 3")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq(result, { status = "refused", exit_code = 3, stderr = "" })
			helpers.assert_true(exists(dir .. "/finished"), "it was killed half way")
		end)
	end)

	helpers.it("ends at the deadline a child that closed its output and stays", function()
		Host.with_child(function(child, dir, db)
			local program = Host.stand_in(dir, "stays", "exec >&-; sleep 3; : > '" .. dir .. "/stayed'")
			local result
			local lines = Store.logged(function() result = child.run(program, db, "SELECT 1;", 300) end)
			helpers.assert_eq(result, { status = "lost", detail = "deadline" }, "nobody knows what became of the script")
			helpers.assert_eq(exists(dir .. "/stayed"), false, "the daemon waited for it")
			helpers.assert_nil(child.pid())
			helpers.assert_eq(Store.count(lines, "error", "missed its 300 ms deadline"), 1)
		end)
	end)
end)

helpers.describe("sqlite child: how one that misbehaves is ended", function()
	-- What the stand-ins below would still do if they were left to end by themselves.
	local AFTERWARDS = " esac; done; sleep 1; : > 'DIR/afterwards'"

	helpers.it("stops at once a child that spoke between two calls", function()
		Host.with_child(function(child, dir, db)
			local body = Host.ANSWER_TOKENS .. 'echo "${line#.print }"; while [ ! -e "DIR/go" ]; do sleep 0.01; done;'
				.. ' echo late; : > "DIR/said";;' .. AFTERWARDS
			helpers.assert_eq(child.run(Host.stand_in(dir, "late", (body:gsub("DIR", dir))), db, "SELECT 1;", RUN).status, "ok")
			local pid = child.pid()
			touch(dir .. "/go")
			wait_until(function() return exists(dir .. "/said") end, "the late word")
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 2;", RUN).output, "2\n")
			helpers.assert_true(Host.reaped(pid))
			helpers.assert_eq(exists(dir .. "/afterwards"), false, "it went on")
		end)
	end)

	helpers.it("stops at once a child that says more than its answer", function()
		Kernel.with({}, function(child, dir, db)
			local body = Host.ANSWER_TOKENS .. 'printf "%s\\nextra\\n" "${line#.print }";;' .. AFTERWARDS
			local result = child.run(Host.stand_in(dir, "chatty", (body:gsub("DIR", dir))), db, "SELECT 1;", RUN)
			helpers.assert_eq(result, { status = "lost", detail = "out of frame" })
			helpers.assert_eq(exists(dir .. "/afterwards"), false, "it went on")
		end, ONE_ANSWER)
	end)

	helpers.it("listens to the child it waits for, to know at once that it left", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			local uv = require("luv")
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local output = assert(uv.fs_readlink("/proc/" .. child.pid() .. "/fd/1"))
			local first, listened = true, {}
			calls.waitpid = function(real, ...)
				if first then first = false return 0 end
				return real(...)
			end
			calls.poll = function(real, fds, count, timeout)
				if timeout ~= 0 then listened[uv.fs_readlink("/proc/self/fd/" .. fds[0].fd) or "nothing"] = true end
				return real(fds, count, timeout)
			end
			helpers.assert_eq(child.close(RUN), true)
			helpers.assert_eq(listened, { [output] = true })
		end)
	end)

	helpers.it("waits for a child that stays as long as it was asked to, and no longer", function()
		local calls = {}
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "stays", Host.ANSWER_TOKENS
				.. 'echo "${line#.print }";; esac; done; exec sleep 30')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local elapsed_ms = 0
			calls.clock_gettime = function(_, _, spec)
				spec[0], spec[1] = 0, elapsed_ms * 1e6
				return 0
			end
			calls.poll = function(real, fds, count, timeout)
				if timeout == 0 then return real(fds, count, timeout) end
				elapsed_ms = elapsed_ms + timeout
				return 0
			end
			helpers.assert_eq(child.close(20), true)
			helpers.assert_eq(elapsed_ms, 20)
		end)
	end)
end)
