--- tests/unit/core/lifecycle/engine/shutdown/test_termination_causes.lua

--- ==============================================================================
--- MODULE: Termination Causes In The Log (forced-exit-says-why)
--- DESCRIPTION:
--- Proves that a quit or a reload forced to end the process between its fence and
--- the drain of the log writes why, once, before the fatal exit.
---
--- WHY:
--- The fatal exit takes the app away with its remaps. The cause was kept on an
--- object that died with the process, so the log of a Mac whose app vanished
--- ended on the request and named nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

--- The error records of a world, in order.
local function errors(world)
	local lines = {}
	for _, line in ipairs(world.log) do
		if line:find("^error ") then lines[#lines + 1] = line end
	end
	return lines
end

local function raising(message) return function() error(message, 0) end end

helpers.describe("termination causes", function()
	for _, case in ipairs({
		{ name = "the input drain is refused", on = { drain_input = function() return false end },
			causes = { "synthetic input drain was not committed: false" } },
		{ name = "the input drain raises", on = { drain_input = raising("no drain") },
			causes = { "synthetic input drain was not committed: ", "no drain" } },
		{ name = "the teardown is refused", on = { teardown = function() return false end },
			causes = { "local teardown failed: false" } },
		{ name = "the reload mark is refused", kind = "reload", on = { mark_reload = function() return false end },
			causes = { "reload sentinel could not be committed: false" } },
		{ name = "both the input drain and the teardown fail",
			on = { drain_input = function() return false end, teardown = raising("tap stuck") },
			causes = { "was not committed: false; local teardown also failed: ", "tap stuck" } },
	}) do
		helpers.it("are written when " .. case.name, function()
			World.run(nil, function(coordinator, world)
				for name, answer in pairs(case.on) do world.on[name] = answer end
				local kind = case.kind or "exit"
				if kind == "reload" then coordinator.request_reload("menu") else coordinator.request_exit("quit") end
				world.lease(true)
				world.input(true)
				local lines = errors(world)
				helpers.assert_eq(#lines, 1)
				helpers.assert_contains(lines[1], "error Controlled " .. kind .. " could not complete its teardown (")
				helpers.assert_contains(lines[1], "); forcing the exit.")
				for _, cause in ipairs(case.causes) do helpers.assert_contains(lines[1], cause) end
				helpers.assert_eq(world.trace[#world.trace], "fatal_exit(70)")
			end)
		end)
	end

	helpers.it("are written when the publication is revoked at the fence or the fence cannot be logged", function()
		local token = World.token()
		World.run({ admission = function() return token end }, function(coordinator, world)
			coordinator.request_exit("quit")
			token.live = false
			world.lease(true)
			helpers.assert_contains(errors(world)[1], "hotstring publication admission revoked after fence")
		end)
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit")
			world.on.log = function(level) if level == "info" then error("sink closed", 0) end end
			world.lease(true)
			helpers.assert_contains(errors(world)[1], "post-fence logger failed: ")
			helpers.assert_contains(errors(world)[1], "sink closed")
		end)
	end)

	helpers.it("are written when the notice of a finished teardown raises", function()
		World.run(nil, function(coordinator, world)
			-- The kept notice comes back while its own first delivery settles the teardown.
			world.on.record_stage = function(_, stage)
				if stage ~= "teardown_completed" then return end
				world.on.record_stage = nil
				world.ready(true)
			end
			coordinator.request_exit("quit")
			world.settle("lease")
			world.log = {}
			world.on.log = function(level) if level == "warn" then error("sink closed", 0) end end
			world.input()
			local lines = errors(world)
			helpers.assert_eq(#lines, 2)
			helpers.assert_contains(lines[2], "(local teardown readiness callback raised: ")
			helpers.assert_contains(lines[2], "sink closed")
		end)
	end)

	helpers.it("stay unwritten once the log drains", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit")
			world.settle("input")
			world.log = {}
			world.drained(false, "worker lost")
			helpers.assert_eq({ world.log, world.trace[#world.trace] }, { {}, "fatal_exit(70)" })
		end)
	end)
end)

return true
