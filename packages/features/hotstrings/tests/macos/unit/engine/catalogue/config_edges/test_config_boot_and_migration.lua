--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_boot_and_migration.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Shared Defaults And Migration Verdicts
--- DESCRIPTION:
--- Loading stops on shared defaults that cannot be read, and an override source
--- whose migration does not prove what it did is never taken as committed.
--- ==============================================================================

local helpers = require("tests.helpers")

local eq = helpers.assert_eq
local NAME = "hotstrings.engine.catalogue.config"
local MIGRATION = "hotstrings.engine.catalogue.common_autocorrection_migration"

--- Loads the module over a reader answering `answer` for the shared defaults.
local function load_over_defaults(answer)
	local result
	helpers.with_fresh_modules({ NAME, "core.text.engine.toml.reader" }, function()
		local real = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({ parse = function(path, ...)
			if path:find("catalogue/defaults.toml", 1, true) then return answer() end
			return real.parse(path, ...)
		end }, { __index = real })
		result = { pcall(require, NAME) }
	end)
	eq(result[1], false)
	return tostring(result[2])
end

helpers.describe("hotstrings config: unreadable shared defaults", function()
	helpers.it("stops the load on a read that did not commit", function()
		helpers.assert_contains(load_over_defaults(function() return { sections = {} }, false end),
			"defaults.toml read did not commit: ")
	end)

	helpers.it("stops the load on a file without sections", function()
		helpers.assert_contains(load_over_defaults(function() return {}, true end),
			"defaults.toml not readable: ")
	end)
end)

--- Starts the configuration over a migration that answers `verdict`.
local function with_migration(verdict, body, delay_transaction)
	helpers.with_fresh_modules({ NAME, MIGRATION, "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		package.loaded[MIGRATION] = { POLICY_PATH = "hotstrings/data/catalogue/defaults.toml",
			run = type(verdict) == "function" and verdict or function() return verdict end }
		local config = require(NAME)
		local initialized = config.init({ override_path = "/nowhere/overrides.toml",
			toml_resolver = function() return nil end,
			delay_transaction = delay_transaction and function(...) return delay_transaction(config, ...) end })
		body(config, initialized, errors)
	end)
end

helpers.describe("hotstrings config: what a migration verdict admits", function()
	helpers.it("refuses a status it does not know, even with content", function()
		with_migration({ status = "partial", content = "[rolls]\npriority = 1\n" }, function(config, initialized, errors)
			eq(initialized, false)
			eq(errors, { "Initialization degraded: override source is unreadable and writes are blocked." })
			eq(config.scope_snapshot(), nil)
		end)
	end)

	helpers.it("names why a migration that raised read nothing", function()
		with_migration(function() error("disk gone", 0) end, function(config, initialized, errors)
			eq(initialized, false)
			eq(errors, { "Override source read did not commit: disk gone.",
				"Initialization degraded: override source is unreadable and writes are blocked." })
			eq(config.scope_snapshot(), nil)
		end)
	end)

	helpers.it("refuses a committed status without its content", function()
		with_migration({ status = "current" }, function(config, initialized, errors)
			eq(initialized, false)
			eq(errors[1], "Override source returned an invalid read status: current.")
			eq(config.scope_snapshot(), nil)
		end)
	end)

	helpers.it("keeps common activation closed when the delay owner refuses the start", function()
		-- The owner reloads the source while it is asked, then refuses it all the same.
		local asked = 0
		with_migration({ status = "current", content = "", common_admitted = true }, function(config, initialized)
			eq(initialized, false)
			eq(asked, 2)
			eq(config.common_autocorrection_admitted(), false)
			eq(config.set_override("rolls", nil, "color", "#111111"), false, "and nothing is written")
		end, function(config, _, publish)
			asked = asked + 1
			if asked == 2 then return publish() end
			eq(config.reload(), true)
			return false
		end)
	end)

	helpers.it("keeps common activation closed when the migration says so", function()
		with_migration({ status = "current", content = "", common_admitted = false }, function(config, initialized)
			eq(initialized, true)
			eq(config.common_autocorrection_admitted(), false)
		end)
	end)
end)
