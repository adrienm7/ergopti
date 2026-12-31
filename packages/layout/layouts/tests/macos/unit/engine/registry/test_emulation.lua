--- tests/unit/layouts/engine/registry/test_emulation.lua

--- ==============================================================================
--- MODULE: Layout Emulation (macOS)
--- DESCRIPTION:
--- Drives the keymap tap's rewrite of layouts/engine/registry/emulation.lua with
--- the shipped registry layouts and a recorded key-down: the event carries the
--- emulated text, a dead key is deleted, a shortcut chord takes the system
--- layout's key code, and the ISO key pair is named by the keyboard's geometry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local KEYCODES = Json.decode(read_all(helpers.shared("layouts/data/mac_keycodes.json")))
local REGISTRY = Json.decode_lossless(read_all(helpers.shared("layouts/data/keycodes/physical_keys.json")))
local INDEX = Json.decode(read_all(helpers.shared(require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/index.json")))

-- macOS virtual key codes of the keys the cases press (ANSI numbering).
local KC_Q, KC_D, KC_C, KC_BACKSLASH, KC_DELETE, KC_ISO_PAIR = 12, 2, 8, 42, 51, 10

--- A recorded key-down.
local function event(flags, chars)
	local e = { flags = flags or {}, chars = chars or "", unicode = nil, keycode = nil }
	function e:getFlags() return self.flags end
	function e:getCharacters() return self.chars end
	function e:setUnicodeString(text) self.unicode = text end
	function e:setKeyCode(code) self.keycode = code end
	function e:setFlags(value) self.flags = value end
	function e:getProperty() return self.autorepeat and 1 or 0 end
	return e
end

--- A fresh module with recorded collaborators and the given [layout] table.
local function fixture(layout, form, source_override)
	package.loaded["layouts.engine.registry.emulation"] = nil
	local M = require("layouts.engine.registry.emulation")
	local record = { paused = false, now = 0, posted = {} }
	M.init({
		read_config = function() return { layout = layout } end,
		default_for = require("menu.engine.manifest_reader").default_for,
		source = source_override or function(id)
			for _, entry in ipairs(INDEX.layouts) do
				if entry.id == id then
					return { id = id, text = read_all(helpers.shared(require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/" .. entry.file)),
						convention = entry.keycode_convention, composer = false }
				end
			end
			return nil, "not shipped"
		end,
		keycodes = function() return KEYCODES end,
		registry = function() return REGISTRY end,
		shortcut_layouts = function() return Json.decode(read_all(helpers.shared("layouts/data/shortcut_layouts.json"))) end,
		keyboard_type = function() return 1 end,
		physical_code = function(entry)
			local iso = type(entry.macos_iso) == "table" and entry.macos_iso.hs or entry.hs
			if form == "iso" then return iso end
			return entry.hs
		end,
		keycode_for_char = function(char) return (record.keys or { z = 6, c = 8 })[char] end,
		is_active = function() return not record.paused end,
		autorepeat = function(e) return e.autorepeat == true end,
		now_ms = function() return record.now end,
		option_sides = function(e) return { left = e.left_option == true, right = e.right_option == true } end,
		typed_text = function() return record.before or "" end,
		frontmost_app = function() return record.front end,
		ergopti_source_selected = function() return record.ergopti_source == true end,
		post = function(outputs)
			for _, output in ipairs(outputs) do
				if output.type == "text" then record.posted[#record.posted + 1] = output.text
				else
					local names = {}
					for name, held in pairs(output.flags) do if held then names[#names + 1] = name end end
					table.sort(names)
					record.posted[#record.posted + 1] = output.key_code .. "+" .. table.concat(names, "+")
				end
			end
			return true
		end,
	})
	return M, record
end

helpers.describe("layout emulation (macOS keymap tap)", function()
	helpers.it("leaves every key-down untouched while no layout is emulated", function()
		local M = fixture({})
		helpers.assert_true(M.reload(), "an empty configuration reloads")
		local e = event()
		helpers.assert_true(not M.key_down(e, KC_Q), "not deleted")
		helpers.assert_nil(e.unicode, "not rewritten")
	end)

	-- The number-row menu counted any running emulation as typing the row, so
	-- it offered an ordering nothing applied with the base layer or the number
	-- row switched off (emulated-number-row-availability).
	helpers.it("says it orders the number row only with its base layer and number row on (emulated-number-row-availability)", function()
		for _, case in ipairs({
			{ { ergopti_base = true, ergopti_variant = "ergopti" }, true },
			{ { ergopti_base = true, ergopti_variant = "ergopti", emulate_number_row = false }, false },
			{ { emulated_layout = "ergol", ergopti_base = false, ergopti_alt_gr = true }, false },
		}) do
			local M = fixture(case[1])
			helpers.assert_true(M.reload(), "the layout loads")
			helpers.assert_true(M.status().active, "the emulation runs")
			helpers.assert_eq(M.status().number_row, case[2], "the number row typed by the emulation")
		end
		local M = fixture({})
		M.reload()
		helpers.assert_eq(M.status().number_row, false, "nothing emulated orders nothing")
	end)

	-- « Touches de jeu » (maintainer decision of 2026-11-26): the key code is
	-- what a keyCode-reading game binds; only the string was ever rewritten.
	helpers.it("keeps the physical key code by default and moves it under « letters » (game-keys-letters)", function()
		local M, record = fixture({ ergopti_base = true, ergopti_variant = "ergopti" })
		helpers.assert_true(M.reload(), "the shipped Ergopti layout loads")
		record.keys = { ["è"] = 33 }
		local e = event({}, "q")
		M.key_down(e, KC_Q)
		helpers.assert_eq(e.unicode, "è")
		helpers.assert_nil(e.keycode, "physical: the key code stays the physical key's")
		local L, letters = fixture({ ergopti_base = true, ergopti_variant = "ergopti", game_keys_apps = { ["com.example.Game"] = "letters" } })
		L.reload()
		letters.keys = { ["è"] = 33 }
		letters.front = "com.example.Game"
		local down = event({}, "q")
		L.key_down(down, KC_Q)
		helpers.assert_eq(down.keycode, 33, "letters: the input source's key that types è")
		helpers.assert_eq(down.unicode, "è", "the character stays Ergopti's")
		local up = event({}, "q")
		helpers.assert_true(not L.key_up(up, KC_Q), "the release is kept")
		helpers.assert_eq(up.keycode, 33, "the release goes out on the same key code")
		letters.front = "com.apple.TextEdit"
		local other = event({}, "q")
		L.key_down(other, KC_Q)
		helpers.assert_nil(other.keycode, "another application follows the global choice")
	end)

	helpers.it("moves the key code over the installed Ergopti layout under « letters » (game-keys-letters)", function()
		local M, record = fixture({ game_keys = "letters" })
		M.reload()
		record.ergopti_source = true
		local e = event({}, "e")
		helpers.assert_true(not M.key_down(e, KC_D), "the event is kept")
		helpers.assert_eq(e.keycode, 14, "the US key of e")
		helpers.assert_nil(e.unicode, "the installed layout's string is untouched")
		record.ergopti_source = false
		local plain = event({}, "e")
		M.key_down(plain, KC_D)
		helpers.assert_nil(plain.keycode, "another input source is left alone")
	end)

	helpers.it("rewrites a key-down to the emulated Ergopti text", function()
		local M = fixture({ ergopti_base = true, ergopti_variant = "ergopti" })
		helpers.assert_true(M.reload(), "the shipped Ergopti layout loads")
		local e = event({}, "q")
		helpers.assert_true(not M.key_down(e, KC_Q), "the event is kept")
		helpers.assert_eq(e.unicode, "è", "it carries Ergopti's è")
	end)

	helpers.it("deletes a dead key and composes the next key-down", function()
		local M = fixture({ ergopti_base = true, ergopti_variant = "ergopti" })
		M.reload()
		helpers.assert_true(M.key_down(event(), KC_BACKSLASH), "the dead key is deleted")
		local e = event({}, "d")
		helpers.assert_true(not M.key_down(e, KC_D), "the next key is kept")
		helpers.assert_eq(e.unicode, "ê", "circumflex + e")
		helpers.assert_true(M.key_down(event(), KC_BACKSLASH), "a new dead key")
		helpers.assert_true(not M.key_down(event(), KC_DELETE), "Delete passes")
		local after = event({}, "d")
		M.key_down(after, KC_D)
		helpers.assert_eq(after.unicode, "e", "Delete dropped the dead key")
	end)

	helpers.it("drops a pending dead key at a pause so it never composes after the resume (pause-drops-dead-key)", function()
		local M, record = fixture({ ergopti_base = true, ergopti_variant = "ergopti" })
		M.reload()
		helpers.assert_eq(M.drop_pending_dead_key(), false, "nothing pending, nothing dropped")
		helpers.assert_true(M.key_down(event(), KC_BACKSLASH), "the dead key is deleted")
		record.paused = true
		helpers.assert_eq(M.drop_pending_dead_key(), true, "the pause drops the pending dead key")
		record.paused = false
		local after = event({}, "d")
		M.key_down(after, KC_D)
		helpers.assert_eq(after.unicode, "e", "the resumed key types alone, no stale circumflex")
	end)

	helpers.it("moves a Cmd chord to the system layout's key of the Command-level character", function()
		local M = fixture({ emulated_layout = "ergopti", ergopti_base = true })
		M.reload()
		local e = event({ cmd = true }, "q")
		helpers.assert_true(not M.key_down(e, KC_Q), "the chord is kept")
		helpers.assert_eq(e.keycode, 6, "Cmd+Z where Ergopti has z")
		helpers.assert_nil(e.unicode, "a chord's text is the application's")
	end)

	helpers.it("sends the shortcuts of another layout and types its own (shortcut-layout)", function()
		local M, record = fixture({ emulated_layout = "ergopti", ergopti_base = true, shortcut_layout = "azerty" })
		helpers.assert_true(M.reload(), "the choice loads")
		record.keys = { a = 0, z = 6 }
		for _, flags in ipairs({ { cmd = true }, { ctrl = true }, { cmd = true, shift = true } }) do
			local e = event(flags, "q")
			helpers.assert_true(not M.key_down(e, KC_Q), "the chord is kept")
			helpers.assert_eq(e.keycode, 0, "the A of AZERTY, not the layout's z")
		end
		local typed = event({}, "q")
		M.key_down(typed, KC_Q)
		helpers.assert_eq(typed.unicode, "è", "the key still types è")
	end)

	-- A chord of two modifiers takes the key of the layout's character, as a
	-- single-modifier chord does, the held flags kept (ILD-1, decided by the
	-- maintainer on 2026-11-11: the logical key everywhere; two-modifier-chord).
	helpers.it("moves a chord of two modifiers to the layout character's key (two-modifier-chord)", function()
		local M = fixture({ emulated_layout = "ergopti", ergopti_base = true })
		M.reload()
		for _, flags in ipairs({ { cmd = true, shift = true }, { cmd = true, alt = true } }) do
			local e = event(flags, "q")
			helpers.assert_true(not M.key_down(e, KC_Q), "the chord is kept")
			helpers.assert_eq(e.keycode, 6, "Z where Ergopti has z")
			helpers.assert_eq(e.flags, flags, "with the modifiers the hand holds")
			helpers.assert_nil(e.unicode)
		end
	end)

	-- Ctrl+AltGr (Ctrl+Option) sends Ctrl and the logical key with Option
	-- suspended, as Linux does (ILD-2, decided by the maintainer on 2026-11-11;
	-- ctrl-altgr-logical).
	helpers.it("sends Ctrl and the logical key for Ctrl+AltGr, Option suspended (ctrl-altgr-logical)", function()
		local M = fixture({ emulated_layout = "ergopti", ergopti_base = true })
		M.reload()
		for _, held in ipairs({ { ctrl = true, alt = true }, { ctrl = true, alt = true, shift = true } }) do
			local e = event(held, "q")
			helpers.assert_true(not M.key_down(e, KC_Q), "the chord is kept")
			helpers.assert_eq(e.keycode, 6, "Ctrl+Z where Ergopti has z")
			helpers.assert_eq(e.flags, { ctrl = true, shift = held.shift }, "Ctrl kept, Option suspended")
			helpers.assert_nil(e.unicode, "a chord's text is the application's")
		end
	end)

	-- SendEvent "^{z}" sends a matched down and up; the release kept the
	-- physical key code, so applications saw z down never released and a Q up
	-- with no down (ILM-001, cmd-chord-release).
	helpers.it("releases a moved Cmd chord on the key code it was pressed on (cmd-chord-release)", function()
		local M = fixture({ emulated_layout = "ergopti", ergopti_base = true })
		M.reload()
		local down = event({ cmd = true }, "q")
		M.key_down(down, KC_Q)
		helpers.assert_eq(down.keycode, 6, "Cmd+Z where Ergopti has z")
		local up = event({ cmd = true }, "q")
		up.keycode = KC_Q
		helpers.assert_true(not M.key_up(up, KC_Q), "the release is kept")
		helpers.assert_eq(up.keycode, 6, "and released on the same key code")
		local next_up = event({}, "q")
		next_up.keycode = KC_Q
		M.key_up(next_up, KC_Q)
		helpers.assert_eq(next_up.keycode, KC_Q, "only once")
	end)

	-- With a non-Latin input source hs.keycodes.map has no Latin letter, and
	-- the chord silently kept the physical key code: Cmd + physical D (Ergopti
	-- e) went out as Cmd+D. macOS resolves a Command shortcut on the US
	-- positions there, so the fallback is the character's US key code
	-- (ILM-002, cmd-chord-us-key).
	helpers.it("finds a character's US key code for a source that lacks it (cmd-chord-us-key)", function()
		local M = fixture({ emulated_layout = "ergopti", ergopti_base = true })
		local table_of = require("core.text.engine.json").decode(assert(require("core.fs.adapters.file_system").read(
			require("core.fs.engine.paths").shared("layouts/data/mac_keycodes.json"))))
		helpers.assert_eq(M.us_keycode("e", table_of), 14, "kVK_ANSI_E")
		helpers.assert_eq(M.us_keycode("Z", table_of), 6, "kVK_ANSI_Z")
		helpers.assert_eq(M.us_keycode("1", table_of), 18, "kVK_ANSI_1")
		helpers.assert_eq(M.us_keycode(".", table_of), 47, "kVK_ANSI_Period")
		helpers.assert_nil(M.us_keycode("é", table_of), "no US key: none")
	end)

	helpers.it("types the Option level as AltGr and clears the Option flag", function()
		local M = fixture({ emulated_layout = "ergol", ergopti_base = true, ergopti_alt_gr = true })
		M.reload()
		local e = event({ alt = true, shift = false }, "œ")
		helpers.assert_true(not M.key_down(e, KC_Q), "kept")
		helpers.assert_eq(e.unicode, "^", "Ergo-L's AltGr symbol")
		helpers.assert_nil(e.flags.alt, "no application reads an Option chord")
	end)

	-- AltGr and Shift+AltGr were off by default, so choosing Ergopti+ typed the
	-- system layout's Option characters (maintainer report of 2026-11-23). The
	-- four layers are on by default and the selection is their one gate
	-- (layout-selection-is-the-gate).
	helpers.it("types the four layers of a selected layout by default (layout-selection-is-the-gate)", function()
		local M = fixture({ ergopti_variant = "ergopti_plus" })
		helpers.assert_true(M.reload(), "the selected layout loads")
		local altgr = event({ alt = true }, "œ")
		helpers.assert_true(not M.key_down(altgr, KC_Q), "kept")
		helpers.assert_eq(altgr.unicode, "`", "Ergopti+'s AltGr level")
		local shift_altgr = event({ alt = true, shift = true }, "Œ")
		helpers.assert_true(not M.key_down(shift_altgr, KC_Q), "kept")
		helpers.assert_eq(shift_altgr.unicode, "„", "Ergopti+'s Shift+AltGr level")
		local unticked = fixture({ ergopti_variant = "ergopti_plus", ergopti_alt_gr = false })
		unticked.reload()
		local passed = event({ alt = true }, "œ")
		helpers.assert_true(not unticked.key_down(passed, KC_Q), "kept")
		helpers.assert_nil(passed.unicode, "an unchecked AltGr layer is left to the system layout")
		local base = event({}, "q")
		unticked.key_down(base, KC_Q)
		helpers.assert_eq(base.unicode, "è", "the base layer stays emulated")
		local none = fixture({ ergopti_base = true, ergopti_alt_gr = true, ergopti_variant = "none" })
		helpers.assert_true(none.reload(), "« None » reloads")
		helpers.assert_true(not none.status().active, "« None » emulates nothing, whatever the layers")
	end)

	helpers.it("names the ISO key pair by the keyboard's geometry", function()
		local ansi = fixture({ emulated_layout = "ergopti", ergopti_base = true }, "ansi")
		ansi.reload()
		local on_ansi = event()
		ansi.key_down(on_ansi, KC_ISO_PAIR)
		helpers.assert_eq(on_ansi.unicode, "ê", "code 10 is the ISO key left of Z behind the ANSI virtual keyboard")
		local iso = fixture({ emulated_layout = "ergopti", ergopti_base = true }, "iso")
		iso.reload()
		local on_iso = event()
		iso.key_down(on_iso, KC_ISO_PAIR)
		helpers.assert_eq(on_iso.unicode, "$", "code 10 is the key left of 1 on an ISO keyboard")
	end)

	-- The magic key is a configured character since 2026-11-21: no physical key
	-- is handed over, so the emulated Ergopti+ layout types its own ★ there.
	helpers.it("types the emulated layout's own ★ key and lets a paused driver through", function()
		local M, record = fixture({ emulated_layout = "ergopti_plus", ergopti_base = true })
		M.reload()
		local magic = event({}, "c")
		helpers.assert_true(not M.key_down(magic, KC_C), "kept")
		helpers.assert_eq(magic.unicode, "★", "the layout types its ★ key itself")
		record.paused = true
		local paused = event({}, "q")
		M.key_down(paused, KC_Q)
		helpers.assert_nil(paused.unicode, "a paused driver types the system layout")
	end)

	helpers.it("leaves a row switched off to the system layout (emulation-row-switch-null-registry)", function()
		-- The registry is decoded losslessly, as in production: its JSON nulls
		-- must still read as character keys for the rows to exist at all.
		local M = fixture({ ergopti_base = true, ergopti_variant = "ergopti_plus", emulate_top_row = false })
		helpers.assert_true(M.reload(), "Ergopti+ loads with the top row off")
		local top = event()
		helpers.assert_true(not M.key_down(top, KC_Q), "the top-row key is not deleted")
		helpers.assert_nil(top.unicode, "the top row types the system layout")
		local home = event()
		M.key_down(home, KC_D)
		helpers.assert_true(home.unicode ~= nil, "the home row is still emulated")
	end)

	helpers.it("turns itself off with an error on a layout it cannot read", function()
		local M = fixture({ emulated_layout = "missing", ergopti_base = true })
		helpers.assert_true(not M.reload(), "the reload refuses")
		helpers.assert_true(M.status().error ~= nil, "the reason is kept for the menu")
		local e = event({}, "q")
		M.key_down(e, KC_Q)
		helpers.assert_nil(e.unicode, "the key is the system layout's")
	end)
end)


-- macOS key codes of the keys the source emulation cases press (ANSI numbering).
local KC_A, KC_SPACE, KC_TAB, KC_HOME, KC_INTL, KC_INSERT, KC_F1, KC_B, KC_END = 0, 49, 48, 115, 10, 114, 122, 11, 119

--- A module emulating the source fixture's compiled layout with the emulation
--- fixture's macOS table on top (common/tests/corpus/layouts/source/).
local function source_fixture(table_)
	local corpus = "tests/corpus/layouts/source/"
	local emulation = table_ or Json.decode(read_all(helpers.shared(corpus .. "_generated/emulation.json"))).macos
	return fixture({ emulated_layout = "composed", ergopti_base = true }, "ansi", function(id)
		if id ~= "composed" then return nil, "not composed" end
		return { id = id, text = read_all(helpers.shared(corpus .. "source.keylayout")), convention = "iso",
			composer = true, emulation = emulation }
	end)
end

helpers.describe("layout emulation (macOS): a layout source's records", function()
	-- layout-context-keys-emulation: a layout's own repeat and magic keys type
	-- from the hotstrings' buffer, the text typed before the key-down.
	helpers.it("types a layout's repeat and magic keys from the text typed before (layout-context-keys)", function()
		local corpus = "tests/corpus/layouts/source/"
		local M, record = source_fixture(Json.decode(read_all(helpers.shared(corpus .. "_generated/context_emulation.json"))).macos)
		helpers.assert_true(M.reload(), "the composed layout and its table load")
		local KC_QUOTE = 39
		for _, case in ipairs({ { KC_INTL, "book", "k" }, { KC_QUOTE, "the", "d" }, { KC_QUOTE, "ace", "s" } }) do
			record.before = case[2]
			local e = event({}, "x")
			M.key_down(e, case[1])
			helpers.assert_eq(e.unicode, case[3], "after " .. case[2])
		end
		record.before = "x"
		local nothing = event({}, "x")
		helpers.assert_true(M.key_down(nothing, KC_QUOTE), "a magic key typing nothing is deleted")
		helpers.assert_nil(nothing.unicode, "and types nothing")
	end)

	helpers.it("types a held custom modifier's layer until its key-up (source-emulation)", function()
		local M = source_fixture()
		helpers.assert_true(M.reload(), "the composed layout and its table load")
		helpers.assert_true(M.key_down(event(), KC_INTL), "the modifier key-down is deleted")
		local repeated = event()
		repeated.autorepeat = true
		helpers.assert_true(M.key_down(repeated, KC_INTL), "its repeats are deleted")
		local e = event({}, "a")
		helpers.assert_true(not M.key_down(e, KC_A), "a key of its layer rides its own event")
		helpers.assert_eq(e.unicode, "α")
		helpers.assert_true(M.key_up(event(), KC_INTL), "the modifier key-up is deleted")
		local after = event({}, "a")
		helpers.assert_true(not M.key_down(after, KC_A))
		helpers.assert_eq(after.unicode, "a", "the keylayout types again")
	end)

	helpers.it("keeps a custom modifier held through a pause until its key-up (pause-keeps-held-modifier)", function()
		local M, record = source_fixture()
		helpers.assert_true(M.reload())
		helpers.assert_true(M.key_down(event(), KC_INTL), "the modifier is held")
		record.paused = true
		M.drop_pending_dead_key()
		record.paused = false
		local e = event({}, "a")
		helpers.assert_true(not M.key_down(e, KC_A))
		helpers.assert_eq(e.unicode, "α", "a full reset at pause would have dropped the hold")
		helpers.assert_true(M.key_up(event(), KC_INTL), "its key-up is still owned")
		local after = event({}, "a")
		M.key_down(after, KC_A)
		helpers.assert_eq(after.unicode, "a", "and ends the layer")
	end)

	helpers.it("toggles a locked modifier on its presses (source-emulation)", function()
		local M = source_fixture()
		helpers.assert_true(M.reload())
		helpers.assert_true(M.key_down(event(), KC_INSERT))
		helpers.assert_true(M.key_up(event(), KC_INSERT))
		local e = event({}, "a")
		M.key_down(e, KC_A)
		helpers.assert_eq(e.unicode, "あ")
		helpers.assert_true(M.key_down(event(), KC_INSERT), "a second press unlocks it")
		local after = event({}, "a")
		M.key_down(after, KC_A)
		helpers.assert_eq(after.unicode, "a")
	end)

	helpers.it("rewrites a shortcut and a remap to their key, key-up included (source-emulation)", function()
		local M = source_fixture()
		helpers.assert_true(M.reload())
		local e = event({ ctrl = true }, "a")
		helpers.assert_true(not M.key_down(e, KC_A))
		helpers.assert_eq(e.keycode, KC_B, "Ctrl+A becomes Ctrl+B")
		helpers.assert_eq(e.flags, { ctrl = true })
		local up = event()
		helpers.assert_true(not M.key_up(up, KC_A))
		helpers.assert_eq(up.keycode, KC_B, "its key-up releases B")
		local home = event({ shift = true })
		helpers.assert_true(not M.key_down(home, KC_HOME))
		helpers.assert_eq(home.keycode, KC_END)
		helpers.assert_eq(home.flags, { shift = true }, "a remap keeps the held modifiers")
	end)

	helpers.it("types a tap-hold's tap and adds its held modifier to the keys under it (source-emulation)", function()
		local M, record = source_fixture()
		helpers.assert_true(M.reload())
		record.now = 0
		helpers.assert_true(M.key_down(event(), KC_SPACE))
		record.now = 100
		helpers.assert_true(M.key_up(event(), KC_SPACE))
		helpers.assert_eq(record.posted, { " " }, "released before its threshold: the tap, posted")
		record.now = 1000
		helpers.assert_true(M.key_down(event(), KC_TAB))
		record.now = 1300
		local e = event({}, "a")
		helpers.assert_true(not M.key_down(e, KC_A))
		helpers.assert_eq(e.unicode, "A", "the keylayout types it shifted")
		local f1 = event({})
		helpers.assert_true(not M.key_down(f1, KC_F1), "a key the keylayout leaves to the system")
		helpers.assert_eq(f1.flags, { shift = true }, "goes out with the held Shift")
		helpers.assert_true(M.key_up(event(), KC_TAB))
		local after = event({}, "a")
		M.key_down(after, KC_A)
		helpers.assert_eq(after.unicode, "a", "the held Shift ends with the key")
	end)

	helpers.it("posts a settled tap before the press that settled it (source-emulation)", function()
		local M, record = source_fixture()
		helpers.assert_true(M.reload())
		record.now = 0
		helpers.assert_true(M.key_down(event(), KC_SPACE))
		record.now = 50
		helpers.assert_true(M.key_down(event({}, "a"), KC_A), "the press is replayed after the tap")
		helpers.assert_eq(record.posted, { " ", "a" })
	end)

	helpers.it("refuses a malformed table and drops held state on reset (source-emulation)", function()
		local bad = Json.decode(read_all(helpers.shared("tests/corpus/layouts/source/_generated/emulation.json"))).macos
		bad.version = 2
		local refused = source_fixture(bad)
		helpers.assert_true(not refused.reload(), "the reload fails")
		helpers.assert_true(not refused.key_down(event(), KC_INTL), "the key passes")
		local M = source_fixture()
		helpers.assert_true(M.reload())
		helpers.assert_true(M.key_down(event(), KC_INTL))
		M.reset()
		local e = event({}, "a")
		M.key_down(e, KC_A)
		helpers.assert_eq(e.unicode, "a", "the custom modifier no longer holds")
	end)
end)

-- Neo 2's levels: its emulation table on top of the source fixture's keylayout.
local KC_Y, KC_EQUAL, KC_RIGHT_OPTION, KC_KEYPAD_EQUAL = 16, 24, 61, 81
local function neo_table()
	return Json.decode(read_all(helpers.shared("tests/corpus/layouts/source/_generated/neo2_emulation.json"))).macos
end

--- Right Option's flagsChanged edge, its device flag set while it is down.
local function right_option(down)
	local e = event(down and { alt = true } or {})
	e.right_option = down
	return e
end

helpers.describe("layout emulation (macOS): Neo 2's Mod4 on right Option", function()
	helpers.it("holds Mod4 on right Option and clears its Option flag from the keys under it (layout-levels-emulation)",
		function()
		local M = source_fixture(neo_table())
		helpers.assert_true(M.reload(), "the Neo table loads")
		helpers.assert_true(M.holds_modifier_key("AltRight"), "AltGr holds Mod4")
		helpers.assert_true(M.flags_changed(right_option(true), KC_RIGHT_OPTION), "its press edge is deleted")
		local e = event({ alt = true }, "x")
		e.right_option = true
		helpers.assert_true(not M.key_down(e, KC_Y), "the Mod4 text rides the event")
		helpers.assert_eq(e.unicode, "¡")
		helpers.assert_eq(e.flags.alt, nil, "no application reads right Option as Option")
		local chord = event({ alt = true, cmd = true }, "y")
		chord.right_option = true
		M.key_down(chord, KC_Y)
		helpers.assert_eq(chord.flags.alt, nil, "a key Mod4 leaves to macOS goes out without Option")
		helpers.assert_true(M.flags_changed(right_option(false), KC_RIGHT_OPTION), "its release edge is deleted")
		local after = event({}, "k")
		M.key_down(after, KC_Y)
		helpers.assert_true(after.unicode ~= "¡", "the release returns to the base level")
	end)

	helpers.it("keeps the Option flag of a left Option held with Mod4 (layout-levels-emulation)", function()
		local M = source_fixture(neo_table())
		helpers.assert_true(M.reload())
		M.flags_changed(right_option(true), KC_RIGHT_OPTION)
		local e = event({ alt = true, cmd = true }, "y")
		e.right_option, e.left_option = true, true
		M.key_down(e, KC_Y)
		helpers.assert_eq(e.flags.alt, true, "the user's own left Option is kept")
	end)

	helpers.it("types the Mod4 dead diaeresis on the next base key (layout-levels-emulation)", function()
		local M = source_fixture(neo_table())
		helpers.assert_true(M.reload())
		M.flags_changed(right_option(true), KC_RIGHT_OPTION)
		local dead = event({ alt = true })
		dead.right_option = true
		helpers.assert_true(M.key_down(dead, KC_EQUAL), "the dead key-down is deleted")
		local repeated = event({ alt = true })
		repeated.right_option, repeated.autorepeat = true, true
		helpers.assert_true(M.key_down(repeated, KC_EQUAL), "its auto-repeat is deleted")
		helpers.assert_true(M.key_up(event({ alt = true }), KC_EQUAL), "its key-up is deleted")
		M.flags_changed(right_option(false), KC_RIGHT_OPTION)
		local e = event({}, "a")
		helpers.assert_true(not M.key_down(e, KC_D), "the composed text rides the event")
		helpers.assert_eq(e.unicode, "ä")
	end)

	-- macOS reports Caps Lock to a tap only as the lock flag on a press: the
	-- Karabiner rule relays it as keypad = (caps-lock-level-karabiner-relay).
	helpers.it("holds Mod3 on Caps Lock relayed by Karabiner as keypad = (caps-lock-level-karabiner-relay)", function()
		local M = source_fixture(neo_table())
		helpers.assert_true(M.reload(), "the Neo table loads")
		helpers.assert_true(M.caps_lock_level(), "the table holds Mod3 on Caps Lock")
		local relay = { on = true, changes = {} }
		M.set_caps_lock_relay({ relayed = function() return relay.on end,
			changed = function(holds) relay.changes[#relay.changes + 1] = holds end })
		helpers.assert_true(M.key_down(event(), KC_KEYPAD_EQUAL), "the relayed press is deleted")
		local e = event({}, "y")
		helpers.assert_true(not M.key_down(e, KC_Y), "the Mod3 text rides the event")
		helpers.assert_eq(e.unicode, "!")
		local repeated = event()
		repeated.autorepeat = true
		helpers.assert_true(M.key_down(repeated, KC_KEYPAD_EQUAL), "its auto-repeat is deleted")
		helpers.assert_true(M.key_up(event(), KC_KEYPAD_EQUAL), "the relayed release is deleted")
		local after = event({}, "k")
		M.key_down(after, KC_Y)
		helpers.assert_true(after.unicode ~= "!", "the release returns to the base level")
		helpers.assert_eq(#relay.changes, 0, "a reload that keeps the level asks for no new rules")
	end)

	helpers.it("leaves keypad = alone without the Karabiner relay (caps-lock-level-karabiner-relay)", function()
		local M = source_fixture(neo_table())
		helpers.assert_true(M.reload())
		local unregistered = event({}, "=")
		helpers.assert_true(not M.key_down(unregistered, KC_KEYPAD_EQUAL), "no relay registered: keypad = types")
		M.key_up(event(), KC_KEYPAD_EQUAL)
		M.set_caps_lock_relay({ relayed = function() return false end, changed = function() end })
		local off = event({}, "=")
		helpers.assert_true(not M.key_down(off, KC_KEYPAD_EQUAL), "the integration off: keypad = types")
		local e = event({}, "y")
		M.key_down(e, KC_Y)
		helpers.assert_true(e.unicode ~= "!", "Mod3 is not held")
		helpers.assert_true(not pcall(M.set_caps_lock_relay, { relayed = function() return true end,
			changed = function() end }), "one relay owner only")
	end)

	helpers.it("tells the relay when a reload changes the Caps Lock level (caps-lock-level-removed)", function()
		local corpus = "tests/corpus/layouts/source/"
		local current = neo_table()
		local M = fixture({ emulated_layout = "composed", ergopti_base = true }, "ansi", function(id)
			if id ~= "composed" then return nil, "not composed" end
			return { id = id, text = read_all(helpers.shared(corpus .. "source.keylayout")), convention = "iso",
				composer = true, emulation = current }
		end)
		helpers.assert_true(M.reload())
		local changes = {}
		M.set_caps_lock_relay({ relayed = function() return true end,
			changed = function(holds) changes[#changes + 1] = holds end })
		current = Json.decode(read_all(helpers.shared(corpus .. "_generated/emulation.json"))).macos
		helpers.assert_true(M.reload())
		helpers.assert_eq(#changes, 1, "another layout drops the level and asks for new rules")
		helpers.assert_eq(changes[1], false)
		helpers.assert_true(not M.key_down(event({}, "="), KC_KEYPAD_EQUAL), "keypad = types again")
		current = neo_table()
		helpers.assert_true(M.reload())
		helpers.assert_eq(#changes, 2, "Neo back: the rules follow again")
		helpers.assert_eq(changes[2], true)
	end)

	helpers.it("leaves right Option to macOS for the Ergopti layouts (ergopti-emulation-unchanged)", function()
		local pinned = Json.decode(read_all(helpers.shared("tests/corpus/layouts/source/_generated/ergopti_emulation.json")))
		for file, tables in pairs(pinned) do
			local M = source_fixture(tables.macos)
			helpers.assert_true(M.reload(), file .. ": the table loads")
			helpers.assert_true(not M.holds_modifier_key("AltRight") and not M.holds_modifier_key("CapsLock"),
				file .. ": neither key holds a modifier")
			helpers.assert_true(not M.flags_changed(right_option(true), KC_RIGHT_OPTION),
				file .. ": right Option's edge reaches macOS")
		end
	end)
end)
