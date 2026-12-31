--- tests/unit/platform/input/synthetic_input/batches/test_unwritable_log.lua

--- ==============================================================================
--- MODULE: Synthetic Output With A Log That Cannot Be Written
--- DESCRIPTION:
--- A full disk makes every log line raise. The pump and its watchdog still open,
--- a refusal of the system still fails its batch and releases what was opened,
--- and the next batch is typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Batches = require("tests.support.platform.synthetic_input_batches_fixture")

--- Shapes what the adapter first gets from a native module. Timers of no delay are
--- not its watchdog: another module may own one.
--- @param owner table The native module.
--- @param change function|nil function(object); nil makes the construction raise.
local function first(owner, change)
	local new, done = owner.new, false
	owner.new = function(argument, ...)
		if done or argument == 0 then return new(argument, ...) end
		done = true
		if not change then error("refused", 0) end
		local object = new(argument, ...)
		change(object)
		return object
	end
end

local FAULTS = {
	["the pump cannot be created"] = function(fixture) first(fixture.eventtap) end,
	["the pump cannot start"] = function(fixture)
		first(fixture.eventtap, function(tap) tap.start = function() return false end end)
	end,
	["the pump does not run"] = function(fixture)
		first(fixture.eventtap, function(tap) tap.isEnabled = function() return false end end)
	end,
	["the watchdog cannot be created"] = function(fixture) first(fixture.timer.delayed) end,
	["the watchdog cannot be armed"] = function(fixture)
		first(fixture.timer.delayed, function(timer) timer.start = function() return false end end)
	end,
}

--- Sends one stroke through a log that raises, and returns how it ended.
local function send(world)
	local logger = require("core.logger.engine.logger")
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
		logger[level] = function() error("disk full", 0) end
	end
	local record = world.queue("x")
	world.settle()
	return record.completions[1]
end

helpers.describe("synthetic input batches: a log that cannot be written", function()
	for name, shape in pairs(FAULTS) do
		helpers.it("fails one batch and types the next when " .. name, function()
			Batches.run(function(world)
				helpers.assert_eq(send(world), "failed")
				helpers.assert_eq(send(world), "complete")
				world.assert_idle("nothing is left waiting")
			end, nil, shape)
		end)
	end

	helpers.it("stops a pump whose state cannot be asked", function()
		Batches.run(function(world)
			helpers.assert_eq(send(world), "failed")
			helpers.assert_true(world.fixture.taps[1].stop_count > 0, "it is asked to stop")
			helpers.assert_eq(world.fixture.trigger_posts, 0)
		end, nil, function(fixture)
			first(fixture.eventtap, function(tap) tap.isEnabled = nil end)
		end)
	end)

	helpers.it("types through the pump, and through the one that replaces it", function()
		Batches.run(function(world)
			helpers.assert_eq(send(world), "complete")
			world.fixture.taps[1].enabled = false
			helpers.assert_eq(send(world), "complete")
			helpers.assert_eq(#world.fixture.taps, 2)
		end)
	end)
end)
