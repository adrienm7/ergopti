--- tests/unit/hotstrings/engine/common/store/test_override_refusals.lua

--- ==============================================================================
--- MODULE: Common Autocorrection Migration Refusals
--- DESCRIPTION:
--- The outcome and reason of each refused override migration, and which files
--- too broken to parse are still accepted because they cannot hide the old
--- autocorrection settings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("hotstrings.engine.catalogue.common_autocorrection_migration")

local COPY = { { op = "copy_if_absent", section = "autocorrection.caps", key = "delay",
	to_section = "autocorrection.brands_dev" } }

local function run(source, status, detail)
	return Migration.run("override", "policy", { read_with_status = function()
		return source, status or "ok", detail
	end })
end

helpers.describe("common autocorrection migration: refused plans", function()
	helpers.it("fails operations that are no list", function()
		helpers.assert_eq(Migration.plan("", 1), { outcome = "failed", detail = "operations must be an array" })
	end)

	helpers.it("answers an operation that raises as a failed plan", function()
		local raising = setmetatable({}, { __index = function() error("boom", 0) end })
		local plan = Migration.plan("", { raising })
		helpers.assert_eq(plan.outcome, "failed")
		helpers.assert_eq(plan.detail, "override planning raised: boom")
	end)

	helpers.it("keeps the planner's own reason for a file it cannot read", function()
		helpers.assert_eq(Migration.plan("x = \n", COPY), { outcome = "failed", detail = "the file is not valid TOML" })
	end)

	helpers.it("names the old setting it cannot reach for a copy", function()
		helpers.assert_eq(Migration.plan("[autocorrection]\ncaps = { delay = 1 }\n", COPY),
			{ outcome = "failed", detail = "the legacy override leaf has no addressable record: delay" })
	end)

	helpers.it("plans nothing for a file without the old table", function()
		for _, source in ipairs({ "[other]\na = 1\n", "autocorrection = 1\n" }) do
			helpers.assert_eq(Migration.plan(source, COPY).outcome, "current", source)
		end
	end)
end)

helpers.describe("common autocorrection migration: refused runs", function()
	helpers.it("fails with the reader's reason", function()
		helpers.assert_eq(run(nil, "error", "why"), { status = "failed", detail = "why" })
		helpers.assert_eq(Migration.run("p", "q", {}, 1), { status = "failed",
			detail = "invalid native publication callback" })
	end)

	helpers.it("fails a broken file that holds the old settings in any form", function()
		for _, source in ipairs({ "[autocorrection.caps]\n[o]\nx = \n", "[autocorrection]\ncaps.delay = 1\n[o]\nx = \n",
			"[autocorrection.caps]\nfoo = 1\ny = [\n" }) do
			helpers.assert_eq(run(source),
				{ status = "failed", detail = "the override source is not valid TOML" }, source)
		end
	end)

	helpers.it("accepts a broken file whose tables are all other ones", function()
		for _, source in ipairs({ "[autocorrection]\nother = 1\n[o]\nx = \n",
			"[a.caps]\n[autocorrection.brands_dev]\n[o]\nx = \n" }) do
			helpers.assert_eq(run(source), { status = "current", content = source, common_admitted = false }, source)
		end
	end)

	helpers.it("fails with the policy's or the plan's refusal", function()
		local function with_policy(policy, status)
			return Migration.run("override", "policy", { read_with_status = function(path)
				if path == "override" then return "[autocorrection.caps]\ndelay = 1\n", "ok" end
				return policy, status or "ok"
			end })
		end
		helpers.assert_eq(with_policy(nil, "absent"),
			{ status = "failed", detail = "the override migration policy is unreadable" })
		helpers.assert_eq(with_policy("x = 1"),
			{ status = "failed", detail = "the override migration policy is invalid" })
		helpers.assert_eq(with_policy('[migration]\nops = [{ op = "nope" }]\n').status, "failed")
	end)
end)
