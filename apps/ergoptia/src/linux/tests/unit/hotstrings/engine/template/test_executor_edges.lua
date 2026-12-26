--- tests/unit/hotstrings/engine/template/test_executor_edges.lua

--- ==============================================================================
--- MODULE: Template Executor Boundaries (Linux)
--- DESCRIPTION:
--- The exact operations each template sends and the exact answer of each
--- failure: what a transaction holds, when none is opened, the cursor at its
--- limits, the reasons and positions reported, and a failure or a second wait
--- after a resumed one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Fakes = require("tests.support.template_fakes")
local Executor = require("hotstrings.engine.template.executor")

--- Runs ops against a recording sink.
--- @param ops table
--- @param extra table|nil Extra executor options.
--- @param overrides table|nil Sink overrides.
--- @return table run { outcome, events, timers, finished, lines }
local function run(ops, extra, overrides)
	local sink, events, timers = Fakes.sink(overrides)
	sink.caret_steps = (overrides or {}).caret_steps or function(text) return #text end
	local result = { events = events, timers = timers, finished = {} }
	local options = { backspace_count = 3, sink = sink, on_finished = function(ok, reason, index)
		result.finished[#result.finished + 1] = { ok = ok, reason = reason, index = index }
	end }
	for key, value in pairs(extra or {}) do options[key] = value end
	result.lines = Seams.logs(function() result.outcome = Executor.run(ops, options) end)
	return result
end

helpers.describe("template executor boundaries (hotstring-templates)", function()
	helpers.it("answers a completed run as not pending and reports it once (hotstring-templates)", function()
		local result = run({ { text = "a" }, { paste = "p" } })
		helpers.assert_eq(result.outcome, { ok = true, pending = false })
		helpers.assert_eq(result.finished, { { ok = true, index = 2 } })
		helpers.assert_eq(result.events, { { "inject", 3, { { text = "a" }, { paste = "p" } } } })
	end)

	helpers.it("logs under its own name (hotstring-templates)", function()
		local sink = Fakes.sink()
		helpers.assert_eq(Seams.tags(function() Executor.run({ { nothing = true } }, { backspace_count = 0, sink = sink }) end),
			{ "hotstrings.engine.template.executor" })
	end)

	helpers.it("runs without a finish listener (hotstring-templates)", function()
		local sink = Fakes.sink()
		helpers.assert_eq(Executor.run({ { text = "a" } }, { backspace_count = 1, sink = sink }),
			{ ok = true, pending = false })
	end)

	helpers.it("names no operation when erasing the trigger alone is refused (hotstring-templates)", function()
		local result = run({}, nil, { inject = function() return { ok = false, error = "x" } end })
		helpers.assert_eq(result.outcome, { ok = false, error = "x", index = 0 })
	end)

	helpers.it("types a line break as a line break, not as a key press (hotstring-templates)", function()
		local result = run({ { key = "enter", line_break = true }, { key = "tab" } })
		helpers.assert_eq(result.events[1][3], { { line_break = true }, { chord = { mods = {}, key = "tab" } } })
	end)

	helpers.it("opens no empty transaction once the trigger is erased (hotstring-templates)", function()
		local result = run({ { text = "a" }, { beep = true }, { beep = true } })
		helpers.assert_eq(result.events, { { "inject", 3, { { text = "a" } } }, { "beep" }, { "beep" } })
	end)

	helpers.it("sends each later transaction only its own operations (hotstring-templates)", function()
		local result = run({ { text = "a" }, { beep = true }, { text = "b" } })
		helpers.assert_eq(result.events[3], { "inject", 0, { { text = "b" } } })
	end)

	helpers.it("treats anything but an acknowledged output as refused (hotstring-templates)", function()
		for _, answer in ipairs({ { ok = "yes" }, { ok = false }, {} }) do
			local result = run({ { text = "a" } }, nil, { inject = function() return answer end })
			helpers.assert_eq(result.outcome, { ok = false, error = "output refused", index = 1 })
		end
		for _, answer in ipairs({ true, "done" }) do
			local result = run({ { text = "a" } }, nil, { inject = function() return answer end })
			helpers.assert_eq(result.outcome.error, "output refused", tostring(answer))
		end
		helpers.assert_eq(run({ { text = "a" } }, nil, { inject = function() end }).outcome.error, "output refused")
	end)

	helpers.it("does not run a side operation after a refused transaction (hotstring-templates)", function()
		local result = run({ { text = "a" }, { notify = "n" } }, nil,
			{ inject = function() return { ok = false, error = "focus" } end })
		helpers.assert_eq(result.events, {})
		helpers.assert_eq(result.outcome, { ok = false, error = "focus", index = 2 })
		helpers.assert_eq(result.finished, { { ok = false, reason = "focus", index = 2 } })
		helpers.assert_eq(Seams.level(result.lines, "error"), { "Template operation 2 failed: focus." })
	end)
end)

helpers.describe("template executor failures and waits (hotstring-templates)", function()
	helpers.it("names each operation that could not be done (hotstring-templates)", function()
		local cases = {
			{ { key = "ctrl+x" }, { chord = function() error("x") end }, "key ctrl+x cannot be pressed" },
			{ { open = "u" }, { open = function() return "yes" end }, "the address could not be opened" },
			{ { workflow = "w" }, { workflow = function() return 1 end }, "the workflow did not run" },
			{ { teleport = true }, {}, "unknown operation" },
		}
		for _, case in ipairs(cases) do
			local result = run({ case[1] }, nil, case[2])
			helpers.assert_eq(result.outcome, { ok = false, error = case[3], index = 1 }, case[3])
			helpers.assert_eq(Seams.level(result.lines, "error"), { "Template operation 1 failed: " .. case[3] .. "." })
		end
	end)

	helpers.it("moves the caret only past text that follows the cursor (hotstring-templates)", function()
		helpers.assert_eq(run({ { text = "a" }, { cursor = true } }).events[1][3], { { text = "a" } })
		helpers.assert_eq(run({ { text = "a" }, { cursor = true, after = "" } }).events[1][3], { { text = "a" } })
		helpers.assert_eq(run({ { text = "ab" }, { cursor = true, after = "b" } }).events[1][3],
			{ { text = "ab" }, { left = 1 } })
	end)

	helpers.it("types the terminator once, before the caret moves back (hotstring-templates)", function()
		local result = run({ { text = "a" }, { cursor = true } }, { terminator = " " })
		helpers.assert_eq(result.events[1][3], { { text = "a" }, { terminator = " " }, { left = 1 } })
	end)

	helpers.it("resumes past a second wait and finishes only at the end (hotstring-templates)", function()
		local result = run({ { wait = 10 }, { text = "a" }, { wait = 20 }, { text = "b" } }, { terminator = "." })
		helpers.assert_eq(result.events, { { "inject", 3, {} } })
		result.timers[1].fn()
		helpers.assert_eq(result.timers[2].ms, 20)
		helpers.assert_eq(result.finished, {})
		result.timers[2].fn()
		helpers.assert_eq(result.events[3], { "inject", 0, { { text = "b" }, { terminator = "." } } })
		helpers.assert_eq(result.finished, { { ok = true, index = 4 } })
	end)

	helpers.it("reports a failure after a wait with its position (hotstring-templates)", function()
		local result = run({ { text = "a" }, { wait = 10 }, { open = "u" } }, nil, { open = function() return false end })
		local lines = Seams.logs(function() result.timers[1].fn() end)
		helpers.assert_eq(result.finished, { { ok = false, reason = "the address could not be opened", index = 3 } })
		helpers.assert_eq(Seams.level(lines, "error"),
			{ "Template operation 3 failed: the address could not be opened." })
	end)

	helpers.it("says which wait a cancelled template stopped at (hotstring-templates)", function()
		local cancelled = false
		local result = run({ { text = "a" }, { wait = 10 }, { text = "b" } }, { cancelled = function() return cancelled end })
		cancelled = true
		local lines = Seams.logs(function() result.timers[1].fn() end)
		helpers.assert_eq(Seams.level(lines, "warn"), { "A template was cancelled while waiting (operation 2)." })
		helpers.assert_eq(result.finished, { { ok = false, reason = "cancelled", index = 2 } })
	end)

	helpers.it("goes on after a wait nobody cancelled (hotstring-templates)", function()
		local result = run({ { wait = 10 }, { text = "b" } }, { cancelled = function() return false end })
		result.timers[1].fn()
		helpers.assert_eq(result.events[2], { "inject", 0, { { text = "b" } } })
	end)
end)
