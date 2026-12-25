--- _shared/tests/lua/platform/keycodes_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: macOS Keycode Registry Behaviour
--- DESCRIPTION:
--- Checks the shared macOS keycodes against their independent owners: the
--- physical-key registry, the HID usage table and the script chord slots. A
--- constant moved to another key would make a sentinel answer the wrong key.
--- ==============================================================================

return function(helpers)
	local Core = require("platform.input.keycodes.core")
	local Json = require("core.text.engine.json")
	local Paths = require("core.fs.engine.paths")

	--- Decodes one shared JSON file.
	--- @param path string Path under the shared root.
	--- @return table
	local function shared(path)
		local handle = assert(io.open(Paths.shared(path), "r"))
		local raw = handle:read("*a")
		handle:close()
		return Json.decode(raw)
	end

	local KEYS = shared("layouts/data/keycodes/physical_keys.json").keys
	local UNREGISTERED = shared("layouts/data/keycodes/hid_usages.json").unregistered

	helpers.describe("macOS keycode registry", function()
		helpers.it("each physical constant is the registry's keycode of that key", function()
			for name, code in pairs({ BACKSPACE = "Backspace", FORWARD_DELETE = "Delete", RETURN = "Enter",
				ESCAPE = "Escape", TAB = "Tab", ENTER = "NumpadEnter", LEFT_ARROW = "ArrowLeft",
				RIGHT_ARROW = "ArrowRight", DOWN_ARROW = "ArrowDown", UP_ARROW = "ArrowUp",
				CONTEXT_MENU_TAP_HOLD_MODIFIER = "ContextMenu" }) do
				helpers.assert_eq(Core[name], KEYS[code].hs, name)
			end
		end)

		helpers.it("each sentinel is the keycode macOS reports for its function key", function()
			for name, code in pairs({ F13_KARABINER_RETURN = "F13", F14_KARABINER_BACKSPACE = "F14",
				F15_KARABINER_ESCAPE = "F15", F16_LLM_CHAIN_SIGNAL = "F16", F17_CYCLE_WINDOWS = "F17",
				F18_WAKE_OS = "F18", F18_KARABINER_DELETE = "F18", F19_LAYER_NAV_EXITED = "F19",
				F20_LAYER_NAV_ENTERED = "F20", KEYPAD_EQUAL_CAPS_LOCK_LEVEL = "NumpadEqual" }) do
				helpers.assert_eq(Core[name], UNREGISTERED[code].hs, name)
			end
		end)

		helpers.it("fn and the layer keys keep the codes macOS gives them", function()
			-- kVK_Function, and the codes the layer rules emit; no shared table owns them.
			helpers.assert_eq({ Core.FUNCTION, Core.LAYER_SYN_1, Core.LAYER_SYN_2, Core.LAYER_SYN_3 },
				{ 63, 131, 134, 135 })
		end)

		helpers.it("the Karabiner names name the same keys", function()
			helpers.assert_eq(Core.CONTEXT_MENU_KARABINER_NAME, KEYS.ContextMenu.karabiner.key_code)
			-- Karabiner-Elements' own name of HID keypad usage 0x67.
			helpers.assert_eq(Core.KEYPAD_EQUAL_KARABINER_NAME, "keypad_equal_sign")
		end)

		helpers.it("each script chord slot has the sentinel of its own key", function()
			local expected = { [36] = "F13", [51] = "F14", [117] = "F18", [53] = "F15" }
			local count = 0
			for _, slot in ipairs(shared("shortcuts/data/actions/script_chords.json").slots) do
				local constant = Core.SCRIPT_CHORD_SENTINELS[slot.id]
				helpers.assert_eq(Core[constant], UNREGISTERED[expected[slot.hs]].hs, slot.id)
				helpers.assert_true(constant:find("_KARABINER_", 1, true) ~= nil, slot.id .. " names a Karabiner sentinel")
				count = count + 1
			end
			helpers.assert_eq(count, 4)
			for _ in pairs(Core.SCRIPT_CHORD_SENTINELS) do count = count - 1 end
			helpers.assert_eq(count, 0, "no sentinel without a slot")
		end)
	end)
end
