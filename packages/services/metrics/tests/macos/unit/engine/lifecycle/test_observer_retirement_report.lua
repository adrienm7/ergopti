--- tests/unit/metrics/engine/lifecycle/test_observer_retirement_report.lua

--- ==============================================================================
--- MODULE: The Log Names Why A Lifecycle Observer Was Dropped
--- DESCRIPTION:
--- The key history follows the starts and stops of the engine and of its
--- watchers. Once one of them drops it, no key is kept any more: the log must
--- say so, with the reason, or the missing statistics have no explanation.
--- ==============================================================================

local helpers = require("tests.helpers")
local EngineWorld = require("tests.support.metrics.engine.engine_ports_world")
local WatchersWorld = require("tests.support.metrics.engine.watchers_world")

local CLOCK = "shortcuts.adapters.physical_observation_clock"
local CONTROL = { is_paused = function() return false end }
local DROPPED = "Physical lifecycle observer retired: Lifecycle subscriber refused receipt."

--- Binds an observer that takes its first point and refuses the ones after it.
local function bind_refusing(owner)
	local points = 0
	assert(owner.bind_physical_lifecycle_observer({}, 8, function()
		points = points + 1
		return points == 1
	end))
end

--- The error lines logged while an action runs.
local function errors_during(action)
	local lines, logger = {}, package.loaded["core.logger.engine.logger"]
	local previous = logger.error
	logger.error = function(_, message, ...) lines[#lines + 1] = string.format(message, ...) end
	action()
	logger.error = previous
	return lines
end

helpers.describe("a lifecycle observer that refuses a point", function()
	helpers.it("is dropped by the engine with one error that names the reason", function()
		EngineWorld.run(function(w)
			helpers.with_stub_scope({ CLOCK }, function()
				local at = 0
				package.loaded[CLOCK] = { now = function() at = at + 1; return at end }
				bind_refusing(w.engine)
				helpers.assert_eq(errors_during(function() w.engine.start(CONTROL) end), { DROPPED })
				helpers.assert_eq(errors_during(function() w.engine.stop() end), {})
			end)
		end)
	end)

	helpers.it("is dropped by the watchers with one error that names the reason", function()
		WatchersWorld.run(function(watchers)
			bind_refusing(watchers)
			helpers.assert_eq(errors_during(watchers.init_hardware_watchers), { DROPPED })
			helpers.assert_eq(errors_during(watchers.stop_hardware_watchers), {})
		end)
	end)
end)
