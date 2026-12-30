--- _shared/tests/lua/settings_migration/boot_run/versioning_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Boot Run Versioning Contract
--- DESCRIPTION:
--- The order of reads, backup and publication of a run that versions a file, the
--- registry and context it accepts, and the refusal a raise becomes.
--- ==============================================================================

local Fixture = require("tests.lua.settings_migration.boot_run.fixture")
local Engine = require("settings.engine.migration.migrate")
local Writer = require("core.text.engine.toml_codec.writer")

local STAMP = Fixture.STAMP
local START = Fixture.START
local REFUSED = Fixture.REFUSED
local SOURCE = Fixture.SOURCE
local CANDIDATE = Fixture.CANDIDATE
local OPS = Fixture.OPS
local registry_of = Fixture.registry_of
local new_path = Fixture.new_path
local sandbox = Fixture.sandbox
local run = Fixture.run





-- ========================================
-- ========================================
-- ======= 1/ A File It Can Version =======
-- ========================================
-- ========================================

local function versioning_cases(helpers)
	helpers.it("reads, backs up, checks the copy, then publishes against the bytes it read", function()
		local path = new_path()
		local box = sandbox(path, SOURCE)
		local result = run(box)
		local backup = "/virtual/run" .. Fixture.count .. "/config.pre-v2-" .. STAMP .. ".toml"
		helpers.assert_eq(result, { status = "migrated", read_only = false, from = 1, to = 2, backup = backup,
			content = CANDIDATE, previous = SOURCE, companions = {} })
		helpers.assert_eq(box.calls, { { "read", path }, { "backup", backup, SOURCE }, { "read", backup },
			{ "publish", path, CANDIDATE, { status = "ok", content = SOURCE } } })
		helpers.assert_eq(box.lines, { { "start", "config_migrate", START:format(path) }, { "success", "config_migrate",
			"Migrated '" .. path .. "' from schema v1 to v2; backup at '" .. backup .. "'." } })
		helpers.assert_eq(Writer.create_rows(path), { { section = "_meta", key = "schema_version", value = 2 } })
		helpers.assert_nil(Engine.read_only_reason(path))
		helpers.assert_nil(Engine.read_only_status(path))
	end)

	helpers.it("stamps the backup with the time when it is given none", function()
		local box = sandbox(new_path(), SOURCE)
		box.options.stamp = nil
		local result = run(box)
		helpers.assert_eq(result.status, "migrated")
		local year = result.backup:match("/config%.pre%-v2%-(%d%d%d%d)%d%d%d%d%-%d%d%d%d%d%d%.toml$")
		helpers.assert_true(year ~= nil and tonumber(year) >= 2020, result.backup)
	end)

	helpers.it("has nothing to do for an absent or a current file", function()
		local box = sandbox(new_path(), nil)
		helpers.assert_eq(run(box), { status = "absent", read_only = false, to = 2 })
		helpers.assert_eq(box.calls, { { "read", box.path } })
		helpers.assert_eq(box.lines, { { "start", "config_migrate", START:format(box.path) },
			{ "success", "config_migrate", "No config file at '" .. box.path .. "' yet; nothing to migrate." } })
		helpers.assert_eq(Writer.create_rows(box.path), { { section = "_meta", key = "schema_version", value = 2 } })
		for _, source in ipairs({ "[_meta]\nschema_version = 2\n", "_meta = { schema_version = 2 }\n" }) do
			box = sandbox(new_path(), source)
			helpers.assert_eq(run(box), { status = "current", read_only = false, from = 2, to = 2 })
			helpers.assert_eq(box.calls, { { "read", box.path } })
			helpers.assert_eq(box.lines, { { "start", "config_migrate", START:format(box.path) },
				{ "success", "config_migrate", "'" .. box.path .. "' is at schema v2; nothing to migrate." } })
		end
	end)

	helpers.it("counts a file without a stamp as current once older steps are gone", function()
		local squashed = registry_of(OPS, { current_version = 3, unstamped_version = 1, oldest_version = 2 })
		for _, source in ipairs({ "[a]\nold = 1\n", "[_meta]\nkept = 1\n", "" }) do
			local box = sandbox(new_path(), source)
			helpers.assert_eq(run(box, { registry = squashed }), { status = "current", read_only = false, from = 3, to = 3 })
			helpers.assert_eq(box.files[box.path], source)
		end
		-- With every step present the same file climbs the chain.
		local box = sandbox(new_path(), "[a]\nold = 1\n")
		helpers.assert_eq(run(box).status, "migrated")
		helpers.assert_eq(box.files[box.path], CANDIDATE)
	end)
end

--- A broken line a hand edit left: every reader skips that line alone, whatever
--- brace it holds, so the sections after it keep their own values.
local function broken_line_cases(helpers)
	helpers.it("versions a file with a broken line before a section, and keeps its text", function()
		local source = "[a]\njunk {\n[b]\n}\nc.d = 1\n"
		local box = sandbox(new_path(), source)
		box.options.registry = registry_of({ { op = "set_if_absent", section = "z", key = "k", value = 1 } })
		local result = Engine.boot(box.options)
		helpers.assert_eq(result.status, "migrated", tostring(result.detail))
		helpers.assert_eq(result.read_only, false)
		helpers.assert_true(box.files[box.path]:find(source, 1, true) ~= nil, box.files[box.path])
	end)

	helpers.it("versions a file with a table inside an array of quoted name, and keeps its text", function()
		local source = "[_meta]\nschema_version = 1\n[[\"list\"]]\n[list.item]\nx = 1\n"
		local box = sandbox(new_path(), source)
		helpers.assert_eq(run(box).status, "migrated")
		helpers.assert_eq(box.files[box.path], (source:gsub("schema_version = 1", "schema_version = 2")))
	end)

	helpers.it("takes no version stamp from the section after a broken line", function()
		local box = sandbox(new_path(), "[_meta]\njunk {\n[b]\n}\nschema_version = 7\n")
		helpers.assert_eq(Engine.boot(box.options).status, "migrated")
		helpers.assert_eq(box.files[box.path], "[_meta]\njunk {\nschema_version = 2\n[b]\n}\nschema_version = 7\n")
	end)
end





-- =======================================
-- =======================================
-- ======= 2/ Registry And Context =======
-- =======================================
-- =======================================

local function registry_cases(helpers)
	helpers.it("loads the registry through the driver's loader with the path and adapter it was given", function()
		local box = sandbox(new_path(), SOURCE)
		local asked = {}
		local result = run(box, { registry_path = "/r/registry.toml", registry_loader = function(...)
			asked[#asked + 1] = { ... }
			return registry_of()
		end })
		-- A supplied registry wins over a loader.
		helpers.assert_eq(asked, {})
		helpers.assert_eq(result.status, "migrated")
		box = sandbox(new_path(), SOURCE)
		box.options.registry = nil
		helpers.assert_eq(run(box, { registry_path = "/r/registry.toml", registry_loader = function(...)
			asked[#asked + 1] = { ... }
			return registry_of()
		end }).status, "migrated")
		helpers.assert_eq(#asked, 1)
		helpers.assert_eq(asked[1][1], "/r/registry.toml")
		helpers.assert_true(rawequal(asked[1][2], box.adapter), "the loader reads through the same adapter")
	end)

	helpers.it("reads the registry file itself without a loader", function()
		local box = sandbox(new_path(), SOURCE)
		box.options.registry = nil
		box.files["/r/registry.toml"] = "[registry]\ncurrent_version = 1\nunstamped_version = 1\n"
		helpers.assert_eq(run(box, { registry_path = "/r/registry.toml" }), { status = "current", read_only = false, from = 1, to = 1 })
	end)

	helpers.it("refuses a registry it did not validate", function()
		local function refused(changes, detail)
			local box = sandbox(new_path(), SOURCE)
			box.options.registry = nil
			Fixture.assert_refused(helpers, box, run(box, changes), "failed", detail, { to = false })
			helpers.assert_eq(box.calls, {})
		end
		refused({ registry = { current = 2, unstamped = 1, oldest = 1, steps = {} } }, "registry was not issued by validation")
		refused({ registry_loader = "loader" }, "registry_loader must be a function")
		refused({ registry_loader = false }, "registry_loader must be a function")
		refused({ registry_loader = function() return nil, "no such registry" end }, "no such registry")
		refused({ registry_loader = function() return { current = 2, unstamped = 1, oldest = 1, steps = {} } end }, "failed")
		refused({ registry_path = "" }, "no registry path")
	end)

	helpers.it("refuses when the driver could not build its context", function()
		local box = sandbox(new_path(), SOURCE)
		Fixture.assert_refused(helpers, box, run(box, { context_error = "no catalogue" }), "failed", "no catalogue", { to = false })
	end)

	helpers.it("needs plain options, a path and a known driver, and blames the caller", function()
		local function raises(options, reason)
			local ok, detail = pcall(function()
				local result = Engine.run(options)
				return result
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(detail:match("versioning_mutation_contract%.lua:%d+: " .. reason .. "$") ~= nil, detail)
		end
		local plain = "config_migrate%.run needs a plain options table and a path"
		for _, options in ipairs({ "text", {}, { path = "" }, { path = 5 },
			setmetatable({ path = "/virtual/x", driver = "hs" }, {}) }) do raises(options, plain) end
		raises({ path = "/virtual/x" }, "config_migrate%.run needs a known driver")
		raises({ path = "/virtual/x", driver = "windows" }, "config_migrate%.run needs a known driver")
		for _, path in ipairs({ "/virtual/./x", "/virtual/../x", "../x", "./x", "/virtual/x/.." }) do
			raises({ path = path, driver = "hs" }, "config migration needs a canonical path spelling")
		end
	end)
end





-- ============================================
-- ============================================
-- ======= 3/ A Raise Becomes A Refusal =======
-- ============================================
-- ============================================

local function raise_cases(helpers)
	helpers.it("returns what the run returns", function()
		local box = sandbox(new_path(), SOURCE)
		helpers.assert_eq(Engine.boot(box.options).status, "migrated")
	end)

	helpers.it("refuses later writes and logs what was raised", function()
		local box = sandbox(new_path(), SOURCE)
		box.options.registry = registry_of({ { op = "import_companion", file = "other.toml", section = "s", to_section = "a" } })
		local result = Engine.boot(box.options)
		helpers.assert_eq(result.status, "failed")
		helpers.assert_eq(result.read_only, true)
		local reason = "the migration needs the companion other.toml, which the driver did not hand"
		helpers.assert_true(result.detail:match("^the config migration raised: .*" .. reason) ~= nil, result.detail)
		helpers.assert_true(result.detail:find("stack traceback:", 1, true) ~= nil, "the trace names the defect")
		helpers.assert_eq(Engine.read_only_reason(box.path), result.detail)
		helpers.assert_eq(box.lines[2], { "error", "config_migrate", REFUSED:format(box.path, "failed", result.detail) })
		helpers.assert_eq(#box.lines, 2)
		helpers.assert_eq(box.files[box.path], SOURCE)
	end)

	helpers.it("needs a path, and blames the caller", function()
		for _, options in ipairs({ "text", {}, { path = "" }, { path = 5 } }) do
			local ok, detail = pcall(function()
				local result = Engine.boot(options)
				return result
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(detail:match("versioning_mutation_contract%.lua:%d+: config_migrate%.boot needs a path$") ~= nil, detail)
		end
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("migration run: a file it can version", function()
		versioning_cases(helpers)
		broken_line_cases(helpers)
	end)
	helpers.describe("migration run: its registry and context", function()
		registry_cases(helpers)
	end)
	helpers.describe("migration boot: a raise becomes a refusal", function()
		raise_cases(helpers)
	end)
end
