--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_physical_edges.lua

--- ==============================================================================
--- MODULE: Physical History Teardown At Its Edges
--- DESCRIPTION:
--- The retirement of the physical history session when a port calls back at the
--- wrong moment, answers twice, or replaces the session under the teardown: each
--- request is made once, answered once, and a refusal is never taken back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local SESSION = "metrics.engine.capture.physical_history_session"
local SCHEDULER = "core.events.timer_scheduler"
local CANCEL = SCHEDULER .. ".cancel"

local function another_session()
	return { stop = function() end, retired = function() return true end }
end

--- A driver whose session is `script`: `retired()` and `stop(done)` answer for
--- it, `stopped` alone does while they are absent.
local function booted(script, modules)
	local world = World.booted({ modules = modules, preload = { [SESSION] = {
		stop = function(done)
			script.done = done
			if script.stop then return script.stop(done) end
			return true
		end,
		retired = function()
			if script.retired then return script.retired() end
			return script.stopped == true
		end,
	} } })
	world.journal, world.logs, world.timers, world.ready = {}, {}, {}, {}
	world.session = world.loaded[SESSION]
	return world
end

--- One teardown pass; `ready` replaces the recording answer, false gives none.
local function pass(world, ready)
	if ready == nil then
		ready = function(settled)
			world.ready[#world.ready + 1] = settled
			return true
		end
	end
	return world.coordinator.teardown("reload", ready or nil)
end

local function asked(world, port) return #world:calls(SESSION .. "." .. port) end

helpers.describe("a physical session asked once", function()
	helpers.it("stays pending, accepted, until it answers", function()
		local world = booted({})
		pass(world)
		helpers.assert_eq({ pass(world) }, { true, "pending" })
		helpers.assert_eq({ asked(world, "retired"), asked(world, "stop") }, { 1, 1 })
	end)

	helpers.it("is not asked again once it retired, at once or after its stop", function()
		local at_once = booted({ stopped = true })
		pass(at_once)
		pass(at_once)
		helpers.assert_eq(asked(at_once, "retired"), 1)

		local script = {}
		local after = booted(script)
		pass(after)
		script.done(true)
		script.stopped = true
		after:run_timers()
		helpers.assert_eq(after.ready, { true })
		local queries = asked(after, "retired")
		helpers.assert_eq(pass(after), true)
		helpers.assert_eq(asked(after, "retired"), queries)
	end)

	helpers.it("makes a teardown started from its own answer wait", function()
		local script, nested = {}, nil
		local world
		script.retired = function()
			if nested == nil then
				nested = false
				nested = { pass(world) }
			end
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), true)
		helpers.assert_eq(nested, { true, "pending" })
	end)

	helpers.it("is stopped by the next pass when the first could not be told", function()
		local world = booted({})
		helpers.assert_eq(pass(world, false), false)
		helpers.assert_eq(asked(world, "stop"), 0)
		helpers.assert_eq({ pass(world) }, { true, "pending" })
		helpers.assert_eq(asked(world, "stop"), 1)
	end)

	helpers.it("proves its retirement on the very next turn", function()
		local script = {}
		local world = booted(script)
		pass(world)
		script.done(true)
		helpers.assert_eq({ #world.timers, world.timers[1].delay }, { 1, 0 })
	end)
end)

helpers.describe("a physical session without a scheduler port", function()
	for _, port in ipairs({ "after", "cancel" }) do
		helpers.it("is refused, untouched, without " .. port, function()
			local world = booted({}, { [SCHEDULER] = { RAW = { port == "after" and "cancel" or "after" } } })
			helpers.assert_eq(pass(world), false)
			helpers.assert_eq({ asked(world, "retired"), asked(world, "stop") }, { 0, 0 })
		end)
	end
end)

helpers.describe("a physical session replaced under the teardown", function()
	helpers.it("stays refused after the first session came back", function()
		local world = booted({})
		pass(world)
		world.loaded[SESSION] = another_session()
		helpers.assert_eq(pass(world), false)
		world.loaded[SESSION] = world.session
		helpers.assert_eq(pass(world), false)
	end)

	helpers.it("is refused when its own retirement answer replaced it", function()
		local script = {}
		local world
		script.retired = function()
			world.loaded[SESSION] = another_session()
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), false)
	end)

	helpers.it("is told refused once when it also answered that it did not stop", function()
		local script = {}
		local world
		script.stop = function(done)
			done(false)
			world.loaded[SESSION] = another_session()
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(world.ready, { false })
	end)

	helpers.it("ignores the answer that comes after the refusal, and cancels nothing it never armed", function()
		local script = {}
		local world
		script.stop = function()
			world.loaded[SESSION] = another_session()
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), false)
		helpers.assert_eq(world:called(CANCEL), false)
		helpers.assert_eq(script.done(true), false)
		helpers.assert_eq(world.ready, { false })
	end)
end)

helpers.describe("a physical session replaced while its proof is made", function()
	helpers.it("is refused at once when arming its proof replaced it", function()
		local script, armed = {}, false
		local world
		world = booted(script, { [SCHEDULER] = { after = function(delay, fn)
			if armed then world.loaded[SESSION] = another_session() end
			return { delay = delay, fn = fn }, true
		end } })
		pass(world)
		armed = true
		helpers.assert_eq(script.done(true), false)
		helpers.assert_eq(world.ready, { false })
	end)

	helpers.it("is asked nothing more when canceling its timer replaced it", function()
		local script, armed = {}, false
		local world
		world = booted(script, { [SCHEDULER] = { cancel = function()
			if armed then world.loaded[SESSION] = another_session() end
			return true
		end } })
		pass(world)
		script.done(true)
		script.stopped, armed = true, true
		local queries = asked(world, "retired")
		world:run_timers()
		helpers.assert_eq(world.ready, { false })
		helpers.assert_eq(asked(world, "retired"), queries)
	end)

	helpers.it("is asked nothing by a proof that fires after the refusal", function()
		local script = {}
		local world
		script.stop = function(done)
			done(true)
			world.loaded[SESSION] = another_session()
			return true
		end
		world = booted(script)
		helpers.assert_eq(pass(world), false)
		world.loaded[SESSION] = world.session
		world.journal = {}
		world.timers[1].fn()
		helpers.assert_eq(#world.journal, 0)
		helpers.assert_eq(world.ready, { false })
	end)
end)

helpers.describe("a physical session whose readiness is not accepted", function()
	helpers.it("answers its owner that the refusal stands", function()
		local script = {}
		local world = booted(script)
		pass(world, function() return false end)
		helpers.assert_eq(script.done(false), false)
	end)

	helpers.it("stays refused when the readiness callback raises", function()
		local script = {}
		local world = booted(script)
		pass(world, function() error("coordinator gone") end)
		script.done(true)
		script.stopped = true
		world:run_timers()
		helpers.assert_eq(pass(world), false)
	end)

	helpers.it("stays refused when the readiness callback replaced the session", function()
		local script = {}
		local world = booted(script)
		pass(world, function()
			world.loaded[SESSION] = another_session()
			return true
		end)
		script.done(true)
		script.stopped = true
		world:run_timers()
		world.loaded[SESSION] = world.session
		helpers.assert_eq(pass(world), false)
	end)
end)

helpers.describe("a proof the scheduler does not keep", function()
	--- How often, and what first, the teardown cancels when the armed scheduler
	--- answers `after`.
	local function canceled(after)
		local script, armed = {}, false
		local world = booted(script, { [SCHEDULER] = { after = function(delay, fn)
			if armed then return after(fn) end
			return { delay = delay, fn = fn }, true
		end } })
		pass(world)
		armed = true
		script.stopped = true
		helpers.assert_eq(script.done(true), false)
		helpers.assert_eq(world.ready, { false })
		local calls = world:calls(CANCEL)
		return #calls, calls[1] and calls[1][1]
	end

	helpers.it("is canceled when it was refused with a timer, and only then", function()
		local timer = { name = "refused" }
		helpers.assert_eq({ canceled(function() return timer, false end) }, { 1, timer })
		helpers.assert_eq((canceled(function() return nil, true end)), 0)
		helpers.assert_eq((canceled(function() error("no timers") end)), 0)
	end)

	helpers.it("does not count when it fires inside the request that arms it", function()
		local script, armed = {}, false
		local world = booted(script, { [SCHEDULER] = { after = function(delay, fn)
			if armed then fn() end
			return { delay = delay, fn = fn }, true
		end } })
		pass(world)
		armed = true
		script.stopped = true
		script.done(true)
		helpers.assert_eq(world.ready, { false })
	end)
end)
