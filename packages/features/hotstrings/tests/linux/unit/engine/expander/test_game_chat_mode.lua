--- tests/unit/hotstrings/engine/expander/test_game_chat_mode.lua

--- ==============================================================================
--- MODULE: Game Mode and Chat Mode (Linux)
--- DESCRIPTION:
--- Game mode and chat mode in a listed game (maintainer decision of
--- 2026-12-07), driven through layouts/engine/game_keys_focus.lua with a
--- recorded switcher: game mode gives the session a QWERTY layout of the user's
--- list and keeps Ergopti off, the game's chat key opens chat mode (the key
--- itself still reaches the game), Enter, Escape, a focus change and the resync
--- chord give game mode back; the hotstrings follow game mode and
--- hotstrings.disabled_apps; the menu's chat-key prompt writes the game's keys.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.game_keys_focus_fixture")
local KEY = Fixture.KEY

local AZERTY_WITH_US = {
	{ id = "fr", label = "French", active = true },
	{ id = "us(intl)", label = "English (intl)", active = false },
	{ id = "us", label = "English (US)", active = false },
}

local function copy(choices)
	local list = {}
	for index, choice in ipairs(choices) do list[index] = { id = choice.id, label = choice.label, active = choice.active } end
	return list
end

helpers.describe("game mode and chat mode (Linux)", function()
	helpers.it("gives a game QWERTY in game mode and the user's layout back in chat mode (game-chat-qwerty)", function()
		local M, record = Fixture.build({ unciv = "letters" }, { choices = copy(AZERTY_WITH_US) })
		M.on_focus("unciv")
		helpers.assert_eq(M.chat_state(), "game")
		helpers.assert_true(M.gaming(), "Ergopti is off in game mode")
		helpers.assert_eq(record.selected, { "us" }, "plain US first among the QWERTY layouts")
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_eq(M.chat_state(), "chat")
		helpers.assert_true(not M.gaming(), "Ergopti types in the chat")
		helpers.assert_eq(record.selected, { "us", "fr" }, "the user's layout types the chat")
		helpers.assert_eq(record.shown, 1, "the chat indicator shows")
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_eq(M.chat_state(), "game", "Enter sends and gives game mode back")
		helpers.assert_eq(record.selected, { "us", "fr", "us" })
		M.on_focus("firefox")
		helpers.assert_eq(M.chat_state(), "none")
		helpers.assert_eq(record.selected, { "us", "fr", "us", "fr" }, "leaving the game gives the layout back")
		helpers.assert_true(record.hidden >= 2, "the indicator hides out of chat mode")
	end)

	helpers.it("lets the chat key itself reach the game as QWERTY (game-chat-transition-key)", function()
		local M = Fixture.build({ minecraft = "physical" }, { chat_keys = { minecraft = { "KeyT" } } })
		M.on_focus("minecraft")
		M.on_physical(KEY.ENTER, 1)
		helpers.assert_eq(M.chat_state(), "game", "Enter is not this game's chat key")
		M.on_physical(KEY.ENTER, 0)
		M.on_physical(KEY.T, 1)
		helpers.assert_eq(M.chat_state(), "chat", "T opens the chat")
		helpers.assert_true(M.gaming(KEY.T), "the T press that opened it stays the game's, unremapped")
		helpers.assert_true(not M.gaming(KEY.W), "the next key types Ergopti")
		M.on_physical(KEY.T, 0)
		helpers.assert_true(not M.gaming(KEY.T), "a later T is typed by Ergopti")
		M.on_physical(KEY.ESCAPE, 1)
		helpers.assert_eq(M.chat_state(), "game", "Escape cancels")
		helpers.assert_true(not M.gaming(KEY.ESCAPE), "the Escape press belongs to the chat")
		M.on_physical(KEY.ESCAPE, 0)
		helpers.assert_true(M.gaming(KEY.W), "WASD is the game's again")
	end)

	helpers.it("ignores a chat key held with Ctrl (game-chat-chord)", function()
		local M, record = Fixture.build({ game = "physical" })
		M.on_focus("game")
		record.held.ctrl = true
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_eq(M.chat_state(), "game", "Ctrl+Enter is a game binding")
		record.held.ctrl = nil
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_eq(M.chat_state(), "chat")
	end)

	helpers.it("gives game mode back on AltGr and the resync key, in a game only (game-chat-resync)", function()
		local M = Fixture.build({ game = "physical" })
		M.on_focus("game")
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_eq(M.chat_state(), "chat")
		helpers.assert_true(not M.consume_resync({ code = KEY.BACKQUOTE }), "no AltGr held: the key types")
		M.on_physical(KEY.RIGHT_ALT, 1)
		helpers.assert_true(M.consume_resync({ code = KEY.BACKQUOTE }), "the chord is consumed")
		helpers.assert_eq(M.chat_state(), "game")
		helpers.assert_true(not M.consume_resync({ code = KEY.T }), "another key is no resync")
		M.on_physical(KEY.RIGHT_ALT, 0)
		helpers.assert_eq(M.resync_label(), "AltGr+`")
		M.on_focus("editor")
		M.on_physical(KEY.RIGHT_ALT, 1)
		helpers.assert_true(not M.consume_resync({ code = KEY.BACKQUOTE }), "outside a game the chord types")
	end)

	helpers.it("gates the hotstrings on game mode and hotstrings.disabled_apps (game-chat-hotstrings)", function()
		local M = Fixture.build({ game = "physical" })
		M.on_focus("Editor")
		helpers.assert_true(M.hotstrings_on(KEY.T, {}, "Editor"))
		helpers.assert_true(not M.hotstrings_on(KEY.T, { "editor" }, "Editor"), "a listed application, any case")
		M.on_focus("game")
		helpers.assert_true(not M.hotstrings_on(KEY.T, {}, "game"), "game mode")
		Fixture.tap(M, KEY.ENTER)
		helpers.assert_true(M.hotstrings_on(KEY.T, {}, "game"), "chat mode expands")
		M.on_physical(KEY.ENTER, 1)
		helpers.assert_true(M.hotstrings_on(KEY.ENTER, {}, "game"), "the Enter that sends still ends a hotstring")
	end)

	helpers.it("names the missing QWERTY layout and switches nothing it cannot give back (game-chat-no-qwerty)", function()
		local M, record = Fixture.build({ game = "letters" }, { choices = { { id = "fr", label = "French", active = true } } })
		M.on_focus("game")
		helpers.assert_eq(#record.selected, 0)
		helpers.assert_eq(M.no_qwerty_reason(), "platform_reason.game_chat_no_qwerty_layout")
		local unknown, unknown_record = Fixture.build({ game = "letters" },
			{ choices = { { id = "fr", label = "French", active = false }, { id = "us", label = "US", active = false } } })
		unknown.on_focus("game")
		helpers.assert_eq(#unknown_record.selected, 0, "no active layout known (X11): nothing to give back, no switch")
		helpers.assert_eq(unknown.no_qwerty_reason(), nil)
	end)

	helpers.it("tells QWERTY session layouts apart (game-chat-qwerty-ids)", function()
		local M = Fixture.build({})
		for _, id in ipairs({ "us", "xkb:us", "us(intl)", "xkb:us+altgr-intl", "gb", "es", "it(us)" }) do
			helpers.assert_true(M.is_qwerty(id), id)
		end
		for _, id in ipairs({ "fr", "xkb:fr+ergopti", "de", "us(dvorak)", "xkb:us+colemak", "fr(bepo)", "ch(fr)", "be" }) do
			helpers.assert_true(not M.is_qwerty(id), id)
		end
	end)

	helpers.it("writes a game's chat keys from the menu prompt (game-chat-menu-prompt)", function()
		local Menu = require("layouts.ui.menu.layouts")
		-- The tray root defines the caption lookup the menu parts share.
		local original_i18n_safe = rawget(_G, "i18n_safe")
		rawset(_G, "i18n_safe", function(key) return key end)
		local settings = { default_keys = { "Enter" }, apps = {}, resync_key = "Backquote" }
		local written, errors, committed = {}, {}, {}
		local ports = {
			write = function(app, codes) written[#written + 1] = { app = app, codes = codes }; return true end,
			show_error = function(message) errors[#errors + 1] = message end,
		}
		local function changed(value) committed[#committed + 1] = value end
		-- The prompt is asynchronous (own-fields-async-prompts): the edit only
		-- opens it, and the answer's continuation writes and reports.
		local outcome
		local function answer(text)
			return function(_, _, _, on_answer)
				outcome = on_answer(text)
				return true
			end
		end
		ports.ask = answer("t, /")
		helpers.assert_eq(Menu.edit_chat_keys("minecraft", settings, changed, ports), true, "the dialog opened")
		helpers.assert_eq(outcome, true)
		helpers.assert_eq(written[1], { app = "minecraft", codes = { "KeyT", "Slash" } })
		ports.ask = answer("  ")
		Menu.edit_chat_keys("minecraft", settings, changed, ports)
		helpers.assert_eq(written[2], { app = "minecraft" }, "empty: the default keys again")
		ports.ask = answer("T, Ctrl")
		Menu.edit_chat_keys("minecraft", settings, changed, ports)
		helpers.assert_eq(outcome, false)
		helpers.assert_eq(#written, 2, "a key Ergopti cannot watch writes nothing")
		helpers.assert_eq(#errors, 1, "and says why")
		ports.ask = answer(nil)
		Menu.edit_chat_keys("minecraft", settings, changed, ports)
		helpers.assert_eq(outcome, nil, "cancelled")
		rawset(_G, "i18n_safe", original_i18n_safe)
		helpers.assert_eq(committed, { true, true })
	end)
end)
