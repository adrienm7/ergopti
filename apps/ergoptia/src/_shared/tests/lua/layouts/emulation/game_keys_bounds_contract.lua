--- _shared/tests/lua/layouts/emulation/game_keys_bounds_contract.lua

--- ==============================================================================
--- MODULE: Game Keys Refusals Contract
--- DESCRIPTION:
--- What layouts/engine/emulation/game_keys.lua refuses, beyond the shared route
--- vectors: a broken names or manifest projection at load, stored values and
--- applications it cannot use, and a key press it must not hold.
--- ==============================================================================

local GameKeys = require("layouts.engine.emulation.game_keys")

local M = {}

local MODULE = "layouts.engine.emulation.game_keys"

--- Loads a fresh module with `name` replaced, answering the load error.
local function load_with(name, double)
	local saved_module, saved = package.loaded[MODULE], package.loaded[name]
	package.loaded[MODULE], package.loaded[name] = nil, double
	local ok, failure = pcall(require, MODULE)
	package.loaded[MODULE], package.loaded[name] = saved_module, saved
	return ok, tostring(failure)
end

local function load_cases(helpers)
	helpers.it("refuses to load over names that lost a member", function()
		local data = require("layouts.engine.emulation.game_keys_data")
		local partial = {}
		for key, value in pairs(data) do partial[key] = value end
		partial.modes = { EMULATION = "emulation", INSTALLED = "installed" }
		local ok, failure = load_with("layouts.engine.emulation.game_keys_data", partial)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "game_keys_data has no modes.SYSTEM: run npm run codegen:game-keys")
		partial.modes = nil
		ok, failure = load_with("layouts.engine.emulation.game_keys_data", partial)
		helpers.assert_eq(ok, false)
		helpers.assert_true(failure:find("modes.EMULATION", 1, true) ~= nil, failure)
	end)

	helpers.it("refuses to load over a manifest that declares no choices", function()
		local path = require("settings.engine.keys").KEY.LAYOUT_GAME_KEYS
		for _, features in ipairs({ {}, { { path = path } }, { { path = path, enum_values = {} } },
			{ { path = path, enum_values = "physical" } } }) do
			local ok, failure = load_with("settings.engine.features.manifest_data", { features = features })
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("no layout.game_keys choices", 1, true) ~= nil, failure)
		end
		local ok = load_with("settings.engine.features.manifest_data",
			{ features = { { path = path, enum_values = { "physical" } } } })
		helpers.assert_eq(ok, true)
	end)
end

local DEFAULTS = { ["layout.game_keys"] = "physical", ["layout.game_keys_apps"] = {} }

local function default_for(path) return DEFAULTS[path] end

local function value_cases(helpers)
	helpers.it("accepts a table of applications to choices only", function()
		helpers.assert_eq(GameKeys.valid_choice("other"), false)
		helpers.assert_eq(GameKeys.valid_choice(nil), false)
		for _, case in ipairs({ { {} }, { { ["a.exe"] = "letters" } }, { "apps", "not a table" },
			{ { [""] = "letters" }, "other than an application" }, { { [1] = "letters" }, "other than an application" },
			{ { a = "other" }, "other than physical or letters" } }) do
			local ok, detail = GameKeys.valid_apps(case[1])
			helpers.assert_eq(ok, case[2] == nil)
			if case[2] then helpers.assert_contains(detail, case[2]) else helpers.assert_nil(detail) end
		end
	end)

	helpers.it("reports outdated leaves and copies the applications", function()
		local reports = {}
		local function report(segments, detail) reports[#reports + 1] = table.concat(segments, ".") .. ": " .. detail end
		local stored = { x = "letters" }
		local settings = GameKeys.resolve({ layout = { game_keys = "letters", game_keys_apps = stored } }, default_for, report)
		helpers.assert_eq(settings.choice, "letters")
		helpers.assert_eq(settings.apps.x, "letters")
		helpers.assert_true(settings.apps ~= stored)
		helpers.assert_eq(#reports, 0)
		settings = GameKeys.resolve({ layout = { game_keys = "other", game_keys_apps = "junk" } }, default_for, report)
		helpers.assert_eq(settings.choice, "physical")
		helpers.assert_nil(next(settings.apps))
		helpers.assert_eq(reports[1], "layout.game_keys: the value is not physical or letters")
		helpers.assert_eq(reports[2], "layout.game_keys_apps: the value is not a table")
		helpers.assert_eq(GameKeys.resolve({ layout = { game_keys = "other", game_keys_apps = 3 } }, default_for).choice,
			"physical", "no sink is needed")
		helpers.assert_eq(GameKeys.resolve({ layout = "junk" }, default_for).choice, "physical")
		reports = {}
		GameKeys.resolve({ layout = {} }, default_for, report)
		helpers.assert_eq(#reports, 0, "an absent leaf is not outdated")
	end)

	helpers.it("refuses to resolve without a configuration, defaults or a valid default", function()
		for _, case in ipairs({ { nil, default_for, "parsed configuration" }, { {}, "d", "manifest defaults" },
			{ {}, function() return "other" end, "default of layout.game_keys" } }) do
			local ok, failure = pcall(GameKeys.resolve, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find(case[3], 1, true) ~= nil, tostring(failure))
		end
	end)
end

--- One game under several spellings.
local function spelling_cases(helpers)
	-- The user wrote the game by hand beside the menu's own entry.
	helpers.it("forgets a game under every spelling its OS takes for one", function()
		local settings = { choice = "physical", apps = { ["Game.exe"] = "letters", ["game.exe"] = "letters", b = "letters" } }
		helpers.assert_eq(GameKeys.apps_with(settings, "linux", "GAME.EXE", nil), { b = "letters" })
		helpers.assert_eq(GameKeys.apps_with(settings, "macos", "Game.exe", nil), { ["game.exe"] = "letters", b = "letters" })
		helpers.assert_eq(GameKeys.apps_with(settings, "linux", "Game.exe", "physical"), { ["game.exe"] = "physical", b = "letters" })
		helpers.assert_nil(GameKeys.replaced(settings.apps, "linux", " ", "letters"))
	end)

	helpers.it("reads a game's own spelling first, and none for no game", function()
		-- Every case of six letters: whichever a search met first, one entry is the exact one.
		local apps, letters = { [" "] = "letters" }, "gameab"
		for mask = 0, 63 do
			local name = letters:gsub("()(.)", function(at, letter)
				return math.floor(mask / 2 ^ (at - 1)) % 2 == 1 and letter:upper() or letter
			end)
			apps[name] = "other " .. mask
		end
		apps[letters] = "exact"
		helpers.assert_eq(GameKeys.stored(apps, "windows", "GameAB"), "exact")
		helpers.assert_nil(GameKeys.stored(apps, "windows", nil), "an entry without a name answers for nothing")
		helpers.assert_nil(GameKeys.stored(apps, "windows", ""))
	end)
end

local function app_cases(helpers)
	helpers.it("refuses an unknown platform, a missing application or an unknown choice", function()
		local settings = { choice = "physical", apps = {} }
		local function refused(text, fn, ...)
			local ok, failure = pcall(fn, ...)
			helpers.assert_eq(ok, false, text)
			helpers.assert_true(tostring(failure):find(text, 1, true) ~= nil, tostring(failure))
		end
		refused("Unknown platform", GameKeys.app_key, "bsd", "a")
		refused("application identity", GameKeys.apps_with, settings, "linux", "  ", "letters")
		refused("Not a game-key choice", GameKeys.apps_with, settings, "linux", "a", "other")
		refused("Unknown platform", GameKeys.route, "bsd", "system", "physical")
		refused("Not a game-key choice", GameKeys.route, "linux", "system", "other")
		refused("Unknown Ergopti mode", GameKeys.route, "linux", "other", "physical")
		helpers.assert_nil(GameKeys.app_key("linux", 4))
		helpers.assert_nil(GameKeys.app_key("linux", "  "))
		local apps = GameKeys.apps_with({ choice = "physical", apps = { a = "letters", b = "letters" } }, "linux", "a", nil)
		helpers.assert_nil(apps.a)
		helpers.assert_eq(apps.b, "letters")
		helpers.assert_eq(GameKeys.choice_for(settings, "linux", nil), "physical")
		helpers.assert_eq(select(2, GameKeys.choice_for(settings, "linux", nil)), false)
	end)

	helpers.it("logs one error for a choice the menu may not write", function()
		local Logger = require("core.logger.engine.shim")
		local settings = { choice = "physical", apps = {} }
		local error_line, logged = Logger.error, 0
		Logger.error = function() logged = logged + 1 end
		local ok, failure = pcall(function()
			for index, app in ipairs({ false, "a" }) do
				helpers.assert_nil(GameKeys.write_values(settings, "linux", app or nil, "other"))
				helpers.assert_eq(logged, index)
			end
			helpers.assert_eq(GameKeys.write_values(settings, "linux", nil, "letters"), { ["layout.game_keys"] = "letters" })
			helpers.assert_eq(logged, 2)
		end)
		Logger.error = error_line
		if not ok then error(failure, 0) end
	end)

	helpers.it("reads absent capabilities as none", function()
		for _, caps in ipairs({ false, 5 }) do
			local route = GameKeys.route("linux", GameKeys.MODE_EMULATION, GameKeys.PHYSICAL, caps or nil)
			helpers.assert_eq({ route.available, route.identity }, { false, GameKeys.LETTERS })
		end
	end)

	helpers.it("holds a system key only for the one character the held modifiers type", function()
		local step = { mods = { "shift" } }
		local held = { shift = true }
		helpers.assert_eq(GameKeys.held_admissible("é", step, held), true)
		helpers.assert_eq(GameKeys.held_admissible("é", step, { shift = true, virtual = false }), true)
		helpers.assert_eq(GameKeys.held_admissible("a", { mods = {} }, "held"), true)
		helpers.assert_eq(GameKeys.held_admissible("a", { mods = {} }, nil), true)
		helpers.assert_eq(GameKeys.held_admissible("a", { mods = { "altgr" } }, { altgr = true }), true)
		for index, case in ipairs({
			{ 7, step, held }, { "", step, held }, { "a", nil, held }, { "a", { mods = "shift" }, held },
			{ "ab", step, held }, { "a", step, { shift = true, virtual = true } },
			{ "a", step, { shift = true, caps_lock = true } }, { "a", { mods = { "ctrl" } }, {} },
			{ "a", step, {} }, { "a", { mods = {} }, held }, { "a", { mods = { "altgr" } }, held },
		}) do
			helpers.assert_eq(GameKeys.held_admissible(case[1], case[2], case[3]), false, "case " .. index)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("game keys refusals: load and values (shared contract)", function()
		load_cases(helpers)
		value_cases(helpers)
	end)
	helpers.describe("game keys refusals: applications and keys (shared contract)", function()
		app_cases(helpers)
		spelling_cases(helpers)
	end)
end

return M
