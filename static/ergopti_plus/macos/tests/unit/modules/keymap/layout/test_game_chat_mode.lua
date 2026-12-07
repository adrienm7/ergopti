--- tests/unit/modules/keymap/layout/test_game_chat_mode.lua

--- ==============================================================================
--- MODULE: Game Chat Mode (macOS)
--- DESCRIPTION:
--- Drives hotstrings/engine/expander/game_chat_mode.lua through fake ports: the application
--- in front, the input sources, the badge and the key events. In a listed game
--- a QWERTY source is selected and every key is game mode until the chat key;
--- chat mode gives the user's source back and shows the badge; Enter and Escape
--- close the chat, a focus change and the resync chord give game mode back.
--- ==============================================================================

local helpers = require("tests.helpers")

local GameChat = require("layouts.engine.emulation.game_chat")

-- macOS key codes of the keys the tests press (kVK_ANSI_*).
local KEY = { W = 13, T = 17, RETURN = 36, ESCAPE = 53, GRAVE = 50 }
local CODE_OF = { [13] = "KeyW", [17] = "KeyT", [36] = "Enter", [53] = "Escape", [50] = "Backquote" }
local KEYCODE_OF = { Backquote = 50 }

--- A fresh module and its fake ports.
--- @param opts table { config, front, current, enabled = { ids, names } }
--- @return table mode The module.
--- @return table fake The ports' record.
local function fixture(opts)
	package.loaded["hotstrings.engine.expander.game_chat_mode"] = nil
	local Mode = require("hotstrings.engine.expander.game_chat_mode")
	local fake = {
		config = opts.config, front = opts.front, current = opts.current, selected = {}, badge = {},
		enabled = opts.enabled or { ids = { "com.apple.keylayout.French", "com.apple.keylayout.ABC" },
			names = { "French", "ABC" } },
	}
	Mode.init({
		read_config = function() return fake.config end,
		default_for = require("menu.engine.manifest_reader").default_for,
		watch_front = function(on_front) fake.on_front = on_front return { stop = function() end } end,
		frontmost_app = function() return fake.front end,
		code_of = function(_, key_code) return CODE_OF[key_code] end,
		keycode_of = function(code) return KEYCODE_OF[code] end,
		right_option = function(e) return e.right_option == true end,
		current_source = function() return fake.current end,
		enabled_sources = function() return fake.enabled end,
		select_source = function(name, id)
			fake.selected[#fake.selected + 1] = id
			fake.current = id
			return true
		end,
		show_indicator = function(text) fake.badge[#fake.badge + 1] = "show " .. text end,
		hide_indicator = function() fake.badge[#fake.badge + 1] = "hide" end,
		t = function(key) return key end,
	})
	Mode.start()
	return Mode, fake
end

--- A key event: its flags and right Option.
local function event(flags, right_option)
	return { getFlags = function() return flags or {} end, right_option = right_option }
end

local GAME_CONFIG = { layout = { game_keys_apps = { ["com.mojang.minecraft"] = "physical" },
	game_chat_keys = { ["com.mojang.minecraft"] = { "KeyT" } } } }

helpers.describe("game chat mode (macOS)", function()
	helpers.it("leaves an unlisted application alone (game-chat-mode-none)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = "com.apple.TextEdit",
			current = "com.apple.keylayout.French" })
		local consumed, mode = Mode.key_down(event(), KEY.W)
		helpers.assert_eq(consumed, false)
		helpers.assert_eq(mode, GameChat.NONE)
		helpers.assert_eq(#fake.selected, 0, "no source switch outside a game")
		helpers.assert_eq(Mode.ergopti_on(), true)
		Mode._reset_for_test()
	end)

	helpers.it("types QWERTY in a game until its chat key, Ergopti in the chat (game-chat-mode-cycle)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = "com.mojang.minecraft",
			current = "com.apple.keylayout.French" })
		helpers.assert_eq(Mode.state(), GameChat.GAME)
		helpers.assert_eq(Mode.ergopti_on(), false)
		helpers.assert_eq(fake.selected[1], "com.apple.keylayout.ABC", "game mode selects the QWERTY source")
		helpers.assert_eq(select(2, Mode.key_down(event(), KEY.W)), GameChat.GAME)
		helpers.assert_eq(Mode.key_up(event(), KEY.W), GameChat.GAME)
		-- Enter is no chat key of this game: it stays game mode.
		helpers.assert_eq(select(3, Mode.key_down(event(), KEY.RETURN)), false)
		Mode.key_up(event(), KEY.RETURN)
		local _, mode, changed = Mode.key_down(event(), KEY.T)
		helpers.assert_eq(mode, GameChat.GAME, "the chat key reaches the game as QWERTY")
		helpers.assert_eq(changed, true)
		helpers.assert_eq(Mode.state(), GameChat.CHAT)
		helpers.assert_eq(fake.selected[2], "com.apple.keylayout.French", "chat mode gives the user's source back")
		helpers.assert_eq(fake.badge[1], "show menu.layout.game_chat_indicator")
		helpers.assert_eq(Mode.key_up(event(), KEY.T), GameChat.GAME, "its release follows its press")
		helpers.assert_eq(select(2, Mode.key_down(event(), KEY.W)), GameChat.CHAT)
		Mode.key_up(event(), KEY.W)
		local _, sent_mode, sent = Mode.key_down(event(), KEY.RETURN)
		helpers.assert_eq(sent_mode, GameChat.CHAT, "Enter is typed by Ergopti, then sends")
		helpers.assert_eq(sent, true)
		helpers.assert_eq(Mode.state(), GameChat.GAME)
		helpers.assert_eq(fake.selected[3], "com.apple.keylayout.ABC")
		helpers.assert_eq(fake.badge[2], "hide")
		Mode._reset_for_test()
	end)

	helpers.it("gives game mode back on Escape, a focus change and the resync chord (game-chat-mode-back)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = "com.mojang.minecraft",
			current = "com.apple.keylayout.French" })
		Mode.key_down(event(), KEY.T)
		Mode.key_up(event(), KEY.T)
		Mode.key_down(event(), KEY.ESCAPE)
		helpers.assert_eq(Mode.state(), GameChat.GAME, "Escape cancels the chat")
		Mode.key_up(event(), KEY.ESCAPE)
		Mode.key_down(event(), KEY.T)
		Mode.key_up(event(), KEY.T)
		-- The resync chord: deleted, game mode back; Backquote alone is a game key.
		helpers.assert_eq((Mode.key_down(event({ alt = true }, false), KEY.GRAVE)), false)
		Mode.key_up(event(), KEY.GRAVE)
		local consumed, _, changed = Mode.key_down(event({ alt = true }, true), KEY.GRAVE)
		helpers.assert_eq(consumed, true, "right Option + ` is deleted")
		helpers.assert_eq(changed, true)
		helpers.assert_eq(Mode.state(), GameChat.GAME)
		Mode.key_up(event(), KEY.GRAVE)
		Mode.key_down(event(), KEY.T)
		Mode.key_up(event(), KEY.T)
		fake.front = "com.apple.Safari"
		fake.on_front("com.apple.Safari")
		helpers.assert_eq(Mode.state(), GameChat.NONE)
		helpers.assert_eq(fake.current, "com.apple.keylayout.French", "the user's source is back outside the game")
		fake.on_front("com.mojang.minecraft")
		helpers.assert_eq(Mode.state(), GameChat.GAME, "back in the game: game mode")
		fake.on_front("com.apple.Safari")
		helpers.assert_eq((Mode.key_down(event({}, true), KEY.GRAVE)), false, "no resync chord outside a game")
		Mode._reset_for_test()
	end)

	helpers.it("keeps the source without an enabled QWERTY one and says so (game-chat-mode-no-qwerty)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = "com.mojang.minecraft",
			current = "com.apple.keylayout.French",
			enabled = { ids = { "com.apple.keylayout.French" }, names = { "French" } } })
		helpers.assert_eq(Mode.state(), GameChat.GAME)
		helpers.assert_eq(#fake.selected, 0)
		helpers.assert_eq(Mode.qwerty_missing(), true)
		Mode._reset_for_test()
	end)

	helpers.it("gives the source back while the driver is paused (game-chat-mode-pause)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = "com.mojang.minecraft",
			current = "com.apple.keylayout.French" })
		Mode.key_down(event(), KEY.T)
		Mode.key_up(event(), KEY.T)
		helpers.assert_eq(fake.badge[#fake.badge], "show menu.layout.game_chat_indicator")
		Mode.set_paused(true)
		helpers.assert_eq(fake.current, "com.apple.keylayout.French", "a paused driver switches no source")
		helpers.assert_eq(fake.badge[#fake.badge], "hide", "nor shows the badge")
		Mode.set_paused(false)
		helpers.assert_eq(Mode.state(), GameChat.GAME, "resumed in the game: game mode")
		helpers.assert_eq(fake.current, "com.apple.keylayout.ABC")
		helpers.assert_eq(pcall(Mode.set_paused, "yes"), false)
		Mode._reset_for_test()
	end)

	helpers.it("lists the games from config.toml for Karabiner and refuses a second init (game-chat-mode-owner)", function()
		local Mode, fake = fixture({ config = GAME_CONFIG, front = nil, current = "com.apple.keylayout.ABC" })
		fake.config = { layout = { game_keys_apps = { ["com.b.game"] = "letters", ["com.a.game"] = "physical" } } }
		local listed = Mode.listed_games()
		helpers.assert_eq(table.concat(listed, " "), "com.a.game com.b.game")
		helpers.assert_eq(pcall(Mode.init, {}), false)
		Mode._reset_for_test()
	end)
end)
