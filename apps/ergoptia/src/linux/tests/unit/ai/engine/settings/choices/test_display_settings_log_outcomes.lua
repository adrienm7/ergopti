--- tests/unit/ai/engine/settings/choices/test_display_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: AI Display Settings, What A Write Says
--- DESCRIPTION:
--- Every refused and every committed display setting is logged under the
--- module's tag, a toggle of a number does nothing at all, and a reset reads the
--- defaults again.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, LOGGER = "ai.engine.settings.display_settings", "core.logger.engine.shim"
local PREFERENCES = "ai.engine.preferences"
local TAG = " ai.engine.settings.display_settings "

local function with_settings(body)
	local names = { MODULE, LOGGER, PREFERENCES, "menu.engine.manifest_reader" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local Manifest = require("menu.engine.manifest_reader")
	local world = { lines = {}, accepts = true, defaults = 0 }
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			if level == "info" or level == "error" then
				world.lines[#world.lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
			end
		end
	end })
	local real = Manifest.default_for
	package.loaded["menu.engine.manifest_reader"] = setmetatable({ default_for = function(path)
		world.defaults = world.defaults + 1
		if world.no_default then return nil end
		return real(path)
	end }, { __index = Manifest })
	package.loaded[PREFERENCES] = {
		get = function(_, fallback) return fallback end,
		set = function() return world.accepts end,
	}
	local ok, err = pcall(function() body(helpers.load_module(MODULE), world) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

helpers.describe("AI display settings log", function()
	helpers.it("says what was stored", function()
		with_settings(function(settings, world)
			helpers.assert_eq(settings.set("show_info_bar", false), true)
			helpers.assert_eq(world.lines, { "info" .. TAG .. "show_info_bar: false." })
		end)
	end)

	helpers.it("says a value was refused", function()
		with_settings(function(settings, world)
			helpers.assert_eq(settings.set("show_info_bar", "no"), false)
			helpers.assert_eq(world.lines, { "error" .. TAG .. "Refused invalid display setting show_info_bar=no." })
		end)
	end)

	helpers.it("says the storage did not keep it", function()
		with_settings(function(settings, world)
			world.accepts = false
			helpers.assert_eq(settings.set("show_info_bar", false), false)
			helpers.assert_eq(world.lines, { "error" .. TAG
				.. "Display setting 'show_info_bar' could not be persisted; live state is unchanged." })
		end)
	end)

	helpers.it("says there is no storage", function()
		with_settings(function(settings, world)
			local preload = package.preload[PREFERENCES]
			package.loaded[PREFERENCES] = nil
			package.preload[PREFERENCES] = function() error("absent in this case") end
			local committed = settings.set("show_info_bar", false)
			package.preload[PREFERENCES] = preload
			helpers.assert_eq(committed, false)
			helpers.assert_eq(world.lines,
				{ "error" .. TAG .. "No storage; display setting 'show_info_bar' was not changed." })
		end)
	end)

	helpers.it("says a default is unusable", function()
		with_settings(function(settings, world)
			world.no_default = true
			helpers.assert_nil(settings.get("show_info_bar"))
			helpers.assert_eq(#world.lines, 1)
			helpers.assert_contains(world.lines[1], "error" .. TAG .. "Manifest default for '")
		end)
	end)

	helpers.it("toggles no number, without a word", function()
		with_settings(function(settings, world)
			helpers.assert_eq(settings.toggle("pred_indent"), false)
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("reads the default again after a reset", function()
		with_settings(function(settings, world)
			settings.get("show_info_bar")
			settings.get("show_info_bar")
			helpers.assert_eq(world.defaults, 1)
			settings._reset()
			settings.get("show_info_bar")
			helpers.assert_eq(world.defaults, 2)
		end)
	end)
end)
