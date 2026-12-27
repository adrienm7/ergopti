--- tests/unit/gestures/engine/actions/aux_owner/test_process_start.lua

--- ==============================================================================
--- MODULE: Starting an Owned Process
--- DESCRIPTION:
--- open, osascript and a program run for a gesture hand their result over once,
--- whenever it arrives. One that did not start answers false, never delivers a
--- result, and is stopped when it left a process behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.aux_owner_fixture")
local it = Fixture.it

--- @return function callback, table results
local function recorder()
	local results = {}
	return function(...) results[#results + 1] = table.pack(...) end, results
end

helpers.describe("an owned process hands its result over once", function()
	it("starts each kind with what it was asked", function(world)
		local callback, results = recorder()
		helpers.assert_eq(world.owner.open("https://example.invalid", "a link", callback), true)
		world.processes[1].finish(true)
		helpers.assert_eq(world.owner.applescript("return 1", "a script", callback), true)
		world.processes[2].finish(true)
		helpers.assert_eq(world.owner.run("/bin/ls", { "-l" }, "a program", callback), true)
		world.processes[3].finish(true)
		helpers.assert_eq(world.calls, {
			{ kind = "open", target = "https://example.invalid" },
			{ kind = "applescript", script = "return 1" },
			{ kind = "run", executable = "/bin/ls", args = { "-l" } },
		})
		helpers.assert_eq(#results, 3)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.errors, {})
	end)

	it("passes every value of the result, nil included", function(world)
		local callback, results = recorder()
		world.owner.run("/bin/ls", {}, "values", callback)
		world.processes[1].finish(nil, "out", nil)
		helpers.assert_eq(results[1], table.pack(nil, "out", nil))
		helpers.assert_eq(results[1].n, 3)
		world.processes[1].terminal(true, "again")
		helpers.assert_eq(#results, 1)
	end)

	it("runs without a callback", function(world)
		helpers.assert_eq(world.owner.open("/tmp"), true)
		world.processes[1].finish(true)
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.errors, {})
	end)

	it("names a process by its label, or by its kind without one", function(world)
		local starts = {
			{ "open", { "/tmp" } }, { "applescript", { "return 1" } }, { "run", { "/bin/ls", {} } },
		}
		local default_labels = { open = "open", applescript = "AppleScript", run = "process" }
		for _, start in ipairs(starts) do
			for _, label in ipairs({ "", "chosen label" }) do
				local arguments = { table.unpack(start[2]) }
				if label ~= "" then arguments[#arguments + 1] = label else arguments[#arguments + 1] = false end
				arguments[#arguments + 1] = function() error("the action broke") end
				helpers.assert_eq(world.owner[start[1]](table.unpack(arguments)), true)
				world.processes[#world.processes].finish(true)
				local expected = label ~= "" and label or default_labels[start[1]]
				helpers.assert_true(world.errors[#world.errors]:find(
					Fixture.LOG_TAG .. ": " .. expected .. " callback failed", 1, true) ~= nil,
					start[1] .. " must be named " .. expected .. ": " .. world.errors[#world.errors])
			end
		end
	end)
end)

helpers.describe("the result and the end of a process come in any order", function()
	it("delivers a result that came before the start was confirmed", function(world)
		local callback, results = recorder()
		world.queue_process({ during = function(process)
			process.finish("early", nil)
			helpers.assert_eq(#results, 0, "nothing is delivered for a start still unconfirmed")
		end })
		helpers.assert_eq(world.owner.open("/tmp", "quick", callback), true)
		helpers.assert_eq(results, { table.pack("early", nil) })
		helpers.assert_eq(#world.timers, 0, "a finished process needs no deadline")
		helpers.assert_eq(world.owner.has_pending(), false)
		world.processes[1].terminal("again")
		helpers.assert_eq(#results, 1)
	end)

	it("stays pending between a result and the end of the process", function(world)
		local callback, results = recorder()
		world.owner.open("/tmp", "lingering", callback)
		local process = world.processes[1]
		process.terminal(true)
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(world.timers[1].timer, nil, "the deadline is over with the result")
		helpers.assert_eq(world.owner.has_pending(), true)
		process.vanish()
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("stays pending when an early result comes from a process still alive", function(world)
		local callback, results = recorder()
		world.queue_process({ during = function(process) process.terminal("early") end })
		world.owner.open("/tmp", "early and alive", callback)
		helpers.assert_eq(#results, 1)
		helpers.assert_eq(world.timers[1].timer, nil)
		helpers.assert_eq(world.owner.has_pending(), true)
		world.processes[1].vanish()
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	it("holds nothing for a process that ended without a result", function(world)
		local callback, results = recorder()
		world.owner.open("/tmp", "silent", callback)
		world.processes[1].vanish()
		helpers.assert_eq(world.owner.has_pending(), false)
		helpers.assert_eq(world.timers[1].timer, nil)
		world.processes[1].terminal(true)
		helpers.assert_eq(#results, 0, "a result after the process was released is stale")
	end)
end)

helpers.describe("processes and actions do not mix", function()
	it("keeps two processes of one parent apart", function(world)
		local first, first_results = recorder()
		local second, second_results = recorder()
		world.owner.open("/first", "first", first)
		world.owner.open("/second", "second", second)
		world.processes[1].finish(1)
		helpers.assert_eq({ #first_results, #second_results }, { 1, 0 })
		helpers.assert_eq(world.owner.has_pending(), true)
		world.processes[2].finish(2)
		helpers.assert_eq({ #first_results, #second_results }, { 1, 1 })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	for _, moment in ipairs({ "after the start", "during the start" }) do
		it("is not settled while its action runs, " .. moment, function(world)
			local inside = {}
			local function action()
				world.processes[1].vanish()
				inside.pending = world.owner.has_pending()
				inside.next = world.owner.open("/nested", "nested")
				inside.other = world.owner.is_paused()
				inside.paused = world.owner.pause()
				inside.terminations = world.processes[1].terminations
			end
			if moment == "during the start" then
				world.queue_process({ during = function(process) process.terminal(true) end })
			end
			world.owner.open("/tmp", "busy", action)
			if moment == "after the start" then world.processes[1].terminal(true) end
			helpers.assert_eq(inside,
				{ pending = true, next = false, other = false, paused = false, terminations = 0 })
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(world.owner.resume(), true)
		end)
	end
end)

helpers.describe("a process that did not start delivers nothing", function()
	local without_process = {
		{ name = "the runner raises", options = { raise = true } },
		{ name = "the runner answers no handle", options = { answer = false } },
		{ name = "the runner answers a number", options = { answer = 7 } },
	}
	for _, case in ipairs(without_process) do
		it(case.name, function(world)
			world.queue_process(case.options)
			helpers.assert_eq(world.owner.open("/tmp", "refused", function() end), false)
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.owner.open("/tmp", "next", function() end), true, "the parent stays usable")
		end)
	end

	for _, started in ipairs({ false, 1, "true" }) do
		it("stops the process left by a start answering " .. tostring(started), function(world)
			local callback, results = recorder()
			world.queue_process({ started = started })
			helpers.assert_eq(world.owner.open("/tmp", "refused", callback), false)
			local process = world.processes[1]
			helpers.assert_eq(process.terminations, 1)
			helpers.assert_eq(world.owner.has_pending(), true, "it is still alive")
			helpers.assert_eq(world.owner.open("/tmp", "next", callback), false)
			process.finish(true)
			helpers.assert_eq(#results, 0)
			helpers.assert_eq(world.owner.has_pending(), false)
			helpers.assert_eq(world.owner.open("/tmp", "next", callback), true)
		end)
	end

	for _, method in ipairs({ "terminate", "isSettled", "onSettled" }) do
		it("refuses a handle without " .. method, function(world)
			local callback, results = recorder()
			world.queue_process({ without = { method } })
			helpers.assert_eq(world.owner.open("/tmp", "half a handle", callback), false)
			world.processes[1].terminal(true)
			helpers.assert_eq(#results, 0)
			helpers.assert_eq(world.owner.has_pending(), true)
			helpers.assert_eq(world.timers[1].delay, Fixture.RETRY_SEC, "it is asked to stop again")
			helpers.assert_eq(world.reported("half a handle", "process observer refused"), method == "onSettled")
		end)
	end

	it("stops a process whose parent paused while it was starting", function(world)
		local callback, results = recorder()
		local paused
		world.queue_process({ during = function(process)
			paused = world.owner.pause()
			process.terminal(true)
		end })
		helpers.assert_eq(world.owner.open("/tmp", "interrupted", callback), false)
		helpers.assert_eq(paused, false)
		helpers.assert_eq(world.processes[1].terminations, 1)
		world.processes[1].vanish()
		helpers.assert_eq(#results, 0)
		helpers.assert_eq(world.owner.resume(), true)
	end)

	it("starts nothing for the same parent while a process is starting", function(world)
		local answers = {}
		world.queue_process({ during = function()
			answers.same = world.owner.open("/same", "same parent")
			answers.pending = world.owner.has_pending()
			answers.other = world.owner.open("/other", "other parent", nil, "shortcut_bindings")
		end })
		helpers.assert_eq(world.owner.open("/tmp", "outer"), true)
		helpers.assert_eq(answers, { same = false, pending = true, other = true })
	end)

	it("starts nothing while the parent is paused", function(world)
		world.owner.pause()
		helpers.assert_eq(world.owner.open("/tmp", "paused"), false)
		helpers.assert_eq(world.calls, {})
	end)
end)
