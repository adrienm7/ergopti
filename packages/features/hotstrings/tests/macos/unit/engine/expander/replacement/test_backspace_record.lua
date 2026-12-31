--- tests/unit/hotstrings/engine/expander/replacement/test_backspace_record.lua

--- ==============================================================================
--- MODULE: The Backspace Right After an Expansion
--- DESCRIPTION:
--- When an expansion keeps something for that Backspace, what the Backspace
--- gives back, what it leaves in the engine's state and what it reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count, STAR = Ledger.count, Ledger.STAR
local eq = helpers.assert_eq

--- A world with the option on and "ab" expanded to "xyz".
local function expanded(flags, body)
	Ledger.with(function(w)
		w.state.backspace_restore_enabled = true
		w.state.backspace_restore_window_ms = 60000
		flags.auto_expand = true
		w.add("ab", "xyz", flags)
		eq(w.type("ab"), true)
		body(w)
	end)
end

helpers.describe("what is kept for the Backspace", function()
	helpers.it("remembers the trigger and whether it is a secret", function()
		for _, private in ipairs({ true, false }) do
			expanded({ is_private = private }, function(w)
				eq(w.state.undoable.trigger, "ab")
				eq(w.state.undoable.typed, "xyz")
				eq(w.state.undoable.is_private, private)
			end)
		end
	end)

	helpers.it("drops the previous record when the next expansion keeps none", function()
		expanded({}, function(w)
			w.state.buffer = ""
			eq(w.type("ab", true), true)
			helpers.assert_nil(w.state.undoable)
		end)
	end)

	helpers.it("keeps nothing once a final expansion has emptied the text", function()
		expanded({ final_result = true }, function(w)
			helpers.assert_nil(w.state.undoable)
		end)
	end)

	helpers.it("leaves the last word typed behind a final expansion", function()
		Ledger.with(function(w)
			local left = {}
			w.state.typed_word = { leave = function(_, _, _, caret) left[#left + 1] = caret end }
			w.add("ab", "xyz", { auto_expand = true, final_result = true })
			eq(w.type("ab"), true)
			eq(w.state.buffer, "")
			eq(left[#left], "here")
		end)
	end)

	helpers.it("keeps nothing for a correction of no word", function()
		Ledger.with(function(w)
			w.state.backspace_restore_enabled = true
			w.state.buffer = "a "
			eq(w.expander.try_dictionary_correction({ word = "", erase = 0, output = "x" }, " ", 1), true)
			helpers.assert_nil(w.state.undoable)
		end)
	end)
end)

helpers.describe("the Backspace that brings the trigger back", function()
	helpers.it("restores the text, its word start and no line start", function()
		expanded({}, function(w)
			local restored = 0
			w.state.typed_word = { restored = function() restored = restored + 1 end, leave = function() end }
			w.state.start_is_line_start, w.state.llm_context_text = true, "xyz"
			eq(w.expander.undo_on_backspace(w.state.undoable), true)
			eq(w.typed[#w.typed], "ab")
			eq(w.state.buffer, "ab")
			eq(count(w, "hide"), 2)
			eq(count(w, "on_complete"), 2)
			eq(w.state.start_is_word_boundary, true)
			eq(w.state.start_is_line_start, false)
			eq(restored, 1)
			eq(count(w, "context_reset"), 1)
			eq(w.asked.undone[1][1], "ab")
			eq(w.asked.begin[#w.asked.begin][1], "undo")
			helpers.assert_contains(table.concat(w.lines, "\n"), "restored the trigger (2 char")
		end)
	end)

	helpers.it("keeps the word start the trigger had", function()
		expanded({}, function(w)
			w.state.undoable.boundary_before = false
			w.state.start_is_word_boundary = true
			w.expander.undo_on_backspace(w.state.undoable)
			eq(w.state.start_is_word_boundary, false)
		end)
	end)

	helpers.it("reports a secret as one and never shows it", function()
		expanded({ is_private = true }, function(w)
			eq(w.expander.undo_on_backspace(w.state.undoable), true)
			eq(w.asked.notify[#w.asked.notify][6], true)
			local lines = table.concat(w.lines, "\n")
			helpers.assert_contains(lines, "restored a private trigger")
			helpers.assert_nil(lines:find("restored the trigger", 1, true))
		end)
	end)

	helpers.it("answers that nothing was restored when the output is refused", function()
		expanded({}, function(w)
			local told = 0
			w.state.undoable.on_undone = function() told = told + 1 end
			w.fail.seal = true
			eq(w.expander.undo_on_backspace(w.state.undoable), false)
			eq(told, 0)
			eq(count(w, "undone"), 0)
		end)
	end)

	helpers.it("only erases for the magic key alone, which is no text", function()
		expanded({}, function(w)
			w.state.undoable.trigger = STAR
			w.typed[#w.typed + 1] = "none"
			eq(w.expander.undo_on_backspace(w.state.undoable), true)
			eq(w.typed[#w.typed], "none")
			local told = w.asked.notify[#w.asked.notify]
			eq(told[1], "")
			eq(told[5], "")
			eq(w.asked.perf_done[#w.asked.perf_done][3], "0 event(s)")
		end)
	end)
end)

helpers.describe("the Backspace that undoes a correction", function()
	helpers.it("tells the dictionary which word it had corrected wrongly", function()
		for _, words in ipairs({ true, false }) do
			local kept = {}
			helpers.with_fresh_modules({ "dictionary.engine.dictionary_layer" }, function()
				package.loaded["dictionary.engine.dictionary_layer"] = { undone = function(word) kept[#kept + 1] = word end }
				Ledger.with(function(w)
					w.state.backspace_restore_enabled = true
					w.state.backspace_restore_window_ms = 60000
					w.state.buffer = "teh "
					eq(w.expander.try_dictionary_correction({ word = "teh", output = "the", erase = 3, words = words }, " ", 1), true)
					eq(w.expander.undo_on_backspace(w.state.undoable), true)
				end)
			end)
			eq(kept, words and { "teh" } or {})
		end
	end)
end)

helpers.describe("an edit asked before the engine is ready", function()
	helpers.it("is refused under its own name", function()
		Ledger.with(function(w)
			package.loaded["hotstrings.engine.expander.expander"] = nil
			local bare = require("hotstrings.engine.expander.expander")
			local asks = {
				perform_text_replacement = function() return bare.perform_text_replacement(1) end,
				undo_on_backspace = function() return bare.undo_on_backspace({}) end,
				resolve_magic_action = function() return bare.resolve_magic_action("a") end,
				try_auto_expand = function() return bare.try_auto_expand({}, 1, false) end,
				try_repeat_feature = function() return bare.try_repeat_feature("a") end,
				apply_typography = function() return bare.apply_typography({}, "a") end,
				apply_dictionary_completion = function() return bare.apply_dictionary_completion({}, "a") end,
			}
			for name, ask in pairs(asks) do
				eq(ask() or false, false, name)
				helpers.assert_contains(w.errors[#w.errors], "'" .. name .. "' called before M.init()")
				helpers.assert_contains(w.errors[#w.errors], "dependencies not initialized")
			end
		end)
	end)
end)
