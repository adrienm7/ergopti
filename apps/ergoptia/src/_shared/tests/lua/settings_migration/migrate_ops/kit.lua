--- _shared/tests/lua/settings_migration/migrate_ops/kit.lua

--- ==============================================================================
--- MODULE: Migration Op Assertions
--- DESCRIPTION:
--- The assertions every migration op vector runs a document through.
--- ==============================================================================

--- Builds the assertions over one suite.
--- @param helpers table Driver test API.
--- @return table kit
return function(helpers)
	local Engine = require("settings.engine.migration.migrate")

	--- Runs ops on a document and compares every byte of the result.
	local function rewrites(source, ops, expected)
		local plan = Engine.plan_operations(source, ops)
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.outcome, "migrated")
		helpers.assert_eq(plan.candidate, expected)
		helpers.assert_eq(Engine.plain(plan.model), Engine.plain(assert(Engine.model_from_source(expected))))
	end

	--- Runs ops that must change nothing.
	local function keeps(source, ops)
		local plan = Engine.plan_operations(source, ops)
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.outcome, "current")
		helpers.assert_eq(plan.candidate, source)
	end

	--- A registry of one step holding ops, for the ops that read a context.
	local function registry_of(ops)
		return assert(Engine.validate_registry({ registry = { current_version = 2, unstamped_version = 1 },
			steps = { v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.", ops = ops } } }))
	end

	--- The plain sections after a step ran on a document, its stamp removed.
	local function applied(source, ops, context)
		local model = assert(Engine.model_from_source(source))
		local plain = Engine.plain(Engine.apply_steps(model, registry_of(ops), "hs", 1, context))
		helpers.assert_eq(plain._meta, { schema_version = 2 })
		plain._meta = nil
		return plain
	end

	--- The error a step raises, and the sections it leaves behind.
	local function raised(source, ops, context)
		local model = assert(Engine.model_from_source(source))
		local ok, detail = pcall(Engine.apply_steps, model, registry_of(ops), "hs", 1, context)
		helpers.assert_eq(ok, false, "the step must refuse")
		return detail, Engine.plain(model)
	end

	return { rewrites = rewrites, keeps = keeps, registry_of = registry_of, applied = applied, raised = raised }
end
