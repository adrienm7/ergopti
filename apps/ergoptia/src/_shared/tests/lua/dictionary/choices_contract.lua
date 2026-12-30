--- _shared/tests/lua/dictionary/choices_contract.lua

--- ==============================================================================
--- MODULE: Word Settings Contract (Shared)
--- DESCRIPTION:
--- What the settings of the dictionary group mean on macOS and Linux
--- (_shared/dictionary/engine/choices.lua): when the words are needed, which
--- ends of a word correct it, what the engine is told, and what the bubble
--- under the caret offers. Windows holds the same cases in
--- windows/dictionary/engine/choices.ahk.
--- ==============================================================================

local Choices = require("dictionary.engine.choices")

local LEDGER = { category = "category", correction_section = "correction", completion_section = "completion",
	accept_label_key = "key" }
local CONSTANTS = { ledger = LEDGER, completion = { min_prefix_length = 3, min_extra_letters = 2 } }

--- The settings of a case over those that correct and complete.
local function settings_with(changes)
	local settings = { correct = "auto", correct_send = true, grammar = true, completion = true, learn = true, learn_times = 2,
		learn_next = true, words_bold = "normal", words_mild = false }
	for name, value in pairs(changes or {}) do settings[name] = value end
	return settings
end

--- A word engine that answers what a case says, and what it was asked.
local function engine(answers)
	local asked = {}
	local function answering(name)
		return function(...)
			asked[#asked + 1] = { name, ... }
			return answers[name]
		end
	end
	return { offer = answering("offer"), best_ending = answering("best_ending"), next_word = answering("next_word"),
		learn = answering("learn") }, asked
end

local function when_cases(helpers)
	helpers.it("needs the words only to correct, to offer or to complete", function()
		for _, case in ipairs({ { "auto", false, true }, { "offer", false, true }, { "off", true, true },
			{ "off", false, false } }) do
			local settings = settings_with({ correct = case[1], completion = case[2] })
			helpers.assert_eq(Choices.needs_words(settings), case[3], case[1])
		end
		helpers.assert_eq(Choices.offers(settings_with({ completion = false })), false, "auto shows nothing")
		helpers.assert_eq(Choices.offers(settings_with({ completion = false, correct = "offer" })), true)
		helpers.assert_eq(Choices.offers(settings_with({ correct = "off" })), true)
	end)

	helpers.it("corrects at an end of word, and at Enter and Tab when asked to", function()
		for _, ending in ipairs({ " ", ",", ".", "!" }) do
			helpers.assert_eq(Choices.correction_refusal(settings_with({ correct_send = false }), ending), nil, ending)
		end
		for _, ending in ipairs({ "\n", "\r", "\t" }) do
			helpers.assert_eq(Choices.correction_refusal(settings_with(), ending), nil)
			helpers.assert_eq(Choices.correction_refusal(settings_with({ correct_send = false }), ending), "not_a_word_end")
		end
		for _, ending in ipairs({ "'", "’" }) do
			helpers.assert_eq(Choices.correction_refusal(settings_with(), ending), "not_a_word_end")
		end
		for _, correct in ipairs({ "off", "offer" }) do
			helpers.assert_eq(Choices.correction_refusal(settings_with({ correct = correct }), " "), "off", correct)
		end
	end)

	helpers.it("tells the engine the grammar, the coarse words and the times a word is typed", function()
		helpers.assert_eq(Choices.engine_choices(settings_with({ grammar = false, words_mild = true, learn_times = 5 })),
			{ grammar = false, words_mild = true, learn_times = 5 })
	end)

	helpers.it("judges the word before the dots and colons that waited", function()
		for _, case in ipairs({ { "je sius.", "je sius" }, { "je sius...", "je sius" }, { "fait:", "fait" },
			{ "je sius", "je sius" }, { "je .", "je ." }, { "example.org", "example.org" }, { "...", "..." }, { "", "" } }) do
			helpers.assert_eq(Choices.judged(case[1]), case[2], case[1])
		end
	end)
end

local function offer_cases(helpers)
	helpers.it("offers a correction before an ending, over what the text reads", function()
		local words, asked = engine({ offer = { text = "l’homme", erase = 8, word = "la homme" }, best_ending = "hommes" })
		helpers.assert_eq(Choices.offer(words, settings_with({ correct = "offer", words_bold = "eager" }), "homme",
			"la homme", CONSTANTS), { typed = "la homme", output = "l’homme", erase = 8, category = "category",
			section = "correction", accept_label_key = "key" })
		helpers.assert_eq(asked, { { "offer", "la homme", "eager" } })
	end)

	helpers.it("offers the best ending when there is nothing to correct", function()
		local words, asked = engine({ best_ending = "peux" })
		local ending = { typed = "pe", output = "peux", erase = 2, suffix = "ux", category = "category",
			section = "completion", accept_label_key = "key" }
		helpers.assert_eq(Choices.offer(words, settings_with({ correct = "offer" }), "pe", "je pe", CONSTANTS), ending)
		helpers.assert_eq(asked, { { "offer", "je pe", "normal" }, { "best_ending", "pe", "je pe", "normal" } })
		local other, other_asked = engine({ best_ending = "peux" })
		helpers.assert_eq(Choices.offer(other, settings_with(), "pe", "je pe", CONSTANTS), ending)
		helpers.assert_eq(other_asked, { { "best_ending", "pe", "je pe", "normal" } }, "auto offers no correction")
	end)

	helpers.it("types the whole word over letters that are not its start", function()
		local words = engine({ best_ending = "événement" })
		local offer = Choices.offer(words, settings_with(), "évene", "évene", CONSTANTS)
		helpers.assert_eq({ offer.erase, offer.suffix }, { 5 }, "five characters, whatever their bytes")
	end)

	helpers.it("completes nothing when only corrections are offered", function()
		local words, asked = engine({ best_ending = "peux", next_word = "suis" })
		local settings = settings_with({ correct = "offer", completion = false })
		helpers.assert_eq(Choices.offer(words, settings, "pe", "je pe", CONSTANTS), nil)
		helpers.assert_eq(Choices.offer(words, settings, nil, "je ", CONSTANTS), nil)
		helpers.assert_eq(asked, { { "offer", "je pe", "normal" } })
	end)

	helpers.it("offers the word that follows when none is typed, unless asked not to", function()
		local words, asked = engine({ next_word = "suis" })
		helpers.assert_eq(Choices.offer(words, settings_with(), nil, "je ", CONSTANTS), { typed = "", output = "suis",
			erase = 0, suffix = "suis", category = "category", section = "completion", accept_label_key = "key" })
		helpers.assert_eq(Choices.offer(words, settings_with({ learn_next = false }), nil, "je ", CONSTANTS), nil)
		helpers.assert_eq(asked, { { "next_word", "je " } })
		helpers.assert_eq(Choices.offer(engine({}), settings_with(), nil, "je ", CONSTANTS), nil)
	end)
end

--- The user's own words, over a memory of this suite.
local function own_words_cases(helpers)
	local Computer = require("tests.lua.dictionary.learned_computer")
	local Owner = require("dictionary.engine.learned_owner")

	--- Runs body with an empty memory, forgotten after it.
	local function with_memory(body)
		return function()
			Computer.start()
			local ok, detail = xpcall(body, debug.traceback)
			Owner._reset_for_tests()
			if not ok then error(detail, 0) end
		end
	end

	helpers.it("learns while its switch is on and something uses the words", with_memory(function()
		for _, case in ipairs({ { {}, true }, { { learn = false }, false }, { { correct = "off" }, true },
			{ { correct = "off", completion = false }, false } }) do
			helpers.assert_eq(Choices.learns(settings_with(case[1])), case[2])
		end
		Choices.teach(settings_with({ learn = false }), engine({ learn = true }), "my zorblax", "zorblax", " ")
		Choices.teach(settings_with({ learn = false }), nil, "my zorblax", "zorblax", " ")
		helpers.assert_eq(Owner.list(), {}, "the switch stops learning at once")
	end))

	helpers.it("keeps the word the engine learned, never what it refuses nor half an elision", with_memory(function()
		local words, asked = engine({ learn = true })
		Choices.teach(settings_with(), words, "my zorblax.", "zorblax", " ")
		Choices.teach(settings_with(), words, "my zorblax", "zorblax", " ")
		helpers.assert_eq(asked, { { "learn", "my zorblax.", " " }, { "learn", "my zorblax", " " } })
		helpers.assert_eq(#Owner.list(), 1)
		helpers.assert_eq(Owner.list()[1].times, 2)
		Choices.teach(settings_with(), engine({ learn = false }), "www.wibbly", "wibbly", ".")
		Choices.teach(settings_with(), nil, "my wibbly", "wibbly", "'")
		helpers.assert_eq(#Owner.list(), 1)
	end))

	helpers.it("offers the user's own words before the engine's, and never corrects them", with_memory(function()
		Computer.twice("zorblax")
		local words, asked = engine({ offer = { text = "zoo", erase = 7, word = "zorblax" }, best_ending = "zorro", next_word = "no" })
		local settings = settings_with({ correct = "offer" })
		helpers.assert_eq(Choices.offer(words, settings_with(), "zorb", "my zorb", CONSTANTS).output, "zorblax")
		helpers.assert_eq(Choices.offer(words, settings, nil, "my ", CONSTANTS).output, "zorblax")
		helpers.assert_eq(asked, {}, "the engine is not asked")
		Choices.offer(words, settings, "zorblax", "my zorblax", CONSTANTS)
		helpers.assert_eq(asked, { { "best_ending", "zorblax", "my zorblax", "normal" } }, "no correction is asked for")
	end))
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("word settings", function()
		when_cases(helpers)
		offer_cases(helpers)
		own_words_cases(helpers)
	end)
end
