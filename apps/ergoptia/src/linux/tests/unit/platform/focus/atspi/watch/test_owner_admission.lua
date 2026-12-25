--- tests/unit/platform/focus/atspi/watch/test_owner_admission.lua

--- ==============================================================================
--- MODULE: Focus Watch Owner Admission Tests
--- DESCRIPTION:
--- Asking the worker again and waiting for its answer: how long the daemon waits,
--- which answer it accepts, what it says of its authority, and how much output it
--- reads in one go.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")
local Timings = require("core.timing.engine.timings")

local LEASE_MS = Timings.ms("privacy", "atspi_probe_timeout_ms")
local BARRIER_MS = Timings.ms("privacy", "focus_barrier_timeout_ms")
local OUTPUT_BOUND = require("ai.engine.policy.process_limits").defaults().max_output_bytes
local FRAMES_PER_DRAIN = 128

--- An open watcher.
local function opened()
	local state = Owner.new()
	state.open()
	return state
end

--- An open watcher whose worker answers during the first wait.
local function answering(kind, fields, after)
	local state = opened()
	state.on_wait = function()
		state.on_wait = nil
		if after then state.now = after(state.now) end
		state.send(kind, fields)
	end
	return state
end

helpers.describe("focus watch owner: waiting for a fresh answer", function()
	helpers.it("asks once, sleeps until the answer and gives its field", function()
		local state = answering("snapshot", { role = 40 })
		helpers.assert_eq(state.watch.barrier().role, 40)
		helpers.assert_eq(state.requests, { { number = 1, selection = false } })
		helpers.assert_eq(state.waits, { BARRIER_MS }, "the default budget is the input path's")
		state.answer = function() state.send("snapshot") end
		helpers.assert_eq(state.watch.barrier(), Owner.FIELD)
		helpers.assert_eq(#state.waits, 1, "an answer already there is not waited for")
	end)

	helpers.it("waits as long as its caller allows, and one last millisecond", function()
		for _, budget in ipairs({ 1, 100, LEASE_MS }) do
			local state = opened()
			helpers.assert_nil(state.watch.barrier(budget))
			helpers.assert_eq(state.waits, { budget, 1 }, "the last wait catches an answer written at the deadline")
			helpers.assert_nil(state.watch.snapshot(), "an unanswered field is withdrawn")
			helpers.assert_eq(state.watch.authority(), "unanswered")
			helpers.assert_eq(state.cancels, 0, "a slow application is no broken worker")
		end
	end)

	helpers.it("sleeps whole milliseconds until a deadline that has fractions", function()
		local state = opened()
		local first = true
		state.on_wait = function()
			if first then state.now, first = state.now - BARRIER_MS + 0.5, false end
		end
		state.watch.barrier()
		helpers.assert_eq(state.waits, { BARRIER_MS, BARRIER_MS }, "19.5 ms are left: 20, never 19")
	end)

	helpers.it("refuses a budget that is no whole number of milliseconds within the lease", function()
		for _, budget in ipairs({ 0, -1, 1.5, LEASE_MS + 1, "20" }) do
			local state = opened()
			local ok, reason = pcall(state.watch.barrier, budget)
			helpers.assert_eq(ok, false, tostring(budget))
			helpers.assert_true(tostring(reason):find("budget", 1, true) ~= nil, tostring(reason))
			helpers.assert_eq(state.requests, {}, "nothing was asked")
		end
	end)
end)

helpers.describe("focus watch owner: the answer it accepts", function()
	helpers.it("accepts an answer written by the deadline, however late it is read", function()
		local start = 5000
		for written, accepted in pairs({ [start + BARRIER_MS] = true, [start + BARRIER_MS + 0.5] = false }) do
			local state = answering("snapshot", { at_ms = written }, function(now) return now + 5 end)
			helpers.assert_eq(state.watch.barrier() ~= nil, accepted, "written at " .. written)
			helpers.assert_eq(state.watch.snapshot() ~= nil, accepted)
		end
	end)

	helpers.it("accepts it for one lease after it was written", function()
		for slept, accepted in pairs({ [LEASE_MS] = true, [LEASE_MS + 0.5] = false }) do
			local state = answering("snapshot", { at_ms = 5000 }, function() return 5000 + slept end)
			helpers.assert_eq(state.watch.barrier() ~= nil, accepted, slept .. " ms old")
		end
	end)

	helpers.it("takes no answer to an earlier request", function()
		local state = opened()
		state.answer = function(number) state.send("snapshot", { request = number - 1 }) end
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_nil(state.watch.barrier())
	end)
end)

helpers.describe("focus watch owner: a worker it cannot ask", function()
	helpers.it("asks nothing before its worker is ready, or after it failed or stopped", function()
		local unstarted = Owner.new()
		helpers.assert_nil(unstarted.watch.barrier())
		helpers.assert_eq(unstarted.watch.invalidate(), false)
		local starting = Owner.new()
		starting.watch.start()
		helpers.assert_nil(starting.watch.barrier())
		helpers.assert_eq(starting.requests, {})
		local failed = opened()
		failed.running = false
		helpers.assert_nil(failed.watch.barrier())
		helpers.assert_eq(failed.watch.invalidate(), false)
		helpers.assert_eq(failed.requests, {})
		local stopped = opened()
		stopped.watch.stop()
		helpers.assert_nil(stopped.watch.barrier())
		helpers.assert_eq(stopped.watch.invalidate(), false)
		helpers.assert_eq(stopped.requests, {})
	end)

	helpers.it("ends a worker that cannot be asked", function()
		for name, ask in pairs({ barrier = function(watch) return watch.barrier() or false end,
			invalidate = function(watch) return watch.invalidate() end }) do
			local state = opened()
			state.pipe_full = true
			local logs = state.logged(function() helpers.assert_eq(ask(state.watch), false, name) end)
			helpers.assert_eq({ logs.warn, state.cancels, #state.waits }, { 1, 1, 0 }, name)
			helpers.assert_eq(state.watch.authority(), "unavailable", name)
		end
	end)

	helpers.it("stops waiting for a worker that fails, or for a watcher that was stopped", function()
		local state = opened()
		state.on_wait = function() state.pipe_status = "read failed" end
		helpers.assert_nil(state.watch.barrier(100))
		helpers.assert_eq(state.waits, { 100 })
		state = opened()
		state.on_wait = function() state.now = state.now - 50; state.watch.stop(); state.settle() end
		helpers.assert_nil(state.watch.barrier(100))
		helpers.assert_eq(state.waits, { 100 }, "50 ms were left")
	end)

	helpers.it("withdraws its field before it asks for a refresh", function()
		local state = Owner.new()
		state.listen()
		state.open()
		state.answer = function() helpers.assert_eq(#state.changes, 2, "withdrawn first") end
		helpers.assert_eq(state.watch.invalidate(), true)
		helpers.assert_eq(state.watch.invalidate(), true)
		helpers.assert_eq(state.requests, { { number = 1, selection = false }, { number = 2, selection = false } })
		helpers.assert_nil(state.watch.snapshot())
		state.send("snapshot")
		state.watch.pump()
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
	end)
end)

helpers.describe("focus watch owner: the selected length", function()
	helpers.it("asks for it by name and gives the answer's own length", function()
		local state = answering("snapshot", { selected = 4 })
		helpers.assert_eq(state.watch.selection_length(100), 4)
		helpers.assert_eq(state.requests, { { number = 1, selection = true } })
		helpers.assert_eq(state.waits, { 100 })
		state.answer = function() state.send("snapshot") end
		helpers.assert_nil(state.watch.selection_length(), "an answer without a length gives none, not the last one")
	end)

	helpers.it("gives none without a field that answered", function()
		for name, state in pairs({ silent = opened(), unknown = answering("unknown"),
			background = answering("snapshot", { selected = 4, active_scope = false }) }) do
			helpers.assert_nil(state.watch.selection_length(), name)
		end
	end)
end)

helpers.describe("focus watch owner: the authority it names", function()
	helpers.it("calls a window absent for one lease, until something else is asked", function()
		local state = answering("absent")
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_eq(state.watch.authority(), "absent")
		state.now = state.now + LEASE_MS
		helpers.assert_eq(state.watch.authority(), "absent")
		state.now = state.now + 0.5
		helpers.assert_eq(state.watch.authority(), "unanswered", "too old to tell")
		state = answering("absent")
		state.watch.barrier()
		state.watch.invalidate()
		helpers.assert_eq(state.watch.authority(), "unanswered", "the new question has no answer")
	end)

	helpers.it("is unavailable until the worker is ready and after it stopped", function()
		local state = Owner.new()
		helpers.assert_eq(state.watch.authority(), "unavailable")
		state.watch.start()
		helpers.assert_eq(state.watch.authority(), "unavailable")
		state.send("ready")
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.watch.authority(), "unanswered", "ready, no field yet")
		state.watch.stop()
		helpers.assert_eq(state.watch.authority(), "unavailable")
	end)
end)

helpers.describe("focus watch owner: how much it reads at once", function()
	helpers.it("defers what follows a full drain and withholds its field until it was read", function()
		for count, complete in pairs({ [FRAMES_PER_DRAIN - 1] = true, [FRAMES_PER_DRAIN] = false }) do
			local state = opened()
			local lines = {}
			for index = 1, count do lines[index] = state.line("heartbeat") end
			state.chunks[1] = table.concat(lines)
			helpers.assert_eq(state.watch.pump(), complete, count .. " frames")
			helpers.assert_eq(state.watch.snapshot() ~= nil, complete, count .. " frames")
			helpers.assert_eq(state.cancels, 0)
			helpers.assert_eq(state.watch.pump(), true, "the next drain finds nothing more")
		end
	end)

	helpers.it("defers a frame that comes in too many pieces", function()
		for pieces, complete in pairs({ [FRAMES_PER_DRAIN - 1] = true, [FRAMES_PER_DRAIN] = false }) do
			local state = opened()
			for index = 1, pieces do state.chunks[index] = "" end
			state.chunks[pieces] = state.line("heartbeat")
			state.reads = 0
			helpers.assert_eq(state.watch.pump(), complete, pieces .. " reads")
			helpers.assert_eq(state.reads, FRAMES_PER_DRAIN, "never more reads than one drain allows")
			helpers.assert_eq(state.cancels, 0)
		end
	end)

	helpers.it("puts a frame together across drains", function()
		local state = opened()
		local line = state.line("snapshot", { role = 40 })
		state.chunks[1] = line:sub(1, 30)
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.watch.snapshot().role, 61)
		state.chunks[1] = line:sub(31)
		state.watch.pump()
		helpers.assert_eq(state.watch.snapshot().role, 40)
	end)
end)

helpers.describe("focus watch owner: the bounds of its output", function()
	helpers.it("bounds one unfinished frame, whether it came at once or not", function()
		for extra, cancels in pairs({ [0] = 0, [1] = 1 }) do
			local state = opened()
			state.chunks[1] = ("x"):rep(OUTPUT_BOUND + extra)
			state.watch.pump()
			helpers.assert_eq(state.cancels, cancels, extra .. " bytes over")
			state = opened()
			state.chunks[1] = ("x"):rep(OUTPUT_BOUND - 10)
			state.watch.pump()
			state.chunks[1] = ("x"):rep(10 + extra)
			state.watch.pump()
			helpers.assert_eq(state.cancels, cancels, extra .. " bytes over in two drains")
		end
	end)

	helpers.it("bounds what one drain reads, even in whole frames", function()
		for extra, cancels in pairs({ [0] = 0, [1] = 1 }) do
			local state = opened()
			local left = OUTPUT_BOUND + extra
			while left > 0 do
				local size = left > 4000 and 2000 or left
				local bare = #state.line("title", { title = "" })
				state.sequence = state.sequence - 1
				-- The sequence number may gain a digit, never lose one.
				local line = state.line("title", { title = ("x"):rep(size - bare) })
				state.chunks[#state.chunks + 1] = line
				left = left - #line
			end
			helpers.assert_eq(state.watch.pump(), cancels == 0, extra .. " bytes over")
			helpers.assert_eq(state.cancels, cancels)
		end
	end)

	helpers.it("waits for the worker to open its pipe, and only then takes its end for a failure", function()
		local state = Owner.new()
		state.pipe_status = "eof"
		state.watch.start()
		helpers.assert_eq(state.watch.pump(), false)
		helpers.assert_eq(state.cancels, 0, "the worker has not opened its end yet")
		state.send("ready")
		state.watch.pump()
		helpers.assert_eq(state.cancels, 1, "it had, and closed it")
		for _, status in ipairs({ "read failed", "closed" }) do
			local broken = Owner.new()
			broken.pipe_status = status
			broken.watch.start()
			broken.watch.pump()
			helpers.assert_eq(broken.cancels, 1, status)
		end
	end)
end)
