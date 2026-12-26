--- tests/unit/hotstrings/engine/matcher/test_choice_catalogue_owner.lua

--- ==============================================================================
--- MODULE: Published Choice Catalogue
--- DESCRIPTION:
--- The one-time publication of the shipped categories and sections, and what the
--- configuration cleanup is told about a choice before and after it.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.matcher.choice_catalogue"

local function with_catalogue(callback)
	helpers.with_fresh_modules({ NAME }, function()
		local Logger = require("core.logger.engine.logger")
		local saved_error, errors = Logger.error, {}
		Logger.error = function(_, message) errors[#errors + 1] = message end
		local ok, detail = pcall(callback, require(NAME), errors)
		Logger.error = saved_error
		if not ok then error(detail, 0) end
	end)
end

local function lookup(id)
	if id == "rolls" then return { sections = { sfb = true } } end
	if id == "personal" then return { unjudged = true } end
	return nil
end

helpers.describe("hotstring choice catalogue", function()
	helpers.it("retires nothing before boot published it", function()
		with_catalogue(function(Catalogue)
			helpers.assert_eq(Catalogue.retired("gone"), false)
			helpers.assert_eq(Catalogue.retired("rolls", "gone"), false)
		end)
	end)

	helpers.it("retires a category or section the published catalogue no longer ships", function()
		with_catalogue(function(Catalogue, errors)
			helpers.assert_eq(Catalogue.publish(lookup), true)
			helpers.assert_eq(Catalogue.retired("gone"), true)
			helpers.assert_eq(Catalogue.retired("rolls"), false)
			helpers.assert_eq(Catalogue.retired("rolls", "sfb"), false)
			helpers.assert_eq(Catalogue.retired("rolls", "gone"), true)
			helpers.assert_eq(Catalogue.retired("personal", "gone"), false)
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("refuses a second publication and keeps the first", function()
		with_catalogue(function(Catalogue, errors)
			Catalogue.publish(lookup)
			helpers.assert_eq(Catalogue.publish(function() return { unjudged = true } end), false)
			helpers.assert_eq(Catalogue.retired("gone"), true)
			helpers.assert_eq(#errors, 1)
		end)
	end)

	helpers.it("refuses a lookup that is not a function, and accepts a real one afterwards", function()
		with_catalogue(function(Catalogue, errors)
			helpers.assert_eq(Catalogue.publish({}), false)
			helpers.assert_eq(Catalogue.retired("gone"), false)
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(Catalogue.publish(lookup), true)
		end)
	end)

	helpers.it("can be forgotten by the tests' reset", function()
		with_catalogue(function(Catalogue)
			Catalogue.publish(lookup)
			Catalogue.reset_for_tests()
			helpers.assert_eq(Catalogue.retired("gone"), false)
			helpers.assert_eq(Catalogue.publish(lookup), true)
		end)
	end)
end)

helpers.describe("hotstring matcher re-export", function()
	helpers.it("answers with the shared matcher itself", function()
		local Engine = require("hotstrings.engine.matcher.engine")
		helpers.assert_true(Engine == require("hotstrings.engine.matcher"))
		helpers.assert_eq(type(Engine.end_beats_auto), "function")
	end)
end)

helpers.describe("hotstring choice catalogue: what it logs", function()
	helpers.it("says once, under its own name, that the catalogue is published", function()
		helpers.with_fresh_modules({ NAME, "core.logger.engine.logger" }, function()
			local lines = {}
			package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
				return function(tag, message) lines[#lines + 1] = { level, tag, message } end
			end })
			require(NAME).publish(lookup)
			helpers.assert_eq(lines, { { "success", "hotstrings.engine.matcher.choice_catalogue",
				"Hotstring choice catalogue published." } })
		end)
	end)
end)
