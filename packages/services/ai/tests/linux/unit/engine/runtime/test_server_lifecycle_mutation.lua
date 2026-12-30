--- tests/unit/ai/engine/runtime/test_server_lifecycle_mutation.lua

--- ==============================================================================
--- MODULE: Local Model Server Lifecycle Boundary Cases
--- DESCRIPTION:
--- Pins spec validation, the settle-once outcomes, timer retirement and the
--- bounded stop of the shared server lifecycle over controlled ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "ai.engine.runtimes.server_lifecycle"
local previous = package.loaded[NAME]
local Lifecycle = helpers.load_module(NAME)
package.loaded[NAME] = previous

local URL = "http://127.0.0.1:3470/v1/models"





-- =============================
-- =============================
-- ======= 1/ Fake Ports =======
-- =============================
-- =============================

local function spec_of(overrides)
	local spec = {
		command = "/bin/fake", arguments = {}, base_url = "http://127.0.0.1:3470", ready_path = "/v1/models",
		ready_timeout_sec = 60, poll_interval_sec = 2, stop_grace_sec = 5,
	}
	for key, value in pairs(overrides or {}) do spec[key] = value end
	return spec
end

--- Manual process, probe and timer ports with one server built over them.
--- @param overrides table|nil Spec fields.
--- @param hooks table|nil spawn, cancel and handle overrides.
--- @return table w
local function world(overrides, hooks)
	hooks = hooks or {}
	local w = { timers = {}, probes = {}, spawns = 0, signals = {}, outcomes = {} }
	w.handle = hooks.handle or {
		terminate = function() w.signals[#w.signals + 1] = "TERM" return true end,
		kill = function() w.signals[#w.signals + 1] = "KILL" return true end,
	}
	w.spec = spec_of(overrides)
	w.server = Lifecycle.new({
		spawn = function(spec, on_exit)
			w.spawns, w.spawned_spec, w.exit = w.spawns + 1, spec, on_exit
			if hooks.spawn then return hooks.spawn(w, on_exit) end
			return w.handle
		end,
		probe = function(url, on_result) w.probes[#w.probes + 1] = { url = url, answer = on_result } end,
		after = function(seconds, fn)
			local timer = { seconds = seconds, fn = fn, cancels = 0 }
			w.timers[#w.timers + 1] = timer
			if hooks.cancel ~= nil then return hooks.cancel end
			return function() timer.cancels = timer.cancels + 1 end
		end,
	}, w.spec)
	function w.on_ready(ok, reason, detail)
		w.outcomes[#w.outcomes + 1] = { ok = ok, reason = reason, detail = detail, state = w.server.state() }
	end
	function w.start() return w.server.start(w.on_ready) end
	function w.answer(status, body) w.probes[#w.probes].answer(status, body) end
	return w
end

local function assert_outcome(w, ok, reason, detail)
	helpers.assert_eq(#w.outcomes, 1, "the start settles exactly once")
	helpers.assert_eq(w.outcomes[1].ok, ok)
	helpers.assert_eq(w.outcomes[1].reason, reason)
	helpers.assert_eq(w.outcomes[1].detail, detail)
end





-- =============================
-- =============================
-- ======= 2/ Validation =======
-- =============================
-- =============================

helpers.describe("server_lifecycle — refuses an incomplete port table or spec", function()
	local function ports()
		return { spawn = function() end, probe = function() end, after = function() end }
	end
	local function refused(p, spec, message)
		local ok, err = pcall(function()
			local server = Lifecycle.new(p, spec)
			return server
		end)
		helpers.assert_eq(ok, false, "must refuse: " .. message)
		helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, tostring(err))
		helpers.assert_true(tostring(err):find("test_server_lifecycle_mutation.lua", 1, true) ~= nil,
			"the error points at the caller: " .. tostring(err))
	end

	helpers.it("names a missing port table or port", function()
		refused(nil, spec_of(), "ports must be a table")
		for _, name in ipairs({ "spawn", "probe", "after" }) do
			local p = ports()
			p[name] = "nope"
			refused(p, spec_of(), "ports." .. name .. " is required")
		end
	end)

	helpers.it("names each malformed spec field", function()
		refused(ports(), nil, "spec must be a table")
		refused(ports(), spec_of({ command = "" }), "spec.command is required")
		refused(ports(), spec_of({ command = 1 }), "spec.command is required")
		refused(ports(), spec_of({ arguments = "-v" }), "spec.arguments is required")
		refused(ports(), spec_of({ base_url = 1 }), "spec.base_url must be an http URL")
		refused(ports(), spec_of({ base_url = "https://x" }), "spec.base_url must be an http URL")
		refused(ports(), spec_of({ base_url = "see http://x" }), "spec.base_url must be an http URL")
		refused(ports(), spec_of({ ready_path = 1 }), "spec.ready_path must start with /")
		refused(ports(), spec_of({ ready_path = "v1/" }), "spec.ready_path must start with /")
		refused(ports(), spec_of({ ready_check = true }), "spec.ready_check must be a function")
	end)

	helpers.it("requires every duration to be a finite positive number", function()
		for _, name in ipairs({ "ready_timeout_sec", "poll_interval_sec", "stop_grace_sec" }) do
			for _, value in ipairs({ 0, -1, math.huge, 0 / 0, "1" }) do
				refused(ports(), spec_of({ [name] = value }), "spec." .. name .. " must be positive")
			end
		end
	end)

	helpers.it("accepts fractional durations and names the server", function()
		local server = Lifecycle.new(ports(), spec_of({ ready_timeout_sec = 0.5, poll_interval_sec = 0.1,
			stop_grace_sec = 0.2 }))
		helpers.assert_eq(server.label, "/bin/fake")
		helpers.assert_eq(server.base_url, "http://127.0.0.1:3470")
		helpers.assert_eq(server.state(), "idle")
		helpers.assert_nil(server.failure())
		helpers.assert_eq(Lifecycle.new(ports(), spec_of({ label = "mtplx" })).label, "mtplx")
	end)

	helpers.it("publishes the state and failure names drivers compare", function()
		helpers.assert_eq(table.concat({ Lifecycle.STATE_IDLE, Lifecycle.STATE_STARTING, Lifecycle.STATE_READY,
			Lifecycle.STATE_STOPPING, Lifecycle.STATE_STOPPED, Lifecycle.STATE_FAILED }, ","),
			"idle,starting,ready,stopping,stopped,failed")
		helpers.assert_eq(table.concat({ Lifecycle.FAILURE_SPAWN, Lifecycle.FAILURE_EXITED,
			Lifecycle.FAILURE_TIMEOUT, Lifecycle.FAILURE_STOPPED }, ","), "spawn_failed,exited,timeout,stopped")
	end)
end)





-- ========================
-- ========================
-- ======= 3/ Start =======
-- ========================
-- ========================

helpers.describe("server_lifecycle — start outcomes", function()
	helpers.it("spawns the spec, arms the deadline then probes the readiness URL once", function()
		local w = world()
		helpers.assert_eq(w.start(), true)
		helpers.assert_true(w.spawned_spec == w.spec)
		helpers.assert_eq(w.server.state(), "starting")
		helpers.assert_eq(#w.timers, 1)
		helpers.assert_eq(w.timers[1].seconds, 60)
		helpers.assert_eq(#w.probes, 1)
		helpers.assert_eq(w.probes[1].url, URL)
		helpers.assert_eq(w.start(), false)
		helpers.assert_eq(w.spawns, 1)
	end)

	helpers.it("retries after the poll interval on any status but 200", function()
		local checked = 0
		local w = world({ ready_check = function() checked = checked + 1 return true end })
		w.start()
		for index, status in ipairs({ 0, 199, 201, 204, 500 }) do
			w.answer(status, "{}")
			helpers.assert_eq(#w.timers, index + 1)
			helpers.assert_eq(w.timers[index + 1].seconds, 2)
			w.timers[index + 1].fn()
			helpers.assert_eq(#w.probes, index + 1)
		end
		helpers.assert_eq(checked, 0, "a non-200 body is never checked")
		helpers.assert_eq(#w.outcomes, 0)
	end)

	helpers.it("accepts only an exact true from the ready check, given status and body", function()
		local seen, verdict = {}, nil
		local w = world({ ready_check = function(status, body)
			seen = { status, body }
			if verdict == "throw" then error("bad body") end
			return verdict
		end })
		w.start()
		for index, answer in ipairs({ "yes", "throw", false }) do
			verdict = answer
			w.answer(200, "body" .. index)
			helpers.assert_eq(seen[1], 200)
			helpers.assert_eq(seen[2], "body" .. index)
			helpers.assert_eq(#w.outcomes, 0)
			w.timers[#w.timers].fn()
		end
		verdict = true
		w.answer(200, "listing")
		assert_outcome(w, true, nil, "http://127.0.0.1:3470")
		helpers.assert_eq(w.server.state(), "ready")
	end)

	helpers.it("on ready cancels each timer once and ignores late probes and deadlines", function()
		local w = world()
		w.start()
		w.answer(0)
		w.timers[2].fn()
		w.answer(200, "{}")
		helpers.assert_eq(w.outcomes[1].state, "ready")
		helpers.assert_eq(w.timers[1].cancels, 1)
		helpers.assert_eq(w.timers[2].cancels, 1)
		w.probes[1].answer(0)
		w.answer(200, "{}")
		w.timers[1].fn()
		w.timers[2].fn()
		helpers.assert_eq(#w.outcomes, 1)
		helpers.assert_eq(#w.probes, 2)
		helpers.assert_eq(#w.timers, 2)
		helpers.assert_eq(w.server.state(), "ready")
		helpers.assert_nil(w.server.failure())
		helpers.assert_eq(#w.signals, 0)
		w.server.stop()
		w.exit(0)
		helpers.assert_eq(w.timers[1].cancels, 1, "retired timers are not canceled again")
		helpers.assert_eq(w.timers[3].cancels, 1, "the grace timer is canceled by the exit")
	end)
end)

helpers.describe("server_lifecycle — start refusals and deadline", function()
	helpers.it("survives a timer port whose cancel is absent or throws", function()
		for _, cancel in ipairs({ "handle", function() error("cancel") end }) do
			local w = world(nil, { cancel = cancel })
			w.start()
			w.answer(200, "{}")
			assert_outcome(w, true, nil, "http://127.0.0.1:3470")
		end
	end)

	helpers.it("reports a refused spawn with its error", function()
		local w = world(nil, { spawn = function() return nil, "ENOENT" end })
		helpers.assert_eq(w.start(), true)
		assert_outcome(w, false, "spawn_failed", "ENOENT")
		helpers.assert_eq(w.server.state(), "failed")
		helpers.assert_eq(w.server.failure(), "spawn_failed")
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(#w.probes, 0)
		local stopped = 0
		w.server.stop(function() stopped = stopped + 1 end)
		helpers.assert_eq(stopped, 1, "there is no process to wait for")
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_eq(#w.timers, 0)
	end)

	helpers.it("arms nothing when the process exits inside spawn", function()
		local w
		w = world(nil, { spawn = function(_, on_exit) on_exit(9) return w and w.handle or {} end })
		helpers.assert_eq(w.start(), true)
		assert_outcome(w, false, "exited", 9)
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(#w.probes, 0)
	end)

	helpers.it("fails once at the deadline and terminates the process", function()
		local w = world()
		w.start()
		w.timers[1].fn()
		assert_outcome(w, false, "timeout", 60)
		helpers.assert_eq(w.outcomes[1].state, "failed")
		helpers.assert_eq(w.server.failure(), "timeout")
		helpers.assert_eq(table.concat(w.signals, ","), "TERM")
		w.answer(200, "{}")
		w.exit(1)
		helpers.assert_eq(#w.outcomes, 1)
		helpers.assert_eq(w.server.state(), "failed")
		helpers.assert_eq(w.server.failure(), "timeout", "a later exit does not rename the failure")
	end)

	helpers.it("settles the failure even when terminate throws", function()
		local w = world(nil, { handle = { terminate = function() error("term") end, kill = function() end } })
		w.start()
		w.timers[1].fn()
		assert_outcome(w, false, "timeout", 60)
	end)

	helpers.it("an exit while starting is reported once and signals nothing", function()
		local w = world()
		w.start()
		w.exit(3)
		w.exit(4)
		assert_outcome(w, false, "exited", 3)
		helpers.assert_eq(w.server.failure(), "exited")
		helpers.assert_eq(#w.signals, 0)
		helpers.assert_eq(w.timers[1].cancels, 1)
	end)
end)

helpers.describe("server_lifecycle — ready exit and callbacks", function()
	helpers.it("a ready server that exits becomes failed, and stop is then immediate", function()
		local w = world()
		w.start()
		w.answer(200, "{}")
		w.exit(1)
		helpers.assert_eq(w.server.state(), "failed")
		helpers.assert_eq(w.server.failure(), "exited")
		helpers.assert_eq(#w.outcomes, 1)
		local stopped = 0
		w.server.stop(function() stopped = stopped + 1 end)
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_eq(#w.signals, 0)
		helpers.assert_eq(#w.timers, 1)
	end)

	helpers.it("starts without a callback", function()
		local w = world()
		helpers.assert_eq(w.server.start(), true)
		w.answer(200, "{}")
		helpers.assert_eq(w.server.state(), "ready")
	end)
end)





-- =======================
-- =======================
-- ======= 4/ Stop =======
-- =======================
-- =======================

helpers.describe("server_lifecycle — bounded stop", function()
	helpers.it("stops an idle server at once and forbids a later start", function()
		local w = world()
		local stopped = 0
		w.server.stop(function() stopped = stopped + 1 end)
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_eq(w.start(), false)
		helpers.assert_eq(w.spawns, 0)
		w.server.stop()
		helpers.assert_eq(stopped, 1, "a delivered waiter is not called again")
	end)

	helpers.it("settles a start as stopped, then terminates and waits for the exit", function()
		local w = world()
		w.start()
		local order = {}
		w.server.stop(function() order[#order + 1] = "first" end)
		assert_outcome(w, false, "stopped", nil)
		helpers.assert_eq(w.outcomes[1].state, "stopping")
		helpers.assert_eq(w.timers[1].cancels, 1)
		w.server.stop(function() order[#order + 1] = "second" end)
		w.server.stop("not a function")
		helpers.assert_eq(table.concat(w.signals, ","), "TERM")
		helpers.assert_eq(#w.timers, 2)
		helpers.assert_eq(w.timers[2].seconds, 5)
		helpers.assert_eq(#order, 0)
		w.answer(200, "{}")
		helpers.assert_eq(w.server.state(), "stopping")
		w.exit(0)
		helpers.assert_eq(table.concat(order, ","), "first,second")
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_nil(w.server.failure())
		w.timers[2].fn()
		helpers.assert_eq(table.concat(w.signals, ","), "TERM", "no kill after the exit")
	end)

	helpers.it("kills a process that outlives the grace period", function()
		local w = world()
		w.start()
		w.answer(200, "{}")
		w.server.stop()
		helpers.assert_eq(w.server.state(), "stopping")
		w.timers[#w.timers].fn()
		helpers.assert_eq(table.concat(w.signals, ","), "TERM,KILL")
	end)

	helpers.it("a failed server still alive is terminated again and awaited", function()
		local w = world()
		w.start()
		w.timers[1].fn()
		local stopped = 0
		w.server.stop(function() stopped = stopped + 1 end)
		helpers.assert_eq(w.server.state(), "stopping")
		helpers.assert_eq(table.concat(w.signals, ","), "TERM,TERM")
		helpers.assert_eq(stopped, 0)
		w.exit(0)
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(#w.outcomes, 1)
	end)

	helpers.it("sends no signal when the process exits during the stopped outcome", function()
		local w = world()
		local stopped = 0
		w.server.start(function() w.exit(0) end)
		w.server.stop(function() stopped = stopped + 1 end)
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_eq(#w.signals, 0)
		helpers.assert_eq(#w.timers, 1, "no grace timer for a process that is gone")
	end)
end)

helpers.describe("server_lifecycle — a process gone as soon as it is signaled", function()
	helpers.it("cancels the grace timer when stop is asked again", function()
		local w
		w = world(nil, { handle = { terminate = function() w.exit(0) return true end, kill = function() end } })
		w.start()
		local stopped = 0
		local function on_stopped() stopped = stopped + 1 end
		w.server.stop(on_stopped)
		helpers.assert_eq(w.server.state(), "stopped")
		helpers.assert_eq(stopped, 1)
		w.server.stop(on_stopped)
		helpers.assert_eq(stopped, 2)
		helpers.assert_eq(w.timers[2].cancels, 1)
	end)
end)

helpers.describe("server_lifecycle — throwing termination ports", function()
	helpers.it("keeps the grace period when terminate or kill throws", function()
		local killed = 0
		local w = world(nil, { handle = {
			terminate = function() error("term") end,
			kill = function() killed = killed + 1 error("kill") end,
		} })
		w.start()
		w.server.stop()
		helpers.assert_eq(#w.timers, 2)
		w.timers[2].fn()
		helpers.assert_eq(killed, 1)
		helpers.assert_eq(w.server.state(), "stopping")
	end)
end)
