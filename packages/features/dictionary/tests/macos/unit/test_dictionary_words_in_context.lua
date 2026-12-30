--- tests/unit/dictionary/test_dictionary_words_in_context.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — The Word Engine Shared With The Phones
--- DESCRIPTION:
--- Once the words of every language written are on this Mac, the layer asks
--- the word engine shared with the phones instead of the shipped dictionaries:
--- the correction the keymap sends, the word it learns, the completion the
--- bubble shows, the word Backspace keeps, the languages it follows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")

--- A loaded layer whose word engine answers, and what that engine was asked.
--- @param private boolean|nil Whether the field in front may not teach.
local function words_ready(answers, settings, private)
	local asked = {}
	local function record(...) asked[#asked + 1] = table.pack(...) end
	local words = {
		is_ready = function() return true end,
		follow = function(...) record("follow", ...) end,
		release = function() record("release") end,
		correct = function(...) record("correct", ...); return answers.corrections[(...)] end,
		best_ending = function(...) record("best_ending", ...); return answers.endings[(...)] end,
		learn = function(...) record("learn", ...) end,
		keep = function(...) record("keep", ...) end,
	}
	local layer = Fixture.loaded(settings, function(world)
		world.learnable = not private
		world.deps.start_words = function() return words end
	end)
	for i = #asked, 1, -1 do asked[i] = nil end
	return layer, asked
end

helpers.describe("dictionary layer (macOS) with the word engine shared with the phones", function()
	helpers.it("corrects from the text before the cursor, with what the keymap sends", function()
		local layer, asked = words_ready({ corrections = {
			["je sius"] = { text = "suis", erase = 4, kind = "edit", word = "sius" } }, endings = {} })
		helpers.assert_eq(Fixture.results(layer.correction_for("je sius", true, " ")), { n = 1,
			{ word = "sius", output = "suis", erase = 4, kind = "edit", section = "dictionary", words = true } })
		helpers.assert_eq(asked, { table.pack("correct", "je sius", "normal") })
	end)

	helpers.it("learns a word it leaves", function()
		local layer, asked = words_ready({ corrections = {}, endings = {} })
		helpers.assert_eq(Fixture.results(layer.correction_for("le zorblax", true, " ")), { n = 2, nil, "no_correction" })
		helpers.assert_eq(asked, { table.pack("correct", "le zorblax", "normal"), table.pack("learn", "le zorblax") })
	end)

	helpers.it("learns nothing in a field that may not teach", function()
		local layer, asked = words_ready({ corrections = {}, endings = {} }, nil, true)
		helpers.assert_eq(Fixture.results(layer.correction_for("le zorblax", true, " ")), { n = 2, nil, "no_correction" })
		helpers.assert_eq(asked, { table.pack("correct", "le zorblax", "normal") })
	end)

	helpers.it("learns nothing new once the switch is off", function()
		local layer, asked = words_ready({ corrections = {}, endings = {} }, { autocorrect = true, learn = false })
		helpers.assert_eq(Fixture.results(layer.correction_for("le zorblax", true, " ")), { n = 2, nil, "no_correction" })
		helpers.assert_eq(asked, { table.pack("correct", "le zorblax", "normal") })
	end)

	helpers.it("learns without correcting while completion alone is on", function()
		local answers = { corrections = { ["je sius"] = { text = "suis", erase = 4, kind = "edit", word = "sius" } },
			endings = {} }
		local layer, asked = words_ready(answers, { completion = true })
		helpers.assert_eq(Fixture.results(layer.correction_for("je sius", true, " ")), { n = 2, nil, "off" })
		helpers.assert_eq(asked, { table.pack("learn", "je sius") })
		layer, asked = words_ready(answers, { completion = true, learn = false })
		helpers.assert_eq(Fixture.results(layer.correction_for("je sius", true, " ")), { n = 2, nil, "off" })
		helpers.assert_eq(asked, {})
	end)

	helpers.it("offers the best ending of the word typed, and its missing letters", function()
		local layer, asked = words_ready({ corrections = {}, endings = { pe = "peux" } })
		helpers.assert_eq(Fixture.results(layer.completion_for("je pe", true)), { n = 1,
			{ word = "pe", output = "peux", erase = 2, suffix = "ux", section = "dictionary_completion" } })
		helpers.assert_eq(asked, { table.pack("best_ending", "pe", "je pe", "normal") })
	end)

	helpers.it("keeps the word typed when Backspace takes a correction back", function()
		local layer, asked = words_ready({ corrections = {}, endings = {} })
		layer.undone("sius")
		helpers.assert_eq(asked, { table.pack("keep", "sius") })
	end)

	helpers.it("follows the languages of the settings, and lets them go when both switches are off", function()
		local layer, asked = words_ready({ corrections = {}, endings = {} })
		layer.configure({ autocorrect = true, completion = true, languages = { "fr", "en" } })
		helpers.assert_eq(asked[1][1], "follow")
		helpers.assert_eq(asked[1][2], { "fr", "en" })
		layer.configure({ autocorrect = false, completion = false })
		helpers.assert_eq(asked[#asked], table.pack("release"))
	end)
end)

helpers.describe("the words that come (macOS)", function()
	helpers.it("have the menu that follows them drawn again, the last one that started", function()
		local Downloads = require("dictionary.engine.word_downloads")
		local data_dir = require("core.fs.engine.paths").shared("dictionary/data")
		local first, second = 0, 0
		local changed = Downloads.ports(data_dir).changed
		changed()
		Downloads.follow(function() first = first + 1 end)
		changed()
		Downloads.follow(function() second = second + 1 end)
		changed()
		helpers.assert_eq({ first, second }, { 1, 1 })
		helpers.assert_contains(helpers.assert_throws(function() Downloads.follow(nil) end), "needs the menu's redraw")
	end)
end)
