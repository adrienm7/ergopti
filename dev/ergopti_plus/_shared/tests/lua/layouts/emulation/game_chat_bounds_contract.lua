--- _shared/tests/lua/layouts/emulation/game_chat_bounds_contract.lua

--- ==============================================================================
--- MODULE: Game Chat Refusals Contract
--- DESCRIPTION:
--- What layouts/engine/emulation/game_chat.lua does beyond the shared vectors:
--- the keys it reads in a prompt, the stored values it refuses, the lists it
--- writes back, and the key presses that must not move the chat state.
--- ==============================================================================

local Chat = require("layouts.engine.emulation.game_chat")

local M = {}

local MODULE = "layouts.engine.emulation.game_chat"

local DEFAULTS = { ["layout.game_chat_default_keys"] = { "Enter" }, ["layout.game_chat_keys"] = {},
	["layout.game_chat_resync_key"] = "F12" }

local function default_for(path) return DEFAULTS[path] end

local function join(list) return table.concat(list, " ") end

local function key_cases(helpers)
	helpers.it("refuses to load without the generated chat vocabulary", function()
		local names = "layouts.engine.emulation.game_keys_data"
		local data = require(names)
		for _, missing in ipairs({ "chat_states", "chat_keys" }) do
			local partial = {}
			for key, value in pairs(data) do partial[key] = value end
			partial[missing] = nil
			local saved_module, saved = package.loaded[MODULE], package.loaded[names]
			package.loaded[MODULE], package.loaded[names] = nil, partial
			local ok, failure = pcall(require, MODULE)
			package.loaded[MODULE], package.loaded[names] = saved_module, saved
			helpers.assert_eq(ok, false, missing)
			helpers.assert_true(tostring(failure):find("chat vocabulary", 1, true) ~= nil, tostring(failure))
		end
	end)

	helpers.it("accepts a non-empty list of distinct chat keys", function()
		for _, case in ipairs({ { { "Enter" }, true }, { { "Enter", "KeyT" }, true }, { {}, false }, { "Enter", false },
			{ { "Escape" }, false }, { { 1 }, false }, { { "Enter", "Enter" }, false }, { { "Enter", x = "KeyT" }, false } }) do
			helpers.assert_eq(Chat.valid_keys(case[1]), case[2])
		end
		helpers.assert_eq(Chat.valid_key(nil), false)
		helpers.assert_eq(Chat.label("KeyT"), "T")
		local labelled, reason = pcall(Chat.label, "Escape")
		helpers.assert_eq(labelled, false)
		helpers.assert_contains(tostring(reason), "Not a chat key: Escape")
		helpers.assert_eq(Chat.format({ "Enter", "KeyT", "Comma" }), "Enter, T, ,")
	end)

	helpers.it("reads labels and codes typed in any case, each key once", function()
		for _, case in ipairs({
			{ "t", "KeyT" }, { "keyt, T enter", "KeyT Enter" }, { "a,b", "KeyA KeyB" }, { "a ,b", "KeyA KeyB" },
			{ "\tt\r\ny", "KeyT KeyY" }, { ",", "Comma" }, { "a , b", "KeyA Comma KeyB" }, { "comma", "Comma" },
		}) do
			local codes, token = Chat.parse(case[1])
			helpers.assert_eq(join(codes), case[2], case[1])
			helpers.assert_nil(token)
		end
		for _, case in ipairs({ { 4, "" }, { "", "" }, { "   ", "" }, { "t zz y", "zz" }, { "Escape", "Escape" } }) do
			local codes, token = Chat.parse(case[1])
			helpers.assert_nil(codes)
			helpers.assert_eq(token, case[2])
		end
	end)
end

local function outdated_cases(helpers)
	helpers.it("reports each outdated leaf and reads its default", function()
		for _, case in ipairs({
			{ "game_chat_default_keys", { "Escape" }, "not a list of chat keys" }, { "game_chat_keys", "games", "games to chat keys" },
			{ "game_chat_keys", { [""] = { "Enter" } }, "games to chat keys" },
			{ "game_chat_keys", { [1] = { "Enter" } }, "games to chat keys" },
			{ "game_chat_keys", { game = {} }, "games to chat keys" }, { "game_chat_resync_key", "Escape", "not a chat key" },
		}) do
			local reports = {}
			local settings = Chat.resolve({ layout = { [case[1]] = case[2] } }, default_for,
				function(segments, detail) reports[#reports + 1] = { table.concat(segments, "."), detail } end)
			helpers.assert_eq(#reports, 1, case[1])
			helpers.assert_eq(reports[1][1], "layout." .. case[1])
			helpers.assert_contains(reports[1][2], case[3])
			helpers.assert_eq(join(settings.default_keys), "Enter")
			helpers.assert_eq(settings.resync_key, "F12")
			helpers.assert_nil(next(settings.apps))
			-- The same value without a sink reads as the default too.
			helpers.assert_eq(Chat.resolve({ layout = { [case[1]] = case[2] } }, default_for).resync_key, "F12")
		end
	end)
end

local function stored_cases(helpers)
	helpers.it("copies the stored values", function()
		local stored = { default_keys = { "KeyT" }, apps = { game = { "KeyY" } } }
		local settings = Chat.resolve({ layout = { game_chat_default_keys = stored.default_keys,
			game_chat_keys = stored.apps, game_chat_resync_key = "F1" } }, default_for)
		helpers.assert_eq(settings.default_keys[1], "KeyT")
		helpers.assert_eq(settings.apps.game[1], "KeyY")
		helpers.assert_eq(settings.resync_key, "F1")
		helpers.assert_true(settings.default_keys ~= stored.default_keys)
		helpers.assert_true(settings.apps.game ~= stored.apps.game)
		helpers.assert_eq(join(Chat.resolve({ layout = "junk" }, default_for).default_keys), "Enter")
	end)

	helpers.it("refuses to resolve without a configuration or valid defaults", function()
		local function with(path, value)
			return function(asked)
				if asked == path then return value end
				return DEFAULTS[asked]
			end
		end
		for _, case in ipairs({ { nil, default_for, "parsed configuration" }, { {}, 3, "manifest defaults" },
			{ {}, with("layout.game_chat_default_keys", {}), "default_keys is invalid" },
			{ {}, with("layout.game_chat_resync_key", "Escape"), "resync_key is invalid" } }) do
			local ok, failure = pcall(Chat.resolve, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find(case[3], 1, true) ~= nil, tostring(failure))
		end
	end)

	helpers.it("finds, replaces and removes a game's keys, case aside off macOS", function()
		local settings = { default_keys = { "Enter" }, apps = { ["Game.exe"] = { "KeyT" }, other = { "KeyY" } } }
		helpers.assert_eq(Chat.keys_for(settings, "linux", "game.exe")[1], "KeyT")
		helpers.assert_eq(Chat.keys_for(settings, "macos", "game.exe")[1], "Enter")
		helpers.assert_eq(Chat.keys_for(settings, "macos", "Game.exe")[1], "KeyT")
		helpers.assert_eq(select(2, Chat.keys_for(settings, "linux", "none")), false)
		helpers.assert_eq(select(2, Chat.keys_for(settings, "linux", "other")), true)
		helpers.assert_eq(Chat.keys_for(settings, "linux", nil)[1], "Enter")
		local values = Chat.write_values(settings, "linux", "game.exe", { "KeyU" })["layout.game_chat_keys"]
		helpers.assert_nil(values["Game.exe"])
		helpers.assert_eq(values["game.exe"][1], "KeyU")
		helpers.assert_eq(values.other[1], "KeyY")
		values = Chat.write_values(settings, "linux", "Game.exe", nil)["layout.game_chat_keys"]
		helpers.assert_nil(values["Game.exe"])
		helpers.assert_nil(values["game.exe"])
		local Logger = require("core.logger.engine.shim")
		local error_line, logged = Logger.error, 0
		Logger.error = function() logged = logged + 1 end
		local anonymous = Chat.write_values(settings, "linux", nil, { "KeyU" })
		local unknown = Chat.write_values(settings, "linux", "a", { "Escape" })
		Logger.error = error_line
		helpers.assert_eq({ anonymous, unknown, logged }, { nil, nil, 2 }, "each refusal is one error")
	end)

	helpers.it("finds an application in a list of them", function()
		helpers.assert_eq(Chat.app_listed({ 4, "A.exe" }, "linux", "a.exe"), true)
		helpers.assert_eq(Chat.app_listed({ "b" }, "linux", "a"), false)
		helpers.assert_eq(Chat.app_listed({ "a", " " }, "linux", " "), false, "no identity is listed")
		helpers.assert_eq(Chat.app_listed(nil, "linux", "a"), false)
		helpers.assert_eq(Chat.app_listed("a", "linux", "a"), false)
		helpers.assert_eq(Chat.hotstrings_on(Chat.CHAT, { "a" }, "linux", "a"), false)
		helpers.assert_eq(Chat.hotstrings_on(Chat.CHAT, {}, "linux", "a"), true)
		helpers.assert_eq(Chat.hotstrings_on(Chat.GAME, {}, "linux", "a"), false)
		helpers.assert_eq(Chat.wants_qwerty(Chat.GAME), true)
		helpers.assert_eq(Chat.wants_qwerty(Chat.CHAT), false)
		helpers.assert_eq(Chat.ergopti_on(Chat.NONE), true)
	end)
end

local function game()
	local machine = Chat.new()
	Chat.focus(machine, "g", true, { "Enter", "KeyT" })
	return machine
end

local function tap(machine, code, mods)
	local mode, changed = Chat.key(machine, code, true, mods)
	Chat.key(machine, code, false, mods)
	return mode, changed
end

local function focus_cases(helpers)
	helpers.it("enters game mode on a game and leaves it on anything else", function()
		local machine = Chat.new()
		helpers.assert_eq(machine.state, Chat.NONE)
		helpers.assert_eq(Chat.focus(machine, "editor", false), false)
		helpers.assert_eq(Chat.focus(machine, "g", true, { "Enter" }), true)
		helpers.assert_eq(machine.state, Chat.GAME)
		tap(machine, "Enter")
		helpers.assert_eq(Chat.focus(machine, "g", true, { "KeyT" }), false, "the same game keeps its chat")
		helpers.assert_eq(machine.state, Chat.CHAT)
		helpers.assert_nil(machine.keys.Enter)
		helpers.assert_eq(Chat.focus(machine, "h", true, { "KeyT" }), true)
		helpers.assert_eq(machine.state, Chat.GAME)
		helpers.assert_eq(Chat.focus(machine, "h", "yes"), true)
		helpers.assert_eq(machine.state, Chat.NONE)
		local entered, reason = pcall(Chat.focus, machine, "g", true, {})
		helpers.assert_eq(entered, false)
		helpers.assert_contains(tostring(reason), "needs its chat keys")
	end)

	helpers.it("logs each change of mode, once", function()
		local Logger = require("core.logger.engine.shim")
		local debug_line, logged = Logger.debug, 0
		Logger.debug = function() logged = logged + 1 end
		local machine = Chat.new()
		Chat.focus(machine, "g", true, { "Enter" })
		Chat.focus(machine, "h", true, { "Enter" })
		Chat.vision(machine, true)
		Logger.debug = debug_line
		helpers.assert_eq(logged, 2)
	end)
end

local function machine_cases(helpers)
	helpers.it("opens the chat on a chat key alone and closes it on send or cancel", function()
		for _, chord in ipairs({ "ctrl", "alt", "meta" }) do
			local machine = game()
			local mode, changed = tap(machine, "KeyT", { [chord] = true })
			helpers.assert_eq(machine.state, Chat.GAME, chord)
			helpers.assert_eq(mode, Chat.GAME)
			helpers.assert_eq(changed, false)
		end
		for _, case in ipairs({ { "Enter", {}, Chat.GAME }, { "NumpadEnter", {}, Chat.GAME },
			{ "Escape", {}, Chat.GAME }, { "Escape", { shift = true }, Chat.GAME }, { "Enter", { shift = true }, Chat.CHAT },
			{ "KeyA", {}, Chat.CHAT } }) do
			local machine = game()
			local mode, changed = tap(machine, "KeyT", "mods")
			helpers.assert_eq(mode, Chat.GAME)
			helpers.assert_eq(changed, true)
			mode, changed = tap(machine, case[1], case[2])
			helpers.assert_eq(mode, Chat.CHAT)
			helpers.assert_eq(changed, case[3] == Chat.GAME)
			helpers.assert_eq(machine.state, case[3], case[1])
		end
	end)

	helpers.it("answers a repeat and a release with the mode of the press", function()
		local machine = game()
		helpers.assert_eq((Chat.key(machine, "KeyT", true)), Chat.GAME)
		local mode, changed = Chat.key(machine, "KeyT", true)
		helpers.assert_eq(mode, Chat.GAME)
		helpers.assert_eq(changed, false)
		helpers.assert_eq((Chat.key(machine, "KeyT", false)), Chat.GAME)
		helpers.assert_eq((Chat.key(machine, "KeyT", false)), Chat.CHAT, "released once")
		mode, changed = Chat.key(machine, nil, true)
		helpers.assert_eq(mode, Chat.CHAT)
		helpers.assert_eq(changed, false)
		helpers.assert_eq(machine.state, Chat.CHAT)
	end)

	helpers.it("resyncs and follows the screen only inside a game", function()
		local outside = Chat.new()
		helpers.assert_eq(Chat.resync(outside), false)
		helpers.assert_eq(Chat.vision(outside, true), false)
		helpers.assert_eq(outside.state, Chat.NONE)
		local machine = game()
		helpers.assert_eq(Chat.resync(machine), false, "already in game mode")
		helpers.assert_eq(Chat.vision(machine, false), false)
		helpers.assert_eq(Chat.vision(machine, "yes"), false)
		helpers.assert_eq(Chat.vision(machine, true), true)
		helpers.assert_eq(machine.state, Chat.CHAT)
		helpers.assert_eq(Chat.vision(machine, true), false)
		helpers.assert_eq(Chat.vision(machine, nil), false)
		helpers.assert_eq(Chat.vision(machine, false), true)
		helpers.assert_eq(machine.state, Chat.GAME)
		Chat.vision(machine, true)
		helpers.assert_eq(Chat.resync(machine), true)
		helpers.assert_eq(machine.state, Chat.GAME)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("game chat refusals: keys and stored values (shared contract)", function()
		key_cases(helpers)
		outdated_cases(helpers)
		stored_cases(helpers)
	end)
	helpers.describe("game chat refusals: state (shared contract)", function()
		focus_cases(helpers)
		machine_cases(helpers)
	end)
end

return M
