--- tests/unit/platform/focus/atspi/watch/test_worker_process.lua

--- ==============================================================================
--- MODULE: Resident Focus Worker Process Tests
--- DESCRIPTION:
--- The worker as a process: what it binds before it says anything, the frames it
--- starts with, each refusal that must stop it, and what it gives back when its
--- loop ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Process = require("tests.support.platform.atspi_watch.worker")
local Timings = require("core.timing.engine.timings")

local PROBE_MS = Timings.ms("privacy", "atspi_probe_timeout_ms")
local EVENTS, CONTROL = "/private/events", "/private/control"

--- Runs a prepared process and requires that it refused, naming its cause.
local function assert_refused(world, cause, script)
	local completed, failure = world.run(script)
	helpers.assert_nil(completed, cause .. " must stop the worker")
	helpers.assert_true(type(failure) == "string" and failure:find(cause, 1, true) ~= nil,
		"the refusal names its cause (" .. cause .. "): " .. tostring(failure))
end

helpers.describe("resident focus worker: its start", function()
	helpers.it("says that nothing is known, then that it is ready, then the focused field", function()
		local world = Process.new()
		helpers.assert_eq(world.run(), true, "a loop that ends by itself is a completed run")
		helpers.assert_eq(world.kinds(), { "unknown", "ready", "snapshot" })
		for index, frame in ipairs(world.frames) do
			helpers.assert_eq(frame.sequence, index, "every frame counts one more than the last")
			helpers.assert_eq(frame.request, 0, "no request was made yet")
			helpers.assert_eq(frame.at_ms, 1000, "a frame carries the time it was written")
		end
		local snapshot = world.last()
		helpers.assert_eq({ snapshot.role, snapshot.active_scope, snapshot.bus, snapshot.path }, { 61, true, ":1.7", "/field/one" })
		helpers.assert_nil(snapshot.selected, "no selection was asked for")
		helpers.assert_eq(world.frames[2].accessibility, "enabled")
		helpers.assert_eq(world.frames[2].session_signals, true)
		helpers.assert_nil(world.frames[1].session_signals, "only the ready frame describes the session")
		helpers.assert_nil(snapshot.accessibility)
	end)

	helpers.it("binds its life to the daemon and runs its callbacks interpreted", function()
		local world = Process.new()
		world.run()
		helpers.assert_eq(world.death_signal, 9, "the kernel kills the worker when the daemon dies")
		helpers.assert_eq(world.interpreted, true, "libatspi calls back into Lua from inside a native call")
		helpers.assert_eq(world.atspi_timeouts, { PROBE_MS, PROBE_MS }, "no application may hold a call longer")
		for _, timeout_ms in ipairs(world.bus.timeouts) do helpers.assert_eq(timeout_ms, PROBE_MS) end
	end)

	helpers.it("opens each private pipe one way, and never hands it to a child", function()
		local world = Process.new()
		world.run()
		helpers.assert_eq(world.opened[EVENTS], { access = "write", cloexec = true, unknown = 0 })
		helpers.assert_eq(world.opened[CONTROL], { access = "read", cloexec = true, nonblock = true, unknown = 0 })
	end)

	helpers.it("accepts the descriptor 0 a closed standard input leaves free", function()
		for _, path in ipairs({ EVENTS, CONTROL }) do
			local world = Process.new()
			world.descriptors[path] = 0
			helpers.assert_eq(world.run(), true, path)
			helpers.assert_eq(world.owed(), {}, path)
		end
	end)

	helpers.it("reports lock and sleep signals it could not watch, and starts all the same", function()
		for _, answer in ipairs({ false, "broken" }) do
			local world = Process.new()
			world.session_signals = answer
			helpers.assert_eq(world.run(), true)
			helpers.assert_eq(world.frames[2].session_signals, false, tostring(answer))
		end
	end)

	helpers.it("reports the accessibility switch it found, and starts without it", function()
		for _, case in ipairs({
			{ "enabled_now", function(world) world.bus.enabled = false end },
			{ "unavailable", function(world) world.bus.absent = true end },
			{ "unavailable", function(world) world.libraries["libgio-2.0.so.0"].g_bus_get_sync = function() error("broken GIO") end end },
		}) do
			local world = Process.new()
			case[2](world)
			helpers.assert_eq(world.run(), true)
			helpers.assert_eq(world.frames[2].accessibility, case[1])
			helpers.assert_eq(world.last().kind, "snapshot", "the field is read either way")
		end
	end)

	helpers.it("forwards the lock and sleep signals as they come", function()
		local world = Process.new()
		world.run(function() world.leave_session(); world.leave_session() end)
		helpers.assert_eq(world.kinds(3), { "session_left", "session_left" })
	end)
end)

helpers.describe("resident focus worker: refusals that stop it", function()
	helpers.it("does not start when its life or its pipes are not its own", function()
		for _, case in ipairs({
			{ "lifetime", function(world) world.answers.prctl = -1 end },
			{ "parent already exited", function(world) world.parent = 1 end },
			{ "focus pipe", function(world) world.descriptors[EVENTS] = -1 end },
			{ "request pipe", function(world) world.descriptors[CONTROL] = -1 end },
		}) do
			local world = Process.new()
			case[2](world)
			assert_refused(world, case[1])
			helpers.assert_eq(world.frames, {}, case[1] .. ": nothing was said")
		end
	end)

	helpers.it("gives everything back when a native start step is refused", function()
		for _, case in ipairs({
			{ "pipe write", function(world) world.write_result = 3 end },
			{ "listener initialization", function(world) world.answers.atspi_init = 2 end },
			{ "listener allocation", function(world) world.answers.listener = false end },
			{ "request watch", function(world) world.answers.g_unix_fd_add = 0 end },
			{ "caret refresh", function(world) world.answers.g_idle_add = 0 end },
			{ "timer", function(world) world.answers.g_timeout_add = 0 end },
		}) do
			local world = Process.new()
			case[2](world)
			assert_refused(world, case[1])
			helpers.assert_eq(world.kinds()[4], nil, case[1] .. ": no loop ran")
			helpers.assert_eq(world.owed(), {}, case[1])
			helpers.assert_eq(world.exits, 1, case[1])
		end
	end)

	helpers.it("never says it is ready without a main loop", function()
		local world = Process.new()
		world.answers.main_loop = false
		assert_refused(world, "main loop")
		helpers.assert_eq(world.kinds(), { "unknown" })
		helpers.assert_eq(world.owed(), {})
	end)

	helpers.it("needs every event it listens to", function()
		for _, kind in ipairs(require("platform.focus.atspi_focus_watch_worker").EVENT_TYPES) do
			for _, how in ipairs({ "silent", "with an error", "only" }) do
				local world = Process.new()
				world.refused_event, world.refusal_error = kind, how ~= "silent" and how
				assert_refused(world, "subscription")
				helpers.assert_eq(world.kinds(), { "unknown" }, kind .. " refused " .. how)
				helpers.assert_eq(world.owed(), {}, kind .. " refused " .. how)
			end
		end
	end)

	helpers.it("passes the first native failure on as it was", function()
		local world = Process.new()
		world.scan_error = "injected scan failure"
		local completed, failure = world.run()
		helpers.assert_nil(completed)
		helpers.assert_eq(failure, "injected scan failure")
		helpers.assert_eq(world.owed(), {})
	end)
end)

helpers.describe("resident focus worker: its end", function()
	local function busy_end(world)
		world.advance(1)
		world.event("window:activate", world.desktop.window)
		world.event("object:text-caret-moved", world.desktop.field)
		world.a11y_bus = nil
		world.advance(Process.HEARTBEAT_MS)
	end

	helpers.it("gives back every native reference, whatever was still scheduled", function()
		for name, script in pairs({
			quiet = function(world) world.advance(1) end,
			pending_reads = function(world)
				world.event("window:activate", world.desktop.window)
				world.event("object:text-caret-moved", world.desktop.field)
			end,
			lost_bus = busy_end,
			listener_errors = function(world) world.deregister_error = true end,
			no_field = function(world) world.desktop.focused = nil; world.event("window:activate"); world.advance(1) end,
		}) do
			local world = Process.new()
			world.run(script)
			helpers.assert_eq(world.owed(), {}, name)
			helpers.assert_eq(world.exits, 1, name)
		end
	end)

	helpers.it("stops without authority when the daemon, the bus or the pipe is gone", function()
		for name, lose in pairs({
			daemon = function(world) world.parent = 1 end,
			bus = function(world) world.a11y_bus = nil end,
			connection = function(world) world.a11y_bus.connected = 0 end,
			pipe = function(world) world.write_result = -1 end,
		}) do
			local world = Process.new()
			world.desktop.field.caret = nil
			local completed, failure = world.run(function()
				lose(world)
				world.advance(Process.HEARTBEAT_MS)
				helpers.assert_eq(world.loop.quits, 1, name .. " lost: the loop ends at the next heartbeat")
			end)
			helpers.assert_eq(completed, false, name .. " lost: the run did not complete")
			helpers.assert_nil(failure)
			helpers.assert_eq(world.last().kind, "snapshot", name .. " lost: nothing more is said")
			helpers.assert_eq(world.owed(), {}, name)
		end
	end)

	helpers.it("reports a pipe that does not close", function()
		for path, cause in pairs({ [EVENTS] = "focus pipe", [CONTROL] = "request pipe" }) do
			local world = Process.new()
			world.close_refused = path
			assert_refused(world, cause)
		end
	end)
end)
