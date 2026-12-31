--- tests/unit/hotstrings/engine/expander/replacement/test_end_character_reports.lua

--- ==============================================================================
--- MODULE: What an End-Character Expansion Tells
--- DESCRIPTION:
--- The text typed back, the AI context, the Backspace record, the statistics
--- and the log after an expansion that an end character completed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count, STAR = Ledger.count, Ledger.STAR
local NNBSP = "\u{202F}"
local eq = helpers.assert_eq

--- Registers "ab" → xyz and completes it with the end of `buffer`.
local function fire(w, buffer, chars, flags, output)
	w.state.backspace_restore_enabled = true
	w.add("ab", output or "xyz", flags or {})
	w.state.buffer = buffer
	return w.expander.try_terminator_expand(Ledger.entry(w, "ab"), chars, 1, false)
end

helpers.describe("end character typed after the text", function()
	helpers.it("is part of what was typed, and of the Backspace record", function()
		Ledger.with(function(w)
			eq(fire(w, "one ab ", " "), true)
			local told = w.asked.notify[1]
			eq(told[1], "xyz ")
			eq(told[5], "xyz ")
			eq(w.asked.perf_done[1][3], "4 event(s)")
			eq(w.state.undoable.typed, "xyz ")
			eq(w.state.undoable.buffer_before, "one ")
		end)
	end)

	helpers.it("leaves no trace once the magic key is consumed", function()
		Ledger.with(function(w)
			eq(fire(w, "ab" .. STAR, STAR), true)
			eq(w.asked.notify[1][1], "xyz")
			eq(w.state.undoable.typed, "xyz")
		end)
	end)
end)

helpers.describe("AI context after an end-character expansion", function()
	helpers.it("swaps the trigger, its end character and a typographic space", function()
		for _, case in ipairs({ { "ab ", " ", 3, "xyz " }, { "ab" .. NNBSP .. ":", ":", 4, "xyz:" },
			{ "ab" .. STAR, STAR, 3, "xyz" } }) do
			Ledger.with(function(w)
				w.state.llm_context_text = "ab"
				eq(fire(w, case[1], case[2]), true)
				eq(w.asked.replace_tail[1][2], case[3])
				eq(w.asked.replace_tail[1][3], case[4])
				eq(count(w, "context_reset"), 0)
			end)
		end
	end)

	helpers.it("forgets it after a key output", function()
		Ledger.with(function(w)
			w.state.llm_context_text = "ab"
			eq(fire(w, "ab ", " ", {}, "x{Left}"), true)
			eq(count(w, "context_reset"), 1)
			eq(count(w, "replace_tail"), 0)
		end)
	end)

	helpers.it("leaves a context that was never read alone", function()
		for _, output in ipairs({ "xyz", "x{Left}" }) do
			Ledger.with(function(w)
				eq(fire(w, "ab ", " ", {}, output), true)
				eq(count(w, "context_reset") + count(w, "replace_tail"), 0)
			end)
		end
	end)

	helpers.it("files it under its group", function()
		Ledger.with(function(w)
			eq(fire(w, "ab ", " ", { group = "mine" }), true)
			eq(w.asked.notify[1][4], "mine")
		end)
	end)
end)

helpers.describe("statistics and log of an end-character expansion", function()
	helpers.it("keeps a secret out of both and says one fired", function()
		Ledger.with(function(w)
			eq(fire(w, "ab ", " ", { is_private = true }), true)
			eq(w.asked.log_private[1][1], "ab")
			eq(w.asked.log_private[1][2], "xyz")
			eq(count(w, "log_hotstring"), 0)
			helpers.assert_contains(table.concat(w.lines, "\n"), "Terminator-expand: private mapping fired")
		end)
	end)

	helpers.it("records a public one", function()
		Ledger.with(function(w)
			eq(fire(w, "ab ", " "), true)
			eq(w.asked.log_hotstring[1][1], "ab")
			eq(count(w, "log_private"), 0)
			helpers.assert_contains(table.concat(w.lines, "\n"), "debug Terminator-expand:")
		end)
	end)

	helpers.it("fires a secret without any statistics", function()
		Ledger.with(function(w)
			eq(fire(w, "ab ", " ", { is_private = true }), true)
		end, { no_metrics = true })
	end)
end)
