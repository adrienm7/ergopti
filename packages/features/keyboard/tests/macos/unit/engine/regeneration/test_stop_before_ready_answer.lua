--- tests/unit/keyboard/engine/regeneration/test_stop_before_ready_answer.lua

--- ==============================================================================
--- MODULE: Stop Before Ready Answer
--- DESCRIPTION:
--- A regeneration that waits for the processes of Ergopti's own runtime, and
--- that a quit, a stop or a disable overtakes, tells its caller that the stop
--- came first, not that an activation failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")





-- ===================================================
-- ===================================================
-- ======= 1/ The Answer Of An Overtaken Start =======
-- ===================================================
-- ===================================================

helpers.describe("a regeneration overtaken before its runtime is ready", function()
	for _, case in ipairs({
		{ "a quit", function(remap) return remap.revoke("quit") end },
		{ "an explicit stop", function(remap) return remap.stop_lease() end },
		{ "a disable", function(remap) return remap.set_enabled(false) end },
	}) do
		helpers.it("tells its caller that " .. case[1] .. " came first", function()
			Fixture.with_remap(nil, function(remap, calls, ports)
				local waiting = nil
				remap._owned.paths = { RUNTIME_OWNED = "shared" }
				remap._owned.owner = {
					admitted = function() return true end,
					ensure_peers = function(on_ready) waiting = on_ready; return true end,
				}
				ports.generator.deploy_owned_config = function() return true, "ok" end
				ports.lease.start_paused = function() return true end
				ports.lease.unregister_guardian = function(on_done) on_done(true, "unregistered"); return true end
				local on_done, answers = Fixture.recorder()
				helpers.assert_eq(remap.regenerate(on_done), true)
				helpers.assert_eq(case[2](remap), true)
				helpers.assert_eq(#answers, 0, "the caller waits for the runtime")

				waiting(true, "ready")
				Fixture.assert_answered(answers, false, "stopped-before-ready", case[1])
				helpers.assert_eq(calls.log_count("error", "activation failed"), 0, "a stop is no failure")
				helpers.assert_eq(calls.log_count("info", "superseded by its exact stop"), 1)
			end)
		end)
	end
end)
