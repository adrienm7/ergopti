--- tests/unit/ai/ui/menu/startup/test_activation_finished_token.lua

--- ==============================================================================
--- MODULE: Activation Pause Owner Finished Token
--- DESCRIPTION:
--- An activation that completed while its staged resume refused to cancel has
--- nothing left to run: a resume through an open gate answers like one through a
--- closed gate, refused, and continues nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")





-- =================================
-- =================================
-- ======= 1/ Finished Token =======
-- =================================
-- =================================

helpers.describe("activation pause owner: finished token", function()
	helpers.it("refuses an open-gate resume once the activation is finished", function()
		Fixture.with_owner(nil, function(f)
			local token = f.begin()
			f.pause()
			f.epoch = f.epoch + 1
			helpers.assert_eq(f.owner.resume(), true, "the resume is staged while paused")
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.controller.complete(token), false)

			f.answers["timer.cancel"] = nil
			f.paused = false
			f.epoch = f.epoch + 1
			helpers.assert_eq(f.owner.resume(), false)
			helpers.assert_eq(f.resumes, {}, "a finished activation continues nothing")
		end)
	end)
end)
