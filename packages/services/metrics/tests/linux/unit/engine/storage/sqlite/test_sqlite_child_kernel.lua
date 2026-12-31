--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_child_kernel.lua

--- ==============================================================================
--- MODULE: The Persistent sqlite3 Child When The Kernel Interrupts Or Refuses
--- DESCRIPTION:
--- A signal that lands on a system call, a pipe that takes or gives one byte, a
--- read or a poll that fails for good, and a clock at the edge of the deadline.
--- A real sqlite3 answers: what is judged is whether its answer is still
--- complete, and whether a call that cannot answer still ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Host = require("tests.support.metrics.engine.storage.child_host")
local Kernel = require("tests.support.metrics.engine.storage.child_kernel")
local Store = require("tests.support.metrics.engine.storage.real_store")

if not rawget(_G, "jit") then return end

local RUN = Host.RUN
-- A child that is waited for costs a handful of polls; one spun on, thousands.
local FEW_CALLS = 60

helpers.describe("sqlite child: a call a signal interrupts", function()
	for _, case in ipairs({
		{ "a wait for the pipes", "poll", { Kernel.EINTR, Kernel.EINTR } },
		{ "a read", "read", { Kernel.EINTR, Kernel.EINTR } },
		{ "a read of a pipe that was not ready after all", "read", { Kernel.EAGAIN, Kernel.EAGAIN } },
		{ "a write", "send", { Kernel.EINTR, Kernel.EINTR } },
		{ "a write to a socket that was full after all", "send", { Kernel.EAGAIN, Kernel.EAGAIN } },
	}) do
		helpers.it("is made again: " .. case[1], function()
			local stand_in, left = Kernel.refused_first(unpack(case[3]))
			Kernel.with({ [case[2]] = stand_in }, function(child, _, db)
				local result = child.run("sqlite3", db, "SELECT 'kept';", RUN)
				helpers.assert_eq(result, { status = "ok", output = "kept\n", stderr = "" })
				helpers.assert_eq(left(), 0, "the refusals were met")
			end)
		end)
	end

	helpers.it("is made again: the wait for a child that ended", function()
		local stand_in, left = Kernel.refused_first(Kernel.EINTR, Kernel.EINTR)
		Kernel.with({ waitpid = stand_in }, function(child, dir, db)
			local program = Host.stand_in(dir, "quits", "exit 3")
			local result = child.run(program, db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.exit_code }, { "refused", 3 })
			helpers.assert_eq(left(), 0)
		end)
	end)

	helpers.it("is made again: the wait for a child asked to end", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local pid = child.pid()
			calls.waitpid = Kernel.refused_first(Kernel.EINTR)
			local lines = Store.logged(function() helpers.assert_eq(child.close(RUN), true) end)
			helpers.assert_eq(Store.count(lines, "warn", ""), 0, "it was killed for a signal the daemon got")
			helpers.assert_true(Host.reaped(pid))
		end)
	end)

	helpers.it("is made again: the wait for a child it had to kill", function()
		local stand_in, left = Kernel.refused_first(Kernel.EINTR, Kernel.EINTR)
		Kernel.with({ waitpid = stand_in }, function(child, dir, db)
			local result = child.run(Host.stand_in(dir, "sleeps", "exec sleep 30"), db, "SELECT 1;", 300)
			helpers.assert_eq({ result.status, result.detail }, { "lost", "deadline" })
			helpers.assert_eq(left(), 0, "the killed child was left as a zombie")
		end)
	end)

	helpers.it("does not make a frame look closed when nothing was there to read", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local pid, announced = child.pid(), false
			calls.poll = function(real, fds, count, timeout)
				if announced then return real(fds, count, timeout) end
				announced = true
				return 1
			end
			calls.read = Kernel.refused_first(Kernel.EAGAIN)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 2;", RUN).output, "2\n")
			helpers.assert_eq(child.pid(), pid, "a healthy child was replaced")
		end)
	end)
end)

helpers.describe("sqlite child: a pipe that takes and gives one byte at a time", function()
	helpers.it("still sends the whole script and returns the whole answer", function()
		local function one_byte(real, fd, buffer, _, flags)
			local wrote = real(fd, buffer, 1, flags)
			return wrote, 0
		end
		Kernel.with({ send = one_byte }, function(child, _, db)
			local result = child.run("sqlite3", db, ".system echo warned >&2\nSELECT 'one', 'two';", RUN)
			helpers.assert_eq(result, { status = "ok", output = "one|two\n", stderr = "warned\n" })
		end, 1)
	end)
end)

helpers.describe("sqlite child: a call that fails for good", function()
	helpers.it("sees the end of the output whatever an earlier refusal left behind", function()
		-- A read that succeeds leaves the last error number as it was.
		Kernel.with({ read = function(real, ...) return real(...), Kernel.EAGAIN end }, function(child, dir, db)
			local result = child.run(Host.stand_in(dir, "quits", "exit 3"), db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.exit_code }, { "refused", 3 })
		end)
	end)

	helpers.it("returns every diagnostic of a child that left before its whole script was sent", function()
		Kernel.with({}, function(child, dir, db)
			-- Its own child keeps the diagnostics open as long as the folder exists:
			-- waiting for their end would last until the deadline.
			local program = Host.stand_in(dir, "leaves", "while [ -d '" .. dir .. "' ]; do sleep 0.1; done >/dev/null </dev/null &"
				.. " printf '%05000d' 0 >&2; exit 3")
			local result = child.run(program, db, string.rep("x", 4000000), RUN)
			helpers.assert_eq(result, { status = "refused", exit_code = 3, stderr = string.rep("0", 5000) })
		end, 7)
	end)

	helpers.it("ends the exchange when the answer cannot be read", function()
		Kernel.with({ read = function() return -1, Kernel.EIO end }, function(child, _, db)
			local result = child.run("sqlite3", db, "SELECT 1;", RUN)
			helpers.assert_eq({ result.status, result.output, result.stderr }, { "refused", nil, "" })
			helpers.assert_nil(child.pid())
		end)
	end)

	helpers.it("calls the outcome unknown when it can no longer wait for the child", function()
		local calls = {}
		local waits, asked = Kernel.waits()
		calls.poll = function() calls.poll = waits return -1, Kernel.ENOMEM end
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "sleeps", "exec sleep 30")
			local result = child.run(program, db, "SELECT 1;", 300)
			helpers.assert_eq({ result.status, result.detail }, { "lost", "deadline" })
			helpers.assert_eq(asked(), {}, "it waited again")
			helpers.assert_nil(child.pid())
		end)
	end)
end)

helpers.describe("sqlite child: the end of a child, whoever noticed it", function()
	helpers.it("calls the outcome unknown at the deadline even when the child itself has left", function()
		Kernel.with({}, function(child, dir, db)
			-- Its own child holds the output open, so its end is never announced.
			local program = Host.stand_in(dir, "leaves", "while [ -d '" .. dir .. "' ]; do sleep 0.1; done & exit 3")
			local result = child.run(program, db, "SELECT 1;", 500)
			helpers.assert_eq(result, { status = "lost", detail = "deadline" })
			helpers.assert_nil(child.pid())
		end)
	end)

	helpers.it("waits once for a child it killed, whatever an earlier refusal left behind", function()
		local waits = 0
		-- A wait that succeeds leaves the last error number as it was.
		Kernel.with({ waitpid = function(real, ...)
			waits = waits + 1
			assert(waits == 1, "it waited again for a child already reaped")
			return real(...), Kernel.EINTR
		end }, function(child, dir, db)
			local result = child.run(Host.stand_in(dir, "sleeps", "exec sleep 30"), db, "SELECT 1;", 300)
			helpers.assert_eq({ result.status, waits }, { "lost", 1 })
		end)
	end)

	helpers.it("reports a refusal without a code when another wait took the child's end", function()
		Kernel.with({ waitpid = Kernel.refused_first(10) }, function(child, dir, db) -- ECHILD
			local result = child.run(Host.stand_in(dir, "quits", "exit 3"), db, "SELECT 1;", RUN)
			helpers.assert_eq(result, { status = "refused", stderr = "" })
			helpers.assert_nil(child.pid())
		end)
	end)

	helpers.it("signals nobody once the child was waited for", function()
		local calls, signals = {}, {}
		-- Recorded, never sent: a signal to pid -1 would end every process of the user.
		calls.kill = function(_, ...) signals[#signals + 1] = { ... }; return 0 end
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "quits", "exit 3")
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "refused")
			helpers.assert_nil(child.pid())
			helpers.assert_eq(signals, {})
		end)
	end)

	helpers.it("kills at once, on closing, a child the kernel no longer lets it wait for", function()
		local calls = {}
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "stays", Host.ANSWER_TOKENS
				.. 'echo "${line#.print }";; esac; done; exec sleep 5')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local pid, killed = child.pid(), {}
			calls.kill = function(real, ...)
				killed[#killed + 1] = { ... }
				return real(...)
			end
			calls.waitpid = Kernel.refused_first(10) -- ECHILD
			local asked
			calls.poll, asked = Kernel.waits()
			helpers.assert_eq(child.close(300), true)
			helpers.assert_eq(asked(), {}, "it waited for that child")
			helpers.assert_eq(killed, { { pid, 9 } }, "it was left to end when it liked")
			helpers.assert_nil(child.pid())
			helpers.assert_true(Host.reaped(pid))
		end)
	end)
end)

helpers.describe("sqlite child: waiting costs the daemon nothing", function()
	--- Runs one exchange with a stand-in and returns its result and the polls it took.
	local function polls_of(calls, body, script, deadline)
		local result, made
		calls.poll, made = Kernel.counted()
		Kernel.with(calls, function(child, dir, db)
			result = child.run(Host.stand_in(dir, "program", body), db, script, deadline)
		end)
		return result, made()
	end

	helpers.it("for a slow statement once its script is sent", function()
		local result, polls = polls_of({}, Host.ANSWER_TOKENS .. 'sleep 0.2; echo "${line#.print }";; esac; done', "SELECT 1;", RUN)
		helpers.assert_eq(result.status, "ok")
		helpers.assert_true(polls < FEW_CALLS, polls .. " polls")
	end)

	helpers.it("for a child that closed its diagnostics", function()
		local result, polls = polls_of({}, "exec 2>&-; " .. Host.ANSWER_TOKENS
			.. 'sleep 0.2; echo "${line#.print }";; esac; done', "SELECT 1;", RUN)
		helpers.assert_eq(result, { status = "ok", output = "", stderr = "" })
		helpers.assert_true(polls < FEW_CALLS, polls .. " polls")
	end)

	helpers.it("for a child that stopped listening half way through the script", function()
		local result, polls = polls_of({}, "exec <&-; exec sleep 30", string.rep("x", 4000000), 300)
		helpers.assert_eq(result.status, "lost")
		helpers.assert_true(polls < FEW_CALLS, polls .. " polls")
	end)

	helpers.it("for a child whose socket refuses the script", function()
		local result, polls = polls_of({ send = function() return -1, Kernel.EPIPE end },
			"exec sleep 30", "SELECT 1;", 300)
		helpers.assert_eq(result.status, "lost")
		helpers.assert_true(polls < FEW_CALLS, polls .. " polls")
	end)

	helpers.it("for a child that takes a moment to leave", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local asked
			local turns = 0
			calls.poll, asked = Kernel.waits()
			calls.clock_gettime = Kernel.clock(0)
			calls.waitpid = function(real, pid, status)
				turns = turns + 1
				if turns <= 3 then return 0 end
				return real(pid, status, 0)
			end
			helpers.assert_eq(child.close(RUN), true)
			helpers.assert_eq({ turns = turns, waits = #asked() }, { turns = 4, waits = 3 })
		end)
	end)
end)

helpers.describe("sqlite child: the edge of the deadline", function()
	local MS = 1e6
	--- What a run answers when the clock reads these instants after its start.
	local function outcome(deadline, ...)
		local result
		Kernel.with({ clock_gettime = Kernel.clock(0, ...) }, function(child, _, db)
			result = child.run("sqlite3", db, "SELECT 1;", deadline)
		end)
		return result.status
	end

	helpers.it("still takes an answer with a millisecond left, and none at the deadline itself", function()
		helpers.assert_eq(outcome(500, 499 * MS), "ok")
		helpers.assert_eq(outcome(500, 500 * MS), "lost")
	end)

	helpers.it("leaves a child that ended its output only the rest of the deadline", function()
		-- Each look at the clock costs a fifth of the deadline.
		local looks = 0
		Kernel.with({ clock_gettime = function(_, _, spec)
			spec[0], spec[1] = math.floor(looks / 10), looks % 10 * 100 * MS
			looks = looks + 1
			return 0
		end }, function(child, dir, db)
			local result = child.run(Host.stand_in(dir, "lingers", "exec >&-; exec sleep 5"), db, "SELECT 1;", 500)
			helpers.assert_eq({ result.status, result.detail }, { "lost", "deadline" })
			helpers.assert_true(looks <= 7, "it was ended at the look number " .. looks)
		end)
	end)

	helpers.it("counts whole seconds and their fraction to the nanosecond", function()
		helpers.assert_eq(outcome(1000500, 1000 * 1000 * MS), "ok")
		helpers.assert_eq(outcome(999.9995, 999999999), "lost")
	end)

	helpers.it("never asks the kernel to wait past the deadline", function()
		local longest = 0
		Kernel.with({ clock_gettime = Kernel.clock(0, 0.5 * MS), poll = function(real, fds, count, timeout)
			longest = math.max(longest, timeout)
			return real(fds, count, timeout)
		end }, function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", 1).status, "ok")
			helpers.assert_eq(longest, 1)
		end)
	end)

	helpers.it("gives a child one second to leave when the caller names no wait", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			for _, case in ipairs({ { 1000 * MS, 1 }, { 999 * MS, 0 } }) do
				calls.clock_gettime = nil
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				calls.clock_gettime = Kernel.clock(0, case[1])
				-- However fast it leaves, the first look finds it there.
				calls.waitpid = function() calls.waitpid = nil return 0 end
				local lines = Store.logged(function() helpers.assert_eq(child.close(), true) end)
				helpers.assert_eq(Store.count(lines, "warn", "it was killed"), case[2])
			end
		end)
	end)
end)
