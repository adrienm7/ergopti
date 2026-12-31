--- tests/unit/layouts/engine/registry/test_emulation_preferences.lua

--- ==============================================================================
--- MODULE: Layout Emulation Preferences (macOS)
--- DESCRIPTION:
--- The menu's readers and writers of the emulation, the game keys, the game chat
--- keys and the chat detection: each stored leaf reaches the menu, an outdated
--- one is reported and read as its default, a refused choice saves nothing, and
--- an application's choice is stored under its exact bundle identifier.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")
local KEY = require("settings.engine.keys").KEY

local MODULE = "layouts.engine.registry.emulation_preferences"
local OUTDATED = "settings.engine.migration.outdated"
-- The shared resolvers are loaded before a case replaces the report they share.
require(MODULE)

local GAME = "com.Example.Game"
local REFERENCE = { image = "game.png", x = 0.1, y = 0.2, width = 0.3, height = 0.4 }

--- Runs a case over the preferences, the reports of outdated leaves recorded.
--- @param body function body(preferences, flat_key, lines, reports)
local function with_preferences(body)
	local reports = {}
	local report = setmetatable({
		report = function(segments, detail, logger) reports[#reports + 1] = { table.concat(segments, "."), detail, logger } end,
	}, { __index = require(OUTDATED) })
	Scope.run(MODULE, { [OUTDATED] = report }, function(preferences, lines)
		local Preferences = require("settings.engine.preferences.preferences")
		body(preferences, function(path) return assert(Preferences.flat_key_for(path)) end, lines, reports)
	end)
end

local function reader_cases()
	helpers.it("reads the layers and the layout the menu state stores", function()
		with_preferences(function(preferences, flat)
			local state = { [flat(KEY.LAYOUT_EMULATED_LAYOUT)] = "ergol", [flat(KEY.LAYOUT_ERGOPTI_BASE)] = false,
				[flat(KEY.LAYOUT_EMULATE_TOP_ROW)] = false }
			helpers.assert_eq(preferences.settings(state).id, "ergol")
			helpers.assert_eq(preferences.switch(state, KEY.LAYOUT_ERGOPTI_BASE), false)
			helpers.assert_eq(preferences.switch(state, KEY.LAYOUT_EMULATE_TOP_ROW), false)
			helpers.assert_eq(preferences.switch(state, KEY.LAYOUT_EMULATE_HOME_ROW), true)
		end)
	end)

	helpers.it("reads each game leaf from its own key of the menu state", function()
		with_preferences(function(preferences, flat, _, reports)
			local state = {
				[flat(KEY.LAYOUT_GAME_KEYS)] = "letters",
				[flat(KEY.LAYOUT_GAME_KEYS_APPS)] = { [GAME] = "physical" },
				[flat(KEY.LAYOUT_GAME_CHAT_DEFAULT_KEYS)] = { "KeyT" },
				[flat(KEY.LAYOUT_GAME_CHAT_KEYS)] = { [GAME] = { "Slash" } },
				[flat(KEY.LAYOUT_GAME_CHAT_RESYNC_KEY)] = "KeyY",
				[flat(KEY.LAYOUT_GAME_CHAT_VISION)] = { [GAME] = REFERENCE },
				[flat(KEY.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS)] = 500,
			}
			helpers.assert_eq(preferences.game_keys(state), { choice = "letters", apps = { [GAME] = "physical" } })
			helpers.assert_eq(preferences.game_chat(state),
				{ default_keys = { "KeyT" }, apps = { [GAME] = { "Slash" } }, resync_key = "KeyY" })
			helpers.assert_eq(preferences.game_chat_vision(state), { apps = { [GAME] = REFERENCE }, interval_ms = 500 })
			helpers.assert_eq(#reports, 0)
		end)
	end)

	helpers.it("answers the manifest defaults while no preference state exists", function()
		with_preferences(function(preferences)
			helpers.assert_nil(preferences.settings(nil).id)
			helpers.assert_eq(preferences.settings(nil).base, true)
			helpers.assert_eq(preferences.game_keys(nil), { choice = "physical", apps = {} })
			helpers.assert_eq(preferences.game_chat(nil), { default_keys = { "Enter" }, apps = {}, resync_key = "Backquote" })
			helpers.assert_eq(preferences.game_chat_vision(nil), { apps = {}, interval_ms = 200 })
		end)
	end)

	helpers.it("reports an outdated leaf and reads its default", function()
		with_preferences(function(preferences, flat, _, reports)
			helpers.assert_eq(preferences.game_keys({ [flat(KEY.LAYOUT_GAME_KEYS)] = "azerty" }).choice, "physical")
			helpers.assert_eq(preferences.game_chat({ [flat(KEY.LAYOUT_GAME_CHAT_RESYNC_KEY)] = "F42" }).resync_key, "Backquote")
			helpers.assert_eq(preferences.game_chat_vision({ [flat(KEY.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS)] = 1 }).interval_ms, 200)
			local paths = {}
			for index, report in ipairs(reports) do
				paths[index] = report[1]
				helpers.assert_type(report[2], "string", "the reason of " .. report[1])
				helpers.assert_true(report[3] == require("core.logger.engine.logger"), "reported through the driver's logger")
			end
			helpers.assert_eq(paths, { "layout.game_keys", "layout.game_chat_resync_key", "layout.game_chat_vision_interval_ms" })
		end)
	end)
end

--- One write of each game setter for GAME, and what it must leave in the state.
local WRITES = {
	{ "set_game_keys", KEY.LAYOUT_GAME_KEYS_APPS, "letters", "azerty" },
	{ "set_game_chat_keys", KEY.LAYOUT_GAME_CHAT_KEYS, { "KeyT" }, { "F42" } },
	{ "set_game_chat_vision", KEY.LAYOUT_GAME_CHAT_VISION, REFERENCE, { image = "../escape.png" } },
}

local function writer_cases()
	helpers.it("stores a game's own choice under its exact bundle identifier, then forgets it", function()
		with_preferences(function(preferences, flat)
			for _, write in ipairs(WRITES) do
				local key, saves = flat(write[2]), 0
				local state = { [key] = { ["com.other"] = write[3] } }
				local function save() saves = saves + 1; return true end
				helpers.assert_eq(preferences[write[1]](state, save, GAME, write[3]), true, write[1])
				helpers.assert_eq(state[key], { ["com.other"] = write[3], [GAME] = write[3] }, write[1])
				helpers.assert_eq(preferences[write[1]](state, save, GAME, nil), true, write[1])
				helpers.assert_eq(state[key], { ["com.other"] = write[3] }, write[1])
				helpers.assert_eq(saves, 2, write[1])
			end
		end)
	end)

	helpers.it("saves nothing for a choice it refuses", function()
		with_preferences(function(preferences)
			for _, write in ipairs(WRITES) do
				local state, saves = {}, 0
				helpers.assert_eq(preferences[write[1]](state, function() saves = saves + 1; return true end, GAME, write[4]), false)
				helpers.assert_eq(state, {}, write[1])
				helpers.assert_eq(saves, 0, write[1])
			end
		end)
	end)

	helpers.it("stores the global game-key choice when no application is named", function()
		with_preferences(function(preferences, flat)
			local state = {}
			helpers.assert_eq(preferences.set_game_keys(state, function() return true end, nil, "letters"), true)
			helpers.assert_eq(state, { [flat(KEY.LAYOUT_GAME_KEYS)] = "letters" })
		end)
	end)

	helpers.it("puts the layout chosen at the head of the recent ones", function()
		with_preferences(function(preferences, flat)
			local recents = flat(KEY.LAYOUT_EMULATED_LAYOUT_RECENTS)
			local state = { [recents] = { "bepo" } }
			helpers.assert_eq(preferences.choose(state, function() return true end, "ergol"), true)
			helpers.assert_eq(state[flat(KEY.LAYOUT_EMULATED_LAYOUT)], "ergol")
			helpers.assert_eq({ state[recents][1], state[recents][2] }, { "ergol", "bepo" })
		end)
	end)

	helpers.it("stops on a setting no preference key owns", function()
		Scope.run(MODULE, { ["settings.engine.preferences.preferences"] = { flat_key_for = function() return nil end } },
			function(preferences)
				local ok, err = pcall(preferences.game_keys, {})
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "no preference owner for layout.game_keys")
			end)
	end)

	helpers.it("logs each saved change", function()
		with_preferences(function(preferences, _, lines)
			preferences.set_switch({}, function() return true end, KEY.LAYOUT_ERGOPTI_BASE, false)
			helpers.assert_eq({ #lines, lines[1][1] }, { 1, "debug" })
		end)
	end)

	helpers.it("refuses to write without a preference state or a way to save it", function()
		with_preferences(function(preferences, _, lines)
			local saves, state = 0, {}
			local function save() saves = saves + 1; return true end
			helpers.assert_eq(preferences.set_switch(nil, save, KEY.LAYOUT_ERGOPTI_BASE, true), false)
			helpers.assert_eq(preferences.set_switch(state, nil, KEY.LAYOUT_ERGOPTI_BASE, true), false)
			helpers.assert_eq(state, {}, "nothing is left unsaved in the state")
			helpers.assert_eq(saves, 0)
			helpers.assert_eq(Scope.count(lines, "error"), 2)
			helpers.assert_eq(lines[1][2], MODULE, "filed under the module's own tag")
			helpers.assert_eq(preferences.set_switch(state, function() return false end, KEY.LAYOUT_ERGOPTI_BASE, true), false)
			helpers.assert_eq(Scope.count(lines, "error"), 3, "a refused save is said too")
		end)
	end)
end

local function key_cases()
	helpers.it("lends the menu's own preferences to the keys that change the layout (emulated-layout-switch)", function()
		with_preferences(function(preferences, flat)
			local SWITCH, ports = "layouts.engine.emulation.switch", nil
			local saved, saves, told = package.loaded[SWITCH], 0, {}
			package.loaded[SWITCH] = { install = function(given) ports = given end }
			local state = { [flat(KEY.LAYOUT_EMULATED_LAYOUT)] = "bepo" }
			local function redraw() end
			local bound, failure = pcall(preferences.bind_switch, state, function() saves = saves + 1; return true end,
				function(text, title, level) told[#told + 1] = { text, title or "no title", level } end, redraw)
			package.loaded[SWITCH] = saved
			if not bound then error(failure, 0) end
			helpers.assert_eq({ ports.settings().id, ports.choose("ergol"), saves, ports.settings().id }, { "bepo", true, 1, "ergol" })
			ports.notify("Ergo-L", "info")
			helpers.assert_eq(told, { { "Ergo-L", "no title", "info" } })
			helpers.assert_true(rawequal(ports.redraw, redraw))
			helpers.assert_eq(ports.translate("notify.emulated_layout_alone"),
				require("core.i18n.engine.i18n").get("notify.emulated_layout_alone"))
			require(SWITCH).install(ports)
			require(SWITCH)._reset_for_test()
		end)
	end)
end

helpers.describe("layout emulation preferences: what the menu reads", reader_cases)
helpers.describe("layout emulation preferences: what the menu writes", writer_cases)
helpers.describe("layout emulation preferences: what the keys change", key_cases)
