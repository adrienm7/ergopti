--- tests/unit/layouts/engine/test_game_keys_focus_events.lua

--- ==============================================================================
--- MODULE: Game Keys Focus, the events that change a game's mode
--- DESCRIPTION:
--- What a focus change, a key, the screen, a pause or the resync chord does to
--- the mode of a game, with every effect in order, and what each does when the
--- owner never started or a setting cannot be read: a game with unreadable chat
--- keys still gets the default ones, and an application whose settings cannot
--- be read is never taken for a game.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.game_focus_world")

--- A world with the user's layout already QWERTY, so no case switches it.
local function quiet(changes)
	local merged = { choices = { World.choice("us", true) } }
	for name, value in pairs(changes or {}) do merged[name] = value end
	return World.build(merged)
end

--- Calls a function that must raise at its caller, here; answers the error.
local function raised(fn, argument)
	local ok, err = pcall(function() local result = fn(argument); return result end)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(err):find("test_game_keys_focus_events.lua", 1, true) ~= nil, tostring(err))
	return tostring(err)
end

local function start_cases()
	helpers.it("names each collaborator it is missing", function()
		local Focus, world = quiet()
		local function refused(name, value)
			Focus._reset_for_test()
			local deps = World.deps(world)
			deps[name] = value
			local err = raised(Focus.init, deps)
			helpers.assert_true(err:find("needs " .. name, 1, true) ~= nil, err)
			helpers.assert_eq(Focus.is_initialised(), false, "a refused start leaves nothing behind")
		end
		for _, name in ipairs({ "settings", "chat_settings", "emulation", "switcher", "set_game", "registry",
			"held_modifiers", "indicator", "look" }) do
			refused(name, nil)
			refused(name, "text")
		end
		local fn = function() end
		refused("indicator", { show = fn })
		refused("indicator", { hide = fn })
		for _, method in ipairs({ "update", "key_changed", "settings_changed", "stop", "refused" }) do
			local look = { update = fn, key_changed = fn, settings_changed = fn, stop = fn, refused = fn }
			look[method] = nil
			refused("look", look)
		end
	end)

	helpers.it("refuses a missing table, a registry without keys and a second start", function()
		local Focus, world = quiet()
		local twice = raised(Focus.init, World.deps(world))
		helpers.assert_true(twice:find("already initialized", 1, true) ~= nil, twice)
		Focus._reset_for_test()
		local missing = raised(Focus.init, nil)
		helpers.assert_true(missing:find("needs its collaborators", 1, true) ~= nil, missing)
		Focus.on_physical(World.evdev("AltRight"), 1)
		for _, registry in ipairs({ false, {}, { keys = "none" } }) do
			local deps = World.deps(world)
			deps.registry = function() return registry end
			local err = raised(Focus.init, deps)
			helpers.assert_true(err:find("physical-key registry", 1, true) ~= nil, err)
		end
		Focus.init(World.deps(world))
		helpers.assert_eq(Focus.is_initialised(), true, "a refused start does not block the next one")
		helpers.assert_eq(Focus.passes_through(), false)
		Focus.on_focus("game")
		helpers.assert_eq(world.take(), "refresh", "a new owner lists the layouts itself")
		Focus.on_focus("game")
		helpers.assert_eq(Focus.consume_resync({ code = World.evdev("Backquote") }), false,
			"an AltGr pressed before the start is not followed")
	end)
end

local function unstarted_cases()
	helpers.it("answers for no game and does nothing until it is started", function()
		local Focus, world = quiet()
		Focus.on_focus("game")
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		world.take()
		Focus._reset_for_test()
		helpers.assert_eq(Focus.chat_state(), "none")
		helpers.assert_eq(Focus.current_app(), nil)
		Focus.on_vision(true)
		Focus.vision_changed()
		Focus.on_pause_change(true)
		Focus.on_pause_change(false)
		Focus.follow_focus("game")
		Focus.refresh()
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.vision_refused("game"), nil)
		helpers.assert_eq(Focus.consume_resync({ code = World.evdev("Backquote") }), false)
		helpers.assert_eq(Focus.gaming(World.evdev("KeyW")), false)
		helpers.assert_eq(Focus.key_mode(nil), "none")
		helpers.assert_eq(Focus.current_app(), nil, "no focus is followed")
		helpers.assert_eq(world.take(), "")
		for _, name in ipairs({ "on_focus", "caps" }) do
			local err = raised(Focus[name], "game")
			helpers.assert_true(err:find("needs M.init first", 1, true) ~= nil, err)
		end
	end)
end

local function focus_cases()
	helpers.it("decides for the application in front once the layouts are listed", function()
		local Focus, world = quiet()
		Focus.on_focus("game")
		helpers.assert_eq(world.take(), "refresh", "nothing is decided before")
		local listed = world.listed
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false look:editor:none", "a focus change does not wait for the list")
		listed(true)
		helpers.assert_eq(world.take(), "", "the late list is not for the game any more")
		helpers.assert_eq(Focus.current_app(), "editor")
	end)

	helpers.it("follows a focus change and reads the settings again on a menu choice", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "editor")
		Focus.follow_focus("game")
		helpers.assert_eq(world.take(), "game:true hide look:game:game")
		world.settings = { choice = "physical", apps = {} }
		Focus.refresh()
		helpers.assert_eq(world.take(), "game:false hide look:game:none", "no longer listed")
	end)

	helpers.it("takes no application for a game when its settings cannot be read", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		world.broken.settings = true
		Focus.refresh()
		helpers.assert_eq(world.take(), "hide look:game:none", "the tap-holds are told nothing")
		helpers.assert_eq(world.errors, 1)
	end)

	helpers.it("opens the chat of a game with its own key, in the case the desktop names it", function()
		local Focus, world = quiet({ chat_settings = { default_keys = { "Enter" }, apps = { game = { "KeyT" } } } })
		World.enter(Focus, world, "Game")
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.chat_state(), "game")
		World.tap(Focus, "KeyT")
		helpers.assert_eq(Focus.chat_state(), "chat")
		helpers.assert_eq(world.errors, 0)
	end)

	helpers.it("reads the chat keys of a game only", function()
		local Focus, world = quiet({ broken = { chat_settings = true } })
		World.enter(Focus, world, "editor")
		helpers.assert_eq(world.errors, 0)
		Focus.on_focus("game")
		helpers.assert_eq(world.errors, 1)
	end)

	helpers.it("opens the chat of a game with unreadable chat keys on the default key", function()
		local Focus, world = quiet({ broken = { chat_settings = true } })
		World.enter(Focus, world, "game")
		helpers.assert_eq(Focus.chat_state(), "game")
		World.tap(Focus, "KeyT")
		helpers.assert_eq(Focus.chat_state(), "game")
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.chat_state(), "chat")
	end)
end

local function key_cases()
	helpers.it("reads no modifier while no game is in front", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "editor")
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.held_reads, 0)
		helpers.assert_eq(world.take(), "")
	end)

	helpers.it("keeps a key in the mode it was pressed in until its release, out of the game too", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		local code = World.evdev("KeyW")
		Focus.on_physical(code, 1)
		Focus.on_focus("editor")
		helpers.assert_eq(Focus.key_mode(code), "game")
		helpers.assert_eq(Focus.gaming(code), true)
		helpers.assert_eq(Focus.key_mode(nil), "none")
		helpers.assert_eq(Focus.key_mode(999), "none", "a key outside the registry follows the state")
		Focus.on_physical(code, 0)
		helpers.assert_eq(Focus.key_mode(code), "none")
	end)

	helpers.it("ignores a chat key held with Ctrl, Alt or Super, and takes it with Shift", function()
		for _, held in ipairs({ "ctrl", "alt", "meta" }) do
			local Focus, world = quiet({ held = { [held] = true } })
			World.enter(Focus, world, "game")
			World.tap(Focus, "Enter")
			helpers.assert_eq(Focus.chat_state(), "game", held)
			helpers.assert_eq(world.take(), "", held)
		end
		local Focus, world = quiet({ held = { shift = true } })
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.chat_state(), "chat")
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.chat_state(), "chat", "Shift+Enter is a new line of the chat")
		world.held = nil
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.chat_state(), "game", "a hook that reports nothing holds nothing")
	end)

	helpers.it("ignores a key the registry does not name", function()
		local Focus, world = quiet({ chat_settings = { default_keys = { "Enter" }, apps = {}, resync_key = "Backquote" } })
		World.enter(Focus, world, "game")
		Focus.on_physical(8, 1)
		helpers.assert_eq(Focus.chat_state(), "game")
		helpers.assert_eq(world.take(), "")
	end)
end

local function resync_cases()
	local BACKQUOTE = World.evdev("Backquote")
	local ALT = World.evdev("AltRight")

	helpers.it("gives game mode back on AltGr and the resync key, telling the screen looks", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		world.take()
		Focus.on_physical(ALT, 1)
		Focus.on_physical(ALT, 2)
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), true)
		helpers.assert_eq(world.take(), "hide key_changed look:game:game")
		world.lines = {}
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), true, "in game mode the chord is still taken")
		helpers.assert_eq(world.lines, { "info" }, "a chord taken without effect is still told")
		helpers.assert_eq(world.take(), "", "and changes nothing")
		Focus.on_physical(ALT, 0)
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), false, "AltGr is up again")
	end)

	helpers.it("leaves every other key and every unreadable event alone", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		World.tap(Focus, "KeyW")
		Focus.on_physical(World.evdev("KeyW"), 1)
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), false, "another held key is no AltGr")
		Focus.on_physical(ALT, 1)
		helpers.assert_eq(Focus.consume_resync(nil), false)
		helpers.assert_eq(Focus.consume_resync({ code = 999 }), false)
		helpers.assert_eq(Focus.consume_resync({ code = World.evdev("KeyT") }), false)
		world.chat_settings = { default_keys = { "Enter" }, apps = {} }
		helpers.assert_eq(Focus.consume_resync({ code = 999 }), false, "no key and no setting are not a match")
		helpers.assert_eq(world.errors, 0)
		world.broken.chat_settings = true
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), false)
		helpers.assert_eq(world.errors, 1)
	end)

	helpers.it("remembers an AltGr pressed before the game had the focus", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "editor")
		Focus.on_physical(ALT, 1)
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), false, "outside a game the chord types")
		Focus.on_focus("game")
		helpers.assert_eq(Focus.consume_resync({ code = BACKQUOTE }), true)
	end)

	helpers.it("names the resync chord from the settings, else from the manifest default", function()
		local Focus, world = quiet({ chat_settings = { resync_key = "KeyT" } })
		helpers.assert_eq(Focus.resync_label(), "AltGr+T")
		world.broken.chat_settings = true
		local fallback = "AltGr+" .. require("layouts.engine.emulation.game_chat").label(
			require("menu.engine.manifest_reader").default_for("layout.game_chat_resync_key"))
		helpers.assert_eq(Focus.resync_label(), fallback)
		Focus._reset_for_test()
		helpers.assert_eq(Focus.resync_label(), fallback)
	end)
end

local function screen_cases()
	helpers.it("follows what the screen shows, without the grace a key gets", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		Focus.on_vision(true)
		helpers.assert_eq(world.take(), "show look:game:chat")
		Focus.on_vision(true)
		helpers.assert_eq(world.take(), "", "already open")
		Focus.on_vision(false)
		helpers.assert_eq(world.take(), "hide look:game:game")
	end)

	helpers.it("stops the looks in a pause and looks at the same game after it", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "game")
		Focus.on_pause_change(true)
		helpers.assert_eq(world.take(), "stop")
		Focus.on_pause_change(false)
		helpers.assert_eq(world.take(), "look:game:game")
		Focus.vision_changed()
		helpers.assert_eq(world.take(), "settings_changed")
		world.refused.game = "capture_empty"
		helpers.assert_eq(Focus.vision_refused("game"), "capture_empty")
		helpers.assert_eq(Focus.vision_refused("editor"), nil)
	end)

	helpers.it("keeps the hotstrings out of a listed application and of game mode", function()
		local Focus, world = quiet()
		World.enter(Focus, world, "editor")
		helpers.assert_eq(Focus.hotstrings_on(nil, { "other" }, "editor"), true)
		helpers.assert_eq(Focus.hotstrings_on(nil, { "Editor" }, "editor"), false)
		Focus.on_focus("game")
		helpers.assert_eq(Focus.hotstrings_on(nil, {}, "game"), false)
	end)
end

helpers.describe("game keys focus: starting", start_cases)
helpers.describe("game keys focus: before the start", unstarted_cases)
helpers.describe("game keys focus: the application in front", focus_cases)
helpers.describe("game keys focus: keys", key_cases)
helpers.describe("game keys focus: the resync chord", resync_cases)
helpers.describe("game keys focus: the screen, the pause and the hotstrings", screen_cases)
