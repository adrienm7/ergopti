--- _shared/tests/lua/settings_migration/migrate_admission/fixture.lua

--- ==============================================================================
--- MODULE: Migration Admission Fixture
--- DESCRIPTION:
--- The files, registries, boots and native adapter doubles every section of the
--- migration admission contract shares.
--- ==============================================================================

local ADAPTER = "core.fs.adapters.file_system"
local WRITER = "core.text.engine.toml_codec.writer"
local ENGINE = "settings.engine.migration.migrate"
local STAMP = "20990101-000000"
local UNAVAILABLE = "native configuration initializer is unavailable"
local real_adapter = require(ADAPTER)

local OLD = "[_meta]\nschema_version = 2\n\n[a]\nold = 1\n"
local CURRENT = "[_meta]\nschema_version = 3\n\n[a]\nnew = 1\n"
local NEWER = "[_meta]\nschema_version = 4\n"
local UNSTAMPED = "[a]\nnew = 1\n"

local function read_bytes(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local content = file:read("*a")
	file:close()
	return content
end
local function write_bytes(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

--- Runs body with a field of a table replaced, then puts the field back.
local function with_field(owner, name, value, body)
	local original = rawget(owner, name)
	rawset(owner, name, value)
	local ok, detail = pcall(body)
	rawset(owner, name, original)
	if not ok then error(detail, 0) end
end

local function quiet() end
local function ok_source(content) return { status = "ok", content = content } end

-- The methods a native adapter issues, in the order it issues them.
local METHODS = { "read_with_status", "write_if_unchanged", "write_if_unchanged_admitted", "remove_if_unchanged",
	"remove_if_unchanged_admitted", "remove_exact", "delete" }

--- Boots while the rename that publishes the file runs through a wrapper.
--- @param boot function The fixture's boot.
--- @return function boot_renaming
local function renaming_boot(boot)
	return function(path, wrapper)
		local rename, result = os.rename, nil
		with_field(os, "rename", function(from, to)
			if to == path then return wrapper(rename, from, to) end
			return rename(from, to)
		end, function() result = boot(path) end)
		return result
	end
end

--- Builds the fixture of one driver.
--- @param helpers table Driver test API.
--- @param driver string « hs » or « linux ».
--- @return table fixture
return function(helpers, driver)
	local Engine = require("settings.engine.migration.migrate")
	local Writer = require("core.text.engine.toml_codec.writer")
	local TomlCodec = require("core.text.engine.toml_codec")
	local SourceOpen = require("core.text.engine.toml_codec.source_open")
	local ScratchPath = require("tests.lua.core.scratch_path")

	local real_adapter = require(ADAPTER)

	--- A registry of the steps 2 to 3; `squashed` leaves out the one before.
	local function registry_of(squashed)
		local function step(from, ops)
			return { from = from, to = from + 1, drivers = { "hs", "linux" }, reason = "Contract.", ops = ops }
		end
		local steps = { v2_to_v3 = step(2, { { op = "rename", section = "a", key = "old", to_key = "new" } }) }
		if not squashed then steps.v1_to_v2 = step(1, {}) end
		return assert(Engine.validate_registry({ steps = steps,
			registry = { current_version = 3, unstamped_version = 1, oldest_version = squashed and 2 or 1 } }))
	end

	--- Runs body with a real file holding content, and removes what it left.
	local function with_file(content, body)
		local path = ScratchPath.new("migrate_admission", ".toml")
		if content then write_bytes(path, content) end
		local ok, detail = pcall(body, path)
		os.remove(path)
		os.remove(Engine.backup_path(path, 3, STAMP))
		if not ok then error(detail, 0) end
	end

	--- Boots a path; changes replace or add options.
	local function boot(path, changes)
		local options = { path = path, driver = driver, registry = registry_of(), stamp = STAMP,
			logger = { start = quiet, success = quiet, error = quiet } }
		for name, value in pairs(changes or {}) do options[name] = value end
		return Engine.run(options)
	end
	local function refused(result, detail)
		helpers.assert_eq(result.detail, detail)
		helpers.assert_eq(result.status, "failed")
		helpers.assert_eq(result.read_only, true)
	end

	local _, capture, read_check = Engine.writer_admission_factory()

	--- An adapter loaded under the driver adapter's own source name.
	--- @return table owner Its methods log their call; `slots` is what it issues.
	--- @return table slots
	--- @return table calls
	local function native_owner(source)
		local slots, calls = {}, {}
		local build = assert((loadstring or load)([[
			local names, slots, calls = ...
			local owner = {}
			for _, name in ipairs(names) do
				owner[name] = function(path) calls[#calls + 1] = { name, path }; return nil, "absent" end
			end
			function owner.configuration_ports()
				if slots.raise then error("no ports") end
				return (table.unpack or unpack)(slots, 1, 8)
			end
			return owner
		]], source or debug.getinfo(rawget(real_adapter, "configuration_ports"), "S").source))
		local owner = build(METHODS, slots, calls)
		slots[1] = owner
		for index, name in ipairs(METHODS) do slots[index + 1] = owner[name] end
		return owner, slots, calls
	end

	return { helpers = helpers, driver = driver, Engine = Engine, Writer = Writer, TomlCodec = TomlCodec,
		SourceOpen = SourceOpen, ADAPTER = ADAPTER, WRITER = WRITER, ENGINE = ENGINE, STAMP = STAMP,
		UNAVAILABLE = UNAVAILABLE, real_adapter = real_adapter, OLD = OLD, CURRENT = CURRENT, NEWER = NEWER,
		UNSTAMPED = UNSTAMPED, METHODS = METHODS, registry_of = registry_of, read_bytes = read_bytes,
		write_bytes = write_bytes, with_file = with_file, with_field = with_field, quiet = quiet, boot = boot,
		boot_renaming = renaming_boot(boot), refused = refused, capture = capture, read_check = read_check,
		ok_source = ok_source, native_owner = native_owner }
end
