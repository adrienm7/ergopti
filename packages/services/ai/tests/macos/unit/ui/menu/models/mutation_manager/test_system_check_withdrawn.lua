--- tests/unit/ai/ui/menu/models/mutation_manager/test_system_check_withdrawn.lua

--- ==============================================================================
--- MODULE: Models Manager Withdrawn System Check
--- DESCRIPTION:
--- What a system check still does once it was paused, refused or gone stale while
--- its timer, its probes or its release answer late, twice or not at all.
---
--- FEATURES & RATIONALE:
--- 1. Refused releases: the requirement may refuse to let the check go, and the
---    check then stays owned; each native event asks for the release once.
--- 2. Repeated probe answers: a probe that reports again runs the continuation
---    again, which must neither arm a second timer nor keep a stale check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")

local eq = helpers.assert_eq

--- Reports the disk probe of a check once more.
--- @param f table System-check fixture.
local function repeat_probe(f)
	f.runs[2].on_done(true, "header\nx 1 2 100 5\n")
end

--- Runs the first half of a check: started, both probes answered.
--- @param f table System-check fixture.
local function arm(f)
	f.start()
	f.finish_probes()
end





-- =======================================
-- =======================================
-- ======= 1/ Refused Releases ===========
-- =======================================
-- =======================================

helpers.describe("models manager: a withdrawn check whose release is refused", function()
	helpers.it("asks for its release at the timer's end and at the pause's end only", function()
		Fixture.with({}, function(f)
			arm(f)
			-- The timer reported before its native stop was proven.
			f.fire()
			f.settle_mode, f.cancel_mode = false, "sync"
			eq(f.pause_join(), false)
			eq(f.settles, 2)
			eq(#f.dialogs, 0)
		end)
	end)

	helpers.it("asks once when the timer nobody could observe settles", function()
		Fixture.with({}, function(f)
			f.observe_mode, f.cancel_mode, f.settle_mode = "false", false, false
			arm(f)
			f.fire()
			f.settle_timer()
			eq(f.settles, 1)
			eq(#f.dialogs, 0)
		end)
	end)

	helpers.it("asks once although a timer refused without a handle still fires", function()
		Fixture.with({}, function(f)
			f.after_mode, f.settle_mode = "no_handle", false
			arm(f)
			f.fire()
			eq(f.settles, 1)
			eq(#f.dialogs, 0)
		end)
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Repeated Probe Answers ==========
-- ============================================
-- ============================================

helpers.describe("models manager: a probe that reports again", function()
	helpers.it("releases an armed check that has gone stale", function()
		Fixture.with({}, function(f)
			local current = true
			f.current_hook = function() return current end
			arm(f)
			current = false
			repeat_probe(f)
			eq(f.settles, 1)
			eq(#f.cancels, 1)
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("arms no second timer after an unobservable one", function()
		Fixture.with({}, function(f)
			f.observe_mode, f.cancel_mode = "false", false
			arm(f)
			repeat_probe(f)
			eq(#f.timers, 1)
			eq(f.settles, 1)
		end)
	end)

	helpers.it("arms no second timer after a refused one that stays owned", function()
		Fixture.with({}, function(f)
			f.after_mode, f.settle_mode = "throw", false
			arm(f)
			repeat_probe(f)
			eq(#f.timers, 1)
		end)
	end)

	helpers.it("asks once for the release of a check whose second timer is unobservable", function()
		Fixture.with({}, function(f)
			arm(f)
			f.observe_mode, f.cancel_mode, f.settle_mode = "false", false, false
			repeat_probe(f)
			f.fire(1)
			f.settle_timer(1)
			eq(f.settles, 1)
			eq(#f.dialogs, 0)
		end)
	end)

	helpers.it("asks nothing more about a check withdrawn while its question was open", function()
		Fixture.with({}, function(f)
			local asked
			f.on_dialog = function()
				f.stale_at = f.freshness + 1
				repeat_probe(f)
				asked = f.freshness
				return "menu.llm.btn_download"
			end
			f.run_check()
			eq(#f.dialogs, 1)
			eq(f.freshness, asked)
			eq(f.downloads, 0)
			eq(#f.cancels, 1)
		end)
	end)
end)
