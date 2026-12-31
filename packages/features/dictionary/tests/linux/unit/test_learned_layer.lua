--- tests/unit/dictionary/test_learned_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — The Words The User Types Often
--- DESCRIPTION:
--- The layer teaches a word nothing corrected where learning is allowed, never
--- elsewhere; it leaves the user's own words alone, offers them first and keeps the
--- word whose correction Backspace took back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dictionary = require("tests.support.hotstrings.dictionary_layer_fixture")
local Learned = require("tests.lua.dictionary.learned_double")

local CHARSET = require("core.fs.engine.paths").shared("dictionary/data") .. "/charset.txt"

--- A layer whose dictionaries are loaded, over a fresh memory.
local function loaded(adjust)
	local owner = Learned.fresh(CHARSET)
	local layer, state = Dictionary.initialised(function(state, ports)
		state.words.ready = true
		state.constants.completion = { min_prefix_length = 3, min_extra_letters = 2 }
		if adjust then adjust(state, ports) end
	end)
	return layer, state, owner
end

--- Finishes the word that ends a text, the space after it included.
local function finish(layer, text, more)
	local ctx = { learnable = true }
	for key, value in pairs(more or {}) do ctx[key] = value end
	return layer.correction(Dictionary.finished(text, ctx))
end

helpers.describe("dictionary layer (Linux) and the words typed often", function()
	helpers.it("learns a word nothing corrects, then leaves it alone and offers it first", function()
		local layer, state, owner = loaded(function(s) s.words.endings.zor = "zorro" end)
		finish(layer, "my zorblax ")
		finish(layer, "my zorblax ")
		helpers.assert_eq(owner.owns("zorblax"), true)
		state.words.corrections["my zorblax"] = { text = "zoo", erase = 7, kind = "edit", word = "zorblax" }
		helpers.assert_eq(Dictionary.results(finish(layer, "my zorblax ")), { n = 2, nil, "learned" })
		helpers.assert_eq(layer.on_key(Dictionary.typing("zor")), true)
		helpers.assert_eq(state.shown[1].to_type, "zorblax")
	end)

	helpers.it("types and offers no word the user never wants", function()
		local layer, state, owner = loaded(function(s)
			s.words.endings.zor = "zorro"
			s.words.corrections["le zorr"] = { text = "l’Zorro", erase = 7, kind = "edit", word = "zorr" }
		end)
		owner.bring("!zorro")
		helpers.assert_eq(Dictionary.results(finish(layer, "le zorr ")), { n = 2, nil, "no_correction" })
		layer.on_key(Dictionary.typing("zor"))
		helpers.assert_nil(state.shown)
		owner.allow("zorro")
		helpers.assert_eq(finish(layer, "le zorr ") ~= nil, true)
		layer.on_key(Dictionary.typing("zor"))
		helpers.assert_eq(#state.shown, 1)
	end)

	helpers.it("learns for the completions alone too, and nothing once both switches are off", function()
		local layer, state, owner = loaded(function(s) s.settings.correct = "off" end)
		helpers.assert_eq(Dictionary.results(finish(layer, "my zorblax ")), { n = 2, nil, "off" })
		finish(layer, "my zorblax ")
		helpers.assert_eq(#owner.list(), 1)
		state.settings.completion = false
		finish(layer, "my wibbly ")
		finish(layer, "my wibbly ")
		helpers.assert_eq(#owner.list(), 1)
	end)

	helpers.it("learns nothing once its own switch is off, the dictionaries loading or not", function()
		for _, ready in ipairs({ true, false }) do
			local layer, _, owner = loaded(function(s) s.settings.learn, s.words.ready = false, ready end)
			finish(layer, "my zorblax ")
			finish(layer, "my zorblax ")
			helpers.assert_eq(owner.list(), {})
		end
	end)

	helpers.it("learns nothing in a private window, a protected field or an application left out", function()
		local layer, _, owner = loaded()
		finish(layer, "my zorblax ", { learnable = false })
		finish(layer, "my zorblax ", { learnable = false })
		finish(layer, "my zorblax ", { blocked = true })
		finish(layer, "my zorblax ", { blocked = true })
		finish(layer, "my zorblax ", { app_id = "kitty" })
		finish(layer, "my zorblax ", { app_id = "kitty" })
		helpers.assert_eq(owner.list(), {})
	end)

	helpers.it("keeps the word whose correction was taken back, except from a private window", function()
		for _, case in ipairs({ { true, 1 }, { false, 0 } }) do
			local layer, _, owner = loaded(function(s)
				s.words.corrections["je sius"] = { text = "suis", erase = 4, kind = "edit", word = "sius" }
			end)
			local result = finish(layer, "je sius ", { learnable = case[1] })
			helpers.assert_eq(owner.list(), {}, "a word corrected teaches nothing")
			layer.undone(result.dictionary)
			helpers.assert_eq(#owner.list(), case[2])
		end
	end)
end)
