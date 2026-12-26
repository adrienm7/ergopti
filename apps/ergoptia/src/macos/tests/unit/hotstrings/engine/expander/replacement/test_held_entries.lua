--- tests/unit/hotstrings/engine/expander/replacement/test_held_entries.lua

--- ==============================================================================
--- MODULE: Entries That Win Without Typing Yet
--- DESCRIPTION:
--- What an unchanged text, an expired delay and a wait for a longer hotstring
--- answer, and how a longer hotstring takes a shorter one's text back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count = Ledger.count
local eq = helpers.assert_eq
local AUTO = { auto_expand = true }

--- A copy of the flags, since adding an entry consumes them.
local function auto(extra)
	local flags = { auto_expand = true }
	for key, value in pairs(extra or {}) do flags[key] = value end
	return flags
end

--- The entry for "ab" as typed, its text put in the buffer.
local function first(w, buffer)
	w.state.buffer = buffer
	return Ledger.entry(w, "ab")
end

helpers.describe("an entry that changes nothing", function()
	helpers.it("hides the preview unless the window is ignored", function()
		for _, ignored in ipairs({ false, true }) do
			for _, final in ipairs({ false, true }) do
				Ledger.with(function(w)
					w.add("ab", "ab", auto({ final_result = final }))
					local fired, reason = w.expander.try_auto_expand(first(w, "ab"), 1, ignored)
					eq(fired, false)
					eq(reason, final and "noop_final" or "noop")
					eq(count(w, "hide"), ignored and 0 or 1)
					if not ignored then eq(w.asked.hide[1][1].forced, true) end
				end)
				Ledger.with(function(w)
					w.add("ab", "ab", { final_result = final })
					local fired, reason = w.expander.try_terminator_expand(first(w, "ab "), " ", 1, ignored)
					eq(fired, false)
					eq(reason, final and "noop_final" or "noop")
					eq(count(w, "hide"), ignored and 0 or 1)
					if not ignored then eq(w.asked.hide[1][1].forced, true) end
				end)
			end
		end
	end)
end)

helpers.describe("an entry that may not fire yet", function()
	helpers.it("says its delay expired", function()
		Ledger.with(function(w)
			w.add("ab", "xyz", {})
			local fired, reason = w.expander.try_terminator_expand(first(w, "ab "), " ", 1, false, nil,
				function() return false end)
			eq(fired, false)
			eq(reason, "expired")
		end)
	end)

	helpers.it("says it waits when its key output has a longer rival", function()
		Ledger.with(function(w)
			w.add("ab", "x{Left}", AUTO)
			w.add("abc", "long", auto())
			local fired, reason = w.expander.try_auto_expand(first(w, "ab"), 1, false)
			eq(fired, false)
			eq(reason, "waiting")
		end)
		Ledger.with(function(w)
			w.add("ab", "x{Left}", {})
			w.add("ab cd", "long", auto())
			local fired, reason = w.expander.try_terminator_expand(first(w, "ab "), " ", 1, false)
			eq(fired, false)
			eq(reason, "waiting")
		end)
	end)

	helpers.it("types plain text at once although a longer hotstring is possible", function()
		Ledger.with(function(w)
			w.add("ab", "XY", auto())
			w.add("abc", "long", auto())
			eq(w.type("ab"), true)
			eq(w.typed[#w.typed], "XY")
		end)
	end)
end)

helpers.describe("a longer hotstring over a shorter one", function()
	helpers.it("rewrites what the shorter one's chain took before it", function()
		Ledger.with(function(w)
			w.add("ab", "cd", auto())
			w.add("xcd", "D", auto())
			w.add("abc", "L", auto())
			eq(w.type("xab"), true)
			eq(w.typed[#w.typed], "D")
			eq(w.type("c"), true)
			eq(w.typed[#w.typed], "xL")
			eq(w.state.buffer, "xL")
		end)
	end)

	helpers.it("lets a key output replace a shorter text of the same start", function()
		Ledger.with(function(w)
			w.add("ab", "X", auto())
			w.add("abc", "y{Left}", auto())
			w.type("ab")
			eq(w.type("c"), true)
			eq(count(w, "keys"), 0)
		end)
	end)

	helpers.it("tells the AI context how much of the screen it replaced", function()
		Ledger.with(function(w)
			w.add("ab", "XY", auto())
			w.add("abc", "long", auto())
			w.type("ab")
			w.state.llm_context_text = "XY"
			eq(w.type("c"), true)
			local told = w.asked.replace_tail[1]
			eq(told[2], 3)
			eq(told[3], "long")
		end)
	end)

	helpers.it("remembers the letters under a key output typed over a shorter text", function()
		Ledger.with(function(w)
			w.add("ab", "AB", auto())
			w.add("abcde", "never", auto())
			w.add("c", "y{Left}", auto({ priority = 50 }))
			w.add("cd", "no", auto())
			w.type("ab")
			eq(w.type("c"), true)
			local outputs = #w.typed
			eq(w.type("d"), false)
			eq(#w.typed, outputs)
		end)
	end)
end)
