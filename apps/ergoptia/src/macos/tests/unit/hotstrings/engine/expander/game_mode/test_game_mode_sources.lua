--- tests/unit/hotstrings/engine/expander/game_mode/test_game_mode_sources.lua

--- ==============================================================================
--- MODULE: Game Mode, Its Owner and Input Sources
--- DESCRIPTION:
--- What game mode refuses to start without, which input source it selects and
--- gives back, what it logs when macOS refuses, and what it answers outside a
--- game.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.game_mode_fixture")

local GameChat = require("layouts.engine.emulation.game_chat")

helpers.describe("game mode: its owner", function()
	helpers.it("refuses to start without any collaborator, and only once", function()
		Fixture.with({ manual = true }, function(Mode, world)
			helpers.assert_throws(function() Mode.init(nil) end)
			for name in pairs(world.ports) do
				local partial = {}
				for key, value in pairs(world.ports) do if key ~= name then partial[key] = value end end
				local ok, message = pcall(Mode.init, partial)
				helpers.assert_eq(ok, name == "report_outdated", name)
				if not ok then helpers.assert_contains(message, name) end
			end
			for name in pairs(world.ports.vision) do
				local partial, vision = {}, {}
				for key, value in pairs(world.ports) do partial[key] = value end
				for key, value in pairs(world.ports.vision) do if key ~= name then vision[key] = value end end
				partial.vision = vision
				local ok, message = pcall(Mode.init, partial)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(message, "vision." .. name)
			end
			helpers.assert_eq(Mode.state(), GameChat.NONE)
			helpers.assert_eq(Mode.resync(), false)
			helpers.assert_eq(Mode.game_count(), 0)
			helpers.assert_nil(Mode.reload_if_started())
			helpers.assert_throws(function() Mode.start() end)
			helpers.assert_throws(function() Mode.reload() end)
			helpers.assert_throws(function() Mode.listed_games() end)
			helpers.assert_eq({ Mode.key_down(Fixture.event(), Fixture.KEY.W) }, { false, GameChat.NONE, false })
			helpers.assert_eq(Mode.key_up(Fixture.event(), Fixture.KEY.W), GameChat.NONE)
			Mode.on_front(Fixture.GAME)
			Mode.set_paused(true)
			Mode.set_paused(false)
			Mode.init(world.ports)
			helpers.assert_throws(function() Mode.init(world.ports) end)
			Mode.on_front(Fixture.GAME)
			helpers.assert_eq(Mode.state(), GameChat.NONE, "no settings are read before the start")
			helpers.assert_eq(Mode.start(), true)
			helpers.assert_eq(Mode.state(), GameChat.GAME)
			helpers.assert_throws(function() Mode.start() end)
			helpers.assert_eq(Mode.game_count(), 1)
		end)
	end)

	helpers.it("reads the settings again on a menu change once started", function()
		Fixture.with({}, function(Mode, world)
			helpers.assert_eq(Mode.listed_games(), { Fixture.GAME })
			world.config = { layout = {} }
			helpers.assert_eq(Mode.reload_if_started(), true)
			helpers.assert_eq(Mode.state(), GameChat.NONE)
			helpers.assert_eq(Mode.game_count(), 0)
			helpers.assert_eq(world.current, Fixture.FRENCH)
		end)
	end)

	helpers.it("works without the resync key when macOS has no code for it", function()
		Fixture.with({ resync_keycode = false }, function(Mode, world)
			world.resync_keycode = nil
			Mode.reload()
			local errors = Fixture.logged(world, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "has no macOS key code")
			helpers.assert_eq((Mode.key_down(Fixture.event({ alt = true }, true), Fixture.KEY.GRAVE)), false)
		end)
	end)
end)

helpers.describe("game mode: the input source", function()
	helpers.it("selects the preferred enabled QWERTY source by its name, and gives the former one back", function()
		local enabled = { ids = { "com.apple.keylayout.British", "com.apple.keylayout.US", Fixture.FRENCH },
			names = { "British", "U.S.", "French" } }
		Fixture.with({ enabled = enabled }, function(Mode, world)
			helpers.assert_eq(world.selected, { { name = "U.S.", id = "com.apple.keylayout.US" } })
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			helpers.assert_eq(world.selected[2], { name = "French", id = Fixture.FRENCH })
			helpers.assert_eq(Mode.qwerty_missing(), false)
		end)
	end)

	helpers.it("keeps a QWERTY source already selected", function()
		for _, id in ipairs({ "com.apple.keylayout.Canadian", Fixture.ABC }) do
			Fixture.with({ current = id }, function(Mode, world)
				helpers.assert_eq(world.selected, {}, id)
				helpers.assert_eq(Mode.qwerty_missing(), false)
			end)
		end
	end)

	helpers.it("warns once when no QWERTY source can be found", function()
		for _, enabled in ipairs({ false, {}, { ids = { Fixture.FRENCH } } }) do
			Fixture.with({ enabled = enabled }, function(Mode, world)
				Mode.reload()
				helpers.assert_eq(Mode.qwerty_missing(), true)
				helpers.assert_eq(world.selected, {})
				local warnings = Fixture.logged(world, "warn")
				helpers.assert_eq(#warnings, 1)
				helpers.assert_contains(warnings[1], Fixture.GAME .. " keeps " .. Fixture.FRENCH)
				world.enabled = { ids = { Fixture.ABC }, names = { "ABC" } }
				Mode.reload()
				helpers.assert_eq(Mode.qwerty_missing(), false)
			end)
		end
	end)

	helpers.it("says when macOS refuses to select or give back a source", function()
		Fixture.with({ refuse_select = true }, function(Mode, world)
			local errors = Fixture.logged(world, "error")
			helpers.assert_contains(errors[1], "the input source " .. Fixture.ABC .. " could not be selected")
			Mode.on_front("com.apple.Safari")
			errors = Fixture.logged(world, "error")
			helpers.assert_contains(errors[2], "The input source " .. Fixture.FRENCH .. " could not be given back")
			Mode.on_front("com.apple.TextEdit")
			helpers.assert_eq(#world.selected, 2, "given back once")
		end)
	end)

	helpers.it("has nothing to give back when macOS named no source", function()
		Fixture.with({ current = false }, function(Mode, world)
			Mode.on_front("com.apple.Safari")
			helpers.assert_eq(#world.selected, 1)
			helpers.assert_eq(Fixture.logged(world, "error"), {})
		end)
	end)

	helpers.it("shows the badge once per chat and hides it once", function()
		Fixture.with({}, function(Mode, world)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.key_up(Fixture.event(), Fixture.KEY.T)
			Mode.reload_if_started()
			local shown = #world.badge
			Mode.on_front("com.apple.Safari")
			Mode.on_front("com.apple.TextEdit")
			helpers.assert_eq(shown, 1)
			helpers.assert_eq(world.badge, { "show menu.layout.game_chat_indicator", "hide" })
		end)
	end)
end)

helpers.describe("game mode: the input source, part 2", function()
	helpers.it("forces game mode back from the shortcut, and only from a chat", function()
		Fixture.with({}, function(Mode, world)
			helpers.assert_eq(Mode.resync(), false)
			Mode.key_down(Fixture.event(), Fixture.KEY.T)
			Mode.key_up(Fixture.event(), Fixture.KEY.T)
			helpers.assert_eq(Mode.resync(), true)
			helpers.assert_eq(Mode.state(), GameChat.GAME)
			helpers.assert_eq(world.badge[#world.badge], "hide")
		end)
	end)

	helpers.it("deletes the resync chord in game mode without changing anything", function()
		Fixture.with({}, function(Mode, world)
			local logs = #Fixture.logged(world, "info")
			helpers.assert_eq({ Mode.key_down(Fixture.event({ alt = true }, true), Fixture.KEY.GRAVE) },
				{ true, GameChat.GAME, false })
			helpers.assert_eq(#Fixture.logged(world, "info"), logs)
		end)
	end)

	helpers.it("passes each modifier to the chat keys", function()
		for _, flag in ipairs({ "shift", "ctrl", "alt", "cmd" }) do
			Fixture.with({}, function(Mode)
				Mode.key_down(Fixture.event({ [flag] = true }), Fixture.KEY.T)
				local expected = flag == "shift" and GameChat.CHAT or GameChat.GAME
				local machine = GameChat.new()
				GameChat.focus(machine, Fixture.GAME, true, { "KeyT" })
				local mods = { shift = false, ctrl = false, alt = false, meta = false }
				mods[flag == "cmd" and "meta" or flag] = true
				GameChat.key(machine, "KeyT", true, mods)
				expected = machine.state
				helpers.assert_eq(Mode.state(), expected, flag)
			end)
		end
	end)
end)
