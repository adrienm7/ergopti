--- tests/unit/settings/preferences/test_layout_emulation_preferences_refusal.lua

--- ==============================================================================
--- MODULE: Layout Emulation Preference Refusal
--- DESCRIPTION:
--- The layout emulation rows publish through one direct save_prefs call. A save
--- that answers anything but true must leave every leaf it changed as it was,
--- or the menu would show, and the next save would write, a refused choice.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "layouts.engine.registry.emulation_preferences", "settings.engine.preferences.preferences", "core.logger.engine.logger", "core.logger.engine.shim" }

--- Runs `body` with a fresh writer module and a silent logger.
--- @param body function Receives the writer and the flat key resolver.
local function with_writer(body)
	helpers.with_stub_scope(MODULES, function()
		local logger = helpers.make_logger_stub()
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		package.loaded["layouts.engine.registry.emulation_preferences"] = nil
		local writer = require("layouts.engine.registry.emulation_preferences")
		local Preferences = require("settings.engine.preferences.preferences")
		body(writer, function(path) return assert(Preferences.flat_key_for(path)) end)
	end)
end

local KEY = require("settings._generated.keys").KEY

helpers.describe("layout emulation preferences fail closed", function()
	for _, answer in ipairs({ false, "nil", "true" }) do
		local label = answer == "nil" and "nil" or answer == "true" and "the string true" or "false"
		helpers.it("restores a switch the save answered " .. label .. " to", function()
			with_writer(function(writer, flat_key)
				local key = flat_key(KEY.LAYOUT_EMULATE_TOP_ROW)
				local state, saves = { [key] = false }, 0
				local committed = writer.set_switch(state, function()
					saves = saves + 1
					if answer == "nil" then return nil end
					return answer
				end, KEY.LAYOUT_EMULATE_TOP_ROW, true)
				helpers.assert_eq(committed, false)
				helpers.assert_eq(saves, 1)
				helpers.assert_eq(state[key], false)
			end)
		end)
	end

	helpers.it("restores every leaf of a refused layout choice, absent ones included", function()
		with_writer(function(writer, flat_key)
			local base, variant = flat_key(KEY.LAYOUT_ERGOPTI_BASE), flat_key(KEY.LAYOUT_ERGOPTI_VARIANT)
			local state = { [base] = false }
			local committed = writer.choose(state, function() return false end, "ergopti")
			helpers.assert_eq(committed, false)
			helpers.assert_eq(state[base], false)
			helpers.assert_eq(rawget(state, variant), nil)
		end)
	end)

	helpers.it("keeps the choice once the save acknowledges it exactly", function()
		with_writer(function(writer, flat_key)
			local key = flat_key(KEY.LAYOUT_EMULATE_TOP_ROW)
			local state = { [key] = false }
			helpers.assert_eq(writer.set_switch(state, function() return true end, KEY.LAYOUT_EMULATE_TOP_ROW, true), true)
			helpers.assert_eq(state[key], true)
		end)
	end)

	helpers.it("binds the layout switch to the menu's own preferences and notices", function()
		with_writer(function(writer, flat_key)
			local Switch = require("layouts.engine.emulation.switch")
			local install, ports, told = Switch.install, nil, {}
			Switch.install = function(given) ports = given end
			local key, state, saved = flat_key(KEY.LAYOUT_EMULATED_LAYOUT), {}, 0
			local ran, failure = pcall(writer.bind_switch, state, function() saved = saved + 1; return true end,
				function(...) told = { ... } end, function() end)
			Switch.install = install
			helpers.assert_true(ran, tostring(failure))
			helpers.assert_eq(ports.choose("bepo"), true)
			helpers.assert_eq({ saved, state[key], ports.settings().id }, { 1, "bepo", "bepo" })
			ports.notify("Bépo", "info")
			helpers.assert_eq({ told[1], told[2] == nil, told[3] }, { "Bépo", true, "info" })
			install(ports)
			Switch._reset_for_test()
		end)
	end)
end)
