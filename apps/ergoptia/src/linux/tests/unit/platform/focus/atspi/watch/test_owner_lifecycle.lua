--- tests/unit/platform/focus/atspi/watch/test_owner_lifecycle.lua

--- ==============================================================================
--- MODULE: Focus Watch Owner Lifecycle Tests
--- DESCRIPTION:
--- Starting one worker, refusing a second, starting afresh after the first one
--- settled, and leaving the session's accessibility switch as it was found.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")
local Scope = require("tests.support.platform.atspi_watch.scope")
local Timings = require("core.timing.engine.timings")

local LEASE_MS = Timings.ms("privacy", "atspi_probe_timeout_ms")
local SLEEP_MS = Timings.ms("privacy", "focus_pump_sleep_ms")

helpers.describe("focus watch owner: starting its worker", function()
	helpers.it("starts one bounded child in the driver's folder", function()
		local state = Owner.new()
		helpers.assert_eq(state.watch.start(), true)
		helpers.assert_eq(state.spawns, { {
			executable = "/bin/interpreter", arguments = { "worker.lua", "/private/events" },
			options = { owner = "accessibility-focus-watch", capture_tail = true,
				max_output_bytes = require("ai.engine.policy.process_limits").defaults().max_output_bytes,
				cwd = require("core.fs.engine.paths").driver_root() },
		} })
		helpers.assert_eq(state.watch.start(), false, "a running watcher starts no second worker")
		helpers.assert_eq(#state.spawns, 1)
	end)

	helpers.it("refuses a start it cannot complete, and gives the pipe back", function()
		for name, prepare in pairs({
			["no pipe"] = function(state) state.pipeless = true end,
			["a pipe of another kind"] = function(state) state.pipe_kind = "pipe" end,
			["a pipe that failed"] = function(state) state.transport_error = "refused" end,
			["no interpreter"] = function(state) state.commandless = true end,
			["no process"] = function(state) state.spawn_error = true end,
			["an unstarted process"] = function(state) state.started, state.settled = false, true end,
			["a process that ended at once"] = function(state) state.exits_at_once = true end,
		}) do
			local state = Owner.new()
			prepare(state)
			local logs = state.logged(function() helpers.assert_eq(state.watch.start(), false, name) end)
			helpers.assert_eq(logs.warn, 1, name .. ": logged once")
			helpers.assert_eq(state.watch.authority(), "unavailable", name)
			helpers.assert_eq(state.watch.pump(), false, name)
			if state.settle then state.settle() end
			helpers.assert_eq(state.watch.is_settled(), true, name)
			local piped = not state.pipeless and not state.pipe_kind and 1 or 0
			helpers.assert_eq({ state.closes, state.cleanups }, { piped, piped }, name)
		end
	end)

	helpers.it("ends when its worker does", function()
		local state = Owner.new()
		state.listen()
		state.open()
		local logs = state.logged(function() state.exit(); state.exit() end)
		helpers.assert_eq(logs.warn, 1)
		helpers.assert_nil(state.watch.snapshot())
		helpers.assert_eq(#state.changes, 2, "the listener lost its field")
		helpers.assert_eq(state.watch.is_settled(), false, "its process has not settled")
		helpers.assert_eq(state.closes, 0, "nor is its pipe closed under it")
		state.settle()
		helpers.assert_eq({ state.closes, state.watch.is_settled() }, { 1, true }, "settling closes the pipe by itself")
	end)
end)

helpers.describe("focus watch owner: after its worker", function()
	helpers.it("retries a pipe that did not close or whose names stayed", function()
		for _, refusal in ipairs({ "close_answer", "cleanup_answer" }) do
			local state = Owner.new()
			state.open()
			state[refusal] = nil
			state.settled = true
			helpers.assert_eq(state.watch.stop(), false, refusal)
			helpers.assert_eq(state.watch.start(), false, refusal .. ": no new worker over the old pipe")
			state[refusal] = true
			helpers.assert_eq(state.watch.is_settled(), true, refusal)
			local closes = state.closes
			helpers.assert_eq(state.watch.is_settled(), true)
			helpers.assert_eq(state.closes, closes, "a settled pipe is left alone")
		end
	end)

	helpers.it("starts afresh, with nothing of the worker before", function()
		local state = Owner.new()
		state.answer = function() state.send("absent") end
		state.open()
		state.watch.barrier()
		state.chunks[1] = "{\"unfinished"
		state.watch.pump()
		state.watch.stop()
		state.settle()
		state.sequence, state.asked, state.running, state.answer = 0, 0, true, nil
		state.now = state.now - 100
		state.pipe_status = "eof"
		helpers.assert_eq(state.watch.start(), true)
		helpers.assert_eq(state.watch.pump(), false, "its worker has not opened the pipe")
		helpers.assert_eq(state.watch.authority(), "unavailable")
		state.pipe_status = "again"
		state.send("ready")
		helpers.assert_eq(state.watch.pump(), true, "sequence, clock and buffer start again")
		helpers.assert_eq(state.watch.authority(), "unanswered", "the old answer says nothing of this worker")
		helpers.assert_nil(state.watch.barrier())
		helpers.assert_eq(state.requests[#state.requests].number, 1, "so do the requests")
	end)

	helpers.it("starts again after a failure", function()
		local state = Owner.new()
		state.open()
		state.pipe_status = "read failed"
		state.watch.pump()
		state.settle()
		helpers.assert_eq(state.watch.start(), false, "a failed watcher is stopped first")
		helpers.assert_eq(state.watch.stop(), true)
		state.sequence, state.running, state.pipe_status = 0, true, "again"
		state.open()
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
	end)

	helpers.it("refuses a worker whose private names cannot be removed", function()
		local state = Owner.new()
		state.watch.start()
		state.cleanup_answer = false
		state.send("ready")
		helpers.assert_eq(state.watch.pump(), false)
		helpers.assert_eq(state.cancels, 1)
	end)
end)

--- Loads a double of the event loop whose sleeps move the watcher's clock.
local function with_loop(state, body, on_turn)
	local loop = { turns = {}, sleeps = {} }
	function loop.run(mode)
		loop.turns[#loop.turns + 1] = mode
		if on_turn then on_turn(#loop.turns) end
	end
	function loop.sleep(duration)
		loop.sleeps[#loop.sleeps + 1] = duration
		state.now = state.now + duration
	end
	Scope.run({ modules = { luv = loop } }, body)
	return loop
end

helpers.describe("focus watch owner: waiting for its worker at startup", function()
	helpers.it("turns the event loop until the worker is ready", function()
		local state = Owner.new()
		state.watch.start()
		local loop = with_loop(state, function() helpers.assert_eq(state.watch.wait_ready(), true) end,
			function(turn) if turn == 3 then state.send("ready") end end)
		helpers.assert_eq(loop.turns, { "nowait", "nowait", "nowait" })
		helpers.assert_eq(loop.sleeps, { SLEEP_MS, SLEEP_MS }, "a short sleep between two looks")
	end)

	helpers.it("gives up after one lease, without ending the worker", function()
		local state = Owner.new()
		state.watch.start()
		local loop = with_loop(state, function() helpers.assert_eq(state.watch.wait_ready(), false) end)
		helpers.assert_eq(#loop.turns, LEASE_MS / SLEEP_MS + 1, "the last look is at the deadline itself")
		helpers.assert_eq(state.cancels, 0)
	end)

	helpers.it("does not wait for a worker that failed, was never started or has no event loop", function()
		local state = Owner.new()
		local loop = with_loop(state, function() helpers.assert_eq(state.watch.wait_ready(), false, "never started") end)
		helpers.assert_eq(loop.turns, {})
		state.watch.start()
		loop = with_loop(state, function() helpers.assert_eq(state.watch.wait_ready(), false, "failed") end,
			function() state.running = false end)
		helpers.assert_eq({ #loop.turns, #loop.sleeps }, { 1, 0 })
		local lone = Owner.new()
		lone.watch.start()
		lone.send("ready")
		local searchers = { function() return "no luv" end }
		Scope.run({ modules = { luv = false }, fields = { { package, package.loaders and "loaders" or "searchers", searchers },
			{ package.preload, "luv", nil } } }, function()
			helpers.assert_eq(lone.watch.wait_ready(), false, "no event loop")
		end)
	end)
end)

helpers.describe("focus watch owner: the session's accessibility switch", function()
	helpers.it("remembers and reports the switch its worker found", function()
		for found, logged in pairs({ enabled = {}, enabled_now = { info = 1 }, unavailable = { warn = 1 } }) do
			local state = Owner.new()
			helpers.assert_nil(state.watch.accessibility(), "unknown before a worker is ready")
			local logs = state.logged(function() state.open({ accessibility = found, session_signals = true }) end)
			helpers.assert_eq(state.watch.accessibility(), found)
			helpers.assert_eq({ logs.info, logs.warn }, { logged.info or 0, logged.warn or 0 }, found)
		end
		local state = Owner.new()
		helpers.assert_eq(state.logged(function() state.open({ session_signals = false }) end).warn, 1, "no lock signal: said")
		state = Owner.new()
		helpers.assert_eq(state.logged(function() state.open() end).warn, 0)
	end)

	helpers.it("turns back off only what its worker turned on, once, and says how it went", function()
		for name, case in pairs({
			restored = { prepare = function() end, success = 1, warn = 0 },
			refused = { prepare = function(state) state.restore = { false, "refused" } end, success = 0, warn = 1 },
			unexplained = { prepare = function(state) state.restore = {} end, success = 0, warn = 1 },
			broken = { prepare = function(state) state.restore_error = true end, success = 0, warn = 1 },
		}) do
			local state = Owner.new()
			case.prepare(state)
			state.open({ accessibility = "enabled_now" })
			state.settled = true
			local logs = state.logged(function()
				helpers.assert_eq({ state.watch.stop(), state.watch.stop() }, { true, true }, name .. ": the shutdown goes on")
			end)
			helpers.assert_eq(state.restores, 1, name)
			helpers.assert_eq({ logs.success, logs.warn }, { case.success, case.warn }, name)
		end
	end)

	helpers.it("gives nothing back for a second worker that found the switch on", function()
		local state = Owner.new()
		state.open({ accessibility = "enabled_now" })
		state.exit()
		state.settle()
		state.watch.stop()
		helpers.assert_eq(state.restores, 1)
		state.sequence, state.running = 0, true
		state.open({ accessibility = "enabled" })
		state.watch.stop()
		helpers.assert_eq(state.restores, 1, "that switch was on already")
	end)

	helpers.it("uses the session's own switch unless told otherwise", function()
		local restored = 0
		Scope.run({ modules = { ["platform.focus.atspi_switch"] = { restore = function() restored = restored + 1; return true end } } },
			function()
				local state = Owner.new({ restore_accessibility = false })
				state.open({ accessibility = "enabled_now" })
				state.watch.stop()
			end)
		helpers.assert_eq(restored, 1)
	end)
end)

helpers.describe("focus watch owner: stopped by its own listener", function()
	helpers.it("reads nothing more, whatever its worker had already sent", function()
		for _, told in ipairs({ "session_left", "snapshot" }) do
			local state
			state = Owner.new({ on_session_left = function() if told == "session_left" then state.watch.stop() end end })
			state.watch.on_change(function(snapshot)
				state.changes[#state.changes + 1] = snapshot or false
				if told == "snapshot" and #state.changes == 2 then state.watch.stop() end
			end)
			state.open()
			local reads, changes = state.reads, #state.changes
			-- The frame that stops it, one more in the same read, and one still in the pipe.
			state.chunks[1] = (told == "snapshot" and state.line("snapshot", { path = "/field/two" })
				or state.line("session_left")) .. state.line("snapshot", { path = "/field/three" })
			state.send("snapshot", { path = "/field/four" })
			local logs = state.logged(function() helpers.assert_eq(state.watch.pump(), false, told) end)
			helpers.assert_eq(logs.warn, 0, told .. ": a stop asked for is no failure")
			helpers.assert_eq(state.reads - reads, 1, told)
			for index = changes + 1, #state.changes do
				helpers.assert_true(state.changes[index] == false or state.changes[index].path == "/field/two", told)
			end
			helpers.assert_eq(state.watch.authority(), "unavailable", told)
		end
	end)
end)
