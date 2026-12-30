--- tests/unit/metrics/engine/storage/test_export_answers.lua

--- ==============================================================================
--- MODULE: Metrics Export Answers
--- DESCRIPTION:
--- What the export module answers before and after its start: the category an
--- application is filed under, the cache revision the dashboards key on, and
--- what it says when the shared metrics folder cannot be inspected.
--- ==============================================================================

local helpers = require("tests.helpers")

local CATEGORIES = { "productivity", "social-networking", "games", "entertainment", "utilities",
	"education", "finance", "business", "graphics-design", "photography", "video", "music", "medical",
	"healthcare-fitness", "lifestyle", "news", "weather", "sports", "travel", "navigation", "reference",
	"developer-tools" }

local SLOTS = { "metrics.engine.reader.export", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"platform.focus.running_application", "core.fs.adapters.file_system" }

--- Runs a body over a fresh export module.
--- @param body function Receives the module and the warnings it logs.
local function with_export(body)
	helpers.with_fresh_modules(SLOTS, function()
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, message) warnings[#warnings + 1] = message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["platform.focus.running_application"] = { by_name = function(name)
			return { path = function() return "/Applications/" .. name end }
		end }
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function()
			error("refused")
		end }
		body(helpers.load_with_stubs("metrics.engine.reader.export", {
			application = { infoForBundlePath = function(path)
				return { LSApplicationCategoryType = "public.app-category." .. path:match("[^/]+$") }
			end },
			fs = { attributes = function() return nil end },
		}), warnings)
	end)
end

--- Starts the module over a database holding one revision row.
local function start(export, rows)
	export.init({ paths = { sqlite_path = "/virtual/db.sqlite", metrics_dir = "/virtual/metrics/" },
		device_id = "0123456789abcdef", get_db = function()
			return { nrows = function()
				local index = 0
				return function() index = index + 1; return rows[index] end
			end }
		end })
end

helpers.describe("metrics export: application categories", function()
	helpers.it("names each macOS category with its own label", function()
		with_export(function(export)
			local seen = {}
			for _, category in ipairs(CATEGORIES) do
				local label = export.get_native_app_category(category)
				helpers.assert_true(label ~= "", category .. " has no label")
				helpers.assert_nil(seen[label], category .. " shares a label")
				seen[label] = true
			end
		end)
	end)
end)

helpers.describe("metrics export: before and after its start", function()
	helpers.it("has nothing to synchronize before the start", function()
		with_export(function(export)
			helpers.assert_eq(export.sync_foreign_data_sql(), {})
		end)
	end)

	helpers.it("answers the revision the cache holds, and says a second start is ignored", function()
		with_export(function(export, warnings)
			start(export, { { value = "7" } })
			helpers.assert_eq(export.get_db_rev(), 7)
			start(export, {})
			helpers.assert_eq(export.get_db_rev(), 7)
			helpers.assert_eq(#warnings, 1)
		end)
	end)

	helpers.it("says why it synchronized nothing when the folder cannot be inspected", function()
		with_export(function(export)
			start(export, {})
			local devices, reason = export.sync_foreign_data_sql()
			helpers.assert_nil(devices)
			helpers.assert_true(reason:find("cannot be inspected", 1, true) ~= nil, reason)
		end)
	end)
end)
