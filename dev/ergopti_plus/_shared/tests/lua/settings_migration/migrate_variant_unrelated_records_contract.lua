--- _shared/tests/lua/settings_migration/migrate_variant_unrelated_records_contract.lua

--- ==============================================================================
--- MODULE: Variant Migration Beside Unrelated Records Contract
--- DESCRIPTION:
--- The variant migration refuses a joint source whose leaves other records own.
--- A quoted key or an array of tables elsewhere in the file owns none of them.
--- ==============================================================================

return function(helpers)
	local Engine = require("settings.engine.migration.migrate")

	--- Plans the variant move of [l] plus.
	local function moved(source)
		return Engine.plan_operations(source, { { op = "move_ergopti_variant", section = "l", key = "plus",
			to_key = "variant", base_key = "base", alt_gr_key = "alt_gr", source_key = "source",
			false_variant = "plain", true_variant = "full" } })
	end

	helpers.describe("variant migration beside unrelated records (variant-unrelated-records)", function()
		for name, foreign in pairs({
			["an array of tables"] = "[[models]]\nid = 1\n",
			["a quoted key"] = '[apps]\n"com.x" = 1\n',
			["a quoted table"] = '["my apps"]\nx = 1\n',
			["a quoted name that only looks like the leaf's path"] = '["l.plus"]\nx = 1\n',
			["a table below a quoted one"] = '[apps."l"]\nplus = 1\n',
		}) do
			helpers.it("moves the variant beside " .. name, function()
				local plan = moved("[l]\nplus = true\n" .. foreign)
				helpers.assert_eq({ plan.outcome, plan.detail }, { "migrated" })
				helpers.assert_eq(plan.candidate, '[l]\nvariant = "full"\n' .. foreign)
			end)
		end

		helpers.it("moves the variant beside a root key", function()
			local plan = moved("other = 1\n[l]\nplus = false\n")
			helpers.assert_eq({ plan.outcome, plan.detail }, { "migrated" })
			helpers.assert_eq(plan.candidate, 'other = 1\n[l]\nvariant = "plain"\n')
		end)

		helpers.it("still refuses the section written as an inline table, a root dotted key or an array", function()
			for _, source in ipairs({ "l = { other = 1 }\n", "l = { plus = true }\n", "l.plus = true\n",
				'["l"]\nplus = true\n', '[l]\n"plus" = true\n', "[[l]]\nid = 1\n" }) do
				local plan = moved(source)
				helpers.assert_eq(plan.outcome, "invalid", source)
				helpers.assert_contains(plan.detail, "Ergopti variant migration refused: joint source")
			end
		end)
	end)
end
