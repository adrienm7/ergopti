--- tests/unit/menu/ui/shortcuts/test_shortcut_text_any_key_name.lua

--- ==============================================================================
--- MODULE: Shortcut Text Key Names
--- DESCRIPTION:
--- The shortcut parser and formatter keep whatever key name they are given: no
--- word is reserved, alone or after its modifiers.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "shortcuts.ui.menu.utils" }

local function with_utils(body)
	helpers.with_stub_scope(OWNED, function()
		package.loaded["shortcuts.ui.menu.utils"] = nil
		body(require("shortcuts.ui.menu.utils"))
	end)
end

helpers.describe("shortcut text: any key name", function()
	helpers.it("parses a bare word as the key, with the default modifiers", function()
		with_utils(function(utils)
			helpers.assert_eq(utils.parse_shortcut_input("mutated", { "cmd" }),
				{ mods = { "cmd" }, key = "mutated" })
		end)
	end)

	helpers.it("parses a word after its modifier as the key", function()
		with_utils(function(utils)
			helpers.assert_eq(utils.parse_shortcut_input("cmd+mutated"),
				{ mods = { "cmd" }, key = "mutated" })
		end)
	end)

	helpers.it("writes a key without modifiers back as typed", function()
		with_utils(function(utils)
			helpers.assert_eq(utils.shortcut_to_config_string({ mods = {}, key = "mutated" }), "mutated")
		end)
	end)
end)
