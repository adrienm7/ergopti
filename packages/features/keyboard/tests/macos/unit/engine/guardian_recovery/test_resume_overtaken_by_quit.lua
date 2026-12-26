--- tests/unit/keyboard/engine/guardian_recovery/test_resume_overtaken_by_quit.lua

--- ==============================================================================
--- MODULE: Resume Overtaken By A Quit
--- DESCRIPTION:
--- A resume without a live lease succeeds when Karabiner cannot start, so that
--- the script is never stuck in pause. A quit or a reload that overtakes it is
--- another matter: the caller must not unpause a script that is ending.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_remap = require("tests.support.guardian_recovery_fixture").with_remap

local ENDINGS = {
	{ name = "a quit", reason = "lease-revocation-requested", run = function(remap) remap.revoke("quit") end },
	{ name = "a local teardown", reason = "local-teardown", run = function(remap) remap.teardown_local() end },
}

helpers.describe("a resume that still waits for the guardian", function()
	for _, ending in ipairs(ENDINGS) do
		helpers.it("is refused when " .. ending.name .. " overtakes it", function()
			with_remap({ guardian_status = "requires_approval", guardian_probe_deferred = true,
				initial_phase = "idle" }, function(remap, calls)
				calls.script_paused = true
				local results = {}
				remap.resume(function(ok, reason) results[#results + 1] = { ok, reason } end)
				helpers.assert_eq(results, {}, "the guardian has not answered")
				ending.run(remap)
				helpers.assert_eq(results, { { false, ending.reason } })
			end)
		end)
	end
end)
