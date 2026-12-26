--- _shared/tests/lua/diagnostics/healthcheck_share/refusals_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostic Sharing Near Misses
--- DESCRIPTION:
--- Values that look like what a rule admits without being it: an infinite
--- number, a version under another rule, a decimal where a whole number is due
--- and a page check row with a field missing or invalid.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")

--- Projects one value through one rule, as the only leaf of a snapshot.
local function shared_leaf(value, rule)
	local fields = { driver = { kind = "enum", values = { "linux" } }, v = rule }
	local policy = { version = 1, projection = { kind = "object", fields = fields } }
	return Share.snapshot({ driver = "linux", v = value }, { share_policy = policy }).v
end

local CHECK_RULE = { kind = "object", fields = {
	state = { kind = "enum", values = { "ok", "not_run" } }, scope = { kind = "enum", values = { "here" } },
	reason = { kind = "enum", values = { "opt_in_required" } }, ms = { kind = "number", minimum = 0 },
} }

local CHECKS = {
	diagnostic_checks = { items = { { id = "one", scope = "here" } } },
	share_policy = { projection = { fields = { page_check_observations = { fields = {
		results = { fields = { one = CHECK_RULE } },
	} } } } },
}

local function admitted(row)
	return Share.page_checks({ one = row }, CHECKS) ~= nil
end

return function(helpers)
	helpers.describe("diagnostic sharing: near misses", function()
		helpers.it("drops a setting number that overflows to infinity, either sign", function()
			for _, value in ipairs({ "1e999", "-1e999" }) do
				local row = { setting = "a.b", type = "number", value = value }
				helpers.assert_eq(shared_leaf(row, { kind = "setting_row" }), nil, value)
			end
		end)

		helpers.it("drops a version under a rule that is not a version rule", function()
			for _, kind in ipairs({ "utc", "hash", "platform_name" }) do
				helpers.assert_eq(shared_leaf("1.2.3", { kind = kind, families = {} }), nil, kind)
			end
		end)

		helpers.it("tries the next runtime prefix when one leaves no version", function()
			local rule = { kind = "runtime", prefixes = { "1.", "" }, suffixes = { "" } }
			helpers.assert_eq(shared_leaf("1.2", rule), "1.2")
		end)

		helpers.it("reports no error fact from a number written with a decimal", function()
			local schema = { recent_error_facts = { owner_prefix = "Own ", failure_marker = " failed: ", rules = {
				{ code = "exit", prefix = "exit ", suffix = "", field = "exit_code", minimum = 0, maximum = 9 },
			} } }
			helpers.assert_eq(#Share.error_facts({ "Own x failed: exit 5" }, "log", schema).events, 1)
			helpers.assert_eq(#Share.error_facts({ "Own x failed: exit 5.0" }, "log", schema).events, 0)
		end)

		helpers.it("admits a page check row only with every field valid", function()
			helpers.assert_true(admitted({ state = "ok", scope = "here", ms = 1 }))
			helpers.assert_true(not admitted({ scope = "here", reason = "opt_in_required" }))
			helpers.assert_true(not admitted({ state = "ok", scope = "here", ms = -1 }))
		end)
	end)
end
