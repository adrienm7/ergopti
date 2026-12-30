--- tests/unit/core/lifecycle/engine/shutdown/test_termination_settled_teardown.lua

--- ==============================================================================
--- MODULE: Controlled Termination Settled During Its Teardown
--- DESCRIPTION:
--- A reload deadline can replace the Lua state while the local teardown still
--- runs. What the teardown answers afterwards must not end the app that is being
--- reloaded. The owner of a pending teardown is told whether the transition goes
--- on, and a drain that is only under way counts as going on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

--- Whether a trace holds a call of the fatal exit.
local function exited_fatally(trace)
	for _, entry in ipairs(trace) do if entry:find("fatal_exit", 1, true) then return true end end
	return false
end

helpers.describe("termination: a reload replaced by its deadline during the teardown", function()
	for _, case in ipairs({
		{ "is refused", function() return false end },
		{ "raises", function() error("late failure") end },
	}) do
		helpers.it("keeps the reloading app when the teardown then " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.teardown = function()
					world.timers[1].run()
					return case[2]()
				end
				coordinator.request_reload("menu")
				world.lease(true)
				world.input()
				local trace = world.take()
				helpers.assert_contains(table.concat(trace, "\n"), "reload(")
				helpers.assert_eq(exited_fatally(trace), false, table.concat(trace, "\n"))
			end)
		end)
	end
end)

helpers.describe("termination: the answer to a pending teardown", function()
	helpers.it("is true when it settles before the input drain it followed has returned", function()
		World.run(nil, function(coordinator, world)
			local answer
			world.on.teardown = function() return true, "pending" end
			world.on.drain_input = function(settle)
				settle()
				world.on.teardown = nil
				answer = world.ready(true)
				return true
			end
			coordinator.request_exit("quit")
			world.lease(true)
			helpers.assert_eq(answer, true, "the log drain is under way")
			helpers.assert_eq(coordinator.pending_stage(), "logger-drain")
		end)
	end)
end)

helpers.describe("termination: a readiness answered while the logger fails", function()
	helpers.it("adds nothing to a reload the deadline replaced inside the warning about it", function()
		World.run(nil, function(coordinator, world)
			local answer
			world.on.record_stage = function(_, stage)
				if stage ~= "teardown_completed" then return end
				world.on.record_stage = nil
				answer = world.ready(true)
			end
			world.on.log = function(level)
				if level ~= "warn" then return end
				world.timers[1].run()
				error("logger down", 0)
			end
			coordinator.request_reload("menu")
			world.settle("input")
			helpers.assert_eq(answer, false, "nobody waits for this readiness")
			for _, entry in ipairs(world.log) do
				helpers.assert_eq(entry:find("readiness callback raised", 1, true), nil, entry)
			end
			helpers.assert_eq(coordinator.pending_kind(), nil)
		end)
	end)
end)
