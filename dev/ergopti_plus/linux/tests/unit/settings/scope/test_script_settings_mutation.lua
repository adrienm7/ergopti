--- tests/unit/settings/scope/test_script_settings_mutation.lua

--- ==============================================================================
--- MODULE: Script Settings Details
--- DESCRIPTION:
--- The log level's reading, its one-run override, the refusals of a menu
--- change with their log lines, and the native field the scope transaction
--- borrows, over a logger whose threshold and setter the scenario controls.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local TAG = "settings.engine.scope.script_settings"
local KEY = "script.log_level"
local ENUM = { "DEBUG", "TRACE", "DONE", "INFO", "START", "SUCCESS", "WARNING", "ERROR" }
local THRESHOLDS = { debug = 10, trace = 10, done = 10, info = 20, start = 20, success = 20, warn = 30, error = 40 }

--- Runs body with a fresh owner over a controlled logger, store and manifest.
--- @param options table stored value, entry (declaration), retry and edit answers.
--- @param body function Receives (module, logger, journal).
local function with_settings(options, body)
	local logger, journal = Doubles.logger(), { finds = 0, edits = {}, retries = {} }
	local level = options.level or 5
	logger.level_of = function(variant) return THRESHOLDS[variant] end
	logger.get_level = function() return level end
	logger.set_level = function(value)
		level = value
		return logger.setter_answer
	end
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.logger.engine"] = logger,
		["core.fs.adapters.storage"] = { get = function(key, fallback)
			if key == KEY and options.stored ~= nil then return options.stored end
			return fallback
		end },
		["menu.engine.manifest_reader"] = { find_entry_by_path = function(path)
			journal.finds = journal.finds + 1
			if path ~= KEY then return nil end
			if options.entry ~= nil then return options.entry end
			return { default = "INFO", enum_values = ENUM }
		end },
		["settings.engine.scope.script_scope"] = {
			retry_edit = function(key)
				journal.retries[#journal.retries + 1] = key
				return options.retry ~= false
			end,
			edit_setting = function(key, value)
				journal.edits[#journal.edits + 1] = { key, value }
				return options.edit ~= false
			end,
		},
		[TAG] = false,
	}, function() body(require(TAG), logger, journal) end)
end

--- A transaction token without debt.
--- @return table token
local function token() return { pending = function() return false end } end

helpers.describe("script settings details: reading", function()
	helpers.it("reads the declared default, a stored level and its case variant", function()
		with_settings({}, function(Settings, logger, journal)
			helpers.assert_eq({ Settings.get(), Settings.get(), Settings.current() }, { "INFO", "INFO", "INFO" })
			helpers.assert_eq(logger.lines, {}, "an absent choice is not a refusal")
			helpers.assert_eq(journal.finds, 1, "the declaration is read once")
		end)
		with_settings({ stored = "warning" }, function(Settings) helpers.assert_eq(Settings.get(), "WARNING") end)
	end)

	helpers.it("says which stored level it could not use", function()
		with_settings({ stored = "LOUD" }, function(Settings, logger)
			helpers.assert_eq(Settings.get(), "INFO")
			helpers.assert_eq(logger.lines, { "warn " .. TAG .. ": Stored log level 'LOUD' is invalid — using the shipped default." })
		end)
	end)

	helpers.it("fails on a declaration it cannot read", function()
		for _, entry in ipairs({ false, { enum_values = ENUM }, { default = "INFO" }, { default = 20, enum_values = ENUM } }) do
			with_settings({ entry = entry }, function(Settings)
				helpers.assert_eq(Doubles.refusal(Settings.get), "[script_settings] invalid manifest declaration for 'script.log_level'.")
			end)
		end
		with_settings({ entry = { default = "LOUD", enum_values = ENUM } }, function(Settings)
			helpers.assert_eq(Doubles.refusal(Settings.get), "[script_settings] manifest default is not one of its enum values.")
		end)
	end)
end)

helpers.describe("script settings details: applying", function()
	helpers.it("applies the stored level, or the override of one run", function()
		with_settings({ stored = "ERROR" }, function(Settings, logger)
			helpers.assert_eq(Settings.apply(), true)
			helpers.assert_eq({ logger.get_level(), Settings.current() }, { 40, "ERROR" })
			helpers.assert_eq(Settings.apply("trace"), true)
			helpers.assert_eq({ logger.get_level(), Settings.current(), Settings.get() }, { 10, "TRACE", "ERROR" })
		end)
	end)

	helpers.it("refuses an unknown override and keeps the level", function()
		with_settings({}, function(Settings, logger)
			helpers.assert_eq(Settings.apply("LOUD"), false)
			helpers.assert_eq(logger.get_level(), 5)
			helpers.assert_eq(logger.lines, { "error " .. TAG .. ": Cannot apply invalid log level 'LOUD'." })
		end)
	end)

	helpers.it("refuses while a transaction holds the field", function()
		with_settings({}, function(Settings, logger, journal)
			local owner = token()
			helpers.assert_eq(Settings.scope_acquire(owner), true)
			helpers.assert_eq({ Settings.apply("ERROR"), Settings.set("ERROR") }, { false, false })
			helpers.assert_eq({ logger.get_level(), logger.lines, journal.edits }, { 5, {}, {} })
			helpers.assert_eq(Settings.scope_release(owner), true)
			helpers.assert_eq(Settings.apply("ERROR"), true)
		end)
	end)
end)

helpers.describe("script settings details: a menu change", function()
	helpers.it("hands the canonical level to the row's owner", function()
		with_settings({}, function(Settings, logger, journal)
			helpers.assert_eq(Settings.set("done"), true)
			helpers.assert_eq(journal.retries, { KEY })
			helpers.assert_eq(journal.edits, { { KEY, "DONE" } })
			helpers.assert_eq({ logger.get_level(), logger.lines }, { 5, {} }, "the owner publishes the level, not this setter")
		end)
	end)

	helpers.it("stops at an unsettled earlier edit", function()
		with_settings({ retry = false }, function(Settings, logger, journal)
			helpers.assert_eq(Settings.set("DEBUG"), false)
			helpers.assert_eq({ journal.edits, logger.lines }, { {}, {} })
		end)
	end)

	helpers.it("names an undeclared level and a refused write", function()
		with_settings({ edit = false }, function(Settings, logger, journal)
			helpers.assert_eq(Settings.set("LOUD"), false)
			helpers.assert_eq(journal.edits, {})
			helpers.assert_eq(Settings.set("debug"), false)
			helpers.assert_eq(logger.lines, { "error " .. TAG .. ": Refusing invalid log level 'LOUD'.",
				"error " .. TAG .. ": Log level 'DEBUG' could not be persisted — active state is unchanged." })
		end)
	end)
end)

helpers.describe("script settings details: the borrowed field", function()
	helpers.it("publishes a level and puts the exact earlier state back", function()
		with_settings({}, function(Settings, logger)
			Settings.apply("WARNING")
			local owner = token()
			assert(Settings.scope_acquire(owner))
			local receipt = assert(Settings.scope_capture(owner))
			helpers.assert_eq(Settings.scope_apply(owner, receipt, "ERROR"), true)
			helpers.assert_eq({ logger.get_level(), Settings.current() }, { 40, "ERROR" })
			helpers.assert_eq(Settings.scope_restore(owner, receipt), true)
			helpers.assert_eq({ logger.get_level(), Settings.current() }, { 30, "WARNING" })
		end)
	end)

	helpers.it("refuses a level spelled otherwise", function()
		with_settings({}, function(Settings, logger)
			local owner = token()
			assert(Settings.scope_acquire(owner))
			helpers.assert_eq(Settings.scope_apply(owner, assert(Settings.scope_capture(owner)), "error"), false)
			helpers.assert_eq(logger.get_level(), 5)
		end)
	end)

	helpers.it("does not acknowledge a level the logger refused, even when it moved", function()
		with_settings({}, function(Settings, logger)
			local owner = token()
			assert(Settings.scope_acquire(owner))
			local receipt = assert(Settings.scope_capture(owner))
			logger.setter_answer = false
			helpers.assert_eq(Settings.scope_apply(owner, receipt, "ERROR"), false)
			logger.setter_answer = nil
			helpers.assert_eq(Settings.scope_restore(owner, receipt), true)
			helpers.assert_eq(logger.get_level(), 5)
		end)
	end)

	helpers.it("refuses a level changed behind the transaction or a replaced setter or getter", function()
		for _, disturb in ipairs({
			function(logger) logger.set_level(25) end,
			function(logger) local set = logger.set_level; logger.set_level = function(value) return set(value) end end,
			function(logger) local get = logger.get_level; logger.get_level = function() return get() end end,
		}) do
			with_settings({}, function(Settings, logger)
				local owner = token()
				assert(Settings.scope_acquire(owner))
				local receipt = assert(Settings.scope_capture(owner))
				disturb(logger)
				helpers.assert_eq(Settings.scope_apply(owner, receipt, "ERROR"), false)
			end)
		end
	end)

	helpers.it("lends nothing once either logger module was replaced", function()
		for _, name in ipairs({ "core.logger.engine.shim", "core.logger.engine" }) do
			with_settings({}, function(Settings)
				package.loaded[name] = Doubles.logger()
				helpers.assert_eq(Settings.scope_acquire(token()), false, name)
			end)
		end
	end)
end)
