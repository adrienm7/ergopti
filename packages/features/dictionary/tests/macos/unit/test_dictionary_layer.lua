--- tests/unit/dictionary/test_dictionary_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Lifecycle (macOS)
--- DESCRIPTION:
--- dictionary/engine/dictionary_layer.lua owns the shared engine: nothing loads
--- while both switches are off nor before the driver is ready, the load runs on
--- a timer turn of its own, a second init or ready is refused, both switches
--- off release the dictionaries, and a word counts only when its start was seen.
--- ==============================================================================

local helpers = require("tests.helpers")

local LAYER = "dictionary.engine.dictionary_layer"

--- A fresh layer over the shipped data, with a hand-driven timer and a fake
--- application in front.
--- @return table layer, table ports
local function fresh_layer(personal_words)
	package.loaded[LAYER] = nil
	local Layer = require(LAYER)
	local ports = { pending = {}, watched = nil, reads = 0 }
	Layer.init({
		data_dir = helpers.shared("dictionary/data"),
		read_file = function(path)
			local handle = assert(io.open(path, "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end,
		after = function(_, fn)
			ports.pending[#ports.pending + 1] = fn
			return { id = #ports.pending }, true
		end,
		cancel = function() return true end,
		now_ns = function() return 0 end,
		elapsed_ms = function() return 0 end,
		personal_words = personal_words,
		front = {
			read = function()
				ports.reads = ports.reads + 1
				return true, "com.example.Notes", "Notes"
			end,
			watch = function(callback)
				ports.watched = callback
				return { stop = function() ports.watched = nil end }
			end,
		},
	})
	return Layer, ports
end

--- Runs the timer callbacks queued so far.
local function run_timers(ports)
	local pending = ports.pending
	ports.pending = {}
	for _, fn in ipairs(pending) do fn() end
end

helpers.describe("dictionary layer and the user's own words (macOS)", function()
	helpers.it("gathers them while completion is on and offers them", function()
		local Learned, Ledger = require("dictionary.engine.learned"), require("dictionary.engine.learned_ledger")
		local asked, memory = {}, Learned.create()
		local Layer, ports = fresh_layer({
			follow = function(_, engine)
				asked[#asked + 1] = engine and "start" or "stop"
				if engine then Ledger.gather(memory, engine:personal_limits(), engine.charset, "zorblaxien", 9, 1) end
			end,
			touched = function() asked[#asked + 1] = "touched" end,
			memory = function() return memory end,
		})
		Layer.mark_ready()
		Layer.configure({ autocorrect = true, completion = true, languages = { "fr" } })
		run_timers(ports)
		helpers.assert_eq(asked[#asked], "start")
		helpers.assert_eq(Layer.completion_for("zorb", true).output, "zorblaxien")
		helpers.assert_eq(asked[#asked], "touched")
		Layer.configure({ autocorrect = true, completion = false, languages = { "fr" } })
		helpers.assert_eq(asked[#asked], "stop")
		Layer.configure({ autocorrect = true, completion = true, languages = { "fr" } })
		helpers.assert_eq(asked[#asked], "start")
		Layer.configure({ autocorrect = false, completion = false })
		helpers.assert_eq(asked[#asked], "stop")
	end)
end)

helpers.describe("dictionary layer lifecycle (macOS)", function()
	helpers.it("loads nothing while both switches are off, even once ready", function()
		local Layer, ports = fresh_layer()
		Layer.configure({ autocorrect = false, completion = false })
		Layer.mark_ready()
		helpers.assert_eq(#ports.pending, 0, "no load is scheduled while the layer is off")
		helpers.assert_eq(Layer.is_loaded(), false)
		helpers.assert_nil((Layer.correction_for("tres", true)), "an unloaded layer corrects nothing")
		Layer._reset_for_tests()
	end)

	helpers.it("waits for ready, loads on a timer turn of its own, answers per application and releases", function()
		local Layer, ports = fresh_layer()
		Layer.configure({ autocorrect = true, completion = false })
		helpers.assert_eq(#ports.pending, 0, "no load before the driver is ready")
		Layer.mark_ready()
		helpers.assert_eq(#ports.pending, 1, "ready schedules exactly one load")
		helpers.assert_eq(Layer.is_loaded(), false, "the load never runs inside mark_ready")
		run_timers(ports)
		helpers.assert_true(Layer.is_loaded())
		helpers.assert_eq(ports.reads, 1, "the application in front is read once at load")
		helpers.assert_eq(Layer.correction_for("tres", true).output, "très")

		-- One load serves the application checks: the engine load is the slow part.
		Layer.configure({ autocorrect = true, completion = true, disabled_apps = { "com.example.Mail" } })
		ports.watched("com.apple.Terminal", "Terminal")
		local _, why = Layer.correction_for("tres", true)
		helpers.assert_eq(why, "excluded_application", "a shipped exclusion matches by display name")
		ports.watched("com.example.Mail", "Mail")
		_, why = Layer.correction_for("tres", true)
		helpers.assert_eq(why, "disabled_application", "disabled_apps matches by bundle identifier")
		_, why = Layer.completion_for("pourq", true)
		helpers.assert_eq(why, "disabled_application")
		ports.watched("com.example.Notes", "Notes")
		helpers.assert_eq(Layer.completion_for("pourq", true).output, "pourquoi")

		Layer.configure({ autocorrect = false, completion = false })
		helpers.assert_eq(Layer.is_loaded(), false, "both switches off release the dictionaries")
		helpers.assert_nil(ports.watched, "and stop following the application in front")
		helpers.assert_nil((Layer.completion_for("pourq", true)), "a released layer completes nothing")
		Layer._reset_for_tests()
	end)

	helpers.it("refuses a second init and a second ready", function()
		local Layer = fresh_layer()
		local ok_init = pcall(Layer.init, {})
		helpers.assert_eq(ok_init, false, "a second init must be refused")
		Layer.mark_ready()
		local ok_ready = pcall(Layer.mark_ready)
		helpers.assert_eq(ok_ready, false, "a second ready must be refused")
		Layer._reset_for_tests()
		package.loaded[LAYER] = nil
		local Fresh = require(LAYER)
		helpers.assert_eq(pcall(Fresh.mark_ready), false, "ready before init must be refused")
	end)

	helpers.it("refuses malformed settings", function()
		local Layer = fresh_layer()
		helpers.assert_eq(pcall(Layer.configure, { autocorrect = "yes" }), false)
		helpers.assert_eq(pcall(Layer.configure, { languages = { 1 } }), false)
		Layer._reset_for_tests()
	end)

end)

helpers.describe("dictionary layer word boundaries (macOS)", function()
	local charset = require("dictionary.engine.charset").load(helpers.shared("dictionary/data/charset.txt"),
		require("core.fs.adapters.file_system").read)

	helpers.it("reads the letters after the last non-letter", function()
		helpers.assert_eq(require(LAYER).trailing_word(charset, "il est tres", false), "tres")
		helpers.assert_eq(require(LAYER).trailing_word(charset, "l'ecole", false), "ecole")
		helpers.assert_eq(require(LAYER).trailing_word(charset, "Évene", true), "Évene")
	end)

	helpers.it("refuses a word whose start was not seen or that is glued to a digit", function()
		local Layer = require(LAYER)
		helpers.assert_nil(Layer.trailing_word(charset, "tres", false), "an unknown buffer start is no word start")
		helpers.assert_nil(Layer.trailing_word(charset, "abc123tres", true))
		helpers.assert_nil(Layer.trailing_word(charset, "@tres", true))
		helpers.assert_nil(Layer.trailing_word(charset, "tres ", true), "no letter ends the text")
	end)
end)
