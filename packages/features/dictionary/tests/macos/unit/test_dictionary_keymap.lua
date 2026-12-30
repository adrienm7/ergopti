--- tests/unit/dictionary/test_dictionary_keymap.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Through the Keymap (macOS)
--- DESCRIPTION:
--- Drives the real keymap eventtap with the dictionary layer loaded over the
--- shipped dictionaries. Pinned: an end character no hotstring took corrects
--- the word before it as a hotstring would (erase, correction, replayed end
--- character); a hotstring that fires wins; one Backspace brings the typed word
--- back; a secure field and an excluded application get nothing; a completion
--- is shown as a local suggestion and Tab types it.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.keymap_world")

local LAYER = "dictionary.engine.dictionary_layer"
local KEYCODE_RETURN = 36
local KEYCODE_TAB = 48
local KEYCODE_BACKSPACE = 51
local HOTSTRING_OUTPUT = "HOTSTRING_WON"




-- ============================================
-- ============================================
-- ======= 1/ The loaded layer ================
-- ============================================
-- ============================================

-- The word engine shared with the phones: silent, until a case makes it answer.
local _words = require("tests.lua.dictionary.words_double").silent()
local _kept = {}

-- The engine load is the slow part: one layer, loaded once, serves every case.
package.loaded[LAYER] = nil
local Layer = require(LAYER)
local _pending = {}
local _front_callback = nil
Layer.init({
	data_dir = helpers.shared("dictionary/data"),
	read_file = function(path)
		local handle = assert(io.open(path, "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end,
	clock = {
		after = function(_, fn)
			_pending[#_pending + 1] = fn
			return {}, true
		end,
		cancel = function() return true end,
		now_ns = function() return 0 end,
		elapsed_ms = function() return 0 end,
	},
	start_words = function() return _words end,
	learnable = function() return false end,
	front = {
		read = function() return true, "com.example.Notes", "Notes" end,
		watch = function(callback)
			_front_callback = callback
			return { stop = function() end }
		end,
	},
})
Layer.configure({ correct = "auto", completion = true, languages = { "fr" }, disabled_apps = {} })
Layer.mark_ready()
for _, fn in ipairs(_pending) do fn() end
assert(Layer.is_loaded(), "the dictionaries must load for this suite")




-- ============================================
-- ============================================
-- ======= 2/ The keymap graph ================
-- ============================================
-- ============================================

--- Builds the keymap with the loaded layer.
--- @param secure boolean|nil The focused field's verdict.
--- @return table world
local function world(secure)
	return KeymapWorld.new({ secure = secure, keep = { [LAYER] = Layer } })
end

--- Runs a case body and always restores the patched collaborators.
local function with_world(secure, body)
	local w = world(secure)
	local ok, err = xpcall(body, debug.traceback, w)
	w.restore()
	_front_callback("com.example.Notes", "Notes")
	if not ok then error(err, 0) end
end




-- ============================================
-- ============================================
-- ======= 3/ Cases ===========================
-- ============================================
-- ============================================

helpers.describe("dictionary layer through the keymap (macOS)", function()
	helpers.it("corrects the word an end character finished, as a hotstring", function()
		with_world(false, function(w)
			w.type("tres")
			helpers.assert_eq(w.press(" "), true, "the end character is held back and replayed")
			local out = w.effects.emitted[1]
			helpers.assert_not_nil(out, "the correction must go out")
			helpers.assert_eq(out.text, "très ")
			helpers.assert_eq(out.deletes, 4, "the typed word is erased")
			helpers.assert_eq(out.variant, "dictionary")
		end)
	end)

	helpers.it("leaves a word an apostrophe ends alone", function()
		with_world(false, function(w)
			for _, ending in ipairs({ "'", "\u{2019}" }) do
				w.type("tres")
				w.press(ending)
				w.press(" ")
			end
			for _, out in ipairs(w.effects.emitted) do
				helpers.assert_true(out.variant ~= "dictionary", "no correction after " .. out.text)
			end
		end)
	end)

	helpers.it("corrects the last word before Return, Tab and the shortcut that sends", function()
		for _, case in ipairs({ { "\r", KEYCODE_RETURN, nil, "très\r" }, { "\r", KEYCODE_RETURN, { shift = true }, "très\r" },
			{ "\r", KEYCODE_RETURN, { cmd = true }, "très\r" }, { "\r", KEYCODE_RETURN, { ctrl = true }, "très\r" },
			{ "\t", KEYCODE_TAB, nil, "très\t" } }) do
			with_world(false, function(w)
				w.type("tres")
				-- A completion on screen keeps Tab for itself.
				w.effects.engine.visible = false
				helpers.assert_eq(w.press(case[1], case[2], case[3]), true, "the key is held back and replayed")
				helpers.assert_eq(#w.effects.emitted, 1)
				helpers.assert_eq(w.effects.emitted[1], { text = case[4], deletes = 4, variant = "dictionary" })
			end)
		end
	end)

	helpers.it("sends the word as typed when asked to leave it before Return", function()
		Layer.configure({ correct = "auto", correct_send = false, completion = true, languages = { "fr" },
			disabled_apps = {} })
		local ok, err = pcall(with_world, false, function(w)
			for _, flags in ipairs({ {}, { cmd = true } }) do
				w.type("tres")
				helpers.assert_eq(w.press("\r", KEYCODE_RETURN, flags), false)
			end
			helpers.assert_eq(#w.effects.emitted, 0)
		end)
		Layer.configure({ correct = "auto", completion = true, languages = { "fr" }, disabled_apps = {} })
		if not ok then error(err, 0) end
	end)

	helpers.it("gives the word back after Return, and never Return", function()
		with_world(false, function(w)
			w.type("tres")
			w.press("\r", KEYCODE_RETURN)
			helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), true)
			helpers.assert_eq(w.effects.emitted[2].text, "tres")
			helpers.assert_eq(w.effects.emitted[2].deletes, 5)
		end)
	end)

	helpers.it("takes nothing back after Tab nor after the shortcut that sends", function()
		for _, case in ipairs({ { "\t", KEYCODE_TAB }, { "\r", KEYCODE_RETURN, { cmd = true } } }) do
			with_world(false, function(w)
				w.type("tres")
				w.effects.engine.visible = false
				w.press(case[1], case[2], case[3])
				helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), false)
				helpers.assert_eq(#w.effects.emitted, 1)
			end)
		end
	end)

	helpers.it("sends a trigger as typed", function()
		with_world(false, function(w)
			w.keymap.add("tres", HOTSTRING_OUTPUT, { auto_expand = false })
			w.keymap.sort_mappings()
			w.type("tres")
			helpers.assert_eq(w.press("\r", KEYCODE_RETURN, { cmd = true }), false)
			helpers.assert_eq(#w.effects.emitted, 0)
		end)
	end)

	helpers.it("leaves a real word and an unseen word start alone", function()
		with_world(false, function(w)
			w.type("maison")
			helpers.assert_eq(w.press(" "), false)
			helpers.assert_eq(#w.effects.emitted, 0, "an existing word is never corrected")
		end)
	end)

	helpers.it("lets a hotstring that fires win", function()
		with_world(false, function(w)
			w.keymap.add("tres", HOTSTRING_OUTPUT, { auto_expand = false })
			w.keymap.sort_mappings()
			w.type("tres")
			helpers.assert_eq(w.press(" "), true)
			helpers.assert_eq(#w.effects.emitted, 1, "one expansion only")
			helpers.assert_true(w.effects.emitted[1].text:find(HOTSTRING_OUTPUT, 1, true) ~= nil,
				"the hotstring, not the dictionary, must fire")
		end)
	end)

	helpers.it("gives the typed word back on one Backspace", function()
		with_world(false, function(w)
			w.type("tres")
			w.press(" ")
			helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), true, "the Backspace is the undo")
			local undo = w.effects.emitted[2]
			helpers.assert_not_nil(undo, "the undo must go out")
			helpers.assert_eq(undo.text, "tres ")
			helpers.assert_eq(undo.deletes, 5, "the correction and its end character are erased")
		end)
	end)

	helpers.it("does nothing in a secure field", function()
		with_world(true, function(w)
			w.type("tres")
			helpers.assert_eq(w.press(" "), false)
			helpers.assert_eq(#w.effects.emitted, 0)
		end)
	end)

	helpers.it("does nothing in an excluded application", function()
		with_world(false, function(w)
			_front_callback("com.apple.Terminal", "Terminal")
			w.type("tres")
			helpers.assert_eq(w.press(" "), false)
			helpers.assert_eq(#w.effects.emitted, 0)
			helpers.assert_nil(w.effects.suggested, "nor completes")
		end)
	end)

	helpers.it("shows a completion and types it on Tab", function()
		with_world(false, function(w)
			w.type("pourq")
			helpers.assert_eq(w.effects.suggested, "pourquoi", "the completion is offered as a local suggestion")
			helpers.assert_eq(w.press("\t", KEYCODE_TAB), true, "Tab accepts it")
			local out = w.effects.emitted[#w.effects.emitted]
			helpers.assert_not_nil(out, "the completion must be typed")
			helpers.assert_eq(out.text, "uoi", "only the missing letters are typed")
			helpers.assert_eq(out.deletes, 0)
			helpers.assert_eq(out.variant, "dictionary_completion")
		end)
	end)
end)

helpers.describe("word engine shared with the phones through the keymap (macOS)", function()
	helpers.it("keeps the word typed once one Backspace takes its correction back", function()
		local silent = { is_ready = _words.is_ready, correct = _words.correct, learn = _words.learn, keep = _words.keep }
		_words.is_ready = function() return true end
		_words.correct = function(before)
			-- The keymap's buffer may begin at the last word start.
			if before:sub(-4) == "sius" then return { text = "suis", erase = 4, kind = "edit", word = "sius" } end
			return nil
		end
		_words.learn = function() end
		_words.keep = function(word) _kept[#_kept + 1] = word end
		local ok, err = pcall(with_world, false, function(w)
			w.type("je sius")
			helpers.assert_eq(w.press(" "), true, "the correction goes out")
			helpers.assert_eq(w.effects.emitted[#w.effects.emitted].text, "suis ")
			helpers.assert_eq(_kept, {}, "nothing is kept before the undo")
			helpers.assert_eq(w.press("\b", KEYCODE_BACKSPACE), true, "the Backspace is the undo")
			helpers.assert_eq(_kept, { "sius" })
		end)
		for name, fn in pairs(silent) do _words[name] = fn end
		if not ok then error(err, 0) end
	end)
end)
