--- tests/unit/dictionary/test_dictionary_before_key.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (Linux) — Enter, Tab And The Shortcut That Sends
--- DESCRIPTION:
--- The last word corrected before the key that leaves the line reaches the
--- application, and the Backspace that follows Enter, which gives it back: what
--- is typed, what the buffer reads after, and every case that leaves the word.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local EvdevCodes = require("platform.input.evdev_codes")
local Learned = require("dictionary.engine.learned_owner")
local LearnedDouble = require("tests.lua.dictionary.learned_double")
local Quiet = require("hotstrings.engine.matcher.quiet_typing")

local CHARSET = require("core.fs.engine.paths").shared("dictionary/data") .. "/charset.txt"
Quiet.install(function() return "★" end)

local ENTER, TAB, BACKSPACE = EvdevCodes.KEY_ENTER, EvdevCodes.KEY_TAB, EvdevCodes.KEY_BACKSPACE
local CORRECTION = { text = "suis", erase = 4, kind = "edit", word = "sius" }

--- A layer whose word engine corrects « sius », the word before the cursor, nothing learned by the case before.
local function typed(text, adjust)
	LearnedDouble.fresh(CHARSET)
	local layer, state = Fixture.initialised(function(state, ports)
		state.words.ready = true
		state.buffer = text
		state.words.corrections["je sius"] = CORRECTION
		if adjust then adjust(state, ports) end
	end)
	return layer, state
end

--- What the daemon answers of the field at the key.
local function field(changes)
	local ctx = { app_id = "gedit", is_terminator = Fixture.is_end, preview_showing = false, blocked = false,
		learnable = true, claimed = function() return false end }
	for name, value in pairs(changes or {}) do ctx[name] = value end
	return function() return ctx end
end

local UNDO = { enabled = true, window_ms = 1000 }





-- ===================================
-- ===================================
-- ======= 1/ Before the key =========
-- ===================================
-- ===================================

--- The keys that correct the last word.
local function correcting_keys()
	helpers.it("corrects the last word before Enter, Tab and the shortcut that sends", function()
		for _, case in ipairs({ { ENTER, {}, "\n" }, { TAB, {}, "\t" }, { ENTER, { ctrl = true }, "\n" },
			{ ENTER, { meta = true }, "\n" }, { ENTER, { shift = true }, "\n" } }) do
			local layer, state = typed("je sius")
			helpers.assert_eq(layer.before_key({ code = case[1], mods = case[2] }, field()), true)
			helpers.assert_eq(state.words.calls, { { n = 4, "correct", "je sius", "normal", case[3] } })
			helpers.assert_eq(state.calls, {
				{ n = 1, "capture_text_owner" },
				{ n = 4, "inject", 4, "suis", state.owner },
				{ n = 2, "apply_expansion", { backspace_count = 4, replacement = "suis" } },
				{ n = 5, "record_completion", "sius", "suis", 4, "ledger_category" },
			})
			helpers.assert_eq(state.lines,
				{ "debug dictionary.layer Last word corrected before it is sent (edit): 4 char(s) replaced." })
		end
	end)

	helpers.it("leaves every other key and shortcut alone", function()
		for _, case in ipairs({ { EvdevCodes.KEY_SPACE, {} }, { ENTER, { alt = true } }, { ENTER, { altgr = true } },
			{ TAB, { shift = true } }, { TAB, { ctrl = true } }, { TAB, { alt = true } } }) do
			local layer, state = typed("je sius")
			helpers.assert_eq(layer.before_key({ code = case[1], mods = case[2] }, field()), false)
			helpers.assert_eq(state.words.calls, {})
			helpers.assert_eq(state.calls, {})
		end
	end)

	helpers.it("corrects with the shipped dictionaries while the words are not here", function()
		local layer, state = Fixture.ready(function(state) state.buffer = "on tres" end)
		helpers.assert_eq(layer.before_key({ code = ENTER, mods = {} }, field()), true)
		local injected = Fixture.calls_of(state, "inject")
		helpers.assert_eq({ injected[1][1], injected[1][2] }, { 4, "très" })
		helpers.assert_eq(Fixture.calls_of(state, "record_completion"), { { n = 4, "tres", "très", 4, "ledger_category" } })
		helpers.assert_eq(state.words.calls[#state.words.calls][1], "follow", "the word engine is not asked for a word")
	end)
end

--- What leaves the last word as typed.
local function silent_cases()
	helpers.it("leaves the last word alone wherever the layer is silent", function()
		local cases = {
			{ "the setting", function(s) s.settings.correct_send = false end },
			{ "corrections off", function(s) s.settings.correct = "off" end },
			{ "corrections offered", function(s) s.settings.correct = "offer" end },
			{ "a dry run", function(_, ports) ports.dry_run = true end },
			{ "an excluded application", nil, { app_id = "kitty" } },
			{ "a disabled application", function(s) s.settings.disabled_apps = { "gedit" } end },
			{ "a protected field", nil, { blocked = true } },
			{ "a preview", nil, { preview_showing = true } },
			{ "an unseen word start", function(s) s.buffer, s.at_boundary = "sius", false end },
			{ "a word already ended", function(s) s.buffer = "je sius " end },
			{ "a trigger", nil, { claimed = function(word) return word == "sius" end } },
			{ "no field to write in", function(s) s.owner = nil end },
			{ "one of the user's own words", function() Learned.keep("sius") end },
			{ "a text left alone", function() Quiet.toggle() end },
		}
		for _, case in ipairs(cases) do
			local layer, state = typed("je sius", case[2])
			local corrected = layer.before_key({ code = ENTER, mods = {} }, field(case[3]))
			if Quiet.is_on() then Quiet.toggle() end
			helpers.assert_eq(corrected, false, case[1])
			helpers.assert_eq(Fixture.calls_of(state, "inject"), {}, case[1])
			helpers.assert_eq(Fixture.calls_of(state, "apply_expansion"), {}, case[1])
		end
	end)

	helpers.it("learns a word a shortcut sends, since no end of word will be read", function()
		local layer, state = typed("le zorblax")
		helpers.assert_eq(layer.before_key({ code = ENTER, mods = {} }, field()), false)
		helpers.assert_eq(#state.words.calls, 1, "Enter itself is read as an end of word, which learns it")
		Recorder.take(state.words.calls)
		helpers.assert_eq(layer.before_key({ code = ENTER, mods = { ctrl = true } }, field()), false)
		helpers.assert_eq(state.words.calls[2], { n = 3, "learn", "le zorblax", "\n" })
	end)

	helpers.it("forgets the word before the cursor when the correction was not typed", function()
		for _, refusal in ipairs({ { ok = false, error = "no keyboard" }, "raised" }) do
			local layer, state = typed("je sius", function(state)
				if refusal == "raised" then state.inject_error = "no keyboard" else state.delivery = refusal end
			end)
			helpers.assert_eq(layer.before_key({ code = ENTER, mods = {} }, field()), false)
			helpers.assert_eq(Fixture.calls_of(state, "reset"), { { n = 4, false, nil, nil, "gone" } })
			helpers.assert_eq(state.lines, { "error dictionary.layer The last word was not corrected; "
				.. "the word buffer is reset: no keyboard." })
			state.buffer = "je suis\n"
			helpers.assert_eq(layer.take_back(UNDO), false, "nothing to take back")
		end
	end)
end





-- ===================================
-- ===================================
-- ======= 2/ The Backspace ==========
-- ===================================
-- ===================================

--- The word corrected at Enter, then the buffer as Enter leaves it.
local function sent(key, adjust)
	local layer, state = typed("je sius", adjust)
	helpers.assert_eq(layer.before_key(key or { code = ENTER, mods = {} }, field()), true)
	Recorder.take(state.calls)
	Recorder.take(state.words.calls)
	Recorder.take(state.lines)
	state.buffer = "je suis\n"
	return layer, state
end

--- What the Backspace after Enter does.
local function undo_cases()
	helpers.it("gives the word back as typed, and never Enter", function()
		local layer, state = sent()
		helpers.assert_eq(layer.before_key({ code = BACKSPACE, mods = {} }, field()), false)
		helpers.assert_eq(layer.take_back(UNDO), true)
		helpers.assert_eq(state.words.calls, { { n = 2, "keep", "sius" } }, "it is a word from now on")
		helpers.assert_eq(state.calls[1], { n = 2, "caret_steps", "suis" })
		helpers.assert_eq(state.calls[2], { n = 4, "inject", 7, "sius", state.owner })
		helpers.assert_eq({ state.calls[3][1], state.calls[3][2], state.calls[3][3] }, { "restore", "je sius", true })
		helpers.assert_eq(state.lines, { "debug dictionary.layer The last word is back as typed (4 char(s))." })
		helpers.assert_eq(layer.take_back(UNDO), false, "once")
	end)

	helpers.it("leaves the Backspace to the application when the word is no longer its own", function()
		local cases = {
			{ "undo off", nil, { enabled = false, window_ms = 1000 } },
			{ "too late", nil, { enabled = true, window_ms = -1 } },
			{ "another text", function(state) state.buffer = "je suis\nb" end },
			{ "another field", function(state) state.owner.current = function() return false end end },
		}
		for _, case in ipairs(cases) do
			local layer, state = sent()
			if case[2] then case[2](state) end
			helpers.assert_eq(layer.take_back(case[3] or UNDO), false, case[1])
			helpers.assert_eq(Fixture.calls_of(state, "inject"), {}, case[1])
			helpers.assert_eq(state.words.calls, {}, case[1])
			state.owner.current, state.buffer = nil, "je suis\n"
			helpers.assert_eq(layer.take_back(UNDO), false, "a later Backspace finds nothing")
		end
	end)

	helpers.it("forgets the word before the cursor when it could not be given back", function()
		local layer, state = sent()
		state.inject_error = "no keyboard"
		helpers.assert_eq(layer.take_back(UNDO), true)
		helpers.assert_eq(Fixture.calls_of(state, "reset"), { { n = 4, false, nil, nil, "gone" } })
		helpers.assert_eq(Fixture.calls_of(state, "restore"), {})
		helpers.assert_eq(state.lines, { "error dictionary.layer The last word was not given back: no keyboard." })
	end)

	helpers.it("takes nothing back after Tab, a shortcut or another key", function()
		for _, key in ipairs({ { code = TAB, mods = {} }, { code = ENTER, mods = { ctrl = true } } }) do
			local layer, state = sent(key)
			state.buffer = "je suis" .. (key.code == TAB and "\t" or "\n")
			helpers.assert_eq(layer.take_back(UNDO), false)
		end
		local layer = sent()
		layer.before_key({ code = EvdevCodes.KEY_SPACE, mods = {} }, field())
		helpers.assert_eq(layer.take_back(UNDO), false)
	end)
end

helpers.describe("dictionary layer at the keys that leave the line", function()
	correcting_keys()
	silent_cases()
	undo_cases()
end)
