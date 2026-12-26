--- tests/unit/hotstrings/engine/expander/replacement/test_repeat_and_dictionary.lua

--- ==============================================================================
--- MODULE: Repeat Key, Corrections and Completions
--- DESCRIPTION:
--- When the magic key may repeat a letter, and what a dictionary correction or
--- completion types, keeps, reports and refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count, STAR = Ledger.count, Ledger.STAR
local eq = helpers.assert_eq

--- Whether the key `magic` repeats at the end of `buffer`.
local function repeats(buffer, magic)
	local fired, warned
	Ledger.with(function(w)
		w.state.is_repeat_feature_enabled = function() return true end
		w.state.magic_key = magic or STAR
		w.state.buffer = buffer
		fired = w.expander.try_repeat_feature(magic or STAR, false)
		warned = table.concat(w.lines, "\n"):find("warn ", 1, true) ~= nil
	end)
	return fired, warned
end

helpers.describe("when the magic key repeats", function()
	helpers.it("needs a letter before the one it repeats", function()
		eq(repeats("ab" .. STAR), true)
		eq(repeats("c" .. STAR), false)
	end)

	helpers.it("refuses an empty text quietly", function()
		local fired, warned = repeats("")
		eq(fired, false)
		eq(warned, false)
	end)

	helpers.it("never repeats a letter magic key typed twice", function()
		eq(repeats("ajj", "j"), false)
	end)

	helpers.it("swaps the key for the letter in a context that was read", function()
		for _, read in ipairs({ true, false }) do
			Ledger.with(function(w)
				w.state.is_repeat_feature_enabled = function() return true end
				w.state.llm_context_text = read and "ab" or nil
				w.state.buffer = "ab" .. STAR
				eq(w.expander.try_repeat_feature(STAR, false), true)
				eq(count(w, "replace_tail"), read and 1 or 0)
				if read then eq(w.asked.replace_tail[1][3], "b") end
			end)
		end
	end)
end)

--- A correction of "teh" ready to be sent over `buffer`.
local function correct(w, buffer)
	w.state.backspace_restore_enabled = true
	w.state.buffer = buffer
	return w.expander.try_dictionary_correction({ word = "teh", output = "the", erase = 3,
		section = "fixes" }, " ", 1)
end

helpers.describe("dictionary correction", function()
	helpers.it("types the word and its end character and keeps the way back", function()
		for _, buffer in ipairs({ "teh ", "so teh " }) do
			Ledger.with(function(w)
				eq(correct(w, buffer), true, buffer)
				eq(w.state.buffer, buffer:gsub("teh", "the"))
				local told = w.asked.notify[1]
				eq(told[1], "the ")
				eq(told[2], "hotstring")
				eq(told[4], "fixes")
				eq(told[5], "the ")
				eq(told[6], false)
				eq(w.asked.perf_done[1][3], "4 event(s)")
				eq(count(w, "hide"), 1)
				local undo = w.state.undoable
				eq(undo.trigger, "teh")
				eq(undo.typed, "the ")
				eq(undo.replayed, " ")
				eq(undo.is_private, false)
			end)
		end
	end)

	helpers.it("swaps the word in a context that was read", function()
		Ledger.with(function(w)
			w.state.llm_context_text = "teh"
			correct(w, "teh ")
			eq(w.asked.replace_tail[1][2], 4)
			eq(w.asked.replace_tail[1][3], "the ")
		end)
		Ledger.with(function(w)
			correct(w, "teh ")
			eq(count(w, "replace_tail"), 0)
		end)
	end)

	helpers.it("refuses a word the text no longer ends with", function()
		for _, buffer in ipairs({ "ten ", "eh " }) do
			Ledger.with(function(w)
				eq(correct(w, buffer), false, buffer)
				eq(count(w, "erase"), 0)
				helpers.assert_contains(Ledger.first_error(w), "no longer ends with the corrected word")
			end)
		end
	end)

	helpers.it("keeps no way back when its output is refused", function()
		Ledger.with(function(w)
			w.fail.seal = true
			eq(correct(w, "teh "), false)
			helpers.assert_nil(w.state.undoable)
		end)
	end)
end)

--- Accepts `completion` shown over "eve".
local function complete(w, completion, shown)
	w.state.buffer = "eve"
	return w.expander.apply_dictionary_completion(completion, shown or "eve")
end

helpers.describe("dictionary completion", function()
	helpers.it("types the missing letters, or the whole word over the prefix", function()
		for _, case in ipairs({ { { suffix = "nt", section = "words" }, 0, "event" },
			{ { erase = 3, output = "Events", section = "words" }, 3, "Events" } }) do
			Ledger.with(function(w)
				eq(complete(w, case[1]), true)
				eq(w.asked.erase[1][1], case[2])
				eq(w.state.buffer, case[3])
				local told = w.asked.notify[1]
				eq(told[2], "hotstring")
				eq(told[4], "words")
				eq(told[6], false)
				eq(count(w, "hide"), 1)
				eq(count(w, "replace_tail"), 0)
			end)
		end
	end)

	helpers.it("adds the letters to a context that was read", function()
		Ledger.with(function(w)
			w.state.llm_context_text = "eve"
			complete(w, { suffix = "nt" })
			eq(w.asked.replace_tail[1][2], 0)
			eq(w.asked.replace_tail[1][3], "nt")
		end)
	end)

	helpers.it("warns and types nothing once the text changed", function()
		Ledger.with(function(w)
			eq(complete(w, { suffix = "nt" }, "ev"), false)
			eq(count(w, "erase"), 0)
			helpers.assert_contains(table.concat(w.lines, "\n"), "warn Dictionary completion refused")
		end)
	end)

	helpers.it("refuses to erase more than the text holds", function()
		Ledger.with(function(w)
			eq(complete(w, { erase = 9, output = "event" }), false)
			eq(count(w, "erase"), 0)
			helpers.assert_contains(Ledger.first_error(w), "Dictionary completion refused")
		end)
	end)

	helpers.it("answers that nothing was applied when its output is refused", function()
		Ledger.with(function(w)
			w.fail.seal = true
			eq(complete(w, { suffix = "nt" }), false)
		end)
	end)
end)
