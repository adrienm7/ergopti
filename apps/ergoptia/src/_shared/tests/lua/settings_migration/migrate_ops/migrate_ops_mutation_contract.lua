--- _shared/tests/lua/settings_migration/migrate_ops/migrate_ops_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Ops Contract
--- DESCRIPTION:
--- What each migration op does to a document, as the exact bytes before and
--- after it, and what it leaves alone: an occupied destination, a value of
--- another type, a table the text cannot address.
--- ==============================================================================

--- Running the ops of a registry.
local function running_vectors(helpers, kit)
	local Engine = require("settings.engine.migration.migrate")
	local registry_of = kit.registry_of

	helpers.describe("migration ops: running them", function()
		helpers.it("runs the steps from a version on, for the drivers they name, then stamps", function()
			local registry = assert(Engine.validate_registry({ registry = { current_version = 4, unstamped_version = 1 }, steps = {
				v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.", ops = { { op = "delete", section = "a" } } },
				v2_to_v3 = { from = 2, to = 3, drivers = { "hs" }, reason = "Contract.", ops = { { op = "delete", section = "b" } } },
				v3_to_v4 = { from = 3, to = 4, drivers = { "linux" }, reason = "Contract.", ops = { { op = "delete", section = "c" } } },
			} }))
			local function after(driver, from)
				local model = assert(Engine.model_from_source("[_meta]\nkept = 1\n[a]\nx = 1\n[b]\nx = 1\n[c]\nx = 1\n"))
				local result = Engine.apply_steps(model, registry, driver, from)
				helpers.assert_true(rawequal(result, model), "the model itself is changed")
				return Engine.plain(model)
			end
			local meta, row = { kept = 1, schema_version = 4 }, { x = 1 }
			helpers.assert_eq(after("hs", 1), { _meta = meta, c = row })
			helpers.assert_eq(after("hs", 2), { _meta = meta, a = row, c = row })
			helpers.assert_eq(after("linux", 1), { _meta = meta, a = row, b = row })
			helpers.assert_eq(after("ahk", 1), { _meta = meta, a = row, b = row, c = row })
		end)

		helpers.it("blames the caller for an unknown driver", function()
			local ok, detail = pcall(function()
				Engine.apply_steps({ sections = {} }, registry_of({}), "windows", 1)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(detail:match("migrate_ops_mutation_contract%.lua:%d+: config_migrate: unknown driver 'windows'$") ~= nil, detail)
		end)

		helpers.it("refuses record operations it cannot validate or run without a context", function()
			local source = "[a]\nb = 1\n"
			helpers.assert_eq(Engine.plan_operations(source, "delete"), { outcome = "failed", detail = "operations must be an array" })
			helpers.assert_eq(Engine.plan_operations(source, { { op = "delete" } }), { outcome = "failed", detail = "delete needs 'section'" })
			for _, dependent in ipairs({
				{ op = "import_companion", file = "other.toml", section = "s", to_section = "a" },
				{ op = "set_if_absent_when", section = "a", key = "c", value = 1, when = { { section = "a", key = "b", value = 1 } } },
				{ op = "move_chord_action", section = "a", key = "b", to_section = "c", action = "copy", conditional_key = "d",
					disabled_action = "none", platform = "macos" },
			}) do
				helpers.assert_eq(Engine.plan_operations(source, { { op = "delete", section = "a" }, dependent }),
					{ outcome = "failed", detail = "independent record operations cannot depend on migration context" })
			end
			helpers.assert_eq(Engine.plan_operations("[a\n", {}), { outcome = "failed", detail = "the file is not valid TOML" })
			helpers.assert_eq(Engine.plan_operations("[a]\nb = 1\n\"q\" = 2\n", { { op = "delete", section = "a", key = "b" } }),
				{ outcome = "failed", detail = "section [a] holds entries the migration cannot rewrite" })
		end)

		helpers.it("compares values by type, number and content", function()
			local same = Engine.same_value
			for _, pair in ipairs({ { 1, 1.0 }, { "a", "a" }, { {}, {} }, { { a = { 1 } }, { a = { 1 } } } }) do
				helpers.assert_eq(same(pair[1], pair[2]), true)
			end
			for _, pair in ipairs({ { 1, "1" }, { 1, 2 }, { { 1 }, {} }, { {}, { 1 } }, { { a = 1 }, { a = 2 } }, { {}, false } }) do
				helpers.assert_eq(same(pair[1], pair[2]), false)
			end
		end)
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local kit = require("tests.lua.settings_migration.migrate_ops.kit")(helpers)
	require("tests.lua.settings_migration.migrate_ops.moves")(helpers)
	require("tests.lua.settings_migration.migrate_ops.values")(helpers)
	require("tests.lua.settings_migration.migrate_ops.companions")(helpers)
	running_vectors(helpers, kit)
end
