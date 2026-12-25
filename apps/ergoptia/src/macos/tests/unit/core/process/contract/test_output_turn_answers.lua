--- tests/unit/core/process/contract/test_output_turn_answers.lua

--- ==============================================================================
--- MODULE: Output Turn Answers
--- DESCRIPTION:
--- The answer of the output probe when nothing could start, the silence of every
--- probe that ended, and the calls its echo child receives.
---
--- WHY:
--- A probe that answers after its caller was told that nothing started settles the
--- next deadline too early, and an echo child closed twice kills another program
--- that took its place.
--- ==============================================================================

local helpers = require("tests.helpers")
local TaskLog = require("tests.support.core.task_log")

local PROBE, RUNNER = "core.process.adapters.task_output_turn", "core.process.adapters.shell_runner"

--- Runs a body over the real probe and a child double: f.child overrides one of
--- its calls, f.calls lists those it received.
local function with_probe(body)
	helpers.with_stub_scope({ PROBE, RUNNER, TaskLog.MODULE }, function()
		local f = { take = TaskLog.install(), calls = {}, outcomes = {}, child = {} }
		local function call(name, answer)
			return function()
				f.calls[#f.calls + 1] = name
				if f.child[name] then return f.child[name]() end
				return answer
			end
		end
		package.loaded[RUNNER] = { spawn = function(_, _, on_done, on_chunk)
			f.on_done, f.on_chunk = on_done, on_chunk
			if f.child.missing then return nil end
			return { isSettled = function() return f.child.settled == true end, start = call("start", true),
				set_input = call("set_input", true), close_input = call("close_input", true), terminate = call("terminate", true) }
		end }
		function f.on_turn(delivered) f.outcomes[#f.outcomes + 1] = delivered end
		body(require(PROBE), f)
	end)
end

local function refuse() return false end

helpers.describe("output probe: nothing started", function()
	helpers.it("needs a callback", function()
		with_probe(function(probe, f)
			helpers.assert_eq({ probe.request("menu", "text") }, { nil, "turn callback missing" })
			helpers.assert_eq({ select("#", probe.request("menu")), f.calls }, { 2, {} })
			helpers.assert_eq(f.take()[1], "error task_output_turn: request(): the turn callback for menu is not a function.")
		end)
	end)

	helpers.it("answers why, and stays silent whatever the child does later", function()
		for _, case in ipairs({
			{ { missing = true }, "the output probe could not be constructed", {} },
			{ { settled = true }, "the output probe could not be constructed", {} },
			{ { start = refuse }, "the output probe could not start", { "start" } },
			{ { set_input = refuse }, "the output probe refused its input", { "start", "set_input", "terminate" } },
		}) do
			with_probe(function(probe, f)
				f.child = case[1]
				local result = table.pack(probe.request("menu", f.on_turn))
				helpers.assert_eq({ result.n, result[1], result[2] }, { 2, nil, case[2] })
				f.on_done(0)
				helpers.assert_eq({ f.outcomes, f.calls }, { {}, case[3] }, case[2])
			end)
		end
	end)
end)

helpers.describe("output probe: an echo", function()
	helpers.it("closes the child once, whatever comes after it", function()
		with_probe(function(probe, f)
			local handle = probe.request("menu", f.on_turn)
			helpers.assert_eq(f.on_chunk(nil, "tu"), true)
			helpers.assert_eq(f.on_chunk(nil, "rn\n"), true)
			helpers.assert_eq(f.on_chunk(nil, "turn\n"), true)
			handle.cancel()
			f.on_done(0)
			helpers.assert_eq({ f.outcomes, f.calls }, { { true }, { "start", "set_input", "close_input" } })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("names the caller whose callback raised", function()
		with_probe(function(probe, f)
			probe.request("menu", function() error("boom", 0) end)
			f.on_chunk(nil, "turn\n")
			helpers.assert_eq(f.take(), { "error task_output_turn: The output turn callback for menu raised: boom" })
		end)
	end)
end)

return true
