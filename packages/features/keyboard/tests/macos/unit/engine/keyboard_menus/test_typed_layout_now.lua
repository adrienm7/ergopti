--- tests/unit/keyboard/engine/keyboard_menus/test_typed_layout_now.lua

--- ==============================================================================
--- MODULE: Typed Layout (macOS)
--- DESCRIPTION:
--- What the windows that draw a keyboard write on each key: the character of the
--- system's layout, replaced by the emulated one where the emulation types, and
--- nothing on a key that only has a name.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "keyboard.ui.typed_layout", "keyboard.adapters.system_layout", "layouts.engine.registry.emulation",
	"shortcuts.engine.keyboard_shortcuts" }

--- Reads the layout of a Mac whose keys type `characters` (keycode -> text).
--- @param levels table|nil What the emulation types; nil without one.
--- @return string name, table levels
local function now(characters, levels)
	return helpers.with_fresh_modules(OWNED, function()
		package.loaded["keyboard.adapters.system_layout"] = {
			name = function() return "French" end,
			key = function(keycode) return characters[keycode] end,
		}
		package.loaded["layouts.engine.registry.emulation"] = {
			status = function() return { id = "ergopti" } end,
			levels = function() return levels end,
		}
		package.loaded["shortcuts.engine.keyboard_shortcuts"] = {
			physical_code = function(keycode) return keycode ~= 10 and "Code" .. keycode or nil end,
		}
		return require("keyboard.ui.typed_layout").now()
	end)
end

helpers.describe("typed layout: what each key types now", function()
	helpers.it("every key of a Mac keyboard types its character", function()
		local name, levels = now({ [0] = "q", [1] = "é", [64] = "★", [126] = "x", [127] = "y", [128] = "z" })
		helpers.assert_eq(name, "French")
		helpers.assert_eq(levels, { base = { Code0 = "q", Code1 = "é", Code64 = "★", Code126 = "x", Code127 = "y" } },
			"keycode 128 is no key of a keyboard")
	end)

	helpers.it("a key with a name, no character or no place is left blank", function()
		local _, levels = now({ [0] = "q", [1] = "", [2] = 5, [3] = "\255", [10] = "@", [36] = "return" })
		helpers.assert_eq(levels, { base = { Code0 = "q" } })
	end)

	helpers.it("the emulation names the layout and covers only the keys it types", function()
		local name, levels = now({ [0] = "q", [1] = "s" }, { base = { Code0 = "b" }, shift = { Code0 = "B" } })
		helpers.assert_eq(name, "ergopti")
		helpers.assert_eq(levels, { base = { Code0 = "b", Code1 = "s" }, shift = { Code0 = "B" } })
	end)
end)
