--- tests/unit/dictionary/test_dictionary_start_words.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — The Start Of The Word Engine
--- DESCRIPTION:
--- The word engine starts over the shared data at its first use. When it cannot,
--- the layer says so and keeps the shipped dictionaries; once it runs, a word the
--- user forgets leaves it too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")

helpers.describe("dictionary layer (macOS): the start of the word engine", function()
	helpers.it("starts it over the shared data, for the layer to ask", function()
		local owner, given = { init = nil }, nil
		owner.init = function(ports) given = ports end
		Recorder.with_modules({
			["dictionary.engine.layer_ports"] = false, ["dictionary.engine.word_owner"] = owner,
			["dictionary.engine.word_downloads"] = { ports = function(folder) return { folder = folder } end },
		}, function()
			local deps = require("dictionary.engine.layer_ports").production()
			helpers.assert_true(rawequal(deps.start_words(), owner))
			helpers.assert_eq(given.folder, deps.data_dir)
		end)
	end)

	helpers.it("learns only in a field read as an ordinary one", function()
		local field
		Recorder.with_modules({ ["dictionary.engine.layer_ports"] = false,
			["hotstrings.engine.expander.utils"] = { text_automation_state = function() return field end } }, function()
			local learnable = require("dictionary.engine.layer_ports").production().learnable
			for state, answer in pairs({ field = true, protected = false, unknown = false }) do
				field = state
				helpers.assert_eq(learnable(), answer, state)
			end
		end)
	end)

	helpers.it("corrects with the shipped dictionaries when it cannot start, and says why", function()
		local layer, world = Fixture.new_layer()
		world.deps.start_words = function() error("word_downloads.json missing", 0) end
		layer.init(world.deps)
		layer.configure({ correct = "auto", completion = true })
		layer.mark_ready()
		world.timers[1].fire()
		local told = {}
		for _, line in ipairs(world.lines) do told[#told + 1] = line:match("^error.*$") end
		helpers.assert_eq(told, { "error dictionary.layer The word engine shared with the phones was not started: "
			.. "word_downloads.json missing" })
		helpers.assert_eq(layer.correction_for("je tres", true, " ").output, "très")
		layer.forgotten("zorblax")
	end)

	helpers.it("forgets a word in the word engine too, or every one", function()
		local forgotten = {}
		local layer = Fixture.loaded(nil, function(world)
			world.deps.start_words = function()
				local words = require("tests.lua.dictionary.words_double").silent()
				words.forget = function(word) forgotten[#forgotten + 1] = word or "every word" end
				return words
			end
		end)
		layer.forgotten("zorblax")
		layer.forgotten(nil)
		helpers.assert_eq(forgotten, { "zorblax", "every word" })
	end)
end)
