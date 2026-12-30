--- tests/unit/hotstrings/engine/expander/replacement/test_end_character_chains.lua

--- ==============================================================================
--- MODULE: Chains, Actions and Rewrites on an End Character
--- DESCRIPTION:
--- An end-character expansion whose text chains further, one that runs an
--- action, and a longer end-character hotstring over a shorter one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count = Ledger.count
local NNBSP = "\u{202F}"
local eq = helpers.assert_eq
local AUTO = { auto_expand = true }

--- A copy of the flags, since adding an entry consumes them.
local function auto()
	return { auto_expand = AUTO.auto_expand }
end

--- How many characters the last replacement erased.
local function erased(w)
	return w.asked.erase[#w.asked.erase][1]
end

helpers.describe("chain completed by an end character", function()
	helpers.it("takes the whole typed text as its trigger", function()
		Ledger.with(function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "cd", {})
			w.add("xcd", "done", {})
			eq(w.type("xab "), true)
			eq(erased(w), 3)
			eq(w.typed[#w.typed], "done")
			eq(w.state.buffer, "done ")
			eq(w.state.undoable.trigger, "xab")
			eq(w.asked.log_hotstring[1][2], "done")
		end)
	end)
end)

helpers.describe("trigger of an end-character chain", function()
	helpers.it("is the text typed, without a typographic space or an end character", function()
		Ledger.with(function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "cd", {})
			w.add("xcd", "done", {})
			eq(w.type("xab" .. NNBSP .. ":"), true)
			eq(w.state.undoable.trigger, "xab")
		end)
		Ledger.with(function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "cd", auto())
			w.add("xcd", "D", auto())
			w.add("abc", "L", {})
			w.type("xab")
			eq(w.type("c "), true)
			eq(w.state.undoable.trigger, "xabc")
			eq(w.asked.log_hotstring[#w.asked.log_hotstring][1], "abc")
		end)
	end)

	helpers.it("leaves the colon's space out of a longer one's trigger", function()
		Ledger.with(function(w)
			w.state.backspace_restore_enabled = true
			w.add("ab", "cd", auto())
			w.add("xcd", "D", auto())
			w.add("abc" .. NNBSP, "M", {})
			w.add("abc", "N", {})
			w.type("xab")
			eq(w.type("c" .. NNBSP .. ":"), true)
			eq(w.state.undoable.trigger, "xabc")
		end)
	end)

	helpers.it("empties the text when the chain ends on a final entry", function()
		Ledger.with(function(w)
			w.add("ab", "cd", {})
			w.add("xcd", "done", { final_result = true })
			eq(w.type("xab "), true)
			eq(w.state.buffer, "")
		end)
	end)

	helpers.it("tells the AI context how much of the screen a longer one replaced", function()
		Ledger.with(function(w)
			w.add("ab", "XY", auto())
			w.add("abc", "long", {})
			w.type("ab")
			w.state.llm_context_text = "XY"
			eq(w.type("c "), true)
			eq(w.asked.replace_tail[#w.asked.replace_tail][2], 4)
		end)
	end)
end)

helpers.describe("end-character entry that runs an action", function()
	--- Fires an "ab" action entry on `buffer`; answers what was erased and typed.
	local function act(buffer, chars, erase_trigger, ignored)
		local result = {}
		Ledger.with(function(w)
			w.add("ab", "xyz", {})
			local mapping = Ledger.entry(w, "ab")
			mapping.action, mapping.erase_trigger = "open_menu", erase_trigger
			w.state.buffer = buffer
			Ledger.with_actions(function(ran)
				result.fired = w.expander.try_terminator_expand(mapping, chars, 1, ignored)
				result.ran = ran[1] == "open_menu"
			end)
			result.erased, result.typed = erased(w), w.typed[#w.typed]
		end)
		return result
	end

	helpers.it("erases the trigger, its typographic space and an end character on screen", function()
		for _, case in ipairs({ { "ab ", " ", false, 2 }, { "ab" .. NNBSP .. ":", ":", false, 3 },
			{ "ab ", " ", true, 3 } }) do
			local result = act(case[1], case[2], true, case[3])
			eq(result.fired, true)
			eq(result.ran, true)
			eq(result.erased, case[4], case[1])
		end
	end)

	helpers.it("types the held end character back when the trigger is kept", function()
		local result = act("ab ", " ", false, false)
		eq(result.erased, 0)
		eq(result.typed, " xyz")
	end)
end)

helpers.describe("longer end-character hotstring over a shorter one", function()
	helpers.it("rewrites what the shorter one's chain took before it", function()
		for _, ignored in ipairs({ false, true }) do
			Ledger.with(function(w)
				w.add("ab", "cd", auto())
				w.add("xcd", "D", auto())
				w.add("abc", "L", {})
				w.type("xab", ignored)
				eq(w.type("c ", ignored), true)
				eq(w.typed[#w.typed], "xL")
				eq(w.state.buffer, "xL ")
				eq(erased(w), ignored and 3 or 2)
			end)
		end
	end)

	helpers.it("refuses a key output that would have to rewrite that text", function()
		Ledger.with(function(w)
			w.add("ab", "cd", auto())
			w.add("xcd", "D", auto())
			w.add("abc", "y{Left}", {})
			w.type("xab")
			eq(w.type("c "), false)
			eq(count(w, "keys"), 0)
			eq(w.state.buffer, "Dc ")
		end)
	end)

	helpers.it("lets a key output replace a shorter text of the same start", function()
		Ledger.with(function(w)
			w.add("ab", "X", auto())
			w.add("abc", "y{Left}", {})
			w.type("ab")
			eq(w.type("c "), true)
		end)
	end)

	helpers.it("erases exactly what the shorter end-character one left", function()
		Ledger.with(function(w)
			w.add("ab", "XY", {})
			w.add("ab cd", "long", auto())
			eq(w.type("x ab "), true)
			eq(w.type("cd"), true)
			eq(erased(w), 4)
			eq(w.typed[#w.typed], "long")
			eq(w.state.buffer, "x long")
		end)
	end)

	helpers.it("counts no consumed magic key on screen", function()
		Ledger.with(function(w)
			w.add("ab", "XY", {})
			w.add("ab" .. Ledger.STAR .. "cd", "long", auto())
			eq(w.type("ab" .. Ledger.STAR), true)
			eq(w.type("cd"), true)
			eq(erased(w), 3)
		end)
	end)

	helpers.it("remembers no letters under a key output", function()
		Ledger.with(function(w)
			w.add("ab", "AB", auto())
			w.add("abc de", "never", auto())
			w.add("c", "y{Left}", {})
			w.add("c de", "no", auto())
			w.type("ab")
			eq(w.type("c "), true)
			local outputs = #w.typed
			eq(w.type("de"), false)
			eq(#w.typed, outputs)
		end)
	end)
end)
