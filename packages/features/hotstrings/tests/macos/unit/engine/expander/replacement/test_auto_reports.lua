--- tests/unit/hotstrings/engine/expander/replacement/test_auto_reports.lua

--- ==============================================================================
--- MODULE: What an Immediate Expansion Tells
--- DESCRIPTION:
--- The AI context, the statistics and the log after an immediate expansion, and
--- an event that carries text before its trigger.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count, first_error = Ledger.count, Ledger.first_error
local eq = helpers.assert_eq

--- Registers "ab" and runs its immediate path over `buffer`.
local function fire(w, buffer, char_len, flags, output)
	flags = flags or {}
	flags.auto_expand = true
	w.add("ab", output or "xyz", flags)
	w.state.buffer = buffer
	return w.expander.try_auto_expand(w.state.mappings[1], char_len or 1, false)
end

helpers.describe("AI context after an immediate expansion", function()
	helpers.it("swaps the trigger for plain text and forgets after a key", function()
		for output, resets in pairs({ xyz = 0, ["x{Left}"] = 1 }) do
			Ledger.with(function(w)
				w.state.llm_context_text = "ab"
				eq(fire(w, "ab", 1, {}, output), true)
				eq(count(w, "context_reset"), resets, output)
				eq(count(w, "replace_tail"), 1 - resets, output)
				if resets == 0 then
					eq(w.asked.replace_tail[1][2], 2)
					eq(w.asked.replace_tail[1][3], "xyz")
				end
			end)
		end
	end)

	helpers.it("leaves a context that was never read alone", function()
		Ledger.with(function(w)
			eq(fire(w, "ab"), true)
			eq(count(w, "replace_tail") + count(w, "context_reset"), 0)
		end)
	end)

	helpers.it("files the expansion under its group", function()
		Ledger.with(function(w)
			eq(fire(w, "ab", 1, { group = "mine" }), true)
			eq(w.asked.notify[1][4], "mine")
		end)
	end)
end)

helpers.describe("private immediate expansion", function()
	helpers.it("says that one fired", function()
		Ledger.with(function(w)
			eq(fire(w, "ab", 1, { is_private = true }), true)
			helpers.assert_contains(table.concat(w.lines, "\n"), "Auto-expand: private mapping fired")
		end)
	end)

	helpers.it("fires without any statistics", function()
		Ledger.with(function(w)
			eq(fire(w, "ab", 1, { is_private = true }), true)
		end, { no_metrics = true })
	end)
end)

helpers.describe("text delivered in the same event as the trigger", function()
	helpers.it("types it again before the replacement", function()
		Ledger.with(function(w)
			eq(fire(w, "xab", 3), true)
			eq(w.asked.keys[1][1], "x")
			eq(w.asked.notify[1][1], "xxyz")
			eq(w.asked.perf_done[1][3], "4 event(s)")
		end)
	end)

	helpers.it("types nothing when that text cannot be sent", function()
		Ledger.with(function(w)
			w.fail.keys = true
			eq(fire(w, "xab", 3), false)
			helpers.assert_contains(first_error(w), "composite event prefix could not be dispatched")
		end)
	end)

	helpers.it("refuses an event longer than the whole text", function()
		Ledger.with(function(w)
			eq(fire(w, "ab", 5), false)
			eq(count(w, "erase"), 0)
		end)
	end)
end)

helpers.describe("auto expansion without the statistics", function()
	helpers.it("still types the output", function()
		Ledger.with(function(w)
			Ledger.add_all(w, { { "ab", "xyz", { auto_expand = true } } })
			helpers.assert_eq(w.type("ab"), true)
			helpers.assert_eq(w.typed[#w.typed], "xyz")
		end, { no_metrics = true })
	end)
end)
