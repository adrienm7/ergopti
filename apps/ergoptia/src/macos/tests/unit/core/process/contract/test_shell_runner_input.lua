--- tests/unit/core/process/contract/test_shell_runner_input.lua

--- ==============================================================================
--- MODULE: Spawned Program Input
--- DESCRIPTION:
--- The bytes and the end of input a caller gives a spawned program, for each state
--- of the program and each answer of the native task, and the end of a protocol.
---
--- WHY:
--- A command written to a program that no longer reads is lost without a trace, and
--- the end of its input is the only way to make a protocol owner stop its tree.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local REFUSALS = { { function() return false end, "false" }, { function() end, "nil" }, { World.boom, "boom" } }

helpers.describe("shell runner: the input of a program", function()
	helpers.it("is forwarded whole, then closed once", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
			helpers.assert_eq({ handle.set_input("before\n"), handle.start(), handle.set_input("after\n") }, { true, true, true })
			helpers.assert_eq({ handle.close_input(), handle.close_input() }, { true, true })
			helpers.assert_eq(f.took(), { "setInput before\n", "start", "setInput after\n", "closeInput" })
			helpers.assert_eq({ handle.set_input("late"), f.took(), f.log() },
				{ false, {}, { "error spawn.set_input(): no writable task exists for /bin/x." } })
		end)
	end)

	helpers.it("must be a text that holds something", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
			for _, data in ipairs({ "", 5, false }) do
				helpers.assert_eq({ handle.set_input(data), f.log() },
					{ false, { "error spawn.set_input(): input must be a non-empty string for /bin/x." } })
			end
			helpers.assert_eq({ handle.set_input(), f.took() }, { false, {} })
		end)
	end)

	helpers.it("is over at the start of a program without a streaming callback", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {})
			helpers.assert_eq({ handle.set_input("queued"), handle.start(), handle.set_input("late") }, { true, true, false })
			helpers.assert_eq(f.took(), { "setInput queued", "start" })
			helpers.assert_eq(f.log(), { "error spawn.set_input(): /bin/x has no streaming callback, so its input closed at its launch." })
		end)
	end)

	helpers.it("is reported when the task refuses it, and stays open", function()
		for _, case in ipairs(REFUSALS) do
			World.with(function(runner, f)
				local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
				handle.start()
				f.on.setInput, f.on.closeInput = case[1], case[1]
				helpers.assert_eq({ handle.set_input("x"), handle.close_input() }, { false, false })
				helpers.assert_eq(f.log(), { "error spawn.set_input(): task input failed for /bin/x — " .. case[2],
					"error spawn.close_input(): closing task input failed for /bin/x — " .. case[2] })
				f.on = {}
				f.took()
				helpers.assert_eq({ handle.close_input(), f.took() }, { true, { "closeInput" } })
			end)
		end
	end)

	helpers.it("has nothing left to close once the program ended", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
			handle.start()
			f.exit(0)
			f.took()
			f.log()
			helpers.assert_eq({ handle.close_input(), handle.set_input("x"), f.took() }, { true, false, {} })
			helpers.assert_eq(f.log(), { "error spawn.set_input(): no writable task exists for /bin/x." })
		end)
	end)
end)

helpers.describe("shell runner: the end of a protocol", function()
	--- Spawns one protocol owner.
	local function protocol(runner, f) return runner.spawn("/bin/x", {}, f.on_done, f.on_chunk, nil, nil, true) end

	helpers.it("is asked by the end of its input, never by a signal", function()
		World.with(function(runner, f)
			local handle = protocol(runner, f)
			handle.start()
			f.on.closeInput = function() return false end
			helpers.assert_eq({ handle.terminate() }, { false, "refused" })
			f.on.closeInput = nil
			helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			helpers.assert_eq({ handle.terminate() }, { true, "pending" })
			helpers.assert_eq(f.took(), { "start", "closeInput", "closeInput" })
			helpers.assert_eq({ handle.isSettled(), f.write("receipt", ""), #f.chunks }, { false, true, 1 })
		end)
	end)

	helpers.it("needs neither before its start", function()
		World.with(function(runner, f)
			local handle = protocol(runner, f)
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
			helpers.assert_eq({ f.took(), handle.isSettled() }, { {}, true })
		end)
	end)

	helpers.it("after a refused start closes its input and trusts no other proof", function()
		World.with(function(runner, f)
			f.on.isRunning = function() return false end
			f.on.start = function() f.write("held", ""); return false end
			local handle = protocol(runner, f)
			helpers.assert_eq({ handle.start(), handle.isSettled(), f.took() }, { false, false, { "start", "closeInput" } })
			f.write("refused", "")
			f.exit(7, "", "")
			helpers.assert_eq({ f.chunks[1][1], f.chunks[2][1], f.done[1][1], handle.isSettled() }, { "held", "refused", 7, true })
			helpers.assert_eq({ handle.terminate() }, { true, "settled" })
		end)
	end)

	helpers.it("that came inside a refused start is told once, after what it wrote", function()
		World.with(function(runner, f)
			f.on.start = function() f.write("refused", ""); f.exit(7, "out", nil); return false end
			local handle, told = protocol(runner, f), 0
			handle.onSettled(function() told = told + #f.chunks + #f.done end)
			helpers.assert_eq({ handle.start(), told, f.took() }, { false, 2, { "start" } })
			helpers.assert_eq(f.done, { { 7, "out", n = 3 } })
		end)
	end)
end)

return true
