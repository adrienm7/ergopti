--- tests/unit/dictionary/test_last_word.lua

--- ==============================================================================
--- MODULE: Dictionary Correction At An End Of Word (macOS) Tests
--- DESCRIPTION:
--- When the keymap asks for a correction, of which text, and what each key does
--- to the word: Return alone, with Shift, in the shortcut that sends, and Tab.
--- ==============================================================================

local helpers = require("tests.helpers")
local LastWord = require("dictionary.engine.last_word")

--- The keymap's owners, whose calls are recorded.
local function keymap_over(changes)
	local world = { asked = {}, typed = {}, correction = { word = "sius", output = "suis" }, preview = false }
	for name, value in pairs(changes or {}) do world[name] = value end
	world.last_word = LastWord.new({
		state = { buffer = world.buffer or "je sius", start_is_word_boundary = true },
		registry = {
			is_terminator = function(chars) return chars ~= "a" end,
			is_known_trigger = function(word) return word == world.trigger end,
		},
		bridge = { is_hotstring_preview_visible = function() return world.preview end },
		layer = { correction_for = function(...) world.asked[#world.asked + 1] = { ... }; return world.correction end },
		expander = { try_dictionary_correction = function(...) world.typed[#world.typed + 1] = { ... }; return true end },
	})
	return world
end

helpers.describe("last word: what each key does to it", function()
	helpers.it("presses Return again with the modifiers held, and types nothing for a shortcut", function()
		helpers.assert_eq(LastWord.key_of("\r", nil), { sends = true, chord = false, leaves = false, mods = {} })
		helpers.assert_eq(LastWord.key_of("\n", { shift = true }),
			{ sends = true, chord = false, leaves = false, mods = { "shift" } })
		for _, name in ipairs({ "cmd", "ctrl" }) do
			helpers.assert_eq(LastWord.key_of("\r", { [name] = true }),
				{ sends = true, chord = true, leaves = true, mods = { name } })
		end
	end)

	helpers.it("leaves the word behind at Tab, never at a space", function()
		helpers.assert_eq(LastWord.key_of("\t", {}), { sends = false, chord = false, leaves = true })
		helpers.assert_eq(LastWord.key_of(" ", { shift = true }), { sends = false, chord = false, leaves = false })
	end)
end)

helpers.describe("last word: when it is corrected", function()
	helpers.it("asks about the text before an end character, and types the correction it gets", function()
		local world = keymap_over({ buffer = "je sius\t" })
		local flags = {}
		helpers.assert_eq(world.last_word.after_character("\t", 1, flags), true)
		helpers.assert_eq(world.asked, { { "je sius", true, "\t" } })
		helpers.assert_eq(world.typed, { { world.correction, "\t", 1, flags } })
	end)

	helpers.it("asks about the whole buffer before the shortcut that sends, which types nothing", function()
		local world = keymap_over()
		helpers.assert_eq(world.last_word.before_sending({ cmd = true }), true)
		helpers.assert_eq(world.asked, { { "je sius", true, "\r" } })
		helpers.assert_eq(world.typed, { { world.correction, "\r", 1, { cmd = true } } })
	end)

	helpers.it("leaves the key alone after a letter, under a preview, with Option or at a trigger", function()
		helpers.assert_eq(keymap_over().last_word.after_character("a", 1, {}), false)
		local shown = keymap_over({ preview = true })
		helpers.assert_eq(shown.last_word.after_character(" ", 1, {}), false)
		helpers.assert_eq(shown.last_word.before_sending({ cmd = true }), false)
		local trigger = keymap_over({ trigger = "sius" })
		helpers.assert_eq(trigger.last_word.before_sending({ cmd = true }), false)
		local option = keymap_over()
		helpers.assert_eq(option.last_word.before_sending({ cmd = true, alt = true }), false)
		for _, world in ipairs({ shown, trigger, option }) do helpers.assert_eq(world.asked, {}) end
	end)

	helpers.it("leaves a text the user asked to leave alone", function()
		local Quiet = require("hotstrings.engine.matcher.quiet_typing")
		Quiet.install(function() return "★" end)
		Quiet.toggle()
		local world = keymap_over()
		local answers = { world.last_word.after_character(" ", 1, {}), world.last_word.before_sending({ cmd = true }) }
		Quiet.toggle()
		helpers.assert_eq(answers, { false, false })
		helpers.assert_eq(world.asked, {})
		helpers.assert_eq(world.last_word.before_sending({ cmd = true }), true, "and the correction is back")
	end)

	helpers.it("lets the key go when there is nothing to correct", function()
		local world = keymap_over()
		world.correction = nil
		helpers.assert_eq(world.last_word.after_character(" ", 1, {}), false)
		helpers.assert_eq(world.typed, {})
	end)
end)
