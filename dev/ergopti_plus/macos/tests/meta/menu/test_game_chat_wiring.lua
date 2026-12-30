--- tests/meta/menu/test_game_chat_wiring.lua

--- ==============================================================================
--- MODULE: Game Chat Mode Wiring (macOS)
--- DESCRIPTION:
--- The boot and the keymap taps reach game chat mode only through code a live
--- Hammerspoon runs (init.lua, the expander's taps), which no unit test loads:
--- these source checks pin the order that makes game mode real. The keymap tap
--- asks game chat mode before the emulation, the one-shot Shift, the AI keys and
--- the hotstrings, the key-up tap lets a release follow its press, the emulation
--- treats game mode as a pause for its modifier edges, the boot hands the listed
--- games to the Karabiner generator, and the layout menu gives the shared rows
--- their chat port.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A module's source, required to exist.
local function source(module_name)
	local text = helpers.read_module_source(module_name)
	helpers.assert_true(type(text) == "string" and text ~= "", module_name .. " must be readable")
	return text
end

--- The position of a plain needle, required to exist.
local function at(text, needle, from)
	local index = text:find(needle, from or 1, true)
	helpers.assert_true(index ~= nil, "missing: " .. needle)
	return index
end

helpers.describe("game chat mode wiring (macOS)", function()
	helpers.it("the keymap tap asks game mode before anything types (game-chat-tap-order)", function()
		local text = source("hotstrings.engine.expander.init")
		local raw = at(text, "local function onKeyDownRaw(")
		local gate = at(text, "GameChatMode.key_down(e, keyCode)", raw)
		local pass = at(text, "if game_mode == GameChat.GAME then return false end", gate)
		helpers.assert_true(pass < at(text, "LayoutEmulation.key_down(e, keyCode)", raw), "before the emulation")
		helpers.assert_true(pass < at(text, "_one_shot_shift.key_down(e, keyCode)", raw), "before the one-shot Shift")
		helpers.assert_true(pass < at(text, "LLMBridge.handle_llm_keys(keyCode, flags, false)", raw), "before the AI keys")
		helpers.assert_true(gate > at(text, "ControlSentinels.claim_key(keyCode, true", raw),
			"after the Karabiner sentinels, which no application may receive")
		local up = at(text, "loopback_keyup_tap = EventTapGate.new(")
		helpers.assert_true(at(text, "pcall(GameChatMode.key_up, e, keycode)", up) < at(text, "pcall(LayoutEmulation.key_up, e, keycode)", up),
			"a release follows its press before the emulation releases")
		at(text, "or not GameChatMode.ergopti_on()")
		helpers.assert_true(at(text, "GameChatMode.init(") < at(text, "GameChatMode.start()"), "init, then start")
	end)

	helpers.it("the boot hands the listed games to Karabiner (game-chat-karabiner-source)", function()
		local text = source("init")
		local emulation = at(text, "keymap.start_layout_emulation()")
		local games = at(text, 'karabiner.set_game_apps_source(require("hotstrings.engine.expander.game_chat_mode").listed_games)')
		helpers.assert_true(emulation < games, "the source is registered once game chat mode is started")
	end)

	helpers.it("game chat mode follows the driver's pause (game-chat-pause-hook)", function()
		local text = source("menu.ui.init")
		local hook = at(text, "set_on_pause_change, function(is_paused)")
		at(text, 'require("hotstrings.engine.expander.game_chat_mode").set_paused, is_paused == true', hook)
	end)

	helpers.it("the layout menu gives the shared rows their chat port (game-chat-menu-port)", function()
		local text = source("layouts.ui.menu.keyboard_layout")
		local rows = at(text, "EmulationRows.game_keys_rows({")
		at(text, "chat = {", rows)
		at(text, "edit = edit_chat_keys,", rows)
		at(text, "platform_reason.game_chat_no_qwerty_layout", rows)
		at(text, "choose_app = function(choice) games_changed(", rows)
	end)
end)
