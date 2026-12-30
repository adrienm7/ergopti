--- tests/unit/dictionary/test_dictionary_layer_words_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Typed Word And Correction
--- DESCRIPTION:
--- Holds the word the layer reads back and every answer of a correction: the
--- complete result handed to the daemon and the order of the reasons that keep
--- it silent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local new_state = Fixture.new_state
local new_layer = Fixture.new_layer
local ready = Fixture.ready
local is_end = Fixture.is_end
local finished = Fixture.finished
local results = Fixture.results





-- =============================
-- =============================
-- ======= 1/ Typed word =======
-- =============================
-- =============================

helpers.describe("dictionary layer typed word, exactly", function()
	local layer = new_layer(new_state())

	helpers.it("dictionary layer reads the word back to its start", function()
		local cases = {
			{ "tres", true, false, { n = 1, "tres" } },
			{ "tres ", true, true, { n = 1, "tres" } },
			{ " tres", false, false, { n = 1, "tres" } },
			{ "a, été", false, false, { n = 1, "été" } },
			{ "é’à ", false, true, { n = 1, "à" } },
			{ "x", true, false, { n = 1, "x" } },
			{ "tres", false, false, { n = 2, nil, "word_start_unseen" } },
			{ "tres ", false, true, { n = 2, nil, "word_start_unseen" } },
			{ "", false, false, { n = 2, nil, "word_start_unseen" } },
			{ "", true, false, { n = 2, nil, "empty" } },
			{ " ", true, true, { n = 2, nil, "empty" } },
			{ "a ", false, false, { n = 2, nil, "empty" } },
			{ "a  ", false, true, { n = 2, nil, "empty" } },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(results(layer.word_before(case[1], case[2], is_end, case[3])), case[4],
				string.format("%q, boundary %s, ended %s", case[1], tostring(case[2]), tostring(case[3])))
		end
	end)

	helpers.it("dictionary layer keeps every code point whole, from the first to the last", function()
		local extremes = "\0\1\127\194\128\244\143\191\191"
		local seen = {}
		local word = layer.word_before(" " .. extremes, false, function(ch) seen[#seen + 1] = ch; return ch == " " end, false)
		helpers.assert_eq(word, extremes)
		helpers.assert_eq(seen, { "\244\143\191\191", "\194\128", "\127", "\1", "\0", " " })
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Correction =======
-- =============================
-- =============================

helpers.describe("dictionary layer correction, exactly", function()
	helpers.it("dictionary correction hands the daemon a complete hotstring result", function()
		local layer, state = ready()
		helpers.assert_eq(results(layer.correction(finished("on tres "))), { n = 1, {
			trigger = "tres", typed_trigger = "tres", replacement = "très", backspace_count = 5, terminator = " ",
			end_char = true, consume_terminator = false, replay_terminator = " ", final_result = false,
			group = "ledger_category", section = "ledger_section", is_private = false,
			dictionary = { kind = "accent", language = "fr", word = "tres" },
		} })
		helpers.assert_eq(state.calls, {
			{ n = 2, "typed_languages", "gedit" },
			{ n = 4, "active_languages", { "fr" }, { "en" }, { "en", "fr" } },
			{ n = 3, "correct", "tres", { source = "active" } },
		})
		helpers.assert_eq(state.lines, { "debug dictionary.layer Correction (accent, fr): 4 char(s) replaced." })
	end)

	helpers.it("dictionary correction erases an end character by its code points, not its bytes", function()
		local layer = ready()
		local spaced = layer.correction(finished("tres\226\128\175", { terminator = "\226\128\175" }))
		helpers.assert_eq(spaced.backspace_count, 5, "a narrow no-break space is one character of three bytes")
		helpers.assert_eq(spaced.terminator, "\226\128\175")
		helpers.assert_eq(spaced.replay_terminator, "\226\128\175")
		helpers.assert_eq(layer.correction(finished("tres ;", { terminator = " ;" })).backspace_count, 6)
	end)

	helpers.it("dictionary correction never follows an apostrophe, nor Enter or Tab once they are typed", function()
		local layer, state = ready()
		for _, terminator in ipairs({ "'", "’", "\n", "\r", "\t" }) do
			helpers.assert_eq(results(layer.correction(finished("tres ", { terminator = terminator }))),
				{ n = 2, nil, "not_a_word_end" }, string.format("%q", terminator))
		end
		helpers.assert_eq(state.calls, {}, "the engine is not asked")
	end)

	helpers.it("dictionary correction gives its first reason for staying silent", function()
		local layer, state = ready(function(state) state.settings.disabled_apps = { "Other", "Gimp", "kitty" } end)
		local cases = {
			{ { preview_showing = true, blocked = true, terminator = "'", app_id = "kitty" }, "preview_shown" },
			{ { blocked = true, terminator = "'", app_id = "kitty" }, "protected_field" },
			{ { terminator = "'", app_id = "kitty" }, "excluded_app" },
			{ { app_id = "gimp" }, "disabled_app" },
			{ { app_id = "GIMP" }, "disabled_app" },
			{ { terminator = "'", at_boundary = false }, "word_start_unseen" },
			{ { terminator = "'", buffer = " " }, "empty" },
			{ { terminator = "'" }, "not_a_word_end" },
			{ { buffer = "xyz " }, "no_candidate" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(results(layer.correction(finished("tres ", case[1]))), { n = 2, nil, case[2] }, case[2])
		end
		state.settings.correct = "off"
		helpers.assert_eq(results(layer.correction(finished("tres "))), { n = 2, nil, "off" })
		helpers.assert_eq(state.lines, {}, "a silent answer logs no correction")
	end)

	helpers.it("dictionary correction works in an unlisted application and in an unknown one", function()
		-- A blank entry names no application: it must not stand for the unknown one.
		local layer, state = ready(function(state) state.settings.disabled_apps = { "gimp", " " } end)
		helpers.assert_eq(layer.correction(finished("tres ", { app_id = "gedit" })).replacement, "très")
		Recorder.take(state.calls)
		helpers.assert_eq(layer.correction(finished("tres ", { app_id = false })).replacement, "très")
		helpers.assert_eq(state.calls[1], { n = 2, "typed_languages", nil })
	end)
end)
