--- _shared/tests/lua/relaunch_breaker_contract.lua

--- ==============================================================================
--- MODULE: Helper Relaunch Breaker Contract (helper-exit-loop-breaker)
--- DESCRIPTION:
--- Drives the shared relaunch breaker (_shared/core/process/engine/
--- relaunch_breaker.lua) with a child that always exits as soon as it starts,
--- on a fake clock, and proves the launches stop: bounded attempts spaced by a
--- doubling backoff, then one error and one trip callback, never an endless
--- loop. The macOS and Linux suites both register it.
---
--- ROOT CAUSE ENCODED:
--- Field report 2026-12-20: a helper relaunched on every 500 ms tick with no
--- memory of its early exits flashed a Dock tile twice a second for as long as
--- its window stayed open. A breaker that relaunched again after its bound, or
--- never spaced its attempts, would fail the first case here.
--- ==============================================================================

local M = {}

--- Builds a breaker over a fake clock and a recording logger.
--- @param overrides table|nil Options replacing the defaults.
--- @return table breaker, table world
local function build(overrides)
	local Breaker = require("core.process.engine.relaunch_breaker")
	local world = { now = 0, errors = {}, trips = {} }
	local opts = {
		label = "The test helper", max_attempts = 3, backoff_ms = 1000, stable_ms = 5000, tag = "test",
		now_ms = function() return world.now end,
		logger = { error = function(_, fmt, ...) world.errors[#world.errors + 1] = string.format(fmt, ...) end },
		on_trip = function(failures, detail) world.trips[#world.trips + 1] = { failures, detail } end,
	}
	for key, value in pairs(overrides or {}) do opts[key] = value end
	return Breaker.new(opts), world
end

--- Runs a supervisor loop that relaunches an always-exiting child on every tick.
--- @param breaker table The breaker under test.
--- @param world table Its fake clock.
--- @param ticks integer How many ticks to run.
--- @param tick_ms number Tick period.
--- @return integer launches How many children were started.
local function always_exiting(breaker, world, ticks, tick_ms)
	local launches = 0
	for _ = 1, ticks do
		if breaker.admit() then
			launches = launches + 1
			-- The child exits by itself with 0 a few milliseconds after it started.
			world.now = world.now + 5
			breaker.exited(false, "exited by itself with 0")
		end
		world.now = world.now + tick_ms
	end
	return launches
end

--- Registers the contract on one driver's suite.
--- @param helpers table The driver's test helpers.
--- @param options table { driver = string }
function M.register(helpers, options)
	assert(type(options) == "table" and type(options.driver) == "string", "the breaker contract needs a driver name")
	helpers.describe("helper relaunch breaker (helper-exit-loop-breaker): " .. options.driver, function()
		helpers.it("an always-exiting child is launched at most max_attempts times, then never again", function()
			local breaker, world = build()
			-- An hour of 500 ms ticks.
			local launches = always_exiting(breaker, world, 7200, 500)
			helpers.assert_eq(launches, 3, "the attempts stop at the bound")
			helpers.assert_true(breaker.tripped())
			helpers.assert_eq(#world.errors, 1, "one error names the trip")
			helpers.assert_true(world.errors[1]:find("exited by itself with 0", 1, true) ~= nil, world.errors[1])
			helpers.assert_eq(#world.trips, 1, "the owner is told once, to show the user a state")
			helpers.assert_eq(world.trips[1][1], 3)
		end)

		helpers.it("spaces the attempts with a doubling backoff", function()
			local breaker, world = build({ max_attempts = 4 })
			local Breaker = require("core.process.engine.relaunch_breaker")
			local starts = {}
			for _ = 1, 400 do
				if breaker.admit() then
					starts[#starts + 1] = world.now
					breaker.exited(false, "exit")
				else
					local _, reason = breaker.admit()
					helpers.assert_true(reason == Breaker.BACKING_OFF or reason == Breaker.TRIPPED, tostring(reason))
				end
				world.now = world.now + 100
			end
			helpers.assert_eq(#starts, 4)
			helpers.assert_true(starts[2] - starts[1] >= 1000, "first wait")
			helpers.assert_true(starts[3] - starts[2] >= 2000, "the wait doubles")
			helpers.assert_true(starts[4] - starts[3] >= 4000, "and doubles again")
		end)

		helpers.it("a requested exit or a run past stable_ms never counts toward the bound", function()
			local breaker, world = build()
			for _ = 1, 10 do
				helpers.assert_true(breaker.admit())
				world.now = world.now + 5
				breaker.exited(true, "hidden")
			end
			for _ = 1, 10 do
				helpers.assert_true(breaker.admit())
				world.now = world.now + 6000
				breaker.exited(false, "exited after a long run")
			end
			helpers.assert_true(not breaker.tripped())
			helpers.assert_eq(#world.errors, 0)
		end)

		helpers.it("one launch at a time, an abandoned launch frees the slot, and reset starts afresh", function()
			local breaker, world = build({ max_attempts = 1 })
			local Breaker = require("core.process.engine.relaunch_breaker")
			helpers.assert_true(breaker.admit())
			local admitted, reason = breaker.admit()
			helpers.assert_true(admitted == false and reason == Breaker.RUNNING, "a second launch waits for the first")
			breaker.abandon()
			helpers.assert_true(breaker.admit(), "a launch that produced no process frees the slot")
			breaker.exited(false, "exit")
			helpers.assert_true(breaker.tripped())
			world.now = world.now + 1e9
			helpers.assert_true(not breaker.admit(), "a tripped breaker stays tripped, however long it waits")
			breaker.reset()
			helpers.assert_true(breaker.admit(), "a reset admits again")
		end)

		helpers.it("refuses invalid options", function()
			local Breaker = require("core.process.engine.relaunch_breaker")
			helpers.assert_true(not pcall(Breaker.new, {}), "options are required")
			helpers.assert_true(not pcall(build, { max_attempts = 0 }), "a zero bound is refused")
			helpers.assert_true(not pcall(build, { max_attempts = 1.5 }), "a fractional bound is refused")
			helpers.assert_true(not pcall(build, { backoff_ms = -1 }), "a negative backoff is refused")
			helpers.assert_true(not pcall(build, { now_ms = 0 }), "the clock must be a function")
		end)
	end)
end

return M
