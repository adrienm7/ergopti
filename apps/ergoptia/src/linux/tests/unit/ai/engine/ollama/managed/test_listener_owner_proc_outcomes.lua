--- tests/unit/ai/engine/ollama/managed/test_listener_owner_proc_outcomes.lua

--- ==============================================================================
--- MODULE: Listener Owner Over The Real /proc
--- DESCRIPTION:
--- With its own readers the check reads the kernel's socket tables: a port
--- nothing listens on is reported absent, not unreadable.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Listener owner readers", function()
	helpers.it("reports a port nothing listens on as absent", function()
		local Owner = helpers.load_module("ai.engine.ollama.listener_owner")
		-- Port 1 is privileged and unused: no test host serves it.
		local owned, reason = Owner.owned(1, 1)
		helpers.assert_eq(owned, false)
		helpers.assert_eq(reason, "listener_absent")
	end)
end)
