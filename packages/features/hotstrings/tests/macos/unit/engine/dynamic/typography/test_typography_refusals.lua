--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_refusals.lua

--- ==============================================================================
--- MODULE: Typography Settings Refusals
--- DESCRIPTION:
--- What a refused typography setting and a manifest without the typography
--- language report.
--- ==============================================================================

local helpers = require("tests.helpers")

local Keys = require("settings._generated.keys")

--- Loads the settings over a recording logger and a manifest without the language.
local function world()
	local w = { errors = {} }
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, format, ...)
		w.errors[#w.errors + 1] = { tag = tag, text = string.format(format, ...) }
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function() return "fr" end,
		find_entry_by_path = function() return nil end,
	}
	package.loaded["hotstrings.engine.dynamic.typography.layer"] = {
		SWITCHES = {},
		configure = function() return true end,
	}
	package.loaded["hotstrings.engine.dynamic.typography.typography_settings"] = nil
	w.settings = require("hotstrings.engine.dynamic.typography.typography_settings")
	return w
end

helpers.describe("typography settings refusals (typography-refusals)", function()
	helpers.it("names the malformed leaf without a source position (typography-refusals)", function()
		local w = world()
		helpers.assert_eq(w.settings.publish({ [Keys.LEAF.LANGUAGE] = 3 }), false)
		helpers.assert_eq(#w.errors, 1)
		helpers.assert_eq(w.errors[1].tag, "hotstrings.typography_settings")
		helpers.assert_eq(w.errors[1].text, "Typography settings refused: typography settings: "
			.. Keys.LEAF.LANGUAGE .. " must be a string.")
	end)

	helpers.it("says when the manifest lacks the typography language (typography-refusals)", function()
		local w = world()
		local ok, message = pcall(w.settings.languages)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(message):find("the manifest lacks the typography language", 1, true) ~= nil)
	end)
end)
