--- tests/unit/gestures/engine/actions/aux_owner/test_bounded_command.lua

--- ==============================================================================
--- MODULE: Bounded User Command
--- DESCRIPTION:
--- A command line of the user runs under its own deadline and output bound. Its
--- output is collected from both streams, in order; one byte past the bound
--- stops it and drops what did not fit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- Runs one command and records its results.
--- @param world table
--- @param max_bytes number
--- @param deadline number|nil
--- @return table process
--- @return table results
local function running(world, max_bytes, deadline)
	local results = {}
	helpers.assert_eq(world.owner.run_private("/bin/sh", { "-c", "true" }, "run_command", function(...)
		results[#results + 1] = table.pack(...)
	end, "gestures", deadline or 7, max_bytes), true)
	return world.processes[#world.processes], results
end

helpers.describe("a bounded command collects its output", function()
	it("runs privately under the caller's deadline", function(world)
		running(world, 100, 0.5)
		helpers.assert_eq(world.calls[1].kind, "spawn")
		helpers.assert_eq(world.calls[1].executable, "/bin/sh")
		helpers.assert_eq(world.calls[1].args, { "-c", "true" })
		helpers.assert_eq(world.calls[1].private, true)
		helpers.assert_eq(world.calls[1].environment, nil)
		helpers.assert_eq(world.timers[1].delay, 0.5)
	end)

	it("joins the chunks of each stream, then the rest at the end", function(world)
		local process, results = running(world, 100)
		helpers.assert_eq(process.call.chunk(nil, "one ", "bad "), true)
		helpers.assert_eq(process.call.chunk(nil, "two ", ""), true)
		helpers.assert_eq(process.call.chunk(nil, nil, false), true)
		process.finish(3, "three", "worse")
		helpers.assert_eq(results, { table.pack({ code = 3, stdout = "one two three", stderr = "bad worse", overflow = false }) })
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("keeps every word, whatever it says", function(world)
		local process, results = running(world, 100)
		local words = { "nil", " ", "false", "\0", "mutated", "\n" }
		for _, word in ipairs(words) do process.call.chunk(nil, word, word) end
		process.finish(0, "", "")
		helpers.assert_eq({ results[1][1].stdout, results[1][1].stderr }, { table.concat(words), table.concat(words) })
	end)

	it("accepts exactly the bound and stops at one byte more", function(world)
		local process, results = running(world, 6)
		helpers.assert_eq(process.call.chunk(nil, "123", "456"), true)
		helpers.assert_eq(process.terminations, 0)
		helpers.assert_eq(process.call.chunk(nil, "7", ""), false)
		helpers.assert_eq(process.terminations, 1)
		helpers.assert_eq(process.call.chunk(nil, "", ""), false, "it stays stopped")
		process.finish(15, "", "")
		helpers.assert_eq(results[1][1], { code = 15, stdout = "123", stderr = "456", overflow = true })
	end)

	it("drops what comes after an overflow", function(world)
		local process, results = running(world, 3)
		process.call.chunk(nil, "12345", "a")
		process.finish(0, "b", "c")
		helpers.assert_eq(results[1][1], { code = 0, stdout = "", stderr = "", overflow = true })
	end)

	it("counts the output handed over at the end", function(world)
		local process, results = running(world, 3)
		process.finish(0, "12", "34")
		helpers.assert_eq(results[1][1], { code = 0, stdout = "12", stderr = "", overflow = true })
	end)
end)

helpers.describe("the edges of a bounded command", function()
	it("takes a bound of one byte", function(world)
		local process, results = running(world, 1)
		process.finish(0, "1", "")
		helpers.assert_eq(results[1][1], { code = 0, stdout = "1", stderr = "", overflow = false })
	end)

	it("refuses an overflow that comes before the process is known", function(world)
		local answer
		world.queue_process({ during = function() answer = world.calls[1].chunk(nil, "12345", "") end })
		local process, results = running(world, 3)
		helpers.assert_eq(answer, false)
		process.finish(0, "", "")
		helpers.assert_eq(results[1][1].overflow, true)
	end)

	it("survives a process that raises when it is stopped", function(world)
		local process = running(world, 3)
		process.terminate_mode = "raise"
		helpers.assert_eq(process.call.chunk(nil, "12345", ""), false)
	end)

	it("is an ordinary process: named in the log, and given up", function(world)
		running(world, 3)
		world.fire(world.timers[1])
		world.fire(world.timers[2])
		world.fire(world.timers[3])
		helpers.assert_true(world.reported(Fixture.LOG_TAG, "run_command", "7.0-second"))
		helpers.assert_true(world.reported("run_command", "degraded mode"))
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	for _, options in ipairs({ { started = false }, { started = 1 }, { start_raises = true }, { raise = true } }) do
		it("answers false when it cannot start: " .. tostring(options.started or options.raise), function(world)
			world.queue_process(options)
			helpers.assert_eq(world.owner.run_private("/bin/sh", {}, "run_command", function() end, nil, 7, 3), false)
		end)
	end
end)

helpers.describe("a command without a bound is a programming error", function()
	it("names the function and the caller's line", function(world)
		local bounds = { { nil, 10 }, { "7", 10 }, { 0, 10 }, { -1, 10 }, { 7, nil }, { 7, "10" }, { 7, 0 }, { 7, -1 } }
		for index = 1, 8 do
			local ok, err = pcall(function()
				world.owner.run_private("/bin/sh", {}, "run_command", nil, "gestures", bounds[index][1], bounds[index][2])
				return "reached"
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "actions_aux_owner.run_private")
			helpers.assert_contains(err, "test_bounded_command.lua")
		end
		helpers.assert_eq(world.calls, {})
	end)
end)
