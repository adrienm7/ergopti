--- tests/unit/hotstrings/engine/expander/replacement/test_action_entries.lua

--- ==============================================================================
--- MODULE: Hotstrings That Run an Action
--- DESCRIPTION:
--- What an entry with an action leaves behind: its action asked, the text it
--- keeps, and an engine that no longer reads what stood before the caret.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count = Ledger.count
local eq = helpers.assert_eq

--- Runs a case over an "ab" entry carrying an action; `ran` collects the actions.
local function with_action(body)
	Ledger.with(function(w)
		Ledger.add_all(w, { { "ab", "cd", { auto_expand = true } }, { "cd", "done", { auto_expand = true } } })
		local mapping = Ledger.entry(w, "ab")
		mapping.action, mapping.erase_trigger = "open_menu", true
		Ledger.with_actions(function(ran) body(w, mapping, ran) end)
	end)
end

helpers.describe("a hotstring that runs an action", function()
	helpers.it("types its own output, never a chained one, then runs the action", function()
		with_action(function(w, _, ran)
			eq(w.type("ab"), true)
			eq(w.typed[#w.typed], "cd")
			eq(ran[1], "open_menu")
		end)
	end)

	helpers.it("forgets the text before the caret", function()
		with_action(function(w)
			local left
			w.state.typed_word = { leave = function(_, text, cut, caret) left = left or { text, cut, caret } end }
			w.state.llm_context_text = "ab"
			eq(w.type("ab"), true)
			eq(w.state.buffer, "")
			eq(w.state.start_is_word_boundary, false)
			eq(left[1], "")
			eq(left[3], "unsure")
			eq(count(w, "context_reset"), 1)
		end)
	end)

	helpers.it("keeps no context to reset when none was read", function()
		with_action(function(w)
			eq(w.type("ab"), true)
			eq(count(w, "context_reset"), 0)
		end)
	end)

	helpers.it("types back the held key when the trigger is kept", function()
		with_action(function(w, mapping)
			mapping.erase_trigger = false
			eq(w.type("ab"), true)
			eq(w.typed[#w.typed], "bcd")
		end)
	end)
end)

helpers.describe("caret moved by a key output", function()
	helpers.it("is reported as gone", function()
		Ledger.with(function(w)
			local left
			w.state.typed_word = { leave = function(_, text, _, caret) left = left or { text, caret } end }
			w.add("ab", "x{Left}", { auto_expand = true })
			eq(w.type("ab"), true)
			eq(left[1], "")
			eq(left[2], "unsure")
		end)
	end)
end)
