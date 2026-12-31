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
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")

--- A loaded layer whose word engine answers, and what that engine was asked.
--- @param answers table { corrections, endings, ready = false for words still on their way }
--- @param adjust function|nil Changes the world before the load.
local function words_ready(answers, adjust)
	local asked = {}
	local function record(...) asked[#asked + 1] = table.pack(...) end
	local words = {
		is_ready = function() return answers.ready ~= false end,
		follow = function(...) record("follow", ...) end,
		release = function() record("release") end,
		correct = function(...) record("correct", ...); return answers.corrections[(...)] end,
		best_ending = function(...) record("best_ending", ...); return answers.endings[(...)] end,
		learn = function(...) record("learn", ...) end,
		keep = function(...) record("keep", ...) end,
	}
	local starts = { count = 0 }
	local layer = Fixture.loaded(nil, function(world)
		world.deps.start_words = function() starts.count = starts.count + 1; return words end
		if adjust then adjust(world) end
	end)
	starts.asked = {}
	for i = #asked, 1, -1 do table.insert(starts.asked, 1, table.remove(asked)) end
	return layer, asked, starts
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

	helpers.it("keeps no word while the words are on their way, nor before any was asked for", function()
		local layer, asked = words_ready({ corrections = {}, endings = {}, ready = false })
		layer.undone("sius")
		helpers.assert_eq(asked, {})
		Fixture.prepared().undone("sius")
	end)

	helpers.it("gives its reason when no word ends the one typed", function()
		local layer = words_ready({ corrections = {}, endings = {} })
		helpers.assert_eq(Fixture.results(layer.completion_for("je pe", true)), { n = 2, nil, "no_completion" })
	end)
end)

helpers.describe("dictionary layer (macOS) starting the word engine shared with the phones", function()
	helpers.it("starts the word engine once, with the languages typed in every application", function()
		local layer, _, starts = words_ready({ corrections = {}, endings = {} }, function(world)
			world.filter = { languages = { "en" }, apps = { ["com.apple.Notes"] = { "de" } } }
		end)
		layer.configure({ autocorrect = true, completion = false })
		helpers.assert_eq(starts.count, 1)
		helpers.assert_eq(starts.asked, { table.pack("follow", { "fr" }, { { "en" }, { "de" } }, { "fr" }) })
	end)

	helpers.it("keeps the shipped dictionaries when the word engine does not start", function()
		local layer, world = Fixture.prepared(nil, function(world)
			world.deps.start_words = function() error("no words", 0) end
		end)
		world.timers[#world.timers].fire()
		helpers.assert_eq(layer.is_loaded(), true)
		helpers.assert_eq(world.lines[#world.lines],
			"error dictionary.layer The word engine shared with the phones was not started: no words")
		helpers.assert_eq(layer.correction_for("tres", true, " ").output, "très")
	end)

	helpers.it("starts the word engine of the running driver over the shared data of this Mac", function()
		local given
		local owner = { init = function(ports) given = ports end }
		Recorder.with_modules({
			["dictionary.engine.word_owner"] = owner,
			["dictionary.engine.word_downloads"] = { ports = function(dir) return { "ports of", dir } end },
		}, function()
			helpers.assert_true(rawequal(Fixture.new_layer().production_deps().start_words(), owner))
		end)
		helpers.assert_eq(given, { "ports of", require("core.fs.engine.paths").shared("dictionary/data") })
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
