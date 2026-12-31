--- tests/unit/metrics/engine/reader/test_export_app_categories.lua

--- ==============================================================================
--- MODULE: The Category An Application Is Filed Under (macOS)
--- DESCRIPTION:
--- macOS names a category in English; the dashboard groups the user's time under
--- the translated name. A category macOS knows but this list misses shows an
--- English word in the middle of a translated page. The answer is asked for at
--- every ingest, so it must stay the same and cost one reading.
--- ==============================================================================

local helpers = require("tests.helpers")

local GENERAL = "metrics_apps.general_category"
-- LSApplicationCategoryType values and the label each one is shown under
local LABELS = {
	["productivity"] = "productivity", ["social-networking"] = "social", ["games"] = "games",
	["entertainment"] = "entertainment", ["utilities"] = "utility", ["education"] = "education",
	["finance"] = "finance", ["business"] = "business", ["graphics-design"] = "graphics_design",
	["photography"] = "photography", ["video"] = "video", ["music"] = "music", ["medical"] = "medical",
	["lifestyle"] = "lifestyle", ["news"] = "news", ["weather"] = "weather", ["sports"] = "sports",
	["travel"] = "travel", ["navigation"] = "navigation", ["reference"] = "reference",
	["developer-tools"] = "development", ["healthcare-fitness"] = "health",
}

--- @param category string|nil The category the only application declares.
--- @param path string|nil Where its bundle is.
--- @param body function fn(export, seen); seen = { lookups, readings, lines }
local function with_app(category, path, body)
	helpers.with_fresh_modules({ "metrics.engine.reader.export", "platform.focus.running_application",
		"core.i18n.engine.i18n", "core.logger.engine.logger" }, function()
		local seen = { lookups = 0, readings = 0, lines = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "warn", "error" }) do
			logger[level] = function(_, message) seen.lines[#seen.lines + 1] = level .. " " .. message end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["platform.focus.running_application"] = { by_name = function()
			seen.lookups = seen.lookups + 1
			return { path = function() return path end }
		end }
		body(helpers.load_with_stubs("metrics.engine.reader.export", { application = { infoForBundlePath = function()
			seen.readings = seen.readings + 1
			return { LSApplicationCategoryType = category }
		end } }), seen)
	end)
end

helpers.describe("the category of an application", function()
	helpers.it("is the translated name of each category the page can translate, read once", function()
		for category, label in pairs(LABELS) do
			with_app("public.app-category." .. category, "/Applications/A.app", function(export, seen)
				for _ = 1, 2 do
					helpers.assert_eq(export.get_native_app_category("A"), "app_category." .. label)
				end
				helpers.assert_eq({ seen.lookups, seen.readings }, { 1, 1 })
			end)
		end
	end)

	helpers.it("is Games for each kind of game, and its own words for a type nobody lists", function()
		for category, name in pairs({ ["role-playing-games"] = "app_category.games", ["word-games"] = "app_category.games",
			["unknown"] = "app_category.general", ["food-and-drink"] = "Food and drink" }) do
			with_app("public.app-category." .. category, "/Applications/A.app", function(export)
				helpers.assert_eq(export.get_native_app_category("A"), name)
			end)
		end
	end)

	helpers.it("does not change from one ingest to the next when its name is cut", function()
		with_app("public.app-category.", "/Applications/A.app", function(export)
			helpers.assert_eq(export.get_native_app_category("A"), export.get_native_app_category("A"))
		end)
	end)

	helpers.it("is the general one, without a search, for an application without a name", function()
		with_app("public.app-category.games", "/Applications/A.app", function(export, seen)
			for _, name in ipairs({ "", 7, false }) do helpers.assert_eq(export.get_native_app_category(name), GENERAL) end
			helpers.assert_eq(export.get_native_app_category(nil), GENERAL)
			helpers.assert_eq(seen.lookups, 0)
		end)
	end)

	helpers.it("is the general one for an application whose bundle has no path", function()
		with_app("public.app-category.games", nil, function(export, seen)
			helpers.assert_eq(export.get_native_app_category("A"), GENERAL)
			helpers.assert_eq(seen.readings, 0)
		end)
	end)
end)

helpers.describe("the start of the metrics export", function()
	helpers.it("is reported from its beginning to its end", function()
		with_app(nil, nil, function(export, seen)
			export.init({ paths = {}, device_id = "mine", get_db = function() end })
			helpers.assert_eq(seen.lines, { "start Initializing…", "success Initialized." })
		end)
	end)

	helpers.it("says that it was given nothing to work with", function()
		with_app(nil, nil, function(export, seen)
			export.init({})
			helpers.assert_eq(#seen.lines, 2)
			helpers.assert_true(seen.lines[2]:find("^error .*invalid deps") ~= nil, seen.lines[2])
		end)
	end)
end)
