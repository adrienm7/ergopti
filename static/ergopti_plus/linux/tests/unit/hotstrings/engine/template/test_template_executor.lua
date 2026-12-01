--- tests/unit/hotstrings/engine/template/test_template_executor.lua

--- ==============================================================================
--- MODULE: Hotstring Template Executor (Linux)
--- DESCRIPTION:
--- Drives every operation of the template operation list through the Linux
--- executor against a recording sink: order, the single erase, the transaction
--- split at side operations, non-blocking waits, cancellation, failure and the
--- cursor. The same operation lists come out of the shared renderer; the
--- worked examples run end to end in test_template_runner.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local Executor = require("hotstrings.engine.template_executor")

--- A sink that records what the executor asked of the system.
--- @param overrides table|nil Replacements for single sink functions.
--- @return table sink
--- @return table events
--- @return table timers
local function recording_sink(overrides)
	local events, timers = {}, {}
	local sink = {
		inject = function(erase, atoms)
			events[#events + 1] = { "inject", erase, atoms }
			return { ok = true }
		end,
		caret_steps = function(text) return #text end,
		chord = function(chord) return { mods = {}, key = chord } end,
		notify = function(text) events[#events + 1] = { "notify", text } end,
		beep = function() events[#events + 1] = { "beep" } end,
		open = function(url) events[#events + 1] = { "open", url }; return true end,
		workflow = function(id) events[#events + 1] = { "workflow", id }; return true end,
		after = function(ms, fn) timers[#timers + 1] = { ms = ms, fn = fn }; events[#events + 1] = { "after", ms } end,
	}
	for name, fn in pairs(overrides or {}) do sink[name] = fn end
	return sink, events, timers
end

--- Runs ops and returns the outcome plus what happened.
--- @param ops table Operation list.
--- @param extra table|nil Extra executor options.
--- @param overrides table|nil Sink overrides.
--- @return table outcome
--- @return table events
--- @return table timers
--- @return table finished
local function run(ops, extra, overrides)
	local sink, events, timers = recording_sink(overrides)
	local finished = {}
	local options = { backspace_count = 5, sink = sink, publication = { tag = "destination" },
		on_finished = function(ok, reason) finished[#finished + 1] = { ok = ok, reason = reason } end }
	for key, value in pairs(extra or {}) do options[key] = value end
	return Executor.run(ops, options), events, timers, finished
end

helpers.describe("template executor (hotstring-templates)", function()
	helpers.it("erases the trigger once and types text then chords in one transaction (hotstring-templates)", function()
		local outcome, events, _, finished = run({ { text = "bonjour, ça va" }, { key = "ctrl+a" }, { key = "ctrl+x" }, { key = "ctrl+v" } })
		helpers.assert_eq(outcome.ok, true)
		helpers.assert_eq(#events, 1, "contiguous input operations are one transaction")
		helpers.assert_eq(events[1][2], 5, "the trigger is erased by the first transaction")
		local atoms = events[1][3]
		helpers.assert_eq(atoms[1].text, "bonjour, ça va")
		helpers.assert_eq(atoms[2].chord.key, "ctrl+a")
		helpers.assert_eq(atoms[4].chord.key, "ctrl+v")
		helpers.assert_eq(finished[1].ok, true)
	end)

	helpers.it("hands the destination to the transaction (hotstring-templates)", function()
		local captured
		run({ { text = "x" } }, nil, { inject = function(_, _, publication) captured = publication; return { ok = true } end })
		helpers.assert_eq(captured.tag, "destination", "a focus change must be able to refuse the transaction")
	end)

	helpers.it("pastes through the clipboard atom (hotstring-templates)", function()
		local _, events = run({ { paste = "clip" } })
		helpers.assert_eq(events[1][3][1].paste, "clip")
	end)

	helpers.it("ends the transaction before a side operation and keeps the order (hotstring-templates)", function()
		local _, events = run({ { text = "a" }, { notify = "hi" }, { text = "b" }, { beep = true },
			{ open = "https://example.org/" }, { workflow = "wf_1" }, { text = "c" } })
		local names = {}
		for _, event in ipairs(events) do names[#names + 1] = event[1] end
		helpers.assert_eq(table.concat(names, ","), "inject,notify,inject,beep,open,workflow,inject")
		helpers.assert_eq(events[1][2], 5, "the first transaction erases")
		helpers.assert_eq(events[3][2], 0, "later transactions never erase again")
		helpers.assert_eq(events[2][2], "hi")
		helpers.assert_eq(events[5][2], "https://example.org/")
		helpers.assert_eq(events[6][2], "wf_1")
	end)

	helpers.it("erases the trigger even when the template starts with a side operation (hotstring-templates)", function()
		local _, events = run({ { beep = true }, { text = "z" } })
		helpers.assert_eq(events[1][1], "inject")
		helpers.assert_eq(events[1][2], 5)
		helpers.assert_eq(#events[1][3], 0, "an empty first transaction only erases")
	end)

	helpers.it("waits on a timer without blocking and resumes the rest (hotstring-templates)", function()
		local outcome, events, timers, finished = run({ { text = "a" }, { wait = 500 }, { text = "b" } })
		helpers.assert_eq(outcome.ok, true)
		helpers.assert_eq(outcome.pending, true, "the call returns while the wait is pending")
		helpers.assert_eq(#timers, 1)
		helpers.assert_eq(timers[1].ms, 500)
		helpers.assert_eq(#finished, 0, "nothing is final before the wait ends")
		helpers.assert_eq(#events, 2, "text before the wait landed, the wait is scheduled")
		timers[1].fn()
		helpers.assert_eq(events[3][1], "inject")
		helpers.assert_eq(events[3][2], 0)
		helpers.assert_eq(events[3][3][1].text, "b")
		helpers.assert_eq(finished[1].ok, true)
	end)

	helpers.it("cancels the remainder when the run was superseded during a wait (hotstring-templates)", function()
		local cancelled = false
		local _, events, timers, finished = run({ { text = "a" }, { wait = 100 }, { text = "b" } },
			{ cancelled = function() return cancelled end })
		cancelled = true
		timers[1].fn()
		helpers.assert_eq(#events, 2, "nothing is typed after the cancellation")
		helpers.assert_eq(finished[1].ok, false)
		helpers.assert_eq(finished[1].reason, "cancelled")
	end)

	helpers.it("presses Left once per character after the cursor, terminator included (hotstring-templates)", function()
		local _, events = run({ { text = "Hello " }, { text = "!" }, { cursor = true, after = "!" } }, { terminator = " " })
		local atoms = events[1][3]
		helpers.assert_eq(atoms[#atoms - 1].terminator, " ", "the terminator is typed before the caret moves back")
		helpers.assert_eq(atoms[#atoms].left, 2, "one step for the text after the cursor, one for the terminator")
	end)

	helpers.it("types the replayed terminator last without a cursor (hotstring-templates)", function()
		local _, events = run({ { text = "x" } }, { terminator = "\n" })
		local atoms = events[1][3]
		helpers.assert_eq(atoms[#atoms].terminator, "\n")
	end)

	helpers.it("stops at the failing transaction, names its index and finishes once (hotstring-templates)", function()
		local calls = 0
		local outcome, events, _, finished = run({ { text = "a" }, { notify = "x" }, { text = "b" } }, nil,
			{ inject = function() calls = calls + 1; return calls == 2 and { ok = false, error = "refused" } or { ok = true } end })
		helpers.assert_eq(outcome.ok, false)
		helpers.assert_eq(outcome.error, "refused")
		helpers.assert_eq(outcome.index, 3, "the failing operation is named by its position")
		helpers.assert_eq(finished[1].ok, false)
		helpers.assert_eq(#finished, 1, "the end is reported once")
		helpers.assert_eq(events[1][1], "notify", "the side operation before the failing transaction ran")
	end)

	helpers.it("fails the run when the address cannot be opened or the workflow does not run (hotstring-templates)", function()
		local opened = run({ { open = "https://example.org/" } }, nil, { open = function() return false end })
		helpers.assert_eq(opened.ok, false)
		local flowed = run({ { workflow = "wf" } }, nil, { workflow = function() return false end })
		helpers.assert_eq(flowed.ok, false)
	end)

	helpers.it("fails the run when a chord cannot be resolved (hotstring-templates)", function()
		local outcome = run({ { key = "ctrl+nonsense" } }, nil, { chord = function() error("unknown key", 0) end })
		helpers.assert_eq(outcome.ok, false)
	end)

	helpers.it("refuses an operation it does not know (hotstring-templates)", function()
		local outcome = run({ { teleport = true } })
		helpers.assert_eq(outcome.ok, false)
	end)
end)
