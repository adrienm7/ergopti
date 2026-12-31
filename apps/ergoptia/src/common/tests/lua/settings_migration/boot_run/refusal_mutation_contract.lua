--- common/tests/lua/settings_migration/boot_run/refusal_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Boot Run Refusal Contract
--- DESCRIPTION:
--- The exact result and log line of every file a run refuses.
--- ==============================================================================

local Fixture = require("tests.lua.settings_migration.boot_run.fixture")
local Engine = require("settings.engine.migration.migrate")
local Writer = require("core.text.engine.toml_codec.writer")

local STAMP = Fixture.STAMP
local SOURCE = Fixture.SOURCE
local OPS = Fixture.OPS
local registry_of = Fixture.registry_of
local new_path = Fixture.new_path
local sandbox = Fixture.sandbox
local run = Fixture.run





-- ====================================
-- ====================================
-- ======= 1/ A File It Refuses =======
-- ====================================
-- ====================================

local function unreadable_version_cases(helpers)
	helpers.it("names both versions of a newer file", function()
		local box = sandbox(new_path(), "[_meta]\nschema_version = 7\n")
		Fixture.assert_refused(helpers, box, run(box), "newer", "canonical schema v7 is newer than this build's v2")
		helpers.assert_eq(box.calls, { { "read", box.path } })
	end)

	helpers.it("refuses a stamp or a [_meta] that is no version", function()
		for _, stamp in ipairs({ "0", "\"1\"", "1.5", "false" }) do
			local box = sandbox(new_path(), "[_meta]\nschema_version = " .. stamp .. "\n")
			Fixture.assert_refused(helpers, box, run(box), "invalid", "canonical schema version is invalid")
		end
		for _, meta in ipairs({ "_meta = 5\n", "[[_meta]]\nschema_version = 2\n", "_meta = []\n" }) do
			local box = sandbox(new_path(), meta)
			Fixture.assert_refused(helpers, box, run(box), "invalid", "canonical _meta must be a non-array table")
		end
	end)

	helpers.it("takes no version stamp from the table after a damaged value", function()
		-- A damaged value ends with its line, so the stamp below stands in [b].
		local box = sandbox(new_path(), "[_meta]\nx = a[\n[b]\n]\nschema_version = 0\n")
		helpers.assert_eq(run(box).status, "migrated")
		helpers.assert_eq(box.files[box.path], "[_meta]\nx = a[\nschema_version = 2\n[b]\n]\nschema_version = 0\n")
	end)

	helpers.it("still refuses a plan that calls the stamp invalid without saying more", function()
		-- Both readers agree on every text today: only a plan that parts from them comes here.
		local plan = Engine.plan
		Engine.plan = function() return { outcome = "invalid", version = 1, detail = nil } end
		local box = sandbox(new_path(), "[_meta]\nschema_version = 1\n")
		local ran, refused = pcall(Fixture.assert_refused, helpers, box, run(box), "invalid",
			"[_meta] schema_version is not a positive integer", { from = 1 })
		Engine.plan = plan
		if not ran then error(refused, 0) end
	end)

	helpers.it("refuses an old stamp the chain no longer reaches", function()
		local squashed = registry_of(OPS, { current_version = 4, unstamped_version = 1, oldest_version = 3 })
		local box = sandbox(new_path(), "[_meta]\nschema_version = 2\n")
		Fixture.assert_refused(helpers, box, run(box, { registry = squashed }), "unsupported",
			"no migration path from schema v2: the oldest this build migrates is v3", { from = 2, to = 4 })
	end)

	helpers.it("refuses an old stamp written where the steps cannot rewrite it", function()
		local steps = { v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.", ops = {} },
			v2_to_v3 = { from = 2, to = 3, drivers = { "hs" }, reason = "Contract.", ops = {} } }
		local registry = assert(Engine.validate_registry({ registry = { current_version = 3, unstamped_version = 1 }, steps = steps }))
		local box = sandbox(new_path(), "_meta = { schema_version = 2 }\n")
		Fixture.assert_refused(helpers, box, run(box, { registry = registry }), "unsupported",
			"legacy metadata is not addressable by this migration owner", { to = 3 })
	end)

	helpers.it("refuses a file without a stamp while the current schema is the unstamped one", function()
		local only = assert(Engine.validate_registry({ registry = { current_version = 1, unstamped_version = 1 } }))
		local box = sandbox(new_path(), "[a]\nold = 1\n")
		Fixture.assert_refused(helpers, box, run(box, { registry = only }), "invalid", "canonical schema metadata is not current", { to = 1 })
	end)
end

local function named_reason_cases(helpers)
	helpers.it("gives the reason a file cannot be read or decoded", function()
		local function reading(read, detail)
			local box = sandbox(new_path(), SOURCE)
			Fixture.assert_refused(helpers, box, run(box, { read = read }), "failed", detail)
		end
		reading(function() return nil, "error", "disk gone" end, "the file could not be read (disk gone)")
		reading(function() return nil, "error" end, "the file could not be read (error)")
		reading(function() return nil, "ok" end, "the file could not be read (ok)")
		reading(function() error("reader gone", 0) end, "reading the file raised: reader gone")
		reading(function() return "[a\n", "ok" end, "source is not valid canonical TOML")
	end)

	helpers.it("gives the refusal of an op in its own words, and the failure of a plan", function()
		local box = sandbox(new_path(), "[_meta]\nschema_version = 1\n[a]\nold_x = 1\nnew_x = 2\n")
		local prefix = registry_of({ { op = "rename_prefix", section = "a", prefix = "old_", to_prefix = "new_" } })
		Fixture.assert_refused(helpers, box, run(box, { registry = prefix }), "invalid",
			"Prefix rename refused: [a] old_x would land on the occupied new_x", { from = 1 })
		box = sandbox(new_path(), "[_meta]\nschema_version = 1\n[a]\n\"quoted\" = 1\nk = 1\n")
		local move = registry_of({ { op = "move_section", section = "a", to_section = "m" } })
		Fixture.assert_refused(helpers, box, run(box, { registry = move }), "failed",
			"section [a] holds entries the migration cannot rewrite", { from = 1 })
		helpers.assert_eq(box.calls, { { "read", box.path } })
	end)
end

local function effect_failure_cases(helpers)
	helpers.it("stops at a backup it cannot make or read back, before it publishes", function()
		local function failing(changes, detail)
			local box = sandbox(new_path(), SOURCE)
			local backup = "/virtual/run" .. Fixture.count .. "/config.pre-v2-" .. STAMP .. ".toml"
			local result = run(box, changes(box, backup))
			Fixture.assert_refused(helpers, box, result, "failed", detail:format(backup), { from = 1, backup = backup })
			helpers.assert_eq(box.files[box.path], SOURCE)
			for _, call in ipairs(box.calls) do helpers.assert_true(call[1] ~= "publish", "nothing is published") end
		end
		failing(function() return { create_backup = function() return false, "disk full" end } end,
			"the backup '%s' could not be created: disk full")
		failing(function() return { create_backup = function() return "yes", "no receipt" end } end,
			"the backup '%s' could not be created: no receipt")
		failing(function() return { create_backup = function() error("gone", 0) end } end,
			"the backup '%s' could not be created: gone")
		local altered = "the backup '%s' does not hold the exact bytes"
		failing(function(box, backup)
			local read = box.options.read
			return { read = function(target) if target == backup then return "other", "ok" end return read(target) end }
		end, altered)
		failing(function(box, backup)
			local read = box.options.read
			return { read = function(target) if target == backup then return SOURCE, "error" end return read(target) end }
		end, altered)
		failing(function(box, backup)
			local read = box.options.read
			return { read = function(target) if target == backup then error("gone", 0) end return read(target) end }
		end, altered)
	end)

	helpers.it("reports a publication that did not happen", function()
		for detail, publish in pairs({
			["publication failed: locked"] = function() return false, "locked" end,
			["publication failed: no receipt"] = function() return 1, "no receipt" end,
			["publication failed: gone"] = function() error("gone", 0) end,
		}) do
			local box = sandbox(new_path(), SOURCE)
			local result = run(box, { publish = publish })
			Fixture.assert_refused(helpers, box, result, "failed", detail, { from = 1, backup = result.backup })
			helpers.assert_eq(box.files[box.path], SOURCE)
			helpers.assert_eq(box.files[result.backup], SOURCE)
		end
	end)
end

local function session_cases(helpers)
	helpers.it("keeps the first cause and the refusal for the whole session", function()
		local box = sandbox(new_path(), "[_meta]\nschema_version = 7\n")
		run(box)
		box.files[box.path] = "[a\n"
		run(box)
		helpers.assert_eq(Engine.read_only_status(box.path), "newer")
		helpers.assert_eq(Engine.read_only_reason(box.path), "source is not valid canonical TOML")
		box.files[box.path] = "[_meta]\nschema_version = 2\n"
		helpers.assert_eq(run(box), { status = "failed", read_only = true, from = 2, to = 2,
			detail = "this destination remains refused for the session" })
		helpers.assert_eq(Engine.read_only_status(box.path), "newer")
	end)

	helpers.it("names the cause under any separator spelling, and only while it refused", function()
		local box = sandbox(new_path(), "[_meta]\nschema_version = 7\n")
		run(box)
		helpers.assert_eq(Engine.read_only_status(box.path:gsub("/", "//")), "newer")
		helpers.assert_eq(Engine.read_only_status((box.path:gsub("/", "\\"))), "newer")
		for _, path in ipairs({ "", 5, "/virtual/none/config.toml" }) do helpers.assert_nil(Engine.read_only_status(path)) end
		-- Another owner's refusal has no migration status.
		local other = new_path()
		Writer.refuse_writes(other, "held elsewhere")
		helpers.assert_nil(Engine.read_only_status(other))
		helpers.assert_eq(Engine.read_only_reason(other), "held elsewhere")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("migration run: a file it refuses", function()
		unreadable_version_cases(helpers)
		named_reason_cases(helpers)
		effect_failure_cases(helpers)
		session_cases(helpers)
	end)
end
