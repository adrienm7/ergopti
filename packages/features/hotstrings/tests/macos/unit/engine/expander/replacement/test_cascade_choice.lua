--- tests/unit/hotstrings/engine/expander/replacement/test_cascade_choice.lua

--- ==============================================================================
--- MODULE: Which Hotstring Chains
--- DESCRIPTION:
--- Which entry an expansion's own text completes, which entries end the chain,
--- and what the expansion delay is asked for each further step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local NNBSP = "\u{202F}"
local eq = helpers.assert_eq

--- Types `text` over `entries` ({ trigger, output, flags }) and answers the output.
local function output(text, entries, before)
	local typed
	Ledger.with(function(w)
		w.state.CASCADE_MAX_ARROWS = 3
		Ledger.add_all(w, entries)
		if before then before(w) end
		eq(w.type(text), true)
		typed = w.typed[#w.typed]
	end)
	return typed
end

local AUTO = { auto_expand = true }

helpers.describe("entry an expansion's text completes", function()
	helpers.it("looks past an immediate entry that does not match", function()
		eq(output("ab", { { "ab", "cd", AUTO }, { "zzd", "no", { auto_expand = true, priority = 5 } },
			{ "cd", "done", AUTO } }), "done")
	end)

	helpers.it("stops at an entry that changes nothing", function()
		eq(output("ab ", { { "ab", "cd" }, { "cd ", "cd ", AUTO }, { "d", "Z" } }), "cd")
	end)

	helpers.it("looks past an end-character entry that does not match", function()
		eq(output("ab ", { { "ab", "cd" }, { "zzd", "no", { priority = 50 } }, { "cd", "done" } }), "done")
	end)

	helpers.it("looks past an end-character word the text only ends like", function()
		eq(output("zab ", { { "ab", "cd" }, { "cd", "no", { is_word = true, priority = 50 } },
			{ "d", "Z" } }), "cZ")
	end)

	helpers.it("treats a space before a colon as punctuation, not as the trigger's end", function()
		eq(output("ab:", { { "ab", "c" .. NNBSP }, { "c" .. NNBSP, "LITERAL" } }), "c" .. NNBSP)
	end)

	helpers.it("accepts an output that erases everything", function()
		eq(output("ab", { { "ab", "", AUTO }, { "b", "no" } }), "")
		eq(output("ab ", { { "ab", "" } }), "")
	end)
end)

helpers.describe("entries that never start a chain", function()
	for name, flags in pairs({ final = { final_result = true }, private = { is_private = true } }) do
		helpers.it("types a " .. name .. " entry's own output", function()
			flags.auto_expand = true
			eq(output("ab", { { "ab", "cd", flags }, { "cd", "done", AUTO } }), "cd")
		end)
	end
end)

--- The delay each further step was asked: { elapsed, multiplier } per step.
local function delays(text, entries, multiplier)
	local asked = {}
	output(text, entries, function(w)
		w.state.cascade_elapsed, w.state.cascade_complex_mult = 9, multiplier
		w.state.mapping_delay_remaining = function(_, elapsed, mult)
			asked[#asked + 1] = { elapsed, mult }
			return true
		end
	end)
	return asked
end

helpers.describe("delay of a further step", function()
	helpers.it("lets a step built on produced text through at once", function()
		local asked = delays("xab", { { "ab", "cd", AUTO }, { "xcd", "done", AUTO } })
		eq(asked[1][1], 0)
		eq(asked[1][2], 1)
	end)

	helpers.it("measures the real gap when the character before the expander was typed", function()
		local asked = delays("xab", { { "ab", "d", AUTO }, { "xd", "done", AUTO } }, 4)
		eq(asked[1][1], 9)
		eq(asked[1][2], 4)
	end)

	helpers.it("measures the real gap for a step with no character before its expander", function()
		eq(delays("ab", { { "ab", "d", AUTO }, { "d", "done", AUTO } })[1][1], 9)
	end)

	helpers.it("counts a first produced character as produced", function()
		eq(delays("ab", { { "ab", "cd", AUTO }, { "cd", "done", AUTO } })[1][1], 0)
	end)

	helpers.it("counts only the untouched bytes as typed", function()
		eq(delays("wxab", { { "ab", "cd", AUTO }, { "xcd", "done", AUTO } })[1][1], 0)
		eq(delays("wxab", { { "ab", "d", AUTO }, { "xd", "done", AUTO } })[1][1], 9)
	end)
end)

helpers.describe("delay of a step before any key time is known", function()
	helpers.it("is asked with no elapsed time", function()
		local asked
		output("ab", { { "ab", "d", AUTO }, { "d", "done", AUTO } }, function(w)
			w.state.cascade_elapsed = nil
			w.state.mapping_delay_remaining = function(_, elapsed) asked = elapsed return true end
		end)
		eq(asked, 0)
	end)
end)

helpers.describe("immediate entry held by a final one", function()
	--- Whether "ab" fires once `adjust` has edited the two entries.
	local function fires(final_trigger, adjust)
		local fired
		Ledger.with(function(w)
			w.add("ab", "now", { auto_expand = true })
			w.add(final_trigger, "later", { final_result = true, priority = 30 })
			local now
			for _, m in ipairs(w.state.mappings) do
				if m.auto then now = m end
			end
			-- Every casing of the final entry is registered apart.
			for _, m in ipairs(w.state.mappings) do
				if not m.auto then adjust(now, m) end
			end
			w.state.buffer = "ab"
			fired = w.expander.try_auto_expand(now, 1, false)
		end)
		return fired
	end

	helpers.it("ignores a longer final entry the text does not complete", function()
		eq(fires("xb", function() end), true)
		eq(fires("ab", function() end), false)
	end)

	helpers.it("reads a missing priority as zero on both sides", function()
		eq(fires("ab", function(now, later) now.priority, later.priority = nil, 1 end), false)
		eq(fires("ab", function(now, later) now.priority, later.priority = 0, nil end), true)
	end)
end)
