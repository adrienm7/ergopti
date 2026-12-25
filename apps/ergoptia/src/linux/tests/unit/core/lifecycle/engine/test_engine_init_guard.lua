--- tests/unit/core/lifecycle/engine/test_engine_init_guard.lua

--- ==============================================================================
--- MODULE: Init Guard Contract
--- DESCRIPTION:
--- A ready module passes silently; any falsy readiness answers false after one
--- error line naming the caller, the initialiser and what is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Guard = require("core.lifecycle.engine.init_guard")

local function logger()
	local calls = {}
	return { error = function(tag, format, ...) calls[#calls + 1] = { tag, string.format(format, ...) } end }, calls
end

helpers.describe("init guard (engine-init-guard)", function()
	helpers.it("passes any truthy readiness without logging", function()
		for _, ready in ipairs({ true, 0, "", {} }) do
			local log, calls = logger()
			helpers.assert_eq(Guard.ready(log, "tag", ready, "f", "M.init()", "x"), true)
			helpers.assert_eq(#calls, 0)
		end
	end)

	helpers.it("answers false and logs one line for a falsy readiness", function()
		for _, ready in ipairs({ false, "nil" }) do
			local log, calls = logger()
			local value = false
			if ready == "nil" then value = nil end
			helpers.assert_eq(Guard.ready(log, "mod", value, "start", "M.setup()", "no bridge"), false)
			helpers.assert_eq(calls, { { "mod", "'start' called before M.setup() — no bridge." } })
		end
	end)
end)
