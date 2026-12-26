--- tests/unit/hotstrings/engine/expander/game_mode/test_game_mode_transitions.lua

--- ==============================================================================
--- MODULE: Game Mode Transitions
--- DESCRIPTION:
--- What a change of settings, of game, of source or of pause leaves behind: the
--- looks restarted or canceled, the source remembered, the log lines a person
--- reads and the keys that change nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.game_mode_fixture")

local GameChat = require("layouts.engine.emulation.game_chat")

local OTHER = "com.example.other"
local GERMAN = "com.apple.keylayout.German"
local HIT = { { x = 0, y = 0, width = 2, height = 2 } }

--- Whether one of the lines of a level holds `text`.
local function said(world, level, text)
	for _, line in ipairs(Fixture.logged(world, level)) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

local function watching(body)
	Fixture.with({ config = Fixture.config(Fixture.REF) }, body)
end

--- One complete look answering `hits`.
local function look(world, hits)
	Fixture.tick(world)
	world.on_capture({})
	world.on_match(hits)
end

--- Two listed games, each with its own reference.
local function two_games()
	local config = Fixture.config(Fixture.REF)
	local second = {}
	for key, value in pairs(Fixture.REF) do second[key] = value end
	second.image = OTHER .. ".png"
	config.layout.game_keys_apps[OTHER] = "physical"
	config.layout.game_chat_keys[OTHER] = { "KeyT" }
	config.layout.game_chat_vision[OTHER] = second
	return config
end

helpers.describe("game mode: new settings and another game", function()
	helpers.it("looks for the new reference after a menu change", function()
		watching(function(Mode, world)
			local armed = Fixture.pending(world)
			local changed = two_games().layout.game_chat_vision[OTHER]
			world.config = Fixture.config(changed)
			Mode.reload()
			helpers.assert_eq(armed.cancelled, true)
			look(world, {})
			helpers.assert_eq(world.matches[1].templates[1].path, "refs/" .. changed.image)
		end)
	end)

	helpers.it("drops the first game's looks when another game comes to the front", function()
		Fixture.with({ config = two_games() }, function(Mode, world)
			local armed = Fixture.pending(world)
			Mode.on_front(OTHER)
			helpers.assert_eq(armed.cancelled, true)
			look(world, {})
			helpers.assert_eq(world.matches[1].templates[1].path, "refs/" .. OTHER .. ".png")
		end)
	end)

	helpers.it("asks for no match when the capture answers after the game left", function()
		watching(function(Mode, world)
			Fixture.tick(world)
			Mode.on_front("com.apple.Safari")
			world.on_capture({})
			helpers.assert_eq(world.matches, {})
		end)
	end)

	helpers.it("ends the looks when the focus leaves while the chat badge is drawn", function()
		watching(function(Mode, world)
			world.ports.show_indicator = function() Mode.on_front("com.apple.Safari") end
			look(world, HIT)
			look(world, HIT)
			helpers.assert_eq(Mode.state(), GameChat.NONE)
			helpers.assert_nil(Fixture.pending(world))
		end)
	end)

	helpers.it("forgets refusals and running looks when torn down", function()
		watching(function(Mode, world)
			Fixture.tick(world)
			world.on_capture(nil, "capture_window_gone")
			Mode._reset_for_test()
			helpers.assert_nil(Mode.vision_refusal(Fixture.GAME))
		end)
		watching(function(Mode, world)
			Mode._reset_for_test()
			world.logs = {}
			Mode.init(world.ports)
			Mode.start()
			helpers.assert_eq(said(world, "debug", "Chat detection stopped"), false)
		end)
	end)
end)

helpers.describe("game mode: keys that change nothing", function()
	helpers.it("keeps trusting the screen after a game key or a needless resync", function()
		for _, act in ipairs({ function(Mode) Mode.key_down(Fixture.event(), Fixture.KEY.W) end,
			function(Mode) Mode.resync() end }) do
			watching(function(Mode, world)
				act(Mode)
				look(world, HIT)
				look(world, HIT)
				helpers.assert_eq(Mode.state(), GameChat.CHAT)
			end)
		end
	end)

	helpers.it("does not even decode a key typed outside a game", function()
		Fixture.with({ front = "com.apple.Safari" }, function(Mode, world)
			local decoded = 0
			world.ports.code_of = function()
				decoded = decoded + 1
				return "KeyW"
			end
			helpers.assert_eq({ Mode.key_down(Fixture.event(), Fixture.KEY.W) }, { false, GameChat.NONE, false })
			helpers.assert_eq(decoded, 0)
		end)
	end)

	helpers.it("keeps the chat open on Shift+Enter", function()
		Fixture.with({}, function(Mode)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.key_up(Fixture.event(), Fixture.KEY.T)
			Mode.key_down(Fixture.event({ shift = true }), Fixture.KEY.RETURN)
			helpers.assert_eq(Mode.state(), GameChat.CHAT)
		end)
	end)

	helpers.it("takes the badge and the user's source away when the resync chord closes a chat", function()
		Fixture.with({}, function(Mode, world)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.key_up(Fixture.event(), Fixture.KEY.T)
			Mode.key_down(Fixture.event({ alt = true }, true), Fixture.KEY.GRAVE)
			helpers.assert_eq(world.badge[#world.badge], "hide")
			helpers.assert_eq(world.current, Fixture.ABC)
			helpers.assert_true(said(world, "info", "Game mode forced back in " .. Fixture.GAME .. "."))
		end)
	end)
end)

helpers.describe("game mode: the source remembered", function()
	helpers.it("gives back the source selected before the game, not one picked during it", function()
		Fixture.with({}, function(Mode, world)
			world.current = GERMAN
			world.enabled = { ids = { Fixture.FRENCH, GERMAN, Fixture.ABC }, names = { "French", "German", "ABC" } }
			Mode.on_front(Fixture.GAME)
			Mode.on_front("com.apple.Safari")
			helpers.assert_eq(world.current, Fixture.FRENCH)
		end)
	end)

	helpers.it("warns at once, and stops saying QWERTY is missing once it is selected", function()
		Fixture.with({ enabled = { ids = { Fixture.FRENCH }, names = { "French" } } }, function(Mode, world)
			helpers.assert_eq(#Fixture.logged(world, "warn"), 1)
			world.current = Fixture.ABC
			Mode.on_front(Fixture.GAME)
			helpers.assert_eq(Mode.qwerty_missing(), false)
		end)
	end)
end)

helpers.describe("game mode: what the log says", function()
	helpers.it("names the games counted, the game in front and the source selected", function()
		Fixture.with({}, function(_, world)
			helpers.assert_true(said(world, "info", "Game chat mode started (1 listed game(s))."))
			helpers.assert_true(said(world, "info", "Game mode in " .. Fixture.GAME .. ": input source "
				.. Fixture.ABC .. "."))
			helpers.assert_true(said(world, "debug", "Game chat: " .. Fixture.GAME .. " in front, game."))
			helpers.assert_eq(said(world, "debug", "Chat detection stopped"), false, "no look ever ran")
		end)
	end)

	helpers.it("says whether each look saw the chat, and that a refusal ended them", function()
		watching(function(_, world)
			look(world, {})
			look(world, HIT)
			helpers.assert_true(said(world, "debug", "Chat look in " .. Fixture.GAME .. ": not seen in 0 ms."))
			helpers.assert_true(said(world, "debug", "Chat look in " .. Fixture.GAME .. ": seen in 0 ms."))
			Fixture.tick(world)
			world.on_capture(nil, "capture_window_gone")
			helpers.assert_true(said(world, "debug", "Chat detection stopped in " .. Fixture.GAME .. "."))
		end)
	end)

	helpers.it("traces a pause and a resume once each", function()
		Fixture.with({}, function(Mode, world)
			Mode.set_paused(false)
			helpers.assert_eq(said(world, "debug", "with the driver"), false, "it was not paused")
			Mode.set_paused(true)
			helpers.assert_true(said(world, "debug", "Game chat mode paused with the driver."))
			Mode.set_paused(false)
			helpers.assert_true(said(world, "debug", "Game chat mode resumed with the driver."))
		end)
	end)

	helpers.it("keeps on resume a chat opened by its key during the pause", function()
		Fixture.with({}, function(Mode, world)
			Mode.set_paused(true)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.set_paused(false)
			helpers.assert_eq(Mode.state(), GameChat.CHAT)
			helpers.assert_eq(world.badge, { "show menu.layout.game_chat_indicator" })
		end)
	end)
end)
