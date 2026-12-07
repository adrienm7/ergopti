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

local LAYER = "dictionary.engine.dictionary_layer"
local KEYCODE_LETTER = 0
local KEYCODE_TAB = 48
local KEYCODE_BACKSPACE = 51
local HOTSTRING_OUTPUT = "HOTSTRING_WON"




-- ============================================
-- ============================================
-- ======= 1/ The loaded layer ================
-- ============================================
-- ============================================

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
	after = function(_, fn)
		_pending[#_pending + 1] = fn
		return {}, true
	end,
	cancel = function() return true end,
	now_ns = function() return 0 end,
	elapsed_ms = function() return 0 end,
	front = {
		read = function() return true, "com.example.Notes", "Notes" end,
		watch = function(callback)
			_front_callback = callback
			return { stop = function() end }
		end,
	},
})
Layer.configure({ autocorrect = true, completion = true, languages = { "fr" }, disabled_apps = {} })
Layer.mark_ready()
for _, fn in ipairs(_pending) do fn() end
assert(Layer.is_loaded(), "the dictionaries must load for this suite")




-- ============================================
-- ============================================
-- ======= 2/ The keymap graph ================
-- ============================================
-- ============================================

--- Installs the collaborators of the real keymap graph and keeps the loaded layer.
--- @param effects table Mutable capture.
local function install_collaborators(effects)
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.in_module_family(name, "hotstrings.engine.expander")
			or helpers.is_driver_module(name)) then
			package.loaded[name] = nil
		end
	end
	package.loaded[LAYER] = Layer
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	package.loaded["ai.engine"] = {
		DEFAULT_STATE = { llm_after_hotstring = false, llm_reset_on_nav = true },
		check_modifiers = function(flags)
			return not (flags.cmd or flags.alt or flags.ctrl or flags.shift)
		end,
	}
	local engine = { predictions = {}, visible = false }
	effects.engine = engine
	package.loaded["ai.engine.prediction.engine"] = {
		init = function() return true end,
		set_runtime_guard = function() end,
		get_llm_enabled = function() return false end,
		reset = function()
			engine.predictions, engine.visible = {}, false
			local tooltip = package.loaded["core.ui.ui.tooltip"]
			return tooltip and tooltip.hide_forced_silent()
		end,
		handle_chain_signal = function() return false end,
		has_pending_work = function() return false end,
		is_visible = function() return engine.visible end,
		get_predictions = function() return engine.predictions end,
		get_current_index = function() return 1 end,
		get_navigation_mods = function() return {} end,
		get_validation_mods = function() return {} end,
		local_suggestion_visible = function()
			return engine.visible and engine.predictions[1] ~= nil and engine.predictions[1].local_suggestion == true
		end,
		show_local_suggestion = function(text, on_accept)
			engine.predictions = { { to_type = text, on_accept = on_accept, local_suggestion = true } }
			engine.visible = true
			effects.suggested = text
			return true
		end,
		consume = function(idx)
			local pred, all = engine.predictions[idx], engine.predictions
			engine.predictions, engine.visible = {}, false
			return pred, all
		end,
	}
	package.loaded["modules.keystats"] = {
		log_hotstring_suggested = function() end,
		log_hotstring_dismissed = function() end,
		log_llm_accepted = function() end,
		log_hotstring = function() end,
		notify_synthetic = function(text, source, deletes, variant)
			if source == "hotstring" then
				effects.emitted[#effects.emitted + 1] = { text = text, deletes = deletes, variant = variant }
			end
		end,
		set_buffer = function() end,
	}
	package.loaded["core.ui.ui.tooltip"] = {
		set_runtime_guard = function() end,
		set_accept_callback = function() end,
		set_cancel_callback = function() end,
		set_on_show_callback = function() end,
		set_timeout = function() end,
		set_colorization_enabled = function() end,
		set_accent_color = function() end,
		tint = function() return {} end,
		glyph = function() return nil, nil end,
		show_stacked = function(rows)
			effects.rows = rows
			effects.visible = true
			return true
		end,
		hide = function() effects.visible = false; return true end,
		hide_forced = function() effects.visible = false; return true end,
		hide_forced_silent = function() effects.visible = false; return true end,
		is_visible = function() return effects.visible == true end,
		is_hotstring_visible = function() return effects.visible == true end,
		has_visible_hotstring_lease = function() return false end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = { resolve = function() return nil end }
	package.loaded["core.ui.adapters.tooltip_renderer"] = {
		hide = function() effects.visible = false; return true end,
	}
end

local function find_keydown_tap(hs_stub)
	for _, tap in ipairs(hs_stub.eventtap.__taps) do
		if #tap.types == 1 and tap.types[1] == hs_stub.eventtap.event.types.keyDown then return tap end
	end
	return nil
end

local function key_event(character, keycode)
	return {
		getProperty = function() return 0 end,
		getFlags = function() return { cmd = false, ctrl = false, alt = false, shift = false } end,
		getKeyCode = function() return keycode end,
		getCharacters = function() return character end,
	}
end

--- Runs the zero-delay work the keystrokes queued.
local function drain(hs_stub)
	for _ = 1, 32 do
		local pending = {}
		for _, timer in ipairs(hs_stub.timer.__timers) do
			if timer.running and timer.delay == 0 then pending[#pending + 1] = timer end
		end
		if #pending == 0 then return end
		for _, timer in ipairs(pending) do
			if timer.running then timer:fire() end
		end
	end
	error("immediate timer queue did not settle", 0)
end

--- Builds the keymap and returns a typing driver.
--- @param secure boolean|nil The focused field's verdict.
--- @return table world
local function world(secure)
	local effects = { emitted = {}, visible = false }
	install_collaborators(effects)
	local Keymap = helpers.load_with_stubs("hotstrings.engine.expander")
	local hs_stub = _G.hs
	local Utils = package.loaded["hotstrings.engine.expander.utils"]
	local originals = { ignored = Utils.is_ignored_window, secure = Utils.is_secure_field }
	Utils.is_ignored_window = function() return false, 0 end
	Utils.is_secure_field = function() return secure == true, 0 end
	local tap = assert(find_keydown_tap(hs_stub), "the real keymap must install one key-down eventtap")
	local now = 100
	hs_stub.timer.secondsSinceEpoch = function() return now end
	local w = { effects = effects, keymap = Keymap }
	function w.press(character, keycode)
		now = now + 0.01
		local consumed = tap.fn(key_event(character, keycode or KEYCODE_LETTER))
		drain(hs_stub)
		return consumed
	end
	function w.type(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w.press(ch) end
	end
	function w.restore()
		Utils.is_ignored_window, Utils.is_secure_field = originals.ignored, originals.secure
		_front_callback("com.example.Notes", "Notes")
	end
	-- A fresh word start, as after a terminator.
	w.press(" ")
	effects.emitted = {}
	return w
end

--- Runs a case body and always restores the patched collaborators.
local function with_world(secure, body)
	local w = world(secure)
	local ok, err = xpcall(body, debug.traceback, w)
	w.restore()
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

	helpers.it("leaves a word an apostrophe, Return or Tab ends alone", function()
		with_world(false, function(w)
			for _, ending in ipairs({ "'", "\u{2019}", "\r", "\t" }) do
				w.type("tres")
				w.press(ending)
				w.press(" ")
			end
			for _, out in ipairs(w.effects.emitted) do
				helpers.assert_true(out.variant ~= "dictionary", "no correction after " .. out.text)
			end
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
