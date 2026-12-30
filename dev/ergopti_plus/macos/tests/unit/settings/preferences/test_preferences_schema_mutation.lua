--- tests/unit/settings/preferences/test_preferences_schema_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Behind The Configuration Schema
--- DESCRIPTION:
--- Once the boot migration registered config.toml, the preferences owner reads
--- it only through that registration: a file of a newer schema is never taken
--- for settings, whoever asks. Runs over a real file and the real file system,
--- which is the only adapter the registration admits.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local MODULE = "settings.engine.preferences.preferences"

--- Writes exact bytes.
local function put(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

--- Runs a body over a config.toml the boot migration registered.
--- @param body function Receives (preferences, path, content_of, errors).
local function registered(body)
	helpers.with_stub_scope({ MODULE, "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim",
		"gestures.engine.actions" }, function()
		local errors, logger = {}, helpers.make_logger_stub()
		logger.error = function(_, template, ...) errors[#errors + 1] = select("#", ...) > 0 and string.format(template, ...) or template end
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		local preferences = helpers.load_with_stubs(MODULE)
		local Migration = require("settings.engine.migration.migrate")
		local registry = assert(Migration.load_registry(helpers.shared(Migration.REGISTRY_PATH)))
		local function content_of(version, rest) return "[_meta]\nschema_version = " .. version .. "\n" .. rest end
		local current = content_of(registry.current, "[llm]\nenabled = true\n[gestures]\ntap_3 = \"any\"\n")
		Sandbox.with_config(current, function(path)
			local boot = Migration.boot({ path = path, driver = "hs", registry = registry,
				file_adapter = require("core.fs.adapters.file_system") })
			helpers.assert_eq(boot.status, "current")
			body(preferences, path, function(offset, rest) return content_of(registry.current + offset, rest) end, errors, current)
		end)
	end)
end

helpers.describe("preferences behind the configuration schema", function()
	helpers.it("read and save the version this build writes", function()
		registered(function(preferences, path, _, errors, current)
			local values, status = preferences.load(path)
			helpers.assert_eq({ values, status }, { { llm_enabled = true, gesture_actions = { tap_3 = "any" } }, "ok" })
			local view, source = preferences.current_view(path)
			helpers.assert_eq({ view, source }, { values, { status = "ok", content = current } })
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("never take a newer version for settings", function()
		registered(function(preferences, path, content_of, errors)
			preferences.load(path)
			local newer = content_of(1, "[llm]\nenabled = false\n")
			put(path, newer)
			helpers.assert_eq({ preferences.current_view(path) }, { nil, nil, "schema_refused" })
			helpers.assert_eq({ preferences.load(path) }, { {}, "corrupt" })
			helpers.assert_eq(preferences.source_snapshot(path), nil)
			helpers.assert_eq(errors, { "config.toml has unsupported schema metadata; keeping its source untouched." })
			helpers.assert_eq(preferences.save(path, { llm_enabled = true }, {}, {}), false)
			helpers.assert_eq(errors[2], "Cannot classify '" .. path .. "' before saving preferences.")
			helpers.assert_eq(Sandbox.read_bytes(path), newer)
		end)
	end)

	helpers.it("drop a load whose registration was withdrawn while it was read", function()
		registered(function(preferences, path, _, errors)
			preferences.load(path)
			local owner = package.loaded["settings.engine.migration.migrate"]
			local factory = rawget(owner, "writer_admission_factory")
			package.loaded["gestures.engine.actions"] = { is_assignable = function()
				rawset(owner, "writer_admission_factory", nil)
				return true
			end }
			local loaded = { pcall(preferences.load, path) }
			rawset(owner, "writer_admission_factory", factory)
			helpers.assert_eq(loaded, { true, {}, "corrupt" })
			helpers.assert_eq(preferences.source_snapshot(path), nil)
			helpers.assert_eq(errors, { "config.toml reader admission changed during hydration; keeping its source untouched." })
		end)
	end)
end)

helpers.describe("the schema owner preferences load with", function()
	--- Loads preferences while the owner exposes another admission factory.
	local function load_with(replacement)
		local name = "settings.engine.migration.migrate"
		local owner = require(name)
		local factory = rawget(owner, "writer_admission_factory")
		local called = 0
		local ok, detail
		helpers.with_fresh_modules({ MODULE }, function()
			rawset(owner, "writer_admission_factory", replacement(name, function() called = called + 1 end))
			ok, detail = pcall(require, MODULE)
			rawset(owner, "writer_admission_factory", factory)
		end)
		return ok, tostring(detail), called
	end

	helpers.it("must be the shared one, and a stranger is never called", function()
		local ok, detail, called = load_with(function(_, count) return function() count() end end)
		helpers.assert_eq({ ok, called }, { false, 0 })
		helpers.assert_contains(detail, "preference schema owner is not canonical")
	end)

	helpers.it("must be the loaded instance, not a second copy of the same file", function()
		local ok, detail = load_with(function(name)
			local path = assert(package.searchpath(name, package.path))
			return assert(loadfile(path))().writer_admission_factory
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "preference schema origin is invalid")
	end)
end)
